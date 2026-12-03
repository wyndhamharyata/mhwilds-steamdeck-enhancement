-- Steam Deck Enhancement for Monster Hunter Wilds.
-- Rendering profile measured on Steam Deck. Only wildlife density is user-configurable.

local settings = json.load_file("SteamDeckEnhancement.json") or {}
if settings.KeepPercent == nil then settings.KeepPercent = 25 end
if settings.AnimalKeepPercent == nil then settings.AnimalKeepPercent = 25 end
if settings.ThinGrass == nil then settings.ThinGrass = true end
if settings.SpeedTreeBias == nil then settings.SpeedTreeBias = 2 end
if settings.PredictiveFoliageLod == nil then settings.PredictiveFoliageLod = true end
if settings.FoliageDensity == nil then settings.FoliageDensity = 0.4 end

local function saveSettings()
  json.dump_file("SteamDeckEnhancement.json", settings)
end

local DRAW_DISTANCE = 150.0
local FOLIAGE_SDF_DISTANCE = 60.0
local GRASS_CELL_DISTANCE = 100.0
local STOCK_GRASS_DENSITY = 0.8
local FOG_START_DISTANCE = 30.0
local FOG_DENSITY = 0.65
local CLOUD_STEPS_WHILE_TURNING = 32
local SKY_CLOUD_QUALITY_OPTION = 243
local SKY_CLOUD_QUALITY_SIMPLIFIED = 5
local SHADOW_RESOLUTION = 218
local EFFECT_DENSITY = 0.465
local RESTORE_DELAY = 0.15
local FAR_DISTANCE = 100
local FAR_UPDATE_EVERY = 8
local SPEEDTREE_BIAS_TURNING = 3
local TURN_SPEED_COARSE = 60
local TURN_SPEED_EXTREME = 100
local MOVE_SPEED_EXTREME = 8
local SETTLE_LOOKAHEAD_SECONDS = 0.3
local TURN_SPEED_SETTLED = 30
local COARSE_FRAMES = 2
local FINE_HOLD_SECONDS = 0.2
local BIAS_STEP_SECONDS = 0.2
local MOVE_SPEED_COARSE = 4
local LOG_ROW_LIMIT = 600

-- REFramework blocks io.open on DLLs, so a failed open means the DLL is loaded.
local ok, dll = pcall(io.open, "reframework/plugins/object_culling.dll", "rb")
local hasObjectCullingDll = not ok or dll ~= nil
if ok and dll then dll:close() end

local sceneManager = sdk.get_native_singleton("via.SceneManager")
local sceneManagerType = sdk.find_type_definition("via.SceneManager")
local stopwatch = sdk.find_type_definition("System.Diagnostics.Stopwatch"):get_method("GetTimestamp")

local function now()
  return stopwatch:call(nil) / 10000000
end

local function currentScene()
  return sdk.call_native_func(sceneManager, sceneManagerType, "get_CurrentScene()")
end

local cachedSpeedTree, cachedSpeedTreeType
local function speedTreeAccess()
  if not cachedSpeedTree or not cachedSpeedTreeType then
    cachedSpeedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
    cachedSpeedTreeType = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
  end

  return cachedSpeedTree, cachedSpeedTreeType
end

local state = {
  needsScan = true,
  cloudTurning = false,
  lastMove = 0,
  nextFog = 0,
  lastRenderer = 0,
  meshIndex = 1,
  sdfIndex = 1,
  grassIndex = 1,
  moveSpeed = 0,
  previousTurnSpeed = 0,
  previousMoveSpeed = 0,
  turnAcceleration = 0,
  moveAcceleration = 0,
  lastPosition = nil,
  lastPositionTime = 0,
  dirty = false,
  sdfDirty = false,
  grassDirty = false,
  rotation = nil,
  turnSpeed = 0,
  isCut = false,
  frameMs = 0,
  lastFrame = 0,
  fastFrames = 0,
  slowSince = 0,
  speedTreeBias = -1,
  nextBiasStep = 0,
  nextLog = 0,
  switched = false,
  logRows = {},
}

