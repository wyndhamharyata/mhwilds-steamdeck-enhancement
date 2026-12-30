-- Steam Deck Enhancement for Monster Hunter Wilds: rendering profile measured on Steam Deck.

local settings = json.load_file("SteamDeckEnhancement.json") or {}
if settings.AnimalKeepPercent == nil then settings.AnimalKeepPercent = 100 end
if settings.ThinGrass == nil then settings.ThinGrass = true end
if settings.ShadowResolution == nil then settings.ShadowResolution = 422 end
if settings.CullAmount == nil then settings.CullAmount = 14 end
if settings.CullEnabled == nil then settings.CullEnabled = true end
if settings.DistantAnimationDecimation == nil then settings.DistantAnimationDecimation = true end
-- sm13_ holds the climbable path vines, which must never be culled.
if type(settings.CullExempt) ~= "table" then settings.CullExempt = { "sm13_", "Vine", "Liana" } end
local hasDensityCulling, densityCullingModule = pcall(require, "DensityCulling")
local DensityCulling = hasDensityCulling and densityCullingModule or nil
if settings.DynamicResolution == nil then settings.DynamicResolution = true end
if settings.ResolutionLog == nil then settings.ResolutionLog = true end
if settings.ShowRenderResolution == nil then settings.ShowRenderResolution = false end
if settings.FrameGenerationEnabled == nil then settings.FrameGenerationEnabled = true end
if settings.FrameGenerationProvider == nil then settings.FrameGenerationProvider = "mako" end
if settings.DynamicResolutionDropCooldownSeconds == nil then settings.DynamicResolutionDropCooldownSeconds = 2.5 end
if settings.SlowFrameMilliseconds == nil then settings.SlowFrameMilliseconds = 34.0 end
if settings.DynamicResolutionFloor == nil then settings.DynamicResolutionFloor = "ultraPerformance" end
if settings.DynamicResolutionOutsideFloor == nil then settings.DynamicResolutionOutsideFloor = "maxPerformance" end
if settings.DynamicResolutionOutsideDropMilliseconds == nil then settings.DynamicResolutionOutsideDropMilliseconds = 40.0 end
if settings.DynamicResolutionOutsideClimbMilliseconds == nil then settings.DynamicResolutionOutsideClimbMilliseconds = 36.0 end
if settings.DynamicResolutionCeiling == nil then settings.DynamicResolutionCeiling = "maxQuality" end
if settings.DynamicResolutionClimbCooldownSeconds == nil then settings.DynamicResolutionClimbCooldownSeconds = 3.0 end

local hasMakoModule, makoFrameGenerationModule = pcall(require, "MakoFrameGeneration")
local MakoFrameGeneration = hasMakoModule and makoFrameGenerationModule or nil
local hasOverlayLayout, overlayLayoutModule = pcall(require, "OverlayLayout")
local OverlayLayout = hasOverlayLayout and overlayLayoutModule or nil

local function saveSettings()
  json.dump_file("SteamDeckEnhancement.json", settings)
end

local GRASS_HIDE_DISTANCE_METERS = 100.0
local GRASS_HIDE_MARGIN_METERS = 10.0
local THIN_GRASS_DENSITY = 0.24
local STOCK_GRASS_DENSITY = 0.8
local FOG_START_DISTANCE_METERS = 30.0
local FOG_DENSITY_RATIO = 0.65
local CLOUD_RAYMARCH_STEP_COUNT_WHILE_TURNING = 32
local SKY_CLOUD_QUALITY_OPTION = 243
local SKY_CLOUD_QUALITY_SIMPLIFIED = 5
local EFFECT_SPAWN_RATIO = 0.465
local RESTORE_DELAY_SECONDS = 0.15
local TURN_THRESHOLD_RADIANS = 0.003
local FAR_DISTANCE_METERS = 100
local FAR_UPDATE_INTERVAL_FRAMES = 8
local ANIMATION_MID_DISTANCE_METERS = 60
local ANIMATION_MID_UPDATE_INTERVAL_FRAMES = 3
local oilwell = {
  stageName = "ST103",
  stageCheckSeconds = 0.5,
  effectSpawnRatio = 0.35,
  cloudRaymarchStepCount = 16,
  stageValue = nil,
  isStageResolved = false,
  cachedIsActive = false,
  nextStageCheckSeconds = -1,
}

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local stopwatch = sdk.find_type_definition("System.Diagnostics.Stopwatch"):get_method("GetTimestamp")

local function readTimestampSeconds()
  return stopwatch:call(nil) / 10000000
end

oilwell.resolveStageValue = function()
  if oilwell.isStageResolved then return oilwell.stageValue end

  local isTypeFound, stageType = pcall(sdk.find_type_definition, "app.FieldDef.STAGE")
  if not isTypeFound or not stageType then return nil end

  local isFieldsFound, stageFields = pcall(function() return stageType:get_fields() end)
  if not isFieldsFound or not stageFields then return nil end

  for _, field in ipairs(stageFields) do
    local isTargetField = field:is_static() and field:get_name() == oilwell.stageName
    if isTargetField then
      local isReadable, value = pcall(function() return field:get_data(nil) end)
      if isReadable then oilwell.stageValue = value end

      break
    end
  end

  if oilwell.stageValue ~= nil then oilwell.isStageResolved = true end

  return oilwell.stageValue
end

oilwell.isActive = function(timestampSeconds)
  if not timestampSeconds then return oilwell.cachedIsActive end

  if timestampSeconds < oilwell.nextStageCheckSeconds then return oilwell.cachedIsActive end
  oilwell.nextStageCheckSeconds = timestampSeconds + oilwell.stageCheckSeconds
  local stageValue = oilwell.resolveStageValue()
  if stageValue == nil then
    oilwell.cachedIsActive = false

    return false
  end

  local environmentManager = sdk.get_managed_singleton("app.EnvironmentManager")
  if not environmentManager then
    oilwell.cachedIsActive = false

    return false
  end

  local isReadable, currentStage = pcall(function() return environmentManager:get_field("_CurrentStage") end)
  oilwell.cachedIsActive = isReadable and currentStage == stageValue

  return oilwell.cachedIsActive
end

local function findMakoConfigPath()
  local candidates = { "mako-render-conf.toml" }
  local getEnvironment = os and os.getenv
  local home = getEnvironment and getEnvironment("HOME") or nil
  if home then candidates[#candidates + 1] = home .. "/.config/mako-render/conf.toml" end

  for _, path in ipairs(candidates) do
    local file = io.open(path, "r")
    if file then
      file:close()

      return path
    end
  end

  return nil
end

local function readTextFile(path)
  local file = io.open(path, "r")
  if not file then return nil end

  local content = file:read("*a")
  file:close()

  return content
end

local makoConfigPath = nil
if settings.FrameGenerationProvider == "mako" then makoConfigPath = findMakoConfigPath() end

local function readMakoFrameGenerationEnabled()
  if not makoConfigPath or not MakoFrameGeneration then return nil end

  local content = readTextFile(makoConfigPath)
  if not content then return nil end

  return MakoFrameGeneration.readEnabled(content)
end

local function writeMakoFrameGenerationEnabled(isEnabled)
  if not makoConfigPath or not MakoFrameGeneration then return false end

  local content = readTextFile(makoConfigPath)
  if not content then return false end

  local updated = MakoFrameGeneration.setEnabled(content, isEnabled)
  if not updated then return false end

  local file = io.open(makoConfigPath, "w")
  if not file then return false end

  file:write(updated)
  file:close()

  return true
end

local savedFrameGenerationIsEnabled = readMakoFrameGenerationEnabled()
if savedFrameGenerationIsEnabled ~= nil then settings.FrameGenerationEnabled = savedFrameGenerationIsEnabled end
local makoFrameGenerationError = nil

local function applyMakoFrameGenerationEnabled(isEnabled, previousIsEnabled)
  if writeMakoFrameGenerationEnabled(isEnabled) then
    makoFrameGenerationError = nil
    saveSettings()

    return
  end

  settings.FrameGenerationEnabled = previousIsEnabled
  makoFrameGenerationError = "Frame generation: could not write MAKO config"
end

local function readCurrentScene()
  return sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
end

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
  local scene = readCurrentScene()
  if not scene then return nil end

  local isFound, meshes = pcall(function() return scene:call("findComponents(System.Type)", MESH_COMPONENT_TYPE) end)
  if not isFound then return nil end

  return meshes
end

local function updateMonsterDitherCatchUp()
  if monsterDitherCatchUp.isDone then return end

  if not monsterDitherCatchUp.meshes then
    monsterDitherCatchUp.meshes = findMonsterDitherMeshes()
    if not monsterDitherCatchUp.meshes then return end
    monsterDitherCatchUp.nextMeshIndex = 0
  end

  local meshes = monsterDitherCatchUp.meshes
  local isSizeReadable, meshCount = pcall(function() return meshes:get_size() end)
  if not isSizeReadable or type(meshCount) ~= "number" then
    monsterDitherCatchUp.isDone = true
    monsterDitherCatchUp.meshes = nil

    return
  end

  local lastMeshIndex = meshCount - 1
  if monsterDitherCatchUp.nextMeshIndex > lastMeshIndex then
    monsterDitherCatchUp.isDone = true
    monsterDitherCatchUp.meshes = nil

    return
  end

  local batchEndIndex = math.min(monsterDitherCatchUp.nextMeshIndex + 128, lastMeshIndex)
  for meshIndex = monsterDitherCatchUp.nextMeshIndex, batchEndIndex do
    local isMeshReadable, mesh = pcall(function() return meshes:get_element(meshIndex) end)
    if isMeshReadable then pcall(disableMonsterFurDither, mesh) end
  end
  monsterDitherCatchUp.nextMeshIndex = batchEndIndex + 1
end

installMonsterDitherHook()
re.on_frame(updateMonsterDitherCatchUp)

local state = {
  isScanNeeded = true,
  isCloudTurning = false,
  lastMoveSeconds = 0,
  nextFogSeconds = 0,
  lastRendererSeconds = 0,
  grassUpdateIndex = 1,
  isGrassDirty = false,
  culledMeshes = {},
  effectQualityState = setmetatable({}, { __mode = "k" }),
}


-- Upscaling quality values are the game's own, ordered from lightest to heaviest render scale.
local UPSCALING_LEVELS = { 4, 1, 2, 3, 5, 6 }
local UPSCALING_LEVEL_BY_NAME = {
  ultraPerformance = 4,
  maxPerformance = 1,
  balanced = 2,
  maxQuality = 3,
  ultraQuality = 5,
  dlaa = 6,
}
-- Render scale of each upscaling preset, relative to the 16:9 output image.
local UPSCALING_RENDER_SCALE_BY_LEVEL = {
  [4] = 1 / 3,
  [1] = 0.5,
  [2] = 0.58,
  [3] = 2 / 3,
  [5] = 0.77,
  [6] = 1.0,
}
local UPSCALING_LABEL_BY_LEVEL = {
  [4] = "Ultra Performance",
  [1] = "Performance",
  [2] = "Balanced",
  [3] = "Quality",
  [5] = "Ultra Quality",
  [6] = "DLAA",
}
local UPSCALING_WINDOW_FRAME_COUNT = 24
local UPSCALING_MINIMUM_QUIET_FRAME_COUNT = 12
local UPSCALING_CHECK_SECONDS = 0.4
local UPSCALING_DROP_CHECK_COUNT = 2
local UPSCALING_OUTSIDE_DROP_CHECK_COUNT = 3
local UPSCALING_CLIMB_CHECK_COUNT = 3
local UPSCALING_OUTSIDE_CLIMB_CHECK_COUNT = 2
local UPSCALING_TURN_VETO_RADIANS = 0.03
local UPSCALING_CALM_SECONDS = 0.4
local UPSCALING_CLIMB_BAR_MILLISECONDS = 33.3
local UPSCALING_ULTRA_DROP_MILLISECONDS = 44.0
local UPSCALING_ULTRA_DROP_CHECK_COUNT = 3
local UPSCALING_ULTRA_CLIMB_MILLISECONDS = 34.5
local UPSCALING_MEASUREMENT_SECONDS = 2.5
local UPSCALING_REVERT_PAUSE_SECONDS = 10
local UPSCALING_DEFAULT_CLIMB_COST_MILLISECONDS = 2.0
local UPSCALING_MAXIMUM_CLIMB_COST_MILLISECONDS = 2.4
local UPSCALING_SAMPLE_LIMIT_MILLISECONDS = 250

local upscaling = {
  interface = nil,
  type = sdk.find_type_definition("via.render.UpscalingInterface"),
  lastFrameSeconds = readTimestampSeconds(),
  window = {},
  nextCheckSeconds = 0,
  nextChangeSeconds = 0,
  levelIndex = nil,
  ceilingIndex = nil,
  commandedLevel = nil,
  climbCheckCount = 0,
  slowCheckCount = 0,
  consecutiveRevertCount = 0,
  dropStartedAtSeconds = nil,
  medianBeforeDropMilliseconds = nil,
  levelBeforeDrop = nil,
  pauseUntilSeconds = 0,
  pauseLevel = nil,
  climbCostMilliseconds = {},
  isInQuest = nil,
}

local function findUpscalingLevelIndex(value)
  for index, level in ipairs(UPSCALING_LEVELS) do
    if level == value then return index end
  end

  return nil
end

local missionManager

local function isPlayingQuest()
  missionManager = missionManager or sdk.get_managed_singleton("app.MissionManager")
  if not missionManager then return false end

  local isCallSuccessful, value = pcall(function() return missionManager:call("get_IsPlayingQuest") end)

  return isCallSuccessful and value == true
end

local function findResolutionCeilingIndex(liveIndex, isInQuest)
  if isInQuest then
    return findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME.balanced) or liveIndex
  end

  return findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME[settings.DynamicResolutionCeiling]) or liveIndex
