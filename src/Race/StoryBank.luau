-- One short-lived asset bank per scene. A second camera clones the
-- parts and bones but shares the immutable mesh and texture contents.
local Assets=game:GetService("AssetService")
local Media=require(script.Parent.Media)
local Clip=require(script.Parent.StoryClip)
local Bank={}
Bank.__index=Bank
local C,V,V2=CFrame.new,Vector3.new,Vector2.new
local white=Color3.new(1,1,1)
local rgb=Color3.fromRGB
local function axis(x,y)
	local z=1-math.abs(x)-math.abs(y)
	if z<0 then
		x,y=(1-math.abs(y))*(if x<0 then -1 else 1),(1-math.abs(x))*(if y<0 then -1 else 1)
	end
	return V(x,y,z).Unit
end

-- Cache an immutable mesh once per model surface for this place. The
-- translucent props and character bones remain ordinary instance state.
-- The cache contains no texture or Instance references. The editable
-- builder may be released before the road is constructed.
local StaticMesh=require(script.Parent.StaticMesh)
local Motion=require(script.Parent.HandsetMotion)
local function buildPart(mesh,d,raw,slot,surface,level)
	local Sign=surface and surface.inscription and require(script.Parent.StationSign)
	local Board=surface and surface.panel and require(script.Parent.StationBoard)
	local Costume=surface and surface.patch and require(script.Parent.Costume)
	local n=d.nv
	local o=d.at
	local np=o+6*n
	local uv=np+2*n
	local col=uv+(if d.texture then 4*n else 0)
	local joints=col+(if d.tint then 0 else 3*n*(d.layers or 1))
	if d.layers then col+=3*n*level end
	local tri=joints+(if d.bones then 8*n else 0)
	-- The packed triangle offset still includes weights for the rigid case.
	local skin=d.bones and not Motion.caseJoint(d)
	local ids,normals,tex,colors=table.create(n),table.create(n),table.create(n),table.create(n)
	local bone={}
	if skin then
		local root=mesh:AddBone({Name="Origin",CFrame=C(),Virtual=false})
		for _,id in d.bones do
			bone[id]=mesh:AddBone({Name="Bone"..(id+1),ParentId=root,CFrame=C(),Virtual=false})
		end
	end
	local s=d.step
	local coord,short,byte=buffer.readi16,buffer.readu16,buffer.readu8
	local palette={}
	local lettering=d.tag=="axk_text" and require(script.Parent.IntroStage)
	local center=if lettering then V(unpack(d.center)) else nil
	local basic=mesh:AddColor(white,1)
	local flat=mesh:AddUV(V2())
	for i=1,n do
		local point=V(coord(raw,o)*s[1],coord(raw,o+2)*s[2],coord(raw,o+4)*s[3])
		local vertex=mesh:AddVertex(point)
		ids[i]=vertex
		o+=6
		local normal=axis(buffer.readi8(raw,np)/127,buffer.readi8(raw,np+1)/127)
		normals[i]=mesh:AddNormal(if surface and surface.inscription then surface.inscription
			elseif surface and surface.kind=="tinderCap" then Vector3.yAxis else normal)
		np+=2
		if surface and surface.inscription then
			tex[i]=mesh:AddUV(Sign.uv(point+surface.center,d.sideUV))
		elseif surface and surface.panel then
			tex[i]=mesh:AddUV(Board.uv(surface.panel,point+surface.center))
		elseif d.texture and not (surface and surface.patch) then
			tex[i]=mesh:AddUV(V2(d.low[1]+short(raw,uv)*d.stepTex[1],d.low[2]+short(raw,uv+2)*d.stepTex[2]))
			uv+=4
		else tex[i]=flat end
		if surface and (surface.patch or surface.inscription) then
			colors[i]=basic
		elseif surface and surface.kind then
			surface.points[i],surface.normal[i]=point,normal
			if d.relief then
				local cursor=d.relief+2*(i-1)
				surface.mapped[i]=axis(buffer.readi8(raw,cursor)/127,buffer.readi8(raw,cursor+1)/127)
			end
			colors[i]=mesh:AddColor(rgb(i%256,math.floor(i/256),0),1)
		elseif d.windOpacity then
			-- White additive fog fades out along the original tube
			-- rings. Use vertex alpha so the fade stays still as UVs slide.
			local opacity=d.windOpacity[i]
			if not palette[opacity] then palette[opacity]=mesh:AddColor(white,opacity/255) end
			colors[i]=palette[opacity]
		elseif lettering then
			colors[i]=mesh:AddColor(lettering.ink(point+center,normal),1)
		elseif d.tag=="pyramid" then
			-- The four faces turn independently into the light.
			colors[i]=mesh:AddColor(white,1)
		elseif d.tint then colors[i]=basic
		else
			local r,g,b=byte(raw,col),byte(raw,col+1),byte(raw,col+2)
			local key=r*65536+g*256+b
			local id=palette[key]
			if not id then
				id=mesh:AddColor(rgb(r,g,b),1)
				palette[key]=id
			end
			colors[i]=id
			col+=3
		end
		if skin then
			local which,weights={},{}
			for k=0,3 do
				local w=byte(raw,joints+4+k)
				if w==0 then break end
				which[k+1]=bone[byte(raw,joints+k)]
				weights[k+1]=w/255
			end
			mesh:SetVertexBones(vertex,which)
			mesh:SetVertexBoneWeights(vertex,weights)
			joints+=8
		end
	end
	local sides=surface and surface.inscription and d.sideUV
	local corners=if sides then table.create(d.edgeSamples) else nil
	if corners then
		for i=1,d.edgeSamples do corners[i]=mesh:AddUV(Sign.corner(i)) end
	end
	for i=1,d.nf do
		local a,b,c=short(raw,tri)+1,short(raw,tri+2)+1,short(raw,tri+4)+1
		if surface and surface.reach then
			-- Bound the entire fan of triangles incident to each vertex. A
			-- corner may be outside the camera while its face is still visible.
			local points,r=surface.points,surface.reach
			local ab=(points[a]-points[b]).Magnitude
			local bc=(points[b]-points[c]).Magnitude
			local ac=(points[a]-points[c]).Magnitude
			r[a]=math.max(r[a],ab,ac)
			r[b]=math.max(r[b],ab,bc)
			r[c]=math.max(r[c],bc,ac)
		end
		local f=mesh:AddTriangle(ids[a],ids[b],ids[c])
		mesh:SetFaceNormals(f,{normals[a],normals[b],normals[c]})
		if sides and short(raw,sides)~=0 then
			mesh:SetFaceUVs(f,{corners[short(raw,sides)],corners[short(raw,sides+2)],corners[short(raw,sides+4)]})
		else
			mesh:SetFaceUVs(f,if surface and surface.patch then Costume.uv(mesh,d,i) else {tex[a],tex[b],tex[c]})
		end
		if sides then sides+=6 end
		mesh:SetFaceColors(f,{colors[a],colors[b],colors[c]})
		tri+=6
	end
	if d.texture=="Stage" and d.tag=="Ground" then require(script.Parent.IntroStage).lightFloor(mesh) end
	mesh:RemoveUnused()
	if slot then
		local content=StaticMesh.save(slot,mesh)
		if content then return content end
	end
	local fixed=assert(Assets:CreateEditableMeshAsync(Content.fromObject(mesh),{FixedSize=true}),"Static mesh memory limit")
	return Content.fromObject(fixed),fixed