local foliageFlags = {
  "DrawShadowCast",
  "DrawFarCascadeShadowCast",
  "DrawSignedDistanceField",
  "DrawVoxelize",
  "DrawEnvmap",
}
local enabledFoliagePasses = {
  DrawShadowCast = true,
  DrawFarCascadeShadowCast = true,
  DrawSignedDistanceField = true,
  DrawVoxelize = false,
  DrawEnvmap = false,
}

local function setSpeedTreeBias(bias, force)
  if not force and bias == state.speedTreeBias then return end

  local speedTree, speedTreeType = speedTreeAccess()
  if not speedTree or not speedTreeType then return end

  sdk.call_native_func(speedTree, speedTreeType, "set_LodBias", bias)
  local changed = bias ~= state.speedTreeBias
  state.speedTreeBias = bias
  if changed then state.switched = true end
end

local function desiredSpeedTreeBias()
  if state.speedTreeBias < 0 then return settings.SpeedTreeBias end

  return state.speedTreeBias
end

-- More graphics options owns this global and calls it every ten seconds.
update_SpeedTree = function() setSpeedTreeBias(desiredSpeedTreeBias(), true) end

local function enforceSpeedTreeBias()
  local speedTree, speedTreeType = speedTreeAccess()
  if not speedTree or not speedTreeType then return end

  local ok, current = pcall(function()
    return sdk.call_native_func(speedTree, speedTreeType, "get_LodBias")
  end)
  local wanted = desiredSpeedTreeBias()
  if ok and current ~= wanted then
    sdk.call_native_func(speedTree, speedTreeType, "set_LodBias", wanted)
  end
end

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
  setSpeedTreeBias(desiredSpeedTreeBias(), true)
  if speedTree and speedTreeType then
    sdk.call_native_func(speedTree, speedTreeType, "set_StreamingMeshMinimumLod", 5)
  end
  sdk.call_native_func(renderer, rendererType, "set_SmallObjectCullingRatio", 24.0)

  local lightRenderer = sdk.get_managed_singleton("via.render.LightRenderer")
  local lightRendererType = sdk.find_type_definition("via.render.LightRenderer")
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowResolution", SHADOW_RESOLUTION)
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowFilter", 0)

  local foliageManager = sdk.get_native_singleton("via.landscape.FoliageManager")
  local foliageManagerType = sdk.find_type_definition("via.landscape.FoliageManager")
  if foliageManager and foliageManagerType then
    sdk.call_native_func(foliageManager, foliageManagerType, "set_GlobalDensity",
      settings.ThinGrass and settings.FoliageDensity or STOCK_GRASS_DENSITY)
  end

  local sampler = sdk.get_native_singleton("via.render.Sampler")
  local samplerType = sdk.find_type_definition("via.render.Sampler")
  sdk.call_native_func(sampler, samplerType, "set_Bias", 1.016)

  local giManager = sdk.get_native_singleton("via.render.GIPointCloudManager")
  local giManagerType = sdk.find_type_definition("via.render.GIPointCloudManager")
  sdk.call_native_func(giManager, giManagerType, "set_MinLod", 0)
  sdk.call_native_func(giManager, giManagerType, "set_LodBaseDistance", 8.0)

  local scene = currentScene()
  if not scene then return end

  local probes = scene:call("findComponents(System.Type)", sdk.typeof("via.render.DynamicProbeGI"))
  for i = 0, probes:get_size() - 1 do
    local probe = probes:get_element(i)
    probe:call("set_VoxelResolution", 0)
    probe:call("set_GIPRadianceVolumeStartLodNo", 5)
    probe:call("set_GIPRadianceVolumeStartDistanceEnable", true)
    probe:call("set_GIPRadianceVolumeStartDistance", 0.0)
    probe:call("set_TransparentProbeRayNum", 0)
    probe:call("set_VolumeNum", 7)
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
      sdfDisabled = false,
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
        component:call("set_DrawFarCascadeShadowCast", false)
      end
    end
  end
