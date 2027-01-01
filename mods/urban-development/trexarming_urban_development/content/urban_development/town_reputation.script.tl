-- ENGINE: runs in place of the base towns.script (see reputation_hook.script.tl). Calls the base functions unchanged, then does,
-- for the towns under growth control, what the base skips while a town's development is off: penalties, recovery, marketing
-- campaigns and their end, interrupted connections, the delivery rating and the authority score. Follows
-- ::/game_mechanics/towns/towns.script.tl; compare after a game update. Never sends a development command.
local base = ug_require "::/game_mechanics/towns/towns.script.tl" as GameScript<TownsState>
local town_util = ug_require "::/game_mechanics/towns/town_util.tl" as TownUtil
local entity_util = ug_require "::/scripts/entity_util.tl" as EntityUtil
local notification_util = ug_require "::/game_mechanics/notifications/notification_util.tl" as NotificationUtil

local GROWTH_GAME_SCRIPT <const> = "trexarming_urban_development::/urban_development/town_growth.gs"
local TOWN_SLOTS <const> = 30              -- the base visits each town once in TOWN_SLOTS * STEPS_BETWEEN_TOWNS updates (24 s)
local STEPS_BETWEEN_TOWNS <const> = 4
local MONTH_MS <const> = 120000            -- the base's month for reputation
local LEVEL <const> = 1 / 6
local RESUME_AFTER_MS <const> = 60000      -- a longer gap means the town was not being handled, so there is no recovery for it

-- Under growth control: listed by the growth control as switched off (its saved state), and development still off.
local function controlled(e : Engine.Entity) : boolean
  local town = api.engine.getComponent(e, api.type.ComponentType.TOWN) as Engine.Component.Town
  if town == nil or town.developmentActive then return false end
  local script = api.engine.system.gameScriptSystem.getEntityForGameScript(GROWTH_GAME_SCRIPT)
  local comp = api.engine.getComponent(script, api.type.ComponentType.GAME_SCRIPT) as Engine.Component.GameScript<TownControlState>
  local native = comp.state_native            -- nil until the growth control has saved its state once
  local found = native and native:findPath({"towns", e}) as NativeLuaTable
  return found ~= nil and (found:asTable() as TownControlEntry).confirmedOff == true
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

-- Runs `change` on a town, then updates what depends on the score and tells the listeners.
local function apply(e : Engine.Entity, t : TownState, change : function())
  local score, authority = t.eventFactors.score, t.authorityScore
  change()
  updateRatings(e, t)
  t.authorityScore = calcAuthority(e, t)
  if t.eventFactors.score < score then sendTowns("ScoreDecreased", { entity = e, score = t.eventFactors.score }) end
  if t.authorityScore ~= authority then
    sendTowns("AuthorityScoreChanged", { entity = e, authorityScore = t.authorityScore, change = authority - t.authorityScore })
  end
end

local function notifyMarketingEnded(e : Engine.Entity, factors : TownAuthorityEventFactors)
  local marketing = factors.marketingParams
  if marketing is nil then return end        -- only a finished campaign has none; `factors` is from before the end
  local params : CompanyMarketingNotificationParams = {
    companyEntity = api.engine.util.getPlayer(),
    townEntity = entity_util.makeEntityAndRevision(e),
    start = false,
    initiatedTimestamp = factors.marketingInitiatedTimestamp,
    totalDurationMs = marketing.durationMs,
  }
  local notification : Notification = {
    type = "::/game_mechanics/company/company_notification_marketing.script",
    params = params as table,
    autoDismissDuration = notification_util.defaultAutoDismissDurationMs,
  }
  api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", notification))
end

