-- A fountain on a 22 x 20 m plot (x -6..16, y 0..20), on a 15 m road stub that snaps to a street on the -y side.
-- The stub and snapPoint are the depot test's, which placed fine in the game. personCapacity is set the way a finished
-- landmark sets it (landmarks/landmark_util_serialized.tl): no industry, no stocks, no personNodes.
local constructionutil = require "::/scripts/construction/constructionutil.lua"
local laneutil = require "::/scripts/construction/laneutil.lua"

local CAPACITY = 32
local STUB = 15 -- metres
local X0, X1, DEPTH = -6, 16, 20

local function box(z)
	return { { X1, DEPTH, z }, { X1, 0, z }, { X0, 0, z }, { X0, DEPTH, z } }
end

local function updateFn(captureParams, params)
	local collider = box(8)
	for _, p in ipairs(box(-2)) do collider[#collider + 1] = p end

	local site = {
		-- footpath from the stub's right-hand pavement (6.5 m from its middle) to the fountain
		laneLists = { laneutil.createLane({ { { 6.5, 0, 0 }, { 6.5, 8, 0 } } }, { "PERSON" }, 3, 3, true) },
		models = {},
		groundFaces = { {
			face = box(0),
			modes = { {
				type = "FILL",
				key = "::/industries/shared/gtex/soil.gtex",
				texCoords = { { 1, 1 }, { 1, 0 }, { 0, 0 }, { 0, 1 } },
			} },
		} },
		rules = {},
		tag = 0,
		terrainAlignmentLists = { { type = "EQUAL", faces = { box(0) } } },
		personCapacity = {
			type = "COMMERCIAL",
			capacity = CAPACITY,
			destinationWeight = captureParams.destinationWeight,
			disallowedMoveModes = captureParams.disallowedMoveModes,
		},
	}
	constructionutil.addModelsAndGroups(params, {
		models = { ["::/assets/landmarks/msc/fountain.mdl"] = {
			{ 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 10.5, 10, 0, 1 },
		} },
		curves = { collider = { collider } },
	}, site)

	local old = (params.year or 1990) < 1940
	local tangent = { 0, STUB, 0 }
	return {
		subconstructions = { site },
		cost = 0,
		edgeLists = { {
			type = "STREET",
			params = {
				type = "::/infrastructure/street/constructions/"
					.. (old and "entrance_old.street_template" or "entrance_new.street_template"),
			},
			edges = { { { 0, -STUB, 0 }, tangent }, { { 0, 0, 0 }, tangent } },
			snapNodes = { 0 },
			freeNodes = {},
		} },
		snapPoint = {
			transf = { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -STUB + 5, 0, 1 },
			snapToBaseEdgeTypes = { "STREET" },
		},
	}
end

function data()
	return {
		updateFn = updateFn,
		createTemplateFn = function() return {} end,
	}
end
