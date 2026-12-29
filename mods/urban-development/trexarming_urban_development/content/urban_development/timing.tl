-- ENGINE: wall-clock timing of the growth control's work, to find what makes the game stutter. Uses api.type.Clock
-- (microseconds, real time); os.clock counts the CPU time of all the game's threads. A part over SLOW_MS is logged as
-- "TGROW SLOW <part> <ms> ms at game <s> s".
local config = ug_require "trexarming_urban_development::/urban_development/growth_config.tl" as TownControlConfig
local glog = ug_require "trexarming_urban_development::/urban_development/growth_log.tl" as TownControlLog

local clock : Clock = nil   -- a cache: one per Lua state

local M : TownTiming = {}

-- Milliseconds since an arbitrary start.
function M.ms() : number
  clock = clock or api.type.Clock.new()
  return clock:getTime() / 1000
end

-- Logs `part` when it took more than SLOW_MS since `since` (from M.ms()), with the town's name when one is given
-- (looked up only then).
function M.slow(part : string, since : number, town? : Engine.Entity)
  local ms = M.ms() - since
  if ms <= config.SLOW_MS then return end
  local game = api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME) as Engine.Component.GameTime
  if town ~= nil then part = part .. " " .. api.engine.util.getEntityName(town) end
  print(string.format("%s SLOW %s %.0f ms at game %.0f s", glog.PREFIX, part, ms, game.gameTime / 1000))
end

function M.get<T>(state : GameScriptState<T>) : T
  local since = M.ms()
  local s = state:get()
  M.slow("state-read", since)
  return s
end

function M.set<T>(state : GameScriptState<T>, s : T)
  local since = M.ms()
  state:set(s)
  M.slow("state-write", since)
end

return M
