-- Read texture-streaming knobs and foliage density without changing anything.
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

local function methodsOf(typeName)
  local ok, definition = pcall(sdk.find_type_definition, typeName)
  if not ok or not definition then return { "MISSING" } end
  local okCollect, methods = pcall(function() return definition:get_methods() end)
  if not okCollect then return { "NO_METHODS" } end
  local names = {}
  for _, method in ipairs(methods) do
    local okName, name = pcall(function() return method:get_name() end)
    if okName then
      local lower = name:lower()
      if lower:find("texture") or lower:find("stream") or lower:find("resolution")
        or lower:find("quality") or lower:find("vram") or lower:find("mip") then
        names[#names + 1] = name .. "(" .. method:get_num_params() .. ")"
      end
    end
  end
  table.sort(names)
  return names
end

for _, name in ipairs({
  "via.render.TextureManager",
  "via.render.TextureStreamingManager",
  "via.TextureManager",
  "via.TextureStreamingManager",
  "via.render.Texture",
}) do
  report["type." .. name] = methodsOf(name)
end

local foliageManager = sdk.get_native_singleton("via.landscape.FoliageManager")
report.foliageManager = {
  globalDensity = readNative(foliageManager, "via.landscape.FoliageManager", "GlobalDensity"),
  densityCullingNear = readNative(foliageManager, "via.landscape.FoliageManager", "DensityCullingNear"),
  densityCullingFar = readNative(foliageManager, "via.landscape.FoliageManager", "DensityCullingFar"),
  densityCullingAttenuationExponent = readNative(foliageManager, "via.landscape.FoliageManager", "DensityCullingAttenuationExponent"),
  textureStreamingDistanceThreshold = readNative(foliageManager, "via.landscape.FoliageManager", "TextureStreamingDistanceThreshold"),
  useTextureStreamingDistanceThreshold = readNative(foliageManager, "via.landscape.FoliageManager", "UseTextureStreamingDistanceThreshold"),
}

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local components = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
report.foliage = { count = components and components:get_size() or 0 }

if components and components:get_size() > 0 then
  local component = components:get_element(0)
  report.foliage.textureStreamingPriority = readManaged(component, "TextureStreamingPriority")
  report.foliage.textureStreamingDistanceThreshold = readManaged(component, "TextureStreamingDistanceThreshold")
  report.foliage.textureStreamingPositionStrategy = readManaged(component, "TextureStreamingPositionStrategy")
  report.foliage.drawTextureStreamingPosition = readManaged(component, "DrawTextureStreamingPosition")
  report.foliage.useTextureStreamingDistanceThreshold = readManaged(component, "UseTextureStreamingDistanceThreshold")
end

return report
