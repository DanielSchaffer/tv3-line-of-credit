-- A small stand-in for the game: two towns (1 with development off, 2 with it on), a base towns script that records its calls, and
-- a town_util whose score arithmetic is the plain case (one reason, no severed connections).
local M = {}
local DIR = "reputation_test/"

local function copy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = copy(x) end
  return out
end

function M.gameState(value)
  local g = { value = value or {}, subscribed = {} }
  function g:get() return copy(self.value) end
  function g:set(v) self.value = copy(v) end
  function g:subscribeToEvent(n) self.subscribed[#self.subscribed + 1] = n end
  function g:hasEventSubscriptions() return #self.subscribed > 0 end
  return g
end

local function town(e, score)
  return { townEntity = { entity = e }, authorityScore = score, constructionBoni = {}, cachedRatings = {}, lastApplyTime = 0,
    eventFactors = { score = score, reasonToPenalty = {} } }
end

function M.new()
  local w = { sent = {}, log = {}, baseCalls = {}, time = { gameTime = 0, updateCount = 0 }, severed = {}, modParams = { [""] = {} } }
  w.dev = { [1] = false, [2] = true }
  w.state = M.gameState({ townStates = { town(1, 1), town(2, 1) } })
  local names = { "Bootle", "Helston" }

  local util = { SeveredConnectionPenalty = 1 / 3, GrowthLevelCacheKey = "growth" }
  local rep = { key = "urban_care", getRating = function(_, t) return t.eventFactors.score end }
  local noise = { key = "noise", getRating = function() return w.noise or 1 end }
  function util.getAllRatings() return { rep, noise } end
  function util.getRatingFromCache(r, _, t) return t.cachedRatings[r.key] end
  function util.getFactorRatingLevel(v) return v < 1 / 6 and "VeryPoor" or v < 2 / 6 and "Poor" or "Good" end
  function util.calculateGrowthLevelMultiplier() return 1 end
  function util.findTownState(s, e)
    for i, t in ipairs(s.townStates) do if t.townEntity.entity == e then return i, t end end
    return -1
  end
  function util.externalGetTownState(e) local _, t = util.findTownState(w.state:get(), e); return t end
  function util.getSeveredMainConnections() return w.severed end
  function util.isMarketingActive(at, f) return f.marketingUntil ~= nil and at < f.marketingUntil end
  function util.recoverReputation(f, amount) f.score = math.min(1, f.score + amount) end
  function util.changeTownAuthorityPenalty(f, reason, delta, max)
    local old = f.reasonToPenalty[reason] or 0
    f.reasonToPenalty[reason] = math.max(0, math.min(old + delta, math.max(max or 1, old)))
    return f.reasonToPenalty[reason] - old
  end
  function util.logAuthorityRatings() end
  function util.applyEventDecay(f) return f end
  function util.applyEventStats(f, stats) f.score = f.score - stats.impact; return f end
  function util.applyMarketingCampaign(f, params) f.marketingUntil = w.time.gameTime + params.durationMs; return f end
  function util.getProposalStats(proposal) return { townStats = proposal } end
  function util.externalGetTownsStateNative()
    local s = w.state.value
    return {
      find = function(_, k) assert(k == "townEntity2index"); return { find = function(_, e) return (util.findTownState(s, e)) end } end,
      findPath = function(_, p)
        local f = s[p[1]][p[2]][p[3]]
        return { insert = function(_, k, v) f[k] = v end }
      end,
    }
  end

  local base = {
    update = function(_, _, dt) w.baseCalls[#w.baseCalls + 1] = "update " .. dt; return "base result" end,
    handleEvent = function(_, _, _, id, name) w.baseCalls[#w.baseCalls + 1] = id .. "/" .. name; return "base result" end,
  }

  _G.api = {
    type = { ComponentType = { TOWN = 1, GAME_TIME = 2 } },
    cmd = {
      makeScriptingSendEventCmd = function(_, id, name, param) return { id = id, name = name, param = param } end,
      sendCommand = function(c) w.sent[#w.sent + 1] = c end,
    },
    engine = {
      config = { getModParams = function() return w.modParams end },
      util = { getWorld = function() return 99 end, getEntityName = function(e) return names[e] end },
      getComponent = function(e, kind)
        if kind == 2 then return w.time end
        return w.dev[e] ~= nil and { developmentActive = w.dev[e] } or nil
      end,
      forEachEntityWithComponent = function(fn) for e = 1, 2 do fn(e) end end,
    },
  }
  _G.addModifier = function(key, fn) w.modifierKey, w.modifier = key, fn end

  local realRequire, realPrint = LOADER.require, print
  _G.ug_require = function(path)
    if path == "::/game_mechanics/towns/towns.script.tl" then return base end
    if path == "::/game_mechanics/towns/town_util.tl" then return util end
    return realRequire(path)
  end
  _G.print = function(line) w.log[#w.log + 1] = line end

  function w.load(name)
    LOADER.loaded[DIR .. name] = nil
    return realRequire(DIR .. name)
  end
  function w.town(e) local _, t = util.findTownState(w.state.value, e); return t end
  function w.logged(text)
    for i = #w.log, 1, -1 do if w.log[i]:find(text, 1, true) then return w.log[i] end end
  end
  function w.count(name)
    local n = 0
    for _, c in ipairs(w.sent) do if c.name == name then n = n + 1 end end
    return n
  end
  function w.restore() _G.print, _G.ug_require = realPrint, realRequire end
  return w
end

return M
