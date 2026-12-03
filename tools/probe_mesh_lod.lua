-- Sample per-mesh LOD state to see whether distance-banded control is usable.
local function read(object, method)
  if not object then return "unavailable" end
  local ok, value = pcall(function() return object:call("get_" .. method) end)
  if not ok then return "error" end
  if type(value) == "userdata" then return tostring(value) end
  return value
end

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
if not scene then return "no scene" end

local meshes = scene:call("findComponents(System.Type)", sdk.typeof("via.render.Mesh"))
local foliage = scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
local report = {
  meshCount = meshes and meshes:get_size() or 0,
  foliageCount = foliage and foliage:get_size() or 0,
  samples = {},
}

if meshes then
  local limit = math.min(meshes:get_size() - 1, 5)
  for index = 0, limit do
    local component = meshes:get_element(index)
    local gameObject = component:call("get_GameObject")
    local name = gameObject and gameObject:call("get_Name") or "?"
    report.samples[#report.samples + 1] = {
      name = name,
      lodCount = read(component, "LodCount"),
      lodLevel = read(component, "LodLevel"),
      lodMode = read(component, "LodMode"),
      lodEffectiveRange = read(component, "LodEffectiveRange"),
      enableLodEffectiveRange = read(component, "EnableLodEffectiveRange"),
      streamingPriority = read(component, "StreamingPriority"),
    }
  end
end

if foliage and foliage:get_size() > 0 then
  local component = foliage:get_element(0)
  report.foliageSample = {
    lodLevel = read(component, "LodLevel"),
    lodCount = read(component, "LodCount"),
    lodComputationStrategy = read(component, "LodComputationStrategy"),
  }
end

return report
