local items=_G.lodTestComponents or {}
local out={}
for _,item in ipairs(items) do
  pcall(function() item.component:call("set_LodLevel", item.before) end)
  local ok,v=pcall(function() return item.component:call("get_LodLevel") end)
  out[#out+1]=tostring(ok and v or "err")
end
return "restored "..#items.." -> "..table.concat(out,",")