end

local function readUpscalingLevel()
  if not upscaling.interface then return nil end

  local isReadable, value = pcall(sdk.call_native_func, upscaling.interface, upscaling.type, "get_UpscalingQuality")
  if not isReadable or not value then return nil end

  return tonumber(value)
end

local RESOLUTION_LOG_PATH = "ResolutionLog-v5.csv"
local RESOLUTION_LOG_SECONDS = 30
local RESOLUTION_LOG_LIMIT_BYTES = 4000000
local RESOLUTION_LOG_SCHEMA = "5"
local RESOLUTION_LOG_COLUMNS = {
  "kind", "time", "quest", "fromLevel", "toLevel", "level", "median", "p90", "missed30", "frames",
  "medianBefore", "medianAfter", "gain", "switches", "turnPercent", "extra",
}

local function logResolutionRow(values)
  if not settings.ResolutionLog then return end

  local parts = {}
  for index, column in ipairs(RESOLUTION_LOG_COLUMNS) do
    local value = values[column]
    parts[index] = value == nil and "" or tostring(value)
  end

  local file = io.open(RESOLUTION_LOG_PATH, "a")
  if not file then return end

  file:write(table.concat(parts, ",") .. "\n")
  file:close()
end

local function prepareResolutionLog()
  if not settings.ResolutionLog then return end

  local existing = io.open(RESOLUTION_LOG_PATH, "r")
  local isHeaderNeeded = existing == nil
  local isRotationDue = false
  if existing then
    local fileSizeBytes = existing:seek("end")
    existing:close()
    isRotationDue = (fileSizeBytes or 0) > RESOLUTION_LOG_LIMIT_BYTES
  end

  if isRotationDue then
    -- Only start a new file if the old one moved; otherwise keep appending rather than lose it.
    local didRotate = os.rename(RESOLUTION_LOG_PATH, RESOLUTION_LOG_PATH .. ".old") ~= nil
    isHeaderNeeded = didRotate
  end

  local file = isHeaderNeeded and io.open(RESOLUTION_LOG_PATH, "w") or nil
  if file then
    file:write(table.concat(RESOLUTION_LOG_COLUMNS, ",") .. "\n")
    file:close()
  end

  logResolutionRow({
    kind = "session",
    time = os.date("%Y-%m-%dT%H:%M:%S"),
    extra = string.format("schema=%s huntDrop=%.1f outsideDrop=%.1f floor=%s outsideFloor=%s ceiling=%s",
      RESOLUTION_LOG_SCHEMA, settings.SlowFrameMilliseconds,
      settings.DynamicResolutionOutsideDropMilliseconds, settings.DynamicResolutionFloor,
      settings.DynamicResolutionOutsideFloor, settings.DynamicResolutionCeiling),
  })
end

prepareResolutionLog()

local resolutionLog = {
  lastFrameSeconds = readTimestampSeconds(),
  nextWriteSeconds = 0,
  switchCount = 0,
  samples = {},
  frameCount = 0,
  turnFrameCount = 0,
  level = nil,
  windowLevel = nil,
  hasMixedLevel = false,
}

local function resetUpscalingWindow()
  upscaling.window = {}
  upscaling.climbCheckCount = 0
  upscaling.slowCheckCount = 0
end

local function commandUpscalingLevel(index, cooldownSeconds)
  local isCommanded = pcall(sdk.call_native_func, upscaling.interface, upscaling.type, "set_UpscalingQuality", UPSCALING_LEVELS[index])
  if not isCommanded then return false end

  upscaling.levelIndex = index
  upscaling.commandedLevel = UPSCALING_LEVELS[index]
  upscaling.nextChangeSeconds = readTimestampSeconds() + cooldownSeconds
  resetUpscalingWindow()

  return true
end

local function restoreUpscalingLevel()
  local ceilingIndex = upscaling.ceilingIndex
  if not ceilingIndex or not upscaling.interface then return end

  local isRestored = pcall(sdk.call_native_func, upscaling.interface, upscaling.type, "set_UpscalingQuality", UPSCALING_LEVELS[ceilingIndex])
  if not isRestored then return end

  upscaling.levelIndex = ceilingIndex
  upscaling.commandedLevel = nil
  resetUpscalingWindow()
end

