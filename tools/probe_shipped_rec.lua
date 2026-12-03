-- Same-session baseline: shipped bias/density/distance, restored priorities.
local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local speedTreeType = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
local manager = sdk.get_native_singleton("via.landscape.FoliageManager")
local managerType = sdk.find_type_definition("via.landscape.FoliageManager")

if speedTree and speedTreeType then
  update_SpeedTree = function()
    sdk.call_native_func(speedTree, speedTreeType, "set_LodBias", 3)
    sdk.call_native_func(speedTree, speedTreeType, "set_StreamingMeshMinimumLod", 5)
  end
  update_SpeedTree()
end

if manager and managerType then
  sdk.call_native_func(manager, managerType, "set_GlobalDensity", 0.5)
  sdk.call_native_func(manager, managerType, "set_TextureStreamingDistanceThreshold", 200.0)
end

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local components = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
local restored = 0
if components then
  for index = 0, components:get_size() - 1 do
    local component = components:get_element(index)
    local ok, priority = pcall(function() return component:call("get_TextureStreamingPriority") end)
    if ok and priority ~= 3 then
      pcall(function() component:call("set_TextureStreamingPriority", 3) end)
      restored = restored + 1
    end
  end
end

return "shipped baseline, restored=" .. restored .. " | " .. rec(240, "ab_shipped")
