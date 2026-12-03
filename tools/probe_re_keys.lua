local out={}
for k,v in pairs(re) do out[#out+1]=k.."="..type(v) end
table.sort(out)
return table.concat(out,", ")
