-- Shared by the depot and the market: the base game's industry builder (industryutil) with a plain box, one model of
-- the game's own, a street connection and one cargo terminal, laid out the way the base industries do it
-- (coal_mine.script.lua, forest.script.lua; read from files):
--   * static.curves.street + street_cross_01/_02: a stub from the box edge to a cross street that joins the road
--     network, so the building sits at a road like a base industry;
--   * lanes.curves: the loop a truck drives inside the box, from the stub's entry lane to its exit lane;
--   * ground_face, painted with the base game's soil ground texture (level1.groundTexture);
--   * lane_terminal_<name>: the bay (_01 and _02 meet at the stop point) with a siding off the loop, as a base
--     industry's terminal, so lines can stop at the building itself.
local industryutil = require "::/industries/industryutil.lua"

local identity = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }

local X, Y = 25, 30 -- half size of the box

local function box(z)
	return { { X, Y, z }, { X, -Y, z }, { -X, -Y, z }, { -X, Y, z } }
end

local function makeData(model, terminal)
	local collider = box(20)
	for _, p in ipairs(box(-2)) do collider[#collider + 1] = p end

	local data = {
		lanes = { curves = {
			-- in at x=2, along the box to the far end, back at x=-2 to the exit; the stub is at x=0
			lane_01 = { { { 2, -Y, 0 }, { 2, -26, 0 }, { 2, -24, 0 }, { 2, -20, 0 } } },
			lane_02 = { { { 2, -20, 0 }, { 2, -7, 0 }, { 2, 7, 0 }, { 2, 20, 0 } } },
			lane_03 = { { { 2, 20, 0 }, { 2, 26, 0 }, { -2, 26, 0 }, { -2, 20, 0 } } },
			lane_04 = { { { -2, 20, 0 }, { -2, 5, 0 }, { -2, -15, 0 }, { -2, -Y, 0 } } },
		} },
		static = { curves = {
			collider = { collider },
			ground_face = { box(0) },
			street = { { { 0, -40, 0 }, { 0, -Y, 0 } } },
			street_cross_01 = { { { 0, -40, 0 }, { 60, -40, 0 } } },
			street_cross_02 = { { { 0, -40, 0 }, { -60, -40, 0 } } },
		} },
		-- industryutil makes the ground face's texture key from level1.groundTexture or miscConfig.groundTexture;
		-- without one the key is nil and the engine refuses the construction ("Required key not found", key='key').
		level1 = { groundTexture = "::/industries/shared/gtex/soil.gtex", models = { [model] = { identity } } },
	}
	local name = "lane_terminal_" .. terminal
	-- a siding off the loop at (2,-20), the stop at (15,0), back onto the loop at (2,20)
	data[name] = { curves = {
		[name .. "_01"] = { { { 2, -20, 0 }, { 2, -12, 0 }, { 15, -8, 0 }, { 15, 0, 0 } } },
		[name .. "_02"] = { { { 15, 0, 0 }, { 15, 8, 0 }, { 2, 12, 0 }, { 2, 20, 0 } } },
		[name .. "_person"] = { { { 17, -3, 0 }, { 17, -1, 0 }, { 17, 1, 0 }, { 17, 3, 0 } } },
	} }
	return data
end

function data()
	return {
		updateFn = industryutil.makeIndustryUpdateFn(makeData("::/assets/industries/tanks/tank_gasoline.mdl", "output")),
		marketUpdateFn = industryutil.makeIndustryUpdateFn(makeData("::/assets/industries/msc/msc_barrack.mdl", "input")),
		preProcessFn = industryutil.makeIndustryPreprocessFn(),
		createTemplateFn = function() return {} end,
	}
end
