local m=sdk.get_native_singleton("via.landscape.FoliageManager")
local t=sdk.find_type_definition("via.landscape.FoliageManager")
local ok,v=pcall(function() return sdk.call_native_func(m,t,"get_TextureStreamingDistanceThreshold") end)
return tostring(ok and v or "err")