end

function Bank.new(light,basic,station)
	local data=Media.new(script.Parent:WaitForChild("StoryData"))
	return setmetatable({media=data,index=data.index,meta=data.index.catalog,clips={},models={},sources={},light=light,basic=basic,station=station,level=1},Bank)
end
function Bank:roomHull(bar)
	return self.media:buffer(if bar then "BarHull" else "RoomHull")
end
function Bank:barSetup()
	return game:GetService("HttpService"):JSONDecode(buffer.tostring(self.media:buffer("BarProps")))
end
function Bank:bodySetup()
	local stream=self.media:buffer("BodySetup")
	return game:GetService("HttpService"):JSONDecode(buffer.tostring(stream))
end
function Bank:image(name)
	local i=self.index[name]
	return self.media:load(name,i.w,i.h)
end
function Bank:clip(key)
	local cached=self.clips[key]
	if not cached then
		cached=Clip.new(self.index[key],self.media:buffer(key))
		self.clips[key]=cached
	end
	return cached
end
local function address(self,name,d)
	if not self.station and not self.bar then return nil end
	if self.paint and d.patch then return name.."/Tiles/"..d.at end
	if self.paint and self.paint.entry and d.tag=="Title" then return name.."/Gradient/"..d.at end
	if self.paint and (d.paint or d.tag:sub(1,4)=="Tube") then return nil end
	return name.."/"..d.at..(if d.layers then "/"..self.level else "")
end
-- Emergency static colours only. The normal room uses StationLight,
-- including when the adaptive detail controller reduces the actor meshes.
local roomTints={Metal=rgb(63,160,194),Glass=rgb(108,211,226),Perimeter=rgb(99,156,183),
	Panel=rgb(53,108,151),Sign=rgb(53,108,151)}
