-- Shared by the depot and the market: the base game's industry builder (industryutil) with a plain box and one
-- model of the game's own. No terminals: a station of the player's has to reach the building (test 1).
-- industryutil builds a station subconstruction from the terminal list even when it is empty, and the engine asserts
-- that a station has a terminal (create_proposal_data.cpp:872, seen in game); params.disableStation skips it.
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

local function withoutStation(updateFn)
	return function(captureParams, params)
		local copy = {}
		for k, v in pairs(params) do copy[k] = v end
		copy.disableStation = true
		return updateFn(captureParams, copy)
	end
end

function data()
	return {
		updateFn = withoutStation(industryutil.makeIndustryUpdateFn(makeData("::/assets/industries/tanks/tank_gasoline.mdl"))),
		marketUpdateFn = withoutStation(industryutil.makeIndustryUpdateFn(makeData("::/assets/industries/msc/msc_barrack.mdl"))),
		preProcessFn = industryutil.makeIndustryPreprocessFn(),
		createTemplateFn = function() return {} end,
	}
end
