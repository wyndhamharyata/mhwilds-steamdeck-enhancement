-- Dynamic resolution with hunt-aware floors and the opportunistic Ultra climb test.
local deck
local settings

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
  lastFrameSeconds = 0,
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
  probeGainMilliseconds = 2.0,
  probeDelaySeconds = 15,
  probeBarMilliseconds = 38.0,
  probeCooldownSeconds = 30,
  ultraProbeEligibleAtSeconds = 0,
  probeStartedAtSeconds = nil,
  probeMedianBeforeMilliseconds = nil,
  probeCooldownUntilSeconds = 0,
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


local resolutionLog = {
  lastFrameSeconds = 0,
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
  upscaling.nextChangeSeconds = deck.readTimestampSeconds() + cooldownSeconds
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

  local isAtUltraPerformance = UPSCALING_LEVELS[upscaling.levelIndex] == UPSCALING_LEVEL_BY_NAME.ultraPerformance
  if isAtUltraPerformance then
    upscaling.ultraProbeEligibleAtSeconds = timestampSeconds + upscaling.probeDelaySeconds
  end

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

upscaling.finishUltraProbeClimb = function(timestampSeconds, quietMedianMilliseconds)
  local probeCostMilliseconds = quietMedianMilliseconds - upscaling.probeMedianBeforeMilliseconds
  local isProbeKept = probeCostMilliseconds < upscaling.probeGainMilliseconds
  local currentLevel = readUpscalingLevel()

  logResolutionRow({
    kind = "probe",
    time = os.date("%Y-%m-%dT%H:%M:%S"),
    quest = isPlayingQuest(),
    fromLevel = UPSCALING_LEVEL_BY_NAME.ultraPerformance,
    toLevel = currentLevel,
    level = currentLevel,
    medianBefore = string.format("%.2f", upscaling.probeMedianBeforeMilliseconds),
    medianAfter = string.format("%.2f", quietMedianMilliseconds),
    gain = string.format("%.2f", -probeCostMilliseconds),
    extra = string.format("probeCost=%.2f kept=%s", probeCostMilliseconds, tostring(isProbeKept)),
  })

  upscaling.probeStartedAtSeconds = nil
  upscaling.probeMedianBeforeMilliseconds = nil
  upscaling.probeCooldownUntilSeconds = timestampSeconds + upscaling.probeCooldownSeconds
  local ultraPerformanceIndex = findUpscalingLevelIndex(UPSCALING_LEVEL_BY_NAME.ultraPerformance)
  upscaling.climbCostMilliseconds[ultraPerformanceIndex] = math.min(math.max(probeCostMilliseconds, 0), UPSCALING_MAXIMUM_CLIMB_COST_MILLISECONDS)

  if isProbeKept then
    upscaling.pauseUntilSeconds = timestampSeconds + UPSCALING_REVERT_PAUSE_SECONDS
    upscaling.pauseLevel = upscaling.levelIndex

    return
  end

  upscaling.ultraProbeEligibleAtSeconds = timestampSeconds + upscaling.probeDelaySeconds
  commandUpscalingLevel(upscaling.levelIndex - 1, settings.DynamicResolutionDropCooldownSeconds)
end

upscaling.finishUltraProbeClimbIfReady = function(timestampSeconds, quietMedianMilliseconds)
  if not upscaling.probeStartedAtSeconds then return false end

  local hasMeasuredLongEnough = timestampSeconds - upscaling.probeStartedAtSeconds >= UPSCALING_MEASUREMENT_SECONDS
  if not hasMeasuredLongEnough then return true end

  upscaling.finishUltraProbeClimb(timestampSeconds, quietMedianMilliseconds)

  return true
end

upscaling.startUltraProbeIfOpportune = function(timestampSeconds, quietMedianMilliseconds, ceilingIndex, isInQuest)
  local isAtUltraPerformance = UPSCALING_LEVELS[upscaling.levelIndex] == UPSCALING_LEVEL_BY_NAME.ultraPerformance
  local isCalm = timestampSeconds - deck.camera.lastMoveSeconds > UPSCALING_CALM_SECONDS
  local isOpportune = quietMedianMilliseconds < upscaling.probeBarMilliseconds
  local shouldProbe = isInQuest and isAtUltraPerformance and isCalm and isOpportune
    and timestampSeconds >= upscaling.ultraProbeEligibleAtSeconds
    and timestampSeconds >= upscaling.probeCooldownUntilSeconds
    and upscaling.levelIndex < ceilingIndex
  if not shouldProbe then return false end

  upscaling.probeMedianBeforeMilliseconds = quietMedianMilliseconds
  local isProbeCommanded = commandUpscalingLevel(upscaling.levelIndex + 1, settings.DynamicResolutionClimbCooldownSeconds)
  if not isProbeCommanded then
    upscaling.probeMedianBeforeMilliseconds = nil

    return false
  end

  upscaling.probeStartedAtSeconds = timestampSeconds

  return true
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
    upscaling.ultraProbeEligibleAtSeconds = 0
    upscaling.probeStartedAtSeconds = nil
    upscaling.probeMedianBeforeMilliseconds = nil
    upscaling.probeCooldownUntilSeconds = 0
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
    upscaling.probeStartedAtSeconds = nil
    upscaling.probeMedianBeforeMilliseconds = nil
    resetUpscalingWindow()

    return nil
  end

  return ceilingIndex
end

local function climbUpscalingIfReady(timestampSeconds, quietMedianMilliseconds, ceilingIndex, isInQuest)
  local climbCostMilliseconds = upscaling.climbCostMilliseconds[upscaling.levelIndex]
    or UPSCALING_DEFAULT_CLIMB_COST_MILLISECONDS
  local isCalm = timestampSeconds - deck.camera.lastMoveSeconds > UPSCALING_CALM_SECONDS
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

  local isTurning = (deck.camera.turnRadians or 0) > UPSCALING_TURN_VETO_RADIANS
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
  if not deck then return end
  if not settings.DynamicResolution then return end

  upscaling.interface = upscaling.interface or sdk.get_native_singleton("via.render.UpscalingInterface")
  if not upscaling.interface then return end

  local timestampSeconds = deck.readTimestampSeconds()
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
  if upscaling.finishUltraProbeClimbIfReady(timestampSeconds, quietMedianMilliseconds) then return end

  if timestampSeconds < upscaling.nextChangeSeconds then return end
  if upscaling.startUltraProbeIfOpportune(timestampSeconds, quietMedianMilliseconds, ceilingIndex, isInQuest) then return end
  if climbUpscalingIfReady(timestampSeconds, quietMedianMilliseconds, ceilingIndex, isInQuest) then return end

  dropUpscalingIfNeeded(timestampSeconds, quietMedianMilliseconds, floorIndex, isInQuest)
end

re.on_frame(updateDynamicResolution)

local function recordResolutionSample(timestampSeconds)
  local frameMilliseconds = (timestampSeconds - resolutionLog.lastFrameSeconds) * 1000
  resolutionLog.lastFrameSeconds = timestampSeconds

  local isUsableSample = frameMilliseconds > 0 and frameMilliseconds < 400
  local isTurning = (deck.camera.turnRadians or 0) > UPSCALING_TURN_VETO_RADIANS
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
  if not deck then return end

  if not settings.ResolutionLog then return end

  local timestampSeconds = deck.readTimestampSeconds()
  recordResolutionSample(timestampSeconds)
  writeResolutionWindow(timestampSeconds)
end)


local function drawResolutionSettings()
  local hasChanged
  hasChanged, settings.DynamicResolution = imgui.checkbox("Dynamic resolution", settings.DynamicResolution)
  local shouldRestoreUpscaling = hasChanged and not settings.DynamicResolution
  if shouldRestoreUpscaling then restoreUpscalingLevel() end
  if hasChanged then saveSettings() end

  hasChanged, settings.ShowRenderResolution = imgui.checkbox("Show render resolution", settings.ShowRenderResolution)
  if hasChanged then saveSettings() end
end


local Resolution = {}

function Resolution.init(context)
  deck = context
  settings = context.settings
  upscaling.lastFrameSeconds = deck.readTimestampSeconds()
  resolutionLog.lastFrameSeconds = upscaling.lastFrameSeconds
  prepareResolutionLog()
end

Resolution.readLevel = readUpscalingLevel
Resolution.scaleByLevel = UPSCALING_RENDER_SCALE_BY_LEVEL
Resolution.labelByLevel = UPSCALING_LABEL_BY_LEVEL
Resolution.restore = restoreUpscalingLevel
Resolution.drawSettings = drawResolutionSettings

return Resolution
