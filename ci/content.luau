-- Run only in full.py's isolated worktree. The donor place is read as data.
-- Only names in the locked manifest may cross from it. Its game code, editor
-- preview and scripts elsewhere in the tree are never copied or executed.
local fs=require("@lune/fs")
local r=require("@lune/roblox")
local serde=require("@lune/serde")
local args=require("@lune/process").args
local extract=args[1]=="extract"
assert(extract or args[1]=="verify")
local place=r.deserializePlace(fs.readFile(args[2]))
local store=place:GetService("ReplicatedStorage")
local race=assert(store:FindFirstChild("Race"),"Missing ReplicatedStorage.Race")
assert(not race:GetAttribute("Compact"),"A full content donor is required")
local files=serde.decode("json",fs.readFile("ci/content.lock.json"))
local seen={}
local count,bytes=0,0
local function child(parent,name)
	local value=parent:FindFirstChild(name)
	assert(value,"Missing "..parent.Name.."/"..name)
	return value
end
for file,entry in files do
	local dir,base=file:match("^([%w_]+)/([%w_]+%.%w+)$")
	local root=if dir then child(race,dir) else race
	local name,ext=(base or file):match("^([%w_]+)%.(%w+)$")
	assert(name and (ext=="luau" or ext=="txt"),file)
	local obj=child(root,name)
	assert(obj.ClassName==(if ext=="luau" then "ModuleScript" else "StringValue"),"Wrong type: "..file)
	local data=if ext=="luau" then obj.Source else obj.Value
	assert(#data==entry[1] and serde.hash("sha256",data)==entry[2],"Content mismatch: "..file)
	local path="src/Race/"..file
	if extract then
		assert(not fs.isFile(path),"Content collides with source: "..file)
		fs.writeFile(path,data)
	else
		assert(fs.readFile(path)==data,"Changed after serialization: "..file)
	end
	seen[obj]=true
	bytes+=#data
	count+=1
end
print(if extract then "Recovered" else "Verified",count,"local inputs,",bytes,"bytes")
if extract then return end

-- The playable edition must have exactly the reviewed entry points and code.
assert(not race:GetAttribute("NativeMix"),"Expected the portable score")
assert(not store:FindFirstChild("CNOLMRelease"),"Unexpected test release marker")
local function program(obj,kind,path)
	assert(obj.ClassName==kind and obj.Source==fs.readFile(path),"Source mismatch: "..path)
	if kind~="ModuleScript" then assert(not obj.Disabled,"Disabled "..path) end
	seen[obj]=true
end
program(place:GetService("ServerScriptService").LocalArcade,"Script","src/LocalArcade.server.luau")
local online=child(place:GetService("ServerScriptService"),"Online")
assert(online.ClassName=="Folder")
for _,file in fs.readDir("src/Online") do
	local name=assert(file:match("^([%w_]+)%.luau$"))
	program(child(online,name),"ModuleScript","src/Online/"..file)
end
program(place:GetService("StarterPlayer").StarterPlayerScripts.Ride,"LocalScript","src/Ride.client.luau")
for _,file in fs.readDir("src/Race") do
	local name=file:match("^([%w_]+)%.luau$")
	if name and not files[file] then program(child(race,name),"ModuleScript","src/Race/"..file) end
end
for _,obj in place:GetDescendants() do
	if obj:IsA("LuaSourceContainer") or obj:IsA("StringValue") then
		assert(seen[obj],"Unreviewed object: "..obj:GetFullName())
	end
end
local catalog=serde.decode("json",race.StoryData.Index.Value).catalog
local courses=serde.decode("json",race.RaceData.Index.Value)
assert(#catalog.levels==9 and #catalog.doors==9)
for i=0,8 do assert(courses["race"..i],"Missing track "..i) end
print("Verified both entry points, all runtime sources, story and 9 courses")
