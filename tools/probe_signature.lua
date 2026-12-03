-- Dump parameter types for the foliage texture streaming methods.
local definition = sdk.find_type_definition("via.landscape.FoliageManager")
if not definition then return "missing" end

local report = {}
for _, name in ipairs({
  "get_TextureStreamingDistanceThreshold",
  "set_TextureStreamingDistanceThreshold",
  "get_UseTextureStreamingDistanceThreshold",
  "set_UseTextureStreamingDistanceThreshold",
  "get_GlobalDensity",
  "set_GlobalDensity",
}) do
  local ok, method = pcall(function() return definition:get_method(name) end)
  if not ok or not method then
    report[name] = "missing"
  else
    local params = {}
    for index = 0, method:get_num_params() - 1 do
      local okParam, param = pcall(function() return method:get_param(index) end)
      if okParam and param then
        local okType, paramType = pcall(function() return param:get_type() end)
        local okName, typeName = okType and pcall(function() return paramType:get_name() end)
        params[#params + 1] = okName and typeName or "?"
      else
        params[#params + 1] = "?"
      end
    end
    report[name] = table.concat(params, ",")
  end
end

return report
