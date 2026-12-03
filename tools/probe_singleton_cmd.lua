-- Check which accessor exposes the SpeedTree master and read its bias.
local report = {}

local function try(label, getter, typeName)
  local ok, singleton = pcall(getter, typeName)
  if not ok then report[label] = "getter error: " .. tostring(singleton); return end
  if not singleton then report[label] = "nil"; return end

  report[label] = "found"
  local definition = sdk.find_type_definition(typeName)
  if not definition then return end

  for _, method in ipairs({ "get_LodBias", "get_StreamingMeshMinimumLod" }) do
    local okCall, value = pcall(function()
      return sdk.call_native_func(singleton, definition, method)
    end)
    report[label .. "." .. method] = okCall and tostring(value) or "call error"
  end
end

try("managed", sdk.get_managed_singleton, "via.speedtree.SpeedTreeMasterInstance")
try("native", sdk.get_native_singleton, "via.speedtree.SpeedTreeMasterInstance")

report.definition = tostring(sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance") ~= nil)

return report
