-- Bake a non-interactive editor view. The same generator runs in each game viewport.
local fs=require("@lune/fs")
local r=require("@lune/roblox")
local process=require("@lune/process")
local Road=require("../src/Race/Road")
local Art=require("../src/Race/Art")
local PartRoad=require("../src/Race/PartRoad")
local road=Road.new(require("../src/Race/Purgatory"))
local path=process.args[1] or "build/CNOLM.rbxl"
local built=process.exec("rojo",{"build","-o",path})
assert(built.ok,built.stderr)
local dm=r.deserializePlace(fs.readFile(path))
local world=dm:GetService("Workspace")
local preview=r.Instance.new("Model")
preview.Name="EditorPreview"
preview.Parent=world
-- The server discards this preview as soon as a client starts. Include
-- only the nearby strip and props actually visible in the opening shot.
local display=PartRoad.new(PartRoad.layout(road))
local focus=115
display:draw(preview,focus,15,107,true)
for _,item in road.items do
	if item.s>focus-15 and item.s<focus+107 then Art.item(item).Parent=preview end
end
local camera=r.Instance.new("Camera")
camera.Name="Camera"
local f=road:at(focus)
local floor,normal=Road.surface(f,-.85,0)
local at=floor+normal*.29
local pose=Road.lookAt(at,at+f.f,normal)
local coffin=Art.coffin(1,false)
for _,p in coffin:GetChildren() do
	p.CFrame=pose*p.CFrame
	p.CastShadow=true
end
coffin.Parent=preview
camera.CFrame=Road.lookAt(at-f.f*4.3+f.u*2.36+f.r*1.25,at+f.f*4.1+f.r*.32,f.u)
camera.Focus=r.CFrame.new(at)
camera.FieldOfView=62
camera.Parent=world
world.CurrentCamera=camera
local light=dm:GetService("Lighting")
-- Write the property even when the serializer considers Voxel its default.
light.Technology=r.Enum.Technology.Voxel
local source=require("../src/Race/BodyData").lighting
local a=source.ambient
light.Ambient=r.Color3.new(a,a,a)
light.OutdoorAmbient=light.Ambient
light.Brightness=source.intensity
light.ClockTime=15.9
light.FogEnd=147
light.FogColor=r.Color3.fromRGB(247,186,221)
fs.writeFile(path,r.serializePlace(dm))
print("Built",path,#preview:GetDescendants(),"preview objects")
