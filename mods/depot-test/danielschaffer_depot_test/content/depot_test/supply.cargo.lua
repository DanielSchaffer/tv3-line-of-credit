-- Test cargo, shown as DIY supplies (the id stays supply.cargo): carried by every vehicle that takes UNIVERSAL and GOODS, and with no category, so towns never ask for it.
function data()
return
	{
		name = _("DIY supplies"),
		weightFactor = 1.0,
		order = 900,
		icon = "::/cargos/tools/tools.tga",
		cargoClasses = { "UNIVERSAL", "GOODS" },
		categoryList = {
			categories = {
				"temperate.eco",
				"dry.eco",
				"tropic.eco",
				"subarctic.eco"
			}
		},
		scriptRef = {
			fileName = "::/economy/cargotype.script@incomeFactors.constantFn",
			params = {
				initialPrice = 4,
				finalPrice = 3.2,
				decayRate = 0.01,
				decayMod = 0.1,
				decayStart = 50,
			}
		},
		color = { 0.9, 0.2, 0.6},
		loadSpeedFactor = 0.0625,
		timeToDeliverInSeconds = 2250,
	}
end
