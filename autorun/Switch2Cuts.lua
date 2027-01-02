-- Switch 2 style runtime cuts: fur physics, fur shell density, ground tessellation and wetness.
local LOG_PATH = "Switch2Cuts.txt"
local LOG_MAX_BYTES = 4 * 1024 * 1024
local FALLBACK_SCAN_INTERVAL_FRAMES = 90
local SHELL_COUNT_CAP = 0.25
local MAX_LOGGED_COMPONENTS = 4

local GROUND_BOOLEAN_TARGETS = {
  { "EnableTessellation", false },
}
local GROUND_FLOAT_TARGETS = {
  { "MaxDisplacementLength", 0.0 },
  { "Wetness", 0.0 },
  { "RainWeight", 0.0 },
  { "RainPuddleRate", 0.0 },
  { "RainPuddleRateMax", 0.0 },
  { "WindRippleIntensity", 0.0 },
}
local FUR_FLOAT_TARGETS = {
  { "GravityForce", 0.0 },
  { "DirectWindForce", 0.0 },
}

local frame = 0
local loggedGroundCount = 0
local loggedFurCount = 0
local loggedMissingTargets = {}
local loggedWriteFailures = {}
local lastGroundCount = -1
local lastFurCount = -1
local isApplyingFurValue = false
local isScanPending = true

local function logLine(text)
  local file = io.open(LOG_PATH, "a")
  if not file then return end

  if file.seek then
    local isSizeRead, size = pcall(function() return file:seek("end") end)
    if isSizeRead and type(size) == "number" and size > LOG_MAX_BYTES then
      file:close()
      file = io.open(LOG_PATH, "w")
      if not file then return end

      file:write(os.date("%H:%M:%S ") .. "LOG_ROTATED\n")
    end
  end

  file:write(os.date("%H:%M:%S ") .. text .. "\n")
  file:close()
end

local function logOnce(seen, kind, name)
  if seen[name] then return end

  seen[name] = true
  logLine(kind .. " " .. name)
end

local function readTarget(object, name)
  local isRead, value = pcall(function() return object:call("get_" .. name) end)
  if isRead then return value end

  return nil
end

local function valuesMatch(current, target)
  if type(current) == "number" and type(target) == "number" then
    return math.abs(current - target) <= 0.00001
  end

  return current == target
end

local function writeTarget(object, name, value)
  pcall(function() object:call("set_" .. name, value) end)
  if valuesMatch(readTarget(object, name), value) then return true end

  pcall(function() object:set_field(name, value) end)
  if valuesMatch(readTarget(object, name), value) then return true end

  logOnce(loggedWriteFailures, "WRITE_FAILED", name)

  return false
end

