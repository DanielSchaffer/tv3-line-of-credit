-- Purity and loading checks. Only town_label.script.tl may touch engine globals; everything else must load the
-- way the game would load it.
local test, ok, eq = T.test, T.ok, T.eq

local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
local dir = here .. "../trexarming_urban_development/content/urban_development/"
local PURE = { "config.tl", "demand.tl", "label_layout.tl", "town_target.tl", "xp.tl", "pace.tl", "roads.tl", "growth_option.tl", "growth_config.tl", "growth_log.tl", "growth_state.tl", "site_score.tl", "site_needs.tl", "type_steering.tl", "stop_usage.tl", "districts.tl", "density.tl", "held_places.tl", "depot_rule.tl" }

local function read(name)
  local f = assert(io.open(dir .. name, "r"))
  local src = f:read("*a"); f:close()
  return src
end

local function listFiles()
  local p = assert(io.popen('ls "' .. dir .. '"'))
  local out = {}
  for name in p:lines() do if name:match("%.lua$") or name:match("%.tl$") then out[#out + 1] = name end end
  p:close()
  return out
end

for _, name in ipairs(PURE) do
  test("purity: " .. name .. " has no engine globals", function()
    local src = read(name)
    for _, g in ipairs({ "api", "game", "ug_require", "react", "builtin" }) do
      ok(not src:find("%f[%w_]" .. g .. "%f[^%w_]"), name .. " references " .. g)
    end
  end)

  test("loading: " .. name .. " loads through the game's resolver and returns a table", function()
    eq(type(LOADER.require("/urban_development/" .. name)), "table")
  end)
end

test("loading: pure modules do not require anything", function()
  for _, name in ipairs(PURE) do
    ok(not read(name):find("require"), name .. " requires a module")
  end
end)

-- The game's require only resolves paths ending in .lua or .tl, and the file must exist in the mod. The runner's
-- package.path would hide a dotted name such as "urban_development.config", so check every module load in the mod.
-- Base-game paths ("::/...") are checked for the extension only: the base game is not available here.
for _, name in ipairs(listFiles()) do
  test("loading: " .. name .. " only requires paths the game resolves", function()
    local src = read(name)
    for path in src:gmatch("require%s*%(?%s*[\"']([^\"']+)[\"']") do
      local rel, why = GAME_REQUIRE.resolve(path, "trexarming_urban_development", "urban_development/" .. name)
      if rel then
        local f = io.open(here .. "../trexarming_urban_development/content/" .. rel, "r")
        ok(f, name .. " requires missing file " .. rel)
        f:close()
      else
        ok(path:match("^::/") and (path:match("%.lua$") or path:match("%.tl$")), name .. ": " .. why)
      end
    end
  end)
end

-- Files the engine runs as data() files are Lua (.res.lua, .css.lua); a .script.lua is a data() file too.
-- A .tl file returns its module table and defines no data().
for _, name in ipairs(listFiles()) do
  if name:match("%.script%.lua$") or name:match("%.res%.lua$") or name:match("%.css%.lua$") then
    test("loading: " .. name .. " defines data() and does not return a module", function()
      local src = read(name)
      ok(src:find("\nfunction data%(%)") or src:find("^function data%(%)"), name .. " lacks function data()")
      ok(not src:find("\nreturn M%s*$"), name .. " returns a module table")
    end)
  elseif name:match("%.tl$") then
    test("loading: " .. name .. " returns its module and defines no data()", function()
      local src = read(name)
      ok(not src:find("function data%(%)"), name .. " defines data()")
      ok(src:find("\nreturn [^\n]+") or src:find("\nreturn%s*{"), name .. " does not return a module")
    end)
  end
end
