-- Steam Deck Enhancement for Monster Hunter Wilds.
-- Rendering profile measured on Steam Deck.

local settings = json.load_file("SteamDeckEnhancement.json") or {}
if settings.KeepPercent == nil then settings.KeepPercent = 25 end
if settings.AnimalKeepPercent == nil then settings.AnimalKeepPercent = 25 end
if settings.ThinGrass == nil then settings.ThinGrass = true end
if settings.CullAmount == nil then settings.CullAmount = 10 end
if settings.CullEnabled == nil then settings.CullEnabled = true end
-- sm13_ holds the climbable path vines, which must never be culled.
if type(settings.CullExempt) ~= "table" then settings.CullExempt = { "sm13_", "Vine", "Liana" } end
local loadedDensityCulling, DensityCulling = pcall(require, "DensityCulling")
if not loadedDensityCulling then DensityCulling = nil end
if settings.DynamicResolution == nil then settings.DynamicResolution = true end
if settings.ResolutionLog == nil then settings.ResolutionLog = true end
if settings.ShowRenderResolution == nil then settings.ShowRenderResolution = false end
if settings.FrameGenerationEnabled == nil then settings.FrameGenerationEnabled = true end
if settings.FrameGenerationProvider == nil then settings.FrameGenerationProvider = "mako" end
if settings.DynamicResolutionDropCooldownSeconds == nil then settings.DynamicResolutionDropCooldownSeconds = 2.5 end
if settings.SlowFrameMilliseconds == nil then settings.SlowFrameMilliseconds = 34.0 end
if settings.DynamicResolutionFloor == nil then settings.DynamicResolutionFloor = "ultraPerformance" end
if settings.DynamicResolutionOutsideFloor == nil then settings.DynamicResolutionOutsideFloor = "maxPerformance" end
if settings.DynamicResolutionOutsideDropMilliseconds == nil then settings.DynamicResolutionOutsideDropMilliseconds = 37.0 end
if settings.DynamicResolutionOutsideClimbMilliseconds == nil then settings.DynamicResolutionOutsideClimbMilliseconds = 35.0 end
if settings.DynamicResolutionCeiling == nil then settings.DynamicResolutionCeiling = "maxQuality" end
if settings.DynamicResolutionClimbCooldownSeconds == nil then settings.DynamicResolutionClimbCooldownSeconds = 5.0 end

local loadedMakoModule, MakoFrameGeneration = pcall(require, "MakoFrameGeneration")
if not loadedMakoModule then MakoFrameGeneration = nil end

local function saveSettings()
  json.dump_file("SteamDeckEnhancement.json", settings)
end

local GRASS_CELL_DISTANCE = 100.0
local GRASS_DENSITY = 0.5
local STOCK_GRASS_DENSITY = 0.8
local FOG_START_DISTANCE = 30.0
local FOG_DENSITY = 0.65
local CLOUD_STEPS_WHILE_TURNING = 32
local SKY_CLOUD_QUALITY_OPTION = 243
local SKY_CLOUD_QUALITY_SIMPLIFIED = 5
local SHADOW_RESOLUTION = 218
local EFFECT_DENSITY = 0.465
local RESTORE_DELAY = 0.15
local TURN_RADIANS = 0.003
local FAR_DISTANCE = 100
local FAR_UPDATE_EVERY = 8

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local stopwatch = sdk.find_type_definition("System.Diagnostics.Stopwatch"):get_method("GetTimestamp")

local function now()
  return stopwatch:call(nil) / 10000000
end

local function findMakoConfigPath()
  local file = io.open("mako-render-conf.toml", "r")
  if not file then return nil end

  file:close()

  return "mako-render-conf.toml"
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

local function readMakoFrameGeneration()
  if not makoConfigPath or not MakoFrameGeneration then return nil end

  local content = readTextFile(makoConfigPath)
  if not content then return nil end

  return MakoFrameGeneration.readEnabled(content)
end

local function writeMakoFrameGeneration(enabled)
  if not makoConfigPath or not MakoFrameGeneration then return false end

  local content = readTextFile(makoConfigPath)
  if not content then return false end

  local updated = MakoFrameGeneration.setEnabled(content, enabled)
  if not updated then return false end

  local file = io.open(makoConfigPath, "w")
  if not file then return false end

  file:write(updated)
  file:close()

  return true
end

local savedFrameGeneration = readMakoFrameGeneration()
if savedFrameGeneration ~= nil then settings.FrameGenerationEnabled = savedFrameGeneration end
local makoFrameGenerationError = nil

local function applyMakoFrameGeneration(enabled, previous)
  if writeMakoFrameGeneration(enabled) then
    makoFrameGenerationError = nil
    saveSettings()

    return
  end

  settings.FrameGenerationEnabled = previous
  makoFrameGenerationError = "Frame generation: could not write MAKO config"
end

local function currentScene()
  return sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
end