local function applyTargets(object, booleanTargets, floatTargets)
  local changed = {}

  for _, entry in ipairs(booleanTargets) do
    local name, target = entry[1], entry[2]
    local current = readTarget(object, name)
    if current == nil then
      logOnce(loggedMissingTargets, "MISSING_TARGET", name)
    elseif current ~= target and writeTarget(object, name, target) then
      changed[#changed + 1] = name .. ":" .. tostring(current) .. "->" .. tostring(target)
    end
  end

  for _, entry in ipairs(floatTargets) do
    local name, target = entry[1], entry[2]
    local current = readTarget(object, name)
    if type(current) ~= "number" then
      logOnce(loggedMissingTargets, "MISSING_TARGET", name)
    elseif current ~= target and writeTarget(object, name, target) then
      changed[#changed + 1] = name .. ":" .. tostring(current) .. "->" .. tostring(target)
    end
  end

  return changed
end

local function applyGround(ground)
  local changed = applyTargets(ground, GROUND_BOOLEAN_TARGETS, GROUND_FLOAT_TARGETS)
  if #changed > 0 and loggedGroundCount < MAX_LOGGED_COMPONENTS then
    loggedGroundCount = loggedGroundCount + 1
    logLine("GROUND " .. table.concat(changed, " "))
  end

  return #changed > 0
end

local function applyFur(fur)
  local changed = applyTargets(fur, {}, FUR_FLOAT_TARGETS)

  local shellScale = readTarget(fur, "ShellCountScale")
  if type(shellScale) ~= "number" then
    logOnce(loggedMissingTargets, "MISSING_TARGET", "ShellCountScale")
  elseif shellScale > SHELL_COUNT_CAP and writeTarget(fur, "ShellCountScale", SHELL_COUNT_CAP) then
    changed[#changed + 1] = "ShellCountScale:" .. tostring(shellScale) .. "->" .. tostring(SHELL_COUNT_CAP)
  end

  if #changed > 0 and loggedFurCount < MAX_LOGGED_COMPONENTS then
    loggedFurCount = loggedFurCount + 1
    logLine("FUR " .. table.concat(changed, " "))
  end

  return #changed > 0
end

local function readCurrentScene()
  local sceneManager = sdk.get_native_singleton("via.SceneManager")
  local sceneManagerType = sdk.find_type_definition("via.SceneManager")
  if not sceneManager or not sceneManagerType then return nil end

  local isRead, scene = pcall(function()
    return sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
  end)
  if isRead then return scene end

  return nil
end

local function findSceneComponents(scene, typeName)
  if not scene then return nil, 0 end

  local isTypeResolved, typeValue = pcall(function() return sdk.typeof(typeName) end)
  if not isTypeResolved or not typeValue then return nil, 0 end

  local isFound, components = pcall(function()
    return scene:call("findComponents(System.Type)", typeValue)
  end)
  if not isFound or not components then return nil, 0 end

  local isCountReadable, componentCount = pcall(function() return components:get_size() end)
  if not isCountReadable or type(componentCount) ~= "number" then return nil, 0 end

  return components, componentCount
end

local function applyComponentList(scene, typeName, applyToComponent)
  local components, componentCount = findSceneComponents(scene, typeName)
  local changedCount = 0

  for index = 0, componentCount - 1 do
    local isReadable, component = pcall(function() return components:get_element(index) end)
    if isReadable and component and applyToComponent(component) then
      changedCount = changedCount + 1
    end
  end

  return componentCount, changedCount
end

local function installFurValueHook(setterName, getterName, targetValue, isCap)
  local furType = sdk.find_type_definition("via.render.ShellFurMesh")
  local setter = furType and furType:get_method(setterName)
  if not setter then return false end

  local pendingComponent = nil

  local didHook = pcall(sdk.hook, setter, function(args)
    if isApplyingFurValue then return end

    local isComponentReadable, component = pcall(sdk.to_managed_object, args[2])
    if isComponentReadable and component then pendingComponent = component end

    return
  end, function(retval)
    if isApplyingFurValue or not pendingComponent then return retval end

    local component = pendingComponent
    pendingComponent = nil

    local currentValue = readTarget(component, getterName)
    if type(currentValue) ~= "number" then return retval end

    local exceedsCap = isCap and currentValue > targetValue
    local differsFromTarget = not isCap and not valuesMatch(currentValue, targetValue)
    if not exceedsCap and not differsFromTarget then return retval end

    isApplyingFurValue = true
    pcall(function() component:call(setterName, targetValue) end)
    isApplyingFurValue = false

    return retval
  end)

  return didHook
end

local isGravityForceHooked = installFurValueHook("set_GravityForce", "GravityForce", 0.0, false)
local isDirectWindForceHooked = installFurValueHook("set_DirectWindForce", "DirectWindForce", 0.0, false)
local isShellCountHooked = installFurValueHook("set_ShellCountScale", "ShellCountScale", SHELL_COUNT_CAP, true)
local hasFurHooks = isGravityForceHooked and isDirectWindForceHooked and isShellCountHooked

local function scanSceneOnce()
  local scene = readCurrentScene()
  if not scene then return end

  local groundCount, changedGroundCount = applyComponentList(scene, "via.landscape.Ground", applyGround)
  local furCount, changedFurCount = applyComponentList(scene, "via.render.ShellFurMesh", applyFur)

  local countsChanged = groundCount ~= lastGroundCount or furCount ~= lastFurCount
  lastGroundCount = groundCount
  lastFurCount = furCount

  if countsChanged or changedGroundCount > 0 or changedFurCount > 0 then
    logLine(
      "SCAN grounds=" .. tostring(groundCount)
      .. " groundChanged=" .. tostring(changedGroundCount)
      .. " furs=" .. tostring(furCount)
      .. " furChanged=" .. tostring(changedFurCount)
    )
  end
end

local cameraManagerType = sdk.find_type_definition("app.CameraManager")
local onSceneLoad = cameraManagerType and cameraManagerType:get_method("onSceneLoadFadeIn")
if onSceneLoad then
  pcall(sdk.hook, onSceneLoad, function()
    isScanPending = true
  end)
end

-- shortcut: periodic scan remains only when a fur setter hook fails to install, remove when hook coverage is proven live.
logLine("START hooks=" .. tostring(hasFurHooks) .. " shellCap=" .. tostring(SHELL_COUNT_CAP))

re.on_frame(function()
  if isScanPending then
    isScanPending = false
    scanSceneOnce()

    return
  end

  if hasFurHooks then return end

  frame = frame + 1
  if frame % FALLBACK_SCAN_INTERVAL_FRAMES ~= 0 then return end

  scanSceneOnce()
end)
