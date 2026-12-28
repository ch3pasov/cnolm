-- Validate the binary handed to the publishing job, not a Rojo source map.
local fs=require("@lune/fs")
local api=require("@lune/roblox")
local luau=require("@lune/luau")
local args=require("@lune/process").args
local dm=api.deserializePlace(fs.readFile("CNOLM.rbxl"))
local linked=args[3]=="linked"
assert(linked or args[3]=="range")
local store=dm:GetService("ReplicatedStorage")
local server=dm:GetService("ServerScriptService")
local private=dm:GetService("ServerStorage")
local player=dm:GetService("StarterPlayer")
local starter=player.StarterPlayerScripts
local marker=store.CNOLMRelease
assert(marker.Value==args[1] and marker:GetAttribute("Fingerprint")==args[2])
assert(marker:GetAttribute("Profile")==args[3])
assert(server.LocalArcade:IsA("Script") and not server.LocalArcade.Disabled)
local expected={[server.LocalArcade]="LocalArcade.server.luau"}
local structure={[store]=true,[server]=true,[private]=true,[player]=true,[starter]=true,
	[marker]=true,[dm:GetService("Workspace")]=true}
local function modules(folder,path)
	assert(folder.ClassName=="Folder")
	structure[folder]=true
	for _,file in fs.readDir(path) do
		local full=path.."/"..file
		if fs.isDir(full) then
			modules(folder[file],full)
		else
			local name=assert(file:match("^([%w_]+)%.luau$"))
			assert(folder[name].ClassName=="ModuleScript")
			expected[folder[name]]=full
		end
	end
end
if linked then
	local first=dm:GetService("ReplicatedFirst")
	assert(first.Boot.ClassName=="LocalScript" and not first.Boot.Disabled)
	structure[first]=true
	expected[first.Boot]="Boot.client.luau"
	assert(not store:FindFirstChild("Race"))
	assert(starter.Ride.ClassName=="LocalScript" and not starter.Ride.Disabled)
	expected[starter.Ride]="Ride.client.luau"
	modules(private.Race,"Race")
	modules(server.Online,"Online")
	local loader=server.Content
	assert(loader.ClassName=="Folder" and loader.Load.ClassName=="Script" and not loader.Load.Disabled)
	structure[loader]=true
	expected[loader.Load]="Server/Load.server.luau"
	for _,name in {"Mount","TapeSign","Versions"} do
		assert(loader[name].ClassName=="ModuleScript")
		expected[loader[name]]="Server/"..name..".luau"
	end
else
	assert(starter.RangeClient.ClassName=="LocalScript" and not starter.RangeClient.Disabled)
	expected[starter.RangeClient]="RangeClient.client.luau"
	assert(private.Preservation.ClassName=="Folder" and private.Preservation.Ride.ClassName=="LocalScript")
	structure[private.Preservation]=true
	expected[private.Preservation.Ride]="Ride.client.luau"
	modules(store.Race,"Race")
end
local scripts=0
for _,obj in dm:GetDescendants() do
	if obj:IsA("LuaSourceContainer") then
		local path=assert(expected[obj],"Unexpected executable: "..obj.Name)
		assert(obj.Source==fs.readFile(path),path)
		luau.compile(obj.Source)
		expected[obj]=nil
		scripts+=1
	else
		assert(structure[obj],"Unexpected object: "..obj:GetFullName())
	end
end
assert(next(expected)==nil and scripts>=150)
print("Artifact check",scripts,"sources matched, code only,",args[3])
