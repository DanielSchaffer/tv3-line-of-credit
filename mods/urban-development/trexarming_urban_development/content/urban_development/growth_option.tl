-- PURE: the on/off option players set when starting or loading a save. No engine globals and no module loads.
local M : TownControlOption = {}

-- Key of the entry in mod.json "params". Players see it in the mod's options; it is stored in the save.
M.KEY = "town_growth_control"
-- The density rule (density.tl). It only matters while the growth control is on.
M.DENSITY_KEY = "town_density_needs"

-- The engine hands over the chosen entry of `numbers` (mod.json: 0 = Off, 1 = On). Anything else counts as off.
function M.isOn(raw : any) : boolean
  return raw == 1 or raw == true or raw == "1"
end

-- The density rule is on by default, so a save without a value for it counts as on.
function M.isDensityOn(raw : any) : boolean
  return raw == nil or M.isOn(raw)
end

return M
