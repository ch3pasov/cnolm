-- Local 22-tap responses for the UI and the two borders of the phone.
-- All four strips share one image in both lanes. Geometry, visibility,
-- perspective and the real-time keyboard layout stay live.
local Media=require(script.Parent.Media)
local SignalTexture=require(script.Parent.SignalTexture)
local Encoding=game:GetService("EncodingService")
local Art={}
local V,P,U=Vector3.new,Vector2.new,UDim2.fromOffset
local function image(media,name,w,h)
	if media.images[name] then return media.images[name] end
	local source=script.Parent:FindFirstChild(name)
	local raw
	if source then
		local stream=Encoding:Base64Decode(buffer.fromstring(source.Value))
		raw=Encoding:DecompressBuffer(stream,Enum.CompressionAlgorithm.Zstd)
	else
		-- A code-only place can produce the signal, never the original captions.
		local generate=assert(SignalTexture[name],"Missing tape art "..name)
		raw=generate()
	end
	assert(buffer.len(raw)==w*h*4,"Bad tape image "..name)
	local handle=Media.image(w,h,raw)
	media.images[name]=handle
	return handle
end
-- A single immutable field is shared by all cameras. Never upload or
-- reallocate a screen-sized image inside the render loop.
local shared={images={}}
-- URI content is not an EditableImage. Keep it out of Media:destroy(), and
-- never fetch private images in local files, copies or other experiences.
local fallback={}
function Art.restricted(name)
	if game.GameId~=10792381597 or game.PlaceId~=94537388263215 then return nil end
	local asset=SignalTexture.assets[name]
	if not asset then return nil end
	if not fallback[name] then fallback[name]=Content.fromAssetId(asset.image) end
	return fallback[name]
end
local function layer(name,loader,...)
	if fallback[name] then return fallback[name] end
	local ok,handle=pcall(loader,...)
	if ok then return Content.fromObject(handle) end
	local backup=Art.restricted(name)
	if backup then return backup end
	error(handle,0)
end
function Art.tracking(bank)
	if bank then return layer("Ride_tracking",bank.image,bank,"Ride_tracking") end
	return layer("Ride_tracking",image,shared,"Ride_tracking",128,2)
end
function Art.matte(bank)
	if bank then return layer("Ride_matte",bank.image,bank,"Ride_matte") end
	return layer("Ride_matte",image,shared,"Ride_matte",512,128)
end
function Art.raster()
	return layer("TapeField",image,shared,"TapeField",144,400)
end
function Art.words(bank)
	return image(bank.media,"TapeWords",768,472)
end

-- Camera space has the opposite horizontal axis to the glass UVs.
-- Include the rounded case only between its corner radii.
local bounds={
	{V(.516,1,.01),V(.516,-.986,.01)},
	{V(-.514,1,.01),V(-.514,-.986,.01)},
	{V(.46122,.796,0),V(.46122,-.796,0)},
	{V(-.46122,.796,0),V(-.46122,-.796,0)},
}
function Art.phone(parent,bank)
	if not bank.signal then return nil end
	local ok,surface=pcall(layer,"TapeEdge",image,bank.media,"TapeEdge",192,400)
	if not ok then return nil end
	local faces={}
	for i=1,4 do
		local f=Instance.new("ImageLabel")
		f.Name=if i<3 then "CaseSignal" else "GlassSignal"
		f.BackgroundTransparency=1
		f.ImageContent=surface
		f.ImageRectOffset=P((i-1)*24,0)
		f.ImageRectSize=P(24,400)
		f.ResampleMode=Enum.ResamplerMode.Pixelated
		f.AnchorPoint=P(.5,.5)
		f.ZIndex=3
		f.Visible=false
		f.Parent=parent
		faces[i]=f
	end
	return faces
end

function Art.follow(faces,center,view,camera,gesture,dark)
	if not faces then return end
	local dim=view.AbsoluteSize
	if not center or dim.Y<186 or center.Z>-.6 or math.abs(center.Y)>1.1 or center.ZVector.Z>-.8 then
		for _,f in faces do f.Visible=false end
		return
	end
	local scale=dim.Y*.5/math.tan(math.rad(camera.FieldOfView)*.5)
	local px=math.clamp(dim.Y/576,.6,2)
	local focus=math.clamp((-center.ZVector.Z-.8)*5,0,1)
	for i,f in faces do
		local a,b=center*bounds[i][1],center*bounds[i][2]
		local x,y=dim.X*.5-scale*a.X/a.Z,dim.Y*.5+scale*a.Y/a.Z
		local u,v=dim.X*.5-scale*b.X/b.Z,dim.Y*.5+scale*b.Y/b.Z
		local dx,dy=u-x,v-y
		local strength=(if i<3 then .69 else .48)*focus*(1-math.min(1,gesture*2))
		if strength<.02 or x<8 or u<8 or x>dim.X-16 or u>dim.X-16 or y<0 or v>dim.Y or dy<=0 then
			f.Visible=false
			continue
		end
		local length=math.sqrt(dx*dx+dy*dy)
		f.ImageRectOffset=P(((i-1)+(if dark then 4 else 0))*24,0)
		f.Size=U(24*px,length)
		f.Position=U((x+u)*.5+4*px*dy/length,(y+v)*.5-4*px*dx/length)
		f.Rotation=-math.deg(math.atan2(dx,dy))
		f.ImageTransparency=1-strength
		f.Visible=true
	end
end
return Art
