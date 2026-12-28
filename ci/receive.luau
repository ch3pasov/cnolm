-- Read a full local place and transplant only the runtime from a verified
-- GitHub snapshot. Never require downloaded modules on the host machine.
local fs=require("@lune/fs")
local api=require("@lune/roblox")
local compile=require("@lune/luau").compile
local serde=require("@lune/serde")
local args=require("@lune/process").args
local bytes=fs.readFile(args[1])
local dm=api.deserializePlace(bytes)
local locked=serde.decode("json",fs.readFile("ci/content.lock.json"))
local race=dm:GetService("ReplicatedStorage").Race
assert(not race:GetAttribute("Compact") and not race:GetAttribute("NativeMix"),"Choose the full standalone place")
local changed,deleted,added,total=0,0,0,0
local function set(obj,path,class)
	assert(obj.ClassName==class and #obj:GetChildren()==0,path)
	local code=fs.readFile(path)
	compile(code)
	if obj.Source~=code then
		obj.Source=code
		changed+=1
	end
	total+=1
end
set(dm:GetService("StarterPlayer").StarterPlayerScripts.Ride,"src/Ride.client.luau","LocalScript")
local server=dm:GetService("ServerScriptService")
set(server.LocalArcade,"src/LocalArcade.server.luau","Script")
-- An older campaign donor may predate online play. Keep its assets,
-- but install the reviewed server code in a server-only container.
local online=server:FindFirstChild("Online")
if not online then
	online=api.Instance.new("Folder")
	online.Name="Online"
	online.Parent=server
end
assert(online:IsA("Folder"))
for _,item in online:GetChildren() do
	assert(item:IsA("ModuleScript") and item.Name:match("^[%w_]+$") and #item:GetChildren()==0)
	if not fs.isFile("src/Online/"..item.Name..".luau") then item:Destroy() deleted+=1 end
end
for _,file in fs.readDir("src/Online") do
	local name=assert(file:match("^([%w_]+)%.luau$"))
	local v=online:FindFirstChild(name)
	if not v then
		v=api.Instance.new("ModuleScript")
		v.Name=name
		v.Parent=online
		added+=1
	end
	set(v,"src/Online/"..file,"ModuleScript")
end
-- Data modules remain byte-for-byte local. A removed runtime module must
-- not survive solely because it existed in an older donor.
for _,v in race:GetChildren() do
	if not v:IsA("ModuleScript") then continue end
	local name=v.Name..".luau"
	assert(name:match("^[%w_]+%.luau$") and #v:GetChildren()==0,name)
	if not locked[name] and not fs.isFile("src/Race/"..name) then
		v:Destroy()
		deleted+=1
	end
end
for _,file in fs.readDir("src/Race") do
	local name=file:match("^([%w_]+)%.luau$")
	if not name or locked[file] then continue end
	local v=race:FindFirstChild(name)
	if not v then
		v=api.Instance.new("ModuleScript")
		v.Name=name
		v.Parent=race
		added+=1
	end
	set(v,"src/Race/"..file,"ModuleScript")
end
assert(total==tonumber(args[2]),"Incomplete source snapshot")
local same=changed+added+deleted==0
fs.writeFile("CNOLM.rbxl",if same then bytes else api.serializePlace(dm))
print("Runtime scripts",total,"updated",changed,"added",added,"removed",deleted)
