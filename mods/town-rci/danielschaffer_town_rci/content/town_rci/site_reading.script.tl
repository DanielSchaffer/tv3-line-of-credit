-- ENGINE: the site-reading test build (never merged). Read only: it sends no command. Log prefix TSITE.
-- Picks one town (most industrial cargo supplied, else most industry buildings in a freight catchment) and takes
-- READINGS readings, one every READ_DAYS game days. The first and last are full (settings, noise and pollution at
-- buildings and at possible sites, what is near a site, stations and their lines, industry and shop buildings, cost);
-- the others read only the industry and shop buildings. Deliveries are counted from OnCalcTicketPrice.
-- Pure part: site_reading.tl. State is shared by the copies of the script, so each reading is gated by saved state.
local site = ug_require "danielschaffer_town_rci::/town_rci/site_reading.tl" as SiteReading
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil
local emission_config = ug_require "::/game_mechanics/emission/emission_config.tl" as SiteReadingEmissionConfig

local READ_DAYS <const> = 7
local READINGS <const> = 8
local STATION_MARGIN <const> = 400     -- stations are searched this far beyond the town's farthest building
local SITE_OFFSET <const> = 20         -- metres from a street segment's middle to a possible site
local SITE_CLEAR <const> = 15          -- a possible site has no town building this close
local SITE_MAX <const> = 300
local NEAR_RADII <const> = { 150, 300 }
local DETAIL <const> = 4               -- quietest, spread and loudest sites logged in detail
local SAMPLE_IN <const> = 6            -- buildings listed per type inside and outside freight catchments
local SAMPLE_OUT <const> = 3
local FATAL_PROBLEMS <const> = { "NO_PATH", "ZERO_OR_ONE_STATION", "INCOMPATIBLE_STATIONS" }
local MODES <const> = { "BUS", "TRUCK", "TRAM", "ELECTRIC_TRAM", "TRAIN", "ELECTRIC_TRAIN", "SHIP", "SMALL_SHIP", "AIRCRAFT", "SMALL_AIRCRAFT", "HELICOPTER" }

local subscribed = false
local nextStepMs : number = 0
local clock : function() : number = (os ~= nil and os.clock) or function() : number return 0 end

local function say(fmt : string, ...: any)
  print(site.PREFIX .. " " .. string.format(fmt, ...))
end

local function guarded(what : string, fn : function())
  local ok, err = pcall(fn as function() : string)
  if not ok then say("ERROR %s: %s", what, tostring(err)) end
end

local function yesNo(b : boolean) : string return b and "yes" or "no" end

-- Runs one kind of reading, logs what it cost and returns whether it succeeded.
local function timed(what : string, fn : function() : integer) : boolean
  local started = clock()
  local ok, n = pcall(fn)
  if not ok then say("ERROR %s: %s", what, tostring(n)); return false end
  say("COST %s: %.1f ms for %d", what, (clock() - started) * 1000, n as integer)
  return true
end

local function gameTimeMs() : number
  return (api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime).gameTime
end

local function cargoName(id : integer) : string
  return api.res.cargoTypeRep.get(id as CargoTypeId).name
end

