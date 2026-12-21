-- Serialize and reopen every private bank in a temporary local directory.
-- Use the same mount and module reader as the Roblox client/server.
local fs=require("@lune/fs")
local rb=require("@lune/roblox")
local serde=require("@lune/serde")
local Mount=require("../delivery/Mount")
local Decode=require("../delivery/Decode")
local Packed=require("../tests/packed")
local function hash(text) return serde.hash("sha256",text) end

local spec=serde.decode("json",fs.readFile("layout.json"))
local place=rb.deserializePlace(fs.readFile("CNOLM.rbxl"))
local race=place:GetService("ServerStorage").Race
local function node(key)
	local base=race
	for _,name in string.split(key:match("^(.+)%.%w+$"),"/") do
		base=assert(base:FindFirstChild(name),"No object for "..key)
	end
	return base
end
local function equal(a,b)
	assert(typeof(a)==typeof(b),"Different data type")
	if type(a)~="table" then assert(a==b,"Value changed in transit") return end
	for k,v in a do equal(v,b[k]) end
	for k in b do assert(a[k]~=nil) end
end
local codec={Base64Decode=Packed.b64}
local total=0
for _,entry in spec.packs do
	local model=rb.Instance.new("Model")
	model.Name="CNOLM_"..entry.name
	local directory="pages/"..entry.name
	local children=fs.readDir(directory)
	table.sort(children)
	for _,filename in children do
		local piece=rb.Instance.new("StringValue")
		piece.Name=filename
		piece.Value=fs.readFile(directory.."/"..filename)
		piece.Parent=model
	end
	local output="models/"..entry.name..".rbxm"
	fs.writeFile(output,rb.serializeModel({model}))
	model:Destroy()
	local reopened=rb.deserializeModel(fs.readFile(output))
	assert(#reopened==1)
	local pages=Mount.add(race,reopened[1],entry,hash)
	reopened[1]:Destroy()
	total+=pages
	print(entry.name,pages,"pages verified")
end
local data=serde.decode("json",fs.readFile("ci/content.lock.json"))
local modules,strings=0,0
for key in data do
	local obj=node(key)
	if key:sub(-5)==".luau" then
		local n=assert(spec.modules[key])
		assert(obj.ClassName=="ModuleScript" and #obj:GetChildren()==n,key)
		local source=require("../src/Race/"..key:sub(1,-6))
		equal(Decode.module(obj,n,codec),source)
		modules+=1
	else
		assert(obj.ClassName=="StringValue" and obj.Value==fs.readFile("src/Race/"..key),key)
		strings+=1
	end
end
-- Save no assembled copy. This exercise never imports an external model or
-- contacts a server. The archived single-file place has its own independent checks.
print(total,"pages,",modules,"exact tables/scalars,",strings,"original text values restored")
