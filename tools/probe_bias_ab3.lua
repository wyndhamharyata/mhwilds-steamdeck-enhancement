-- A/B in the current scene: bias 3 with everything else unchanged.
local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local definition = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not speedTree or not definition then return "unavailable" end

update_SpeedTree = function()
  sdk.call_native_func(speedTree, definition, "set_LodBias", 3)
  sdk.call_native_func(speedTree, definition, "set_StreamingMeshMinimumLod", 5)
end
update_SpeedTree()

local ok, value = pcall(function()
  return sdk.call_native_func(speedTree, definition, "get_LodBias")
end)

return "bias=" .. tostring(ok and value or "?") .. " | " .. rec(220, "ab_bias3_current")
