-- Packaging checks: files the engine loads (.lua and .tl) must be listed in _content.json and exist, and paths the
-- scripts load by "<modId>::/..." must resolve to files in the mod.
local test, ok, eq = T.test, T.ok, T.eq

local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
local modDir = here .. "../trexarming_urban_development/"
local contentDir = modDir .. "content/"

local function read(path)
  local f = assert(io.open(path, "r"), "cannot open " .. path)
  local src = f:read("*a"); f:close()
  return src
end

local function exists(path)
  local f = io.open(path, "r")
  if f then f:close() end
  return f ~= nil
end

local function listed()
  local out = {}
  for name in read(modDir .. "_content.json"):gmatch('"([^"]+%.[%a]+)"') do out[#out + 1] = name end
  return out
end

test("packaging: every file in _content.json exists under content/", function()
  local files = listed()
  ok(#files > 0, "_content.json lists no files")
  for _, name in ipairs(files) do ok(exists(contentDir .. name), "listed but missing: " .. name) end
end)

test("packaging: every .lua and .tl file under content/urban_development is listed in _content.json", function()
  local inList = {}
  for _, name in ipairs(listed()) do inList[name] = true end
  local p = assert(io.popen('ls "' .. contentDir .. 'urban_development"'))
  for name in p:lines() do
    if name:match("%.lua$") or name:match("%.tl$") then ok(inList["urban_development/" .. name], "not listed in _content.json: " .. name) end
  end
  p:close()
end)

test("packaging: mod.json modId matches the folder name", function()
  eq(read(modDir .. "mod.json"):match('"modId"%s*:%s*"([^"]+)"'), "trexarming_urban_development")
end)

test("packaging: mod.json \"numbers\" holds only floating-point literals (an integer literal makes the game skip the mod)", function()
  -- JSON parsers read 0 and 0.0 alike, so this checks the raw text.
  local text, count = read(modDir .. "mod.json"), 0
  for body in text:gmatch('"numbers"%s*:%s*%[(.-)%]') do
    count = count + 1
    for lit in body:gmatch("[^,%s]+") do ok(lit:match("^%-?%d+%.%d+$"), "numbers entry is not a float literal: " .. lit) end
  end
  ok(count > 0, "mod.json has no numbers array to check")
end)

test("packaging: every <modId>::/ path in the scripts resolves to a mod file", function()
  local p = assert(io.popen('ls "' .. contentDir .. 'urban_development"'))
  local count = 0
  for name in p:lines() do
    if name:match("%.lua$") or name:match("%.tl$") then
      for path in read(contentDir .. "urban_development/" .. name):gmatch("trexarming_urban_development::/([%w_/%.]+)") do
        count = count + 1
        -- A res filePath to a script omits the extension: it may be a .script.tl or a .script.lua.
        local found = exists(contentDir .. path) or exists(contentDir .. path .. ".tl") or exists(contentDir .. path .. ".lua")
        ok(found, name .. " refers to missing " .. path)
      end
    end
  end
  p:close()
  ok(count > 0, "found no mod paths to check")
end)

test("packaging: the mod option in mod.json is the one growth_option.tl reads", function()
  local option = ug_require "/urban_development/growth_option.tl"
  local modJson = read(modDir .. "mod.json")
  ok(modJson:find('"key"%s*:%s*"' .. option.KEY .. '"'), "mod.json has no param " .. option.KEY)
  ok(modJson:find('"numbers"%s*:%s*%[%s*0%.0%s*,%s*1%.0%s*%]'), "param numbers are not [0.0, 1.0]")
  ok(modJson:find('"defaultIndex"%s*:%s*0'), "param is not off by default")
end)

test("packaging: the density setting in mod.json is the one growth_option.tl reads, and is on by default", function()
  local option = ug_require "/urban_development/growth_option.tl"
  local param = read(modDir .. "mod.json"):match('"key"%s*:%s*"' .. option.DENSITY_KEY .. '".-}')
  ok(param, "mod.json has no param " .. option.DENSITY_KEY)
  ok(param:find('"numbers"%s*:%s*%[%s*0%.0%s*,%s*1%.0%s*%]'), "param numbers are not [0.0, 1.0]")
  ok(param:find('"defaultIndex"%s*:%s*1'), "param is not on by default")
end)

test("packaging: the description tells players to turn the option off before removing the mod", function()
  local description = read(modDir .. "_metadata/modinfo.json")
  ok(description:find("BEFORE removing", 1, true), "modinfo description lacks the removal warning")
end)
