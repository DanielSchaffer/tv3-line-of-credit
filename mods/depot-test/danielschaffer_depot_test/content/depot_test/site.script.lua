-- Shared by the depot and the market: the base game's industry builder (industryutil) with a plain box and one
-- model of the game's own. No terminals: a station of the player's has to reach the building (test 1).
local industryutil = require "::/industries/industryutil.lua"

local identity = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }

local function makeData(model)
	local h = 15
	local points = {}
	for _, z in ipairs({ 0, 20 }) do
		for _, x in ipairs({ -h, h }) do
			for _, y in ipairs({ -h, h }) do
				points[#points + 1] = { x, y, z }
			end
		end
	end
	return {
		static = { curves = { collider = { points } } },
		level1 = { models = { [model] = { identity } } },
	}
end

function data()
	return {
		updateFn = industryutil.makeIndustryUpdateFn(makeData("::/assets/industries/tanks/tank_gasoline.mdl")),
		marketUpdateFn = industryutil.makeIndustryUpdateFn(makeData("::/assets/industries/msc/msc_barrack.mdl")),
		preProcessFn = industryutil.makeIndustryPreprocessFn(),
		createTemplateFn = function() return {} end,
	}
end
