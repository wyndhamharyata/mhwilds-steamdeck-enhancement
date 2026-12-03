-- A/B: restore foliage texture streaming distance to 200, governor stays off.
local manager = sdk.get_native_singleton("via.landscape.FoliageManager")
local definition = sdk.find_type_definition("via.landscape.FoliageManager")
if not manager or not definition then return "unavailable" end

sdk.call_native_func(manager, definition, "set_TextureStreamingDistanceThreshold", 200)
local ok, value = pcall(function()
  return sdk.call_native_func(manager, definition, "get_TextureStreamingDistanceThreshold")
end)

return "textureDistance=" .. tostring(ok and value or "?") .. " | " .. rec(240, "ab_texdist200")
