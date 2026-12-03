-- Look for per-object / distance-banded LOD controls.
local report = {}

local function methodsOf(typeName, keywords)
  local ok, definition = pcall(sdk.find_type_definition, typeName)
  if not ok or not definition then return { "MISSING" } end
  local okMethods, methods = pcall(function() return definition:get_methods() end)
  if not okMethods then return { "NO_METHODS" } end
  local names = {}
  for _, method in ipairs(methods) do
    local okName, name = pcall(function() return method:get_name() end)
    if okName then
      local lower = name:lower()
      for _, keyword in ipairs(keywords) do
        if lower:find(keyword, 1, true) then
          names[#names + 1] = name .. "(" .. method:get_num_params() .. ")"
          break
        end
      end
    end
  end
  table.sort(names)
  return names
end

local keywords = { "lod", "distance", "bias", "strategy", "priority", "fade", "impost" }
report.mesh = methodsOf("via.render.Mesh", keywords)
report.foliage = methodsOf("via.landscape.Foliage", keywords)
report.foliageManager = methodsOf("via.landscape.FoliageManager", keywords)
report.speedTreeMaster = methodsOf("via.speedtree.SpeedTreeMasterInstance", keywords)

local meshRenderer = sdk.get_native_singleton("via.render.MeshRenderer")
local meshRendererType = sdk.find_type_definition("via.render.MeshRenderer")
if meshRenderer and meshRendererType then
  local ok, settings = pcall(function()
    return sdk.call_native_func(meshRenderer, meshRendererType, "get_LodSettings")
  end)
  if ok and settings then
    local okType, typeDefinition = pcall(function() return settings:get_type_definition() end)
    if okType and typeDefinition then
      local okName, fullName = pcall(function() return typeDefinition:get_full_name() end)
      report.lodSettingsType = okName and fullName or "?"
      local okFields, fields = pcall(function() return typeDefinition:get_fields() end)
      if okFields then
        local names = {}
        for _, field in ipairs(fields) do
          local okField, name = pcall(function() return field:get_name() end)
          if okField then names[#names + 1] = name end
        end
        table.sort(names)
        report.lodSettingsFields = names
      end
    end
  end
end

return report
