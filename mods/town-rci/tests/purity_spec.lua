-- Pure modules must not reference engine globals; only town_label.script.lua may.
local test, ok = T.test, T.ok

local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
local dir = here .. "../danielschaffer_town_rci/content/town_rci/"

for _, name in ipairs({ "config.lua", "demand.lua" }) do
  test("purity: " .. name .. " has no engine globals", function()
    local f = assert(io.open(dir .. name, "r"))
    local src = f:read("*a"); f:close()
    for _, g in ipairs({ "api", "game", "ug_require", "react", "builtin" }) do
      ok(not src:find("%f[%w_]" .. g .. "%f[^%w_]"), name .. " references " .. g)
    end
  end)
end

-- The game's require only resolves paths ending in .lua or .tl (relative to the requiring file, or
-- "<modId>::/..."); a dotted name such as "town_rci.config" is not found. The runner's package.path
-- would hide that, so check every module load in the mod.
local function listFiles()
  local p = assert(io.popen('ls "' .. dir .. '"'))
  local out = {}
  for name in p:lines() do if name:match("%.lua$") then out[#out + 1] = name end end
  p:close()
  return out
end

for _, name in ipairs(listFiles()) do
  test("loading: " .. name .. " only requires .lua/.tl paths", function()
    local f = assert(io.open(dir .. name, "r"))
    local src = f:read("*a"); f:close()
    for path in src:gmatch("require%s*%(?%s*[\"']([^\"']+)[\"']") do
      ok(path:match("%.lua$") or path:match("%.tl$"), name .. " loads unresolvable path " .. path)
    end
  end)
end

test("loading: pure modules do not require anything", function()
  for _, name in ipairs({ "config.lua", "demand.lua" }) do
    local f = assert(io.open(dir .. name, "r"))
    local src = f:read("*a"); f:close()
    ok(not src:find("require"), name .. " requires a module")
  end
end)

-- The engine treats *.script.lua, *.res.lua and *.css.lua as data() files: it calls data() and uses the result.
for _, name in ipairs(listFiles()) do
  if name:match("%.script%.lua$") or name:match("%.res%.lua$") or name:match("%.css%.lua$") then
    test("loading: " .. name .. " defines data() and does not return a module", function()
      local f = assert(io.open(dir .. name, "r"))
      local src = f:read("*a"); f:close()
      ok(src:find("\nfunction data%(%)") or src:find("^function data%(%)"), name .. " lacks function data()")
      ok(not src:find("\nreturn M%s*$"), name .. " returns a module table")
    end)
  end
end