local state = {
  needsScan = true,
  cloudTurning = false,
  lastMove = 0,
  nextFog = 0,
  lastRenderer = 0,
  grassIndex = 1,
  dirty = false,
  grassDirty = false,
  culledMeshes = {},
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
local UPSCALING_SCALE_BY_LEVEL = {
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
local UPSCALING_WINDOW_FRAMES = 24
local UPSCALING_MINIMUM_QUIET_FRAMES = 12
local UPSCALING_CHECK_SECONDS = 0.4
local UPSCALING_DROP_CHECKS = 2
local UPSCALING_OUTSIDE_DROP_CHECKS = 3
local UPSCALING_CLIMB_CHECKS = 5
local UPSCALING_OUTSIDE_CLIMB_CHECKS = 3
local UPSCALING_TURN_VETO_RADIANS = 0.03
local UPSCALING_CALM_SECONDS = 0.6
local UPSCALING_CLIMB_BAR_MILLISECONDS = 31.0
local UPSCALING_ULTRA_DROP_MILLISECONDS = 35.75
local UPSCALING_ULTRA_CLIMB_MILLISECONDS = 33.0
local UPSCALING_MEASUREMENT_SECONDS = 2.5
local UPSCALING_REVERT_PAUSE_SECONDS = 10
local UPSCALING_DEFAULT_CLIMB_COST_MILLISECONDS = 2.0
local UPSCALING_MAXIMUM_CLIMB_COST_MILLISECONDS = 2.4
local UPSCALING_SAMPLE_LIMIT_MILLISECONDS = 250

local upscaling = {
  interface = nil,
  type = sdk.find_type_definition("via.render.UpscalingInterface"),
  lastFrame = now(),
  window = {},
  nextCheck = 0,
  nextChange = 0,
  levelIndex = nil,
  ceilingIndex = nil,
  commanded = nil,
  climbChecks = 0,
  slowChecks = 0,
  revertsInRow = 0,
  dropStartedAt = nil,
  medianBeforeDrop = nil,
  levelBeforeDrop = nil,
  pauseUntil = 0,
  pauseLevel = nil,
  climbCostMilliseconds = {},
  inQuest = nil,
}

local function findUpscalingLevelIndex(value)
  for index, level in ipairs(UPSCALING_LEVELS) do
    if level == value then return index end
  end

  return nil
end

local missionState = nil

local function isPlayingQuest()
  missionState = missionState or sdk.get_managed_singleton("app.MissionManager")
  if not missionState then return false end

  local ok, value = pcall(function() return missionState:call("get_IsPlayingQuest") end)

  return ok and value == true
end

local function findResolutionCeilingIndex(liveIndex, inQuest)
  if inQuest then
    return findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME.balanced) or liveIndex
  end

  return findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME[settings.DynamicResolutionCeiling]) or liveIndex
end

local function readUpscalingLevel()
  if not upscaling.interface then return nil end

  local ok, value = pcall(sdk.call_native_func, upscaling.interface, upscaling.type, "get_UpscalingQuality")
  if not ok or not value then return nil end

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
  local needsHeader = existing == nil
  local shouldRotate = false
  if existing then
    local size = existing:seek("end")
    existing:close()
    shouldRotate = (size or 0) > RESOLUTION_LOG_LIMIT_BYTES
  end

  if shouldRotate then
    -- Only start a new file if the old one moved; otherwise keep appending rather than lose it.
    needsHeader = os.rename(RESOLUTION_LOG_PATH, RESOLUTION_LOG_PATH .. ".old") and true or false
  end

  local file = needsHeader and io.open(RESOLUTION_LOG_PATH, "w") or nil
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
  last = now(),
  nextWrite = 0,
  switches = 0,
  samples = {},
  frames = 0,
  turnFrames = 0,
  level = nil,
  windowLevel = nil,
  mixedLevel = false,
}

local function resetUpscalingWindow()
  upscaling.window = {}
  upscaling.climbChecks = 0
  upscaling.slowChecks = 0
end

local function commandUpscalingLevel(index, cooldownSeconds)
  local ok = pcall(sdk.call_native_func, upscaling.interface, upscaling.type, "set_UpscalingQuality", UPSCALING_LEVELS[index])
  if not ok then return false end

  upscaling.levelIndex = index
  upscaling.commanded = UPSCALING_LEVELS[index]
  upscaling.nextChange = now() + (cooldownSeconds or settings.DynamicResolutionClimbCooldownSeconds)
  resetUpscalingWindow()

  return true
end

local function restoreUpscalingLevel()
  local ceilingIndex = upscaling.ceilingIndex
  if not ceilingIndex or not upscaling.interface then return end

  local ok = pcall(sdk.call_native_func, upscaling.interface, upscaling.type, "set_UpscalingQuality", UPSCALING_LEVELS[ceilingIndex])
  if not ok then return end

  upscaling.levelIndex = ceilingIndex
  upscaling.commanded = nil
  resetUpscalingWindow()
end

