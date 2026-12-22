-- Reference hashes are over uncompressed RGBA including fully transparent
-- pixels. The same test works in a checkout with no game data.
local serde=require("@lune/serde")
local fs=require("@lune/fs")
local luau=require("@lune/luau")
local Texture=require("../src/Race/SignalTexture")
local Packed=require("./packed")
local refs={
	Ride_matte={512,128,"9b0d9fa49890364e746e51dca9bbf56bd6d6ed4f272642e69a7847ed999ac549","StoryData/Ride_matte_1"},
	Ride_tracking={128,2,"4adbb6c78561d9511a4f87232de51796fecfc788393020d18c1316d8a7cea30c","StoryData/Ride_tracking_1"},
	TapeEdge={192,400,"e771982b5aa1d03c7e09d46a3a0782e5e60f53ba34ef2c37cf1902dbfaad9095","TapeEdge"},
	TapeField={144,400,"9b48f3a39f951a5d406db9880b34e813dec04556531dc3d1890d054c90743213","TapeField"},
}
local bytes=0
for key,ref in refs do
	local buf,w,h=Texture[key]()
	assert(w==ref[1] and h==ref[2] and buffer.len(buf)==w*h*4,key)
	local raw=buffer.tostring(buf)
	assert(serde.hash("sha256",raw)==ref[3],key.." changed")
	local path="src/Race/"..ref[4]..".txt"
	if fs.isFile(path) then
		local decoded=Packed.b64(nil,buffer.fromstring(fs.readFile(path)))
		assert(serde.decompress("zstd",buffer.tostring(decoded))==raw,key.." differs from local file")
	end
	bytes+=#raw
end

local rb=require("@lune/roblox")
local alloc=0
local folder={
	FindFirstChild=function() return nil end,
	Media={image=function(w,h,raw)
		assert(buffer.len(raw)==w*h*4)
		alloc+=1
		return serde.hash("sha256",buffer.tostring(raw))
	end},
	SignalTexture=Texture,
}
local env={script={Parent=folder},require=function(obj) return obj end,
	game={GetService=function(_,name) assert(name=="EncodingService") return {} end},
	Content={fromObject=function(v) return v end},
	Vector3=rb.Vector3,Vector2=rb.Vector2,UDim2=rb.UDim2}
local art=luau.load(fs.readFile("src/Race/TapeArt.luau"),{environment=env})()
for _=1,4 do
	assert(art.tracking()==refs.Ride_tracking[3])
	assert(art.matte()==refs.Ride_matte[3])
	assert(art.raster()==refs.TapeField[3])
end
assert(alloc==3,"Images should be shared across drivers and restarts")
assert(not pcall(art.words,{media={images={}}}),"Captions must be supplied by the local bank")
folder.TapeArt=art
folder.Tape=require("../src/Race/Tape")
env.Color3,env.Enum=rb.Color3,rb.Enum
local tube=luau.load(fs.readFile("src/Race/TubeFrame.luau"),{environment=env})()
local function ui(_,parent,props)
	props.Parent=parent
	props.AbsoluteSize=rb.Vector2.new(640,360)
	props.FindFirstAncestorOfClass=function() return nil end
	return props
end
local view={}
local live=tube.tracking(view,art.tracking(),1,ui,8)
live:mask(view,art.matte(),ui,9)
local empty=tube.tracking(view,nil,1,ui,8)
for i=0,60 do
	local t=i/60
	local bleed,bend=folder.Tape.sample(t)
	local dim=rb.Vector2.new(640,360)
	live:draw(true,dim,bend,bleed,t)
	empty:draw(true,dim,bend,bleed,t)
	assert(live.tape.Visible and live.matte.Visible and #live.edges==4)
	assert(live.visibleLines<=12 and not empty.tape and not empty.matte)
end
assert(alloc==3 and live.field.ImageContent==refs.TapeField[3])
print("Signal textures: 4 exact masks,",bytes,"RGBA bytes, cached across restarts")
