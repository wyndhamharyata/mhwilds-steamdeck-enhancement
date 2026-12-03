-- Restore the measured default mesh streaming load rate.
local mesh = sdk.get_native_singleton("via.render.MeshRenderer")
local definition = sdk.find_type_definition("via.render.MeshRenderer")
if not mesh or not definition then return "unavailable" end

sdk.call_native_func(mesh, definition, "set_StreamingLoadLodRate", 0.3)

local ok, rate = pcall(function()
  return sdk.call_native_func(mesh, definition, "get_StreamingLoadLodRate")
end)

return ok and ("StreamingLoadLodRate=" .. tostring(rate)) or "read-back failed"
