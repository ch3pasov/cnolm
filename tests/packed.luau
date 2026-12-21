-- Decode generated StringValue chunks in the command-line suites.
local fs=require("@lune/fs")
local serde=require("@lune/serde")
local index={}
local alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
for i=1,#alphabet do index[string.byte(alphabet,i)]=i-1 end
index[61]=0
local function b64(_,src)
	local n=buffer.len(src)
	local out=buffer.create(n/4*3-(if buffer.readu8(src,n-2)==61 then 2 elseif buffer.readu8(src,n-1)==61 then 1 else 0))
	for i=0,n-1,4 do
		local a,b,c,d=index[buffer.readu8(src,i)],index[buffer.readu8(src,i+1)],index[buffer.readu8(src,i+2)],index[buffer.readu8(src,i+3)]
		local s=i/4*3
		buffer.writeu8(out,s,a*4+bit32.rshift(b,4))
		if s+1<buffer.len(out) then buffer.writeu8(out,s+1,b*16+bit32.rshift(c,2)) end
		if s+2<buffer.len(out) then buffer.writeu8(out,s+2,c*64+d) end
	end
	return out
end

local Packed={b64=b64}
function Packed.raw(folder,manifest,name)
	local parts={}
	local spec=manifest[name]
	for i=1,spec.n do parts[i]=fs.readFile(folder.."/"..name.."_"..i..".txt") end
	local blob=b64(nil,buffer.fromstring(table.concat(parts)))
	local raw=buffer.fromstring(serde.decompress("zstd",buffer.tostring(blob)))
	assert(buffer.len(raw)==spec.bytes,name)
	return raw
end
return Packed
