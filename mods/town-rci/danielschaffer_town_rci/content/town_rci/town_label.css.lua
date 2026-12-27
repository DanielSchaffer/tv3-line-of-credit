local ssu = require "::/gui/main/stylesheetutil.lua"
local color_util = require "::/gui/main/color_util.tl"
local layout = require "danielschaffer_town_rci::/town_rci/label_layout.tl"

function data()
  local result = {}

  local a = ssu.makeAdder(result)

  local colorDefault = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/main/default_colors.gres")).data
  local transparency = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/main/transparency.gres")).data

  local white = { 1, 1, 1, 1 }
  -- Dark pill backgrounds (white text stays readable): residential green, commercial blue, industrial amber.
  local colors = {
    r = { 0.13, 0.45, 0.20, 1 },
    c = { 0.12, 0.35, 0.68, 1 },
    i = { 0.65, 0.38, 0.06, 1 },
  }

  -- The base rules for the label's contents are keyed on "R::TownHudIcon". The original recipe now runs
  -- inside TownRciHudIcon, so repeat the content rules (not the root rules) under the new name.
  local colorGameplay = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/entity_window/gameplay_colors.gres")).data

  a("R::TownRciHudIcon BoxLayout", {
    innerSpacing = { 2, 2 },
  })
  a("R::TownRciHudIcon BoxLayout!town-population", {
    innerSpacing = { 0, 0 },
  })
  a("R::TownRciHudIcon BoxLayout!town-growth-progress-container", {
    innerSpacing = { 0, 1 },
  })
  a([[R::TownRciHudIcon ProgressBar!town-growth-progress,
      R::TownRciHudIcon R::Component!fake-space-progressbar]], {
    size = { -1, 2 },
  })
  a("R::TownRciHudIcon ProgressBar!town-growth-progress", {
    color = colorGameplay.TownGrowth,
    backgroundImage1 = { fileName = "" },
    backgroundColor1 = colorDefault.Invisible,
    backgroundColor = colorDefault.BaseDark,
    mask = { fileName = "" },
  })
  a([[HudIconManager::Button!hud-lod-far R::TownRciHudIcon ProgressBar,
      HudIconManager::Button!hud-lod-far R::TownRciHudIcon BoxLayout!town-population > ImageView,
      HudIconManager::Button!hud-lod-far R::TownRciHudIcon BoxLayout!town-population > TextView]], {
    visibility = "none",
  })

  -- The tab's top edge is pulled up under the label's bottom edge (negative innerSpacing of the wrapper), so the
  -- surface image's rounded top corners are hidden inside the label body. The label is shorter without the growth bar,
  -- so there is one overlap (and a matching spacer inside the tab) per variant; see label_layout.tl.
  for _, developmentActive in ipairs({ true, false }) do
    local suffix = layout.suffix(developmentActive)
    local overlap = layout.tabOverlap(developmentActive)
    a("R::TownRciHudIcon BoxLayout!rci-wrapper!rci-" .. suffix, {
      innerSpacing = { 0, -overlap },
    })
    a("R::TownRciHudIcon R::Component!rci-tab-spacer!rci-" .. suffix, {
      size = { -1, overlap },
    })
  end

  -- Same surface and colour as the town label, centred under it.
  a("R::TownRciHudIcon R::Component!rci-tab", {
    gravity = { 0.5, 0 },
    innerSpacing = { 0, 0 },
    padding = { 3, 8, 7, 8 },
    backgroundImage1 = {
      fileName = "::/gui/builtin/button/default_surface.tga",
      horizontal = { 0, 9, 21, 30 },
      vertical = { 0, 9, 21, 30 },
    },
    backgroundColor1 = color_util.withTransparencyRaw(colorDefault.BaseDark, transparency.VeryLow),
  })

  a("R::TownRciHudIcon BoxLayout!rci-row", {
    innerSpacing = { 3, 0 },
  })

  a("R::TownRciHudIcon TextView!rci-pill", {
    color = white,
    fontWeight = "Bold",
    size = { layout.PILL_HEIGHT, layout.PILL_HEIGHT },
    textAlignment = { 0.5, 0.5 },
    backgroundImage1 = {
      fileName = "::/gui/builtin/button/default_surface.tga",
      horizontal = { 0, 9, 21, 30 },
      vertical = { 0, 9, 21, 30 },
    },
  })

  -- One width per text length (label_layout.pillWidth), so three digits or a minus sign are not clipped.
  for chars = 1, layout.PILL_MAX_CHARS do
    a("R::TownRciHudIcon TextView!rci-pill!rci-pill-w" .. chars, {
      size = { layout.pillWidth(string.rep("0", chars)), layout.PILL_HEIGHT },
    })
  end

  for key, color in pairs(colors) do
    a("R::TownRciHudIcon TextView!rci-pill-" .. key, { backgroundColor1 = color })
  end

  -- Hidden at the same zoom level as the town population.
  a("HudIconManager::Button!hud-lod-far R::TownRciHudIcon R::Component!rci-tab", {
    visibility = "none",
  })

  return result
end
