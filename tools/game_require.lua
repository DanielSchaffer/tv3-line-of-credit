-- Test stand-in for the game's `ug_require`, following the rules in the game's base/init.lua
-- (inside base/content/base.zip). Lua 5.2.
--
-- The game's require only resolves paths that end in .lua or .tl:
--   "<modId>::/dir/file.ext"  absolute in a mod
--   "/dir/file.ext"           absolute in the requiring file's mod
--   "::/dir/file.ext"         base game (not available here)
--   "dir/file.ext"            relative to the requiring file
-- A dotted name such as "urban_development.config" is not found. This stand-in refuses anything the game would
-- not resolve, and for a .tl file loads the Lua that tools/build-lua.sh generated from it.
local M = {}

local function endsWith(s, e) return s:sub(-#e) == e end
local function dirOf(p) return p:match("^(.*)/[^/]*$") or "" end

-- Returns the file's path inside the mod ("urban_development/config.tl"), or nil, reason.
-- `current` is the mod path of the requiring file ("" at top level).
function M.resolve(path, modId, current)
  if not (endsWith(path, ".lua") or endsWith(path, ".tl")) then
    return nil, "the game only resolves paths ending in .lua or .tl: " .. path
  end
  if path:find("..", 1, true) then return nil, "'..' is not allowed in references: " .. path end
  local prefix, rest = path:match("^(.-)::(.*)$")
  if prefix then
    if prefix == "" then return nil, "base-game module, not available in tests: " .. path end
    if prefix ~= modId then return nil, "module of another mod, not available in tests: " .. path end
    return (rest:gsub("^/+", ""))
  end
  if path:sub(1, 1) == "/" then return (path:gsub("^/+", "")) end
  local dir = dirOf(current)
  return dir == "" and path or (dir .. "/" .. path)
end

-- opts: modId, sourceRoot (the mod's content folder), buildRoot (its generated Lua; same layout).
-- Sets the global ug_require and returns the loader.
function M.install(opts)
  local loader = { loaded = {}, stack = {}, opts = opts }

  local function exists(p)
    local f = io.open(p, "r")
    if f then f:close() end
    return f ~= nil
  end

  function loader.require(path)
    local current = loader.stack[#loader.stack] or ""
    local rel, why = M.resolve(path, opts.modId, current)
    if not rel then error(why, 2) end
    if loader.loaded[rel] ~= nil then return loader.loaded[rel] end
    local source = opts.sourceRoot .. "/" .. rel
    if not exists(source) then error("no such file in the mod: " .. rel .. " (required as " .. path .. ")", 2) end
    local file = source
    if endsWith(rel, ".tl") then
      file = opts.buildRoot .. "/" .. rel:gsub("%.tl$", ".lua")
      if not exists(file) then error("not built: " .. file .. " (run tools/build-lua.sh)", 2) end
    end
    local chunk, err = loadfile(file)
    if not chunk then error(err, 2) end
    loader.stack[#loader.stack + 1] = rel
    local ok, result = pcall(chunk)
    loader.stack[#loader.stack] = nil
    if not ok then error(result, 0) end
    loader.loaded[rel] = result
    return result
  end

  _G.ug_require = loader.require
  return loader
end

return M
