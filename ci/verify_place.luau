-- Validate the binary handed to the publishing job, not a Rojo source map.
local fs=require("@lune/fs")
local api=require("@lune/roblox")
local luau=require("@lune/luau")
local args=require("@lune/process").args
local dm=api.deserializePlace(fs.readFile("CNOLM.rbxl"))
local store=dm:GetService("ReplicatedStorage")
local server=dm:GetService("ServerScriptService")
local starter=dm:GetService("StarterPlayer").StarterPlayerScripts
local archive=dm:GetService("ServerStorage").Preservation
local marker=store.CNOLMRelease
assert(marker.Value==args[1] and marker:GetAttribute("Fingerprint")==args[2])
assert(marker:GetAttribute("Profile")=="range")
assert(server.LocalArcade:IsA("Script") and not server.LocalArcade.Disabled)
assert(starter.RangeClient:IsA("LocalScript") and not starter.RangeClient.Disabled)
assert(archive.Ride:IsA("LocalScript"))
local expected={
	[server.LocalArcade]="LocalArcade.server.luau",
	[starter.RangeClient]="RangeClient.client.luau",
	[archive.Ride]="Ride.client.luau",
}
for _,filename in fs.readDir("Race") do
	local name=assert(filename:match("^([%w_]+)%.luau$"))
	local obj=store.Race:FindFirstChild(name)
	assert(obj and obj:IsA("ModuleScript"),"Missing module "..name)
	expected[obj]="Race/"..filename
end
local scripts=0
for _,obj in dm:GetDescendants() do
	if obj:IsA("LuaSourceContainer") then
		local path=assert(expected[obj],"Unexpected executable: "..obj.Name)
		assert(obj.Source==fs.readFile(path),path)
		luau.compile(obj.Source)
		expected[obj]=nil
		scripts+=1
	elseif obj:IsA("ValueBase") or obj:IsA("BasePart") or obj:IsA("Sound") or obj:IsA("Decal")
		or obj:IsA("SurfaceAppearance") or obj:IsA("Animation") then
		assert(obj==marker,"Unexpected content: "..obj.Name)
	end
end
assert(next(expected)==nil and scripts>=150)
print("Artifact check",scripts,"sources matched, private range only")
