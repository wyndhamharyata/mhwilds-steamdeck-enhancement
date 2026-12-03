-- Force LodLevel 2 on a few distant environment meshes and read it back.
local function read(object, method)
  local ok, value = pcall(function() return object:call("get_" .. method) end)
  return ok and value or "error"
end

local camera = sdk.get_primary_camera()
if not camera then return "no camera" end
local position = camera:call("get_GameObject"):call("get_Transform"):call("get_Position")
local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local scene = sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
local meshes = scene and scene:call("findComponents(System.Type)", sdk.typeof("via.render.Mesh"))
if not meshes then return "no meshes" end

local chosen, report = {}, {}
for index = 0, meshes:get_size() - 1 do
  local component = meshes:get_element(index)
  local okCount, count = pcall(function() return component:call("get_LodCount") end)
  if okCount and count and count >= 4 then
    local x, y, z = position.x, position.y, position.z
    local okTransform, transform = pcall(function()
      return component:call("get_GameObject"):call("get_Transform")
    end)
    if okTransform and transform then
      local okPos, objectPosition = pcall(function() return transform:call("get_Position") end)
      if okPos and objectPosition then x, y, z = objectPosition.x, objectPosition.y, objectPosition.z end
    end
    do
      local dx, dy, dz = x - position.x, y - position.y, z - position.z
      if dx * dx + dy * dy + dz * dz > 900 and #chosen < 4 then
        local gameObject = component:call("get_GameObject")
        local name = gameObject and gameObject:call("get_Name") or "?"
        local before = read(component, "LodLevel")
        local okSet = pcall(function() component:call("set_LodLevel", 2) end)
        chosen[#chosen + 1] = { component = component, before = before }
        report[#report + 1] = name .. " count=" .. count .. " before=" .. tostring(before)
          .. " setOk=" .. tostring(okSet) .. " after=" .. tostring(read(component, "LodLevel"))
      end
    end
  end
end

_G.lodTestComponents = chosen
return #report > 0 and table.concat(report, " | ") or "no distant meshes with LOD"
