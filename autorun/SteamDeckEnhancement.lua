-- Steam Deck Enhancement for Monster Hunter Wilds: rendering profile measured on Steam Deck.
-- Entry point: settings, shared context, module wiring, camera sampling, and the settings window.

local settings = json.load_file("SteamDeckEnhancement.json") or {}
if settings.ThinGrass == nil then settings.ThinGrass = true end
if settings.ShadowResolution == nil then settings.ShadowResolution = 422 end
if settings.CullAmount == nil then settings.CullAmount = 14 end
if settings.CullEnabled == nil then settings.CullEnabled = true end
if settings.DistantAnimationDecimation == nil then settings.DistantAnimationDecimation = true end
-- sm13_ holds the climbable path vines and Ivy the gimmick vines. Neither may ever be culled.
if type(settings.CullExempt) ~= "table" then settings.CullExempt = { "sm13_", "Vine", "Liana", "Ivy", "Gm021_" } end
for _, requiredPattern in ipairs({ "Ivy", "Gm021_" }) do
  if not string.find(table.concat(settings.CullExempt, "\n"), requiredPattern, 1, true) then
    settings.CullExempt[#settings.CullExempt + 1] = requiredPattern
  end
end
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

local function saveSettings()
  json.dump_file("SteamDeckEnhancement.json", settings)
end

local RESTORE_DELAY_SECONDS = 0.15
local TURN_THRESHOLD_RADIANS = 0.003

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local stopwatch = sdk.find_type_definition("System.Diagnostics.Stopwatch"):get_method("GetTimestamp")

local function readTimestampSeconds()
  return stopwatch:call(nil) / 10000000
end

local function readCurrentScene()
  return sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
end

local function findSceneComponents(scene, typeName)
  if not scene then return nil, 0 end

  local isFound, components = pcall(function()
    return scene:call("findComponents(System.Type)", sdk.typeof(typeName))
  end)
  if not isFound or not components then return nil, 0 end

  local isCountReadable, componentCount = pcall(function() return components:get_size() end)
  if not isCountReadable or type(componentCount) ~= "number" then return nil, 0 end

  return components, componentCount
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

local makoConfigPath = nil
if settings.FrameGenerationProvider == "mako" then makoConfigPath = findMakoConfigPath() end

local function readMakoFrameGenerationEnabled()
  if not makoConfigPath or not MakoFrameGeneration then return nil end

  local file = io.open(makoConfigPath, "r")
  if not file then return nil end

  local content = file:read("*a")
  file:close()

  return MakoFrameGeneration.readEnabled(content)
end

local function writeMakoFrameGenerationEnabled(isEnabled)
  if not makoConfigPath or not MakoFrameGeneration then return false end

  local file = io.open(makoConfigPath, "r")
  if not file then return false end

  local content = file:read("*a")
  file:close()
  local updated = MakoFrameGeneration.setEnabled(content, isEnabled)
  if not updated then return false end

  local outputFile = io.open(makoConfigPath, "w")
  if not outputFile then return false end

  outputFile:write(updated)
  outputFile:close()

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

local deck = {
  settings = settings,
  saveSettings = saveSettings,
  readTimestampSeconds = readTimestampSeconds,
  readCurrentScene = readCurrentScene,
  findSceneComponents = findSceneComponents,
  player = { gameObject = nil, x = nil, y = nil, z = nil },
  camera = { turnRadians = 0, lastMoveSeconds = 0 },
}

local function loadModule(name)
  local isLoaded, module = pcall(require, name)
  if not isLoaded or not module then return nil end

  module.init(deck)

  return module
end

deck.resolution = loadModule("DeckResolution")
deck.render = loadModule("DeckRender")
deck.culling = loadModule("DeckCulling")
deck.lights = loadModule("DeckLights")
deck.enemies = loadModule("DeckEnemies")
deck.dither = loadModule("DeckDither")
deck.overlay = loadModule("DeckOverlay")

local previousCameraRotation = nil

local function readCameraTurnRadians(rotation)
  local lastRotation = previousCameraRotation
  previousCameraRotation = rotation
  if not lastRotation then return 0 end

  local rotationDot = math.abs(rotation.x * lastRotation.x + rotation.y * lastRotation.y
    + rotation.z * lastRotation.z + rotation.w * lastRotation.w)

  return 2 * math.acos(math.min(1, rotationDot))
end

re.on_application_entry("WaitForVblank", function()
  local timestampSeconds = readTimestampSeconds()

  if deck.culling then deck.culling.consumeScanRequest() end
  if deck.render and not deck.render.isPostFxReady() then deck.render.initPostFx() end

  local camera = sdk.get_primary_camera()
  if not camera then return end

  local transform = camera:call("get_GameObject"):call("get_Transform")
  local rotation = transform:call("get_Rotation")
  local cameraTurnRadians = readCameraTurnRadians(rotation)
  deck.camera.turnRadians = cameraTurnRadians
  local hasTurned = cameraTurnRadians > TURN_THRESHOLD_RADIANS
  if hasTurned then deck.camera.lastMoveSeconds = timestampSeconds end

  local isTurning = timestampSeconds - deck.camera.lastMoveSeconds < RESTORE_DELAY_SECONDS
  if deck.render then
    deck.render.setTurning(isTurning)
    deck.render.refreshFog(timestampSeconds)
  end
end)

local function findPlayer()
  deck.player.gameObject = nil
  local scene = readCurrentScene()
  if not scene then return end

  local isFound, gameObject = pcall(function()
    return scene:call("findGameObject(System.String)", "MasterPlayer")
  end)
  deck.player.gameObject = isFound and gameObject or nil
end

local playerFrameCount = 0

local function readDeckPlayerPosition()
  return deck.player.gameObject:call("get_Transform"):call("get_Position")
end

re.on_frame(function()
  playerFrameCount = playerFrameCount + 1
  if not deck.player.gameObject and playerFrameCount % 1800 == 1 then findPlayer() end

  if deck.player.gameObject then
    local isReadable, position = pcall(readDeckPlayerPosition)
    if isReadable and position then
      deck.player.x, deck.player.y, deck.player.z = position.x, position.y, position.z
    else
      deck.player.gameObject = nil
      deck.player.x, deck.player.y, deck.player.z = nil, nil, nil
    end
  end
end)

findPlayer()

re.on_script_reset(function()
  if deck.culling then pcall(deck.culling.reset) end
  if deck.render then pcall(deck.render.restoreAtmosphere) end
  if deck.lights then pcall(deck.lights.reset) end
  if deck.resolution then pcall(deck.resolution.restore) end
end)

local cameraManagerType = sdk.find_type_definition("app.CameraManager")
local onSceneLoad = cameraManagerType and cameraManagerType:get_method("onSceneLoadFadeIn")
if onSceneLoad then
  pcall(sdk.hook, onSceneLoad, function()
    if deck.culling then deck.culling.requestScan() end
    if deck.render then deck.render.invalidatePostFx() end
    if deck.dither then deck.dither.reset() end
    if deck.enemies then deck.enemies.resetDecisions() end
    if deck.lights then deck.lights.requestScan() end
    findPlayer()
  end)
end

local function drawSceneSettings()
  local hasChanged, isThinGrass = imgui.checkbox("Thin grass", settings.ThinGrass)
  settings.ThinGrass = isThinGrass
  if hasChanged and deck.culling then
    deck.culling.requestRescan()
    saveSettings()
  end

  local hiddenCount = deck.culling and deck.culling.hiddenCount() or 0
  local cullLabel = string.format("Cull repeated props (%d hidden)", hiddenCount)
  hasChanged, settings.CullEnabled = imgui.checkbox(cullLabel, settings.CullEnabled)
  if hasChanged and deck.culling then
    deck.culling.refreshDensity()
    saveSettings()
  end

  if deck.enemies then deck.enemies.drawSettings() end
  if deck.render then deck.render.drawSettings() end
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

  drawSceneSettings()
  if deck.resolution then deck.resolution.drawSettings() end
  drawFrameGenerationSettings()

  imgui.tree_pop()
end)