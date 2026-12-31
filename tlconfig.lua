-- Teal configuration, read by tools/tl.sh from the repository root.
--
-- Declarations come from the installed game (api/tealdef, base/tealdef), found in this order:
--   1. $TF3_DIR (the game's install folder)
--   2. the default Steam locations on macOS, Linux and Windows
-- With TL_STUBS=1 the small stand-ins in ci/stubs are used instead; that is what CI does, and it checks
-- much less (see docs/api/teal.md). The game's files are read in place and never committed to this repo;
-- tools/nil_marks.lua writes marked copies of two of them into .build/.
local function exists(path)
  local f = io.open(path, "r")
  if f then f:close() end
  return f ~= nil
end

local function gameDir()
  local home = os.getenv("HOME") or os.getenv("USERPROFILE") or ""
  local candidates = {
    os.getenv("TF3_DIR") or "",
    home .. "/Library/Application Support/Steam/steamapps/common/Transport Fever 3",
    home .. "/.local/share/Steam/steamapps/common/Transport Fever 3",
    home .. "/.steam/steam/steamapps/common/Transport Fever 3",
    "C:/Program Files (x86)/Steam/steamapps/common/Transport Fever 3",
  }
  for _, dir in ipairs(candidates) do
    if dir and dir ~= "" and exists(dir .. "/api/tealdef/api_def.d.tl") then return dir end
  end
end

local include_dir = {
  "tealdef",                       -- all_def.tl, loaded as the global environment
  "mods/line-of-credit/tealdef",   -- our own declarations
  "mods/urban-development/tealdef",
}

if os.getenv("TL_STUBS") == "1" then
  include_dir[#include_dir + 1] = "ci/stubs"
else
  local dir = gameDir()
  if not dir then
    error("Transport Fever 3 not found. Set TF3_DIR to its install folder, or TL_STUBS=1 to use ci/stubs.", 0)
  end
  include_dir[#include_dir + 1] = dir .. "/api/tealdef"
  include_dir[#include_dir + 1] = dir .. "/base/tealdef"
  -- tl searches later entries first, so the marked copies shadow the game's files.
  for _, marked in ipairs(dofile("tools/nil_marks.lua")(dir)) do
    include_dir[#include_dir + 1] = marked
  end
end

return {
  include_dir = include_dir,
  global_env_def = "all_def",
  -- The generated Lua (tools/build-lua.sh) must run on Lua 5.2, the version the game embeds, without compat53.
  gen_target = "5.1",
  gen_compat = "off",
}
