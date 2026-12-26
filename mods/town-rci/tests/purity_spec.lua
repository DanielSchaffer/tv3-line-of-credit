-- Pure modules must not reference engine globals; only town_label.script.lua may.
local test, ok = T.test, T.ok

local here = (arg and arg[0] and arg[0]:match("^(.*[/\\])")) or "./"
local dir = here .. "../danielschaffer_town_rci/content/town_rci/"

for _, name in ipairs({ "config.lua", "demand.lua" }) do
  test("purity: " .. name .. " has no engine globals", function()
    local f = assert(io.open(dir .. name, "r"))
    local src = f:read("*a"); f:close()
    for _, g in ipairs({ "api", "game", "ug_require", "react", "builtin" }) do
      ok(not src:find("%f[%w_]" .. g .. "%f[^%w_]"), name .. " references " .. g)
    end
  end)
end