local function findQuietWindowMedian()
  local values = {}
  for _, entry in ipairs(upscaling.window) do
    if not entry.turn then table.insert(values, entry.milliseconds) end
  end

  if #values < UPSCALING_MINIMUM_QUIET_FRAMES then return nil end

  table.sort(values)

  return values[math.floor(#values * 0.5) + 1]
end

local function finishDropMeasurement(timestamp, quietMedianMilliseconds)
  local gainMilliseconds = upscaling.medianBeforeDrop - quietMedianMilliseconds
  local currentLevel = readUpscalingLevel()

  logResolutionRow({
    kind = "drop",
    time = os.date("%Y-%m-%dT%H:%M:%S"),
    quest = isPlayingQuest(),
    fromLevel = upscaling.levelBeforeDrop,
    toLevel = currentLevel,
    level = currentLevel,
    medianBefore = string.format("%.2f", upscaling.medianBeforeDrop),
    medianAfter = string.format("%.2f", quietMedianMilliseconds),
    gain = string.format("%.2f", gainMilliseconds),
  })

  upscaling.dropStartedAt = nil

  if gainMilliseconds >= 0 then
    upscaling.revertsInRow = 0
    upscaling.climbCostMilliseconds[upscaling.levelIndex] = math.min(gainMilliseconds, UPSCALING_MAXIMUM_CLIMB_COST_MILLISECONDS)

    return
  end

  upscaling.revertsInRow = upscaling.revertsInRow + 1
  if upscaling.revertsInRow < 2 then return end

  upscaling.revertsInRow = 0
  upscaling.pauseUntil = timestamp + UPSCALING_REVERT_PAUSE_SECONDS
  upscaling.pauseLevel = upscaling.levelIndex
  if upscaling.levelIndex < upscaling.ceilingIndex then
    commandUpscalingLevel(upscaling.levelIndex + 1)
  end
end

local function synchronizeUpscalingContext(inQuest, liveValue, liveIndex)
  local ceilingIndex = findResolutionCeilingIndex(liveIndex, inQuest)
  local hasQuestChanged = inQuest ~= upscaling.inQuest

  if hasQuestChanged then
    upscaling.inQuest = inQuest
    upscaling.ceilingIndex = ceilingIndex
    upscaling.levelIndex = liveIndex
    upscaling.pauseUntil = 0
    upscaling.pauseLevel = nil
    upscaling.climbCostMilliseconds = {}
    upscaling.revertsInRow = 0
    upscaling.dropStartedAt = nil
    resetUpscalingWindow()
  end

  local shouldRestoreQuality = hasQuestChanged and not inQuest and liveIndex ~= ceilingIndex
  if shouldRestoreQuality then commandUpscalingLevel(ceilingIndex) end
  if hasQuestChanged then return nil end

  upscaling.ceilingIndex = ceilingIndex

  local maximumQualityIndex = findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME.maxQuality) or ceilingIndex
  local shouldLowerAboveQuality = not upscaling.commanded and liveIndex > maximumQualityIndex
  if shouldLowerAboveQuality then
    commandUpscalingLevel(maximumQualityIndex)

    return nil
  end

  local hasUnexpectedLevel = upscaling.commanded and liveValue ~= upscaling.commanded
  local hasManualLevelChange = not upscaling.commanded and liveIndex ~= upscaling.levelIndex
  if hasUnexpectedLevel or hasManualLevelChange then
    upscaling.levelIndex = liveIndex
    upscaling.commanded = nil
    resetUpscalingWindow()

    return nil
  end

  return ceilingIndex
end

local function climbUpscalingIfReady(timestamp, quietMedianMilliseconds, ceilingIndex, inQuest)
  local climbCostMilliseconds = upscaling.climbCostMilliseconds[upscaling.levelIndex]
    or UPSCALING_DEFAULT_CLIMB_COST_MILLISECONDS
  local isCalm = timestamp - state.lastMove > UPSCALING_CALM_SECONDS
  local climbCheckCount = inQuest and UPSCALING_CLIMB_CHECKS or UPSCALING_OUTSIDE_CLIMB_CHECKS
  local climbBarMilliseconds = settings.DynamicResolutionOutsideClimbMilliseconds
  if inQuest then climbBarMilliseconds = UPSCALING_CLIMB_BAR_MILLISECONDS end

  local isAtUltraPerformance = UPSCALING_LEVELS[upscaling.levelIndex] == UPSCALING_LEVEL_BY_NAME.ultraPerformance
  if inQuest and isAtUltraPerformance then climbBarMilliseconds = UPSCALING_ULTRA_CLIMB_MILLISECONDS end

  local canClimb = quietMedianMilliseconds + climbCostMilliseconds < climbBarMilliseconds
    and isCalm and upscaling.levelIndex < ceilingIndex
  if not canClimb then
    upscaling.climbChecks = 0

    return false
  end

  upscaling.climbChecks = upscaling.climbChecks + 1
  if upscaling.climbChecks >= climbCheckCount then
    upscaling.climbChecks = 0
    commandUpscalingLevel(upscaling.levelIndex + 1)
  end

  return true
end

local function dropUpscalingIfNeeded(timestamp, quietMedianMilliseconds, floorIndex, inQuest)
  local dropBarMilliseconds = settings.DynamicResolutionOutsideDropMilliseconds
  local dropCheckCount = UPSCALING_OUTSIDE_DROP_CHECKS
  if inQuest then
    dropBarMilliseconds = settings.SlowFrameMilliseconds
    dropCheckCount = UPSCALING_DROP_CHECKS
  end

  local nextLevel = UPSCALING_LEVELS[upscaling.levelIndex - 1]
  local isDroppingToUltraPerformance = inQuest and nextLevel == UPSCALING_LEVEL_BY_NAME.ultraPerformance
  if isDroppingToUltraPerformance then dropBarMilliseconds = UPSCALING_ULTRA_DROP_MILLISECONDS end

  if quietMedianMilliseconds > dropBarMilliseconds then
    upscaling.slowChecks = upscaling.slowChecks + 1
  else
    upscaling.slowChecks = math.max(0, upscaling.slowChecks - 1)
  end

  if upscaling.slowChecks < dropCheckCount then return end
  if upscaling.levelIndex <= floorIndex then return end
  if timestamp < upscaling.pauseUntil and upscaling.pauseLevel == upscaling.levelIndex then return end

  local beforeLevel = upscaling.levelIndex
  local didCommand = commandUpscalingLevel(beforeLevel - 1, settings.DynamicResolutionDropCooldownSeconds)
  if not didCommand then return end

  upscaling.dropStartedAt = timestamp
  upscaling.medianBeforeDrop = quietMedianMilliseconds
  upscaling.levelBeforeDrop = UPSCALING_LEVELS[beforeLevel]
end

local function recordUpscalingSample(timestamp)
  local frameMilliseconds = (timestamp - upscaling.lastFrame) * 1000
  upscaling.lastFrame = timestamp
  if frameMilliseconds <= 0 or frameMilliseconds >= UPSCALING_SAMPLE_LIMIT_MILLISECONDS then return false end

  local isTurning = (state.turnRadians or 0) > UPSCALING_TURN_VETO_RADIANS
  table.insert(upscaling.window, { milliseconds = frameMilliseconds, turn = isTurning })
  if #upscaling.window > UPSCALING_WINDOW_FRAMES then table.remove(upscaling.window, 1) end

  return true
end

local function updateDynamicResolution()
  if not settings.DynamicResolution then return end

  upscaling.interface = upscaling.interface or sdk.get_native_singleton("via.render.UpscalingInterface")
  if not upscaling.interface then return end

  local timestamp = now()
  if not recordUpscalingSample(timestamp) then return end

  if timestamp < upscaling.nextCheck then return end
  upscaling.nextCheck = timestamp + UPSCALING_CHECK_SECONDS

  local quietMedianMilliseconds = findQuietWindowMedian()
  if not quietMedianMilliseconds then return end

  local liveValue = readUpscalingLevel()
  local liveIndex = findUpscalingLevelIndex(liveValue)
  if not liveIndex then return end

  local inQuest = isPlayingQuest()
  local ceilingIndex = synchronizeUpscalingContext(inQuest, liveValue, liveIndex)
  if not ceilingIndex then return end

  local floorName = inQuest and settings.DynamicResolutionFloor or settings.DynamicResolutionOutsideFloor
  if not inQuest and floorName == "ultraPerformance" then floorName = "maxPerformance" end
  local floorIndex = findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME[floorName]) or ceilingIndex

  if upscaling.dropStartedAt then
    if timestamp - upscaling.dropStartedAt < UPSCALING_MEASUREMENT_SECONDS then return end

    finishDropMeasurement(timestamp, quietMedianMilliseconds)

    return
  end

  if timestamp < upscaling.nextChange then return end
  if climbUpscalingIfReady(timestamp, quietMedianMilliseconds, ceilingIndex, inQuest) then return end

  dropUpscalingIfNeeded(timestamp, quietMedianMilliseconds, floorIndex, inQuest)
