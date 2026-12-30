-- Share actor meshes across races. Only the selected course keeps live geometry.
local AssetService=game:GetService("AssetService")
local Encoding=game:GetService("EncodingService")
local Http=game:GetService("HttpService")
local Skin=require(script.Parent.Skin)
local DancerView=require(script.Parent.DancerView)
local Cool=require(script.Parent.Cool)
local Figure=require(script.Parent.FigureLight)
local DancerCast=require(script.Parent.DancerCast)
local Marble=require(script.Parent.Marble)
local RoadCoat=require(script.Parent.RoadCoat)
local Smoke=require(script.Parent.Smoke)
local Finish=require(script.Parent.Finish)
local Meter=require(script.Parent.Meter)
local stonePixels
local skins={{},{},{},{}}
local Local={}
local parts,images,sources={},{},{}
local materials={}
-- Keep immutable RGBA for the three late-bound finish surfaces. A long
-- course can evict even a valid EditableImage from a ViewportFrame.
local finishMaps={}
local paper={
	Ride_tinderCap=Color3.fromRGB(185,230,254),
	Ride_IphoneGoalMat=Color3.fromRGB(240,211,238),
	WinKey=Color3.fromRGB(251,240,231),
}
local daylight={}
local shaded=false
local wakePending=false
local ripple,rotor,padData,PadLight,portalData,PortalLight,CheckpointLight
local makeSkin,usingOriginal
local white=Color3.new(1,1,1)
local state="cold"
local V,C=Vector3.new,CFrame.new
local function decode()
	local folder=script.Parent:WaitForChild("LocalData")
	local info=Http:JSONDecode(folder:WaitForChild("Index").Value)
	local pieces=table.create(info.pieces)
	for i=1,info.pieces do
		pieces[i]=folder:WaitForChild(string.format("p%03d",i-1)).Value
	end
	local data=Encoding:DecompressBuffer(Encoding:Base64Decode(buffer.fromstring(table.concat(pieces))),Enum.CompressionAlgorithm.Zstd)
	assert(buffer.len(data)==info.bytes,"Bad local pack length")
	local raw=Encoding:Base64Decode(buffer.fromstring(folder:WaitForChild("Crash").Value))
	local crash=Http:JSONDecode(buffer.tostring(Encoding:DecompressBuffer(raw,Enum.CompressionAlgorithm.Zstd)))
	return info,data,crash,Encoding:Base64Decode(buffer.fromstring(crash.buffer))
end

-- Buildings and power lines repeat the same corners across many faces.
-- Share each independent attribute by its exact packed value. A vertex on
-- a hard edge still has separate face normals and UVs on its two sides.
local city={
	Scene_nightBuilding=true,Scene_nightBuildingAlt=true,
	Scene_powerLine1=true,Scene_slime=true,
}
-- The pole is a smooth five-sided cylinder. Unity normalizes the
-- interpolated normal *before* evaluating the narrow white rim. Evaluating
-- just at the corners makes the rim span the full width of the pole.
-- Split in the direction of changing normal, on the original planes.
local function shaft(mesh,vertices,normals,colors,flat,sides)
	local edges,directions={},{}
	local function trace(a,b)
		local key=math.min(a,b)*65536+math.max(a,b)
		local edge=edges[key]
		if not edge then
			local lo,hi=math.min(a,b),math.max(a,b)
			edge={[0]=lo,[sides]=hi}
			local p,q=mesh:GetPosition(vertices[lo]),mesh:GetPosition(vertices[hi])
			local u,v=mesh:GetNormal(normals[lo]),mesh:GetNormal(normals[hi])
			for k=1,sides-1 do
				local j=#vertices+1
				vertices[j]=mesh:AddVertex(p:Lerp(q,k/sides))
				local normal=u:Lerp(v,k/sides).Unit
				if not directions[normal] then directions[normal]=mesh:AddNormal(normal) end
				normals[j]=directions[normal]
				colors[j]=mesh:AddColor(white,1)
				edge[k]=j
			end
			edges[key]=edge
		end
		return edge
	end
	local uv={flat,flat,flat}
	local function add(a,b,c)
		local face=mesh:AddTriangle(vertices[a],vertices[b],vertices[c])
		mesh:SetFaceNormals(face,{normals[a],normals[b],normals[c]})
		mesh:SetFaceUVs(face,uv)
		mesh:SetFaceColors(face,{colors[a],colors[b],colors[c]})
	end
	return function(a,b,c)
		local u,v,w=mesh:GetNormal(normals[a]),mesh:GetNormal(normals[b]),mesh:GetNormal(normals[c])
		if u:Dot(v)>.999 then a,b,c=c,a,b
		elseif u:Dot(w)>.999 then a,b,c=b,c,a
		else assert(v:Dot(w)>.999,"Unexpected smooth tower seam") end
		local lhs,rhs=trace(a,b),trace(a,c)
		local i,j=a,a
		for k=1,sides do
			local x=lhs[if a<b then k else sides-k]
			local y=rhs[if a<c then k else sides-k]
			add(i,x,y)
			if i~=j then add(i,y,j) end
			i,j=x,y
		end
	end
end

