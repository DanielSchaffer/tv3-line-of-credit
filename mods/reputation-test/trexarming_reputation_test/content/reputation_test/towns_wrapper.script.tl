-- ENGINE: runs in place of the base towns.script. Calls the base functions unchanged, then does for towns with development OFF what
-- the base skips for them: penalties, recovery, marketing and the authority score. Follows ::/game_mechanics/towns/towns.script.tl;
-- compare after a game update. Towns with development on are left to the base. Never sends a development command.
local base = ug_require "::/game_mechanics/towns/towns.script.tl" as GameScript<TownsState>
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil

local TOWN_SLOTS <const> = 30              -- the base visits each town once in TOWN_SLOTS * STEPS_BETWEEN_TOWNS updates (24 s)
local STEPS_BETWEEN_TOWNS <const> = 4
local MONTH_MS <const> = 120000            -- the base's month for reputation
local LEVEL <const> = 1 / 6
local RESUME_AFTER_MS <const> = 60000      -- a longer gap means the town was not being handled, so there is no recovery for it
local LOG_STEP <const> = 0.0005

local started = false                      -- per copy of the script

local function say(text : string, ...: any)
  print("REPTEST " .. string.format(text, ...))
end

local function townName(e : Engine.Entity) : string
  return api.engine.util.getEntityName(e)
end

local function developmentOff(e : Engine.Entity) : boolean
  local town = api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
  return town ~= nil and not town.developmentActive
end

local function gameTime() : Engine.Component.GameTime
  return api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime
end

local function sendTowns(name : string, param : table)
  api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Towns", name, param))
end

local function severedOverrides(e : Engine.Entity) : {TownAuthorityEventFactors.EventType : number}, number
  local severed = #town_util.getSeveredMainConnections(e) * town_util.SeveredConnectionPenalty
  local overrides : {TownAuthorityEventFactors.EventType : number} = {}
  if severed > 0 then overrides.SeveredConnection = severed end
  return overrides, severed
end

local function updateRatings(e : Engine.Entity, t : TownState)
  for _, rating in ipairs(town_util.getAllRatings()) do
    local value = rating.getRating(e, t)
    local level = town_util.getFactorRatingLevel(value)
    local old = t.cachedRatings[rating.key]
    local critical = level == "VeryPoor" or (level == "Poor" and old ~= nil and old.critical)
    t.cachedRatings[rating.key] = { value = value, critical = critical }
  end
  t.cachedRatings[town_util.GrowthLevelCacheKey] = { value = town_util.calculateGrowthLevelMultiplier(e, t), critical = false }
end

local function calcAuthority(e : Engine.Entity, t : TownState) : number
  local lowest : number = 1
  local added : number = 0
  for _, rating in ipairs(town_util.getAllRatings()) do
    local value = town_util.getRatingFromCache(rating, e, t).value
    if rating.added then added = added + (value - 0.5) * 2 else lowest = math.min(lowest, value) end
  end
  return math.max(0, math.min(1, lowest + added))
end

-- Runs `change` on a town with development off, then updates what depends on the score, tells the listeners and logs it.
local function apply(e : Engine.Entity, t : TownState, reason : string, always : boolean, change : function())
  local score, authority = t.eventFactors.score, t.authorityScore
  change()
  updateRatings(e, t)
  t.authorityScore = calcAuthority(e, t)
  local newScore = t.eventFactors.score
  if newScore < score then sendTowns("ScoreDecreased", { entity = e, score = newScore }) end
  if t.authorityScore ~= authority then
    sendTowns("AuthorityScoreChanged", { entity = e, authorityScore = t.authorityScore, change = authority - t.authorityScore })
  end
  if always or math.abs(newScore - score) >= LOG_STEP or math.abs(t.authorityScore - authority) >= LOG_STEP then
    say("CHANGE %s: score %.4f -> %.4f, authority %.4f -> %.4f, reason=%s, development=OFF, gameTime=%.0f s", townName(e),
      score, newScore, authority, t.authorityScore, reason, gameTime().gameTime / 1000)
  end
end