local function findQuietWindowMedian()
  local values = {}
  for _, entry in ipairs(upscaling.window) do
    if not entry.isTurn then table.insert(values, entry.milliseconds) end
  end

  if #values < UPSCALING_MINIMUM_QUIET_FRAME_COUNT then return nil end

  table.sort(values)

  return values[math.floor(#values * 0.5) + 1]
end

local function finishDropMeasurement(timestampSeconds, quietMedianMilliseconds)
  local gainMilliseconds = upscaling.medianBeforeDropMilliseconds - quietMedianMilliseconds
  local currentLevel = readUpscalingLevel()

  logResolutionRow({
    kind = "drop",
    time = os.date("%Y-%m-%dT%H:%M:%S"),
    quest = isPlayingQuest(),
    fromLevel = upscaling.levelBeforeDrop,
    toLevel = currentLevel,
    level = currentLevel,
    medianBefore = string.format("%.2f", upscaling.medianBeforeDropMilliseconds),
    medianAfter = string.format("%.2f", quietMedianMilliseconds),
    gain = string.format("%.2f", gainMilliseconds),
  })

  upscaling.dropStartedAtSeconds = nil

  if gainMilliseconds >= 0 then
    upscaling.consecutiveRevertCount = 0
    upscaling.climbCostMilliseconds[upscaling.levelIndex] = math.min(gainMilliseconds, UPSCALING_MAXIMUM_CLIMB_COST_MILLISECONDS)

    return
  end

  upscaling.consecutiveRevertCount = upscaling.consecutiveRevertCount + 1
  if upscaling.consecutiveRevertCount < 2 then return end

  upscaling.consecutiveRevertCount = 0
  upscaling.pauseUntilSeconds = timestampSeconds + UPSCALING_REVERT_PAUSE_SECONDS
  upscaling.pauseLevel = upscaling.levelIndex
  if upscaling.levelIndex < upscaling.ceilingIndex then
    commandUpscalingLevel(upscaling.levelIndex + 1, settings.DynamicResolutionClimbCooldownSeconds)
  end
end

local function synchronizeUpscalingContext(isInQuest, liveValue, liveIndex)
  local ceilingIndex = findResolutionCeilingIndex(liveIndex, isInQuest)
  local hasQuestChanged = isInQuest ~= upscaling.isInQuest

  if hasQuestChanged then
    upscaling.isInQuest = isInQuest
    upscaling.ceilingIndex = ceilingIndex
    upscaling.levelIndex = liveIndex
    upscaling.pauseUntilSeconds = 0
    upscaling.pauseLevel = nil
    upscaling.climbCostMilliseconds = {}
    upscaling.consecutiveRevertCount = 0
    upscaling.dropStartedAtSeconds = nil
    resetUpscalingWindow()
  end

  local shouldRestoreQuality = hasQuestChanged and not isInQuest and liveIndex ~= ceilingIndex
  if shouldRestoreQuality then
    commandUpscalingLevel(ceilingIndex, settings.DynamicResolutionClimbCooldownSeconds)
  end
  if hasQuestChanged then return nil end

  upscaling.ceilingIndex = ceilingIndex

  local maximumQualityIndex = findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME.maxQuality) or ceilingIndex
  local shouldLowerAboveQuality = not upscaling.commandedLevel and liveIndex > maximumQualityIndex
  if shouldLowerAboveQuality then
    commandUpscalingLevel(maximumQualityIndex, settings.DynamicResolutionClimbCooldownSeconds)

    return nil
  end

  local hasUnexpectedLevel = upscaling.commandedLevel ~= nil and liveValue ~= upscaling.commandedLevel
  local hasManualLevelChange = not upscaling.commandedLevel and liveIndex ~= upscaling.levelIndex
  if hasUnexpectedLevel or hasManualLevelChange then
    upscaling.levelIndex = liveIndex
    upscaling.commandedLevel = nil
    resetUpscalingWindow()

    return nil
  end

  return ceilingIndex
end

local function climbUpscalingIfReady(timestampSeconds, quietMedianMilliseconds, ceilingIndex, isInQuest)
  local climbCostMilliseconds = upscaling.climbCostMilliseconds[upscaling.levelIndex]
    or UPSCALING_DEFAULT_CLIMB_COST_MILLISECONDS
  local isCalm = timestampSeconds - state.lastMoveSeconds > UPSCALING_CALM_SECONDS
  local requiredClimbCheckCount = isInQuest and UPSCALING_CLIMB_CHECK_COUNT or UPSCALING_OUTSIDE_CLIMB_CHECK_COUNT
  local climbBarMilliseconds = settings.DynamicResolutionOutsideClimbMilliseconds
  if isInQuest then climbBarMilliseconds = UPSCALING_CLIMB_BAR_MILLISECONDS end

  local isAtUltraPerformance = UPSCALING_LEVELS[upscaling.levelIndex] == UPSCALING_LEVEL_BY_NAME.ultraPerformance
  local isUltraPerformanceClimb = isInQuest and isAtUltraPerformance
  if isUltraPerformanceClimb then climbBarMilliseconds = UPSCALING_ULTRA_CLIMB_MILLISECONDS end

  local canClimb = quietMedianMilliseconds + climbCostMilliseconds < climbBarMilliseconds
    and isCalm and upscaling.levelIndex < ceilingIndex
  if not canClimb then
    upscaling.climbCheckCount = 0

    return false
  end

  upscaling.climbCheckCount = upscaling.climbCheckCount + 1
  if upscaling.climbCheckCount >= requiredClimbCheckCount then
    upscaling.climbCheckCount = 0
    commandUpscalingLevel(upscaling.levelIndex + 1, settings.DynamicResolutionClimbCooldownSeconds)
  end

  return true
end

local function dropUpscalingIfNeeded(timestampSeconds, quietMedianMilliseconds, floorIndex, isInQuest)
  local dropBarMilliseconds = settings.DynamicResolutionOutsideDropMilliseconds
  local requiredDropCheckCount = UPSCALING_OUTSIDE_DROP_CHECK_COUNT
  if isInQuest then
    dropBarMilliseconds = settings.SlowFrameMilliseconds
    requiredDropCheckCount = UPSCALING_DROP_CHECK_COUNT
  end

  local nextLevel = UPSCALING_LEVELS[upscaling.levelIndex - 1]
  local isDroppingToUltraPerformance = isInQuest and nextLevel == UPSCALING_LEVEL_BY_NAME.ultraPerformance
  if isDroppingToUltraPerformance then
    dropBarMilliseconds = UPSCALING_ULTRA_DROP_MILLISECONDS
    requiredDropCheckCount = UPSCALING_ULTRA_DROP_CHECK_COUNT
  end

  if quietMedianMilliseconds > dropBarMilliseconds then
    upscaling.slowCheckCount = upscaling.slowCheckCount + 1
  else
    upscaling.slowCheckCount = math.max(0, upscaling.slowCheckCount - 1)
  end

  if upscaling.slowCheckCount < requiredDropCheckCount then return end
  if upscaling.levelIndex <= floorIndex then return end
  local isPausedAtLevel = timestampSeconds < upscaling.pauseUntilSeconds and upscaling.pauseLevel == upscaling.levelIndex
  if isPausedAtLevel then return end

  local beforeLevel = upscaling.levelIndex
  local isDropCommanded = commandUpscalingLevel(beforeLevel - 1, settings.DynamicResolutionDropCooldownSeconds)
  if not isDropCommanded then return end

  upscaling.dropStartedAtSeconds = timestampSeconds
  upscaling.medianBeforeDropMilliseconds = quietMedianMilliseconds
  upscaling.levelBeforeDrop = UPSCALING_LEVELS[beforeLevel]
end

local function recordUpscalingSample(timestampSeconds)
  local frameMilliseconds = (timestampSeconds - upscaling.lastFrameSeconds) * 1000
  upscaling.lastFrameSeconds = timestampSeconds
  if frameMilliseconds <= 0 or frameMilliseconds >= UPSCALING_SAMPLE_LIMIT_MILLISECONDS then return false end

  local isTurning = (state.cameraTurnRadians or 0) > UPSCALING_TURN_VETO_RADIANS
  table.insert(upscaling.window, { milliseconds = frameMilliseconds, isTurn = isTurning })
  if #upscaling.window > UPSCALING_WINDOW_FRAME_COUNT then table.remove(upscaling.window, 1) end

  return true
end

local function finishDropIfReady(timestampSeconds, quietMedianMilliseconds)
  if not upscaling.dropStartedAtSeconds then return false end

  local hasMeasuredLongEnough = timestampSeconds - upscaling.dropStartedAtSeconds >= UPSCALING_MEASUREMENT_SECONDS
  if not hasMeasuredLongEnough then return true end

  finishDropMeasurement(timestampSeconds, quietMedianMilliseconds)

  return true
end

local function updateDynamicResolution()
  if not settings.DynamicResolution then return end

  upscaling.interface = upscaling.interface or sdk.get_native_singleton("via.render.UpscalingInterface")
  if not upscaling.interface then return end

  local timestampSeconds = readTimestampSeconds()
  if not recordUpscalingSample(timestampSeconds) then return end

  if timestampSeconds < upscaling.nextCheckSeconds then return end
  upscaling.nextCheckSeconds = timestampSeconds + UPSCALING_CHECK_SECONDS

  local quietMedianMilliseconds = findQuietWindowMedian()
  if not quietMedianMilliseconds then return end

  local liveValue = readUpscalingLevel()
  local liveIndex = findUpscalingLevelIndex(liveValue)
  if not liveIndex then return end

  local isInQuest = isPlayingQuest()
  local ceilingIndex = synchronizeUpscalingContext(isInQuest, liveValue, liveIndex)
  if not ceilingIndex then return end

  local floorName = isInQuest and settings.DynamicResolutionFloor or settings.DynamicResolutionOutsideFloor
  local isOutsideUltraPerformance = not isInQuest and floorName == "ultraPerformance"
  if isOutsideUltraPerformance then floorName = "maxPerformance" end
  local floorIndex = findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME[floorName]) or ceilingIndex

  if finishDropIfReady(timestampSeconds, quietMedianMilliseconds) then return end

  if timestampSeconds < upscaling.nextChangeSeconds then return end
  if climbUpscalingIfReady(timestampSeconds, quietMedianMilliseconds, ceilingIndex, isInQuest) then return end

  dropUpscalingIfNeeded(timestampSeconds, quietMedianMilliseconds, floorIndex, isInQuest)
end

re.on_frame(updateDynamicResolution)

local function recordResolutionSample(timestampSeconds)
  local frameMilliseconds = (timestampSeconds - resolutionLog.lastFrameSeconds) * 1000
  resolutionLog.lastFrameSeconds = timestampSeconds

  local isUsableSample = frameMilliseconds > 0 and frameMilliseconds < 400
  local isTurning = (state.cameraTurnRadians or 0) > UPSCALING_TURN_VETO_RADIANS
  if isUsableSample and isTurning then resolutionLog.turnFrameCount = resolutionLog.turnFrameCount + 1 end

  if isUsableSample then
    table.insert(resolutionLog.samples, frameMilliseconds)
    resolutionLog.frameCount = resolutionLog.frameCount + 1
  end

  local level = readUpscalingLevel()
  if resolutionLog.windowLevel == nil then resolutionLog.windowLevel = level end
  if level ~= resolutionLog.windowLevel then resolutionLog.hasMixedLevel = true end

  local hasLevelChanged = level ~= resolutionLog.level
  if hasLevelChanged and resolutionLog.level ~= nil then resolutionLog.switchCount = resolutionLog.switchCount + 1 end
  if hasLevelChanged then resolutionLog.level = level end
end

