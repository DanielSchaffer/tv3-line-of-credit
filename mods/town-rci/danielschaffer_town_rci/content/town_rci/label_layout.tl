-- PURE: how far the RCI tab reaches up under the town label. No engine globals.
-- The tab's rounded top corners must be hidden inside the label, so it overlaps the label's bottom edge. The label is
-- shorter by GROWTH_BAR_SPACE when the town's development is off (TownHudIcon omits the growth bar then), so the
-- overlap shrinks by the same amount and never reaches the text. Facts: the towns reference in docs ("Label height varies").
local M : TownRciLabelLayout = {
  -- Overlap that looks right on a label with the growth bar (seen on screen, 2026-12-27).
  OVERLAP_WITH_GROWTH_BAR = 6,
  -- Height of the growth bar (2 px) plus the 1 px innerSpacing before it, from base/gui hud_icon_master.css.lua.
  GROWTH_BAR_SPACE = 3,
  -- Style class suffixes, one per label variant (see town_label.css.lua).
  SUFFIX_GROWTH_BAR = "growth",
  SUFFIX_NO_GROWTH_BAR = "no-growth",
}

function M.tabOverlap(developmentActive : boolean) : integer
  if developmentActive then return M.OVERLAP_WITH_GROWTH_BAR end
  return M.OVERLAP_WITH_GROWTH_BAR - M.GROWTH_BAR_SPACE
end

function M.suffix(developmentActive : boolean) : string
  return developmentActive and M.SUFFIX_GROWTH_BAR or M.SUFFIX_NO_GROWTH_BAR
end

return M