end

local function scanMeshes(scene)
  if hasObjectCullingDll then return end

  local meshes = scene:call("findComponents(System.Type)", sdk.typeof("via.render.Mesh"))
  if not meshes then return end

  for i = 0, meshes:get_size() - 1 do
    local component = meshes:get_element(i)
    local gameObject = component:call("get_GameObject")
    local name = gameObject and gameObject:call("get_Name") or ""
    local prefix = name:sub(1, 2)

    if (prefix == "sm" or prefix == "Gm" or prefix == "st" or prefix == "Pr") and not isPlayer(gameObject) then
      local position = gameObject:call("get_Transform"):call("get_Position")
      local index = #state.meshes + 1
      local isGrass = name:find("Grass") ~= nil or name:find("Inaho") ~= nil
      local isTent = name:sub(1, 5) == "Gm100"
      local culled = not isGrass and not isTent and index % 10 < 7
      local draw = isTent or component:call("get_DrawDefault")
      component:call("set_DrawDefault", draw and not culled)

      state.meshes[index] = {
        component = component,
        x = position.x,
        y = position.y,
        z = position.z,
        draw = draw,
        hidden = false,
        culled = culled,
      }
    end
  end
end

local function finishScan()
  state.needsScan = false
  state.dirty, state.sdfDirty, state.grassDirty = true, true, true
  state.meshIndex, state.sdfIndex, state.grassIndex = 1, 1, 1
  state.lastCamera, state.nextFog = nil, now() + 5
end

local function scanScene()
  state.cloud, state.cloudSteps, state.fog = nil, nil, nil
  state.foliage, state.grass, state.meshes = {}, {}, {}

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

