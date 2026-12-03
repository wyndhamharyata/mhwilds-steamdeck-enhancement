-- Count live foliage texture-streaming priorities to verify the governor.
local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local components = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
if not components then return "no scene" end

local counts = {}
for index = 0, components:get_size() - 1 do
  local ok, priority = pcall(function()
    return components:get_element(index):call("get_TextureStreamingPriority")
  end)
  if ok then
    local key = tostring(priority)
    counts[key] = (counts[key] or 0) + 1
  end
end

local out = {}
for key, count in pairs(counts) do out[#out + 1] = key .. "=" .. count end
table.sort(out)

return "components=" .. components:get_size() .. " | " .. table.concat(out, " ")
