-- A/B: restore all foliage texture priorities to 3, leaving other changes alone.
local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local components = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
local count = 0

if components then
  for index = 0, components:get_size() - 1 do
    local component = components:get_element(index)
    local ok, priority = pcall(function() return component:call("get_TextureStreamingPriority") end)
    if ok and priority ~= 3 then
      pcall(function() component:call("set_TextureStreamingPriority", 3) end)
      count = count + 1
    end
  end
end

return "restored " .. count .. " | " .. rec(240, "ab_governor_off")