-- What the base does at its regular visit to a town with development on.
local function visit(e : Engine.Entity, t : TownState, now : integer)
  local since = t.lastApplyTime and now - t.lastApplyTime or 0
  local resumed = t.lastApplyTime == nil or since > RESUME_AFTER_MS
  apply(e, t, resumed and "first visit, no recovery" or "recovery", resumed, function()
    if not resumed and since > 0 then
      local hadMarketing = town_util.isMarketingActive(t.lastApplyTime, t.eventFactors)
      local overrides, severed = severedOverrides(e)
      town_util.recoverReputation(t.eventFactors, LEVEL * since / ((hadMarketing and 1 or 3) * MONTH_MS), overrides)
      if severed > 0 then
        local degraded = town_util.changeTownAuthorityPenalty(t.eventFactors, "SeveredConnection", severed * since / (3 * MONTH_MS), severed)
        t.eventFactors.score = math.max(t.eventFactors.score - degraded, 0)
      end
      t.eventFactors = town_util.applyEventDecay(t.eventFactors, since, now, t.constructionBoni.reputationRecoveryBoost)
    end
  end)
  t.lastApplyTime = now
  town_util.logAuthorityRatings(e, t)      -- the history graph in the town window
end

-- The towns with development off whose turn it is, in the base's order.
local function townsDue(updateCount : integer) : {Engine.Entity}
  local due : {Engine.Entity} = {}
  local i = 0
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    if updateCount % (TOWN_SLOTS * STEPS_BETWEEN_TOWNS) == (i % TOWN_SLOTS) * STEPS_BETWEEN_TOWNS and developmentOff(e) then
      due[#due + 1] = e
    end
    i = i + 1
  end, api.type.ComponentType.TOWN)
  return due
end

local function logStart(s : TownsState)
  local towns : {string} = {}
  for _, t in ipairs(s.townStates or {}) do
    local e = t.townEntity.entity
    if developmentOff(e) then
      towns[#towns + 1] = string.format("%s score=%.4f authority=%.4f", townName(e), t.eventFactors.score, t.authorityScore)
    end
  end
  say("WRAPPER running (one line per copy of the script), %d towns with development OFF: %s", #towns, table.concat(towns, "; "))
end

local M : GameScript<TownsState> = {}

M.update = function(userParams : table, state : GameScriptState<TownsState>, dt : number) : any
  if not started then
    started = true
    logStart(state:get())
  end
  local result = base.update(userParams, state, dt)
  if dt == 0 then return result end
  local time = gameTime()
  local due = townsDue(time.updateCount)
  if #due > 0 then
    local s = state:get()
    for _, e in ipairs(due) do
      local _, t = town_util.findTownState(s, e)
      if t then visit(e, t, time.gameTime) end
    end
    state:set(s)
  end
  return result
end

local function onBuild(s : TownsState, param : {any})
  local stats = town_util.getProposalStats(param[1] as Type.Proposal, param[2] as Type.ProposalData, param[4] as boolean)
  for e, townStats in pairs(stats.townStats) do
    if developmentOff(e) then
      local _, t = town_util.findTownState(s, e)
      apply(e, t, "building or demolition", false, function()
        t.eventFactors = town_util.applyEventStats(t.eventFactors, townStats)
      end)
    end
  end
end

local function onReputation(s : TownsState, e : Engine.Entity, amount : number, reason : TownAuthorityEventFactors.EventType)
  local _, t = town_util.findTownState(s, e)
  apply(e, t, reason, true, function()
    if amount > 0 then
      town_util.recoverReputation(t.eventFactors, amount, (severedOverrides(e)))
    else
      local change = town_util.changeTownAuthorityPenalty(t.eventFactors, reason, -amount)
      t.eventFactors.score = math.max(t.eventFactors.score - change, 0)
    end
  end)
end

M.handleEvent = function(userParams : table, state : GameScriptState<TownsState>, src : string, id : string, name : string, param : any) : any
  local result = base.handleEvent(userParams, state, src, id, name, param)
  local p = param as {string : any}
  if id == "apply_command" and name == "onPreBuildProposal" and api.engine.config.getModParams()[""]["isMapEditor"] ~= true then
    local s = state:get()
    onBuild(s, param as {any})
    state:set(s)
  elseif id == "Towns" and name == "decreaseReputation" and developmentOff(p.townEntity as Engine.Entity) then
    local s = state:get()
    onReputation(s, p.townEntity as Engine.Entity, p.amount as number, (p.reason or "FailedSubsidy") as TownAuthorityEventFactors.EventType)
    state:set(s)
  elseif id == "Towns" and name == "startMarketingCampaign" and developmentOff(p.entity as Engine.Entity) then
    local s = state:get()
    local e = p.entity as Engine.Entity
    local _, t = town_util.findTownState(s, e)
    apply(e, t, "marketing campaign", true, function()
      t.eventFactors = town_util.applyMarketingCampaign(t.eventFactors, p.marketingParams as TownMarketingMetadata.ConstructionDesc)
    end)
    state:set(s)
  end
  return result
end

return M
