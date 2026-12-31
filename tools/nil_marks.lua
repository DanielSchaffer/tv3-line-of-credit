-- Adds nil marks to the game's declarations for values that can be nil. Teal can't override a field of a game
-- record (a second declaration is ignored), so this writes marked copies of the files concerned into
-- .build/nil-marks (gitignored, rewritten on every run) and tlconfig.lua puts that folder ahead of the game's.
-- What the marks do and don't catch: docs/api/teal.md.
local OUT = ".build/nil-marks"

-- Each mark: a file under the game folder, and the declarations in it that get "| nil".
local MARKS = {
  {
    file = "base/tealdef/game_mechanics/towns/towns.d.tl",
    fields = { marketingParams = "TownMarketingMetadata%.ConstructionDesc" },
  },
  {
    file = "api/tealdef/api/engine/util.d.tl",
    returns = {
      "makeRailroadCrossingProposal", "makeSignalTypeProposal", "makeIndustrySpawnProposal", "createProposalRemove",
      "createProposalReplaceConstruction", "createIndustryProposal", "refreshConstruction",
    },
  },
}

local function mark(text, pattern, name, file)
  local marked, count = text:gsub(pattern, "%1 | nil")
  if count ~= 1 then error("tools/nil_marks.lua: expected one declaration of " .. name .. " in " .. file .. ", found " .. count, 0) end
  return marked
end

-- Writes the marked copies and returns the include folders that hold them.
return function(gameDir)
  local includes = {}
  for _, m in ipairs(MARKS) do
    local f = assert(io.open(gameDir .. "/" .. m.file, "r"))
    local text = f:read("*a")
    f:close()
    for field, typeName in pairs(m.fields or {}) do
      text = mark(text, "(%f[%w]" .. field .. " : " .. typeName .. ")", field, m.file)
    end
    for _, name in ipairs(m.returns or {}) do
      text = mark(text, "(%f[%w]" .. name .. " : function%b() : Proposal)", name, m.file)
    end
    -- The path below the tealdef folder is the module name, so the copy keeps it.
    local root, rel = m.file:match("^(.-)/tealdef/(.*)$")
    local out = OUT .. "/" .. root .. "/" .. rel
    os.execute('mkdir -p "' .. out:match("^(.*)/") .. '"')
    local w = assert(io.open(out, "w"))
    w:write(text)
    w:close()
    includes[#includes + 1] = OUT .. "/" .. root
  end
  return includes
end
