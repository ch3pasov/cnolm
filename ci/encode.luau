-- Offline only. Consume the already verified, generated data tables.
-- Sort keys to produce identical bytes across runs and machines.
local fs=require("@lune/fs")
local serde=require("@lune/serde")
local decode=require("../delivery/Decode")

local function ordered(a,b)
	if type(a)==type(b) then return a<b end
	return type(a)=="number"
end
local function write(raw,v)
	local t=typeof(v)
	if t=="boolean" then table.insert(raw,if v then "\1" else "\0")
	elseif t=="number" then table.insert(raw,string.pack("<I1d",2,v))
	elseif t=="string" then table.insert(raw,string.pack("<I1s4",3,v))
	elseif t=="CFrame" then table.insert(raw,string.pack("<I1ffffffffffff",4,v:GetComponents()))
	else
		assert(t=="table","Unsupported type "..t)
		local keys={}
		for k in v do
			assert(type(k)=="number" or type(k)=="string")
			table.insert(keys,k)
		end
		table.sort(keys,ordered)
		table.insert(raw,string.pack("<I1I4",5,#keys))
		for _,k in keys do write(raw,k) write(raw,v[k]) end
	end
end
local function encode(v)
	local raw={"CNM1"}
	write(raw,v)
	return table.concat(raw)
end

local n,bytes=0,0
for file,item in serde.decode("json",fs.readFile("ci/content.lock.json")) do
	if file:sub(-5)~=".luau" then continue end
	local path="src/Race/"..file
	local src=fs.readFile(path)
	assert(#src==item[1] and serde.hash("sha256",src)==item[2],file)
	local value=require("../"..path:sub(1,-6))
	local packed=encode(value)
	assert(encode(decode.bytes(packed))==packed,"Round trip drift: "..file)
	fs.writeFile("encoded/"..file:gsub("/","__")..".bin",packed)
	n+=1
	bytes+=#packed
end
print(n,"typed data modules round-tripped exactly,",bytes,"bytes")