local function writeResolutionWindow(timestampSeconds)
  if timestampSeconds < resolutionLog.nextWriteSeconds then return end

  resolutionLog.nextWriteSeconds = timestampSeconds + RESOLUTION_LOG_SECONDS
  local samples = resolutionLog.samples
  local switchCount = resolutionLog.switchCount
  local frameCount = resolutionLog.frameCount
  local turnFrameCount = resolutionLog.turnFrameCount
  local windowLevel = resolutionLog.windowLevel
  local hasMixedLevel = resolutionLog.hasMixedLevel

  resolutionLog.samples = {}
  resolutionLog.switchCount = 0
  resolutionLog.frameCount = 0
  resolutionLog.turnFrameCount = 0
  resolutionLog.windowLevel = nil
  resolutionLog.hasMixedLevel = false

  if #samples < 10 then return end

  table.sort(samples)
  local sampleCount = #samples
  local missedFrameCount = 0
  for _, value in ipairs(samples) do
    if value > 33.333 then missedFrameCount = missedFrameCount + 1 end
  end

  logResolutionRow({
    kind = "window",
    time = os.date("%Y-%m-%dT%H:%M:%S"),
    quest = isPlayingQuest(),
    level = hasMixedLevel and "mixed" or windowLevel,
    median = string.format("%.2f", samples[math.floor(sampleCount * 0.5)]),
    p90 = string.format("%.2f", samples[math.floor(sampleCount * 0.9)]),
    missed30 = string.format("%.1f", missedFrameCount / sampleCount * 100),
    frames = frameCount,
    switches = switchCount,
    turnPercent = frameCount > 0 and string.format("%.1f", turnFrameCount / frameCount * 100) or "",
  })
end

re.on_frame(function()
  if not settings.ResolutionLog then return end

  local timestampSeconds = readTimestampSeconds()
  recordResolutionSample(timestampSeconds)
  writeResolutionWindow(timestampSeconds)
end)

local FOLIAGE_FLAGS = {
  "DrawShadowCast",
  "DrawFarCascadeShadowCast",
  "DrawSignedDistanceField",
  "DrawVoxelize",
  "DrawEnvmap",
}
local ENABLED_FOLIAGE_PASSES = {
  DrawShadowCast = true,
  DrawFarCascadeShadowCast = false,
  DrawSignedDistanceField = true,
  DrawVoxelize = false,
  DrawEnvmap = false,
}

local postFx = { isReady = false }

local function applyPostFx()
  if not postFx.isReady then return end

  postFx.tone:call("setVignetting", 2)
  -- TAA and jitter keep the FSR 4 image solid, as the NS2 preset does.
  postFx.tone:call("setTemporalAA", 1)
  postFx.tone:call("setTemporalAAAlgorithm", 1)
  postFx.tone:call("set_TemporalJitterScale", 1.0)
  postFx.tone:call("set_Sharpness", 0)
  postFx.post:call("get_FilmGrain"):call("set_BlendRate", 0)
  if postFx.bloom then postFx.bloom:call("set_Enabled", false) end
end

-- Switch 2 protection rows: near objects keep finer mips and LODs than the PC rows.
local STREAMING_PROTECTION_BY_RANGE_METERS = {
  [10] = { mipLevel = 1, lodLevel = 1 },
  [20] = { mipLevel = 2, lodLevel = 2 },
  [30] = { mipLevel = 2, lodLevel = 2 },
}

local function applyStreamingProtectionEntry(entry, protectionByRange)
  local isRangeReadable, rangeMeters = pcall(function() return entry:get_field("_Range") end)
  if not isRangeReadable or not rangeMeters then return end

  local protection = protectionByRange[math.floor(rangeMeters + 0.5)]
  if not protection then return end

  entry:set_field("_MipLevel", protection.mipLevel)
  entry:set_field("_LodLevel", protection.lodLevel)
end

local function applyStreamingProtection(protectData, protectionByRange)
  if not protectData then return end

  local isReadable, entryCount = pcall(function() return protectData:get_size() end)
  if not isReadable or not entryCount then return end

  for index = 0, entryCount - 1 do
    local isEntryReadable, entry = pcall(function() return protectData:get_element(index) end)
    if isEntryReadable and entry then applyStreamingProtectionEntry(entry, protectionByRange) end
  end
end

state.findSceneComponents = function(scene, typeName)
  if not scene then return nil, 0 end

  local isFound, components = pcall(function()
    return scene:call("findComponents(System.Type)", sdk.typeof(typeName))
  end)
  if not isFound or not components then return nil, 0 end

  local isCountReadable, componentCount = pcall(function() return components:get_size() end)
  if not isCountReadable or type(componentCount) ~= "number" then return nil, 0 end

  return components, componentCount
end

local function applyRendererProfile()
  local isOilwellBasin = oilwell.isActive()
  local meshRenderer = sdk.get_native_singleton("via.render.MeshRenderer")
  local meshRendererType = sdk.find_type_definition("via.render.MeshRenderer")
  local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
  local speedTreeType = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
  local renderer = sdk.get_native_singleton("via.render.Renderer")
  local rendererType = sdk.find_type_definition("via.render.Renderer")

  sdk.call_native_func(meshRenderer, meshRendererType, "set_LodBias", 1)
  sdk.call_native_func(speedTree, speedTreeType, "set_LodBias", 2)
  sdk.call_native_func(speedTree, speedTreeType, "set_StreamingMeshMinimumLod", 5)
  sdk.call_native_func(renderer, rendererType, "set_SmallObjectCullingRatio", 24.0)

  local lightRenderer = sdk.get_native_singleton("via.render.LightRenderer")
  local lightRendererType = sdk.find_type_definition("via.render.LightRenderer")
  local shadowResolution = settings.ShadowResolution
  if isOilwellBasin then shadowResolution = math.min(shadowResolution, 128) end
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowResolution", shadowResolution)
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowFilter", 0)
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ContactShadowThickness", 0.0)

  local foliageManager = sdk.get_native_singleton("via.landscape.FoliageManager")
  local foliageManagerType = sdk.find_type_definition("via.landscape.FoliageManager")
  local grassDensity = settings.ThinGrass and THIN_GRASS_DENSITY or STOCK_GRASS_DENSITY
  if isOilwellBasin then grassDensity = math.min(grassDensity, 0.12) end
  sdk.call_native_func(foliageManager, foliageManagerType, "set_GlobalDensity", grassDensity)

  local sampler = sdk.get_native_singleton("via.render.Sampler")
  local samplerType = sdk.find_type_definition("via.render.Sampler")
  local samplerBias = isOilwellBasin and 1.25 or 1.016
  sdk.call_native_func(sampler, samplerType, "set_Bias", samplerBias)

  local streamingManager = sdk.get_managed_singleton("app.AppStreamingControllerManager")
  local platformData = streamingManager and streamingManager:get_field("_PlatformData")
  if platformData then
    local protectionByRange = STREAMING_PROTECTION_BY_RANGE_METERS
    applyStreamingProtection(platformData:get_field("_ProtectData"), protectionByRange)
    applyStreamingProtection(platformData:get_field("_ProtectDataEventPlaying"), protectionByRange)
  end

  local giManager = sdk.get_native_singleton("via.render.GIPointCloudManager")
  local giManagerType = sdk.find_type_definition("via.render.GIPointCloudManager")
  local giMinimumLod = isOilwellBasin and 4 or 0
  local giLodBaseDistance = isOilwellBasin and 16.0 or 8.0
  local giStreamingDistance = isOilwellBasin and 192.0 or 512.0
  local giProbeTraceRayCount = isOilwellBasin and 8 or 16
  sdk.call_native_func(giManager, giManagerType, "set_MinLod", giMinimumLod)
  sdk.call_native_func(giManager, giManagerType, "set_LodBaseDistance", giLodBaseDistance)
  sdk.call_native_func(giManager, giManagerType, "set_StreamingDistance", giStreamingDistance)
  sdk.call_native_func(giManager, giManagerType, "set_ProbeTraceRayCount", giProbeTraceRayCount)

  local scene = readCurrentScene()
  if not scene then return end

  local grounds, groundCount = state.findSceneComponents(scene, "via.landscape.Ground")
  for groundIndex = 0, groundCount - 1 do
    local ground = grounds:get_element(groundIndex)
    -- Spread clipmap bakes and virtual texture uploads so they cannot land in one frame.
    pcall(function() ground:call("set_MaxBakeClipmapTileCountPerFrame", 2) end)
    pcall(function() ground:call("set_UploadePhysicalPageCapacityPerFrame", 12) end)
  end

  local probes, probeCount = state.findSceneComponents(scene, "via.render.DynamicProbeGI")
  for probeIndex = 0, probeCount - 1 do
    local probe = probes:get_element(probeIndex)
    probe:call("set_VoxelResolution", 0)
    probe:call("set_GIPRadianceVolumeStartLodNo", 5)
    probe:call("set_GIPRadianceVolumeStartDistanceEnable", true)
    probe:call("set_GIPRadianceVolumeStartDistance", isOilwellBasin and 12.0 or 0.0)
    probe:call("set_TransparentProbeRayNum", 0)
    probe:call("set_VolumeNum", 7)
    pcall(function() probe:call("set_SceneRadianceCacheUpdateSecond", 2.0) end)
    pcall(function() probe:call("set_TemporalAccumulationMaxFrame", 16) end)
  end
end

local function initPostFx()
  local isCallSuccessful, result = pcall(function()
    local cameraManager = sdk.get_managed_singleton("app.CameraManager")
    local camera = cameraManager and cameraManager:call("get_PrimaryCamera")
    local gameObject = camera and camera:call("get_GameObject")
    if not gameObject then return false end

    postFx.tone = gameObject:call("getComponent(System.Type)", sdk.typeof("via.render.ToneMapping"))
    postFx.post = gameObject:call("getComponent(System.Type)", sdk.typeof("via.render.LDRPostProcess"))
    postFx.bloom = gameObject:call("getComponent(System.Type)", sdk.typeof("via.render.SoftBloom"))

    local graphicsManager = sdk.get_managed_singleton("app.GraphicsManager")
    postFx.display = graphicsManager and graphicsManager:call("get_DisplaySettings")
    if not (postFx.tone and postFx.post and postFx.display) then return false end

    applyRendererProfile()

    return true
  end)

  postFx.isReady = isCallSuccessful and result == true
  if postFx.isReady then applyPostFx() end

  return postFx.isReady
end

local function isPlayer(gameObject)
  if not gameObject then return false end

  local transform = gameObject:call("get_Transform")
  local parent = transform and transform:call("get_Parent")
  while parent do
    local parentObject = parent:call("get_GameObject")
    if parentObject and parentObject:call("get_Name") == "MasterPlayer" then return true end
    parent = parent:call("get_Parent")
  end

  return false
