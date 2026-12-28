local fs=require("@lune/fs")
local r=require("@lune/roblox")
local compile=require("@lune/luau").compile
local args=require("@lune/process").args
local path=args[1] or "build/CNOLM.rbxl"
local compact=args[3]=="compact"
local place=r.deserializePlace(fs.readFile(path))
local lighting=place:GetService("Lighting")
assert(r.serializeModel({lighting},true):find('<token name="Technology">1</token>',1,true))
local pack=place:GetService("ReplicatedStorage").Race.LocalData
assert(pack.Index:IsA("StringValue") and #pack.Index.Value>1024)
local race=pack.Parent
local preview=place:GetService("Workspace"):FindFirstChild("EditorPreview")
assert(preview and #preview:GetDescendants()>=120 and #preview:GetDescendants()<=1050,"Editor startup budget")
local coffin=assert(preview:FindFirstChild("Coffin"))
local pivot=coffin.PrimaryPart.CFrame
local gauges,rims=0,0
local Boost=require("../src/Race/Boost")
for _,p in coffin:GetChildren() do
	assert(p.Name~="Jet","Unexpected solid exhaust")
	local at=pivot:ToObjectSpace(p.CFrame)
	-- The complete rear trim ends at local Z = 0.99931. This also catches
	-- an unnamed extension, including one hidden only by Transparency.
	local back=at.Z+.5*(math.abs(at.RightVector.Z)*p.Size.X+math.abs(at.UpVector.Z)*p.Size.Y+math.abs(at.LookVector.Z)*p.Size.Z)
	assert(back<1.003,p.Name.." past rear trim: "..back)
	if p.Name=="TrailRim" then
		assert(p.Shape==r.Enum.PartType.Cylinder and math.abs(math.abs(at.X)-.1158)<.001)
		rims+=1
	elseif p.Name=="Gauge" then
		assert(p.Shape==r.Enum.PartType.Cylinder and at.RightVector.Z<-.98)
		for _,charge in {0,.25,.5} do
			local frame,size=Boost.gauge(at,p.Size,charge,true)
			local fixed=frame.Position-frame.RightVector*size.X*.5
			assert((fixed-r.Vector3.new(math.sign(at.X)*.2607,.02324,.74334)).Magnitude<.001)
			assert(math.abs(size.X-.95686*2*charge)<.001)
		end
		gauges+=1
	end
end
assert(gauges==2 and rims==2,"Editor coffin needs two side gauges and two rear rims")
assert(not place:FindFirstChild("LocalLab",true))
local gui=place:GetService("StarterGui")
assert(gui.ScreenOrientation==r.Enum.ScreenOrientation.LandscapeSensor)
local content=race.StoryData
local index=require("@lune/serde").decode("json",content.Index.Value)
assert(#index.catalog.levels==9 and #index.catalog.doors==9 and #index.catalog.rides==2)
assert(#index.catalog.portrait==3 and #index.catalog.land==3)
for i=1,3 do assert(index["Hero"..i.."Lite"].joints.Head and index["Walk"..i].count>1) end
assert(index.catalog.ending.frames[4]==510 and index.EndRig1.width==30 and #index.Tally.surfaces==13)
assert(race:GetAttribute("Compact")==(if compact then true else nil))
if compact then
	local json=require("@lune/serde")
	local title=json.decode("json",race.TitleData.Index.Value)
	local localInfo=json.decode("json",pack.Index.Value)
	assert(not index.Hero1 and not index.Hero2 and not index.Hero3)
	assert(not localInfo.models.Road1 and not localInfo.models.Scenery)
	assert(localInfo.models.Goal_Iphone and localInfo.textures.Ride_tinderCap)
	assert(title.compact.spin==96 and title.spin59.bytes==8*96*96*4)
	-- Exact authored race geometry and maps. Only texture payloads may vary.
	for _,file in fs.readDir("src/Race/RaceData") do
		local key=file:match("^(race%d+_%d+)%.txt$")
		if key then assert(race.RaceData[key].Value==fs.readFile("src/Race/RaceData/"..file),file) end
	end
else
	for _,name in {"BarTones","IdleShadows","TapeField","TapeEdge","TapeWords"} do
		assert(race[name].Value==fs.readFile("src/Race/"..name..".txt"),name)
	end
	for _,entry in fs.readDir("src/Race/StoryData") do
		local stem=entry:match("^(.+)%.txt$")
		if stem then assert(content[stem].Value==fs.readFile("src/Race/StoryData/"..entry),entry) end
	end
end
local player=place:GetService("StarterPlayer").StarterPlayerScripts.Ride
local scripts=place:GetService("ServerScriptService")
assert(scripts.LocalArcade.Source==fs.readFile("src/LocalArcade.server.luau"))
assert(scripts.Online:IsA("Folder") and not race:FindFirstChild("Online"))
for _,file in fs.readDir("src/Online") do
	local name=assert(file:match("^([%w_]+)%.luau$"))
	assert(scripts.Online[name]:IsA("ModuleScript") and scripts.Online[name].Source==fs.readFile("src/Online/"..file))
end
assert(not player.Source:find("LocalLab",1,true))
assert(race:GetAttribute("NativeMix")==(if args[2]=="mix" then 3 else nil))
assert(place:GetService("StarterPlayer").StarterPlayerScripts.Ride.Source==fs.readFile("src/Ride.client.luau"))
local source=require("../src/Race/BodyData").lighting
assert(math.abs(lighting.Brightness-source.intensity)<.001)
for _,entry in if compact then {"Crash.txt"} else fs.readDir("src/Race/LocalData") do
	local stem=string.match(entry,"^(.+)%.txt$")
	if stem then assert(pack[stem].Value==fs.readFile("src/Race/LocalData/"..entry),entry) end
end
for _,entry in fs.readDir("src/Race") do
	local stem=string.match(entry,"^(.+)%.luau$")
	if stem then assert(race[stem].Source==fs.readFile("src/Race/"..entry),entry) end
end
local n=0
for _,v in place:GetDescendants() do
	if v:IsA("LuaSourceContainer") then compile(v.Source) n+=1 end
end
assert(n>=8)
print(n,"scripts compiled")
