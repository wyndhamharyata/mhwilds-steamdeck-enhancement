-- Picks repeated scenery families to thin in local clusters.
-- Unique props and sparse groups are never selected.

local DensityCulling = {}

local CLUSTER_RADIUS = 15.0
local MIN_CLUSTER_SIZE = 5
local MIN_VISIBLE = 2
local MAX_HIDDEN_FRACTION = 0.5
local FRACTION_PER_AMOUNT = 0.05

local function distanceSquared(a, b)
  local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z

  return dx * dx + dy * dy + dz * dz
end

local function stableRank(entry)
  return (math.abs(entry.x) * 0.6180339887 + math.abs(entry.z) * 0.4142135623) % 1
end

local function sortByStableRank(entries)
  table.sort(entries, function(a, b)
    local rankA, rankB = stableRank(a), stableRank(b)
    if rankA ~= rankB then return rankA < rankB end
    if a.x ~= b.x then return a.x < b.x end
    if a.z ~= b.z then return a.z < b.z end

    return (a.name or "") < (b.name or "")
  end)
end

local function takeCluster(entries, remaining, seed)
  local cluster = {}
  local stack = { seed }
  remaining[seed] = nil

  while #stack > 0 do
    local index = table.remove(stack)
    cluster[#cluster + 1] = entries[index]

    for other = 1, #entries do
      if remaining[other] and distanceSquared(entries[index], entries[other]) <= CLUSTER_RADIUS^2 then
        remaining[other] = nil
        stack[#stack + 1] = other
      end
    end
  end

  return cluster
end

local function addClusterSelection(cluster, fraction, hidden)
  local target = math.min(math.floor(#cluster * fraction), #cluster - MIN_VISIBLE)
  if target <= 0 then return end

  local sorted = {}
  for index = 1, #cluster do sorted[index] = cluster[index] end
  sortByStableRank(sorted)

  for index = 1, target do hidden[#hidden + 1] = sorted[index] end
end

function DensityCulling.familyOf(name)
  local family = name:match("^(.*)_%d%d$")

  return family or name
end

function DensityCulling.plan(entries, amount)
  local hidden = {}
  local fraction = math.min(MAX_HIDDEN_FRACTION, math.max(0, amount or 0) * FRACTION_PER_AMOUNT)
  if fraction <= 0 then return hidden end

  local families = {}
  for _, entry in ipairs(entries) do
    local family = entry.family or DensityCulling.familyOf(entry.name or "")
    families[family] = families[family] or {}
    families[family][#families[family] + 1] = entry
  end

  for _, familyEntries in pairs(families) do
    if #familyEntries >= MIN_CLUSTER_SIZE then
      local remaining = {}
      for index = 1, #familyEntries do remaining[index] = true end

      for seed = 1, #familyEntries do
        if remaining[seed] then
          local cluster = takeCluster(familyEntries, remaining, seed)
          if #cluster >= MIN_CLUSTER_SIZE then
            addClusterSelection(cluster, fraction, hidden)
          end
        end
      end
    end
  end

  return hidden
end

return DensityCulling
