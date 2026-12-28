-- Test depot (test only). An industry construction built with the base game's industryutil, no fields, no terminals.
local industryutil = require "::/industries/industryutil.lua"

local CARGO = "danielschaffer_depot_test::/depot_test/supply.cargo"
local TRIGGER = "danielschaffer_depot_test::/depot_test/trigger.cargo"

function data()
	local constr = {
		description = {
			name = _("Test depot"),
			description = _("Test only: makes the test supply cargo with no input."),
			icon = "::/industries/coal_mine/coal_mine.tga",
			previewIcon = "::/industries/coal_mine/coal_mine_preview.tga",
			lockedIcon = "::/industries/coal_mine/coal_mine_locked.tga",
		},
		categoryList = {
			categories = { "temperate.eco", "dry.eco", "tropic.eco", "subarctic.eco" }
		},
		availability = {},
		metadata = { appearanceYears = { 1900, }, },
		order = 1900,
		menuCategory = { categories = {
			{ category = "industries", order = 1900 },   -- only shown in sandbox mode and the map editor
			{ category = "road_buildings", filterCategories = { "cargo" }, order = 6000 },   -- beside the truck stations
		} },
		placementTag = "depot",
	}

	local stockListConfig = {
		stocks = { {
			-- Hidden: the rule needs one item of it per batch. The game script sets it to 1 while deliveries are counted and
			-- to 0 otherwise (depot_test.script.tl), so with no deliveries the rule never applies and no wait is started.
			type = "INPUT_STOCK",
			cargoType = TRIGGER,
			capacity = 2
		}, {
			type = "OUTPUT_STOCK",
			cargoType = CARGO,
			capacity = 400
		} },
		rules = { {
			input = { { 1 } },   -- one trigger item per batch
			output = { [CARGO] = 1 },   -- one item per batch, so a batch is small and the wait between batches short
			capacity = 800,             -- the wait shrinks as capacity grows: 796 / 800 days at productivity 1 (depot_rule.tl,
			                            -- WAIT_DAYS_AT_CAPACITY_1)
		} },
		industrialCapacity = 20,
	}

	local terminalConfig = { terminals = { }, }
	local fieldConfig = nil
	local miscConfig = { }
	local emissionConfig = {
		main = {
			{ noise = 0.0, pollution = 0.0 },
			{ noise = 0.0, pollution = 0.0 },
			{ noise = 0.0, pollution = 0.0 },
			{ noise = 0.0, pollution = 0.0 },
		},
	}

	constr.isIndustry = true
	constr.configureHudIconsScript = {
		fileName = "::/gui/construction/construction_desc_hud_icons.script@configureIndustryHudIconsFn",
	}
	constr.params = industryutil.makeIndustryParams(stockListConfig, fieldConfig)
	constr.updateScript = {
		fileName = "site.script@updateFn",
		params = {
			stockListConfig = stockListConfig,
			terminalConfig = terminalConfig,
			fieldConfig = fieldConfig,
			miscConfig = miscConfig,
			emissionConfig = emissionConfig,
		}
	}
	constr.preProcessScript = { fileName = "site.script@preProcessFn", params = {} }
	constr.createTemplateScript = { fileName = "site.script@createTemplateFn", params = {} }
	constr.constructionTemplates = { {
		type = "DYNAMIC",
		configureHudIconsScript = constr.configureHudIconsScript,
		availability = { yearFrom = 1900, yearTo = 0 },
		description = constr.description,
		data = { params = {} },
		menuCategory = constr.menuCategory,
	} }

	return constr
end
