-- Typed values only. The content models contain no scripts or source text.
-- A module is decoded once on first require, as in the local build.
local C=(if game then CFrame else require("@lune/roblox").CFrame).new
local Decode={}
local function read(src,offset,depth)
	assert(depth<48,"Content is nested too deeply")
	local tag=string.byte(src,offset)
	offset+=1
	if tag==0 then return false,offset end
	if tag==1 then return true,offset end
	if tag==2 then return string.unpack("<d",src,offset) end
	if tag==3 then return string.unpack("<s4",src,offset) end
	if tag==4 then
		local x,y,z,a,b,c,d,e,f,g,h,i,nextAt=string.unpack("<ffffffffffff",src,offset)
		return C(x,y,z,a,b,c,d,e,f,g,h,i),nextAt
	end
	assert(tag==5,"Invalid content value")
	local n,at=string.unpack("<I4",src,offset)
	assert(n<=100000 and n<=(#src-at+1)/2,"Invalid table length")
	local result={}
	for _=1,n do
		local k,v
		k,at=read(src,at,depth+1)
		assert((type(k)=="string" or type(k)=="number") and result[k]==nil,"Invalid key")
		v,at=read(src,at,depth+1)
		result[k]=v
	end
	return result,at
end
function Decode.bytes(src)
	assert(src:sub(1,4)=="CNM1" and #src<=2000000,"Bad content format")
	local result,last=read(src,5,0)
	assert(last==#src+1,"Trailing content")
	return result
end
function Decode.module(owner,n,encoding)
	local codec=encoding or game:GetService("EncodingService")
	local out=table.create(n)
	for i=1,n do
		local item=assert(owner:FindFirstChild("Page"..i),"Missing data page")
		out[i]=buffer.tostring(codec:Base64Decode(buffer.fromstring(item.Value)))
	end
	return Decode.bytes(table.concat(out))
end
return Decode
