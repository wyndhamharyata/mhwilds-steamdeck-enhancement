-- A/B: raise mesh StreamingLoadLodRate to 1.0 and record 600 frames.
local mesh = sdk.get_native_singleton("via.render.MeshRenderer")
local definition = sdk.find_type_definition("via.render.MeshRenderer")
if not mesh or not definition then return "unavailable" end

sdk.call_native_func(mesh, definition, "set_StreamingLoadLodRate", 1.0)
local ok, rate = pcall(function()
  return sdk.call_native_func(mesh, definition, "get_StreamingLoadLodRate")
end)

return "StreamingLoadLodRate=" .. tostring(ok and rate or "?") .. " | " .. rec(600, "still_bias2_stream1")
