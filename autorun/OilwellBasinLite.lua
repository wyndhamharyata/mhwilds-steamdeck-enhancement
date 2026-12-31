-- Disables Oilwell Basin volume decals while the player is in ST103.
local STAGE_NAME = "ST103"
local STAGE_CHECK_INTERVAL_SECONDS = 2
local RESCAN_INTERVAL_SECONDS = 10

local stageNames = {}
local stageType = sdk.find_type_definition("app.FieldDef.STAGE")
for _, field in ipairs(stageType and stageType:get_fields() or {}) do
  if field:is_static() then
    stageNames[field:get_data(nil)] = field:get_name()
  end
end

local disabledDecals = {}
local lastSceneKey = nil
local lastStageCheckSeconds = -STAGE_CHECK_INTERVAL_SECONDS
local lastScanSeconds = -RESCAN_INTERVAL_SECONDS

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

local function updateOilwellBasinLite()
  local nowSeconds = os.time()
  if nowSeconds - lastStageCheckSeconds < STAGE_CHECK_INTERVAL_SECONDS then return end

  lastStageCheckSeconds = nowSeconds
  local isStageReadable, stageName = pcall(readStageName)
  if not isStageReadable or not stageName then return end

  if stageName ~= STAGE_NAME then
    if next(disabledDecals) ~= nil then restoreVolumeDecals() end
    lastSceneKey = nil

    return
  end

  local scene = readCurrentScene()
  if not scene then return end

  local sceneKey = tostring(scene)
  if sceneKey ~= lastSceneKey then
    restoreVolumeDecals()
    lastSceneKey = sceneKey
    lastScanSeconds = -RESCAN_INTERVAL_SECONDS
  end

  if nowSeconds - lastScanSeconds < RESCAN_INTERVAL_SECONDS then return end

  lastScanSeconds = nowSeconds
  disableVolumeDecals(scene)
end

re.on_frame(updateOilwellBasinLite)
re.on_script_reset(restoreVolumeDecals)
