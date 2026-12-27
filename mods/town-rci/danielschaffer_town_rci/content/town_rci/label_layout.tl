-- PURE: how far the RCI tab reaches up under the town label. No engine globals.
-- The tab overlaps the label's bottom edge so that it looks attached, but must not cover any text. The text's lowest
-- ink (descenders, parentheses) ends at the label's bottom edge when development is off; with the growth bar the label
-- is GROWTH_BAR_SPACE taller below the text, which is the most the tab may reach up. So the overlap is
-- GROWTH_BAR_SPACE with the growth bar and 0 without. Facts: the towns reference in docs ("Label height varies").
local M : TownRciLabelLayout = {
  -- Overlap on a label with the growth bar: the room between the text's lowest ink and the label's bottom edge.
  OVERLAP_WITH_GROWTH_BAR = 3,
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
