-- Time-of-day lights only. Monster and effect lights are not touched.
local deck

local TIME_OF_DAY_PATTERNS = { "^[Mm]orning", "^[Dd]ay_", "^[Ee]vening", "^[Nn]ight" }
local timeOfDayLights, lightsDisabled, shadowsDisabled = {}, {}, {}
local lightHookState = { set = {}, isScanPending = true, isApplying = false, hasHooks = false, trimCountdown = 0 }
local lightFrame = 0

local function isTimeOfDayLight(name)
  for _, pattern in ipairs(TIME_OF_DAY_PATTERNS) do
    if name:find(pattern) then return true end
  end

  return false
end

local function restoreLights(keepClassified)
  for light in pairs(lightsDisabled) do
    pcall(light.call, light, "set_Enabled", true)
  end
  for light in pairs(shadowsDisabled) do
    pcall(light.call, light, "set_ShadowEnable", true)
  end
  lightsDisabled, shadowsDisabled = {}, {}
  if not keepClassified then
    timeOfDayLights = {}
    lightHookState.set = {}
  end
end

local function collectTimeOfDayLight(component, name)
  if not component or lightHookState.set[component] ~= nil then return end
  if not isTimeOfDayLight(name) then return end

  lightHookState.set[component] = name:find("_Fill") ~= nil
  timeOfDayLights[#timeOfDayLights + 1] = {
    component = component,
    isFill = name:find("_Fill") ~= nil,
  }
end

local function scanLights()
  restoreLights()

  local scene = deck.readCurrentScene()
  if not scene then return end

  local lightTypeNames = { "via.render.SpotLight", "via.render.PointLight" }
  for _, typeName in ipairs(lightTypeNames) do
    local lights, lightCount = deck.findSceneComponents(scene, typeName)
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
    local shouldDisable = isReadable and intensity == 0 and not lightsDisabled[component] and component:call("get_Enabled")
    if shouldDisable then
      component:call("set_Enabled", false)
      lightsDisabled[component] = true
    end

    local shouldDropShadow = light.isFill == true and not shadowsDisabled[component] and component:call("get_ShadowEnable")
    if shouldDropShadow then
      component:call("set_ShadowEnable", false)
      shadowsDisabled[component] = true
    end
  end
end

local function installLightHooks()
  local function classifyLight(component)
    local gameObject = component:call("get_GameObject")
    local name = gameObject and gameObject:call("get_Name") or ""

    collectTimeOfDayLight(component, name)
  end

  local function readHookComponent(args)
    local isComponentReadable, component = pcall(sdk.to_managed_object, args[2])
    if isComponentReadable then return component end

    return nil
  end

  local function readHookEnableValue(args)
    local isValueReadable, value = pcall(sdk.to_int64, args[3])
    if isValueReadable then return value ~= 0 end

    return false
  end

  local function installEnableHook()
    local lightType = sdk.find_type_definition("via.render.Light")
    local setEnabled = lightType and lightType:get_method("set_Enabled")
    if not setEnabled then return false end

    return pcall(sdk.hook, setEnabled, function(args)
      if lightHookState.isApplying then return end

      local component = readHookComponent(args)
      if not component or not readHookEnableValue(args) then return end

      classifyLight(component)

      return
    end, function(retval)
      return retval
    end)
  end

  local function installShadowHook(typeName)
    local lightType = sdk.find_type_definition(typeName)
    local setShadowEnable = lightType and lightType:get_method("set_ShadowEnable")
    if not setShadowEnable then return false end

    return pcall(sdk.hook, setShadowEnable, function(args)
      if lightHookState.isApplying then return end

      local component = readHookComponent(args)
      if not component or not readHookEnableValue(args) then return end

      classifyLight(component)
      if lightHookState.set[component] == true then
        shadowsDisabled[component] = true

        return sdk.PreHookResult.SKIP_ORIGINAL
      end

      return
    end, function(retval)
      return retval
    end)
  end

  local hasHooks = installEnableHook()
  hasHooks = hasHooks and installShadowHook("via.render.SpotLight")
  hasHooks = hasHooks and installShadowHook("via.render.PointLight")
  lightHookState.hasHooks = hasHooks
end


re.on_frame(function()
  if not deck then return end

  if lightHookState.isScanPending then
    lightHookState.isScanPending = false
    pcall(scanLights)
    lightHookState.trimCountdown = 120

    return
  end

  if lightHookState.trimCountdown > 0 then
    lightHookState.trimCountdown = lightHookState.trimCountdown - 1
    if lightHookState.trimCountdown == 0 then trimLights() end

    return
  end

  lightFrame = lightFrame + 1
  if lightFrame % 1800 == 0 then
    restoreLights(true)
    trimLights()
  end

  if lightHookState.hasHooks then return end

  if lightFrame % 1800 == 1 then
    pcall(scanLights)
  elseif lightFrame % 1800 == 60 then
    trimLights()
  end
end)


local Lights = {}

function Lights.init(context)
  deck = context
  installLightHooks()
end

function Lights.requestScan()
  lightHookState.isScanPending = true
end

Lights.reset = restoreLights

return Lights
