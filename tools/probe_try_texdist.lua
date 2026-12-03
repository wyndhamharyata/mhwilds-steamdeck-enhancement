-- Try both call styles to restore the foliage texture streaming distance.
local manager = sdk.get_native_singleton("via.landscape.FoliageManager")
local definition = sdk.find_type_definition("via.landscape.FoliageManager")
if not manager or not definition then return "unavailable" end

local function read()
  local ok, value = pcall(function()
    return sdk.call_native_func(manager, definition, "get_TextureStreamingDistanceThreshold")
  end)
  return ok and tostring(value) or "error"
end

local before = read()
pcall(function() manager:call("set_TextureStreamingDistanceThreshold", 200.0) end)
local afterManagedCall = read()
pcall(function() sdk.call_native_func(manager, definition, "set_TextureStreamingDistanceThreshold", 200.0) end)
local afterNativeCall = read()

return "before=" .. before .. " managedCall=" .. afterManagedCall .. " nativeCall=" .. afterNativeCall
