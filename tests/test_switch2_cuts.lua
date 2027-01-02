local logLines = {}
local originalOpen = io.open
io.open = function(path, mode)
  if path == "Switch2Cuts.txt" then
    return {
      write = function(_, text) logLines[#logLines + 1] = text end,
      close = function() end,
    }
  end

  return originalOpen(path, mode)
end

local function makeComponent(values, options)
  options = options or {}
  local component = { values = values }

  function component:call(name, value)
    local prefix = name:sub(1, 3)
    local field = name:sub(5)
    if (prefix ~= "get" and prefix ~= "set") or name:sub(4, 4) ~= "_" then error("unknown method: " .. name) end

    if prefix == "get" then
      if options.missingGetters and options.missingGetters[field] then error("missing getter: " .. field) end
      if values[field] == nil then error("missing value: " .. field) end

      return values[field]
    end

    if options.failingSetters and options.failingSetters[field] then error("failing setter: " .. field) end
    values[field] = value
  end

  function component:set_field(name, value)
    if options.failingSetFields and options.failingSetFields[name] then error("failing field set: " .. name) end
    values[name] = value
  end

  return component
end

local function makeList(items)
  return {
    get_size = function() return #items end,
    get_element = function(_, index) return items[index + 1] end,
  }
end

local componentsByType = {
  ["via.landscape.Ground"] = {},
  ["via.render.ShellFurMesh"] = {},
}
local knownTypes = {
  ["via.landscape.Ground"] = true,
  ["via.render.ShellFurMesh"] = true,
}
local fakeScene = {
  call = function(_, methodName, typeName)
    assert(methodName == "findComponents(System.Type)", methodName)
    assert(knownTypes[typeName], "unknown type: " .. tostring(typeName))

    return makeList(componentsByType[typeName])
  end,
}
local frameCallback = nil

local hooks = {}
local methodsByName = {}
local sceneLoadMethod = { name = "onSceneLoadFadeIn" }

local furTypeStub = {
  get_method = function(_, methodName)
    local method = { name = methodName }
    methodsByName[methodName] = method

    return method
  end,
}
local cameraTypeStub = {
  get_method = function(_, methodName)
    assert(methodName == "onSceneLoadFadeIn", methodName)

    return sceneLoadMethod
  end,
}

sdk = {
  get_native_singleton = function(name)
    assert(name == "via.SceneManager", name)

    return {}
  end,
  find_type_definition = function(name)
    if name == "via.SceneManager" then return {} end
    if name == "via.render.ShellFurMesh" then return furTypeStub end
    if name == "app.CameraManager" then return cameraTypeStub end

    error("unknown type: " .. tostring(name))
  end,
  hook = function(method, preHook, postHook)
    hooks[method] = { pre = preHook, post = postHook }

    return true
  end,
  to_managed_object = function(value)
    return value
  end,
  call_native_func = function(_, _, methodName)
    assert(methodName == "get_CurrentScene()", methodName)

    return fakeScene
  end,
  typeof = function(typeName)
    if not knownTypes[typeName] then return nil end

    return typeName
  end,
}
re = {
  on_frame = function(callback) frameCallback = callback end,
}

dofile("autorun/Switch2Cuts.lua")
assert(frameCallback, "script must register a frame callback")
assert(logLines[1] and logLines[1]:find("START", 1, true), "script must log its start")

local ground = makeComponent({
  EnableTessellation = true,
  MaxDisplacementLength = 0.5,
  Wetness = 0.2,
  RainWeight = 0.3,
  RainPuddleRate = 0.1,
  RainPuddleRateMax = 0.5,
  WindRippleIntensity = 0.7,
})
local fur = makeComponent({
  GravityForce = 1.0,
  DirectWindForce = 0.4,
  ShellCountScale = 0.5,
})
local fallbackFur = makeComponent({
  GravityForce = 1.0,
  DirectWindForce = 0.4,
  ShellCountScale = 0.25,
}, { failingSetters = { GravityForce = true } })
local thinFur = makeComponent({
  GravityForce = 1.0,
  DirectWindForce = 0.0,
  ShellCountScale = 0.2,
}, { missingGetters = { DirectWindForce = true } })

componentsByType["via.landscape.Ground"] = { ground }
componentsByType["via.render.ShellFurMesh"] = { fur, fallbackFur, thinFur }

assert(ground.values.EnableTessellation == true, "scan must not run before the first frame")

frameCallback()

assert(ground.values.EnableTessellation == false)
assert(ground.values.MaxDisplacementLength == 0)
assert(ground.values.Wetness == 0)
assert(ground.values.RainWeight == 0)
assert(ground.values.RainPuddleRate == 0)
assert(ground.values.RainPuddleRateMax == 0)
assert(ground.values.WindRippleIntensity == 0)

assert(fur.values.GravityForce == 0)
assert(fur.values.DirectWindForce == 0)
assert(fur.values.ShellCountScale == 0.25)
assert(fallbackFur.values.GravityForce == 0, "field fallback must apply when the method setter fails")
assert(thinFur.values.ShellCountScale == 0.2, "shell count below the cap must not be raised")
assert(thinFur.values.DirectWindForce == 0.0)

local logText = table.concat(logLines)
assert(logText:find("GROUND ", 1, true), "ground change must be logged")
assert(logText:find("FUR ", 1, true), "fur change must be logged")
assert(logText:find("MISSING_TARGET DirectWindForce", 1, true), "missing getter must be logged once")
assert(logText:find("SCAN grounds=1 groundChanged=1 furs=3 furChanged=3", 1, true), "scan summary must be logged")

fur.values.GravityForce = 0.8
fur.values.DirectWindForce = 0.7
fur.values.ShellCountScale = 0.5
for _ = 1, 89 do frameCallback() end
assert(fur.values.GravityForce == 0.8, "reset values must stay until the setter runs again")

local function fireFurSetter(setterName, component)
  local hook = hooks[methodsByName[setterName]]
  assert(hook, "hook must install for " .. setterName)
  hook.pre({ [2] = component })
  hook.post(0)
end

fireFurSetter("set_GravityForce", fur)
fireFurSetter("set_DirectWindForce", fur)
fireFurSetter("set_ShellCountScale", fur)
assert(fur.values.GravityForce == 0, "setter hook must re-apply gravity force")
assert(fur.values.DirectWindForce == 0, "setter hook must re-apply direct wind force")
assert(fur.values.ShellCountScale == 0.25, "setter hook must re-apply the shell cap")

fireFurSetter("set_ShellCountScale", thinFur)
assert(thinFur.values.ShellCountScale == 0.2, "setter hook must not raise shell count below the cap")

local failingFur = makeComponent({
  GravityForce = 1.0,
  DirectWindForce = 0.2,
  ShellCountScale = 0.1,
}, { failingSetters = { GravityForce = true }, failingSetFields = { GravityForce = true } })
componentsByType["via.render.ShellFurMesh"] = { failingFur }
hooks[sceneLoadMethod].pre()
frameCallback()
assert(failingFur.values.GravityForce == 1.0, "failed writes must leave the value unchanged")
assert(failingFur.values.DirectWindForce == 0)
assert(table.concat(logLines):find("WRITE_FAILED GravityForce", 1, true), "failed write must be logged once")

fakeScene = nil
hooks[sceneLoadMethod].pre()
frameCallback()
fakeScene = {
  call = function(_, methodName, typeName)
    assert(methodName == "findComponents(System.Type)", methodName)
    assert(knownTypes[typeName], "unknown type: " .. tostring(typeName))

    return makeList(componentsByType[typeName])
  end,
}
knownTypes["via.render.ShellFurMesh"] = nil
componentsByType["via.landscape.Ground"] = {}
componentsByType["via.render.ShellFurMesh"] = {}
hooks[sceneLoadMethod].pre()
frameCallback()
assert(#logLines > 1, "script must keep logging after a missing scene or type")

io.open = originalOpen
print("switch 2 cuts ok")