-- Every town building of every town, with its position, type and capacity.
local function readBuildings() : {SiteReadingBuilding}
  local out : {SiteReadingBuilding} = {}
  for town, list in pairs(api.engine.system.townBuildingSystem.getTown2BuildingMap()) do
    for _, b in ipairs(list) do
      local tb = api.engine.getComponent(b, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
      local pc = api.engine.getComponent(tb.personCapacity, api.type.ComponentType.PERSON_CAPACITY) as Engine.Component.PersonCapacity
      local at = entity_util.getPosition(b)
      if pc ~= nil and at ~= nil then
        out[#out + 1] = { id = b as integer, town = town as integer, x = at.x, y = at.y, type = pc.type as integer, capacity = pc.capacity }
      end
    end
  end
  table.sort(out, function(a : SiteReadingBuilding, b : SiteReadingBuilding) : boolean return a.id < b.id end)
  return out
end

local function townsBuildings(all : {SiteReadingBuilding}, town : integer) : {SiteReadingBuilding}
  local out : {SiteReadingBuilding} = {}
  for _, b in ipairs(all) do
    if b.town == town then out[#out + 1] = b end
  end
  return out
end

-- The town's centre and the distance of its farthest building from it.
local function extent(town : integer, buildings : {SiteReadingBuilding}) : number, number, number
  local c = entity_util.getPosition(town as Engine.Entity)
  local far = 0.0
  for _, b in ipairs(buildings) do far = math.max(far, math.sqrt((b.x - c.x) ^ 2 + (b.y - c.y) ^ 2)) end
  return c.x, c.y, far
end

local function stationsAround(x : number, y : number, radius : number) : {integer}
  local out : {integer} = {}
  for _, st in ipairs(api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(x, y), radius, api.type.ComponentType.STATION)) do
    out[#out + 1] = st as integer
  end
  table.sort(out)
  return out
end

local function catchables(station : integer, cargo : boolean) : {integer : boolean}
  local member : {integer : boolean} = {}
  for _, e in ipairs(api.engine.system.catchmentAreaSystem.getStationCatchables(station as Engine.Entity, cargo)) do member[e as integer] = true end
  return member
end

-- Per building of the town: the stations whose cargo catchment holds it (by the building or its stock list).
local function freightCatchment(buildings : {SiteReadingBuilding}, stations : {integer}) : {integer : {integer}}
  local byBuilding : {integer : {integer}} = {}
  local listOf : {integer : integer} = {}
  for _, b in ipairs(buildings) do
    local tb = api.engine.getComponent(b.id as Engine.Entity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
    listOf[b.id] = tb.stockList as integer
  end
  for _, st in ipairs(stations) do
    local member = catchables(st, true)
    for _, b in ipairs(buildings) do
      if member[b.id] or member[listOf[b.id]] then
        byBuilding[b.id] = byBuilding[b.id] or {}
        table.insert(byBuilding[b.id], st)
      end
    end
  end
  return byBuilding
end

local function supply(town : integer, landUse : LandUseType) : {CargoTypeId : {number, number, integer}}
  return api.engine.system.townBuildingSystem.getCargoSupplyAndLimit(town as Engine.Entity, landUse)
end

local function supplySum(town : integer, landUse : LandUseType) : number, string
  local sum = 0.0
  local parts : {string} = {}
  for cargo, row in pairs(supply(town, landUse)) do
    sum = sum + row[1]
    parts[#parts + 1] = string.format("%s=%.0f/%.0f", cargoName(cargo as integer), row[1], row[2])
  end
  table.sort(parts)
  return sum, #parts > 0 and table.concat(parts, ",") or "none"
end

-- The town to read, and why: most industrial cargo supplied, then industry buildings in a freight catchment, then
-- shop cargo supplied.
local function pickTown() : integer
  local all = readBuildings()
  local towns : {integer} = {}
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity) towns[#towns + 1] = e as integer end, api.type.ComponentType.TOWN)
  local rank : {integer : {number}} = {}
  for _, town in ipairs(towns) do
    local mine = townsBuildings(all, town)
    local x, y, far = extent(town, mine)
    local caught = freightCatchment(mine, stationsAround(x, y, far + STATION_MARGIN))
    local industry = 0
    for _, b in ipairs(mine) do
      if b.type == 2 and caught[b.id] then industry = industry + 1 end
    end
    local industrial = supplySum(town, api.type["enum"].LandUseType.INDUSTRIAL)
    local commercial = supplySum(town, api.type["enum"].LandUseType.COMMERCIAL)
    rank[town] = { industrial, industry, commercial }
  end
  table.sort(towns, function(a : integer, b : integer) : boolean
    for i = 1, 3 do
      if rank[a][i] ~= rank[b][i] then return rank[a][i] > rank[b][i] end
    end
    return a < b
  end)
  for i = 1, math.min(5, #towns) do
    local t = towns[i]
    say("TOWN %s town=%d name=%s industrialSupply=%.0f industryBuildingsInFreightCatchment=%d commercialSupply=%.0f",
      i == 1 and "picked" or "other", t, api.engine.util.getEntityName(t as Engine.Entity), rank[t][1], rank[t][2] as integer, rank[t][3])
  end
  return towns[1] or -1
end

local function emission(x : number, y : number, average : boolean, pollution : boolean) : number
  local kind = pollution and api.type.EmissionGrid.Type.Pollution or api.type.EmissionGrid.Type.Noise
  return api.engine.system.emissionGridSystem.getInterpolatedEmission(api.type.Vec2f.new(x, y), average, kind)
end

local record Sound
  noiseAvg : number
  noiseNow : number
  pollAvg : number
  pollNow : number
end

local METRICS <const> = { "noiseAvg", "noiseNow", "pollAvg", "pollNow" }

-- The four values at a point in dB, as the game's windows convert them. No emission at all counts as 0 dB.
local function sound(x : number, y : number, zeros : {string : integer}) : Sound
  local function db(key : string, average : boolean, pollution : boolean) : number
    local power = emission(x, y, average, pollution)
    if power <= 0 then zeros[key] = (zeros[key] or 0) + 1; return 0 end
    return api.util.powerToDecibel(power)
  end
  return { noiseAvg = db("noiseAvg", true, false), noiseNow = db("noiseNow", false, false),
    pollAvg = db("pollAvg", true, true), pollNow = db("pollNow", false, true) }
end

local function valueOf(s : Sound, key : string) : number
  return (s as {string : number})[key]
end

local function soundStats(at : string, sounds : {Sound}, zeros : {string : integer})
  for _, key in ipairs(METRICS) do
    local values : {number} = {}
    for i, s in ipairs(sounds) do values[i] = valueOf(s, key) end
    say("NOISE at=%s metric=%s %s noEmission=%d", at, key, site.formatStats(site.stats(values)), zeros[key] or 0)
  end
end

local function level(db : number) : integer
  return site.overlayLevel(db, emission_config.noiseLowerBoundDB, emission_config.noiseUpperBoundDB, emission_config.noiseNumSteps)
end

-- What the player's settings say for this town, and the town-wide figures the ratings use.
local function logSettings(town : integer)
  local state = town_util.externalGetTownState(town as Engine.Entity) as TownState
  local e = town as Engine.Entity
  local noise = town_util.getRatingSensitivity(state, "noise")
  local pollution = town_util.getRatingSensitivity(state, "pollution")
  local function shift(s : number) : string return s > 0 and string.format("%.1f", 10 * math.log(s) / math.log(10)) or "off" end
  say("SETTINGS town=%d noiseSensitivity=%s(shift %s dB) pollutionSensitivity=%s(shift %s dB) trafficSensitivity=%s townOverride=%s",
    town, tostring(noise), shift(noise), tostring(pollution), shift(pollution),
    tostring(town_util.getRatingSensitivity(state, "traffic_congestion")), yesNo(state.ratingSensitivity ~= nil))
  local db = api.engine.util.town.getTownEmissionDB(e)
  local function rating(name : string) : string
    local r = (state.cachedRatings or {})[name]
    return r and tostring(r.value) or "none"
  end
  say("TOWNRATING town=%d getTownEmissionDB noise=%.1f pollution=%.1f cachedRating noise=%s pollution=%s", town, db.noise, db.pollution,
    rating("noise"), rating("pollution"))
end

-- Street segments within `radius` of the point.
local function segmentsAround(x : number, y : number, radius : number) : {SiteReadingSegment}
  local out : {SiteReadingSegment} = {}
  for _, e in ipairs(api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(x, y), radius, api.type.ComponentType.BASE_EDGE)) do
    if api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
      local edge = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
      out[#out + 1] = { edge = e as integer, x0 = edge.position0.x, y0 = edge.position0.y, x1 = edge.position1.x, y1 = edge.position1.y }
    end
  end
  table.sort(out, function(a : SiteReadingSegment, b : SiteReadingSegment) : boolean return a.edge < b.edge end)
  return out
end

-- Stations the game's catchment says can be reached from a street segment, with the number it gives for each.
local function stationsByStreet() : {integer : {integer : number}}
  local out : {integer : {integer : number}} = {}
  for edgeId, list in pairs(api.engine.system.catchmentAreaSystem.getEdge2stationsMap()) do
    local street = edgeId.entity as integer
    out[street] = out[street] or {}
    for _, row in ipairs(list) do
      local st, v = row[1] as integer, row[2] as number
      out[street][st] = out[street][st] and math.min(out[street][st], v) or v
    end
  end
  return out
end

local record LineInfo
  id : integer
  working : boolean
  passengers : boolean
  freight : boolean
  text : string
end

local function lineProblems() : {integer : {integer}}
  local out : {integer : {integer}} = {}
  for _, row in ipairs(api.engine.util.line.getLineProblems()) do
    local line = row[1] as integer
    out[line] = out[line] or {}
    table.insert(out[line], row[2] as integer)
  end
  return out
end

local function readLine(id : integer, problems : {integer : {integer}}) : LineInfo
  local e = id as Engine.Entity
  local comp = api.engine.getComponent(e, api.type.ComponentType.LINE) as Engine.Component.Line
  local modes : {string} = {}
  local mode = api.type["enum"].TransportMode as {string : integer}
  local used = comp.vehicleInfo.transportModes as {integer : boolean}
  for _, name in ipairs(MODES) do
    if used[mode[name]] then modes[#modes + 1] = name end
  end
  local vehicles, running = 0, 0
  for _, v in ipairs(api.engine.system.transportVehicleSystem.getLineVehicles(e)) do
    local tv = api.engine.getComponent(v, api.type.ComponentType.TRANSPORT_VEHICLE) as Engine.Component.TransportVehicle
    vehicles = vehicles + 1
    if not tv.userStopped then running = running + 1 end
  end
  local found : {string} = {}
  local fatal = false
  local problem = api.type["enum"].LineProblem as {string : integer}
  for _, p in ipairs(problems[id] or {}) do
    found[#found + 1] = tostring(p)
    for _, name in ipairs(FATAL_PROBLEMS) do
      if problem[name] == p then fatal = true end
    end
  end
  local paxId = api.res.cargoTypeRep.getPassengerCargoTypeId() as integer
  local carries : {string} = {}
  local passengers, freight = false, false
  for key, u in pairs(api.engine.util.line.getLineCapacityUsages(e, false)) do
    local cargo = (key as integer) - 1       -- the table is keyed from 1, cargo type ids from 0
    if u.capacity > 0 then
      if cargo == paxId then passengers = true else freight = true end
      carries[#carries + 1] = string.format("%s:%s/%s", cargoName(cargo), tostring(u.used), tostring(u.capacity))
    end
  end
  table.sort(carries)
  local working = #comp.stops >= 2 and running > 0 and not fatal
  return {
    id = id, working = working, passengers = passengers, freight = freight,
    text = string.format("line=%d name=%s modes=%s stops=%d vehicles=%d running=%d problems=%s working=%s carries=%s", id,
      api.engine.util.getEntityName(e), table.concat(modes, "+"), #comp.stops, vehicles, running,
      #found > 0 and table.concat(found, "+") or "none", yesNo(working), #carries > 0 and table.concat(carries, ",") or "nothing"),
  }
end

local record Stop
  id : integer
  x : number
  y : number
  passengerStop : boolean   -- it has passenger terminal capacity
  paxLine : boolean         -- a working line carrying passengers stops here
  freightLine : boolean     -- a working line carrying freight stops here
end

-- Every station around the town with its lines, logged, and what each catches of the town's buildings.
local function readStations(town : integer, cx : number, cy : number, stations : {integer}, buildings : {SiteReadingBuilding}) : {Stop}
  local out : {Stop} = {}
  local lines : {integer : LineInfo} = {}
  local problems = lineProblems()
  for _, st in ipairs(stations) do
    local e = st as Engine.Entity
    local at = entity_util.getPosition(e)
    local stop : Stop = { id = st, x = at.x, y = at.y, paxLine = false, freightLine = false,
      passengerStop = api.engine.util.station.calculateStationUsage(e).terminalCapacity > 0 }
    local ids : {string} = {}
    local seen : {integer : boolean} = {}
    for _, ls in ipairs(api.engine.system.lineSystem.getLineStopsForStation(e)) do
      local id = ls[1] as integer
      if not seen[id] then
        seen[id] = true
        lines[id] = lines[id] or readLine(id, problems)
        if lines[id].working then
          stop.paxLine = stop.paxLine or lines[id].passengers
          stop.freightLine = stop.freightLine or lines[id].freight
        end
        ids[#ids + 1] = tostring(id)
      end
    end
    local function caught(cargo : boolean) : string
      local member = catchables(st, cargo)
      local n : {integer} = { 0, 0, 0 }
      for _, b in ipairs(buildings) do
        local tb = api.engine.getComponent(b.id as Engine.Entity, api.type.ComponentType.TOWN_BUILDING) as Engine.Component.TownBuilding
        if member[b.id] or member[tb.stockList as integer] then n[b.type + 1] = n[b.type + 1] + 1 end
      end
      return string.format("%d/%d/%d", n[1], n[2], n[3])
    end
    say("STATION town=%d station=%d name=%s dx=%.0f dy=%.0f passengerTerminals=%s workingPassengerLine=%s workingFreightLine=%s cargoCatches(homes/shops/industry)=%s passengerCatches=%s lines=%s",
      town, st, api.engine.util.getEntityName(e), at.x - cx, at.y - cy, yesNo(stop.passengerStop), yesNo(stop.paxLine), yesNo(stop.freightLine),
      caught(true), caught(false), #ids > 0 and table.concat(ids, ",") or "none")
    out[#out + 1] = stop
  end
  local ids : {integer} = {}
  for id, _ in pairs(lines) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do say("LINE %s", lines[id].text) end
  return out
end

-- Noise and pollution, what is near a site, and the stations.
local function readSites(town : integer, all : {SiteReadingBuilding}, buildings : {SiteReadingBuilding}, cx : number, cy : number, far : number)
  local sounds : {Sound} = {}
  timed("noise+pollution at buildings (4 values each)", function() : integer
    local zeros : {string : integer} = {}
    for i, b in ipairs(buildings) do sounds[i] = sound(b.x, b.y, zeros) end
    soundStats("buildings", sounds, zeros)
    for t = 0, 2 do
      local values : {number} = {}
      for i, b in ipairs(buildings) do
        if b.type == t then values[#values + 1] = sounds[i].noiseAvg end
      end
      say("NOISE at=%s-buildings metric=noiseAvg %s", site.TYPES[t + 1], site.formatStats(site.stats(values)))
    end
    return #buildings
  end)

  local segments : {SiteReadingSegment} = {}
  timed("street segments in the town", function() : integer
    segments = segmentsAround(cx, cy, far + 50)
    return #segments
  end)
  local sites : {SiteReadingSite} = {}
  timed("possible sites (no engine calls)", function() : integer
    sites = site.sites(segments, all, SITE_OFFSET, SITE_CLEAR, SITE_MAX)
    return #sites
  end)

  local siteSounds : {Sound} = {}
  local order : {integer} = {}
  timed("noise+pollution at sites (4 values each)", function() : integer
    local zeros : {string : integer} = {}
    for i, s in ipairs(sites) do siteSounds[i] = sound(s.x, s.y, zeros); order[i] = i end
    soundStats("sites", siteSounds, zeros)
    return #sites
  end)
  table.sort(order, function(a : integer, b : integer) : boolean
    if siteSounds[a].noiseAvg ~= siteSounds[b].noiseAvg then return siteSounds[a].noiseAvg < siteSounds[b].noiseAvg end
    return a < b
  end)

  local stations : {integer} = stationsAround(cx, cy, far + STATION_MARGIN)
  local stops : {Stop} = {}
  timed("stations with their lines and catchments", function() : integer
    stops = readStations(town, cx, cy, stations, buildings)
    return #stations
  end)
  local byStreet : {integer : {integer : number}} = {}
  timed("getEdge2stationsMap (whole map)", function() : integer
    byStreet = stationsByStreet()
    local n = 0
    for _, _ in pairs(byStreet) do n = n + 1 end
    return n
  end)

  local paxStops : {Stop} = {}
  for _, s in ipairs(stops) do
    if s.passengerStop and s.paxLine then paxStops[#paxStops + 1] = s end
  end
  local radius = NEAR_RADII[#NEAR_RADII]
  local function stopsNear(x : number, y : number) : integer, number
    local n = 0
    local nearest : number = -1
    for _, s in ipairs(paxStops) do
      local d = math.sqrt((s.x - x) ^ 2 + (s.y - y) ^ 2)
      if d <= radius then n = n + 1 end
      if nearest < 0 or d < nearest then nearest = d end
    end
    return n, nearest
  end

  timed("buildings and stops near every site (no engine calls)", function() : integer
    local values : {{number}} = { {}, {}, {}, {} }
    for _, s in ipairs(sites) do
      local count = site.near(all, s.x, s.y, radius)
      for t = 1, 3 do table.insert(values[t], count[t]) end
      local n = stopsNear(s.x, s.y)
      table.insert(values[4], n)
    end
    for t, name in ipairs({ "homes", "shops", "industry", "passengerStops" }) do
      say("NEARALL sites %s within %d m: %s", name, radius, site.formatStats(site.stats(values[t])))
    end
    return #sites
  end)

  for rank, k in ipairs(site.pick(#order, DETAIL)) do
    local i = order[k]
    local s, v = sites[i], siteSounds[i]
    local parts : {string} = {}
    for _, r in ipairs(NEAR_RADII) do
      local count, capacity = site.near(all, s.x, s.y, r)
      parts[#parts + 1] = string.format("within%d homes=%d(cap %.0f) shops=%d(cap %.0f) industry=%d(cap %.0f)", r,
        count[1], capacity[1], count[2], capacity[2], count[3], capacity[3])
    end
    local reach : {string} = {}
    for _, stop in ipairs(stops) do
      local value = (byStreet[s.edge] or {})[stop.id]
      if value ~= nil then
        reach[#reach + 1] = string.format("%d:%.0f(%.0fm%s%s)", stop.id, value, math.sqrt((stop.x - s.x) ^ 2 + (stop.y - s.y) ^ 2),
          stop.paxLine and " pax" or "", stop.freightLine and " freight" or "")
      end
    end
    local n, nearest = stopsNear(s.x, s.y)
    say("SITE %d quietRank=%d/%d dx=%.0f dy=%.0f noiseAvg=%.1f(level %d) noiseNow=%.1f pollAvg=%.1f %s passengerStopsWithin%d=%d nearestPassengerStop=%.0f stationsReachingStreet=%s",
      rank, k, #order, s.x - cx, s.y - cy, v.noiseAvg, level(v.noiseAvg), v.noiseNow, v.pollAvg, table.concat(parts, " "),
      radius, n, nearest, #reach > 0 and table.concat(reach, ",") or "none")
  end
end

-- Industry and shop buildings of the town: what they consume and hold, inside and outside freight catchments.
local function readConsumers(town : integer, buildings : {SiteReadingBuilding}, cx : number, cy : number,
    events : {integer : integer}, detail : boolean) : integer
  local stations = stationsAround(cx, cy, select(3, extent(town, buildings)) + STATION_MARGIN)
  local caught = freightCatchment(buildings, stations)
  local problems = lineProblems()
  local lines : {integer : LineInfo} = {}
  local served : {integer : boolean} = {}   -- stations with a working freight line
  for _, st in ipairs(stations) do
    for _, ls in ipairs(api.engine.system.lineSystem.getLineStopsForStation(st as Engine.Entity)) do
      local id = ls[1] as integer
      lines[id] = lines[id] or readLine(id, problems)
      if lines[id].working and lines[id].freight then served[st] = true end
    end
  end
  local input = api.type.enum.StockListType.InputStock
  local read = 0
  for t = 1, 2 do
    local groups : {string : {integer}} = {}   -- per group: buildings, consuming, holding stock, sent an item
    for _, g in ipairs({ "servedCatchment", "unservedCatchment", "outside" }) do groups[g] = { 0, 0, 0, 0 } end
    local noStockList, noInput, listed = 0, 0, {} as {string : integer}
    for _, b in ipairs(buildings) do
      if b.type == t then
        read = read + 1
        local e = b.id as Engine.Entity
        local list = api.engine.getComponent(e, api.type.ComponentType.STOCK_LIST) as Engine.Component.StockList
        local group = "outside"
        for _, st in ipairs(caught[b.id] or {}) do
          group = served[st] and "servedCatchment" or (group == "outside" and "unservedCatchment" or group)
        end
        local freq, stored = 0.0, 0
        local cargos : {string} = {}
        if list == nil then
          noStockList = noStockList + 1
        else
          for i, st in ipairs(list.stocks) do
            if st.type == input then
              freq = freq + list.stockDatas[i].consumeFrequency
              stored = stored + api.engine.system.simEntityAtStockSystem.getStockCount(e, (i - 1) as StockId)
              cargos[#cargos + 1] = cargoName(st.cargoType as integer)
            end
          end
          if #cargos == 0 then noInput = noInput + 1 end
        end
        local n = events[b.id] or 0
        local row = groups[group]
        row[1] = row[1] + 1
        if freq > 0 then row[2] = row[2] + 1 end
        if stored > 0 then row[3] = row[3] + 1 end
        if n > 0 then row[4] = row[4] + 1 end
        local max = group == "outside" and SAMPLE_OUT or SAMPLE_IN
        if detail and (listed[group] or 0) < max then
          listed[group] = (listed[group] or 0) + 1
          say("BUILDING type=%s id=%d dx=%.0f dy=%.0f %s consumeFrequency=%.2f stored=%d events=%d inputs=%s", site.TYPES[t + 1], b.id,
            b.x - cx, b.y - cy, group, freq, stored, n, #cargos > 0 and table.concat(cargos, "+") or "none")
        end
      end
    end
    local parts : {string} = {}
    for _, g in ipairs({ "servedCatchment", "unservedCatchment", "outside" }) do
      local r = groups[g]
      parts[#parts + 1] = string.format("%s: buildings=%d consuming=%d stored=%d gotItems=%d", g, r[1], r[2], r[3], r[4])
    end
    say("TALLY town=%d type=%s %s | noStockList=%d noInputStock=%d", town, site.TYPES[t + 1], table.concat(parts, " | "), noStockList, noInput)
  end
  local _, industrial = supplySum(town, api.type["enum"].LandUseType.INDUSTRIAL)
  local _, commercial = supplySum(town, api.type["enum"].LandUseType.COMMERCIAL)
  say("TOWNSUPPLY town=%d (supply/demand) industry: %s shops: %s", town, industrial, commercial)
  return read
end

local function reading(s : SiteReadingState, now : number)
  local full = s.readings == 1 or s.readings == READINGS
  say("READING %d/%d %s town=%d date=%s", s.readings, READINGS, full and "full" or "consumers", s.town,
    api.util.formatDate(api.engine.util.getCalendarDate(now), api.type.enum.DateFormat.SHORT))
  local all : {SiteReadingBuilding} = {}
  if not timed("town buildings, whole map (position, type, capacity)", function() : integer all = readBuildings(); return #all end) then return end
  local buildings = townsBuildings(all, s.town)
  local cx, cy, far = extent(s.town, buildings)
  if full then
    timed("settings and town ratings", function() : integer logSettings(s.town); return 1 end)
    readSites(s.town, all, buildings, cx, cy, far)
  end
  timed("industry and shop buildings (stock, catchment, lines)", function() : integer
    return readConsumers(s.town, buildings, cx, cy, s.events, full)
  end)
end

local function step(state : GameScriptState<SiteReadingState>, now : number)
  local s = state:get()
  if s == nil or s.startMs == nil then
    say("START site-reading build: %d readings, every %d game days; read only", READINGS, READ_DAYS)
    s = { startMs = now, nextLogMs = now, readings = 0, town = -1, events = {} }
    s.town = pickTown()
    state:set(s)
  end
  if s.readings >= READINGS or now < s.nextLogMs then return end
  -- The copy that finds the reading due marks it first, so only it logs.
  s.readings = s.readings + 1
  s.nextLogMs = now + READ_DAYS * api.util.getDefaultDayDuration()
  state:set(s)
  guarded("reading " .. tostring(s.readings), function() reading(s, now) end)
  if s.readings >= READINGS then say("DONE after %d readings; the mod can be removed", s.readings) end
end

-- Counts each delivered item by the town building it was delivered to (OnCalcTicketPrice, one entry per item).
local function countDeliveries(state : GameScriptState<SiteReadingState>, param : {CalcTicketPriceCargoEvent})
  local s = state:get()
  if s == nil or s.startMs == nil or s.readings >= READINGS then return end
  local changed = false
  for _, p in ipairs(param) do
    local e = p.stockListEntity
    if e ~= nil and (e as integer) >= 0 and api.engine.getComponent(e, api.type.ComponentType.TOWN_BUILDING) ~= nil then
      s.events[e as integer] = (s.events[e as integer] or 0) + 1
      changed = true
    end
  end
  if changed then state:set(s) end
end

local ret : GameScript<SiteReadingState> = {
  update = function(_userParams : table, state : GameScriptState<SiteReadingState>, dt : number) : any
    if not subscribed then
      subscribed = true
      state:subscribeToEvent("OnCalcTicketPrice")
    end
    if dt == 0.0 then return end
    local now = gameTimeMs()
    if now < nextStepMs then return end
    nextStepMs = now + 0.5 * api.util.getDefaultDayDuration()
    guarded("step", function() step(state, now) end)
  end,
  handleEvent = function(_userParams : table, state : GameScriptState<SiteReadingState>, _src : string, id : string, name : string, param : any) : any
    if id ~= "TransportVehicleSystem" or name ~= "OnCalcTicketPrice" then return nil end
    guarded("counting deliveries", function() countDeliveries(state, param as {CalcTicketPriceCargoEvent}) end)
    return nil
  end,
}

return ret
