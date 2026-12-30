-- ENGINE, throwaway test (branch seeding-test, never merged). Can a depot, a market or a swapped home start a district? Every
-- line starts with TSEED. It changes the test town for good: use a save that can be thrown away.
-- Order: PLACE (wait for a depot and a market, each with a home as the nearest town building) -> Q1 requests at both -> Q2 swaps of
-- four level 1 homes (shop/industry x refresh/replace) -> Q3 requests with each swapped building as the nearest one -> LIVE (the
-- town develops by itself again for LIVE_DAYS: do the swapped buildings last, are the lost homes rebuilt?) -> SAVE (wait for a
-- restart of the game with the saved game) -> Q4 compare the swapped buildings, one more request each -> TSEED done.
-- One request at a time: its result is the first new building of the town. The town's own development is off during the test,
-- except in LIVE, and its original targets are put back after every request.
-- Building types are 0/1/2 in the game (homes, shops, industry), shown as R, C, I.
local PREFIX <const> = "TSEED"
local MOD_ID <const> = "danielschaffer_depot_test"
local STEP_DAYS <const> = 0.05
local TIMEOUT_DAYS <const> = 1.5      -- a request without a new building after this long built nothing (or upgraded one)
local SETTLE_DAYS <const> = 0.5       -- between a result and the next request
local SWAP_TIMEOUT_DAYS <const> = 2
local LIVE_DAYS <const> = 30          -- the town on its own between Q3 and the save
local GAP <const> = 200               -- capacity every type is short of its target at a request, so no type is favoured
local Q1_REQUESTS <const> = 3
local Q3_REQUESTS <const> = 4
local PLACE_MIN <const> = 60          -- metres from a placed building to the nearest town building
local PLACE_MAX <const> = 250
local LETTER <const> = { [0] = "R", [1] = "C", [2] = "I" }

local record SeedState
  record Building
    con : integer
    x : number
    y : number
    landUse : integer
    level : integer
  end
  record Request
    label : string
    x : number
    y : number
    con : integer          -- the placed or swapped construction this request tests
    nearest : string       -- type letter of the nearest town building when sent
    sentMs : number
    targetsRead : boolean  -- the targets were logged after the request
  end
  record Seed
    name : string
    landUse : integer      -- wanted type
    replace : boolean      -- createProposalReplaceConstruction, else refreshConstruction
    playerInitiated : boolean
    con : integer
    x : number             -- the building
    y : number
    px : number            -- where the Q3 requests go: a road spot whose nearest building is this one
    py : number
    file : string
    balance : number       -- at the latest update before the change was seen
    sentMs : number
    ok : boolean
    saved : string         -- the building as it was at the end of part 1
  end
  record Point
    x : number
    y : number
  end
  phase : string           -- place, q1, swap, swapping, q3, live, save, q4, done
  nextMs : number
  startMs : number
  lastWait : string
  town : integer
  hadDevelopment : boolean
  hadInitial : {integer}
  known : {string : boolean}    -- the town's buildings
  queue : {SeedState.Request}
  req : SeedState.Request
  seeds : {SeedState.Seed}
  seedIndex : integer
  used : {SeedState.Point}
  homesBefore : number          -- built homes capacity before the first swap
  results : {string : string}   -- per label, the letters of the new buildings
  labels : {string}
  token : string                -- the game process this state was last stepped in
  clock : number
  tokenUnusable : boolean
end

local function say(text : string, ...: any)
  print(PREFIX .. " " .. string.format(text, ...))
end

local function gameTimeMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function dayMs() : number
  return api.util.getDefaultDayDuration()
end

local function dist(ax : number, ay : number, bx : number, by : number) : number
  return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

local function constructionOf(con : integer) : Engine.Component.Construction
  if not api.engine.entityExists(con) then return nil end
  return api.engine.getComponent(con, api.type.ComponentType.CONSTRUCTION) as Engine.Component.Construction
end

