-- Renderer profile, post effects, and atmosphere reads with their originals for restore.
local deck
local settings

local THIN_GRASS_DENSITY = 0.24
local STOCK_GRASS_DENSITY = 0.8
local FOG_START_DISTANCE_METERS = 30.0
local FOG_DENSITY_RATIO = 0.65
local CLOUD_RAYMARCH_STEP_COUNT_WHILE_TURNING = 32
local SKY_CLOUD_QUALITY_OPTION = 243
local SKY_CLOUD_QUALITY_SIMPLIFIED = 5

local atmosphere = {
  optionRetryAt = 0.0,
  cloud = nil,
  cloudRaymarchStepCount = nil,
  fog = nil,
  fogStartDistanceMeters = nil,
  fogDensityRatio = nil,
  isCloudTurning = false,
  nextFogSeconds = 0,
}

local postFx = { isReady = false }

local function applyPostFx()
  if not postFx.isReady then return end

  postFx.tone:call("setVignetting", 2)
  -- TAA and jitter keep the FSR 4 image solid, as the NS2 preset does.
  postFx.tone:call("setTemporalAA", 1)
  postFx.tone:call("setTemporalAAAlgorithm", 1)
  postFx.tone:call("set_TemporalJitterScale", 1.0)
  postFx.tone:call("set_Sharpness", 0.431)
  postFx.post:call("get_FilmGrain"):call("set_BlendRate", 0)
  if postFx.bloom then postFx.bloom:call("set_Enabled", false) end
end

-- Switch 2 protection rows: near objects keep finer mips and LODs than the PC rows.
local STREAMING_PROTECTION_BY_RANGE_METERS = {
  [10] = { mipLevel = 1, lodLevel = 1 },
  [20] = { mipLevel = 2, lodLevel = 2 },
  [30] = { mipLevel = 2, lodLevel = 2 },
}

local function applyStreamingProtectionEntry(entry)
  local isRangeReadable, rangeMeters = pcall(function() return entry:get_field("_Range") end)
  if not isRangeReadable or not rangeMeters then return end

  local protection = STREAMING_PROTECTION_BY_RANGE_METERS[math.floor(rangeMeters + 0.5)]
  if not protection then return end

  entry:set_field("_MipLevel", protection.mipLevel)
  entry:set_field("_LodLevel", protection.lodLevel)
end

local function applyStreamingProtection(protectData)
  if not protectData then return end

  local isReadable, entryCount = pcall(function() return protectData:get_size() end)
  if not isReadable or not entryCount then return end

  for index = 0, entryCount - 1 do
    local isEntryReadable, entry = pcall(function() return protectData:get_element(index) end)
    if isEntryReadable and entry then applyStreamingProtectionEntry(entry) end
  end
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
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowResolution", settings.ShadowResolution)
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowFilter", 0)
  sdk.call_native_func(lightRenderer, lightRendererType, "set_ContactShadowThickness", 0.0)

  local foliageManager = sdk.get_native_singleton("via.landscape.FoliageManager")
  local foliageManagerType = sdk.find_type_definition("via.landscape.FoliageManager")
  local grassDensity = settings.ThinGrass and THIN_GRASS_DENSITY or STOCK_GRASS_DENSITY
  sdk.call_native_func(foliageManager, foliageManagerType, "set_GlobalDensity", grassDensity)

  local sampler = sdk.get_native_singleton("via.render.Sampler")
  local samplerType = sdk.find_type_definition("via.render.Sampler")
  sdk.call_native_func(sampler, samplerType, "set_Bias", 1.016)

  local streamingManager = sdk.get_managed_singleton("app.AppStreamingControllerManager")
  local platformData = streamingManager and streamingManager:get_field("_PlatformData")
  if platformData then
    applyStreamingProtection(platformData:get_field("_ProtectData"))
    applyStreamingProtection(platformData:get_field("_ProtectDataEventPlaying"))
  end

  local giManager = sdk.get_native_singleton("via.render.GIPointCloudManager")
  local giManagerType = sdk.find_type_definition("via.render.GIPointCloudManager")
  sdk.call_native_func(giManager, giManagerType, "set_MinLod", 0)
  sdk.call_native_func(giManager, giManagerType, "set_LodBaseDistance", 8.0)

  local scene = deck.readCurrentScene()
  if not scene then return end

  local grounds, groundCount = deck.findSceneComponents(scene, "via.landscape.Ground")
  for groundIndex = 0, groundCount - 1 do
    local ground = grounds:get_element(groundIndex)
    -- Spread clipmap bakes and virtual texture uploads so they cannot land in one frame.
    pcall(function() ground:call("set_MaxBakeClipmapTileCountPerFrame", 2) end)
    pcall(function() ground:call("set_UploadePhysicalPageCapacityPerFrame", 12) end)
  end

  local probes, probeCount = deck.findSceneComponents(scene, "via.render.DynamicProbeGI")
  for probeIndex = 0, probeCount - 1 do
    local probe = probes:get_element(probeIndex)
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