end

local function scanFog(scene)
  local fogs, fogCount = state.findSceneComponents(scene, "via.render.Fog")
  if fogCount == 0 then return end

  state.fog = fogs:get_element(0)
  state.fogStartDistanceMeters = state.fog:call("get_StartDistance")
  state.fogDensityRatio = state.fog:call("get_Density")
  state.fog:call("set_StartDistance", FOG_START_DISTANCE_METERS)
  state.fog:call("set_Density", FOG_DENSITY_RATIO)
end

local OPTION_METHODS = {}
for _, method in ipairs(sdk.find_type_definition("app.OptionUtil"):get_methods()) do
  OPTION_METHODS[method:get_name() .. method:get_num_params()] = method
end

-- The profile save restores the menu's cloud quality at load, so config.ini alone cannot keep it.
local cloudOptionRetryAt = 0.0

-- The option system throws before the save loads, and each logged exception costs milliseconds.
local function applySimplifiedClouds()
  if readTimestampSeconds() < cloudOptionRetryAt then return end

  local isRead, currentQuality = pcall(function() return OPTION_METHODS.getOptionValue1:call(nil, SKY_CLOUD_QUALITY_OPTION) end)
  if not isRead then
    cloudOptionRetryAt = readTimestampSeconds() + 5.0
    return
  end

  if currentQuality == SKY_CLOUD_QUALITY_SIMPLIFIED then return end

  local isApplied = pcall(function()
    OPTION_METHODS.setOptionValue2:call(nil, SKY_CLOUD_QUALITY_OPTION, SKY_CLOUD_QUALITY_SIMPLIFIED)
    OPTION_METHODS.applyOptionValue2:call(nil, SKY_CLOUD_QUALITY_OPTION, SKY_CLOUD_QUALITY_SIMPLIFIED)
  end)
  if not isApplied then cloudOptionRetryAt = readTimestampSeconds() + 5.0 end
end

local function scanClouds(scene)
  local clouds, cloudCount = state.findSceneComponents(scene, "via.render.Cloudscape2")
  if cloudCount == 0 then return end

  applySimplifiedClouds()
  state.cloud = clouds:get_element(0)
  state.cloudRaymarchStepCount = state.cloud:call("get_CloudRaymarchNum")
  state.isCloudTurning = false
end

-- Most foliage shares one transform far from where it stands. Only its bounds give the real place.
local function readFoliagePosition(entry)
  -- shortcut: reads the bounds once per scan because one read costs 33 microseconds, read again if foliage that streams in later lands in the wrong place.
  if entry.x then return end

  local bounds = entry.component:call("get_MergedWorldAABB")
  if not settings.ThinGrass then
    local position = entry.component:call("get_GameObject"):call("get_Transform"):call("get_Position")
    bounds = { minpos = position, maxpos = position }
  end

  entry.x = (bounds.minpos.x + bounds.maxpos.x) / 2
  entry.y = (bounds.minpos.y + bounds.maxpos.y) / 2
  entry.z = (bounds.minpos.z + bounds.maxpos.z) / 2
end

