local test, eq, ok = T.test, T.eq, T.ok
local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
local ID = "trexarming_reputation_test"
local mod = here .. "../" .. ID .. "/"

local function read(path)
  local f = assert(io.open(path, "r"), "cannot open " .. path)
  local s = f:read("*a"); f:close()
  return s
end

local function files()
  local out = {}
  local p = assert(io.popen('ls "' .. mod .. 'content/reputation_test"'))
  for name in p:lines() do out[#out + 1] = name end
  p:close()
  return out
end

test("packaging: every file is listed, and the mod id and run hook match", function()
  local list = read(mod .. "_content.json")
  for _, name in ipairs(files()) do ok(list:find('"reputation_test/' .. name .. '"', 1, true), "not listed: " .. name) end
  local json = read(mod .. "mod.json")
  eq(json:match('"modId"%s*:%s*"([^"]+)"'), ID)
  ok(json:find(ID .. "::/reputation_test/hook.script@runFn", 1, true))
end)

test("safety: no file of the mod can switch town development on or change a town's size", function()
  for _, name in ipairs(files()) do
    local src = read(mod .. "content/reputation_test/" .. name)
    for _, cmd in ipairs({ "makeTownSetDevelopmentActiveCmd", "makeTownUpdateSizeCmd", "makeTownDevelopAtCmd" }) do
      ok(not src:find(cmd, 1, true), name .. " uses " .. cmd)
    end
    ok(not src:find("developmentActive%s*=[^=]"), name .. " sets developmentActive")
  end
end)
