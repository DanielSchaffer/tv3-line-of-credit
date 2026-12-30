-- ENGINE: depots and markets for the town growth control. Reads them from the depot-test mod's script state, turns one home in a
-- new one's catchment into the first industry building or shop (a seed), and follows each seed in the log (prefix TDIST).
-- The decision and the odds are in districts.tl, the settings in growth_config.tl. Never touches a town's targets: the
-- caller puts them back after every swap.
local config = ug_require "trexarming_urban_development::/urban_development/growth_config.tl" as TownControlConfig
local districts = ug_require "trexarming_urban_development::/urban_development/districts.tl" as TownDistricts
local M : TownDistrictSeeds = {}

local DEPOT_FILE <const> = "danielschaffer_depot_test::/depot_test/depot.con"
local DEPOT_SCRIPT <const> = "danielschaffer_depot_test::/depot_test/depot_test.gs"
local TYPE_NAMES <const> = { "homes", "shops", "industry" }
local SWAP_TIMEOUT_DAYS <const> = 2    -- a swap not seen after this long was refused
local NEEDS_DAYS <const> = 1           -- from sending the cargo needs to reading what they did

local function say(text : string, ...: any)
  print(districts.PREFIX .. " " .. string.format(text, ...))
end

local function dayMs() : number
  return api.util.getDefaultDayDuration()
end

local function nameOf(d : TownDistrict) : string
  return string.format("%s %d", d.kind, d.entity)
end

local function townName(e : integer) : string
  return api.engine.util.getEntityName(e)
end

-- nil when money is infinite.
local function balance() : number
  return api.engine.util.finance.getPlayersBalance(api.engine.util.getPlayer()) as number
end

