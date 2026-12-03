-- A/B: lower MeshRenderer LodRate2 to 0.5 and record 600 frames.
local mesh = sdk.get_native_singleton("via.render.MeshRenderer")
local definition = sdk.find_type_definition("via.render.MeshRenderer")
if not mesh or not definition then return "unavailable" end

sdk.call_native_func(mesh, definition, "set_LodRate2", 0.5)
local ok, rate = pcall(function()
  return sdk.call_native_func(mesh, definition, "get_LodRate2")
end)

return "LodRate2=" .. tostring(ok and rate or "?") .. " | " .. rec(600, "still_lodrate05")
