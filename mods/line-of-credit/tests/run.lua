-- Minimal dependency-free test runner (Lua 5.1 / 5.2 / LuaJIT).
-- The modules are Teal: build the Lua first, then run (tools/test.sh does both).
-- Usage from repository root:
--   tools/build-lua.sh && lua5.2 mods/line-of-credit/tests/run.lua
local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
package.path = here .. "?.lua;" .. here .. "../../../tools/?.lua;" .. package.path

-- Modules load through the game's rules (tools/game_require.lua), so a path the game cannot resolve fails here too.
local pkg = "mods/line-of-credit/danielschaffer_line_of_credit/res/scripts"
require("game_require").install({
  modId = "danielschaffer_line_of_credit",
  sourceRoot = here .. "../../../" .. pkg,
  buildRoot = here .. "../../../.build/" .. pkg,
})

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

function T.list(actual, expected, msg)
  local a = {}
  for i, v in ipairs(actual) do a[i] = fmt(v) end
  local e = {}
  for i, v in ipairs(expected) do e[i] = fmt(v) end
  local as, es = table.concat(a, ","), table.concat(e, ",")
  if as ~= es then error((msg and (msg .. ": ") or "") .. "expected {" .. es .. "}, got {" .. as .. "}", 2) end
end

-- Asserts the call failed (returned nil, err) and returns the error message.
-- Usage: T.fails("pattern", fn(...)) so all return values are passed through.
function T.fails(pattern, s, err)
  if s ~= nil then error("expected failure, got success", 2) end
  if pattern and not tostring(err):find(pattern) then error("unexpected error: " .. tostring(err), 2) end
  return err
end

local specs = { "ledger_spec", "config_spec" }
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
