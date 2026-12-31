-- District market: takes district goods. An industry construction built with the base game's industryutil, no fields, no terminals.
local industryutil = require "::/industries/industryutil.lua"

local CARGO = "trexarming_urban_development::/urban_development/district_goods.cargo"

function data()
	local constr = {
		description = {
			name = _("District market"),
			description = _("Takes district goods. Shops gather within 300 m of a supplied market."),
			icon = "::/industries/coal_mine/coal_mine.tga",
			previewIcon = "::/industries/coal_mine/coal_mine_preview.tga",
			lockedIcon = "::/industries/coal_mine/coal_mine_locked.tga",
		},
		categoryList = {
			categories = { "temperate.eco", "dry.eco", "tropic.eco", "subarctic.eco" }
		},
		availability = {},
		metadata = { appearanceYears = { 1900, }, },
		order = 1901,
		menuCategory = { categories = {
			{ category = "industries", order = 1901 },   -- only shown in sandbox mode and the map editor
			{ category = "road_buildings", filterCategories = { "cargo" }, order = 6001 },   -- beside the truck stations
		} },
		placementTag = "market",
	}

	local stockListConfig = {
		stocks = { {
			type = "INPUT_STOCK",
			cargoType = CARGO,
			capacity = 400
		} },
		rules = { {
			input = { { 8 } },
			output = { },
			capacity = 20,
		} },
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
		fileName = "site.script@marketUpdateFn",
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
