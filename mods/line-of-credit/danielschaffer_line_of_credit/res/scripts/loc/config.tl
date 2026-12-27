-- PURE: tier table, defaults, param mapping. No engine globals.
local M : LocConfig = {} as LocConfig

M.STATE_VERSION = 1

M.defaults = {
  eligibilityRank = 2,
  rateMultiplier = 1.0,
  limitMultiplier = 1.0,
  graceMultiplier = 1,
  drawFeePct = 0,
  rolloverMode = "keep_schedule",
  autoDrawAllowed = true,
  rankWeight = 1,
  historyCap = 10,
  offerIntervalMonths = 6,
  offersPerRefresh = 3,
}

M.rolloverModes = { keep_schedule = true, respread = true }

-- Rates are flat surcharges as fractions (base-game semantics).
-- limitFactor multiplies the largest base-loan offer currently shown.
M.tiers = {
  { tier = 1, minScore = 0,  limitFactor = 1, rate = { 0.06, 0.08 }, term = { 24, 36 },  grace = { 0, 1 } },
  { tier = 2, minScore = 3,  limitFactor = 2, rate = { 0.05, 0.07 }, term = { 36, 48 },  grace = { 1, 2 } },
  { tier = 3, minScore = 6,  limitFactor = 3, rate = { 0.04, 0.06 }, term = { 48, 72 },  grace = { 2, 3 } },
  { tier = 4, minScore = 10, limitFactor = 5, rate = { 0.03, 0.05 }, term = { 60, 96 },  grace = { 3, 6 } },
  { tier = 5, minScore = 15, limitFactor = 8, rate = { 0.02, 0.04 }, term = { 72, 120 }, grace = { 6, 12 } },
}

-- mod.json slider/combobox indices -> values
M.paramValues = {
  graceMultiplier = { 0, 0.5, 1, 2 },
  drawFeePct = { 0, 0.005, 0.01, 0.02 },
  rolloverMode = { "keep_schedule", "respread" },
}

-- Maps raw mod params (indices for list params, values otherwise) onto settings.
function M.settingsFromParams(params : any) : {string : any}
  local s : {string : any} = {}
  for k, v in pairs(M.defaults) do s[k] = v end
  if type(params) ~= "table" then return s end
  for k, v in pairs(params as {string : any}) do
    local list = M.paramValues[k]
    if list and type(v) == "number" then
      local index = ((v as number) + 1) as integer -- a non-integer index finds nothing
      if list[index] ~= nil then s[k] = list[index] end
    elseif s[k] ~= nil or k:sub(1, 5) == "debug" then
      s[k] = v
    end
  end
  if not M.rolloverModes[s.rolloverMode as string] then s.rolloverMode = M.defaults.rolloverMode end
  return s
end

return M
