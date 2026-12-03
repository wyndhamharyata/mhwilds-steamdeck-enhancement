-- Stop the other mod from resetting SpeedTree LodBias to 3 every 10 s.
local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local definition = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not speedTree or not definition then return "unavailable" end

update_SpeedTree = function()
  sdk.call_native_func(speedTree, definition, "set_LodBias", 2)
  sdk.call_native_func(speedTree, definition, "set_StreamingMeshMinimumLod", 5)
end

update_SpeedTree()

local dumpFile = json.dump_file
json.dump_file = function(path, data)
  if path == "detail_config.json" and type(data) == "table" then
    data.speedtree_lod_bias = 2
  end

  return dumpFile(path, data)
end

local ok, bias = pcall(function()
  return sdk.call_native_func(speedTree, definition, "get_LodBias")
end)

return ok and ("SpeedTree LodBias=" .. tostring(bias) .. "; other mod patched") or "read-back failed"
