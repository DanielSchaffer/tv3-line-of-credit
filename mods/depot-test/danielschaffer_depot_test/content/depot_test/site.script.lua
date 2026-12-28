-- Shared by the depot and the market: the base game's industry builder (industryutil) for the industry, its stocks
-- and one cargo terminal, in a small plot that sits at a road the way the base game's small road buildings do
-- (read from files):
--   * one 15 m STREET edge, entrance_old/_new.street_template, snap node at its far end, and a snapPoint 5 m in
--     from that end with snapToBaseEdgeTypes STREET: as the truck station's entrance_exit module
--     (stations/street/modular_street_station/modules.script.lua) and the road depot
--     (depots/road/road_depot_era_a/road_depot.script.lua). industryutil adds no snapPoint and, given
--     static.curves.street, a country-road stub (plus 120 m of cross streets if street_cross_* are given), so the
--     stub and snapPoint are added here after industryutil's updateFn;
--   * a body of 22 x 20 m (x -6..16, y 0..20); the road is on the -y side;
--   * lanes: in at x=+2.5 and out at x=-2.5, meeting the stub's two car lanes (entrance template: width 5 each);
--   * lane_terminal_<name>: the bay on the in lane (_01 ends and _02 starts at the stop point, (2.5, 12)); _02 is
--     the U-turn to the out lane, so every truck passes the bay.
local industryutil = require "::/industries/industryutil.lua"

local STUB = 15 -- metres, as the base entrance stubs
local X0, X1, DEPTH = -6, 16, 20

local function box(z)
	return { { X1, DEPTH, z }, { X1, 0, z }, { X0, 0, z }, { X0, DEPTH, z } }
end

local function makeData(model, rotate, terminal)
	local collider = box(20)
	for _, p in ipairs(box(-2)) do collider[#collider + 1] = p end
	-- the model stands beside the driveway, centred at (10.5, 10); rotate turns it 90 degrees about z
	local place = rotate
		and { 0, 1, 0, 0, -1, 0, 0, 0, 0, 0, 1, 0, 10.5, 10, 0, 1 }
		or { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 10.5, 10, 0, 1 }

	local data = {
		lanes = { curves = {
			lane_in = { { { 2.5, 0, 0 }, { 2.5, 4, 0 } } },
			lane_out = { { { -2.5, 12, 0 }, { -2.5, 0, 0 } } },
		} },
		static = { curves = {
			collider = { collider },
			ground_face = { box(0) },
		} },
		-- industryutil makes the ground face's texture key from level1.groundTexture or miscConfig.groundTexture;
		-- without one the key is nil and the engine refuses the construction ("Required key not found", key='key').
		level1 = { groundTexture = "::/industries/shared/gtex/soil.gtex", models = { [model] = { place } } },
	}
	local name = "lane_terminal_" .. terminal
	data[name] = { curves = {
		[name .. "_01"] = { { { 2.5, 4, 0 }, { 2.5, 12, 0 } } },
		[name .. "_02"] = { { { 2.5, 12, 0 }, { 2.5, 18, 0 }, { -2.5, 18, 0 }, { -2.5, 12, 0 } } },
		[name .. "_person"] = { { { 5.5, 8, 0 }, { 5.5, 12, 0 } } },
	} }
	return data
end

local function makeUpdateFn(generatedData)
	local industryUpdateFn = industryutil.makeIndustryUpdateFn(generatedData)
	return function(captureParams, params)
		local result = industryUpdateFn(captureParams, params)
		local old = (params.year or 1990) < 1940
		local tangent = { 0, STUB, 0 }
		result.edgeLists = { {
			type = "STREET",
			params = {
				type = "::/infrastructure/street/constructions/"
					.. (old and "entrance_old.street_template" or "entrance_new.street_template"),
			},
			edges = { { { 0, -STUB, 0 }, tangent }, { { 0, 0, 0 }, tangent } },
			snapNodes = { 0 },
			freeNodes = {},
		} }
		result.snapPoint = {
			transf = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -STUB + 5, 0, 1 },
			snapToBaseEdgeTypes = { "STREET" },
		}
		return result
	end
end

function data()
	return {
		updateFn = makeUpdateFn(makeData("::/assets/industries/tanks/tank_gasoline.mdl", false, "output")),
		marketUpdateFn = makeUpdateFn(makeData("::/assets/industries/msc/msc_barrack.mdl", true, "input")),
		preProcessFn = industryutil.makeIndustryPreprocessFn(),
		createTemplateFn = function() return {} end,
	}
end
