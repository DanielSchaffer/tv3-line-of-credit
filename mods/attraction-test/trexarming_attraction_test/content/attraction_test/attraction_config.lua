-- The construction shared by the three test attractions; they differ only in name and personCapacity settings.
local attraction_config = {}

function attraction_config.make(name, order, destinationWeight, disallowedMoveModes)
	local description = {
		name = _(name),
		description = _("Test only: a place people can visit instead of a shop."),
		icon = "::/industries/coal_mine/coal_mine.tga",
		previewIcon = "::/industries/coal_mine/coal_mine_preview.tga",
		lockedIcon = "::/industries/coal_mine/coal_mine_locked.tga",
	}
	local hudIcons = {
		fileName = "::/gui/construction/construction_desc_hud_icons.script@configureDefaultHudIconsFn",
	}
	local menuCategory = { categories = {
		-- in the road menu beside the truck stations, as the depot test's buildings were
		{ category = "road_buildings", filterCategories = { "cargo", "passenger" }, order = order },
	} }
	return {
		description = description,
		categoryList = { categories = { "temperate.eco", "dry.eco", "tropic.eco", "subarctic.eco" } },
		availability = {},
		metadata = { appearanceYears = { 1900, }, },
		order = order,
		menuCategory = menuCategory,
		configureHudIconsScript = hudIcons,
		params = {},
		updateScript = {
			fileName = "site.script@updateFn",
			params = { destinationWeight = destinationWeight, disallowedMoveModes = disallowedMoveModes },
		},
		createTemplateScript = { fileName = "site.script@createTemplateFn", params = {} },
		constructionTemplates = { {
			type = "DYNAMIC",
			configureHudIconsScript = hudIcons,
			availability = { yearFrom = 1900, yearTo = 0 },
			description = description,
			data = { params = {} },
			menuCategory = menuCategory,
		} },
	}
end

return attraction_config
