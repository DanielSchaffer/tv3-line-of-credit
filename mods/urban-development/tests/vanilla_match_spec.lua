-- Checks that what the mod copied from the base growth script still matches the installed copy of the base files.
-- SKIPPED in CI (the base files are not there) and whenever the installed game cannot be found or read.
local test, eq, ok = T.test, T.eq, T.ok
local target = ug_require "/urban_development/town_target.tl"

local function gameDir()
  local home = os.getenv("HOME") or ""
  for _, dir in ipairs({
    os.getenv("TF3_DIR") or "",
    home .. "/Library/Application Support/Steam/steamapps/common/Transport Fever 3",
    home .. "/.local/share/Steam/steamapps/common/Transport Fever 3",
    home .. "/.steam/steam/steamapps/common/Transport Fever 3",
  }) do
    local f = dir ~= "" and io.open(dir .. "/base/content/game_mechanics.zip", "r")
    if f then f:close(); return dir end
  end
end

local function baseFile(dir, name, zip)
  local p = io.popen('unzip -p "' .. dir .. '/base/content/' .. (zip or "game_mechanics") .. '.zip" "' .. name .. '" 2>/dev/null')
  if not p then return nil end
  local src = p:read("*a"); p:close()
  return src ~= "" and src or nil
end

local function pattern(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%s+", "%%s+")) end

test("vanilla match: the copied constants and lines are still in the installed base growth script", function()
  local dir = (not os.getenv("CI")) and gameDir() or nil
  if not dir then print("     (skipped: no installed game, or CI)"); return end
  local src = baseFile(dir, "game_mechanics/towns/town_growth.script.tl")
  if not src then print("     (skipped: could not read town_growth.script.tl)"); return end

  local function number(name)
    local v = src:match("local " .. name .. " <const> = ([%d%.]+)")
    ok(v, "constant " .. name .. " not found in the base growth script")
    return tonumber(v)
  end
  eq(number("MaxTownDistrictFraction"), target.MAX_TOWN_FRACTION, "MaxTownDistrictFraction")
  eq(number("MaxTownDistrictFractionDampenFrom"), target.MAX_TOWN_FRACTION_FROM, "MaxTownDistrictFractionDampenFrom")
  eq(number("MaxMapDistrictFraction"), target.MAX_MAP_FRACTION, "MaxMapDistrictFraction")
  eq(number("MaxMapDistrictFractionDampenFrom"), target.MAX_MAP_FRACTION_FROM, "MaxMapDistrictFractionDampenFrom")

  -- Lines the mod's copies are built on. If one changes, read the base script again and update town_target.tl / xp.tl.
  local lines = {
    "local xpAdd = amount * math_util.round(2 ^ tier)",
    "local toAdd = xpAdd * xpFactor",
    'local logName = "experience_raw_" .. lang_util.formatPlainInt(tier) .. "_" .. source',
    'local logName = "experience_gain_" .. lang_util.formatPlainInt(tier) .. "_" .. source',
    "local newSumLandUse = initialSumLandUse * baseFactor",
    "if math.floor(newSumLandUse) > math.floor(currentSumLandUse) then",
    "pinnedDown[i] = weights[i] < minWeights[i]",
    "pinnedUp[i] = weights[i] > maxWeights[i]",
    "distributeDiff(1.0 - sum)",
    "local extraPersonCapacity = newSumLandUse - currentSumLandUse",
    "if newWorldLandUse[i] / sumNewWorldLandUse >= MaxMapDistrictFractionDampenFrom then",
    "if newTownLandUse[i] / sumNewTownLandUse >= MaxTownDistrictFractionDampenFrom then",
    "math.ceil((nextLevelExp - currentLevelExp) * amount)",
    "local residentialUsage = math_util.clamp(lineUsage * town_util.LineUsageRatingMultiplier, 0, 1)",
    "residentialUsage = (residentialUsage + math_util.clamp(residentialSupply / residentialDemand, 0, 1)) / 2",
    "local newMax = math_util.mapClamp(newWorldLandUse[i] / sumNewWorldLandUse, MaxMapDistrictFractionDampenFrom, MaxMapDistrictFraction, 1.0, MaxMapDistrictFraction)",
    "local newMax = math_util.mapClamp(newTownLandUse[i] / sumNewTownLandUse, MaxTownDistrictFractionDampenFrom, MaxTownDistrictFraction, 1.0, MaxTownDistrictFraction)",
    "state2.townState[debugAddExperienceParam.entity].experience = prevExp + debugAddExperienceParam.amount",
  }
  for _, line in ipairs(lines) do
    ok(src:find(pattern(line)), "changed in the base growth script: " .. line)
  end

  -- The premise: experience is dropped for a town with development off, but the debug event is not.
  ok(src:find(pattern("if not (api.engine.getComponent(townEntity, api.type.ComponentType.TOWN) as Engine.Component.Town).developmentActive then") .. "%s+return"),
    "addExperience no longer returns early for a town with development off: the mod would count experience twice")
  ok(src:find(pattern('elseif name == "addExperiencePercentage"')), "addExperiencePercentage event gone")
  ok(src:find(pattern('name == "_debugAddExperience"')), "_debugAddExperience event gone")

  -- Tier rules for a passenger arriving (same town 0, neighbour 1, other 2, not a town building none).
  ok(src:find(pattern("tier = 1")) and src:find(pattern("tier = 2")) and src:find(pattern("tier = 0")), "passenger tiers changed")
  ok(src:find(pattern("townBuildingFrom.town ~= townBuilding.town")), "passenger tier rule changed")

  -- Reused base functions the engine script calls must still exist.
  local util = baseFile(dir, "game_mechanics/towns/town_util.tl")
  ok(util and util:find("function town_util.getXpFactor", 1, true), "town_util.getXpFactor gone")
  ok(util:find("function town_util.getCargoSupplyDemands", 1, true), "town_util.getCargoSupplyDemands gone")
  ok(util:find("town_util.LineUsageRatingMultiplier", 1, true), "LineUsageRatingMultiplier gone")
  local cargo = baseFile(dir, "game_mechanics/towns/town_cargo_util.tl")
  ok(cargo and cargo:find("town_cargo_util.getGrowthFactor", 1, true) and cargo:find("town_cargo_util.getLevelAndFraction", 1, true), "town_cargo_util functions gone")
  ok(cargo:find("growthPerTick", 1, true), "growthPerTick gone")
end)

test("vanilla match: the town level card the mod copied is still in the installed base GUI", function()
  local dir = (not os.getenv("CI")) and gameDir() or nil
  if not dir then print("     (skipped: no installed game, or CI)"); return end
  local src = baseFile(dir, "gui/entity_window/town/town_eow.script.tl", "gui")
  if not src then print("     (skipped: could not read town_eow.script.tl)"); return end

  -- Lines town_card.script.tl copies. If one changes, read the base widget again and update the copy.
  for _, line in ipairs({
    "town_cargo_util.getLevelAndFraction(exp)",
    '"::/game_mechanics/towns/town_util_parallel.script@town_util_parallel.getTownLevelWidgetState"',
    '"::/game_mechanics/towns/town_util_parallel.script@town_util_parallel.getTownCapacityUsages"',
    'text = _("Town Development Inactive")',
    "town_react_util.TownPopulationWidget",
    "town_eow.TownLevelPlugin = react.RegisterPluginRecipe(",
  }) do
    ok(src:find(pattern(line)), "changed in the base town window: " .. line)
  end
end)
