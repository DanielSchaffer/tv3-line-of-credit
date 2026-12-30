local attraction_config = require "trexarming_attraction_test::/attraction_test/attraction_config.lua"

function data()
	return attraction_config.make("Test attraction B (weight 2)", 6011, 2.0, {})
end
