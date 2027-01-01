local ssu = require "::/gui/main/stylesheetutil.lua"
local color_util = require "::/gui/main/color_util.tl"

function data()
  local result = {}

  local a = ssu.makeAdder(result)

  local colorDefault = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/main/default_colors.gres")).data
  local transparency = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/main/transparency.gres")).data
  local colorGameplay = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/entity_window/gameplay_colors.gres")).data

  -- The base rules for the level widget (gui/entity_window/entity_window.css.lua) are keyed on "R::TownLevelWidget";
  -- repeated for the mod's copy (town_card.script.tl).
  local surface = { fileName = "::/gui/builtin/button/compact_surface.tga", horizontal = { 0, 4, 8, 12 }, vertical = { 0, 4, 8, 12 } }
  a("R::UrbanDevelopmentTownLevelWidget ProgressBar", {
    size = { -1, 8 },
    margin = { 6, 0, 6, 0 },
    color = colorGameplay.TownGrowth,
    backgroundColor1 = color_util.withTransparencyRaw(colorDefault.BaseVeryLight, transparency.VeryLow),
    backgroundImage1 = surface,
    mask = surface,
  })
  a("R::UrbanDevelopmentTownLevelWidget ImageView!growth-state-icon", {
    margin = { 0, 0, 0, 8 },
  })

  return result
end