local function townBuildingOf(e : Engine.Entity) : Engine.Component.TownBuilding
  return api.engine.getComponent(e, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
end

local function townOf(e : integer) : Engine.Component.Town
  return api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
end

local function balance() : number
  return api.engine.util.finance.getPlayersBalance(api.engine.util.getPlayer()) as number
end

local function ownerOf(e : Engine.Entity) : string
  local owned = api.engine.getComponent(e, api.type.ComponentType.PLAYER_OWNED) as Engine.Component.PlayerOwned
  return owned and tostring(owned.player) or "none"
end

local function readBuilding(e : Engine.Entity) : SeedState.Building
  local tb = townBuildingOf(e)
  local c = tb and constructionOf(tb.construction as integer)
  if not c then return nil end
  local desc = api.res.constructionRep.get(api.res.constructionRep.find(c.fileName))
  return { con = tb.construction as integer, x = c.transf[13], y = c.transf[14],
    landUse = desc.townBuildingParams.landUseType as integer, level = tb.level }
end

local function townList(town : integer) : {Engine.Entity}
  return api.engine.system.townBuildingSystem.getTown2BuildingMap()[town] or {}
end

local function readTown(town : integer) : {SeedState.Building}
  local out : {SeedState.Building} = {}
  for _, e in ipairs(townList(town)) do
    local b = readBuilding(e)
    if b then out[#out + 1] = b end
  end
  return out
end

local function nearestOf(list : {SeedState.Building}, x : number, y : number) : SeedState.Building, number
  local best : SeedState.Building = nil
  local bestDist : number = math.huge
  for _, b in ipairs(list) do
    local d = dist(b.x, b.y, x, y)
    if d < bestDist then best, bestDist = b, d end
  end
  return best, bestDist
end

-- Built capacity per type, summed over the levels.
local function builtOf(town : integer) : {number}
  local rows = api.engine.util.town.computeActualTownBuildingCapacityPerType(town) as {{integer}}
  local out : {number} = { 0, 0, 0 }
  for i = 1, 3 do
    for _, v in ipairs(rows[i]) do out[i] = out[i] + v end
  end
  return out
end

local function cargoText(list : {any}) : string
  local parts : {string} = {}
  for _, item in ipairs(list or {}) do
    local pair = item as {any}
    local id = type(item) == "table" and pair[1] or item
    local amount = type(item) == "table" and pair[2] or 1
    parts[#parts + 1] = string.format("%s:%s", tostring(type(id) == "number" and api.res.cargoTypeRep.getName(id as integer) or id), tostring(amount))
  end
  return table.concat(parts, ",")
end

-- Everything the swap could change on a building, in one text.
local function describe(con : integer) : string
  local c = constructionOf(con)
  if not c then return string.format("con=%d GONE", con) end
  local params = c.params as {string : any}
  local text = string.format("con=%d file=%s owner=%s seed=%s paramCapacity=%s paramCargo=[%s]", con, c.fileName, ownerOf(con),
    tostring(params.seed), tostring(params.capacity), cargoText(params.cargoTypes as {any}))
  local e = c.townBuildings[1]
  if not e then return text .. " NO TOWN BUILDING" end
  local tb = townBuildingOf(e)
  local parcels : {string} = {}
  for _, p in ipairs(tb.parcels) do parcels[#parcels + 1] = tostring(p) end
  local capacityText = "none"
  if (tb.personCapacity as integer) >= 0 then
    local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
    if pc then capacityText = string.format("%s:%d", LETTER[pc.type as integer] or "?", pc.capacity) end
  end
  local stocks : {string} = {}
  if (tb.stockList as integer) >= 0 then
    local list = api.engine.getComponent(tb.stockList, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
    if list then
      for _, stock in ipairs(list.stocks) do
        stocks[#stocks + 1] = string.format("%s/%d", api.res.cargoTypeRep.getName(stock.cargoType), stock.capacity)
      end
    end
  end
  local listed = false
  for _, other in ipairs(townList(tb.town as integer)) do
    if other == e then listed = true end
  end
  return text .. string.format(" building=%d buildingOwner=%s town=%d inTownList=%s level=%d capacity=%s parcels=[%s] stocks=[%s]",
    e, ownerOf(e), tb.town, tostring(listed), tb.level, capacityText, table.concat(parcels, ","), table.concat(stocks, ","))
end

local function describeTown(town : integer) : string
  local built = builtOf(town)
  local needs = townOf(town).cargoNeeds as {{any}}
  return string.format("built R/C/I=%d/%d/%d needs R=[%s] C=[%s] I=[%s]", built[1], built[2], built[3],
    cargoText(needs[1]), cargoText(needs[2]), cargoText(needs[3]))
end

-- ---- requests (Q1, Q3, Q4) ----

-- The town's targets per type (wanted capacity x size factor), as text.
local function targetsText(town : integer) : string
  local t = townOf(town)
  local parts : {string} = {}
  for i = 1, 3 do parts[i] = string.format("%.0f", t.initialLandUseCapacities[i] * t.sizeFactors[i]) end
  return table.concat(parts, "/")
end

local function putTargetsBack(s : SeedState)
  api.cmd.sendCommand(api.cmd.makeTownSetInitialLandUseCapacitiesCmd(s.town, s.hadInitial))
end

local function sendTargets(town : integer)
  local built, sizes = builtOf(town), townOf(town).sizeFactors
  local initial : {integer} = {}
  for i = 1, 3 do initial[i] = math.floor((built[i] + GAP) / math.max(sizes[i], 0.01) + 0.5) end
  api.cmd.sendCommand(api.cmd.makeTownSetInitialLandUseCapacitiesCmd(town, initial))
end

local function addRequests(s : SeedState, label : string, x : number, y : number, con : integer, count : integer)
  s.labels[#s.labels + 1] = label
  s.results[label] = ""
  for _ = 1, count do s.queue[#s.queue + 1] = { label = label, x = x, y = y, con = con } end
end

-- The town's buildings not known yet; they are known afterwards.
local function newBuildings(s : SeedState) : {SeedState.Building}
  local out : {SeedState.Building} = {}
  for _, e in ipairs(townList(s.town)) do
    local key = tostring(e)
    if not s.known[key] then
      s.known[key] = true
      local b = readBuilding(e)
      if b then out[#out + 1] = b end
    end
  end
  return out
end

local function sendRequest(s : SeedState, now : number)
  local r = table.remove(s.queue, 1)
  for _, b in ipairs(newBuildings(s)) do
    say("LATE a building of an earlier request: %s at=(%.0f,%.0f)", LETTER[b.landUse], b.x, b.y)
  end
  if townOf(s.town).developmentActive then say("WARN the town's development is on: another mod interferes, the results are not clean") end
  local near, d = nearestOf(readTown(s.town), r.x, r.y)
  r.nearest = LETTER[near.landUse]
  r.sentMs = now
  s.req = r
  say("%s REQUEST at=(%.0f,%.0f) nearest town building: %s con=%d %.0fm%s, targets R/C/I before=%s", r.label, r.x, r.y, r.nearest,
    near.con, d, near.con == r.con and " (the swapped one)" or "", targetsText(s.town))
  sendTargets(s.town)
  api.cmd.sendCommand(api.cmd.makeTownDevelopAtCmd(api.type.Vec2f.new(r.x, r.y), false, true))
  sendTargets(s.town)   -- each request resets the targets, so they are queued again behind it (docs/api/towns.md)
end

-- Runs the queue; true when it is empty and the last result is in.
local function runQueue(s : SeedState, now : number) : boolean
  local r = s.req
  if r then
    local fresh = newBuildings(s)
    local waited = (now - r.sentMs) / dayMs()
    if not r.targetsRead then
      r.targetsRead = true
      say("%s TARGETS during the request=%s (built + %d, set by the test)", r.label, targetsText(s.town), GAP)
    end
    if #fresh == 0 and waited < TIMEOUT_DAYS then return false end
    for _, b in ipairs(fresh) do
      say("%s RESULT %s (nearest town building was %s) landed %.0fm from the request, after %.2f days", r.label, LETTER[b.landUse],
        r.nearest, dist(b.x, b.y, r.x, r.y), waited)
      s.results[r.label] = s.results[r.label] .. LETTER[b.landUse]
    end
    if #fresh == 0 then
      say("%s RESULT nothing new (an upgrade, or no free plot)", r.label)
      s.results[r.label] = s.results[r.label] .. "-"
    end
    say("%s TARGETS after=%s, original ones put back", r.label, targetsText(s.town))
    putTargetsBack(s)
    s.req = nil
    s.nextMs = now + SETTLE_DAYS * dayMs()
    return false
  end
  if #s.queue == 0 then return true end
  sendRequest(s, now)
  return false
end

-- ---- Q1: the placed buildings ----

-- The latest placed construction of ours with this name, nil when there is none.
local function placed(name : string) : integer, Engine.Component.Construction
  local wanted = api.res.constructionRep.find(MOD_ID .. "::/depot_test/" .. name .. ".con")
  local best : integer = -1
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local industry = api.engine.getComponent(e, api.type.ComponentType.INDUSTRY) as Engine.Component.Industry
    local con = industry.construction as integer
    local c = constructionOf(con)
    if c and con > best and api.res.constructionRep.find(c.fileName) == wanted then best = con end
  end, api.type.ComponentType.INDUSTRY)
  if best < 0 then return nil, nil end
  return best, constructionOf(best)
end

local function waitFor(s : SeedState, now : number, text : string)
  s.nextMs = now + dayMs()
  if s.lastWait ~= text then
    s.lastWait = text
    say("PLACE %s", text)
  end
end

local function runPlace(s : SeedState, now : number)
  local all : {SeedState.Building} = {}
  local townOfCon : {integer : integer} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local b = readBuilding(e)
    if b then
      all[#all + 1] = b
      townOfCon[b.con] = townBuildingOf(e).town as integer
    end
  end, api.type.ComponentType.TOWN_BUILDING)

  local town : integer = nil
  local found : {SeedState.Request} = {}
  for _, name in ipairs({ "depot", "market" }) do
    local con, c = placed(name)
    if not con then
      waitFor(s, now, string.format("waiting: place a test %s at a road, %d-%dm from the nearest town building, which must be a home", name, PLACE_MIN, PLACE_MAX))
      return
    end
    local x, y = c.transf[13], c.transf[14]
    local near, d = nearestOf(all, x, y)
    if near == nil or near.landUse ~= 0 or d < PLACE_MIN or d > PLACE_MAX then
      waitFor(s, now, string.format("the %s does not fit: nearest town building is %s at %.0fm, needs a home (R) at %d-%dm. Remove it and place it again",
        name, near and LETTER[near.landUse] or "none", d, PLACE_MIN, PLACE_MAX))
      return
    end
    if town and townOfCon[near.con] ~= town then
      waitFor(s, now, "the depot and the market are at different towns: put both at the same one")
      return
    end
    town = townOfCon[near.con]
    found[#found + 1] = { label = "Q1 " .. name, x = x, y = y, con = con }
    say("PLACE %s con=%d at=(%.0f,%.0f), nearest town building R at %.0fm", name, con, x, y, d)
  end

  s.town = town
  local comp = townOf(town)
  s.hadDevelopment = comp.developmentActive
  s.hadInitial = { comp.initialLandUseCapacities[1], comp.initialLandUseCapacities[2], comp.initialLandUseCapacities[3] }
  api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(town, false))
  for _, e in ipairs(townList(town)) do s.known[tostring(e)] = true end
  say("START town=%s (%d) buildings=%d %s", api.engine.util.getEntityName(town), town, #townList(town), describeTown(town))
  for _, r in ipairs(found) do
    addRequests(s, r.label, r.x, r.y, r.con, Q1_REQUESTS)
    s.used[#s.used + 1] = { x = r.x, y = r.y }
  end
  s.phase = "q1"
  s.nextMs = now + dayMs()
end

-- ---- Q2: the swaps ----

-- A level 1 file of the wanted type with the plot size and era of this one, nil when there is none.
local function matchingFile(fileName : string, landUse : integer) : string
  local own = api.res.constructionRep.get(api.res.constructionRep.find(fileName))
  local size = own.townBuildingParams.parcelSize
  local best : string = nil
  for id, name in pairs(api.res.constructionRep.getAll(true)) do
    if name:find("buildings/", 1, true) then
      local desc = api.res.constructionRep.get(id as integer)
      local p = desc.townBuildingParams
      if p.level == 1 and (p.landUseType as integer) == landUse and p.parcelSize.x == size.x and p.parcelSize.y == size.y
        and desc.availability.yearFrom == own.availability.yearFrom and desc.availability.yearTo == own.availability.yearTo
        and (best == nil or name < best) then best = name end
    end
  end
  return best
end

-- A level 1 home and a road spot whose nearest building is that home, with the next building as much farther away as possible.
-- strict: at most 4 buildings within 100 m (the edge test got a new building from every such spot) and no building of the wanted
-- type closer than 60 m more than the home.
local function chooseHome(s : SeedState, seed : SeedState.Seed, strict : boolean) : boolean
  local list = readTown(s.town)
  local spots : {SeedState.Point} = {}
  local seen : {integer : boolean} = {}
  local stride = math.max(1, math.floor(#list / 100)) as integer
  for i = 1, #list, stride do
    local at = api.type.Vec2f.new(list[i].x, list[i].y)
    for _, e in ipairs(api.engine.util.octree.findEntitiesInCircle(at, 250, api.type.ComponentType.BASE_EDGE)) do
      local id = e as integer
      if not seen[id] then
        seen[id] = true
        if api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET) then
          local edge = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
          spots[#spots + 1] = { x = (edge.position0.x + edge.position1.x) / 2, y = (edge.position0.y + edge.position1.y) / 2 }
        end
      end
    end
  end
  local best : SeedState.Building = nil
  local bestSpot : SeedState.Point = nil
  local bestMargin : number = 0
  for _, p in ipairs(spots) do
    local free = true
    for _, u in ipairs(s.used) do
      if dist(u.x, u.y, p.x, p.y) < (strict and 250 or 120) then free = false end
    end
    if free then
      local home, d1 = nearestOf(list, p.x, p.y)
      local second, wanted : number, number = math.huge, math.huge
      local near = 0
      for _, b in ipairs(list) do
        local d = dist(b.x, b.y, p.x, p.y)
        if b.con ~= home.con and d < second then second = d end
        if b.landUse == seed.landUse and d < wanted then wanted = d end
        if d <= 100 then near = near + 1 end
      end
      local margin = second - d1
      if home.landUse == 0 and home.level == 1 and d1 <= 150 and margin > bestMargin
        and (not strict or (near <= 4 and wanted - d1 >= 60)) then
        best, bestSpot, bestMargin = home, p, margin
      end
    end
  end
  if not best then return false end
  local file = matchingFile(constructionOf(best.con).fileName, seed.landUse)
  if not file then
    say("%s no %s file of the same plot size and era for %s", seed.name, LETTER[seed.landUse], constructionOf(best.con).fileName)
    return false
  end
  seed.con, seed.x, seed.y, seed.px, seed.py, seed.file = best.con, best.x, best.y, bestSpot.x, bestSpot.y, file
  s.used[#s.used + 1] = bestSpot
  say("%s HOME con=%d, request spot (%.0f,%.0f), next building %.0fm farther than it, %s", seed.name, best.con, bestSpot.x, bestSpot.y,
    bestMargin, strict and "edge spot" or "LOOSE spot (no edge spot left)")
  return true
end

local function makeProposal(s : SeedState, seed : SeedState.Seed) : Proposal
  -- refreshConstruction drops the last extension of the name, so it needs ".con.lua" (docs/api/builder-proposals.md).
  if not seed.replace then return api.engine.util.proposal.refreshConstruction(seed.con, seed.file .. ".lua") end
  -- The building's own params, with the cargo needs of the new type (refreshConstruction cannot change them).
  local params = constructionOf(seed.con).params as {string : any}
  local needs : {{any}} = {}
  for _, need in ipairs(townOf(s.town).cargoNeeds[seed.landUse + 1]) do needs[#needs + 1] = { api.res.cargoTypeRep.getName(need[1]), need[2] } end   -- names, not ids
  params.cargoTypes = needs
  return api.engine.util.proposal.createProposalReplaceConstruction(seed.con, params as table, seed.file)
end

local function nextSeed(s : SeedState)
  s.seedIndex = s.seedIndex + 1
  s.phase = "swap"
end

local function runSwap(s : SeedState, now : number)
  local seed = s.seeds[s.seedIndex]
  if not seed then
    for _, done in ipairs(s.seeds) do
      if done.ok then
        say("%s LATER %s", done.name, describe(done.con))
        addRequests(s, "Q3 " .. done.name:sub(4), done.px, done.py, done.con, Q3_REQUESTS)
      end
    end
    s.phase = "q3"
    return
  end
  if not (chooseHome(s, seed, true) or chooseHome(s, seed, false)) then
    say("%s SKIPPED no home fits", seed.name)
    nextSeed(s)
    return
  end
  say("%s BEFORE %s", seed.name, describe(seed.con))
  say("%s BEFORE town %s", seed.name, describeTown(s.town))
  if not s.homesBefore then s.homesBefore = builtOf(s.town)[1] end
  seed.balance = balance()
  seed.sentMs = now
  say("%s SEND file=%s playerInitiated=%s balance=%s", seed.name, seed.file, tostring(seed.playerInitiated), tostring(seed.balance))
  -- These calls are what is being tested: one that throws must not stop the other swaps.
  local ok, err = pcall(function() : string
    api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(makeProposal(s, seed), nil, true, seed.playerInitiated))
    return ""
  end)
  if not ok then
    say("%s FAILED the call threw: %s", seed.name, tostring(err))
    nextSeed(s)
    return
  end
  s.phase = "swapping"
  s.nextMs = now + 1   -- from here every update, so the balance is read right before and after the change
end

-- The construction standing at a point, -1 when there is none.
local function constructionAt(x : number, y : number) : integer
  local out : integer = -1
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    local c = constructionOf(e as integer)
    if c and dist(c.transf[13], c.transf[14], x, y) < 2 then out = e as integer end
  end, api.type.ComponentType.CONSTRUCTION)
  return out
end

local function runSwapping(s : SeedState, now : number)
  local seed = s.seeds[s.seedIndex]
  s.nextMs = now + 1
  local money = balance()
  local c = constructionOf(seed.con)
  if c and api.res.constructionRep.find(c.fileName) ~= api.res.constructionRep.find(seed.file) then
    seed.balance = money
    if now - seed.sentMs < SWAP_TIMEOUT_DAYS * dayMs() then return end
    say("%s FAILED unchanged after %d days: %s", seed.name, SWAP_TIMEOUT_DAYS, describe(seed.con))
    nextSeed(s)
    local state = api.engine.util.proposal.makeProposalData(makeProposal(s, seed)).errorState
    say("%s ERRORS critical=%s messages=[%s] warnings=[%s]", seed.name, tostring(state.critical), table.concat(state.messages, "; "), table.concat(state.warnings, "; "))
    return
  end
  if not c then
    local other = constructionAt(seed.x, seed.y)
    say("%s the construction id changed: %d -> %d (-1: nothing stands there)", seed.name, seed.con, other)
    seed.con = other
  end
  say("%s AFTER %s", seed.name, describe(seed.con))
  say("%s AFTER town %s", seed.name, describeTown(s.town))
  say("%s AFTER balance %s -> %s (change %s)", seed.name, tostring(seed.balance), tostring(money),
    money and seed.balance and tostring(money - seed.balance) or "?")
  local after = constructionOf(seed.con)
  local building = after and after.townBuildings[1] and readBuilding(after.townBuildings[1])
  local inTown = building ~= nil and (townBuildingOf(after.townBuildings[1]).town as integer) == s.town
  seed.ok = inTown and building.landUse == seed.landUse
  say("%s %s", seed.name, seed.ok and "WORKED (right type, still in the town)" or "FAILED (see AFTER)")
  for _, e in ipairs(townList(s.town)) do s.known[tostring(e)] = true end   -- a new id of the swapped building is not a result
  nextSeed(s)
  s.nextMs = now + dayMs()
end

-- ---- Q4: save, restart, load ----

-- The address of a C function is the same in all script copies of one game process and differs in the next process.
local function processToken() : string
  return tostring(os.clock)
end

local function restarted(s : SeedState) : boolean
  if os.clock() < s.clock then return true end
  return processToken() ~= s.token and not s.tokenUnusable
end

-- The town on its own for LIVE_DAYS, then the comparison.
local function startLive(s : SeedState, now : number)
  s.phase = "live"
  s.nextMs = now + LIVE_DAYS * dayMs()
  putTargetsBack(s)
  api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(s.town, true))
  say("LIVE development on for %d days. Before: homes capacity before the swaps=%s, %s", LIVE_DAYS, tostring(s.homesBefore), describeTown(s.town))
end

local function endLive(s : SeedState)
  api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(s.town, false))
  local count : {integer : integer} = { [0] = 0, [1] = 0, [2] = 0 }
  for _, b in ipairs(newBuildings(s)) do
    count[b.landUse] = count[b.landUse] + 1
    say("LIVE NEW %s con=%d at=(%.0f,%.0f)", LETTER[b.landUse], b.con, b.x, b.y)
  end
  say("LIVE after: new buildings R/C/I=%d/%d/%d targets R/C/I=%s, %s", count[0], count[1], count[2], targetsText(s.town), describeTown(s.town))
  for _, seed in ipairs(s.seeds) do
    if seed.ok then
      local c = constructionOf(seed.con)
      local b = c and c.townBuildings[1] and readBuilding(c.townBuildings[1])
      seed.saved = describe(seed.con)
      say("LIVE %s %s: %s", seed.name:sub(4), b and b.landUse == seed.landUse and "STILL THERE with its new type" or "LOST", seed.saved)
    end
  end
end

local function noteProcess(s : SeedState)
  if s.token and s.token ~= processToken() and os.clock() >= s.clock then s.tokenUnusable = true end   -- differs per copy: only the clock is used
  s.token = processToken()
  s.clock = os.clock()
end

local function summary(s : SeedState)
  for _, label in ipairs(s.labels) do say("SUMMARY %s: new buildings %s (- = nothing new)", label, s.results[label]) end
  for _, seed in ipairs(s.seeds) do say("SUMMARY %s: %s", seed.name, seed.ok and "worked" or "did not work") end
end

local function runSave(s : SeedState, now : number)
  if not restarted(s) then noteProcess(s); return end
  say("Q4 the game was restarted, comparing")
  for _, seed in ipairs(s.seeds) do
    if seed.ok then
      local text = describe(seed.con)
      say("Q4 %s %s", seed.name:sub(4), text == seed.saved and "SAME after loading" or "CHANGED after loading")
      if text ~= seed.saved then say("Q4 %s was: %s", seed.name:sub(4), seed.saved) end
      say("Q4 %s now: %s", seed.name:sub(4), text)
      addRequests(s, "Q4 " .. seed.name:sub(4), seed.px, seed.py, seed.con, 1)
    end
  end
  s.phase = "q4"
  s.nextMs = now + dayMs()
end

local function step(s : SeedState, now : number)
  if s.phase ~= "save" then noteProcess(s) end   -- all copies are seen before SAVE, so tokenUnusable is right by then
  if s.phase == "place" then runPlace(s, now)
  elseif s.phase == "q1" then
    if runQueue(s, now) then s.phase = "swap" end
  elseif s.phase == "swap" then runSwap(s, now)
  elseif s.phase == "swapping" then runSwapping(s, now)
  elseif s.phase == "q3" then
    if runQueue(s, now) then startLive(s, now) end
  elseif s.phase == "live" then
    endLive(s)
    summary(s)
    s.phase = "save"
    noteProcess(s)
    say("PART 1 done after %.0f game days. Now save, quit the game completely, start it again and load that save", (now - s.startMs) / dayMs())
  elseif s.phase == "save" then runSave(s, now)
  elseif s.phase == "q4" then
    if not runQueue(s, now) then return end
    summary(s)
    putTargetsBack(s)
    api.cmd.sendCommand(api.cmd.makeTownSetDevelopmentActiveCmd(s.town, s.hadDevelopment))
    s.phase = "done"
    say("done")
  end
end

local function newState(now : number) : SeedState
  local function seed(name : string, landUse : integer, replace : boolean, playerInitiated : boolean) : SeedState.Seed
    return { name = "Q2 " .. name, landUse = landUse, replace = replace, playerInitiated = playerInitiated, ok = false }
  end
  return { phase = "place", nextMs = 0, startMs = now, known = {}, queue = {}, seedIndex = 1, used = {}, results = {}, labels = {},
    seeds = { seed("shop-refresh", 1, false, false), seed("industry-refresh", 2, false, true),
      seed("shop-replace", 1, true, true), seed("industry-replace", 2, true, false) } }
end

local ret : GameScript<SeedState> = {
  update = function(_userParams : table, state : GameScriptState<SeedState>, dt : number) : any
    if dt == 0.0 then return end
    -- The state is shared by all copies of this module: whoever finds the time reached moves it on first, the others skip.
    local s = state:get()
    local now = gameTimeMs()
    if s == nil or s.phase == nil then s = newState(now) end
    if s.phase == "done" or now < s.nextMs then return end
    s.nextMs = now + STEP_DAYS * dayMs()
    state:set(s)
    local ok, err = pcall(function() : string step(s, now); return "" end)
    if not ok then
      say("PROBLEM in %s, the test stops: %s", s.phase, tostring(err))
      s.phase = "done"
    end
    state:set(s)
  end,
}

return ret