end

re.on_frame(updateDynamicResolution)

re.on_frame(function()
  if not settings.ResolutionLog then return end

  local timestamp = now()
  local frameMilliseconds = (timestamp - resolutionLog.last) * 1000
  resolutionLog.last = timestamp

  local isUsableSample = frameMilliseconds > 0 and frameMilliseconds < 400
  local isTurning = (state.turnRadians or 0) > UPSCALING_TURN_VETO_RADIANS
  if isUsableSample and isTurning then resolutionLog.turnFrames = resolutionLog.turnFrames + 1 end

  if isUsableSample then
    table.insert(resolutionLog.samples, frameMilliseconds)
    resolutionLog.frames = resolutionLog.frames + 1
  end

  local level = readUpscalingLevel()
  if resolutionLog.windowLevel == nil then resolutionLog.windowLevel = level end
  if level ~= resolutionLog.windowLevel then resolutionLog.mixedLevel = true end

  local hasLevelChanged = level ~= resolutionLog.level
  if hasLevelChanged and resolutionLog.level ~= nil then resolutionLog.switches = resolutionLog.switches + 1 end
  if hasLevelChanged then resolutionLog.level = level end

  if timestamp < resolutionLog.nextWrite then return end

  resolutionLog.nextWrite = timestamp + RESOLUTION_LOG_SECONDS
  local samples = resolutionLog.samples
  local switches = resolutionLog.switches
  local frames = resolutionLog.frames
  local turnFrames = resolutionLog.turnFrames
  local windowLevel = resolutionLog.windowLevel
  local mixedLevel = resolutionLog.mixedLevel

  resolutionLog.samples = {}
  resolutionLog.switches = 0
  resolutionLog.frames = 0
  resolutionLog.turnFrames = 0
  resolutionLog.windowLevel = nil
  resolutionLog.mixedLevel = false

  if #samples < 10 then return end

  table.sort(samples)
  local count = #samples
  local missedFrames = 0
  for _, value in ipairs(samples) do
    if value > 33.333 then missedFrames = missedFrames + 1 end
  end

  logResolutionRow({
    kind = "window",
    time = os.date("%Y-%m-%dT%H:%M:%S"),
    quest = isPlayingQuest(),
    level = mixedLevel and "mixed" or windowLevel,
    median = string.format("%.2f", samples[math.floor(count * 0.5)]),
    p90 = string.format("%.2f", samples[math.floor(count * 0.9)]),
    missed30 = string.format("%.1f", missedFrames / count * 100),
    frames = frames,
    switches = switches,
    turnPercent = frames > 0 and string.format("%.1f", turnFrames / frames * 100) or "",
  })
end)

local foliageFlags = {
  "DrawShadowCast",
  "DrawFarCascadeShadowCast",
  "DrawSignedDistanceField",
  "DrawVoxelize",
  "DrawEnvmap",
}
local enabledFoliagePasses = {
  DrawShadowCast = true,
  DrawFarCascadeShadowCast = false,
  DrawSignedDistanceField = true,
  DrawVoxelize = false,
  DrawEnvmap = false,
}

local postFx = { ready = false }

local function applyPostFx()
  if not postFx.ready then return end

  postFx.tone:call("setVignetting", 2)
  postFx.tone:call("setTemporalAA", 5)
  postFx.tone:call("setTemporalAAAlgorithm", 1)
  postFx.tone:call("setTemporalJitterScale", 0)
  postFx.tone:call("set_Sharpness", 0.431)
  postFx.post:call("get_FilmGrain"):call("set_BlendRate", 0)
end

local function applyRendererProfile()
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
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowResolution", SHADOW_RESOLUTION)
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowFilter", 0)

  local foliageManager = sdk.get_native_singleton("via.landscape.FoliageManager")
  local foliageManagerType = sdk.find_type_definition("via.landscape.FoliageManager")
  sdk.call_native_func(foliageManager, foliageManagerType, "set_GlobalDensity", settings.ThinGrass and GRASS_DENSITY or STOCK_GRASS_DENSITY)

  local sampler = sdk.get_native_singleton("via.render.Sampler")
  local samplerType = sdk.find_type_definition("via.render.Sampler")
  sdk.call_native_func(sampler, samplerType, "set_Bias", 1.016)

  local giManager = sdk.get_native_singleton("via.render.GIPointCloudManager")
  local giManagerType = sdk.find_type_definition("via.render.GIPointCloudManager")
  sdk.call_native_func(giManager, giManagerType, "set_MinLod", 0)
  sdk.call_native_func(giManager, giManagerType, "set_LodBaseDistance", 8.0)

  local scene = currentScene()
  if not scene then return end

  local grounds = scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Ground"))
  for i = 0, grounds:get_size() - 1 do
    local ground = grounds:get_element(i)
    -- Spread clipmap bakes and virtual texture uploads so they cannot land in one frame.
    pcall(function() ground:call("set_MaxBakeClipmapTileCountPerFrame", 2) end)
    pcall(function() ground:call("set_UploadePhysicalPageCapacityPerFrame", 12) end)
  end

  local probes = scene:call("findComponents(System.Type)", sdk.typeof("via.render.DynamicProbeGI"))
  for i = 0, probes:get_size() - 1 do
    local probe = probes:get_element(i)
    probe:call("set_VoxelResolution", 0)
    probe:call("set_GIPRadianceVolumeStartLodNo", 5)
    probe:call("set_GIPRadianceVolumeStartDistanceEnable", true)
    probe:call("set_GIPRadianceVolumeStartDistance", 0.0)
    probe:call("set_TransparentProbeRayNum", 0)
    probe:call("set_VolumeNum", 7)
    pcall(function() probe:call("set_SceneRadianceCacheUpdateSecond", 2.0) end)
    pcall(function() probe:call("set_TemporalAccumulationMaxFrame", 16) end)
  end
