-- A/B: disable foliage far-cascade shadows in the live scene, then record 600 frames.
local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local components = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
local count = 0

if components then
  for index = 0, components:get_size() - 1 do
    local component = components:get_element(index)
    component:call("set_DrawFarCascadeShadowCast", false)
    count = count + 1
  end
end

return "far shadows off on " .. count .. " | " .. rec(600, "still_bias2_shadowoff")
