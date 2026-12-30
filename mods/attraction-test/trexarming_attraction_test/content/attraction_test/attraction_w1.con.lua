local attraction_config = require "trexarming_attraction_test::/attraction_test/attraction_config.lua"

function data()
	return attraction_config.make("Test attraction A (weight 1)", 6010, 1.0, {})
end
