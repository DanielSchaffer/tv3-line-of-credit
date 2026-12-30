local attraction_config = require "trexarming_attraction_test::/attraction_test/attraction_config.lua"

function data()
	return attraction_config.make("Test attraction C (weight 2, lines only)", 6012, 2.0, { "WALK", "DRIVE" })
end
