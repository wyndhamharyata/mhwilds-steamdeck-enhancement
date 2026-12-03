-- Apply the new static SpeedTree bias in the running game and read it back.
local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local definition = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not speedTree or not definition then return "unavailable" end

sdk.call_native_func(speedTree, definition, "set_LodBias", 2)

local ok, bias = pcall(function()
  return sdk.call_native_func(speedTree, definition, "get_LodBias")
end)

return ok and ("SpeedTree LodBias=" .. tostring(bias)) or "read-back failed"
