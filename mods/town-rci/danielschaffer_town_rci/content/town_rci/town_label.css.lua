local ssu = require "::/gui/main/stylesheetutil.lua"

function data()
  local result = {}

  local a = ssu.makeAdder(result)

  local white = { 1, 1, 1, 1 }
  -- Dark pill backgrounds (white text stays readable): residential green, commercial blue, industrial amber.
  local colors = {
    r = { 0.13, 0.45, 0.20, 1 },
    c = { 0.12, 0.35, 0.68, 1 },
    i = { 0.65, 0.38, 0.06, 1 },
  }

  a("R::TownRciHudIcon BoxLayout!rci-row", {
    gravity = { 0.5, 0 },
    innerSpacing = { 3, 0 },
  })

  a("R::TownRciHudIcon TextView!rci-pill", {
    color = white,
    fontWeight = "Bold",
    padding = { 1, 6, 1, 6 },
    backgroundImage1 = {
      fileName = "::/gui/builtin/button/default_surface.tga",
      horizontal = { 0, 9, 21, 30 },
      vertical = { 0, 9, 21, 30 },
    },
  })

  for key, color in pairs(colors) do
    a("R::TownRciHudIcon TextView!rci-pill-" .. key, { backgroundColor1 = color })
  end

  -- Hidden at the same zoom level as the town population.
  a("HudIconManager::Button!hud-lod-far R::TownRciHudIcon BoxLayout!rci-row", {
    visibility = "none",
  })

  return result
end