function Bank:part(container,d,bytes)
	local surface=self.paint and self.paint:surface(d,container.Name,bytes)
	local slot=address(self,container.Name,d)
	local content=slot and StaticMesh.get(slot)
	local ok,fixed
	if not content then
		local mesh=assert(Assets:CreateEditableMesh(),"Mesh construction limit")
		ok,content,fixed=pcall(buildPart,mesh,d,bytes,slot,surface,self.level or 1)
		mesh:Destroy()
		if not ok then error(content) end
		if fixed then
			table.insert(self.sources,fixed)
			if d.tag=="pyramid" then self.pyramidMesh=fixed end
			if surface and not surface.patch and not surface.inscription and not surface.panel then self.paint:bind(fixed,surface) end
		end
	end
	local part=Assets:CreateMeshPartAsync(content,{CollisionFidelity=Enum.CollisionFidelity.Box})
	part.Parent=container
	part.Name=d.tag
	part.Anchored=true
	part.CanCollide,part.CanTouch,part.CanQuery,part.CastShadow=false,false,false,false
	part.Material=if d.windOpacity then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.Color=if d.tint then rgb(unpack(d.tint)) else white
	if self.station and not self.paint then part.Color=roomTints[d.tag] or part.Color end
	part.CFrame=C(unpack(d.center))
	part.Transparency=d.alpha or 0
	-- Standard and Standard/Cool cull back faces. A second layer of
	-- reversed hair cards causes a white halo around the portrait.
	pcall(function() part.DoubleSided=not (self.paint and (d.tag=="Glass" or d.tag=="Metal" or d.tag=="Sign" or d.tag=="Title" or d.patch~=nil)) end)
	if surface and surface.inscription then
		part.Color=rgb(252,215,0)
	elseif surface and surface.panel then
		part.Color=rgb(53,108,151)
	elseif surface and surface.patch then
		part.Color=white
		part.TextureContent=Content.fromObject(require(script.Parent.Costume).bind(self.paint,self.media,surface))
	elseif d.texture then
		local name=d.texture
		if self.station and (d.tag=="Paving" or d.tag=="Stairs") then name=d.tag..self.level end
		if self.station and name=="TrimShade1" then
			name=name:sub(1,-2)..self.level
		end
		part.TextureContent=Content.fromObject(self:image(name))
	end
	if d.bones and not Motion.caseJoint(d) then
		local root=Instance.new("Bone")
		root.Name="Origin"
		root.Parent=part
		for _,id in d.bones do
			local joint=Instance.new("Bone")
			joint.Name="Bone"..(id+1)
			joint.Parent=root
		end
	end
	return part,fixed
end
function Bank:template(key)
	if self.models[key] then return self.models[key] end
	local mark=#self.sources
	local model=Instance.new("Model")
	model.Name=key
	local ok,why=pcall(function()
		local data
		local batch=os.clock()
		local job=self.preload
		for _,d in self.index[key].surfaces do
			if job and job.cancelled then error("Cancelled room preload") end
			local slot=address(self,key,d)
			if not data and ((d.patch and self.paint) or not (slot and StaticMesh.get(slot))) then data=self.media:buffer(key) end
			self:part(model,d,data)
			-- Leave time for the cards and rotating title until Play.
			local budget=if job and not job.claimed then .004 else .019
			if os.clock()-batch>budget then task.wait() batch=os.clock() end
		end
	end)
	if not ok then
		model:Destroy()
		if self.paint then self.paint.clothes[key]=nil end
		for i=#self.sources,mark+1,-1 do self.sources[i]:Destroy() self.sources[i]=nil end
		error(key.." geometry: "..tostring(why))
	end
	model.WorldPivot=C()
	self.models[key]=model
	return model
end
function Bank:clone(key,parent)
	local model=self:template(key):Clone()
	if key=="Lounge" and self.paint and self.paint.lane==2 then
		-- Geometry with a moving colour ramp needs its own immutable-
		-- size mesh per eye. The rest of the room remains shared.
		local data
		local parts=model:GetChildren()
		for i,d in self.index[key].surfaces do
			if d.paint then
				data=data or self.media:buffer(key)
				assert(parts[i].Name==d.tag)
				parts[i]:Destroy()
				self:part(model,d,data)
			end
		end
	end
	model.WorldPivot=C()
	model.Parent=parent
	return model
end
function Bank:destroy()
	for _,m in self.models do m:Destroy() end
	for _,s in self.sources do s:Destroy() end
	self.media:destroy()
	table.clear(self.models)
	table.clear(self.sources)
	table.clear(self.clips)
	self.paint=nil
	self.pyramidMesh=nil
end

