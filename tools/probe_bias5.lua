local s=sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local t=sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not s or not t then return "unavailable" end
sdk.call_native_func(s,t,"set_LodBias",5)
local ok,v=pcall(function() return sdk.call_native_func(s,t,"get_LodBias") end)
return "requested 5, readback="..tostring(ok and v or "err")
