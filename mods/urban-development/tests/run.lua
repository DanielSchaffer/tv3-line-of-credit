-- Minimal dependency-free test runner (Lua 5.2).
-- The modules are Teal: build the Lua first, then run (tools/test.sh does both).
-- Usage from repository root:
--   tools/build-lua.sh && lua5.2 mods/urban-development/tests/run.lua
local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
package.path = here .. "?.lua;" .. here .. "../../../tools/?.lua;" .. package.path

-- Modules load through the game's rules (tools/game_require.lua), so a path the game cannot resolve fails here too.
local content = "mods/urban-development/trexarming_urban_development/content"
_G.GAME_REQUIRE = require("game_require")
_G.LOADER = GAME_REQUIRE.install({
  modId = "trexarming_urban_development",
  sourceRoot = here .. "../../../" .. content,
  buildRoot = here .. "../../../.build/" .. content,
})

local print = print   -- specs that capture the game's print must not swallow the results
local T = { cases = {} }
_G.T = T

function T.test(name, fn) T.cases[#T.cases + 1] = { name = name, fn = fn } end

local function fmt(v)
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end

function T.eq(actual, expected, msg)
  if actual ~= expected then
    error((msg and (msg .. ": ") or "") .. "expected " .. fmt(expected) .. ", got " .. fmt(actual), 2)
  end
end

function T.ok(v, msg)
  if not v then error(msg or "expected truthy value", 2) end
  return v
end

local specs = { "demand_spec", "bars_spec", "layout_spec", "town_target_spec", "xp_spec", "pace_spec", "transport_scoring_spec", "site_needs_spec", "type_steering_spec", "growth_control_spec", "growth_state_spec", "growth_wiring_spec", "road_lock_spec", "districts_spec", "density_spec", "held_places_spec", "held_places_window_spec", "district_wiring_spec", "depot_rule_spec", "depots_wiring_spec", "reputation_spec", "town_label_spec", "vanilla_match_spec", "purity_spec", "packaging_spec" }
for _, s in ipairs(specs) do require(s) end

local failed = 0
for _, c in ipairs(T.cases) do
  local ok, err = pcall(c.fn)
  if ok then
    print("ok   " .. c.name)
  else
    failed = failed + 1
    print("FAIL " .. c.name .. "\n     " .. tostring(err))
  end
end
print(string.format("%s: %d passed, %d failed", _VERSION .. (jit and (" / " .. jit.version) or ""), #T.cases - failed, failed))
os.exit(failed == 0 and 0 or 1)