local Rig={}
Rig.__index=Rig
function Bank:rig(key,parent)
	if self.basic then
		local info=self.index[key]
		local model,joints=require(script.Parent.StoryShapes).avatar(info,parent,tonumber(key:match("%d")))
		return setmetatable({model=model,joints=joints,info=info,bank=self,poses={},other={}},Rig)
	end
	local model=self:clone(key,parent)
	local segments={}
	for _,part in model:GetChildren() do
		local joints={}
		local root=part:FindFirstChild("Origin")
		if not root and key=="Hand" and part.Name=="device" then
			local offset=part.CFrame
			segments[#segments+1]={part=part,rigid=self.index.Hand.phone,offset=offset}
		end
		if not root then continue end
		for _,joint in root:GetChildren() do
			joints[tonumber(joint.Name:sub(5))]=joint
		end
		segments[#segments+1]={offset=part.CFrame,back=part.CFrame:Inverse(),joints=joints,part=part}
	end
	local rig=setmetatable({model=model,segments=segments,key=key,info=self.index[key],bank=self,poses={},other={}},Rig)
	local paint=self.paint
	if paint and paint.lane==2 then
		local parts=model:GetChildren()
		for i,d in self.index[key].surfaces do
			if not d.patch then continue end
			local surface=paint:surface(d,key,self.media:buffer(key))
			parts[i].TextureContent=Content.fromObject(require(script.Parent.Costume).bind(paint,self.media,surface))
		end
	end
	local clothing=paint and paint.clothes[key]
	if clothing then clothing.rig=rig end
	return rig
end
-- The small opening package includes this bank before gameplay
-- modules arrive. Resolve character dependencies only in the full game.
function Bank:avatar(parent,motion)
	local Avatar=require(script.Parent.Avatar)
	local info=self.index["Hero"..motion.."Lite"]
	local avatar=Avatar.new(info.joints,parent)
	return setmetatable({model=avatar.body.world,avatar=avatar,info=info,bank=self,poses={},other={}},Rig)
end
function Rig:apply(poses,at)
	if self.avatar then
		self.at=at
		self.avatar:apply(poses,at)
		return
	end
	if self.joints then
		local origin=at or C()
		for _,piece in self.joints do piece.p.CFrame=origin*poses[piece.id]*piece.at end
		return
	end
	if self.projected then
		self.at,self.dirty=at,true
		return
	end
	if at and at~=self.at then self.at=at self.model:PivotTo(at) end
	for _,piece in self.segments do
		for i,bone in piece.joints do
			bone.Transform=piece.back*poses[i]*piece.offset
		end
	end
end
-- Apply an optical depth change around the eye. The avatar occupies
-- exactly the same screen pixels in the room and through the phone.
-- Reuse the originals instead of allocating bones on every new swipe.
function Rig:portrait(eye,k,close)
	if self.avatar then self.avatar:portrait(eye,k) return end
	if self.projected~=k then
		self.projected,self.dirty=k,true
		for _,piece in self.segments do
			piece.size=piece.size or piece.part.Size
			piece.part.Size=piece.size*k
		end
	end
	for _,piece in self.segments do
		if piece.part.Name=="Hair" then
			piece.alpha=piece.alpha or piece.part.Transparency
			piece.part.Transparency=if close then 0 else piece.alpha
		end
		local base=self.at*piece.offset
		piece.part.CFrame=base.Rotation+eye:Lerp(base.Position,k)
		if self.dirty then
			for i,bone in piece.joints do
				local pose=piece.back*self.poses[i]*piece.offset
				bone.Transform=pose.Rotation+pose.Position*k
			end
		end
	end
	self.dirty=false
end
function Rig:restore()
	if self.avatar then self.avatar:restore() return end
	if not self.projected then return end
	self.projected=false
	for _,piece in self.segments do
		piece.part.Size=piece.size
		if piece.alpha then piece.part.Transparency=piece.alpha end
		piece.part.CFrame=self.at*piece.offset
	end
	self.model.WorldPivot=self.at
	self:apply(self.poses,self.at)
end
function Rig:animate(key,t,at,loop,map)
	local poses=self.bank:clip(key):sample(t,loop,self.poses,map)
	self:apply(poses,at)
	return poses
end
function Rig:transition(clip,t,at,map,id,k,age,align)
	local poses=self.bank:clip(clip):sample(t,false,self.poses,map)
	if k>0 then
		local target=self.bank:clip("Idle"..id):sample(age,true,self.other)
		if align and self.bank.index["Rest"..id] then
			self.recovery=self.recovery or require(script.Parent.RecoveryPose).new(self.bank,id)
			self.recovery:blend(poses,poses,C(),target,align,k)
		else
			for i,pose in poses do poses[i]=pose:Lerp(if align then align*target[i] else target[i],k) end
		end
	end
	self:apply(poses,at)
end
function Rig:walk(id,t,distance,weight,at)
	local poses=self.poses
	if weight<.999 then self.bank:clip("Idle"..id):sample(t,true,poses) end
	if weight>.001 then
		local cycle=self.bank:clip("Walk"..id):sample(distance,true,if weight>=.999 then poses else self.other)
		if weight<.999 then
			for i,pose in poses do poses[i]=pose:Lerp(cycle[i],weight) end
		end
	end
	self:apply(poses,at)
end
return Bank
