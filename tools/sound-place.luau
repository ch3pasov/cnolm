-- Derive the Mac launcher's local sound mix from the already checked place.
local fs=require("@lune/fs")
local r=require("@lune/roblox")
local args=require("@lune/process").args
local p=r.deserializePlace(fs.readFile(args[1]))
local race=p:GetService("ReplicatedStorage").Race
assert(race:GetAttribute("NativeMix")==nil)
race:SetAttribute("NativeMix",3)
fs.writeFile(args[2],r.serializePlace(p))
local copy=r.deserializePlace(fs.readFile(args[2]))
assert(copy:GetService("ReplicatedStorage").Race:GetAttribute("NativeMix")==3)
assert(#p:GetDescendants()==#copy:GetDescendants())
print("PASS Separate local mix flag. Primary place keeps the standalone score.")
