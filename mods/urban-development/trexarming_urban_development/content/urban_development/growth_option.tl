-- PURE: the on/off option players set when starting or loading a save. No engine globals and no module loads.
local M : TownControlOption = {}

-- Key of the entry in mod.json "params". Players see it in the mod's options; it is stored in the save.
M.KEY = "town_growth_control"
-- The density rule (density.tl). It only matters while the growth control is on.
M.DENSITY_KEY = "town_density_needs"
-- The adaptive request pace (pace.tl nextPace); Off keeps the fixed cap, for comparison in the test build.
M.ADAPTIVE_KEY = "town_adaptive_requests"

-- The engine hands over the chosen entry of `numbers` (mod.json: 0 = Off, 1 = On). Anything else counts as off.
function M.isOn(raw : any) : boolean
  return raw == 1 or raw == true or raw == "1"
end

-- The density rule and the adaptive pace are on by default, so a save without a value for one counts as on.
function M.isOnByDefault(raw : any) : boolean
  return raw == nil or M.isOn(raw)
end

return M
