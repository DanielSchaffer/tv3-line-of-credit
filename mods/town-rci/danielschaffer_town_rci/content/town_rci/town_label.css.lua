local ssu = require "::/gui/main/stylesheetutil.lua"
local color_util = require "::/gui/main/color_util.tl"
local layout = require "danielschaffer_town_rci::/town_rci/label_layout.tl"
local bars = require "danielschaffer_town_rci::/town_rci/bars.tl"

function data()
  local result = {}

  local a = ssu.makeAdder(result)

  local colorDefault = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/main/default_colors.gres")).data
  local transparency = api.gui.genericRep.get(api.gui.genericRep.find("::/gui/main/transparency.gres")).data

  -- Bar colours, bright, because they sit directly on the dark label: residential green, commercial blue, industrial orange.
  local colors = {
    r = { 0.20, 0.70, 0.30, 1 },
    c = { 0.25, 0.55, 0.95, 1 },
    i = { 0.95, 0.55, 0.10, 1 },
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

  -- A nearly flat 9-slice (1 px corners) so a thin bar is not distorted.
  local flatSurface = {
    fileName = "::/gui/builtin/button/default_surface.tga",
    horizontal = { 0, 1, 29, 30 },
    vertical = { 0, 1, 29, 30 },
  }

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
    innerSpacing = { 4, 0 },
  })

  -- Bars: every part of a column is BAR_WIDTH wide; heights come from one class per step (bars.STEPS, bars.STEP_PX).
  local barWidth = bars.BAR_WIDTH
  a("R::TownRciHudIcon BoxLayout!rci-bar", {
    innerSpacing = { 0, 0 },
  })
  for n = 1, bars.STEPS do
    a("R::TownRciHudIcon R::Component!rci-h" .. n, {
      size = { barWidth, n * bars.STEP_PX },
    })
  end
  -- Middle line: in the land-use colour, so R, C and I can be told apart where a bar is empty.
  a("R::TownRciHudIcon R::Component!rci-axis", {
    size = { barWidth, bars.AXIS_PX },
    backgroundImage1 = flatSurface,
  })
  a("R::TownRciHudIcon R::Component!rci-fill", {
    backgroundImage1 = flatSurface,
  })
  for key, color in pairs(colors) do
    a("R::TownRciHudIcon R::Component!rci-fill!rci-fill-" .. key, { backgroundColor1 = color })
    a("R::TownRciHudIcon R::Component!rci-axis!rci-axis-" .. key, { backgroundColor1 = color })
  end

  -- Hidden at the same zoom level as the town population.
  a("HudIconManager::Button!hud-lod-far R::TownRciHudIcon R::Component!rci-tab", {
    visibility = "none",
  })

  return result
end
