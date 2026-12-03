-- Restore measured defaults after the A/B runs.
local mesh = sdk.get_native_singleton("via.render.MeshRenderer")
local meshType = sdk.find_type_definition("via.render.MeshRenderer")
if mesh and meshType then
  sdk.call_native_func(mesh, meshType, "set_StreamingLoadLodRate", 0.3)
end

local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local speedTreeType = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not speedTree or not speedTreeType then return "unavailable" end

update_SpeedTree = function()
  sdk.call_native_func(speedTree, speedTreeType, "set_LodBias", 2)
  sdk.call_native_func(speedTree, speedTreeType, "set_StreamingMeshMinimumLod", 5)
end
update_SpeedTree()

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local components = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
local count = 0

if components then
  for index = 0, components:get_size() - 1 do
    components:get_element(index):call("set_DrawFarCascadeShadowCast", true)
    count = count + 1
  end
end

return "bias=2, loadRate=0.3, far shadows on for " .. count