end

local function initPostFx()
  local ok, result = pcall(function()
    local cameraManager = sdk.get_managed_singleton("app.CameraManager")
    local camera = cameraManager and cameraManager:call("get_PrimaryCamera")
    local gameObject = camera and camera:call("get_GameObject")
    if not gameObject then return false end

    postFx.tone = gameObject:call("getComponent(System.Type)", sdk.typeof("via.render.ToneMapping"))
    postFx.post = gameObject:call("getComponent(System.Type)", sdk.typeof("via.render.LDRPostProcess"))

    local graphicsManager = sdk.get_managed_singleton("app.GraphicsManager")
    postFx.display = graphicsManager and graphicsManager:call("get_DisplaySettings")
    if not (postFx.tone and postFx.post and postFx.display) then return false end

    applyRendererProfile()

    return true
  end)

  postFx.ready = ok and result == true
  if postFx.ready then applyPostFx() end

  return postFx.ready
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
  local fogs = scene:call("findComponents(System.Type)", sdk.typeof("via.render.Fog"))
  if not fogs or fogs:get_size() == 0 then return end

  state.fog = fogs:get_element(0)
  state.fogStart = state.fog:call("get_StartDistance")
  state.fogDensity = state.fog:call("get_Density")
  state.fog:call("set_StartDistance", FOG_START_DISTANCE)
  state.fog:call("set_Density", FOG_DENSITY)
end

local optionMethods = {}
for _, method in ipairs(sdk.find_type_definition("app.OptionUtil"):get_methods()) do
  optionMethods[method:get_name() .. method:get_num_params()] = method
end

-- The profile save restores the menu's cloud quality at load, so config.ini alone cannot keep it.
local function applySimplifiedClouds()
  if optionMethods.getOptionValue1:call(nil, SKY_CLOUD_QUALITY_OPTION) == SKY_CLOUD_QUALITY_SIMPLIFIED then return end

  optionMethods.setOptionValue2:call(nil, SKY_CLOUD_QUALITY_OPTION, SKY_CLOUD_QUALITY_SIMPLIFIED)
  optionMethods.applyOptionValue2:call(nil, SKY_CLOUD_QUALITY_OPTION, SKY_CLOUD_QUALITY_SIMPLIFIED)
end

