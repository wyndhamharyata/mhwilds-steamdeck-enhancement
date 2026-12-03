-- A/B: set SpeedTree LodBias 3 (shipped look) and record 600 frames.
local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local definition = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not speedTree or not definition then return "unavailable" end

local function apply(value)
  sdk.call_native_func(speedTree, definition, "set_LodBias", value)
end

update_SpeedTree = function()
  apply(3)
  sdk.call_native_func(speedTree, definition, "set_StreamingMeshMinimumLod", 5)
end
apply(3)

return "bias 3 | " .. rec(600, "still_bias3_shadowoff")
