-- A/B: force foliage GlobalDensity to 0.4 even though the mod refreshes it, then record.
local original = sdk.call_native_func
sdk.call_native_func = function(object, definition, method, ...)
  if method == "set_GlobalDensity" then
    return original(object, definition, method, 0.4)
  end

  return original(object, definition, method, ...)
end

local manager = sdk.get_native_singleton("via.landscape.FoliageManager")
local definition = sdk.find_type_definition("via.landscape.FoliageManager")
if not manager or not definition then return "unavailable" end
original(manager, definition, "set_GlobalDensity", 0.4)

local ok, density = pcall(function()
  return sdk.call_native_func(manager, definition, "get_GlobalDensity")
end)

return "GlobalDensity=" .. tostring(ok and density or "?") .. " | " .. rec(600, "still_density04")