local function scanFoliage(scene)
  local foliage, foliageCount = state.findSceneComponents(scene, "via.landscape.Foliage")
  if foliageCount == 0 then return end

  local isOilwellBasin = oilwell.isActive()
  for foliageIndex = 0, foliageCount - 1 do
    local component = foliage:get_element(foliageIndex)
    local gameObject = component:call("get_GameObject")
    local name = gameObject:call("get_Name")

    local entry = {
      component = component,
      original = {},
      drawDefault = component:call("get_DrawDefault"),
      isGrassHidden = false,
    }

    for _, flag in ipairs(FOLIAGE_FLAGS) do
      entry.original[flag] = component:call("get_" .. flag)
      local isPassEnabled = ENABLED_FOLIAGE_PASSES[flag] == true and entry.original[flag] == true
      if isOilwellBasin and (flag == "DrawShadowCast" or flag == "DrawSignedDistanceField") then
        isPassEnabled = false
      end
      component:call("set_" .. flag, isPassEnabled == true)
    end

    state.foliage[#state.foliage + 1] = entry
    local isGrass = name:find("Grass") ~= nil or name:find("Inaho") ~= nil
    if settings.ThinGrass and isGrass then
      -- Grass is thinned by density only. Hiding whole patches by distance removed all Windward grass.
      component:call("set_AllowDensityCulling", true)
      component:call("set_DrawShadowCast", false)
    end
  end
end

local culledNames = {}

local function noteCulledName(name, position, component)
  if not settings.LogCulledNames then return end

  local material = select(2, pcall(function() return component:call("get_MaterialName") end))
  if type(material) ~= "string" then material = "" end

  culledNames[#culledNames + 1] = string.format("%s|%s|%.1f,%.1f,%.1f",
    name, material, position.x, position.y, position.z)
end

local function writeCulledNames()
  if not settings.LogCulledNames then return end

  local file = io.open("CulledNames.txt", "w")
  if not file then return end

  for _, name in ipairs(culledNames) do
    file:write(name, "\n")
  end
  file:close()
end

local function isCullExempt(name)
  for _, pattern in ipairs(settings.CullExempt) do
    if name:find(pattern, 1, true) then return true end
  end

  return false
end

local function isCullEligible(name)
  local prefix = name:sub(1, 2)

  return prefix == "sm" or prefix == "st" or prefix == "Pr"
end

local function isNearOrigin(position)
  return math.abs(position.x) < 1 and math.abs(position.z) < 1
end

local function restoreCulledMeshes()
  for _, mesh in ipairs(state.culledMeshes) do
    pcall(function() mesh.component:call("set_DrawDefault", mesh.drawDefault) end)
  end
  state.culledMeshes = {}
end

local function buildMeshCullEntry(component, gameObject, name)
  if not gameObject then return nil end

  local isGrass = name:find("Grass") ~= nil or name:find("Inaho") ~= nil
  local isEligible = isCullEligible(name) and not isGrass
  local canCull = isEligible and not isPlayer(gameObject) and not isCullExempt(name)
  if not canCull then return nil end

  local position = gameObject:call("get_Transform"):call("get_Position")
  if isNearOrigin(position) then return nil end

  return {
    component = component,
    name = name,
    family = DensityCulling.findFamilyName(name),
    x = position.x,
    y = position.y,
    z = position.z,
  }
end

local function scanMeshes(scene)
  local shouldScan = settings.CullAmount > 0 and settings.CullEnabled == true and DensityCulling ~= nil
  if oilwell.isActive() then shouldScan = false end
  if not shouldScan then return end

  local meshes, meshCount = state.findSceneComponents(scene, "via.render.Mesh")
  if meshCount == 0 then return end

  local entries = {}
  for meshIndex = 0, meshCount - 1 do
    local component = meshes:get_element(meshIndex)
    local gameObject = component:call("get_GameObject")
    local name = gameObject and gameObject:call("get_Name") or ""
    local entry = buildMeshCullEntry(component, gameObject, name)
    if entry then entries[#entries + 1] = entry end
  end

  for _, entry in ipairs(DensityCulling.selectHidden(entries, settings.CullAmount)) do
    local drawDefault = entry.component:call("get_DrawDefault")
    entry.component:call("set_DrawDefault", false)
    state.culledMeshes[#state.culledMeshes + 1] = { component = entry.component, drawDefault = drawDefault }
    noteCulledName(entry.name, entry, entry.component)
  end
end

local function refreshMeshCulling()
  restoreCulledMeshes()
  culledNames = {}

  local scene = readCurrentScene()
  if scene then scanMeshes(scene) end

  writeCulledNames()
end

local function finishScan()
  state.isScanNeeded = false
  state.isGrassDirty = true
  state.grassUpdateIndex = 1
  state.lastCameraPosition = nil
  state.nextFogSeconds = readTimestampSeconds() + 5
  writeCulledNames()
end

local function scanScene()
  pcall(state.restoreScene)
  state.cloud, state.cloudRaymarchStepCount, state.fog = nil, nil, nil
  state.foliage, state.grass, state.culledMeshes = {}, {}, {}
  culledNames = {}

  local scene = readCurrentScene()
  if scene then
    scanFog(scene)
    scanClouds(scene)
    scanFoliage(scene)
    scanMeshes(scene)
  end

  finishScan()
end

local function distanceSquared(entry, point)
  local deltaX = entry.x - point.x
  local deltaY = entry.y - point.y
  local deltaZ = entry.z - point.z

  return deltaX * deltaX + deltaY * deltaY + deltaZ * deltaZ
end

local function isGrassHidden(patch, cameraPosition)
  local patchDistanceSquared = distanceSquared(patch, cameraPosition)
  if patch.isGrassHidden then
    return patchDistanceSquared > (GRASS_HIDE_DISTANCE_METERS - GRASS_HIDE_MARGIN_METERS)^2
  end

  return patchDistanceSquared > GRASS_HIDE_DISTANCE_METERS^2
end

local function updateGrass(cameraPosition)
  if not state.isGrassDirty then return end

  local lastGrassIndex = math.min(state.grassUpdateIndex + 95, #state.grass)
  for grassIndex = state.grassUpdateIndex, lastGrassIndex do
    local patch = state.grass[grassIndex]
    readFoliagePosition(patch)
    local patchIsHidden = isGrassHidden(patch, cameraPosition)
    if patchIsHidden ~= patch.isGrassHidden then
      patch.isGrassHidden = patchIsHidden
      local isVisible = patch.drawDefault == true and not patchIsHidden
      patch.component:call("set_DrawDefault", isVisible)
    end
  end

  state.isGrassDirty = lastGrassIndex ~= #state.grass
  state.grassUpdateIndex = lastGrassIndex + 1
end

state.restoreScene = function()
  if state.cloud then
    state.cloud:call("set_CloudRaymarchNum", state.cloudRaymarchStepCount)
  end
  if state.fog then
    state.fog:call("set_StartDistance", state.fogStartDistanceMeters)
    state.fog:call("set_Density", state.fogDensityRatio)
  end

  for _, foliage in ipairs(state.foliage or {}) do
    for flag, original in pairs(foliage.original) do
      foliage.component:call("set_" .. flag, original)
    end
    foliage.component:call("set_DrawDefault", foliage.drawDefault)
    foliage.component:call("set_AllowDensityCulling", false)
  end

  restoreCulledMeshes()

  state.isCloudTurning = false
end

local function refreshRendererProfile(timestampSeconds)
  if timestampSeconds - state.lastRendererSeconds < 30 then return end

  applyRendererProfile()
  state.lastRendererSeconds = timestampSeconds
end

local function readCameraTurnRadians(rotation)
  local previousRotation = state.previousCameraRotation
  state.previousCameraRotation = rotation
  if not previousRotation then return 0 end

  local rotationDot = math.abs(rotation.x * previousRotation.x + rotation.y * previousRotation.y
    + rotation.z * previousRotation.z + rotation.w * previousRotation.w)

  return 2 * math.acos(math.min(1, rotationDot))
end

local function updateCloudSteps(isTurning, timestampSeconds)
  local shouldUseLowSteps = isTurning or oilwell.isActive(timestampSeconds)
  if not state.cloud or shouldUseLowSteps == state.isCloudTurning then return end

  local isOilwellBasin = oilwell.isActive(timestampSeconds)
  local lowStepCount = CLOUD_RAYMARCH_STEP_COUNT_WHILE_TURNING
  if isOilwellBasin then lowStepCount = oilwell.cloudRaymarchStepCount end
  local cloudRaymarchStepCount = shouldUseLowSteps and lowStepCount or state.cloudRaymarchStepCount
  state.cloud:call("set_CloudRaymarchNum", cloudRaymarchStepCount)
  state.isCloudTurning = shouldUseLowSteps
end

local function areAllChunksUpdated()
  return state.grassUpdateIndex > #state.grass
end

local function markCameraMoved(position)
  local previousPosition = state.lastCameraPosition
  local hasMoved = not previousPosition or (position.x - previousPosition.x)^2
    + (position.y - previousPosition.y)^2 + (position.z - previousPosition.z)^2 > 4
  if not hasMoved then return end
  -- A pass takes many frames. Restarting it on every moved frame would never reach the end of the lists.
  local isWaitingForPass = previousPosition ~= nil and not areAllChunksUpdated()
  if isWaitingForPass then return end

  state.isGrassDirty = true
  state.grassUpdateIndex = 1
  state.lastCameraPosition = { x = position.x, y = position.y, z = position.z }
end

local function refreshFog(timestampSeconds)
  local isFogRefreshDue = state.fog ~= nil and timestampSeconds >= state.nextFogSeconds
  if not isFogRefreshDue then return end

  state.fog:call("set_StartDistance", FOG_START_DISTANCE_METERS)
  state.fog:call("set_Density", FOG_DENSITY_RATIO)
  applySimplifiedClouds()
  state.nextFogSeconds = timestampSeconds + 5
end

re.on_application_entry("WaitForVblank", function()
  local timestampSeconds = readTimestampSeconds()
  local isOilwellBasin = oilwell.isActive(timestampSeconds)
  if isOilwellBasin ~= state.isOilwellBasin then
    state.isOilwellBasin = isOilwellBasin
    state.lastRendererSeconds = 0
    state.isScanNeeded = true
  end
  if state.isScanNeeded then scanScene() end
  if not postFx.isReady then initPostFx() end
  refreshRendererProfile(timestampSeconds)

  local camera = sdk.get_primary_camera()
  if not camera then return end

  local transform = camera:call("get_GameObject"):call("get_Transform")
  local rotation = transform:call("get_Rotation")
  local position = transform:call("get_Position")
  local cameraTurnRadians = readCameraTurnRadians(rotation)
  state.cameraTurnRadians = cameraTurnRadians
  local hasTurned = cameraTurnRadians > TURN_THRESHOLD_RADIANS
  if hasTurned then state.lastMoveSeconds = timestampSeconds end

  local isTurning = timestampSeconds - state.lastMoveSeconds < RESTORE_DELAY_SECONDS
  updateCloudSteps(isTurning, timestampSeconds)
  markCameraMoved(position)
  updateGrass(position)

  refreshFog(timestampSeconds)
end)

-- Time-of-day lights only. Monster and effect lights are not touched.
local TIME_OF_DAY_PATTERNS = { "^[Mm]orning", "^[Dd]ay_", "^[Ee]vening", "^[Nn]ight" }
local timeOfDayLights, lightsDisabled, shadowsDisabled = {}, {}, {}
local lightFrame = 0

local function isTimeOfDayLight(name)
  for _, pattern in ipairs(TIME_OF_DAY_PATTERNS) do
    if name:find(pattern) then return true end
  end

  return false
end

local function restoreLights()
  for light in pairs(lightsDisabled) do
    pcall(light.call, light, "set_Enabled", true)
  end
  for light in pairs(shadowsDisabled) do
    pcall(light.call, light, "set_ShadowEnable", true)
  end
  lightsDisabled, shadowsDisabled, timeOfDayLights = {}, {}, {}
end

local function collectTimeOfDayLight(component, name)
  if not isTimeOfDayLight(name) then return end

  timeOfDayLights[#timeOfDayLights + 1] = {
    component = component,
    isFill = name:find("_Fill") ~= nil,
  }
end

local function scanLights()
  timeOfDayLights = {}

  local scene = readCurrentScene()
  if not scene then return end

  local lightTypeNames = { "via.render.SpotLight", "via.render.PointLight" }
  for _, typeName in ipairs(lightTypeNames) do
    local lights, lightCount = state.findSceneComponents(scene, typeName)
    for lightIndex = 0, lightCount - 1 do
      local component = lights:get_element(lightIndex)
      local gameObject = component:call("get_GameObject")
      local name = gameObject and gameObject:call("get_Name") or ""
      collectTimeOfDayLight(component, name)
    end
  end
end

local function trimLights()
  for _, light in ipairs(timeOfDayLights) do
    local component = light.component
    local isReadable, intensity = pcall(component.call, component, "get_Intensity")
    local isEnabledReadable, isEnabled = false, false
    if isReadable and intensity == 0 and not lightsDisabled[component] then
      isEnabledReadable, isEnabled = pcall(component.call, component, "get_Enabled")
    end
    local shouldDisable = isEnabledReadable and isEnabled == true
    if shouldDisable then
      pcall(component.call, component, "set_Enabled", false)
      lightsDisabled[component] = true
    end

    local shouldEnable = isReadable and intensity ~= 0 and lightsDisabled[component] == true
    if shouldEnable then
      pcall(component.call, component, "set_Enabled", true)
      lightsDisabled[component] = nil
    end

    local shouldDropShadow = false
    if light.isFill == true and not shadowsDisabled[component] then
      local isShadowReadable, hasShadow = pcall(component.call, component, "get_ShadowEnable")
      shouldDropShadow = isShadowReadable and hasShadow == true
    end
    if shouldDropShadow then
      pcall(component.call, component, "set_ShadowEnable", false)
      shadowsDisabled[component] = true
    end
  end
end

re.on_frame(function()
  lightFrame = lightFrame + 1
  if lightFrame % 600 == 1 then
    pcall(scanLights)
    pcall(trimLights)
  elseif lightFrame % 300 == 0 then
    pcall(trimLights)
  end
end)

-- Wildlife and distant enemies share one enemy-update hook.
local enemyManager, player
local playerX, playerY, playerZ
local enemyFrameCount, lastStageType = 0, nil
local decidedEnemies, enemyInfo = {}, {}
local wildlifeAccumulator = 0
local lastLargeQuestTargetFrame = nil
local isQuestActive = false
local NEARBY_SMALL_MONSTER_HIDE_DISTANCE_METERS = 100
-- Small monsters that can damage large monsters or have a large monster counterpart.
state.protectedNearbySmallMonsterCount = 3
state.largeMonsterCapableSmallMonsterIds = {
  [35] = true, -- Vespoid
  [36] = true, -- Conga
  [37] = true, -- Blango
  [43] = true, -- Bulaqchi
  [44] = true, -- Talioth
  [45] = true, -- Baunos
  [47] = true, -- Piragill
  [49] = true, -- Kranodath
  [50] = true, -- Comaqchi
  [52] = true, -- Rafma
  [54] = true, -- Nerscylla Hatchling
}
local WILDLIFE_LIMIT_BY_STAGE = {}
local currentStageIndex = nil

local function readCurrentStageIndex()
  local environmentManager = sdk.get_managed_singleton("app.EnvironmentManager")
  if not environmentManager then return nil end

  local isReadable, stageIndex = pcall(function() return environmentManager:get_field("_CurrentStage") end)

  return isReadable and stageIndex or nil
end

local function getWildlifeLimit(identifier)
  local stageLimits = WILDLIFE_LIMIT_BY_STAGE[currentStageIndex]

  return stageLimits and stageLimits[identifier]
end

local function advanceAccumulator(accumulator, percent)
  local updatedAccumulator = accumulator + percent
  if updatedAccumulator >= 100 then return updatedAccumulator - 100, true end

  return updatedAccumulator, false
end

local function shouldKeepWildlife(percent)
  local shouldKeep
  wildlifeAccumulator, shouldKeep = advanceAccumulator(wildlifeAccumulator, percent)

  return shouldKeep
end

local function scanPlayer()
  enemyFrameCount = enemyFrameCount + 1
  if enemyFrameCount % 1800 ~= 1 then return end

  enemyInfo, player = {}, nil
  local isFound, gameObject = pcall(function()
    return readCurrentScene():call("findGameObject(System.String)", "MasterPlayer")
  end)
  player = isFound and gameObject or nil

  enemyManager = enemyManager or sdk.get_managed_singleton("app.EnemyManager")
  missionManager = missionManager or sdk.get_managed_singleton("app.MissionManager")
end

local function updatePlayerPosition()
  if not player then return end

  local isReadable, position = pcall(function()
    return player:call("get_Transform"):call("get_Position")
  end)
  if isReadable and position then
    playerX, playerY, playerZ = position.x, position.y, position.z
  else
    player = nil
  end
end

re.on_frame(function()
  scanPlayer()
  updatePlayerPosition()
end)

local function readEnemyContext(args)
  local character = sdk.to_managed_object(args[2])
  local context = character and character:get_field("_Context")
  local enemy = context and context:get_field("_Em")

  return character, context, enemy
end

local function isQuestTarget(enemy)
  local browser = enemy:get_Browser()
  local key = browser and browser:get_ThisTargetAccessKey()

  return key ~= nil and missionManager:isQuestTarget(key)
end

local function resetEnemyDecisions(stageType, stageIndex)
  decidedEnemies, enemyInfo = {}, {}
  wildlifeAccumulator = 0
  lastLargeQuestTargetFrame = nil
  lastStageType = stageType
  currentStageIndex = stageIndex
end

local function thinWildlife(enemy, context)
  if settings.AnimalKeepPercent >= 100 then return end

  local isWildlife = enemy:get_IsAnimal()
  if not isWildlife then return end
  if isQuestTarget(enemy) then return end

  local identifier = enemy:get_EmID()
  local hasWildlifeLimit = getWildlifeLimit(identifier) ~= nil
  local isExemptWildlife = identifier ~= nil and identifier >= 57 and identifier <= 77
  local shouldThinWildlife = not isExemptWildlife and not hasWildlifeLimit
  if shouldThinWildlife and not shouldKeepWildlife(settings.AnimalKeepPercent) then
    enemyManager:requestRemove(context, 0, true)
  end
end

local function trackEnemy(enemy, character, context, address)
  local info = enemyInfo[address]
  if info then return info end

  local isSmallMonster = enemy:get_IsZako()
  local isLargeMonster = not isSmallMonster and not enemy:get_IsAnimal()
  info = {
    checkedAtFrameCount = -1000,
    updateIntervalFrames = 1,
    character = character,
    context = context,
    enemy = enemy,
    identifier = enemy:get_EmID(),
    isSmallMonster = isSmallMonster,
    isLargeMonster = isLargeMonster,
  }
  enemyInfo[address] = info

  return info
end

local stageCheckedAtFrameCount = -1

local function updateEnemyDistance(info)
  if enemyFrameCount - info.checkedAtFrameCount < 30 then return end

  info.checkedAtFrameCount = enemyFrameCount
  info.updateIntervalFrames = 1

  local isChecked, isQuestTargetEnemy = pcall(isQuestTarget, info.enemy)
  local isTrackedQuestTarget = isChecked and isQuestTargetEnemy == true
  info.isQuestTarget = isTrackedQuestTarget
  if isTrackedQuestTarget then return end

  local isReadable, position = pcall(function()
    return info.character:call("get_GameObject"):call("get_Transform"):call("get_Position")
  end)
  if not isReadable or not position or not playerX then return end

  info.distanceSquared = (position.x - playerX)^2 + (position.y - playerY)^2
    + (position.z - playerZ)^2
  if not settings.DistantAnimationDecimation then return end

  if info.distanceSquared > FAR_DISTANCE_METERS^2 then
    info.updateIntervalFrames = FAR_UPDATE_INTERVAL_FRAMES
  elseif info.distanceSquared > ANIMATION_MID_DISTANCE_METERS^2 then
    info.updateIntervalFrames = ANIMATION_MID_UPDATE_INTERVAL_FRAMES
  end
end

local function findEnemyInfo(address, args)
  local character, context, enemy = readEnemyContext(args)
  if not enemy then return nil end

  if not decidedEnemies[address] then
    decidedEnemies[address] = true
    thinWildlife(enemy, context)
  end

  return trackEnemy(enemy, character, context, address)
end

local function refreshStageDecisions()
  if enemyFrameCount - stageCheckedAtFrameCount < 30 then return end

  stageCheckedAtFrameCount = enemyFrameCount
  local stageType = missionManager:getActiveStageType()
  local stageIndex = readCurrentStageIndex()
  if stageType ~= lastStageType or stageIndex ~= currentStageIndex then
    resetEnemyDecisions(stageType, stageIndex)
  end
end

local function enforceWildlifeLimits()
  if not enemyManager then return end

  local stageLimits = WILDLIFE_LIMIT_BY_STAGE[currentStageIndex]
  if not stageLimits then return end

  for identifier, limit in pairs(stageLimits) do
    local isFound, enemyList = pcall(function() return enemyManager:call("findEnemyList_EmID", identifier) end)
    if isFound and enemyList then
      local enemyCount = enemyList:get_size()
      if enemyCount > limit then
        local entries = {}
        for enemyIndex = 0, enemyCount - 1 do
          pcall(function()
            local manageInfo = enemyList:get_element(enemyIndex)
            if manageInfo:call("get_CharacterValid") ~= true then return end

            local holder = manageInfo:call("get_Context")
            if not holder then return end

            local enemy = holder:call("get_Em")
            if enemy and isQuestTarget(enemy) then return end

            local uniqueIndex = 0
            pcall(function()
              uniqueIndex = manageInfo:call("get_Browser"):call("get_UniqueIndex") or 0
            end)
            entries[#entries + 1] = {
              holder = holder,
              rank = (math.abs(uniqueIndex) * 0.6180339887) % 1,
              uniqueIndex = uniqueIndex,
            }
          end)
        end
        if #entries > limit then
          table.sort(entries, function(first, second)
            if first.rank ~= second.rank then return first.rank < second.rank end

            return first.uniqueIndex < second.uniqueIndex
          end)
          for entryIndex = limit + 1, #entries do
            pcall(function()
              enemyManager:call("requestRemove", entries[entryIndex].holder, 0, true)
            end)
          end
        end
      end
    end
  end
end

local function readIsQuestActive()
  if not missionManager then return false end
  local isActiveOk, isActive = pcall(function() return missionManager:call("get_IsActiveQuest") end)
  local isPlayingOk, isPlaying = pcall(function() return missionManager:call("get_IsPlayingQuest") end)

  return (isActiveOk and isActive == true) or (isPlayingOk and isPlaying == true)
end

state.enforceProtectedSmallMonsterCount = function()
  if not enemyManager or not playerX then return end

  for identifier in pairs(state.largeMonsterCapableSmallMonsterIds) do
    local isFound, enemyList = pcall(function() return enemyManager:call("findEnemyList_EmID", identifier) end)
    if isFound and enemyList then
      local entries = {}
      for enemyIndex = 0, enemyList:get_size() - 1 do
        pcall(function()
          local manageInfo = enemyList:get_element(enemyIndex)
          if manageInfo:call("get_CharacterValid") ~= true then return end

          local holder = manageInfo:call("get_Context")
          if not holder then return end

          local enemy = holder:call("get_Em")
          if not enemy or isQuestTarget(enemy) then return end

          local position = manageInfo:call("get_Pos")
          if not position then return end

          local distanceSquared = (position.x - playerX)^2 + (position.y - playerY)^2
            + (position.z - playerZ)^2
          if distanceSquared > NEARBY_SMALL_MONSTER_HIDE_DISTANCE_METERS^2 then return end

          local uniqueIndex = 0
          pcall(function()
            uniqueIndex = manageInfo:call("get_Browser"):call("get_UniqueIndex") or 0
          end)
          entries[#entries + 1] = {
            holder = holder,
            distanceSquared = distanceSquared,
            uniqueIndex = uniqueIndex,
          }
        end)
      end
      local protectedCount = state.protectedNearbySmallMonsterCount
      if #entries > protectedCount then
        table.sort(entries, function(first, second)
          if first.distanceSquared ~= second.distanceSquared then
            return first.distanceSquared < second.distanceSquared
          end

          return first.uniqueIndex < second.uniqueIndex
        end)
        for entryIndex = protectedCount + 1, #entries do
          pcall(function()
            enemyManager:call("requestRemove", entries[entryIndex].holder, 0, true)
          end)
        end
      end
    end
  end
end

local wildlifeLimitFrameCount = 0
re.on_frame(function()
  wildlifeLimitFrameCount = wildlifeLimitFrameCount + 1
  if wildlifeLimitFrameCount % 30 ~= 1 then return end

  if enemyManager and missionManager then
    isQuestActive = readIsQuestActive()
    local hasLargeQuestTarget = lastLargeQuestTargetFrame ~= nil
      and enemyFrameCount - lastLargeQuestTargetFrame <= 120
    if isQuestActive and hasLargeQuestTarget then
      pcall(state.enforceProtectedSmallMonsterCount)
    end
  end
  pcall(enforceWildlifeLimits)
end)

sdk.hook(sdk.find_type_definition("app.EnemyCharacter"):get_method("update()"), function(args)
  if not playerX or not enemyManager or not missionManager then return end

  refreshStageDecisions()

  -- Known enemies only refresh their distance every 30 frames, then leave.
  local address = sdk.to_int64(args[2])
  local known = enemyInfo[address] or findEnemyInfo(address, args)
  if not known then return end
  local enemy = known.enemy

  local isSmallMonster = known.isSmallMonster
  local isLargeMonster = known.isLargeMonster
  updateEnemyDistance(known)
  if isLargeMonster and known.isQuestTarget == true then
    lastLargeQuestTargetFrame = enemyFrameCount
  end

  local hasLargeQuestTarget = lastLargeQuestTargetFrame ~= nil
    and enemyFrameCount - lastLargeQuestTargetFrame <= 120
  local isNearbySmallMonster = known.distanceSquared ~= nil
    and known.distanceSquared <= NEARBY_SMALL_MONSTER_HIDE_DISTANCE_METERS^2
  local isProtectedSmallMonster = isSmallMonster
    and state.largeMonsterCapableSmallMonsterIds[known.identifier] == true
  if isQuestActive and hasLargeQuestTarget and isSmallMonster and not isProtectedSmallMonster
    and isNearbySmallMonster then
    local isChecked, isSmallQuestTarget = pcall(isQuestTarget, enemy)
    local canRemoveSmallMonster = not (isChecked and isSmallQuestTarget)
    local hasRecentRemoveRequest = known.removeRequestedAtFrame ~= nil
      and enemyFrameCount - known.removeRequestedAtFrame < 30
    if canRemoveSmallMonster and not hasRecentRemoveRequest then
      known.removeRequestedAtFrame = enemyFrameCount
      pcall(function() enemyManager:requestRemove(known.context, 0, true) end)
    end
  end

  if known.updateIntervalFrames == 1 then return end

  local updatePhase = (enemyFrameCount + address // 16) % known.updateIntervalFrames
  if updatePhase ~= 0 then return sdk.PreHookResult.SKIP_ORIGINAL end
end, function(retval) return retval end)

local function thinEffectPlayer(item, spawnRatio)
  local quality = item:call("get_QualitySettings")
  if not quality then return end

  local qualityState = state.effectQualityState[quality]
  if not qualityState then
    local isReadable, baseRatio = pcall(quality.call, quality, "get_SpawnVolumeRatio")
    if not isReadable or type(baseRatio) ~= "number" then return end
    qualityState = { baseRatio = baseRatio, appliedRatio = nil }
    state.effectQualityState[quality] = qualityState
  end

  local targetRatio = qualityState.baseRatio * spawnRatio
  if qualityState.appliedRatio == targetRatio then return end

  local isSet = pcall(quality.call, quality, "set_SpawnVolumeRatio", targetRatio)
  if isSet then qualityState.appliedRatio = targetRatio end
end

local function thinEffects(effectContainer)
  if not effectContainer then return end

  local isOilwellBasin = oilwell.isActive()
  local spawnRatio = isOilwellBasin and oilwell.effectSpawnRatio or EFFECT_SPAWN_RATIO
  local isReadable, players = pcall(function() return effectContainer:call("getAllPlayers") end)
  if not isReadable or not players then return end

  local isFound, items = pcall(function() return players:get_field("_items") end)
  if not isFound or not items then return end

  local hasSize, itemCount = pcall(function() return items:get_size() end)
  if not hasSize or not itemCount then return end

  for itemIndex = 0, itemCount - 1 do
    local hasItem, item = pcall(function() return items:get_element(itemIndex) end)
    if hasItem and item then
      pcall(thinEffectPlayer, item, spawnRatio)
    end
  end
end

pcall(sdk.hook, sdk.find_type_definition("app.EPVExpertFootLandingCustom"):get_method("playEffect"),
  function() return sdk.PreHookResult.SKIP_ORIGINAL end)
pcall(sdk.hook, sdk.find_type_definition("via.effect.script.EPVStandard"):get_method("requestEffect"),
  nil, function(retval)
    thinEffects(sdk.to_managed_object(retval))

    return retval
  end)

re.on_script_reset(function()
  pcall(state.restoreScene)
  pcall(restoreLights)
  pcall(restoreUpscalingLevel)
end)

local cameraManagerType = sdk.find_type_definition("app.CameraManager")
local onSceneLoad = cameraManagerType and cameraManagerType:get_method("onSceneLoadFadeIn")
if onSceneLoad then
  pcall(sdk.hook, onSceneLoad, function()
    state.isScanNeeded = true
    postFx.isReady = false
    monsterDitherCatchUp.isDone = false
    monsterDitherCatchUp.meshes = nil
    monsterDitherCatchUp.nextMeshIndex = 0
    decidedEnemies, enemyInfo = {}, {}
    wildlifeAccumulator = 0
    lastLargeQuestTargetFrame = nil
    isQuestActive = false
    lastStageType = nil
    currentStageIndex = readCurrentStageIndex()
    lightFrame = 0
    oilwell.nextStageCheckSeconds = -1
  end)
end

local OVERLAY_TEXT_COLOR = 0xF2FFFFFF
local OVERLAY_SHADOW_COLOR = 0xB3000000
-- The game's HUD text carries a dark outline, which a single offset copy does not read as.
local OVERLAY_SHADOW_OFFSETS_PIXELS = {
  { -1, -1 }, { 0, -1 }, { 1, -1 },
  { -1, 0 },             { 1, 0 },
  { -1, 1 },  { 0, 1 },  { 1, 1 },
}

local overlay = {
  fonts = {},
  renderer = sdk.get_native_singleton("via.render.Renderer"),
  rendererType = sdk.find_type_definition("via.render.Renderer"),
}

local function readOutputSizePixels()
  if not overlay.renderer then return nil, nil end

  local isReadable, resolution = pcall(sdk.call_native_func, overlay.renderer, overlay.rendererType, "get_NormalWindowResolution")
  if not isReadable or not resolution then return nil, nil end

  local widthPixels = tonumber(resolution.x)
  local heightPixels = tonumber(resolution.y)
  if not widthPixels or not heightPixels then return nil, nil end

  return widthPixels, heightPixels
end

local function findOverlayFont(fontHeightPixels)
  local font = overlay.fonts[fontHeightPixels]
  if font then return font end

  for _, fontFamily in ipairs({ "Noto Sans Medium", "Segoe UI" }) do
    local isFontLoaded, loadedFont = pcall(d2d.Font.new, fontFamily, fontHeightPixels, false, false)
    if isFontLoaded and loadedFont then
      overlay.fonts[fontHeightPixels] = loadedFont

      return loadedFont
    end
  end

  return nil
end

local function drawRenderResolution()
  if not settings.ShowRenderResolution or not OverlayLayout then return end

  local level = readUpscalingLevel()
  local scale = level and UPSCALING_RENDER_SCALE_BY_LEVEL[level]
  local label = level and UPSCALING_LABEL_BY_LEVEL[level]
  local outputWidthPixels, outputHeightPixels = readOutputSizePixels()
  local canDraw = scale and label and outputWidthPixels and outputHeightPixels
  if not canDraw then return end

  local layout = OverlayLayout.calculate(outputWidthPixels, outputHeightPixels)
  local renderWidthPixels = math.floor(layout.pictureWidthPixels * scale + 0.5)
  local renderHeightPixels = math.floor(layout.pictureHeightPixels * scale + 0.5)
  local text = string.format("%s  %d×%d  %d%%", label, renderWidthPixels, renderHeightPixels, math.floor(scale * 100 + 0.5))

  local font = findOverlayFont(layout.fontHeightPixels)
  if not font then return end

  local isMeasured, textWidthPixels = pcall(function() return font:measure(text) end)
  if not isMeasured or not textWidthPixels then
    textWidthPixels = (utf8.len(text) or #text) * layout.fontHeightPixels * 0.55
  end

  local xPixels = math.floor(layout.rightEdgePixels - textWidthPixels)
  local shadowOffsetPixels = layout.shadowOffsetPixels

  for _, offset in ipairs(OVERLAY_SHADOW_OFFSETS_PIXELS) do
    d2d.text(font, text, xPixels + offset[1] * shadowOffsetPixels,
      layout.topYPixels + offset[2] * shadowOffsetPixels, OVERLAY_SHADOW_COLOR)
  end

  d2d.text(font, text, xPixels, layout.topYPixels, OVERLAY_TEXT_COLOR)
end

if d2d and d2d.register then
  d2d.register(function() end, drawRenderResolution)
end

local function drawPopulationSettings()
  local hasChanged
  hasChanged, settings.AnimalKeepPercent = imgui.slider_int("Wildlife kept (%)", settings.AnimalKeepPercent, 0, 100)
  if hasChanged then
    decidedEnemies, wildlifeAccumulator = {}, 0
    saveSettings()
  end
end

local function drawSceneSettings()
  local hasChanged
  hasChanged, settings.ThinGrass = imgui.checkbox("Thin grass", settings.ThinGrass)
  if hasChanged then
    state.restoreScene()
    state.isScanNeeded = true
    state.lastRendererSeconds = 0
    saveSettings()
  end

  local cullLabel = string.format("Cull repeated props (%d hidden)", #state.culledMeshes)
  hasChanged, settings.CullEnabled = imgui.checkbox(cullLabel, settings.CullEnabled)
  if hasChanged then
    refreshMeshCulling()
    saveSettings()
  end

  hasChanged, settings.DistantAnimationDecimation = imgui.checkbox("Distant animation decimation", settings.DistantAnimationDecimation)
  if hasChanged then saveSettings() end

  hasChanged, settings.ShadowResolution = imgui.slider_int("Shadow resolution (px)", settings.ShadowResolution, 128, 1024)
  if hasChanged then
    local lightRenderer = sdk.get_native_singleton("via.render.LightRenderer")
    local lightRendererType = sdk.find_type_definition("via.render.LightRenderer")
    sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowResolution", settings.ShadowResolution)
    saveSettings()
  end
end

local function drawResolutionSettings()
  local hasChanged
  hasChanged, settings.DynamicResolution = imgui.checkbox("Dynamic resolution", settings.DynamicResolution)
  local shouldRestoreUpscaling = hasChanged and not settings.DynamicResolution
  if shouldRestoreUpscaling then restoreUpscalingLevel() end
  if hasChanged then saveSettings() end

  hasChanged, settings.ShowRenderResolution = imgui.checkbox("Show render resolution", settings.ShowRenderResolution)
  if hasChanged then saveSettings() end
end

local function drawFrameGenerationSettings()
  local frameGenerationProvider = settings.FrameGenerationProvider
  local isMakoAvailable = frameGenerationProvider == "mako" and makoConfigPath ~= nil and MakoFrameGeneration ~= nil
  if isMakoAvailable then
    local wasFrameGenerationEnabled = settings.FrameGenerationEnabled
    local hasChanged
    hasChanged, settings.FrameGenerationEnabled = imgui.checkbox("Frame generation (MAKO)", wasFrameGenerationEnabled)
    if hasChanged then applyMakoFrameGenerationEnabled(settings.FrameGenerationEnabled, wasFrameGenerationEnabled) end
  elseif frameGenerationProvider == "lsfg" then
    imgui.text("Frame generation: LSFG-VK")
  else
    imgui.text("Frame generation: off")
  end

  if makoFrameGenerationError then imgui.text(makoFrameGenerationError) end
end

re.on_draw_ui(function()
  if not imgui.tree_node("Wilds Performance") then return end

  drawPopulationSettings()
  drawSceneSettings()
  drawResolutionSettings()
  drawFrameGenerationSettings()

  imgui.tree_pop()
end)
