-- Picks repeated scenery families to thin in local clusters; unique and sparse groups stay.

local DensityCulling = {}

local CLUSTER_RADIUS_METERS = 15.0
local MIN_CLUSTER_COUNT = 5
local MIN_VISIBLE_COUNT = 2
local MAX_HIDDEN_FRACTION = 0.7
local HIDDEN_FRACTION_PER_AMOUNT = 0.05

local function distanceSquared(a, b)
  local deltaX = a.x - b.x
  local deltaY = a.y - b.y
  local deltaZ = a.z - b.z

  return deltaX * deltaX + deltaY * deltaY + deltaZ * deltaZ
end

local function buildStableRank(entry)
  return (math.abs(entry.x) * 0.6180339887 + math.abs(entry.z) * 0.4142135623) % 1
end

local function sortByStableRank(entries)
  table.sort(entries, function(a, b)
    local rankA, rankB = buildStableRank(a), buildStableRank(b)
    if rankA ~= rankB then return rankA < rankB end
    if a.x ~= b.x then return a.x < b.x end
    if a.z ~= b.z then return a.z < b.z end

    return (a.name or "") < (b.name or "")
  end)
end

local function findCluster(entries, remaining, seed)
  local cluster = {}
  local stack = { seed }
  remaining[seed] = nil

  while #stack > 0 do
    local index = table.remove(stack)
    cluster[#cluster + 1] = entries[index]

    for other = 1, #entries do
      local isInCluster = remaining[other]
        and distanceSquared(entries[index], entries[other]) <= CLUSTER_RADIUS_METERS^2
      if isInCluster then
        remaining[other] = nil
        stack[#stack + 1] = other
      end
    end
  end

  return cluster
end

local function collectClusterHidden(cluster, fraction, hidden)
  local targetCount = math.min(math.floor(#cluster * fraction), #cluster - MIN_VISIBLE_COUNT)
  if targetCount <= 0 then return end

  local sorted = {}
  for index = 1, #cluster do
    sorted[index] = cluster[index]
  end
  sortByStableRank(sorted)

  for index = 1, targetCount do
    hidden[#hidden + 1] = sorted[index]
  end
end

function DensityCulling.findFamilyName(name)
  local family = name:match("^(.*)_%d%d$")

  return family or name
end

function DensityCulling.selectHidden(entries, amount)
  local hidden = {}
  local fraction = math.min(MAX_HIDDEN_FRACTION, math.max(0, amount) * HIDDEN_FRACTION_PER_AMOUNT)
  if fraction <= 0 then return hidden end

  local families = {}
  for _, entry in ipairs(entries) do
    local family = entry.family or DensityCulling.findFamilyName(entry.name or "")
    families[family] = families[family] or {}
    families[family][#families[family] + 1] = entry
  end

  for _, familyEntries in pairs(families) do
    local hasEnoughCopies = #familyEntries >= MIN_CLUSTER_COUNT
    if hasEnoughCopies then
      local remaining = {}
      for index = 1, #familyEntries do
        remaining[index] = true
      end

      for seed = 1, #familyEntries do
        if remaining[seed] then
          local cluster = findCluster(familyEntries, remaining, seed)
          if #cluster >= MIN_CLUSTER_COUNT then
            collectClusterHidden(cluster, fraction, hidden)
          end
        end
      end
    end
  end

  return hidden
end

return DensityCulling
