local ssu = require "::/gui/main/stylesheetutil.lua"

function data()
  local result = {}
  local a = ssu.makeAdder(result)

  -- On the left, below the layer and mod buttons, so the middle of the screen, where the camera points, stays free.
  a("Window#urbanDevelopmentHeldPlaces", {
    anchorPoint = { 0, 0 },
    gravity = { 0, 0 },
    margin = { 100, 0, 0, 20 },
    size = { 460, -1 },
  })
  a("Window#urbanDevelopmentHeldPlaces Window::Content", {
    padding = { 8, 8, 8, 8 },
  })
  a([[R::UrbanDevelopmentHeldPlaces ComboBox,
      R::UrbanDevelopmentHeldPlaces Button]], {
    gravity = { -1, 0 },
  })
  a("R::UrbanDevelopmentHeldPlaces ScrollArea", {
    gravity = { -1, 0 },
    maxSize = { -1, 500 },
  })
  a("R::UrbanDevelopmentHeldPlaces TextView", {
    textAutoWrap = true,
  })

  return result
end