local function scanFog(scene)
  local fogs, fogCount = deck.findSceneComponents(scene, "via.render.Fog")
  if fogCount == 0 then return end

  atmosphere.fog = fogs:get_element(0)
  atmosphere.fogStartDistanceMeters = atmosphere.fog:call("get_StartDistance")
  atmosphere.fogDensityRatio = atmosphere.fog:call("get_Density")
  atmosphere.fog:call("set_StartDistance", FOG_START_DISTANCE_METERS)
  atmosphere.fog:call("set_Density", FOG_DENSITY_RATIO)
end

local OPTION_METHODS = {}
for _, method in ipairs(sdk.find_type_definition("app.OptionUtil"):get_methods()) do
  OPTION_METHODS[method:get_name() .. method:get_num_params()] = method
end

-- The profile save restores the menu's cloud quality at load, so config.ini alone cannot keep it.

local function applySimplifiedClouds()
  if deck.readTimestampSeconds() < atmosphere.optionRetryAt then return end

  local isRead, currentQuality = pcall(function() return OPTION_METHODS.getOptionValue1:call(nil, SKY_CLOUD_QUALITY_OPTION) end)
  if not isRead then
    atmosphere.optionRetryAt = deck.readTimestampSeconds() + 5.0
    return
  end

  if currentQuality == SKY_CLOUD_QUALITY_SIMPLIFIED then return end

  local isApplied = pcall(function()
    OPTION_METHODS.setOptionValue2:call(nil, SKY_CLOUD_QUALITY_OPTION, SKY_CLOUD_QUALITY_SIMPLIFIED)
    OPTION_METHODS.applyOptionValue2:call(nil, SKY_CLOUD_QUALITY_OPTION, SKY_CLOUD_QUALITY_SIMPLIFIED)
  end)
  if not isApplied then atmosphere.optionRetryAt = deck.readTimestampSeconds() + 5.0 end
end

local function scanClouds(scene)
  local clouds, cloudCount = deck.findSceneComponents(scene, "via.render.Cloudscape2")
  if cloudCount == 0 then return end

  applySimplifiedClouds()
  atmosphere.cloud = clouds:get_element(0)
  atmosphere.cloudRaymarchStepCount = atmosphere.cloud:call("get_CloudRaymarchNum")
  atmosphere.isCloudTurning = false
end

-- Most foliage shares one transform far from where it stands. Only its bounds give the real place.
local function updateCloudSteps(isTurning)
  if not atmosphere.cloud or isTurning == atmosphere.isCloudTurning then return end

  local cloudRaymarchStepCount = isTurning and CLOUD_RAYMARCH_STEP_COUNT_WHILE_TURNING or atmosphere.cloudRaymarchStepCount
  atmosphere.cloud:call("set_CloudRaymarchNum", cloudRaymarchStepCount)
  atmosphere.isCloudTurning = isTurning
end

local function refreshFog(timestampSeconds)
  local isFogRefreshDue = atmosphere.fog ~= nil and timestampSeconds >= atmosphere.nextFogSeconds
  if not isFogRefreshDue then return end

  atmosphere.fog:call("set_StartDistance", FOG_START_DISTANCE_METERS)
  atmosphere.fog:call("set_Density", FOG_DENSITY_RATIO)
  applySimplifiedClouds()
  atmosphere.nextFogSeconds = timestampSeconds + 5
end


local Render = {}

function Render.init(context)
  deck = context
  settings = context.settings
end

function Render.isPostFxReady()
  return postFx.isReady
end

function Render.invalidatePostFx()
  postFx.isReady = false
end

function Render.initPostFx()
  return initPostFx()
end

function Render.scanScene(scene)
  atmosphere.cloud, atmosphere.cloudRaymarchStepCount, atmosphere.fog = nil, nil, nil
  atmosphere.isCloudTurning = false
  pcall(scanFog, scene)
  pcall(scanClouds, scene)
  applyRendererProfile()
end

function Render.restoreAtmosphere()
  pcall(function()
    if atmosphere.cloud then atmosphere.cloud:call("set_CloudRaymarchNum", atmosphere.cloudRaymarchStepCount) end
  end)
  pcall(function()
    if atmosphere.fog then
      atmosphere.fog:call("set_StartDistance", atmosphere.fogStartDistanceMeters)
      atmosphere.fog:call("set_Density", atmosphere.fogDensityRatio)
    end
  end)
  atmosphere.isCloudTurning = false
end

Render.setTurning = updateCloudSteps
Render.refreshFog = refreshFog

function Render.drawSettings()
  local hasChanged, shadowResolution = imgui.slider_int("Shadow resolution (px)", settings.ShadowResolution, 128, 1024)
  settings.ShadowResolution = shadowResolution
  if hasChanged then
    local lightRenderer = sdk.get_native_singleton("via.render.LightRenderer")
    local lightRendererType = sdk.find_type_definition("via.render.LightRenderer")
    sdk.call_native_func(lightRenderer, lightRendererType, "set_ShadowResolution", settings.ShadowResolution)
    deck.saveSettings()
  end
end

return Render