local function updateMeshes(cameraPosition)
  if not state.dirty then return end

  local last = math.min(state.meshIndex + 95, #state.meshes)
  for index = state.meshIndex, last do
    local mesh = state.meshes[index]
    local hidden = isHidden(mesh, cameraPosition, DRAW_DISTANCE, 10, "hidden")
    if hidden ~= mesh.hidden then
      mesh.hidden = hidden
      mesh.component:call("set_DrawDefault", mesh.draw and not hidden and not mesh.culled)
    end
  end

  state.dirty = last ~= #state.meshes
  state.meshIndex = last + 1
end

local function updateFoliageSdf(cameraPosition)
  if not state.sdfDirty then return end

  local last = math.min(state.sdfIndex + 95, #state.foliage)
  for index = state.sdfIndex, last do
    local foliage = state.foliage[index]
    readFoliagePosition(foliage)
    local disabled = isHidden(foliage, cameraPosition, FOLIAGE_SDF_DISTANCE, 5, "sdfDisabled")
    if disabled ~= foliage.sdfDisabled then
      foliage.sdfDisabled = disabled
      foliage.component:call("set_DrawSignedDistanceField", not disabled and foliage.original.DrawSignedDistanceField or false)
    end
  end

  state.sdfDirty = last ~= #state.foliage
  state.sdfIndex = last + 1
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
  for _, mesh in ipairs(state.meshes or {}) do
    mesh.component:call("set_DrawDefault", mesh.draw)
    mesh.hidden, mesh.culled = false, false
  end

  state.cloudTurning = false
end

local function refreshRendererProfile(seconds)
  if seconds - state.lastRenderer < 10 then return end

  applyRendererProfile()
  state.lastRenderer = seconds
end

local function updateCameraMotion(rotation, seconds)
  local previous = state.rotation
  local frameTime = seconds - state.lastFrame
  state.rotation = rotation
  state.lastFrame = seconds
  if not previous or frameTime <= 0 then return end

  state.frameMs = frameTime * 1000

  local dot = math.abs(rotation.x * previous.x + rotation.y * previous.y
    + rotation.z * previous.z + rotation.w * previous.w)
  local degrees = math.deg(2 * math.acos(math.min(1, dot)))
  if degrees > 0.003 then state.lastMove = seconds end
  state.lastDegrees = degrees

  local instantSpeed = degrees / frameTime
  state.isCut = degrees > 45 and instantSpeed > 1200
  if state.isCut then
    state.turnSpeed = 0
    state.fastFrames = 0

    return
  end

  state.turnSpeed = state.turnSpeed * 0.7 + instantSpeed * 0.3
  local change = state.turnSpeed - state.previousTurnSpeed
  state.turnAcceleration = state.turnAcceleration * 0.7 + change / frameTime * 0.3
  state.previousTurnSpeed = state.turnSpeed
end

local function updateMoveSpeed(position, seconds)
  local previous = state.lastPosition
  local previousTime = state.lastPositionTime
  state.lastPosition = { x = position.x, y = position.y, z = position.z }
  state.lastPositionTime = seconds
  if not previous or seconds <= previousTime then return end

  local dx, dy, dz = position.x - previous.x, position.y - previous.y, position.z - previous.z
  local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
  state.moveSpeed = state.moveSpeed * 0.7 + distance / (seconds - previousTime) * 0.3
  local change = state.moveSpeed - state.previousMoveSpeed
  state.moveAcceleration = state.moveAcceleration * 0.7 + change / (seconds - previousTime) * 0.3
  state.previousMoveSpeed = state.moveSpeed
end

local function timeToSettle(speed, acceleration)
  if acceleration >= -1 then return math.huge end

  return speed / -acceleration
end

local function stepFiner(seconds)
  setSpeedTreeBias(math.max(settings.SpeedTreeBias, state.speedTreeBias - 1))
  state.nextBiasStep = seconds + BIAS_STEP_SECONDS
end

local function updatePredictiveBias(seconds)
  if not settings.PredictiveFoliageLod then
    setSpeedTreeBias(settings.SpeedTreeBias)

    return
  end

  if state.isCut then
    state.slowSince = 0

    return
  end

  local speed = state.turnSpeed
  local moving = state.moveSpeed > MOVE_SPEED_COARSE
  local demanding = speed > TURN_SPEED_COARSE and moving
    or speed > TURN_SPEED_EXTREME
    or state.moveSpeed > MOVE_SPEED_EXTREME
  local settleEta = math.min(
    timeToSettle(speed, state.turnAcceleration),
    timeToSettle(state.moveSpeed, state.moveAcceleration))
  local predictingStop = settleEta <= SETTLE_LOOKAHEAD_SECONDS
  local canChange = seconds >= state.nextBiasStep

  if demanding then
    state.fastFrames = state.fastFrames + 1
  else
    state.fastFrames = 0
  end

  if state.speedTreeBias < SPEEDTREE_BIAS_TURNING
    and state.fastFrames >= COARSE_FRAMES and canChange then
    setSpeedTreeBias(SPEEDTREE_BIAS_TURNING)
    state.fastFrames = 0
    state.slowSince = 0
    state.nextBiasStep = seconds + BIAS_STEP_SECONDS

    return
  end

  if state.speedTreeBias <= settings.SpeedTreeBias then
    state.slowSince = 0

    return
  end

  if demanding and not predictingStop then
    state.slowSince = 0

    return
  end

  if predictingStop then
    state.slowSince = seconds - FINE_HOLD_SECONDS
  elseif state.slowSince == 0 then
    state.slowSince = seconds
  end
  if seconds - state.slowSince < FINE_HOLD_SECONDS or not canChange then return end
  stepFiner(seconds)
end

local function readSpeedTreeBias()
  local speedTree, speedTreeType = speedTreeAccess()
  if not speedTree or not speedTreeType then return -1 end

  local ok, bias = pcall(function()
    return sdk.call_native_func(speedTree, speedTreeType, "get_LodBias")
  end)

  return ok and bias or -1
end

local function logBiasSample(seconds)
  if not settings.PredictiveFoliageLod then return end

  local rows = state.logRows
  rows[#rows + 1] = {
    time = seconds,
    frameMs = state.frameMs,
    moveSpeed = state.moveSpeed,
    turnAcceleration = state.turnAcceleration,
    moveAcceleration = state.moveAcceleration,
    settleEta = settleEta,
    speed = state.turnSpeed,
    bias = state.speedTreeBias,
    readback = readSpeedTreeBias(),
    switched = state.switched,
  }
  state.switched = false
  if #rows > LOG_ROW_LIMIT then table.remove(rows, 1) end
  if seconds < state.nextLog then return end

  json.dump_file("foliage_lod_log.json", rows)
  state.nextLog = seconds + 5
end

local function updateCloudSteps(turning)
  if not state.cloud or turning == state.cloudTurning then return end

  state.cloud:call("set_CloudRaymarchNum", turning and CLOUD_STEPS_WHILE_TURNING or state.cloudSteps)
  state.cloudTurning = turning
end

local function allChunksUpdated()
  return state.meshIndex > #state.meshes and state.sdfIndex > #state.foliage
    and state.grassIndex > #state.grass
end

local function markCameraMoved(position)
  local previous = state.lastCamera
  local moved = not previous or (position.x - previous.x)^2 + (position.y - previous.y)^2
    + (position.z - previous.z)^2 > 4
  if not moved then return end
  -- A pass takes many frames. Restarting it on every moved frame would never reach the end of the lists.
  if previous and not allChunksUpdated() then return end

  state.dirty, state.sdfDirty, state.grassDirty = true, true, true
  state.meshIndex, state.sdfIndex, state.grassIndex = 1, 1, 1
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
  updateCameraMotion(rotation, seconds)
  updateMoveSpeed(position, seconds)
  updatePredictiveBias(seconds)
  enforceSpeedTreeBias()
  logBiasSample(seconds)

  local turning = seconds - state.lastMove < RESTORE_DELAY
  updateCloudSteps(turning)
  markCameraMoved(position)
  updateMeshes(position)
  updateFoliageSdf(position)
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
  if hasObjectCullingDll or not effectContainer then return end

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
pcall(sdk.hook, sdk.find_type_definition("via.effect.script.CreatedEffectContainer"):get_method("getEPVDataElement"),
  function(args) thinEffects(sdk.to_managed_object(args[2])) end)

re.on_script_reset(function()
  pcall(restoreScene)
  pcall(restoreLights)
end)

local cameraManagerType = sdk.find_type_definition("app.CameraManager")
local onSceneLoad = cameraManagerType and cameraManagerType:get_method("onSceneLoadFadeIn")
if onSceneLoad then
  pcall(sdk.hook, onSceneLoad, function()
    state.needsScan = true
    postFx.ready = false
  end)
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

  changed, settings.FoliageDensity = imgui.slider_float("Foliage density", settings.FoliageDensity, 0.2, 0.8)
  if changed then
    state.needsScan, state.lastRenderer = true, 0
    saveSettings()
  end

  changed, settings.SpeedTreeBias = imgui.slider_int("SpeedTree LOD bias", settings.SpeedTreeBias, 0, 3)
  if changed then
    state.fastFrames, state.slowSince = 0, 0
    setSpeedTreeBias(settings.SpeedTreeBias)
    saveSettings()
  end

  changed, settings.PredictiveFoliageLod = imgui.checkbox("Predictive foliage LOD", settings.PredictiveFoliageLod)
  if changed then
    state.fastFrames, state.slowSince = 0, 0
    setSpeedTreeBias(settings.SpeedTreeBias)
    saveSettings()
  end

  imgui.tree_pop()
end)
