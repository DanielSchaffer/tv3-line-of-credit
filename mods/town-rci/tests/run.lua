-- Minimal dependency-free test runner (Lua 5.1 / 5.2 / LuaJIT).
-- Usage from repository root:
--   lua5.2 mods/town-rci/tests/run.lua
local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
package.path = here .. "../danielschaffer_town_rci/content/?.lua;"
  .. here .. "?.lua;"
  .. package.path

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

local specs = { "demand_spec", "purity_spec", "packaging_spec" }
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
