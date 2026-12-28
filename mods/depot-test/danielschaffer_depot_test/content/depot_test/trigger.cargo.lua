-- Trigger cargo (test only): the depot's input stock holds it, one item while deliveries are counted. The base industry
-- window cannot hide an input, so it shows as "District deliveries" with the mixed-cargo icon, which the script fills. No source
-- produces it, so no line can carry it; no category, so towns never ask for it.
function data()
return
	{
		name = _("District deliveries"),
		weightFactor = 1.0,
		order = 901,
		icon = "::/cargos/icons/cargo_mixed.tga",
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
				initialPrice = 0,
				finalPrice = 0,
				decayRate = 0.01,
				decayMod = 0.1,
				decayStart = 50,
			}
		},
		color = { 0.5, 0.5, 0.5},
		loadSpeedFactor = 0.0625,
		timeToDeliverInSeconds = 2250,
	}
end