local function scanClouds(scene)
  local clouds = scene:call("findComponents(System.Type)", sdk.typeof("via.render.Cloudscape2"))
  if not clouds or clouds:get_size() == 0 then return end

  applySimplifiedClouds()
  state.cloud = clouds:get_element(0)
  state.cloudSteps = state.cloud:call("get_CloudRaymarchNum")
  state.cloudTurning = false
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
  local foliage = scene:call("findComponents(System.Type)", sdk.typeof("via.landscape.Foliage"))
  if not foliage then return end

  for i = 0, foliage:get_size() - 1 do
    local component = foliage:get_element(i)
    local gameObject = component:call("get_GameObject")
    local name = gameObject:call("get_Name")

    local entry = {
      component = component,
      original = {},
      draw = component:call("get_DrawDefault"),
      grassHidden = false,
    }

    for _, flag in ipairs(foliageFlags) do
      entry.original[flag] = component:call("get_" .. flag)
      component:call("set_" .. flag, enabledFoliagePasses[flag] and entry.original[flag] or false)
    end

    state.foliage[#state.foliage + 1] = entry
    local isAreaGrass = name:match("^st101_a08_.*Grass") or name:match("^st101_a08_Inaho")
    local isGrass = name:find("Grass") or name:find("Inaho")
    if settings.ThinGrass and isGrass or isAreaGrass then
      state.grass[#state.grass + 1] = entry
      -- The density only thins foliage that allows it. Thinned grass still casts its full shadow, so that goes too.
      if settings.ThinGrass then
        component:call("set_AllowDensityCulling", true)
        component:call("set_DrawShadowCast", false)
      end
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

  for _, name in ipairs(culledNames) do file:write(name, "\n") end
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
  for _, mesh in ipairs(state.culledMeshes or {}) do
    pcall(function() mesh.component:call("set_DrawDefault", mesh.draw) end)
  end
  state.culledMeshes = {}
end

local function scanMeshes(scene)
  if settings.CullAmount <= 0 or not settings.CullEnabled or not DensityCulling then return end

  local meshes = scene:call("findComponents(System.Type)", sdk.typeof("via.render.Mesh"))
  if not meshes then return end

  local entries = {}
  for i = 0, meshes:get_size() - 1 do
    local component = meshes:get_element(i)
    local gameObject = component:call("get_GameObject")
    local name = gameObject and gameObject:call("get_Name") or ""
    local isGrass = name:find("Grass") ~= nil or name:find("Inaho") ~= nil
    local eligible = isCullEligible(name) and not isGrass

    if eligible and not isPlayer(gameObject) and not isCullExempt(name) then
      local position = gameObject:call("get_Transform"):call("get_Position")
      if not isNearOrigin(position) then
        entries[#entries + 1] = {
          component = component,
          name = name,
          family = DensityCulling.familyOf(name),
          x = position.x,
          y = position.y,
          z = position.z,
        }
      end
    end
  end

  for _, entry in ipairs(DensityCulling.plan(entries, settings.CullAmount)) do
    local draw = entry.component:call("get_DrawDefault")
    entry.component:call("set_DrawDefault", false)
    state.culledMeshes[#state.culledMeshes + 1] = { component = entry.component, draw = draw }
    noteCulledName(entry.name, entry, entry.component)
  end
end

local function refreshMeshCulling()
  restoreCulledMeshes()
  culledNames = {}

  local scene = currentScene()
  if scene then scanMeshes(scene) end

  writeCulledNames()
end

local function finishScan()
  state.needsScan = false
  state.grassDirty = true
  state.grassIndex = 1
  state.lastCamera, state.nextFog = nil, now() + 5
  writeCulledNames()
end

local function scanScene()
  state.cloud, state.cloudSteps, state.fog = nil, nil, nil
  state.foliage, state.grass, state.culledMeshes = {}, {}, {}
  culledNames = {}

  local scene = currentScene()
  if scene then
    scanFog(scene)
    scanClouds(scene)
    scanFoliage(scene)
    scanMeshes(scene)
  end

  finishScan()
end

local function distanceSquared(entry, point)
  local dx, dy, dz = entry.x - point.x, entry.y - point.y, entry.z - point.z
  return dx * dx + dy * dy + dz * dz
end

local function isHidden(entry, point, radius, margin, field)
  local distance = distanceSquared(entry, point)
  return entry[field] and distance > (radius - margin)^2 or distance > radius^2
end

local function updateGrass(cameraPosition)
  if not state.grassDirty then return end

  local last = math.min(state.grassIndex + 95, #state.grass)
  for index = state.grassIndex, last do
    local patch = state.grass[index]
    readFoliagePosition(patch)
    local hidden = isHidden(patch, cameraPosition, GRASS_CELL_DISTANCE, 10, "grassHidden")
    if hidden ~= patch.grassHidden then
      patch.grassHidden = hidden
      patch.component:call("set_DrawDefault", patch.draw and not hidden)
    end
  end

  state.grassDirty = last ~= #state.grass
  state.grassIndex = last + 1
end

local function restoreScene()
  if state.cloud then state.cloud:call("set_CloudRaymarchNum", state.cloudSteps) end
  if state.fog then
    state.fog:call("set_StartDistance", state.fogStart)
    state.fog:call("set_Density", state.fogDensity)
  end

  for _, foliage in ipairs(state.foliage or {}) do
    for flag, original in pairs(foliage.original) do
      foliage.component:call("set_" .. flag, original)
    end
    foliage.component:call("set_DrawDefault", foliage.draw)
    foliage.component:call("set_AllowDensityCulling", false)
  end

  restoreCulledMeshes()

  state.cloudTurning = false
end

local function refreshRendererProfile(seconds)
  if seconds - state.lastRenderer < 10 then return end

  applyRendererProfile()
  state.lastRenderer = seconds
end

local function cameraTurnRadians(rotation)
  local previous = state.rotation
  state.rotation = rotation
  if not previous then return 0 end

  local dot = math.abs(rotation.x * previous.x + rotation.y * previous.y
    + rotation.z * previous.z + rotation.w * previous.w)

  return 2 * math.acos(math.min(1, dot))
end

local function updateCloudSteps(turning)
  if not state.cloud or turning == state.cloudTurning then return end

  state.cloud:call("set_CloudRaymarchNum", turning and CLOUD_STEPS_WHILE_TURNING or state.cloudSteps)
  state.cloudTurning = turning
end

local function allChunksUpdated()
  return state.grassIndex > #state.grass
end

local function markCameraMoved(position)
  local previous = state.lastCamera
  local moved = not previous or (position.x - previous.x)^2 + (position.y - previous.y)^2
    + (position.z - previous.z)^2 > 4
  if not moved then return end
  -- A pass takes many frames. Restarting it on every moved frame would never reach the end of the lists.
  if previous and not allChunksUpdated() then return end

  state.grassDirty = true
  state.grassIndex = 1
  state.lastCamera = { x = position.x, y = position.y, z = position.z }
end

local function refreshFog(seconds)
  if not state.fog or seconds < state.nextFog then return end

  state.fog:call("set_StartDistance", FOG_START_DISTANCE)
  state.fog:call("set_Density", FOG_DENSITY)
  applySimplifiedClouds()
  state.nextFog = seconds + 5
end

re.on_application_entry("WaitForVblank", function()
  local seconds = now()

  if state.needsScan then scanScene() end
  if not postFx.ready then initPostFx() end
  refreshRendererProfile(seconds)
  if postFx.ready then postFx.tone:call("setVignetting", 2) end

  local camera = sdk.get_primary_camera()
  if not camera then return end

  local transform = camera:call("get_GameObject"):call("get_Transform")
  local rotation, position = transform:call("get_Rotation"), transform:call("get_Position")
  local turnRadians = cameraTurnRadians(rotation)
  state.turnRadians = turnRadians
  if turnRadians > TURN_RADIANS then state.lastMove = seconds end

  local turning = seconds - state.lastMove < RESTORE_DELAY
  updateCloudSteps(turning)
  markCameraMoved(position)
  updateGrass(position)

  refreshFog(seconds)
end)

-- Time-of-day lights only. Monster and effect lights are not touched.
local timeOfDayPatterns = { "^[Mm]orning", "^[Dd]ay_", "^[Ee]vening", "^[Nn]ight" }
local timeOfDayLights, lightsDisabled, shadowsDisabled = {}, {}, {}
local lightFrame = 0

local function isTimeOfDayLight(name)
  for _, pattern in ipairs(timeOfDayPatterns) do
    if name:find(pattern) then return true end
  end

  return false
end

local function restoreLights()
  for light in pairs(lightsDisabled) do pcall(light.call, light, "set_Enabled", true) end
  for light in pairs(shadowsDisabled) do pcall(light.call, light, "set_ShadowEnable", true) end
  lightsDisabled, shadowsDisabled, timeOfDayLights = {}, {}, {}
end

local function scanLights()
  restoreLights()

  local scene = currentScene()
  if not scene then return end

  for _, typeName in ipairs({ "via.render.SpotLight", "via.render.PointLight" }) do
    local lights = scene:call("findComponents(System.Type)", sdk.typeof(typeName))
    for i = 0, lights:get_size() - 1 do
      local component = lights:get_element(i)
      local gameObject = component:call("get_GameObject")
      local name = gameObject and gameObject:call("get_Name") or ""
      if isTimeOfDayLight(name) then
        timeOfDayLights[#timeOfDayLights + 1] = {
          component = component,
          isFill = name:find("_Fill") ~= nil,
        }
      end
    end
  end
end

local function trimLights()
  for _, light in ipairs(timeOfDayLights) do
    local component = light.component
    local ok, intensity = pcall(component.call, component, "get_Intensity")
    if ok and intensity == 0 and not lightsDisabled[component] and component:call("get_Enabled") then
      component:call("set_Enabled", false)
      lightsDisabled[component] = true
    end
    if light.isFill and not shadowsDisabled[component] and component:call("get_ShadowEnable") then
      component:call("set_ShadowEnable", false)
      shadowsDisabled[component] = true
    end
  end
end

re.on_frame(function()
  lightFrame = lightFrame + 1
  if lightFrame % 600 == 1 then
    pcall(scanLights)
  elseif lightFrame % 600 == 60 then
    trimLights()
  end
end)

-- Small monsters, wildlife and distant non-quest bosses share one enemy-update hook.
local enemyManager, missionManager, player
local playerX, playerY, playerZ
local enemyFrameCount, lastStageType = 0, nil
local decidedEnemies, enemyInfo = {}, {}
local smallMonsterAccumulator, wildlifeAccumulator = 0, 0

local function keepSmallMonster(percent)
  smallMonsterAccumulator = smallMonsterAccumulator + percent
  if smallMonsterAccumulator >= 100 then
    smallMonsterAccumulator = smallMonsterAccumulator - 100

    return true
  end

  return false
end

local function keepWildlife(percent)
  wildlifeAccumulator = wildlifeAccumulator + percent
  if wildlifeAccumulator >= 100 then
    wildlifeAccumulator = wildlifeAccumulator - 100

    return true
  end

  return false
end

local function scanPlayer()
  enemyFrameCount = enemyFrameCount + 1
  if enemyFrameCount % 300 ~= 1 then return end

  enemyInfo, player = {}, nil
  local ok, gameObject = pcall(function()
    return currentScene():call("findGameObject(System.String)", "MasterPlayer")
  end)
  player = ok and gameObject or nil

  enemyManager = enemyManager or sdk.get_managed_singleton("app.EnemyManager")
  missionManager = missionManager or sdk.get_managed_singleton("app.MissionManager")
end

local function updatePlayerPosition()
  if not player then return end

  local ok, position = pcall(function()
    return player:call("get_Transform"):call("get_Position")
  end)
  if ok and position then
    playerX, playerY, playerZ = position.x, position.y, position.z
  else
    player = nil
  end
end

re.on_frame(function()
  scanPlayer()
  updatePlayerPosition()
end)

local function enemyContextFrom(args)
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

local function resetEnemyDecisions(stageType)
  decidedEnemies, enemyInfo = {}, {}
  smallMonsterAccumulator, wildlifeAccumulator = 0, 0
  lastStageType = stageType
end

local function thinSmallMonster(enemy, context)
  local isSmallMonster = enemy:get_IsZako()
  local isWildlife = enemy:get_IsAnimal()
  if not isSmallMonster and not isWildlife then return end
  if isQuestTarget(enemy) then return end

  local identifier = enemy:get_EmID()
  local remove = false
  if isSmallMonster and identifier ~= 38 then
    remove = not keepSmallMonster(settings.KeepPercent)
  end
  if isWildlife and not (identifier and identifier >= 57 and identifier <= 77) then
    remove = not keepWildlife(settings.AnimalKeepPercent)
  end
  if remove then enemyManager:requestRemove(context, 0, true) end
end

local function trackBoss(enemy, character, address)
  local info = enemyInfo[address]
  if info then return info end

  info = { isBoss = false, checkedAt = -1000 }
  enemyInfo[address] = info
  if enemy:get_IsBoss() and not isQuestTarget(enemy) then
    info.isBoss = true
    info.character = character
  end

  return info
end

local stageCheckedAt = -1

local function updateBossDistance(info)
  if enemyFrameCount - info.checkedAt < 30 then return end

  local ok, position = pcall(function()
    return info.character:call("get_GameObject"):call("get_Transform"):call("get_Position")
  end)
  local distance = (position and (position.x - playerX)^2 + (position.y - playerY)^2
    + (position.z - playerZ)^2) or 0
  info.isFar = ok and distance > FAR_DISTANCE^2
  info.checkedAt = enemyFrameCount
end

sdk.hook(sdk.find_type_definition("app.EnemyCharacter"):get_method("update()"), function(args)
  if not playerX or not enemyManager or not missionManager then return end

  if stageCheckedAt ~= enemyFrameCount then
    stageCheckedAt = enemyFrameCount
    local stageType = missionManager:getActiveStageType()
    if stageType ~= lastStageType then resetEnemyDecisions(stageType) end
  end

  -- Most calls are for enemies already known not to be a boss. They leave before any game call.
  local address = sdk.to_int64(args[2])
  local known = enemyInfo[address]
  if known and not known.isBoss then return end

  local character, context, enemy = enemyContextFrom(args)
  if not enemy then return end

  if not decidedEnemies[address] then
    decidedEnemies[address] = true
    thinSmallMonster(enemy, context)
  end

  local boss = trackBoss(enemy, character, address)
  if not boss.isBoss then return end

  updateBossDistance(boss)
  if boss.isFar and (enemyFrameCount + address // 16) % FAR_UPDATE_EVERY ~= 0 then

    return sdk.PreHookResult.SKIP_ORIGINAL
  end
end, function(retval) return retval end)

local function thinEffects(effectContainer)
  if not effectContainer then return end

  local ok, players = pcall(function() return effectContainer:call("getAllPlayers") end)
  if not ok or not players then return end

  local found, items = pcall(function() return players:get_field("_items") end)
  if not found or not items then return end

  for i = 0, #items - 1 do
    pcall(function()
      local quality = items[i]:call("get_QualitySettings")
      if quality then
        quality:call("set_SpawnVolumeRatio", quality:call("get_SpawnVolumeRatio") * EFFECT_DENSITY)
      end
    end)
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
  pcall(restoreScene)
  pcall(restoreLights)
  pcall(restoreUpscalingLevel)
end)

local cameraManagerType = sdk.find_type_definition("app.CameraManager")
local onSceneLoad = cameraManagerType and cameraManagerType:get_method("onSceneLoadFadeIn")
if onSceneLoad then
  pcall(sdk.hook, onSceneLoad, function()
    state.needsScan = true
    postFx.ready = false
  end)
end

local OVERLAY_FONT_FAMILY = "Noto Sans Medium"
local OVERLAY_FONT_SIZE = 14
local OVERLAY_TEXT_COLOR = 0xF2FFFFFF
local OVERLAY_SHADOW_COLOR = 0xB3000000
local OVERLAY_RIGHT_EDGE = 1240
local OVERLAY_TOP_Y = 738
local OVERLAY_CHARACTER_WIDTH = 0.55
local OUTPUT_ASPECT = 9 / 16
-- The game's HUD text carries a dark outline, which a single offset copy does not read as.
local OVERLAY_SHADOW_OFFSETS = {
  { -1, -1 }, { 0, -1 }, { 1, -1 },
  { -1, 0 },             { 1, 0 },
  { -1, 1 },  { 0, 1 },  { 1, 1 },
}

local overlay = {
  font = nil,
  renderer = sdk.get_native_singleton("via.render.Renderer"),
  rendererType = sdk.find_type_definition("via.render.Renderer"),
}

local function readOutputWidth()
  if not overlay.renderer then return nil end

  local ok, resolution = pcall(sdk.call_native_func, overlay.renderer, overlay.rendererType, "get_NormalWindowResolution")
  if not ok or not resolution then return nil end

  return resolution.x
end

local function drawRenderResolution()
  if not settings.ShowRenderResolution then return end

  local level = readUpscalingLevel()
  local scale = level and UPSCALING_SCALE_BY_LEVEL[level]
  local label = level and UPSCALING_LABEL_BY_LEVEL[level]
  local outputWidth = readOutputWidth()
  if not scale or not label or not outputWidth then return end

  local renderWidth = math.floor(outputWidth * scale + 0.5)
  local renderHeight = math.floor(outputWidth * OUTPUT_ASPECT * scale + 0.5)
  local text = string.format("%s  %d×%d  %d%%", label, renderWidth, renderHeight, math.floor(scale * 100 + 0.5))

  if not overlay.font then
    local ok, font = pcall(d2d.Font.new, OVERLAY_FONT_FAMILY, OVERLAY_FONT_SIZE, false, false)
    if not ok then return end

    overlay.font = font
  end

  local okMeasure, textWidth = pcall(function() return overlay.font:measure(text) end)
  if not okMeasure or not textWidth then
    textWidth = (utf8.len(text) or #text) * OVERLAY_FONT_SIZE * OVERLAY_CHARACTER_WIDTH
  end

  local x = math.floor(OVERLAY_RIGHT_EDGE - textWidth)

  for _, offset in ipairs(OVERLAY_SHADOW_OFFSETS) do
    d2d.text(overlay.font, text, x + offset[1], OVERLAY_TOP_Y + offset[2], OVERLAY_SHADOW_COLOR)
  end

  d2d.text(overlay.font, text, x, OVERLAY_TOP_Y, OVERLAY_TEXT_COLOR)
end

if d2d and d2d.register then
  d2d.register(function() end, drawRenderResolution)
end

re.on_draw_ui(function()
  if not imgui.tree_node("Steam Deck Performance") then return end

  local changed
  changed, settings.KeepPercent = imgui.slider_int("Small monsters kept (%)", settings.KeepPercent, 0, 100)
  if changed then
    decidedEnemies, smallMonsterAccumulator = {}, 0
    saveSettings()
  end

  changed, settings.AnimalKeepPercent = imgui.slider_int("Wildlife kept (%)", settings.AnimalKeepPercent, 0, 100)
  if changed then
    decidedEnemies, wildlifeAccumulator = {}, 0
    saveSettings()
  end

  changed, settings.ThinGrass = imgui.checkbox("Thin grass", settings.ThinGrass)
  if changed then
    restoreScene()
    state.needsScan, state.lastRenderer = true, 0
    saveSettings()
  end

  local cullLabel = string.format("Cull repeated props (%d hidden)", #state.culledMeshes)
  changed, settings.CullEnabled = imgui.checkbox(cullLabel, settings.CullEnabled)
  if changed then
    refreshMeshCulling()
    saveSettings()
  end

  changed, settings.DynamicResolution = imgui.checkbox("Dynamic resolution", settings.DynamicResolution)
  if changed and not settings.DynamicResolution then restoreUpscalingLevel() end
  if changed then saveSettings() end

  changed, settings.ShowRenderResolution = imgui.checkbox("Show render resolution", settings.ShowRenderResolution)
  if changed then saveSettings() end

  local frameGenerationProvider = settings.FrameGenerationProvider or "mako"
  if frameGenerationProvider == "mako" and makoConfigPath and MakoFrameGeneration then
    local wasFrameGenerationEnabled = settings.FrameGenerationEnabled
    changed, settings.FrameGenerationEnabled = imgui.checkbox("Frame generation (MAKO)", wasFrameGenerationEnabled)
    if changed then applyMakoFrameGeneration(settings.FrameGenerationEnabled, wasFrameGenerationEnabled) end
  elseif frameGenerationProvider == "lsfg" then
    imgui.text("Frame generation: LSFG-VK")
  else
    imgui.text("Frame generation: off")
  end

  if makoFrameGenerationError then imgui.text(makoFrameGenerationError) end

  imgui.tree_pop()
end)
