-- Run by the existing Probe.lua in reframework/data. Writes probe_out.txt.
local report = {}

local function readNative(singleton, typeName, method)
  local definition = sdk.find_type_definition(typeName)
  if not singleton or not definition then return "unavailable" end

  local ok, value = pcall(function()
    return sdk.call_native_func(singleton, definition, "get_" .. method)
  end)
  if not ok then return "error" end
  if type(value) == "userdata" then return tostring(value) end

  return value
end

local function readManaged(object, method)
  if not object then return "unavailable" end

  local ok, value = pcall(function() return object:call("get_" .. method) end)
  if not ok then return "error" end
  if type(value) == "userdata" then return tostring(value) end

  return value
end

local meshRenderer = sdk.get_native_singleton("via.render.MeshRenderer")
report.mesh = {
  lodBias = readNative(meshRenderer, "via.render.MeshRenderer", "LodBias"),
  lodRate2 = readNative(meshRenderer, "via.render.MeshRenderer", "LodRate2"),
  streamingDistanceThreshold = readNative(meshRenderer, "via.render.MeshRenderer", "StreamingDistanceThreshold"),
  streamingLoadLodRate = readNative(meshRenderer, "via.render.MeshRenderer", "StreamingLoadLodRate"),
  useStreamingDistanceThreshold = readNative(meshRenderer, "via.render.MeshRenderer", "UseStreamingDistanceThreshold"),
}

local speedTree = sdk.get_managed_singleton("via.speedtree.SpeedTreeMasterInstance")
report.speedTree = {
  lodBias = readNative(speedTree, "via.speedtree.SpeedTreeMasterInstance", "LodBias"),
  streamingMeshMinimumLod = readNative(speedTree, "via.speedtree.SpeedTreeMasterInstance", "StreamingMeshMinimumLod"),
}

local foliageManager = sdk.get_native_singleton("via.landscape.FoliageManager")
report.foliageManager = {
  textureStreamingDistanceThreshold = readNative(foliageManager, "via.landscape.FoliageManager", "TextureStreamingDistanceThreshold"),
  useTextureStreamingDistanceThreshold = readNative(foliageManager, "via.landscape.FoliageManager", "UseTextureStreamingDistanceThreshold"),
  densityCullingHeightFadeDistance = readNative(foliageManager, "via.landscape.FoliageManager", "DensityCullingHeightFadeDistance"),
  densityCullingNear = readNative(foliageManager, "via.landscape.FoliageManager", "DensityCullingNear"),
  densityCullingFar = readNative(foliageManager, "via.landscape.FoliageManager", "DensityCullingFar"),
  rayTracingLodOffset = readNative(foliageManager, "via.landscape.FoliageManager", "RayTracingLodOffset"),
}

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sceneManager and sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local components = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
report.foliage = { count = components and components:get_size() or 0 }

if components and components:get_size() > 0 then
  local component = components:get_element(0)
  local gameObject = component:call("get_GameObject")
  report.foliage.name = gameObject and gameObject:call("get_Name") or "?"
  report.foliage.ditheredLodTransition = readManaged(component, "SupportDitheredLodTransition")
  report.foliage.lodComputationStrategy = readManaged(component, "LodComputationStrategy")
  report.foliage.shadowCastMode = readManaged(component, "ShadowCastMode")
  report.foliage.textureStreamingPriority = readManaged(component, "TextureStreamingPriority")
  report.foliage.textureStreamingPositionStrategy = readManaged(component, "TextureStreamingPositionStrategy")
end

local gamePad = sdk.get_managed_singleton("via.hid.GamePad")
local device = gamePad and gamePad:call("get_MergedDevice", 0)
if device then
  local ok, axis = pcall(function() return device:call("get_AxisR") end)
  report.rightStick = ok and tostring(axis) or "error"
else
  report.rightStick = "unavailable"
end

return report
