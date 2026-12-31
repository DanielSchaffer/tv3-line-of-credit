-- A small stand-in for the game for town_reputation.script.tl: town 1 is under growth control, town 2 has its own development,
-- town 3 has development off but is not the growth control's. The base towns script records its calls, and the town_util
-- score arithmetic is the plain case (one reason). Call restore() when done.
local M = {}
local SCRIPT = "urban_development/town_reputation.script.tl"

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

local function gameState(value)
  local g = { value = value }
  function g:get() return copy(self.value) end
  function g:set(v) self.value = copy(v) end
  return g
end

local function town(e)
  return { townEntity = { entity = e }, authorityScore = 1, deliveryRating = "Good", constructionBoni = {}, cachedRatings = {},
    lastApplyTime = 0, eventFactors = { score = 1, reasonToPenalty = {} } }
end

function M.new()
  local w = { sent = {}, baseCalls = {}, time = { gameTime = 0, updateCount = 0 }, severed = {}, modParams = { [""] = {} }, delivery = 3 }
  w.dev = { [1] = false, [2] = true, [3] = false }
  w.growth = { towns = { [1] = { confirmedOff = true } } }
  w.state = gameState({ townStates = { town(1), town(2), town(3) } })

  local levels = { [0] = "VeryPoor", "Poor", "Mediocre", "Good", "VeryGood", "Excellent" }
  local util = { SeveredConnectionPenalty = 1 / 3, GrowthLevelCacheKey = "growth" }
  local rep = { key = "urban_care", getRating = function(_, t) return t.eventFactors.score end }
  local noise = { key = "noise", getRating = function() return w.noise or 1 end }
  function util.getAllRatings() return { rep, noise } end
  function util.getRatingFromCache(r, _, t) return t.cachedRatings[r.key] end
  function util.getRatingLevel(n) return levels[n] end
  function util.getFactorRatingLevel(v) return levels[math.min(5, math.floor(v * 6))] end
  function util.getRatingDeliveries() return { ratingLevelNumber = w.delivery } end
  function util.calculateGrowthLevelMultiplier() return 1 end
  function util.findTownState(s, e)
    for i, t in ipairs(s.townStates) do if t.townEntity.entity == e then return i, t end end
    return -1
  end
  function util.getSeveredMainConnections() return w.severed end
  function util.isMarketingActive(at, f)
    return f.marketingInitiatedTimestamp ~= nil and at < f.marketingInitiatedTimestamp + f.marketingParams.durationMs
  end
  function util.recoverReputation(f, amount) f.score = math.min(1, f.score + amount) end
  function util.changeTownAuthorityPenalty(f, reason, delta, max)
    local old = f.reasonToPenalty[reason] or 0
    f.reasonToPenalty[reason] = math.max(0, math.min(old + delta, math.max(max or 1, old)))
    return f.reasonToPenalty[reason] - old
  end
  function util.logAuthorityRatings() end
  -- As in the game: a new table, which keeps the campaign's fields only while it runs.
  function util.applyEventDecay(f, _, now)
    local out = { score = f.score, reasonToPenalty = f.reasonToPenalty }
    local at = f.marketingInitiatedTimestamp
    if at and now < at + f.marketingParams.durationMs then
      out.marketingInitiatedTimestamp, out.marketingParams = at, f.marketingParams
    end
    return out
  end
  function util.applyEventStats(f, stats) f.score = f.score - stats.impact; return f end
  function util.applyMarketingCampaign(f, params)
    f.marketingInitiatedTimestamp, f.marketingParams = w.time.gameTime, params
    return f
  end
  function util.getProposalStats(proposal) return { townStats = proposal } end

  local base = {
    update = function(_, _, dt) w.baseCalls[#w.baseCalls + 1] = "update " .. dt; return "base result" end,
    handleEvent = function(_, _, _, id, name) w.baseCalls[#w.baseCalls + 1] = id .. "/" .. name; return "base result" end,
  }

  local TOWN, TIME, GAME_SCRIPT = 1, 2, 3
  local growthScript = { state_native = { findPath = function(_, path)
    local entry = w.growth[path[1]][path[2]]
    return entry and { asTable = function() return copy(entry) end } or nil
  end } }

  local realApi, realRequire = _G.api, _G.ug_require
  _G.api = {
    type = { ComponentType = { TOWN = TOWN, GAME_TIME = TIME, GAME_SCRIPT = GAME_SCRIPT } },
    cmd = {
      makeScriptingSendEventCmd = function(_, id, name, param) return { id = id, name = name, param = param } end,
      sendCommand = function(c) w.sent[#w.sent + 1] = c end,
    },
    engine = {
      config = { getModParams = function() return w.modParams end },
      util = { getWorld = function() return 99 end, getPlayer = function() return 7 end },
      system = { gameScriptSystem = { getEntityForGameScript = function(name)
        assert(name == "trexarming_urban_development::/urban_development/town_growth.gs", name)
        return 50
      end } },
      getComponent = function(e, kind)
        if kind == TIME then return w.time end
        if kind == GAME_SCRIPT then return growthScript end
        return w.dev[e] ~= nil and { developmentActive = w.dev[e] } or nil
      end,
      forEachEntityWithComponent = function(fn) for e = 1, 3 do fn(e) end end,
    },
  }
  _G.ug_require = function(path)
    if path == "::/game_mechanics/towns/towns.script.tl" then return base end
    if path == "::/game_mechanics/towns/town_util.tl" then return util end
    if path == "::/scripts/entity_util.tl" then return { makeEntityAndRevision = function(e) return { entity = e } end } end
    if path == "::/game_mechanics/notifications/notification_util.tl" then return { defaultAutoDismissDurationMs = 1 } end
    return realRequire(path)
  end

  LOADER.loaded[SCRIPT] = nil
  w.script = LOADER.require("/" .. SCRIPT)

  function w.steps(n)
    for _ = 1, n do
      w.time.gameTime, w.time.updateCount = w.time.gameTime + 200, w.time.updateCount + 1
      assert(w.script.update({}, w.state, 200) == "base result")
    end
  end
  function w.event(id, name, param) return w.script.handleEvent({}, w.state, "", id, name, param) end
  function w.town(e) local _, t = util.findTownState(w.state.value, e); return t end
  function w.commands(name)
    local out = {}
    for _, c in ipairs(w.sent) do if c.name == name or c.id == name then out[#out + 1] = c.param end end
    return out
  end
  function w.restore() _G.api, _G.ug_require = realApi, realRequire end
  return w
end

return M
