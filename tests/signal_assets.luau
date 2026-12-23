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
local seen={}
for key,ref in refs do
	local asset=assert(Texture.assets[key])
	assert(asset.rgba==ref[3],"Stale image registration: "..key)
	for _,id in {asset.image,asset.decal} do
		assert(id>0 and id<2^53 and id%1==0 and not seen[id],"Repeated or invalid asset ID")
		seen[id]=true
	end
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
for key in Texture.assets do assert(refs[key],"Unreviewed fallback: "..key) end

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

-- Tomb Drive, impact. The picture moves inside the tube for half a
-- second. The aperture stays fixed, including across a change of lane.
local S=rb.UDim2.fromScale
local lane={ClipsDescendants=true}
local picture={Parent=lane,ZIndex=1}
local screen=tube.ride({root=lane,scene=picture},art.tracking(),art.matte(),1,ui)
local function near(a,b) assert(math.abs(a-b)<1e-5, tostring(a).." ~= "..tostring(b)) end
assert(screen.matte.Parent==lane)
assert(picture.ZIndex<screen.matte.ZIndex and screen.matte.ZIndex<1,"Keep the entire lives counter in front of the aperture")
assert(screen.tape.Parent==picture)
local trials=0
for _,layout in {{0,1},{0,.499},{.501,.499},{.704,.296},{0,1}} do
	local left,span=unpack(layout)
	lane.Position,lane.Size=S(left,0),S(span,1)
	for step=0,31 do
		local t=step/60
		local bleed,bend=folder.Tape.sample(t)
		picture.Position=S(if left==0 then folder.Tape.delay(bleed)/710 else 0,.05)
		screen:draw(true,rb.Vector2.new(710*span,400),bend,bleed,t)
		local m=screen.matte
		near(left+span*m.Position.X.Scale,0)
		near(span*m.Size.X.Scale,1)
		near(m.Position.Y.Scale,.05)
		near(m.Position.Y.Scale+m.Size.Y.Scale,.95)
		near(screen.tape.Position.Y.Scale,0)
		near(screen.tape.Size.Y.Scale,1)
		trials+=1
	end
	screen:draw(false,rb.Vector2.new(710*span,400),.2,0,1)
	assert(not screen.matte.Visible and not screen.tape.Visible)
end
assert(live.matte.Parent==view and live.matte.Size==S(1,1),"Story matte must cover the whole frame")
for _,available in {{},{mask=art.matte()},{field=art.tracking()}} do
	local fallback=tube.ride({root=lane,scene=picture},available.field,available.mask,1,ui)
	fallback:draw(true,rb.Vector2.new(710,400),.2,0,1)
	assert((fallback.matte~=nil)==(available.mask~=nil) and (fallback.tape~=nil)==(available.field~=nil))
	fallback:set(false)
	assert(not (fallback.matte and fallback.matte.Visible) and not (fallback.tape and fallback.tape.Visible))
end
print("Tube aperture anchored through impact, split and return to solo",trials)

-- Roblox links a Decal and an Image for each upload. Verify the exact Image
-- IDs observed in Creator Hub even if someone later edits both ID columns.
local requested={}
env.Instance={new=function(kind) assert(kind=="ImageLabel") return {} end}
env.Content.fromAssetId=function(id)
	table.insert(requested,id)
	return "image-"..string.format("%.0f",id)
end
local function client(universe,place)
	env.game.GameId,env.game.PlaceId=universe,place
	return luau.load(fs.readFile("src/Race/TapeArt.luau"),{environment=env})()
end
local universe,place=10792381597,94537388263215
local regular=client(universe,place)
local bank={signal=true,media={images={}},image=function(_,name) return "local-"..name end}
assert(regular.tracking(bank)=="local-Ride_tracking" and regular.matte(bank)=="local-Ride_matte")
assert(regular.raster()==refs.TapeField[3])
assert(regular.phone({},bank)[1].ImageContent==refs.TapeEdge[3])
assert(#requested==0,"Working devices must not depend on a network request")
local failures=0
folder.Media.image=function()
	failures+=1
	error("Local image memory limit")
end
bank.media.images={}
bank.image=folder.Media.image
for _,pair in {{0,0},{universe,place+1},{universe+1,place}} do
	local copy=client(pair[1],pair[2])
	assert(not pcall(copy.tracking) and copy.phone({},bank)==nil)
	assert(copy.restricted("TapeField")==nil and #requested==0,"Unexpected access outside CNOLM")
end
failures=0
local limited=client(universe,place)
assert(limited.restricted("TapeWords")==nil and limited.restricted("Unknown")==nil)
for _=1,3 do
	assert(limited.matte()=="image-92316015138455")
	assert(limited.tracking(bank)=="image-91583926938165")
	assert(limited.tracking()=="image-91583926938165")
	assert(limited.raster()=="image-116770665640948")
	local faces=limited.phone({},bank)
	assert(#faces==4)
	for _,face in faces do assert(face.ImageContent=="image-76910335025586") end
end
assert(#requested==4 and failures==4 and next(bank.media.images)==nil,"Keep URI content out of Media cleanup")
print("Four restricted image references, local fallback isolation and low-memory cache passed")
