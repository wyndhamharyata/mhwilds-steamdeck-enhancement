-- Disables volume decals in Scarlet Forest (ST102) and Oilwell Basin (ST103).
local DECAL_CUT_STAGES = { ST102 = true, ST103 = true }
local RESCAN_INTERVAL_FRAMES = 1800
local RESCAN_DELAY_FRAMES = 120

local stageNames = {}
local stageType = sdk.find_type_definition("app.FieldDef.STAGE")
for _, field in ipairs(stageType and stageType:get_fields() or {}) do
  if field:is_static() then
    stageNames[field:get_data(nil)] = field:get_name()
  end
end

local disabledDecals = {}
local lastSceneKey = nil
local rescanFrameCount = 0
local isInDecalCutStage = false
local rescanCountdownFrames = 0

local function readStageName()
  local environment = sdk.get_managed_singleton("app.EnvironmentManager")
  if not environment then return nil end

  local stage = environment:get_field("_CurrentStage")

  return stageNames[stage] or tostring(stage)
end

local function readCurrentScene()
  local sceneManager = sdk.get_native_singleton("via.SceneManager")
  local sceneManagerType = sdk.find_type_definition("via.SceneManager")

  return sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
end

local function restoreVolumeDecals()
  for component in pairs(disabledDecals) do
    pcall(function() component:call("set_Enabled", true) end)
  end

  disabledDecals = {}
end

local function disableVolumeDecals(scene)
  local isReadable, components = pcall(function()
    return scene:call("findComponents(System.Type)", sdk.typeof("via.render.VolumeDecal"))
  end)
  if not isReadable or not components then return end

  for index = 0, components:get_size() - 1 do
    local component = components:get_element(index)
    if not disabledDecals[component] then
      local isValueReadable, currentValue = pcall(function() return component:call("get_Enabled") end)
      if isValueReadable and currentValue == true then
        pcall(function() component:call("set_Enabled", false) end)
        disabledDecals[component] = true
      end
    end
  end
end

local function checkStage()
  local isStageReadable, stageName = pcall(readStageName)
  if not isStageReadable or not stageName then return end

  isInDecalCutStage = DECAL_CUT_STAGES[stageName] == true
  if isInDecalCutStage then return end

  if next(disabledDecals) ~= nil then restoreVolumeDecals() end
  lastSceneKey = nil
end

local function scanCurrentScene()
  if not isInDecalCutStage then return end

  local scene = readCurrentScene()
  if not scene then return end

  local sceneKey = tostring(scene)
  if sceneKey ~= lastSceneKey then
    restoreVolumeDecals()
    lastSceneKey = sceneKey
  end

  disableVolumeDecals(scene)
end

local function installDecalEnableHook()
  local decalType = sdk.find_type_definition("via.render.VolumeDecal")
  local setEnabled = decalType and decalType:get_method("set_Enabled")
  if not setEnabled then return false end

  local pendingComponent = nil

  local didHook = pcall(sdk.hook, setEnabled, function(args)
    if not isInDecalCutStage then return end

    local isComponentValid, component = pcall(sdk.to_managed_object, args[2])
    if isComponentValid and component then pendingComponent = component end

    return
  end, function(retval)
    if not pendingComponent then return retval end

    local component = pendingComponent
    pendingComponent = nil

    local isEnabledReadable, isEnabled = pcall(function() return component:call("get_Enabled") end)
    if isEnabledReadable and isEnabled == true then
      pcall(function() component:call("set_Enabled", false) end)
      disabledDecals[component] = true
    end

    return retval
  end)

  return didHook
end

installDecalEnableHook()

local cameraManagerType = sdk.find_type_definition("app.CameraManager")
local onSceneLoad = cameraManagerType and cameraManagerType:get_method("onSceneLoadFadeIn")
if onSceneLoad then
  pcall(sdk.hook, onSceneLoad, function()
    checkStage()
    lastSceneKey = nil
    rescanFrameCount = 0
    rescanCountdownFrames = RESCAN_DELAY_FRAMES
  end)
end

checkStage()
scanCurrentScene()
rescanCountdownFrames = RESCAN_DELAY_FRAMES

re.on_frame(function()
  if rescanCountdownFrames > 0 then
    rescanCountdownFrames = rescanCountdownFrames - 1
    if rescanCountdownFrames == 0 then
      checkStage()
      scanCurrentScene()
    end

    return
  end

  rescanFrameCount = rescanFrameCount + 1
  if rescanFrameCount < RESCAN_INTERVAL_FRAMES then return end

  rescanFrameCount = 0
  checkStage()
  scanCurrentScene()
end)

re.on_script_reset(function()
  isInDecalCutStage = false
  restoreVolumeDecals()
  lastSceneKey = nil
end)