local function constructionOf(con : integer) : Engine.Component.Construction
  if not api.engine.entityExists(con) then return nil end
  return api.engine.getComponent(con, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
end

local function townBuildingOf(e : integer) : Engine.Component.TownBuilding
  return api.engine.getComponent(e, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
end

-- The construction standing at a point, nil when there is none.
local function constructionAt(x : number, y : number) : integer
  local out : integer = nil
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local c = api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
    if (c.transf[13] - x) ^ 2 + (c.transf[14] - y) ^ 2 < 4 then out = e as integer end
  end, api.type.ComponentType.CONSTRUCTION)
  return out
end

local function sameFile(a : string, b : string) : boolean
  return api.res.constructionRep.find(a) == api.res.constructionRep.find(b)
end

local function builtText(e : integer) : string
  local rows = api.engine.util.town.computeActualTownBuildingCapacityPerType(e) as {{integer}}
  local sums : {number} = { 0, 0, 0 }
  for i = 1, 3 do
    for _, v in ipairs(rows[i]) do sums[i] = sums[i] + v end
  end
  return string.format("built(RCI)=%d/%d/%d", sums[1], sums[2], sums[3])
end

local function cargoText(list : {any}) : string
  local parts : {string} = {}
  for _, item in ipairs(list or {}) do
    local id : any = type(item) == "table" and (item as {any})[1] or item
    parts[#parts + 1] = tostring(type(id) == "number" and api.res.cargoTypeRep.getName(id as integer) or id)
  end
  return table.concat(parts, ",")
end

-- What shows whether a building behaves like any other: its cargo list, stocks, level and capacity.
local function describe(con : integer) : string
  local c = constructionOf(con)
  if c == nil then return string.format("con=%d GONE", con) end
  local params = c.params as {string : any}
  local text = string.format("con=%d file=%s paramCapacity=%s cargoList=[%s]", con, c.fileName, tostring(params.capacity), cargoText(params.cargoTypes as {any}))
  local e = c.townBuildings[1]
  if e == nil then return text .. " NO TOWN BUILDING" end
  local tb = townBuildingOf(e as integer)
  local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
  local stocks : {string} = {}
  if (tb.stockList as integer) >= 0 then
    local list = api.engine.getComponent(tb.stockList, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    for i, stock in ipairs(list.stocks) do
      stocks[#stocks + 1] = string.format("%s=%d/%d", api.res.cargoTypeRep.getName(stock.cargoType),
        api.engine.system.simEntityAtStockSystem.getStockCount(tb.stockList, i - 1), stock.capacity)
    end
  end
  return text .. string.format(" building=%d town=%d type=%s level=%d capacity=%d stocks=[%s]",
    e, tb.town, TYPE_NAMES[(pc.type as integer) + 1], tb.level, pc.capacity, table.concat(stocks, ","))
end

-- Whether depots and markets can be built in this game at all (the depot-test mod is loaded).
function M.supported() : boolean
  return api.res.constructionRep.find(DEPOT_FILE) >= 0
end

-- The depots and markets the depot-test mod knows, with what was delivered to each in its window. Empty without that mod.
function M.read() : {TownDistrict}
  if not M.supported() then return {} end
  local entity = api.engine.system.gameScriptSystem.getEntityForGameScript(DEPOT_SCRIPT)
  local comp = api.engine.getComponent(entity, api.type.ComponentType.GAME_SCRIPT) as Engine.Component.GameScript<{string : any}>
  if comp.state_native then
    local found = comp.state_native:findPath({"districts"}) as NativeLuaTable
    return found and found:asTable() as {TownDistrict} or {}
  end
  return comp.state and comp.state.districts as {TownDistrict} or {}
end

-- Logs each depot and market once: where it is and what the towns have in its catchment.
function M.notePlaced(s : TownControlState, list : {TownDistrict}, buildings : {Engine.Entity : {Engine.Entity}}, siteOf : function(Engine.Entity) : TownBuildingSite)
  for _, d in ipairs(list) do
    local key = tostring(d.entity)
    if not s.districts.seen[key] then
      s.districts.seen[key] = true
      local parts : {string} = {}
      for e, ofTown in pairs(buildings) do
        local n : {integer} = { 0, 0, 0 }
        for _, b in ipairs(ofTown) do
          local site = siteOf(b)
          if site ~= nil and districts.within(d, site.x, site.y, config.DISTRICT_RADIUS) then n[site.type] = n[site.type] + 1 end
        end
        if n[1] + n[2] + n[3] > 0 then parts[#parts + 1] = string.format("%s (homes %d, shops %d, industry %d)", townName(e as integer), n[1], n[2], n[3]) end
      end
      say("PLACED %s at (%.0f,%.0f), in its catchment: %s", nameOf(d), d.x, d.y,
        #parts > 0 and table.concat(parts, ", ") or string.format("no town building within %d m, so it does nothing", config.DISTRICT_RADIUS))
    end
  end
end

-- Logs why a depot or market is not seeded, again only when the reason changes.
local function note(s : TownControlState, d : TownDistrict, town : integer, text : string)
  local key = d.entity .. ":" .. town
  if s.districts.notes[key] == text then return end
  s.districts.notes[key] = text
  say("NOT SEEDED %s in %s: %s", nameOf(d), townName(town), text)
end

local record LevelOneFile
  name : string
  desc : ConstructionDesc
end

-- The level 1 town buildings of a type (1..3), by name.
local function levelOneFiles(landUse : integer) : {LevelOneFile}
  local out : {LevelOneFile} = {}
  for id, name in pairs(api.res.constructionRep.getAll(true)) do
    if name:find("buildings/", 1, true) then
      local desc = api.res.constructionRep.get(id as integer)
      local p = desc.townBuildingParams
      if p.level == 1 and (p.landUseType as integer) == landUse - 1 then out[#out + 1] = { name = name, desc = desc } end
    end
  end
  table.sort(out, function(a : LevelOneFile, b : LevelOneFile) : boolean return a.name < b.name end)
  return out
end

-- The file to turn this one into: the same plot size and era. nil when there is none.
local function matchingFile(fileName : string, files : {LevelOneFile}) : string
  local own = api.res.constructionRep.get(api.res.constructionRep.find(fileName))
  local size = own.townBuildingParams.parcelSize
  for _, f in ipairs(files) do
    local other = f.desc.townBuildingParams.parcelSize
    if other.x == size.x and other.y == size.y and f.desc.availability.yearFrom == own.availability.yearFrom
      and f.desc.availability.yearTo == own.availability.yearTo then return f.name end
  end
  return nil
end

local function swapProposal(seed : TownDistrictSeed) : Proposal
  -- refreshConstruction drops the last extension of the name, so it needs ".con.lua" (docs/api/builder-proposals.md).
  return api.engine.util.proposal.refreshConstruction(seed.con, seed.file .. ".lua")
end

-- The building of the type nearest to a point that no swap made, within `radius`; its construction and distance, or nil.
local function nearestOwn(v : TownDistrictSeeds.Visit, landUse : integer, x : number, y : number, radius : number) : integer, number
  local seeded : {integer : boolean} = {}
  for _, seed in pairs(v.s.districts.seeds) do seeded[seed.con] = true end
  local best : integer = nil
  local bestDist : number = radius
  for _, b in ipairs(v.buildings) do
    local site = v.siteOf(b)
    if site ~= nil and site.type == landUse then
      local dist = math.sqrt((site.x - x) ^ 2 + (site.y - y) ^ 2)
      if dist <= bestDist then
        local con = townBuildingOf(b as integer).construction as integer
        if not seeded[con] then best, bestDist = con, dist end
      end
    end
  end
  return best, best and bestDist or nil
end

local function send(v : TownDistrictSeeds.Visit, d : TownDistrict, home : TownDistricts.Home, file : string)
  local landUse = districts.TYPE_OF[d.kind]
  local seed : TownDistrictSeed = {
    phase = "sent", kind = d.kind, district = d.entity, town = v.town as integer, landUse = landUse, con = home.con, x = home.x, y = home.y,
    file = file, sentMs = v.now, balance = balance(), witness = (nearestOwn(v, landUse, home.x, home.y, math.huge)),
  }
  say("SEED %s in %s: turning the home at (%.0f,%.0f), level %d, into %s", nameOf(d), townName(seed.town), home.x, home.y, home.level, file)
  say("SEED %s before: %s %s", nameOf(d), builtText(seed.town), describe(seed.con))
  if seed.witness then say("SEED %s before, the town's own nearest %s building: %s", nameOf(d), TYPE_NAMES[landUse], describe(seed.witness)) end
  v.s.districts.seeds[tostring(d.entity)] = seed
  api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(swapProposal(seed), nil, true, false))
end

local function seedLabel(seed : TownDistrictSeed) : string
  return string.format("%s %d", seed.kind, seed.district)
end

-- A seed beside a building the town built itself: when the first one stands in the catchment, and every DISTRICT_LOG_DAYS.
local function compare(v : TownDistrictSeeds.Visit, d : TownDistrict, seed : TownDistrictSeed)
  local due = v.now >= seed.nextLogMs
  local own, dist = nearestOwn(v, seed.landUse, seed.x, seed.y, 2 * config.DISTRICT_RADIUS)
  local isNew = own ~= nil and not seed.compared
  if not (due or isNew) then return end
  if constructionOf(seed.con) == nil then seed.con = constructionAt(seed.x, seed.y) or seed.con end
  local days = (v.now - seed.sentMs) / dayMs()
  say("LATER %s, %.0f days after the swap: %s, %d delivered", seedLabel(seed), days, builtText(seed.town), d.delivered)
  say("LATER %s seed: %s", seedLabel(seed), describe(seed.con))
  if own then
    seed.compared = true
    say("LATER %s the town's own building %.0f m from the seed: %s", seedLabel(seed), dist, describe(own))
  else
    say("LATER %s the town has built no %s building near the seed yet", seedLabel(seed), TYPE_NAMES[seed.landUse])
  end
  if due then seed.nextLogMs = v.now + config.DISTRICT_LOG_DAYS * dayMs() end
end

-- Whether any town has a building of the type in the catchment (they can reach into two towns).
local function anyOfType(v : TownDistrictSeeds.Visit, d : TownDistrict, landUse : integer) : boolean
  for _, ofTown in pairs(v.allBuildings) do
    for _, b in ipairs(ofTown) do
      local site = v.siteOf(b)
      if site ~= nil and site.type == landUse and districts.within(d, site.x, site.y, config.DISTRICT_RADIUS) then return true end
    end
  end
  return false
end

-- One town's visit: follows its seeds and seeds at most one more depot or market. True when a swap was sent.
function M.visit(v : TownDistrictSeeds.Visit) : boolean
  for _, d in ipairs(v.list) do
    local seed = v.s.districts.seeds[tostring(d.entity)]
    if seed ~= nil then
      if seed.phase == "placed" and seed.town == v.town as integer then compare(v, d, seed) end
    else
      local landUse = districts.TYPE_OF[d.kind]
      local homes : {TownDistricts.Home} = {}
      local count, sameType = 0, 0
      for _, b in ipairs(v.buildings) do
        local site = v.siteOf(b)
        if site ~= nil and districts.within(d, site.x, site.y, config.DISTRICT_RADIUS) then
          count = count + 1
          if site.type == landUse then sameType = sameType + 1 end
          if site.type == 1 then
            local tb = townBuildingOf(b as integer)
            -- Not a home the player put under Historic Preservation.
            if not tb.blockedDevelopment then homes[#homes + 1] = { con = tb.construction as integer, x = site.x, y = site.y, level = tb.level } end
          end
        end
      end
      if count > 0 then
        local go, reason = districts.seedDecision(sameType, v.shortfall[landUse], #homes)
        if go and anyOfType(v, d, landUse) then go, reason = false, "a building of its type of another town is in its catchment" end
        if go then
          local files = levelOneFiles(landUse)
          for _, home in ipairs(districts.homeOrder(d, homes)) do
            local file = matchingFile(constructionOf(home.con).fileName, files)
            if file then
              send(v, d, home, file)
              return true
            end
          end
          reason = string.format("no level 1 %s file fits the plot of any of its %d homes", TYPE_NAMES[landUse], #homes)
        end
        note(v.s, d, v.town as integer, reason)
      end
    end
  end
  return false
end

local function readSwap(seed : TownDistrictSeed, now : number, restoreTargets : function(integer))
  local label = seedLabel(seed)
  local money = balance()
  local c = constructionOf(seed.con)
  if c ~= nil and not sameFile(c.fileName, seed.file) then
    seed.balance = money
    if now - seed.sentMs < SWAP_TIMEOUT_DAYS * dayMs() then return end
    seed.phase = "failed"
    local state = api.engine.util.proposal.makeProposalData(swapProposal(seed)).errorState
    say("SEED %s FAILED, the home is unchanged after %d days, not tried again: critical=%s messages=[%s] warnings=[%s]", label,
      SWAP_TIMEOUT_DAYS, tostring(state.critical), table.concat(state.messages, "; "), table.concat(state.warnings, "; "))
    return
  end
  if c == nil then
    local other = constructionAt(seed.x, seed.y)
    if other == nil then
      seed.phase = "failed"
      say("SEED %s FAILED, the home is gone and nothing stands there", label)
      return
    end
    seed.con = other
  end
  say("SEEDED %s after: %s %s", label, builtText(seed.town), describe(seed.con))
  say("SEEDED %s balance %s -> %s (change %s)", label, tostring(seed.balance), tostring(money),
    money and seed.balance and tostring(money - seed.balance) or "unknown: money is infinite")
  -- A swapped building comes without cargo needs, and refreshConstruction takes none. Sending the town its own needs again, with
  -- the flag that updates its buildings, should give the seed those of its type.
  local ids : {{integer}} = {}
  local needs = (api.engine.getComponent(seed.town, api.type.ComponentType.TOWN) as Engine.Component.Town).cargoNeeds
  for i = 1, 3 do
    ids[i] = {}
    for k, need in ipairs(needs[i]) do ids[i][k] = need[1] as integer end
  end
  say("SEEDED %s sending %s its own cargo needs again, %s=[%s]", label, townName(seed.town), TYPE_NAMES[seed.landUse], cargoText(ids[seed.landUse] as {any}))
  api.cmd.sendCommand(api.cmd.makeTownUpdateCargoNeedsCmd(seed.town, ids, true))
  restoreTargets(seed.town)
  seed.phase = "needs"
  seed.needsMs = now
end

local function readNeeds(seed : TownDistrictSeed, now : number)
  if now - seed.needsMs < NEEDS_DAYS * dayMs() then return end
  local label = seedLabel(seed)
  say("NEEDS %s after sending them: %s %s", label, builtText(seed.town), describe(seed.con))
  if seed.witness then say("NEEDS %s after, the town's own nearest building: %s", label, describe(seed.witness)) end
  seed.phase = "placed"
  seed.nextLogMs = seed.sentMs + config.DISTRICT_LOG_DAYS * dayMs()
end

-- Reads what the swaps sent have done. True while a swap has not been seen yet: then call it on every update, so that the
-- balance is read right before and after it.
function M.follow(s : TownControlState, now : number, restoreTargets : function(integer)) : boolean
  local waiting = false
  for _, seed in pairs(s.districts.seeds) do
    if seed.phase == "sent" then readSwap(seed, now, restoreTargets)
    elseif seed.phase == "needs" then readNeeds(seed, now) end
    if seed.phase == "sent" then waiting = true end
  end
  return waiting
end

-- TYPE-SHIFT TEST: what type_shift_test.tl reuses, down to the return.
M.internals = {
  balance = balance, constructionAt = constructionAt, sameFile = sameFile, describe = describe, matchingFile = matchingFile,
  levelOneFiles = function(landUse : integer) : {any} return levelOneFiles(landUse) as {any} end,
  swapProposal = function(con : integer, file : string) : Proposal return swapProposal({ con = con, file = file } as TownDistrictSeed) end,
  resendNeeds = function(town : integer)
    local ids : {{integer}} = {}
    local needs = (api.engine.getComponent(town, api.type.ComponentType.TOWN) as Engine.Component.Town).cargoNeeds
    for i = 1, 3 do
      ids[i] = {}
      for k, need in ipairs(needs[i]) do ids[i][k] = need[1] as integer end
    end
    api.cmd.sendCommand(api.cmd.makeTownUpdateCargoNeedsCmd(town, ids, true))
  end,
}

return M
