-- Verify per-frame enforcement: an outside writer sets 3, then we read on the next frame.
local speedTree = sdk.get_native_singleton("via.speedtree.SpeedTreeMasterInstance")
local definition = sdk.find_type_definition("via.speedtree.SpeedTreeMasterInstance")
if not speedTree or not definition then return "unavailable" end

sdk.call_native_func(speedTree, definition, "set_LodBias", 3)

local function read()
  local ok, bias = pcall(function()
    return sdk.call_native_func(speedTree, definition, "get_LodBias")
  end)
  return ok and tostring(bias) or "error"
end

local immediate = read()

re.on_frame(function()
  local file = io.open("force_check.txt", "w")
  if file then
    file:write("immediate=" .. immediate .. " nextFrame=" .. read() .. "\n")
    file:close()
  end
end)

return "wrote 3, immediate=" .. immediate .. "; next frame result in force_check.txt"
