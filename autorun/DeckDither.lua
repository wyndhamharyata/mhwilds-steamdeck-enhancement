-- Monster fur dither: installer hook plus chunked catch-up for meshes already in the scene.
local deck

local DITHER_DISABLED_VALUE = 0.0
local MESH_COMPONENT_TYPE = sdk.typeof("via.render.Mesh")
local monsterDitherCatchUp = { isDone = false, nextMeshIndex = 0, meshes = nil }

local function isMonsterResource(resource)
  local lowerResource = tostring(resource or ""):lower()

  return lowerResource:find("art/model/character/ch90/", 1, true) ~= nil
    or lowerResource:find("art/model/character/ch91/", 1, true) ~= nil
end

local function findMaterialVariableIndex(mesh, materialIndex, variableName)
  local variableCount = mesh:getMaterialVariableNum(materialIndex)
  if type(variableCount) ~= "number" then return nil end

  for variableIndex = 0, variableCount - 1 do
    if mesh:getMaterialVariableName(materialIndex, variableIndex) == variableName then
      return variableIndex
    end
  end

  return nil
end

local function disableMaterialFurDither(mesh, materialIndex)
  local materialName = tostring(mesh:getMaterialName(materialIndex) or ""):lower()
  local hasFurOrHair = materialName:find("fur", 1, true) ~= nil or materialName:find("hair", 1, true) ~= nil
  if not hasFurOrHair then return end

  local variableIndex = findMaterialVariableIndex(mesh, materialIndex, "UseTempDither")
  if not variableIndex then return end

  local currentValue = mesh:getMaterialFloat(materialIndex, variableIndex)
  if currentValue ~= DITHER_DISABLED_VALUE then
    mesh:setMaterialFloat(materialIndex, variableIndex, DITHER_DISABLED_VALUE)
  end
end

local function disableMonsterFurDither(mesh)
  if not mesh then return end

  local resourceHolder = mesh:getMesh()
  local resource = resourceHolder and resourceHolder:ToString()
  if not isMonsterResource(resource) then return end

  local materialCount = mesh:get_MaterialNum()
  if type(materialCount) ~= "number" then return end

  for materialIndex = 0, materialCount - 1 do
    disableMaterialFurDither(mesh, materialIndex)
  end
end

local function applyMonsterDitherToSetting(meshSetting)
  local gameObject = meshSetting:call("get_GameObject")
  local mesh = gameObject and gameObject:call("getComponent(System.Type)", MESH_COMPONENT_TYPE)
  if mesh then disableMonsterFurDither(mesh) end
end

local function installMonsterDitherHook()
  local meshSettingType = sdk.find_type_definition("app.MeshSetting")
  local awakeBefore = meshSettingType and meshSettingType:get_method("doAwakeBefore()")
  if not awakeBefore then return end

  sdk.hook(awakeBefore, function(args)
    local isObjectValid, meshSetting = pcall(sdk.to_managed_object, args[2])
    if not isObjectValid or not meshSetting then return end

    pcall(applyMonsterDitherToSetting, meshSetting)
  end, function(retval)

    return retval
  end)
end

local function findMonsterDitherMeshes()
  local scene = deck.readCurrentScene()
  if not scene then return nil end

  local isFound, meshes = pcall(function() return scene:call("findComponents(System.Type)", MESH_COMPONENT_TYPE) end)
  if not isFound or not meshes then return nil end

  local isSizeReadable, meshCount = pcall(function() return meshes:get_size() end)
  if not isSizeReadable or type(meshCount) ~= "number" then return nil end

  -- Refs are copied within one frame; native lists expire across frames.
  local queue = {}
  for meshIndex = 0, meshCount - 1 do
    local isMeshReadable, mesh = pcall(readMeshAt, meshes, meshIndex)
    if isMeshReadable and mesh then queue[#queue + 1] = mesh end
  end

  return queue
end

local function readMeshAt(meshes, meshIndex)
  return meshes:get_element(meshIndex)
end

local function updateMonsterDitherCatchUp()
  if monsterDitherCatchUp.isDone then return end

  if not monsterDitherCatchUp.meshes then
    monsterDitherCatchUp.meshes = findMonsterDitherMeshes()
    if not monsterDitherCatchUp.meshes then return end
    monsterDitherCatchUp.nextMeshIndex = 0
  end

  local meshes = monsterDitherCatchUp.meshes
  local lastMeshIndex = #meshes
  if monsterDitherCatchUp.nextMeshIndex >= lastMeshIndex then
    monsterDitherCatchUp.isDone = true
    monsterDitherCatchUp.meshes = nil

    return
  end

  local batchEndIndex = math.min(monsterDitherCatchUp.nextMeshIndex + 128, lastMeshIndex)
  for meshIndex = monsterDitherCatchUp.nextMeshIndex + 1, batchEndIndex do
    pcall(disableMonsterFurDither, meshes[meshIndex])
  end
  monsterDitherCatchUp.nextMeshIndex = batchEndIndex
end

installMonsterDitherHook()



local MonsterDither = {}

function MonsterDither.init(context)
  deck = context
  installMonsterDitherHook()
  re.on_frame(updateMonsterDitherCatchUp)
end

function MonsterDither.reset()
  monsterDitherCatchUp.isDone = false
  monsterDitherCatchUp.meshes = nil
  monsterDitherCatchUp.nextMeshIndex = 0
end

return MonsterDither
