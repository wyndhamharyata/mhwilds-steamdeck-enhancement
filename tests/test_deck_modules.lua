-- Stub-runtime smoke test: entry wiring, module init order, frame and scene-load fan-out, reset.
local projectRoot = arg and arg[1] or "."

local frameHandlers, entryHandlers, resetHandlers, drawHandlers, hooks = {}, {}, {}, {}, {}

local function stubMethod()
  local method = {}
  function method.call() return os.clock() * 10000000 end
  function method:get_name() return "stub" end
  function method:get_num_params() return 0 end
  function method:is_static() return false end
  function method:get_data() return 0 end

  return method
end

local stubType = {}
function stubType:get_method() return stubMethod() end
function stubType:get_methods() return {} end
function stubType:get_fields() return {} end
function stubType:get_full_name() return "stub.Type" end

sdk = {
  PreHookResult = { SKIP_ORIGINAL = 1 },
  find_type_definition = function() return stubType end,
  get_native_singleton = function() return nil end,
  get_managed_singleton = function() return nil end,
  call_native_func = function() return nil end,
  typeof = function() return {} end,
  to_managed_object = function() return nil end,
  to_int64 = function() return 0 end,
  get_primary_camera = function() return nil end,
  hook = function(_, pre, post)
    hooks[#hooks + 1] = { pre = pre, post = post }

    return #hooks
  end,
}

re = {
  on_frame = function(handler) frameHandlers[#frameHandlers + 1] = handler end,
  on_application_entry = function(_, handler) entryHandlers[#entryHandlers + 1] = handler end,
  on_script_reset = function(handler) resetHandlers[#resetHandlers + 1] = handler end,
  on_draw_ui = function(handler) drawHandlers[#drawHandlers + 1] = handler end,
}

json = {
  load_file = function() return { ResolutionLog = false } end,
  dump_file = function() end,
}

imgui = {
  tree_node = function() return true end,
  tree_pop = function() end,
  checkbox = function(_, value) return false, value end,
  slider_int = function(_, value) return false, value end,
  text = function() end,
}

local nativeRequire = require
require = function(name)
  local path = projectRoot .. "/autorun/" .. name .. ".lua"
  local file = io.open(path, "r")
  if not file then return nativeRequire(name) end

  file:close()

  return dofile(path)
end

-- REFramework auto-runs every autorun file standalone before the entry requires them.
-- Standalone module instances must stay inert until init.
for _, moduleName in ipairs({ "DeckResolution", "DeckRender", "DeckCulling", "DeckLights", "DeckEnemies", "DeckDither", "DeckOverlay" }) do
  dofile(projectRoot .. "/autorun/" .. moduleName .. ".lua")
end
for _, handler in ipairs(frameHandlers) do handler() end

dofile(projectRoot .. "/autorun/SteamDeckEnhancement.lua")

local function pump(frames)
  for _ = 1, frames do
    for _, handler in ipairs(frameHandlers) do handler() end
    for _, handler in ipairs(entryHandlers) do handler() end
  end
end

pump(3)
assert(#hooks >= 2, "scene-load and enemy hooks installed")
for _, hook in ipairs(hooks) do
  if hook.pre then pcall(hook.pre, { nil, 0, 0 }) end
end
pump(3)
for _, handler in ipairs(resetHandlers) do handler() end
pump(1)
for _, handler in ipairs(drawHandlers) do handler() end

print("deck modules ok")