local StaticMesh=require(script.Parent.StaticMesh)
local function topology(desc,data,dynamic,paint,rigid)
	if desc.staticKey then
		local saved=StaticMesh.get(desc.staticKey)
		if saved then return nil,saved end
	end
	local mesh=assert(AssetService:CreateEditableMesh(),"Mesh memory limit at "..desc.name)
	table.insert(sources,mesh)
	local vertices,uvs,normals=table.create(desc.nv),table.create(desc.nv),table.create(desc.nv)
	local at=desc.offset
	local float=buffer.readf32
	local hands=paint and desc.name=="skeletonArm"
	local ground=paint and not hands
	local no=if not paint and (desc.name=="skeletonArm" or desc.name=="boostPad") then nil else desc.normals
	local rgb=desc.rgb
	local hasShade=dynamic or rgb or desc.shade or hands
	local signed=buffer.readi8
	local useUV=desc.texture or desc.name=="Scene_ChestPokeTru" or desc.name=="skyShape" or desc.name=="lambert1" or desc.name=="GateWall" or desc.name=="IphoneGoalMat"
	-- An unassigned channel gets one default ID for every vertex. One
	-- shared value preserves the exact white / zero defaults and avoids
	-- several thousand unused editable attributes per reflected part.
	local refined=dynamic=="rig" and Local.metal and Local.metal.materials[desc.name] and images[desc.texture]
	if refined then useUV=false end
	local neutral=not hasShade and not ground and mesh:AddColor(white,1)
	local flat=not useUV and mesh:AddUV(Vector2.zero)
	local palette,colors={},{}
	local cut=rgb and desc.cull and desc.name:sub(1,8)=="TrackMat"
	-- Text, emblems and rigid shells keep independent auto-normal handles
	-- at hard edges. Only their coincident positions and UVs are shared.
	-- Never weld a skin, a cutting surface, the wave grid or a live portal.
	local pole=dynamic and desc.name=="Scene_powerLine1" and no and rgb and not useUV
	local compact=rigid or pole or ((city[desc.name] or cut) and no and not dynamic)
	-- The sky has duplicate seam vertices from an unused UV channel.
	-- Its shader depends on the exact position and packed normal. Keep
	-- separate vertices at hard edges, and every animation handle.
	local sky=dynamic and not useUV and no and desc.name=="Scene_skyShape"
	local shareDirection=compact or sky or (dynamic and desc.name=="Scene_powerLine1")
	local points,directions,coords={},{},{}
	-- Cloud faces form one continuous, pre-lit sky. Give all four
	-- sides the same normal so the track sun can't reveal cube seams.
	local lightingNormal=if dynamic=="rig" then mesh:AddNormal(V(0,1,0))
		elseif desc.name:match("^Cloud%d$") then mesh:AddNormal(-V(0,1,0))
		elseif desc.lightingNormal then mesh:AddNormal(V(unpack(desc.lightingNormal)).Unit) else nil
	local keyOf=buffer.readstring
	local steel=desc.steel
	if steel and desc.indirect then steel:occlusion(data,desc.indirect,desc.nv) end
	for i=1,desc.nv do
		if steel then steel.points[i]=V(float(data,at),float(data,at+4),float(data,at+8)) end
		if sky then
			local sample=keyOf(data,at,12)..keyOf(data,no,3)
			local j=points[sample]
			if j then
				vertices[i],normals[i],colors[i]=vertices[j],normals[j],colors[j]
				at+=20
				no+=3
				continue
			end
			points[sample]=i
		end
		local vertex=compact and keyOf(data,at,12)
		if vertex and points[vertex] then
			vertices[i]=points[vertex]
		else
			vertices[i]=mesh:AddVertex(V(float(data,at),float(data,at+4),float(data,at+8)))
			if vertex then points[vertex]=vertices[i] end
		end
		if lightingNormal then
			normals[i]=lightingNormal
		elseif no then
			local key=shareDirection and keyOf(data,no,3)
			if key and directions[key] then
				normals[i]=directions[key]
			else
				local nd=V(signed(data,no),signed(data,no+1),signed(data,no+2))
				if nd.Magnitude>.01 then
					if desc.matte and nd.Z>100 then nd=V(.933,-.345,.10) end
					normals[i]=mesh:AddNormal(nd.Unit)
					if key then directions[key]=normals[i] end
				else normals[i]=mesh:AddNormal() end
			end
			no+=3
		else normals[i]=mesh:AddNormal() end
		if useUV then
			local key=compact and keyOf(data,at+12,8)
			if ground or steel then
				uvs[i]=Vector2.new(float(data,at+12),float(data,at+16))
			elseif key and coords[key] then
				uvs[i]=coords[key]
			else
				uvs[i]=mesh:AddUV(Vector2.new(float(data,at+12),float(data,at+16)))
				if key then coords[key]=uvs[i] end
			end
		end
		if hands then
			-- Each connected side has its own six UVs and one common ramp choice.
			colors[i]=if (i-1)%6==0 then mesh:AddColor(white,1) else colors[i-1]
		elseif dynamic then
			-- A deforming body needs independent colour IDs, even at UV seams.
			colors[i]=mesh:AddColor(if dynamic=="rig" or desc.figure or desc.marble or desc.occlusion then Color3.new((i%256)/255,math.floor(i/256)/255,0) else white,1)
		elseif rgb then
			-- Streamed surfaces use one quantised RGB triplet per vertex.
			-- The palette is shared by all faces with the same irradiance.
			local r,g,b=buffer.readu8(data,rgb),buffer.readu8(data,rgb+1),buffer.readu8(data,rgb+2)
			local key=r*4096+g*64+b
			if not palette[key] then palette[key]=mesh:AddColor(Color3.new(r/63,g/63,b/63),1) end
			colors[i]=palette[key]
			rgb+=3
		elseif desc.shade then
			local key=buffer.readu8(data,desc.shade+i-1)
			local value=key/63
			if not palette[key] then palette[key]=mesh:AddColor(Color3.new(value,value,value),1) end
			colors[i]=palette[key]
		end
		at+=20
	end
	if refined then
		Skin.refine(desc,data,mesh,vertices,normals,colors,flat,refined)
		if desc.originalFaces then refined=nil end
	end
	local index=buffer.readu16
	local smooth=if dynamic and desc.name=="Scene_powerLine1" and desc.reach
		then shaft(mesh,vertices,normals,colors,flat,desc.rimSteps or 5) else nil
	for i=1,if refined then 0 else desc.nf do
		local a,b,c=index(data,at)+1,index(data,at+2)+1,index(data,at+4)+1
		if smooth and (i-1)%240<35 then
			smooth(a,b,c)
			at+=6
			continue
		end
		local face=mesh:AddTriangle(vertices[a],vertices[b],vertices[c])
		mesh:SetFaceNormals(face,{normals[a],normals[b],normals[c]})
		if ground then
			local color=mesh:AddColor(white,1)
			mesh:SetFaceColors(face,{color,color,color})
			mesh:SetFaceUVs(face,{mesh:AddUV(uvs[a]),mesh:AddUV(uvs[b]),mesh:AddUV(uvs[c])})
		elseif steel then steel:face(mesh,face,uvs,a,b,c)
		elseif useUV then mesh:SetFaceUVs(face,{uvs[a],uvs[b],uvs[c]})
		else mesh:SetFaceUVs(face,{flat,flat,flat}) end
		if hasShade then mesh:SetFaceColors(face,{colors[a],colors[b],colors[c]})
		elseif neutral then mesh:SetFaceColors(face,{neutral,neutral,neutral}) end
		at+=6
	end
	-- AddVertex initially creates its own normal, colour and UV. Most are
	-- superseded by the original per-corner attributes. Do not keep the
	-- orphaned sets in every copy and every fixed city mesh.
	mesh:RemoveUnused()
	if desc.staticKey then
		local saved=StaticMesh.save(desc.staticKey,mesh)
		if saved then
			table.remove(sources)
			mesh:Destroy()
			return nil,saved
		end
	end
	-- Retain compact immutable topology. The large editable builder lives for one part.
	local fixed=assert(AssetService:CreateEditableMeshAsync(Content.fromObject(mesh),{FixedSize=true}),desc.name)
	mesh:Destroy()
	sources[#sources]=fixed
	if steel then steel:seal(fixed) end
	return fixed
end
local function makeMesh(desc,data,dynamic,paint,rigid,template)
	local fixed,saved
	if template then
		fixed=assert(AssetService:CreateEditableMeshAsync(Content.fromObject(template),{FixedSize=true}),desc.name)
		table.insert(sources,fixed)
	else fixed,saved=topology(desc,data,dynamic,paint,rigid) end
	if desc.shade then
		-- A fixed mesh can reorder attribute IDs. Cache its own palette,
		-- then keep neutral vertex colour until the player enters the ride.
		local values={}
		for _,id in fixed:GetColors() do
			values[id]=fixed:GetColor(id)
			fixed:SetColor(id,white)
		end
		daylight[fixed]=values
	end
	local part=AssetService:CreateMeshPartAsync(saved or Content.fromObject(fixed),{CollisionFidelity=Enum.CollisionFidelity.Box})
	part.Name=desc.name
	part.Anchored=true
	part.CanCollide=false
	part.CanTouch=false
	part.CanQuery=false
	part.CastShadow=false
	-- The car and camera can pass inside pPipe1. Unity's Gold pass
	-- culls its reverse faces, including the inner lip of the tube.
	if not desc.cull then pcall(function() part.DoubleSided=true end) end
	part.Material=Enum.Material.SmoothPlastic
	if desc.texture then
		part.TextureContent=Content.fromObject(images[desc.texture])
		materials[part]=desc.texture
	end
	local col=desc.color
	part.Color=Color3.new(col[1],col[2],col[3])
	-- Roblox samples the RGB even under fully transparent texels in the
	-- opaque pass. Keep the original RGBA, including soft bone edges.
	part.Transparency=if desc.name=="skeletonArm" then .001 else 1-col[4]
	part.CFrame=C(unpack(desc.center))
	if desc.frame then part.CFrame=C(unpack(desc.frame))*part.CFrame end
	return part,fixed
end

local function load(streaming)
	local function shared(id)
		return not streaming or not (id:find("TrackMat") or id:find("CityBG") or id=="cityTopDown" or id:find("CloudWall"))
	end
	local info,data,crash,fragments=decode()
	if info.metal and script.Parent.TokenView then
		Local.metal=require(script.Parent.TokenView).load(info,data,sources)
		if streaming and script.Parent.VehicleLight then
			require(script.Parent.VehicleLight).load(Local.metal,info,data,sources)
			if script.Parent.CheckpointLight then
				CheckpointLight=require(script.Parent.CheckpointLight)
				CheckpointLight.load(Local.metal,info,data,sources)
			end
		end
	end
	-- Keep only these two tiny slices for differently oriented sockets.
	-- A single unlit animated pair remains available under memory pressure.
	padData={}
	for _,desc in info.models.Pad_Boost do
		local copy=table.clone(desc)
		copy.offset,copy.normals=0,desc.normals-desc.offset
		local buf=buffer.create(copy.normals+3*desc.nv)
		buffer.copy(buf,0,data,desc.offset,buffer.len(buf))
		table.insert(padData,{desc=copy,data=buf})
	end
	for _,desc in info.models.Orb_Checkpoint do
		if desc.name~="portal" then continue end
		local copy=table.clone(desc)
		local buf=buffer.create(20*desc.nv+6*desc.nf)
		buffer.copy(buf,0,data,desc.offset,buffer.len(buf))
		copy.offset=0
		portalData={desc=copy,data=buf}
	end
	local function texture(id,t)
		local size=Vector2.new(t[2],t[3])
		local raw=buffer.create(t[2]*t[3]*4)
		buffer.copy(raw,0,data,t[1],buffer.len(raw))
		if paper[id] then
			finishMaps[id]={size=size,data=raw}
			-- A finish on the horizon only needs a coloured silhouette.
			if streaming and id~="WinKey" then return end
		end
		local image=assert(AssetService:CreateEditableImage({Size=size}),"Texture memory limit")
		images[id]=image
		if id=="StoneMarble" then stonePixels=raw end
		image:WritePixelsBuffer(Vector2.zero,size,raw)
	end
	for id,t in info.textures do
		if not id:match("^Ride_") and shared(id) then texture(id,t) end
	end
	-- The ten score digits use the HUD outlines again on the last life.
	-- Undo the cropped HUD scale and its slight vertical projection shear.
	-- Keep the original depth of the flat glyphs to avoid zero-size parts.
	local digits={}
	local glyphScale=1/.4247268
	local function build(name,model,stream,player)
		local static=name=="Coffin_PLAYER" or name=="Juice_Like" or name=="DoubleCollectible_Repost"
			or name=="ExtraLife_Heart" or name=="Orb_Checkpoint" or name=="Goal_Iphone"
			or name=="WinText" or name=="WinKey" or name=="WinPad" or name=="Tombstone" or name=="Continue"
		parts[name]={}
		for index,desc in model do
			if name=="Continue" and parts.Tombstone and desc.name:match("^Score%d$") then
				local digit=digits[desc.name:sub(6)]:Clone()
				digit.Name=desc.name
				digit.Size*=glyphScale
				digit.CFrame=C(unpack(desc.center))
				table.insert(parts[name],digit)
				continue
			end
			local rigid=static and desc.name~="tinderCap" and desc.name~="portal"
			-- Score glyphs, signs and the unlit fallback shells only move
			-- as whole parts. Free their editable allocations for the live
			-- views. Keep every UV animation, palette swap and skinned rig.
			if streaming and not player and not desc.shade and desc.name~="tinderCap"
				and desc.name~="skeletonArm" and desc.name~="portal" then
				desc.staticKey="Ride/"..name.."/"..index
			end
			local part,mesh=makeMesh(desc,stream,if player and crash.surface then "rig" else false,false,rigid)
			if name=="Tombstone" and desc.name:match("^Digit%d$") then digits[desc.name:sub(6)]=part end
			table.insert(parts[name],part)
			if name=="Pad_Boost" and desc.name=="skeletonArm" then
				-- All pads begin together. Cache the final mesh's actual vertex
				-- IDs after the fixed-size conversion, independent of their order.
				local rest={}
				for _,id in mesh:GetVertices() do rest[id]=mesh:GetPosition(id) end
				rotor={mesh=mesh,rest=rest,time=0}
			end
			if desc.name=="tinderCap" then
				-- An incompatible vertex layout should only disable the waves.
				local ok,grid=pcall(Finish.bind,mesh)
				if ok then ripple=grid else warn("CNOLM | static phone",grid) end
			end
			if player then
				table.insert(skins[player],Skin.bind(mesh,desc,stream,crash.weights[desc.name],crash.surface and crash.surface[desc.name],crash.bind and crash.bind[desc.name]))
			end
		end
	end
	-- If a device runs out of editable memory, keep its already loaded course.
	local function optional(name,model,stream,player)
		local keep=#sources
		local ok,err=pcall(build,name,model,stream,player)
		if not ok then
			for _,part in parts[name] do materials[part]=nil part:Destroy() end
			parts[name]=nil
			if player then table.clear(skins[player]) end
			while #sources>keep do table.remove(sources):Destroy() end
			warn("CNOLM | "..name.." fallback: "..tostring(err))
		end
		return ok
	end
	for name,model in info.models do
		if streaming and (name:match("^Road%d") or name=="Scenery") then continue end
		if name=="WinKey" or name=="WinPad" or name=="WinText" or name=="Continue" then continue end
		if name~="Skeleton_PLAYER" and name~="CoffinBoostVisual" and name~="Tombstone" and name~="GateWall" then build(name,model,data) end
	end
	local first=optional("Skeleton_PLAYER",info.models.Skeleton_PLAYER,data,1)
	if streaming and Local.metal and first then
		-- Keep the authored skin (about 32 KiB), never the level buffer.
		-- At split resolution keep the original triangles on the body.
		-- The face still has the finer light grid.
		local model={}
		local size=0
		for _,desc in info.models.Skeleton_PLAYER do
			local copy=table.clone(desc)
			copy.offset,copy.midpoints,copy.grain=size,nil,nil
			size+=20*desc.nv+6*desc.nf
			table.insert(model,copy)
		end
		local stream=buffer.create(size)
		for i,desc in info.models.Skeleton_PLAYER do
			buffer.copy(stream,model[i].offset,data,desc.offset,20*desc.nv+6*desc.nf)
		end
		usingOriginal=false
		makeSkin=function(original)
			for _,desc in model do desc.originalFaces=original and desc.name=="skeletonBody" end
			return optional("Skeleton_PLAYER",model,stream,1)
		end
	end
	-- Reserve the cutter first. Retain the source cut for a broken
	-- hull outside its capacity, including low-memory devices.
	local shards=streaming and script.Parent.Splinters and require(script.Parent.Splinters)
	if shards then shards.prepare(1) end
	optional("Debris",crash.pieces,fragments)
	if first and (not streaming or not Local.metal) then
		optional("Skeleton2",info.models.Skeleton_PLAYER,data,2)
	end
	optional("CoffinBoostVisual",info.models.CoffinBoostVisual,data)
	optional("Tombstone",info.models.Tombstone,data)
	optional("GateWall",info.models.GateWall,data)
	for _,name in {"WinText","WinKey","WinPad","Continue"} do
		if info.models[name] then optional(name,info.models[name],data) end
	end
	-- Build one untouched copy before the heavy level geometry. Every
	-- socket still has its own colours, UVs, depth map and per-view lighting.
	-- Creating a variable-size mesh per socket can exceed the temporary
	-- memory budget in the second view of Snake City.
	if streaming then
		local function prime(source,paint)
			local mark=#sources
			local ok,mesh=pcall(topology,source.desc,source.data,not paint,paint)
			if ok then source.template=mesh
			else
				for i=#sources,mark+1,-1 do sources[i]:Destroy() sources[i]=nil end
			end
		end
		for _,source in padData do prime(source,true) end
		if portalData then prime(portalData,false) end
	end
	-- Live impacts use the reusable cutter and only need one fallback.
	-- The three historical cuts are still available in the static viewer.
	if not streaming and parts.Debris then
		for i,model in crash.alternatives or {} do
			optional("Debris"..(i+1),model,fragments)
		end
	end
	-- Only the weights, normals and bind matrices are needed on a swap.
	crash.buffer,crash.alternatives,crash.pieces=nil,nil,nil
	for id,t in info.textures do
		if id:match("^Ride_") and shared(id) then pcall(texture,id,t) end
	end
end

-- Both players share the fixed meshes, and switch scenes together.
function Local.lighting(active)
	if state~="ready" or active==shaded then return end
	shaded=active
	for mesh,values in daylight do
		for id,color in values do mesh:SetColor(id,if active then color else white) end
	end
end

-- In Studio an EditableImage unused for a while can come back black on a
-- ViewportFrame, even when ReadPixelsBuffer still returns the original pixels.
-- Refresh handles only between scenes, after both old views have been released.
local function renew(old,palette)
	local size=old.Size
	local data=old:ReadPixelsBuffer(Vector2.zero,size)
	if palette then
		-- Build this view's two swirl maps just once on entering range.
		for i=0,buffer.len(data)-4,4 do
			buffer.writeu32(data,i,palette[buffer.readu8(data,i+3)])
		end
	end
	local image=AssetService:CreateEditableImage({Size=size})
	if not image then return nil end
	image:WritePixelsBuffer(Vector2.zero,size,data)
	return image
end

-- Props far down the course can spend most of a minute off screen. Studio
-- sometimes discards their image on the GPU while retaining all CPU pixels.
-- Visible copies are identical across cameras, including each portal's
-- two palettes. Hold one fresh copy per source until the last view hides it.
local visibleMaps={}
function Local.visibleTexture(entry,visible)
	if visible then
		if entry.visible then return end
		entry.visible=true
		local source=entry.part.TextureContent
		if not source.Object then return end
		local shared=visibleMaps[source.Object]
		if not shared then
			local ok,fresh=pcall(renew,source.Object,entry.palette)
			if not ok or not fresh then return end
			shared={refs=0,map=fresh}
			visibleMaps[source.Object]=shared
		end
		shared.refs+=1
		entry.original,entry.texture=source,shared
		entry.part.TextureContent=Content.fromObject(shared.map)
	else
		entry.visible=false
		if entry.texture then
			entry.part.TextureContent=entry.original
			local shared=entry.texture
			shared.refs-=1
			if shared.refs==0 then
				visibleMaps[entry.original.Object]=nil
				shared.map:Destroy()
			end
			entry.texture,entry.original=nil,nil
		end
	end
end
-- phase 0 = far, 1 = approach, 2 = victory. Use separate handles for
-- approach and victory so even a player waiting near the goal gets a fresh
-- upload. Share one handle between split views until the last one leaves.
function Local.finishTexture(entry,phase)
	if entry.phase==phase then return end
	local p,key=entry.part,entry.key
	local source=finishMaps[key]
	p.TextureContent=Content.none
	if entry.map then
		local map=entry.map
		map.refs-=1
		if map.refs==0 then
			source[entry.phase]=nil
			map.image:Destroy()
		end
		entry.map=nil
	end
	entry.phase=phase
	p.Color=paper[key]
	if phase==0 or not source then return end
	local map=source[phase]
	if not map then
		local image
		local ok=pcall(function()
			image=AssetService:CreateEditableImage({Size=source.size})
			if image then image:WritePixelsBuffer(Vector2.zero,source.size,source.data) end
		end)
		if not ok or not image then
			if image then image:Destroy() end
			return
		end
		map={image=image,refs=0}
		source[phase]=map
	end
	map.refs+=1
	entry.map=map
	p.TextureContent=Content.fromObject(map.image)
	p.Color=white
end

function Local.refresh(only)
	if state~="ready" then return 0 end
	local n=0
	for key,old in images do
		if only and not only[key] then continue end
		local ok,image=pcall(renew,old)
		if ok and image then
			images[key]=image
			for part,id in materials do
				if id==key then part.TextureContent=Content.fromObject(image) end
			end
			old:Destroy()
			n+=1
		end
	end
	return n
end

local originalMap={tinderCap="phoneScreen",portal="portalSwirl",CityBG="cityTopDown"}
function Local.rideTexture(part,active,variant)
	local name=part.Name
	local id=if active then "Ride_"..(variant or name) else originalMap[name] or name
	if images[id] then part.TextureContent=Content.fromObject(images[id])
	elseif name=="skyShape" or name=="lambert1" or name=="IphoneGoalMat" then part.TextureContent=Content.none end
end

function Local.image(name)
	return if images[name] then Content.fromObject(images[name]) else nil
end

-- BoostPad.Update rotates Transform 1868 around its own X, inside 1594.
-- The holder compresses Z. The correct world transform of the exported
-- points is S Rx(-angle) S^-1 after reflection from Unity to Roblox.
local flat=.6499646902084351/1.1461130380630493
function Local.turnPads(time)
	if not rotor or rotor.time==time then return end
	local angle=math.rad(230)*time
	local c,s=math.cos(angle),math.sin(angle)
	local sy,sz=s/flat,s*flat
	for id,p in rotor.rest do
		rotor.mesh:SetPosition(id,V(p.X,p.Y*c+p.Z*sy,p.Z*c-p.Y*sz))
	end
	rotor.time=time
end

function Local.waves(heights,frame)
	if ripple then Finish.paint(ripple,heights,frame) end
end
function Local.available(key)
	return parts[key]~=nil
end

function Local.skinKey(id,viewer)
	if viewer==2 and parts["SkeletonMirror"..id] then return "SkeletonMirror"..id end
	return if id==2 then "Skeleton2" else "Skeleton_PLAYER"
end
function Local.pose(id,rig,view,camera,position,road,viewer)
	local sun=view and -view.LightDirection.Unit
	local mirror=viewer==2 and parts["SkeletonMirror"..id]~=nil
	if road and road.sharedFinish then
		if viewer~=id then return end
	elseif viewer==2 and not mirror and Local.metal then return end
	for _,skin in skins[if mirror then id+2 else id] do
		Skin.pose(skin,rig,sun,camera,position,view,road,Local.metal)
	end
end

local bank,current
function Local.exhaust()
	return current and current.jet
end
local function discard(after)
	while #sources>after do
		local mesh=table.remove(sources)
		daylight[mesh]=nil
		mesh:Destroy()
	end
end
local function forget(name)
	if not parts[name] then return end
	for _,part in parts[name] do materials[part]=nil part:Destroy() end
	parts[name]=nil
end
function Local.unload(returningToMenu)
	-- Keep a usable pool warm on the menu. A failed pool was already
	-- released, so allow a fresh attempt when the player starts again.
	if returningToMenu and state=="ready" and current then wakePending=true end
	if returningToMenu and (state=="retry" or state=="fallback") then state="cold" end
	if not current then return end
	-- The per-layer lookup tables are shared across both views. Keep
	-- only the compact probe for courses that are no longer on screen.
	local light=Local.metal and Local.metal.lights[current.level]
	if light then light.texels=nil end
	for _,name in current.groups do forget(name) end
	discard(current.base)
	if current.skins then
		for i=2,4 do table.clear(skins[i]) end
	end
	if script.Parent.Splinters then require(script.Parent.Splinters).trim() end
	for id in current.maps do
		images[id]:Destroy()
		images[id]=nil
	end
	current=nil
end

-- A return to character selection needs the room, three full rigs and a
-- hand. Release the race pool here, but keep it across retries and stages.
-- Call only after both views and their visible texture handles are gone.
function Local.release()
	Local.unload()
	if script.Parent.Splinters then require(script.Parent.Splinters).trim(true) end
	for name in parts do forget(name) end
	discard(0)
	for _,image in images do image:Destroy() end
	for _,map in visibleMaps do map.map:Destroy() end
	for _,record in finishMaps do
		for i=1,2 do if record[i] then record[i].image:Destroy() end end
	end
	for _,pool in skins do table.clear(pool) end
	table.clear(images)
	table.clear(visibleMaps)
	table.clear(finishMaps)
	table.clear(materials)
	table.clear(daylight)
	if bank then bank:destroy() bank=nil end
	ripple,rotor,padData,portalData,stonePixels=nil,nil,nil,nil,nil
	makeSkin,usingOriginal,Local.metal=nil,nil,nil
	shaded=false
	wakePending=false
	state="cold"
end

-- A pad's time and directional depth map are global. Its screen-space
-- ramp and Fresnel term need a different set of colour handles per camera.
local function addPad(active,name,field)
	local pad={key=name,field=field}
	local keep=#sources
	parts[name]={}
	local ok,err=pcall(function()
		for _,source in padData do
			local part,mesh=makeMesh(source.desc,source.data,false,true,nil,source.template)
			table.insert(parts[name],part)
			PadLight.bind(pad,part,mesh,part.Name=="skeletonArm")
		end
	end)
	if not ok then
		forget(name)
		discard(keep)
		warn("CNOLM | shared animated pad",err)
		return nil
	end
	table.insert(active.groups,name)
	return pad
end

local function loadPads(active,road,maps,stream,offset)
	if not road.items then return end
	PadLight=PadLight or require(script.Parent.PadLight)
	active.pads,active.padFields={},{}
	local owners=if road.views==2 then require(script.Parent.Detail).padSlots(road.items) else {}
	local slots={}
	for index,item in road.items do
		if item.kind~=3 then continue end
		local field
		for _,map in maps or {} do
			if map[1]==index then field=PadLight.depth(map,stream,offset) break end
		end
		local slot=owners[index] or index
		local pad=slots[slot] or addPad(active,"BoostSocket"..slot,field)
		if not pad then break end
		slots[slot]=pad
		active.pads[index]=pad
		active.padFields[index]=field
	end
end
function Local.padKey(index,viewer)
	local pad=current and current.pads and current.pads[index]
	if not pad then return "Pad_Boost" end
	if viewer~=2 then return pad.key end
	if not pad.second and not current.sharePads then
		pad.second=addPad(current,pad.key.."_2",pad.field)
		if not pad.second then current.sharePads=true end
	end
	return if pad.second then pad.second.key else pad.key
end
function Local.lightPad(index,item,time,cam,sun,factor,viewer)
	local pad=current and current.pads and current.pads[index]
	if pad and viewer==2 then pad=pad.second or pad end
	if not pad then Local.turnPads(time) return end
	if pad.socket~=index then
		-- The same handles may now light a different socket. Even a
		-- rewind to the same time needs a new shadow field and pose.
		pad.socket,pad.field=index,current.padFields[index]
		pad.time,pad.distance,pad.next,pad.last=nil,nil,nil,nil
	end
	PadLight.draw(pad,item,time,cam,sun,factor)
end
-- Each player has a separate eye-space depth pass and independent alpha
-- handles. Material maps and all the ivory parts can still be shared.
local function portalPart(index,viewer,source)
	local gate=current and current.gates and current.gates[index]
	if not gate or gate.failed then return source end
	local loaded=gate.views[viewer]
	if loaded then return loaded.part end
	local keep=#sources
	local part
	local ok,state=pcall(function()
		local mesh
		part,mesh=makeMesh(portalData.desc,portalData.data,true,nil,nil,portalData.template)
		return PortalLight.bind(mesh,part.Position,gate.field)
	end)
	if not ok then
		if part then materials[part]=nil part:Destroy() end
		discard(keep)
		gate.failed=true
		warn("CNOLM | shared checkpoint",state)
		return source
	end
	local key="Swirl"..index.."_"..viewer
	parts[key]={part}
	table.insert(current.groups,key)
	gate.views[viewer]={part=part,state=state}
	return part
end
-- Each active socket can have its own ambient and directional light.
-- Keep fixed meshes with the course, shared across retries and respawns.
local function checkpointPart(index,viewer,source,shape)
	local gate=current.gates and current.gates[index]
	if not gate or gate.static then return source end
	gate.shell=gate.shell or {}
	local slots=gate.shell[viewer] or {}
	gate.shell[viewer]=slots
	local found=slots[source.Name]
	if found then return found.part end
	local slot=CheckpointLight.create(shape,source,Local.metal.lights[current.level],current.sun)
	if not slot then gate.static=true return source end
	slots[source.Name]=slot
	table.insert(sources,slot.mesh)
	local key="Frame"..index.."_"..viewer.."_"..source.Name
	parts[key]={slot.part}
	table.insert(current.groups,key)
	return slot.part
end
function Local.checkpoint(index,viewer)
	local gate=current and current.gates and current.gates[index]
	return gate and gate.shell and gate.shell[viewer]
end
function Local.gateLight(index,viewer)
	local gate=current and current.gates and current.gates[index]
	local view=gate and gate.views[viewer]
	return view and view.state
end
-- Only the projections sample the screen position. Do not duplicate the
-- static tunnel shell, road or emitter maps. Rebuild a second fixed mesh
-- from the packed source (the first eye has already edited its UVs/normals).
-- Only untextured, rigid supports can share the solid-colour row mesh.
-- Casts, bones, projected UVs and the road have their own update rules.
local supports={Scene_powerLine1=true,Scene_holeWall=true,Scene_splitColumn=true,Scene_guillotineMetal=true}
local function support(active,part,desc,mesh,bytes)
	if not supports[part.Name] or desc.texture or not desc.rgb or not desc.normals then return end
	local slice=require(script.Parent.RoadSlice)
	local ok,tile
	if mesh then
		ok,tile=pcall(slice.live,mesh,not part.DoubleSided,part.Name=="Scene_powerLine1")
	else
		ok,tile=pcall(slice.new,desc,bytes)
	end
	if not ok then warn("CNOLM | Support hold "..part.Name,tile) return end
	tile.size=part.Size.Magnitude
	active.supports=active.supports or {}
	table.insert(active.supports,tile)
	part:SetAttribute("SignalSupport",#active.supports)
	return tile
end

local function projected(active,group,part,mesh,desc,kind,viewer,bytes)
	if kind=="marble" then
		local layers=active.marble[viewer]
		part.Color=white
		table.insert(layers,Marble.bind(mesh,part,desc,bytes,active.figure))
		return nil
	end
	if kind=="vortex" then
		local views=active.funnel
		views[viewer]=views[viewer] or {}
		require(script.Parent.Funnel).bind(views[viewer],part,mesh)
		return nil
	end
	local surface
	if kind=="panel" then
		surface=Cool.panel(part,mesh)
	elseif kind=="collar" then
		surface=Cool.collar(part,mesh,V(unpack(desc.lamp)))
	else
		part.Color=white
		local tile=support(active,part,desc,mesh,bytes)
		surface=Cool.scenery(part,mesh,group=="Scenery",active.level,Local.metal,group=="Windmill",desc.reach,desc.fog,tile)
	end
	return surface
end
local function secondView(active)
	if active.second then return end
	active.second={}
	if not next(active.projected) then return end
	local bytes=bank:buffer("race"..active.level)
	local name="RightEye"
	parts[name]={}
	table.insert(active.groups,name)
	for _,record in active.projected do
		local keep=#sources
		local part,mesh
		local ok,state=pcall(function()
			if record.kind=="rings" then
				local cells
				part,cells=Smoke.create(Content.fromObject(images[record.texture]),sources,active.smoke[1].fields)
				materials[part]=record.texture
				active.smoke[2]=cells
				return nil
			end
			part,mesh=makeMesh(record.desc,bytes,record.kind=="reflect" or record.kind=="vortex" or record.kind=="marble")
			return projected(active,record.group,part,mesh,record.desc,record.kind,2,bytes)
		end)
		if not ok then
			if part then materials[part]=nil part:Destroy() end
			discard(keep)
			warn("CNOLM | shared projection",state)
			break
		end
		record.part=part
		table.insert(parts[name],part)
		if state then table.insert(active.second,state) end
	end
end

local function stemLights(stems,viewer)
	if stems.eyes[viewer] then return stems.eyes[viewer] end
	local name="Skyline"..viewer
	local lamps={}
	parts[name]={}
	table.insert(current.groups,name)
	stems.eyes[viewer]=lamps
	for _=1,2 do
		local base=#sources
		local ok,entry=pcall(function()
			-- Animation changes only colours. Every copy can recover
			-- positions and normals from the first fixed mesh.
			local part,mesh=makeMesh(stems.desc,stems.raw,true,nil,nil,stems.template)
			local source=Cool.stalk(mesh)
			stems.template=stems.template or mesh
			return {part=part,source=source}
		end)
		if not ok then
			discard(base)
			warn("CNOLM | distant column lighting",entry)
			break
		end
		table.insert(parts[name],entry.part)
		table.insert(lamps,entry)
	end
	return lamps
end

local wakeTextures={StoneMarble=true,Ride_WoodGrain=true}
local function selectCourse(road)
	local film=not road.options or road.options.vhs~=false
	local full=not road.options or road.options.full~=false
	if current and current.level==road.level and current.views==road.views
		and current.full==full
		and (current.windowFilm==nil or current.windowFilm==film) then
		road.sky,road.viewport=current.sky,current.viewport
		road.edgeMap=current.edgeMap
		road.sun=current.sun
		return
	end
	-- The score and wood share handles across a trip to the title.
	-- After the previous views have gone, wake only these two textures.
	local reuse=current==nil and wakePending
	Local.unload()
	if reuse then Local.refresh(wakeTextures) end
	wakePending=false
	local original=road.sharedFinish==true
	if makeSkin and usingOriginal~=original then
		forget("Skeleton_PLAYER")
		for _,source in skins[1] do
			table.remove(sources,assert(table.find(sources,source.mesh)))
			source.mesh:Destroy()
		end
		table.clear(skins[1])
		usingOriginal=if makeSkin(original) then original else nil
	end
	if stonePixels and images.StoneMarble then
		local marble=images.StoneMarble
		marble:WritePixelsBuffer(Vector2.zero,marble.Size,Meter.marble(stonePixels,road.level))
	end
	-- Prime editable builders while both courses are unloaded. When moving
	-- straight from Snake City to Baroness the old skyscrapers would occupy
	-- the temporary space needed for CloudEdge, even with its fixed copies.
	if script.Parent.VapourView then
		pcall(require(script.Parent.VapourView).prime)
	end
	if script.Parent.WakeView then pcall(require(script.Parent.WakeView).prime,road.views) end
	if script.Parent.RoadLines then pcall(require(script.Parent.RoadLines).prime) end
	if (road.level==8 or road.level==5) and script.Parent.CloudEdge then pcall(require(script.Parent.CloudEdge).prime) end
	local Media=require(script.Parent.Media)
	if not bank then bank=Media.new(script.Parent:WaitForChild("RaceData")) end
	local bytes=bank:buffer("race"..road.level)
	local n=buffer.readu32(bytes,0)
	local info=Http:JSONDecode(buffer.readstring(bytes,4,n))
	assert(info.level==road.level and buffer.len(bytes)==4+n+info.size)
	local active={groups={},maps={},rig={},lighting={},surfaces={},projected={},projectGroups={},funnel={},base=#sources,level=road.level,views=road.views,sky=info.sky,viewport=info.viewport}
	current=active
	active.full=full
	local figure=info.figure and Figure.materials(info.figure,info.viewport)
	if figure then active.figure=figure active.marble={{},{}} active.casts={} end
	road.sky,road.viewport=info.sky,info.viewport
	if info.sun and script.Parent.Sun then
		active.sun=require(script.Parent.Sun).bind(bytes,4+n,info.sun)
		road.sun=active.sun
	end
	local coatings={}
	local mip=road.options and not road.options.full and require(script.Parent.TextureMip)
	local function picture(tex,sceneMap)
		if not images[tex] then
			local entry=bank.index[tex]
			-- Only one atlas is resident. Switching VHS between visits
			-- must not reuse the level's previously selected response.
			if entry.film then active.windowFilm=film end
			local w,h,data=entry.w,entry.h,bank:buffer(if film and entry.film then entry.film else tex)
			-- Preserve atlas boundaries, shader lookups and animated images.
			if mip and sceneMap and tex~=info.mist and (not info.jet or tex~=info.jet.map) then
				w,h,data=mip(w,h,data)
			end
			images[tex]=Media.image(w,h,data)
			active.maps[tex]=true
		end
		return images[tex]
	end
	if info.edge and (not road.options or road.options.full) then
		-- This is the original non-emissive sprite. Keep it local to the
		-- level. The common exhaust still works on lower-memory clients.
		road.edgeMap=if pcall(picture,info.edge) then info.edge else nil
		active.edgeMap=road.edgeMap
	end
	local function detail(desc,group)
		-- Filtering follows the active camera resolution. VHS may be
		-- toggled without rebuilding the course or the material.
		if not desc.coat then return end
		if road.level~=5 and road.level~=6 then return end
		local map=require(script.Parent.SteelMap)
		local layout=map.layout(road.level,group,desc.name)
		if not layout then return end
		local spec=desc.coat
		local function filtered(id)
			if id~=spec.ink and id~=spec.slope then return picture(id) end
			local key=id..layout.key
			if not images[key] then
				local raw=map.filter(layout,bank:buffer(id),id==spec.ink)
				images[key]=Media.image(layout.w,layout.h,raw)
				active.maps[key]=true
			end
			return images[key]
		end
		local layer=RoadCoat.prepare(coatings,spec,filtered,layout.key)
		if layer and #layout.levels>1 then
			desc.steel=require(script.Parent.SteelView).new(layout,desc.center)
			active.steel=active.steel or {}
			table.insert(active.steel,desc.steel)
		end
		-- Fixed variants share the original UVs but have different maps.
		-- The moving VHS strip must bind the same finish as its road.
		return layer,if layer then layout.key else nil
	end
	if info.jet then
		local ok,content=pcall(function() return Content.fromObject(picture(info.jet.map)) end)
		if ok then
			active.jet={texture=content,boost=info.jet.boost,dive=info.jet.dive}
		else
			warn("CNOLM | exhaust texture",content)
		end
	end
	local function group(name)
		if not info.models[name] then return end
		local list={}
		parts[name]=list
		table.insert(active.groups,name)
		local function create(desc)
			local tex=desc.texture
			if tex then
				local static=desc.name:match("^TrackMat") or desc.name:match("^Scene_") or desc.name:match("^Cloud%d")
				picture(tex,static)
			end
			for _,key in {"offset","normals","shade","rgb","indirect"} do
				if desc[key] then desc[key]+=4+n end
			end
			if desc.skin then
				desc.skin.start+=4+n
				desc.skin.stop+=4+n
			end
			local currentSky=(road.level==1 or road.level==3 or road.level==0)
				and (desc.name=="Scene_holeWall" or desc.name=="Scene_skyShape")
			local skyline=desc.name=="Scene_powerLine1" and not desc.copies
			-- Two stations share the editable mesh budget with the course.
			-- Keep each original pylon edge and its endpoint normals, using
			-- fewer interior samples in the narrow split views.
			if skyline and road.views==2 then desc.rimSteps=if road.level==3 then 2 else 3 end
			local towers=road.level==5 and desc.name=="Scene_holeWall"
			local reflective=(currentSky or skyline or towers) and (not road.options or road.options.full)
			-- The low-detail bake still needs the matte front face. Full
			-- evaluates the original normals in the Standard/Cool pass.
			desc.matte=towers and not reflective
			if reflective then desc.texture=nil end
			-- Standard/Cool uses back-face culling. On the long gate panels
			-- double-sided lighting flips the neutral normal when the eye
			-- crosses it, darkening even the sunlit side of the bridge.
			if towers and reflective then desc.cull=true end
			local light=desc.skin or (name=="BaronessBody" and desc.name=="Scene_Gold")
			local vortex=road.level==8 and (desc.name=="Scene_blackHoleStencil" or desc.name=="Scene_FunnelTint")
			local panel=desc.name=="Scene_GothGate" or (road.level==8 and
				(desc.name=="Scene_splitColumn" or desc.name=="Scene_guillotineMetal" or desc.name=="Scene_MetalPlate"))
			local animated=light or reflective or vortex or desc.marble or desc.occlusion
			-- Static scenery can share identical packed positions, normals
			-- and UVs, including the inactive reflection ramps on low detail.
			-- Projected panels need separate coordinates for *each* corner.
			local rigid=not animated and not panel and desc.normals and desc.name:sub(1,6)=="Scene_"
			-- All surfaces with immutable per-vertex data can leave the
			-- editable pool, including the two heart shells and glass
			-- pillars. A moving instance still uses the same mesh.
			local cloud=desc.name=="Scene_cloudy" or desc.name=="Scene_cloudy1"
			local layer,variant=detail(desc,name)
			if not (animated or panel or desc.shade or cloud or desc.stems or desc.steel) then
				desc.staticKey=road.level.."/"..name.."/"..desc.offset
			end
			local part,mesh=makeMesh(desc,bytes,animated,false,rigid)
			if desc.coat and RoadCoat.attach(coatings,part,desc.coat,picture,layer) then materials[part]=nil end
			if not animated and not panel then support(active,part,desc,nil,bytes) end
			local cast
			if desc.occlusion then
				cast=DancerCast.bind(mesh,desc,bytes,4+n)
				table.insert(active.casts,cast)
			end
			if desc.coat and desc.rgb and desc.normals and name:match("^Road") then
				local tile=require(script.Parent.RoadSlice).new(desc,bytes,cast,4+n)
				tile.chunk=tonumber(name:match("^Road(%d+)"))
				tile.key=desc.coat.ink..(variant or "")
				active.tiles=active.tiles or {}
				table.insert(active.tiles,tile)
				part:SetAttribute("SignalTile",#active.tiles)
			end
			if cloud then
				table.insert(active.surfaces,Cool.cloud(mesh,desc.name=="Scene_cloudy1"))
			elseif vortex or reflective or panel or desc.marble then
				local kind=if desc.marble then "marble" elseif vortex then "vortex" elseif reflective then "reflect" elseif desc.lamp then "collar" else "panel"
				local surface=projected(active,name,part,mesh,desc,kind,1,bytes)
				if surface then table.insert(active.surfaces,surface) end
				active.projected[part]={group=name,desc=desc,kind=kind}
				active.projectGroups[name]=true
			elseif light then
				part.Color=white
				local surface=Figure.bind(part,mesh,desc,bytes,4+n,figure)
				table.insert(active.lighting,surface)
				if desc.skin then table.insert(active.rig,DancerView.prepare(part,surface)) end
			end
			table.insert(list,part)
			if desc.stems then
				local size=part.Size
				for i,placement in desc.stems do
					local stem=if i==1 then part else part:Clone()
					stem.Size=size*V(1,placement[4],1)
					stem.CFrame=C(placement[1],placement[2],placement[3])
					if i>1 then table.insert(list,stem) end
				end
				if not road.options or road.options.full then
					local d=table.clone(desc)
					d.offset,d.normals,d.rgb=0,desc.normals-desc.offset,nil
					local raw=buffer.create(d.normals+3*d.nv)
					buffer.copy(raw,0,bytes,desc.offset,buffer.len(raw))
					active.stems={desc=d,raw=raw,eyes={}}
				end
			end
			for _,pose in desc.poses or {} do
				local copy=part:Clone()
				copy.CFrame=C(unpack(pose))
				if tex then materials[copy]=tex end
				table.insert(list,copy)
			end
			-- Older packs may still share one tower for each orientation.
			for _,center in desc.copies or {} do
				local copy=part:Clone()
				copy.CFrame=C(unpack(center))
				table.insert(list,copy)
			end
		end
		for _,desc in info.models[name] do
			local keep=#sources
			local ok,err=pcall(create,desc)
			if not ok then
				discard(keep)
				local id=name.."/"..desc.name
				if name:match("^Road") then error(id..": "..tostring(err)) end
				-- A failed optional decoration must not discard every building
				-- or the critical architecture already built in this group.
				warn("CNOLM | "..road.label.." "..id.." skipped",err)
			end
		end
		if #list==0 then parts[name]=nil end
	end
	-- Keep collision-related graphics first if a small mobile device
	-- cannot allocate every optional background mesh.
	for i=1,#road.chunks do group("Road"..i) end
	for _,key in {"Architecture","Windmill","Hearts","BaronessBody","Prisms","Weather","Scenery"} do group(key) end
	if road.level==8 and info.mist then
		local keep=#sources
		local ok,part,stream=pcall(function()
			return Smoke.create(Content.fromObject(picture(info.mist)),sources)
		end)
		if ok then
			parts.MistRings={part}
			materials[part]=info.mist
			table.insert(active.groups,"MistRings")
			active.smoke={stream}
			active.projected[part]={group="MistRings",kind="rings",texture=info.mist}
			active.projectGroups.MistRings=true
		else
			discard(keep)
			warn("CNOLM | smoke rings",part)
		end
	end
	loadPads(active,road,info.pads,bytes,4+n)
	if road.items and info.portals and script.Parent.PortalLight then
		PortalLight=PortalLight or require(script.Parent.PortalLight)
		active.gates={}
		if Local.metal and (not road.options or road.options.full) then active.checkpoints=Local.metal.checkpoints end
		for _,row in info.portals do
			active.gates[row[1]]={field=PortalLight.field(bytes,4+n+row[2]),views={}}
		end
	end
	shaded=false
	print("CNOLM | scene",road.level,#sources-active.base,"meshes")
end

-- A temporary topology builder costs more than a fixed mesh. The
-- second player's copies must be made after the large city builders
-- have been released. Never keep them between courses.
local function splitSkins(shared)
	if not Local.metal or not parts.Skeleton_PLAYER or current.skins then return end
	for _,source in skins[1] do Skin.rest(source) end
	local names={"Skeleton2","SkeletonMirror1","SkeletonMirror2"}
	current.skins=true
	for j,name in names do
		if shared and j>1 then break end
		local keep=#sources
		parts[name]={}
		local ok,err=pcall(function()
			for _,source in skins[1] do
				local mesh=assert(AssetService:CreateEditableMeshAsync(Content.fromObject(source.mesh),{FixedSize=true}),name)
				table.insert(sources,mesh)
				table.insert(skins[j+1],Skin.copy(source,mesh))
				local part=AssetService:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
				table.insert(parts[name],part)
				part.Name=source.name
				part.Anchored=true
				part.CanCollide,part.CanQuery,part.CanTouch,part.CastShadow=false,false,false,false
				part.Color=white
				part.CFrame=C(source.center)
			end
		end)
		if ok then table.insert(current.groups,name)
		else
			forget(name)
			discard(keep)
			table.clear(skins[j+1])
			warn("CNOLM | "..name.." fallback",err)
		end
	end
end
function Local.prepare(road,warmShared)
	-- A room or the previous course can temporarily fill the editable
	-- budget. Try once more at the next road build, after its views have
	-- gone. Persistent denials must not cause work on every stage or frame.
	local retry=state=="retry" and road~=nil
	if state=="cold" or retry then
		state="loading"
		local ok,err=pcall(load,road~=nil or warmShared==true)
		if not ok then
			Local.release()
			state=if retry then "fallback" else "retry"
			warn("CNOLM | local mesh fallback: "..tostring(err))
		else
			state="ready"
			print("CNOLM | "..#sources.." local meshes ready")
		end
	end
	if state=="ready" and road then
		if script.Parent.Splinters then
			local fragments=require(script.Parent.Splinters)
			if not fragments.ready(1) then
				Local.unload()
				fragments.prepare(1)
			end
		end
		local ok,err=pcall(selectCourse,road)
		if not ok then
			Local.unload()
			warn("CNOLM | compatibility surfaces",err)
			return false
		end
		-- The temporary unbounded builder needs more free space than the
		-- resulting fixed copy. Finish both projections before instantiating
		-- the HUD, hands, vehicles and local lights for the first camera.
		if road.views==2 then secondView(current) end
		if current.stems then
			for i=1,road.views or 1 do stemLights(current.stems,i) end
		end
		if road.views==2 then
			splitSkins(road.sharedFinish)
			if script.Parent.Splinters then require(script.Parent.Splinters).prepare(2,road.sharedFinish) end
		end
	end
	return state=="ready"
end

function Local.roadLines()
	if current and current.tiles then return require(script.Parent.RoadLines).new(current.tiles,current.supports,current.level) end
end
function Local.steel(camera,height,viewer)
	if not current or not current.steel then return end
	local tangent=math.tan(math.rad(camera.FieldOfView*.5))
	for _,track in current.steel do track:draw(camera.CFrame,tangent,height,viewer) end
end
function Local.funnel(viewer)
	return current and current.funnel[viewer]
end
function Local.reflect(camera,sun,tick,force,viewer,windmill,intermediate)
	if not current then return end
	local layers=if viewer==2 then current.second else current.surfaces
	if layers then Cool.reflect(layers,camera,sun,tick,force,windmill,intermediate) end
end
function Local.interior(camera,sun,tick,force,viewer)
	if current and current.marble then Marble.draw(current.marble[viewer],camera,sun,tick,force) end
end
function Local.smoke(dancer,cam,force,viewer)
	if current and current.smoke then Smoke.draw(current.smoke[viewer],dancer,cam,force) end
end
function Local.shade(dancer,camera,sun,force,pipeOnly)
	if current then Figure.shade(current.lighting,dancer,camera,sun,force,pipeOnly) end
end
function Local.dance(dancer)
	if not current then return end
	DancerView.blend(current.rig,dancer)
	if current.casts then
		for _,s in current.casts do DancerCast.pose(s,dancer.tick) end
	end
end
function Local.place(parent,key,cf,scale,index,viewer)
	assert(state=="ready")
	local stems=if key=="Scenery" and viewer and current and current.stems then {} else nil
	local second=viewer==2 and current and current.projectGroups[key]
	if second then secondView(current) end
	for _,shared in parts[key] do
		local record=second and current.projected[shared]
		local shape=viewer and key=="Orb_Checkpoint" and current and current.checkpoints and current.checkpoints[shared.Name]
		local source=if viewer and shared.Name=="portal" then portalPart(index,viewer,shared)
			elseif shape then checkpointPart(index,viewer,shared,shape)
			elseif record and record.part then record.part else shared
		local p=source:Clone()
		local center=source.Position
		if scale then
			p.Size=source.Size*scale
			center*=scale
		end
		p.CFrame=if scale then cf*C(center)*source.CFrame.Rotation else cf*source.CFrame
		p.Parent=parent
		if stems and p.Name=="Scene_slime" then table.insert(stems,p) end
	end
	if stems and #stems>0 then return Cool.cityView(stems,stemLights(current.stems,viewer),parent,current.level) end
end
function Local.replica(model)
	local key=if model.Name=="Beyond" then "Road3" else model.Name
	if current and current.projectGroups[key] then
		local copy=Instance.new("Model")
		copy.Name=model.Name
		Local.place(copy,key,C(),nil,nil,2)
		return copy
	end
	return model:Clone()
end
return Local
