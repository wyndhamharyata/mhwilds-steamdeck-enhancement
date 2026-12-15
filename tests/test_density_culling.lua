package.path = "./autorun/?.lua;" .. package.path

local DensityCulling = require("DensityCulling")

assert(DensityCulling.findFamilyName("sm22_201_02_A_03") == "sm22_201_02_A")
assert(DensityCulling.findFamilyName("sm22_201_02_A") == "sm22_201_02_A")

local function makeEntries(count, family)
  local entries = {}
  for index = 1, count do
    entries[index] = {
      name = family,
      family = family,
      x = index,
      y = 0,
      z = 0,
    }
  end

  return entries
end

local dense = makeEntries(10, "sm_dense")
local hidden = DensityCulling.selectHidden(dense, 10)
assert(#hidden == 5, "half of a dense family should be hidden")
assert(#DensityCulling.selectHidden(dense, 14) == 7, "dense families should cap at seventy percent hidden")

local seen = {}
for _, entry in ipairs(hidden) do
  assert(not seen[entry], "an entry must not be hidden twice")
  seen[entry] = true
end

local sparse = makeEntries(4, "sm_sparse")
assert(#DensityCulling.selectHidden(sparse, 10) == 0, "small families must be untouched")

local small = makeEntries(5, "sm_small")
assert(#DensityCulling.selectHidden(small, 10) == 2, "five copies should keep three")

local mixed = makeEntries(8, "sm_mixed")
local unique = { name = "sm_unique", family = "sm_unique", x = 0, y = 0, z = 0 }
mixed[#mixed + 1] = unique
local mixedSelection = DensityCulling.selectHidden(mixed, 10)
assert(#mixedSelection == 4, "only the repeated family should be thinned")
for _, entry in ipairs(mixedSelection) do assert(entry ~= unique) end

local repeated = DensityCulling.selectHidden(dense, 10)
assert(#repeated == #hidden, "selection must be deterministic")
for index = 1, #hidden do assert(repeated[index] == hidden[index]) end

assert(#DensityCulling.selectHidden(dense, 0) == 0, "zero amount must disable thinning")

print("density culling ok")
