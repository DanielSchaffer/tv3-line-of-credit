-- ENGINE: locks the map's plain country roads around a town, so the town developer does not turn them into town streets
-- (BaseEdge.roadDevelopmentLocked), and takes those locks off again. The lock is set without player ownership, which is
-- what the game's Locking Tool adds and what brings upkeep. A script changes a road by building it anew, so the segment
-- gets a new entity; its two nodes stay, and `locked` records the segments by them.
-- Only templates that are both `country` and `simBuildable` count: highways, tram track and the bus lane and barrier
-- roads are `country` only. And only sections that are nobody's are touched: not the player's roads (the Locking Tool's
-- among them), not roads that belong to a construction, and not roads already locked.
local M : TownRoadLock = {}

local function nodeKey(base : Engine.Component.BaseEdge) : string
  local a, b = base.node0 as integer, base.node1 as integer
  return math.floor(math.min(a, b)) .. ":" .. math.floor(math.max(a, b))
end

local function nobodys(edge : Engine.Entity) : boolean
  return api.engine.getComponent(edge, api.type.ComponentType.PLAYER_OWNED) == nil
    and api.engine.system.streetConnectorSystem.getConstructionEntityForEdge(edge) < 0
end

local function baseOf(edge : Engine.Entity) : Engine.Component.BaseEdge
  return api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE) as Engine.Component.BaseEdge
end

-- Builds the same segment again with the lock set or cleared. No build context and not player initiated.
local function send(edge : Engine.Entity, base : Engine.Component.BaseEdge, value : boolean)
  local segment = api.type.SegmentAndEntity.new()
  segment.entity = -1 as Engine.Entity
  base.roadDevelopmentLocked = value
  segment.comp = base
  segment.type = 0   -- street
  segment.streetEdge = api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE_STREET) as Engine.Component.BaseEdgeStreet
  local proposal = api.type.SimpleProposal.new()
  proposal.streetProposal.edgesToRemove = { edge }
  proposal.streetProposal.edgesToAdd = { segment }
  api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, false, false))
end

local function plainCountry(template : string) : boolean
  local t = api.res.streetTemplateRep.get(api.res.streetTemplateRep.find(template))
  return t.country and t.simBuildable
end

-- The plain country road sections within `radius` of (x, y) that are nobody's and not locked.
function M.open(x : number, y : number, radius : number) : {Engine.Entity}
  local out : {Engine.Entity} = {}
  for _, edge in ipairs(api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(x, y), radius, api.type.ComponentType.BASE_EDGE)) do
    if api.engine.getComponent(edge, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
      local base = baseOf(edge)
      if not base.roadDevelopmentLocked and plainCountry(base.roadTemplate) and nobodys(edge) then
        out[#out + 1] = edge
      end
    end
  end
  return out
end

-- Locks the open sections around (x, y) that the mod has not locked before (one the player unlocked stays unlocked).
-- `save` runs after they are recorded and before the first is sent, so a lock can always be taken off again.
-- Returns how many were sent and the first error.
function M.lock(x : number, y : number, radius : number, locked : {string : boolean}, save : function()) : integer, string
  local edges : {Engine.Entity} = {}
  for _, edge in ipairs(M.open(x, y, radius)) do
    local key = nodeKey(baseOf(edge))
    if not locked[key] then
      locked[key] = true
      edges[#edges + 1] = edge
    end
  end
  if #edges == 0 then return 0, nil end
  save()
  local sent, failure = 0, nil as string
  for _, edge in ipairs(edges) do
    local ok, err = pcall(function() : string send(edge, baseOf(edge), true); return "" end)
    if ok then sent = sent + 1 else failure = failure or tostring(err) end
  end
  return sent, failure
end

-- Takes the mod's locks off. A record goes when its section is dealt with; one whose send throws stays for the next try.
-- Returns how many were sent and the first error.
function M.unlock(locked : {string : boolean}) : integer, string
  if next(locked) == nil then return 0, nil end
  local node2edges = api.engine.system.streetSystem.getNode2StreetEdgeMap()
  local sent, failure = 0, nil as string
  local keys : {string} = {}
  for key, _ in pairs(locked) do keys[#keys + 1] = key end
  for _, key in ipairs(keys) do
    local node = math.floor(tonumber(key:match("^(%d+)"))) as Engine.Entity
    local ok, err = pcall(function() : string
      for _, edge in ipairs(node2edges[node] or {}) do
        local base = baseOf(edge)
        if base ~= nil and nodeKey(base) == key and base.roadDevelopmentLocked and nobodys(edge) then
          send(edge, base, false)
          sent = sent + 1
        end
      end
      return ""
    end)
    if ok then locked[key] = nil else failure = failure or tostring(err) end
  end
  return sent, failure
end

return M