-- What the base does at its regular visit to a town with development on.
local function visit(e : Engine.Entity, t : TownState, now : integer)
  local since = t.lastApplyTime and now - t.lastApplyTime or 0
  local before = t.eventFactors             -- the decay returns a new table, without the fields of a campaign that has ended
  local hadMarketing = town_util.isMarketingActive(t.lastApplyTime, before)
  apply(e, t, function()
    if since > 0 and since <= RESUME_AFTER_MS then
      local overrides, severed = severedOverrides(e)
      town_util.recoverReputation(t.eventFactors, LEVEL * since / ((hadMarketing and 1 or 3) * MONTH_MS), overrides)
      if severed > 0 then
        local degraded = town_util.changeTownAuthorityPenalty(t.eventFactors, "SeveredConnection", severed * since / (3 * MONTH_MS), severed)
        t.eventFactors.score = math.max(t.eventFactors.score - degraded, 0)
      end
      t.eventFactors = town_util.applyEventDecay(t.eventFactors, since, now, t.constructionBoni.reputationRecoveryBoost)
    end
  end)
  local delivery = town_util.getRatingLevel(town_util.getRatingDeliveries(e).ratingLevelNumber)
  if delivery ~= t.deliveryRating then
    t.deliveryRating = delivery
    sendTowns("DeliveryRatingChanged", { entity = e, deliveryRating = delivery })
  end
  t.lastApplyTime = now
  town_util.logAuthorityRatings(e, t)      -- the history graph in the town window
  if hadMarketing and not town_util.isMarketingActive(now, t.eventFactors) then notifyMarketingEnded(e, before) end
end

-- The controlled towns whose turn it is, in the base's order.
local function townsDue(updateCount : integer) : {Engine.Entity}
  local due : {Engine.Entity} = {}
  local i = 0
  api.engine.forEachEntityWithComponent(function(e : Engine.Entity)
    if updateCount % (TOWN_SLOTS * STEPS_BETWEEN_TOWNS) == (i % TOWN_SLOTS) * STEPS_BETWEEN_TOWNS and controlled(e) then
      due[#due + 1] = e
    end
    i = i + 1
  end, api.type.ComponentType.TOWN)
  return due
end

-- Applies `change` to one controlled town and saves.
local function changeTown(state : GameScriptState<TownsState>, e : Engine.Entity, change : function(TownState))
  local s = state:get()
  local _, t = town_util.findTownState(s, e)
  apply(e, t, function() change(t) end)
  state:set(s)
end

local function onBuild(state : GameScriptState<TownsState>, param : {any})
  local stats = town_util.getProposalStats(param[1] as Type.Proposal, param[2] as Type.ProposalData, param[4] as boolean)
  for e, townStats in pairs(stats.townStats) do
    if controlled(e) then
      changeTown(state, e, function(t : TownState)
        t.eventFactors = town_util.applyEventStats(t.eventFactors, townStats)
      end)
    end
  end
end

local M : GameScript<TownsState> = {}

M.update = function(userParams : table, state : GameScriptState<TownsState>, dt : number) : any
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

M.handleEvent = function(userParams : table, state : GameScriptState<TownsState>, src : string, id : string, name : string, param : any) : any
  local result = base.handleEvent(userParams, state, src, id, name, param)
  local p = param as {string : any}
  if id == "apply_command" and name == "onPreBuildProposal" and api.engine.config.getModParams()[""]["isMapEditor"] ~= true then
    onBuild(state, param as {any})
  elseif id == "Towns" and name == "decreaseReputation" and controlled(p.townEntity as Engine.Entity) then
    local e = p.townEntity as Engine.Entity
    local amount = p.amount as number
    changeTown(state, e, function(t : TownState)
      if amount > 0 then
        town_util.recoverReputation(t.eventFactors, amount, (severedOverrides(e)))
      else
        local reason = (p.reason or "FailedSubsidy") as TownAuthorityEventFactors.EventType
        local change = town_util.changeTownAuthorityPenalty(t.eventFactors, reason, -amount)
        t.eventFactors.score = math.max(t.eventFactors.score - change, 0)
      end
    end)
  elseif id == "Towns" and name == "startMarketingCampaign" and controlled(p.entity as Engine.Entity) then
    changeTown(state, p.entity as Engine.Entity, function(t : TownState)
      t.eventFactors = town_util.applyMarketingCampaign(t.eventFactors, p.marketingParams as TownMarketingMetadata.ConstructionDesc)
    end)
  end
  return result
end

return M
