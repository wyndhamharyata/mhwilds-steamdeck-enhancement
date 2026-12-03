-- Sample the engine's SpeedTree LodBias every frame for 600 frames.
local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local definition = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not speedTree or not definition then return "unavailable" end

if _G.biasTrace2Recording then return "already recording" end
_G.biasTrace2Recording = true

local samples = {}
local app = sdk.get_native_singleton("via.Application")
local appType = sdk.find_type_definition("via.Application")

re.on_frame(function()
  if not _G.biasTrace2Recording then return end

  local seconds = sdk.call_native_func(app, appType, "get_ElapsedSecond()")
  local ok, bias = pcall(function()
    return sdk.call_native_func(speedTree, definition, "get_LodBias")
  end)

  samples[#samples + 1] = string.format("%.3f\t%s", seconds, ok and tostring(bias) or "ERR")
  if #samples < 600 then return end

  _G.biasTrace2Recording = false
  local file = io.open("bias_trace2.txt", "w")
  if file then
    file:write(table.concat(samples, "\n") .. "\n")
    file:close()
  end
end)

return "recording 600 frames to bias_trace2.txt"
