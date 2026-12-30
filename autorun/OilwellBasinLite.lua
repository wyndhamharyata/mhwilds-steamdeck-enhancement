-- Disables Oilwell Basin volume decals while the player is in ST103.
local STAGE_NAME = "ST103"
local COMPONENTS_PER_FRAME = 2
local STAGE_CHECK_INTERVAL_SECONDS = 1
local RESCAN_INTERVAL_SECONDS = 30

local oilwellStageValue = nil
local disabledDecals = {}
local lastSceneKey = nil
local nextCheckSeconds = 0
local nextScanSeconds = 0
local work = nil

local function resolveOilwellStageValue()
  if oilwellStageValue ~= nil then return oilwellStageValue end

  local isTypeFound, stageType = pcall(sdk.find_type_definition, "app.FieldDef.STAGE")
  if not isTypeFound or not stageType then return nil end

  local isFieldsFound, stageFields = pcall(function() return stageType:get_fields() end)
  if not isFieldsFound or not stageFields then return nil end

  for _, field in ipairs(stageFields) do
    local isTargetField = field:is_static() and field:get_name() == STAGE_NAME
    if isTargetField then
      local isReadable, value = pcall(function() return field:get_data(nil) end)
      if isReadable then oilwellStageValue = value end

      break
    end
  end

  return oilwellStageValue
end

-- Returns true, false or nil when the stage cannot be read.
local function readIsInOilwellBasin()
  local stageValue = resolveOilwellStageValue()
  if stageValue == nil then return nil end

  local environment = sdk.get_managed_singleton("app.EnvironmentManager")
  if not environment then return nil end

  local isReadable, stage = pcall(function() return environment:get_field("_CurrentStage") end)
  if not isReadable then return nil end

  return stage == stageValue
end

local function readCurrentScene()
  local sceneManager = sdk.get_native_singleton("via.SceneManager")
  local sceneManagerType = sdk.find_type_definition("via.SceneManager")
  if not sceneManager or not sceneManagerType then return nil end

  local isReadable, scene = pcall(sdk.call_native_func, sceneManager, sceneManagerType, "get_CurrentScene()")

  return isReadable and scene or nil
end

local function restoreVolumeDecals()
  for component in pairs(disabledDecals) do
    pcall(component.call, component, "set_Enabled", true)
  end

  disabledDecals = {}
end

local function disableVolumeDecal(component)
  if disabledDecals[component] then return end

  local isValueReadable, currentValue = pcall(component.call, component, "get_Enabled")
  if not isValueReadable or currentValue ~= true then return end

  local isSet = pcall(component.call, component, "set_Enabled", false)
  if isSet then disabledDecals[component] = true end
end

local function beginRestoreWork()
  local items = {}
  for component in pairs(disabledDecals) do
    items[#items + 1] = component
  end

  work = { isRestore = true, items = items, index = 1 }
end

local function beginScan()
  local isInStage = readIsInOilwellBasin()
  if isInStage == nil then return end

  if not isInStage then
    if next(disabledDecals) ~= nil then beginRestoreWork() end
    lastSceneKey = nil

    return
  end

  local scene = readCurrentScene()
  if not scene then return end

  local nowSeconds = os.time()
  local sceneKey = tostring(scene)
  if sceneKey ~= lastSceneKey then
    if next(disabledDecals) ~= nil then restoreVolumeDecals() end
    disabledDecals = {}
    lastSceneKey = sceneKey
    nextScanSeconds = 0
  end

  if nowSeconds < nextScanSeconds then return end
  nextScanSeconds = nowSeconds + RESCAN_INTERVAL_SECONDS

  local isFound, components = pcall(function()
    return scene:call("findComponents(System.Type)", sdk.typeof("via.render.VolumeDecal"))
  end)
  if not isFound or not components then return end

  local isCountReadable, componentCount = pcall(function() return components:get_size() end)
  if not isCountReadable or not componentCount or componentCount == 0 then return end

  work = { isRestore = false, items = components, index = 0, count = componentCount }
end

local function processWork()
  if work.isRestore then
    local items = work.items
    local stopIndex = math.min(work.index + COMPONENTS_PER_FRAME - 1, #items)
    for index = work.index, stopIndex do
      local component = items[index]
      pcall(component.call, component, "set_Enabled", true)
      disabledDecals[component] = nil
    end
    work.index = stopIndex + 1
    if work.index > #items then work = nil end

    return
  end

  local stopIndex = math.min(work.index + COMPONENTS_PER_FRAME - 1, work.count - 1)
  for index = work.index, stopIndex do
    local isReadable, component = pcall(function() return work.items:get_element(index) end)
    if isReadable and component then disableVolumeDecal(component) end
  end
  work.index = stopIndex + 1
  if work.index >= work.count then work = nil end
end

re.on_frame(function()
  if work then
    processWork()

    return
  end

  local nowSeconds = os.time()
  if nowSeconds < nextCheckSeconds then return end

  nextCheckSeconds = nowSeconds + STAGE_CHECK_INTERVAL_SECONDS
  beginScan()
end)

local cameraManagerType = sdk.find_type_definition("app.CameraManager")
local onSceneLoad = cameraManagerType and cameraManagerType:get_method("onSceneLoadFadeIn")
if onSceneLoad then
  pcall(sdk.hook, onSceneLoad, function()
    work = nil
    restoreVolumeDecals()
    lastSceneKey = nil
    nextCheckSeconds = 0
    nextScanSeconds = 0
  end)
end

re.on_script_reset(restoreVolumeDecals)
