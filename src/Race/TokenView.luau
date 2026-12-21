-- The pickups share three shapes. Keep a small set of fixed, independently
-- lit copies per viewer. Far objects use the same material at the face centre.
local service=game:GetService("AssetService")
local Light=require(script.Parent.StandardCool)
local V,C,rgb=Vector3.new,CFrame.new,Color3.new
local abs,min,max,clamp=math.abs,math.min,math.max,math.clamp
local white=Color3.new(1,1,1)
local Shapes={[0]="Juice_Like",[5]="ExtraLife_Heart",[6]="DoubleCollectible_Repost"}
local Token={}
Token.__index=Token

local function read(descriptors,stream,materials)
	local points,indices={},{}
	local lo,hi=V(8,8,8),V(-8,-8,-8)
	local base
	local float,byte,index=buffer.readf32,buffer.readi8,buffer.readu16
	for _,d in descriptors do
		local material=materials[d.name]
		if d.name~="collectibleDarkMat" then base=material end
		local center=V(unpack(d.center))
		local at,no,first=d.offset,d.normals,#points+1
		for _=1,d.nv do
			local p=center+V(float(stream,at),float(stream,at+4),float(stream,at+8))
			local n=V(byte(stream,no),byte(stream,no+1),byte(stream,no+2))
			points[#points+1]={p,n.Unit,material}
			lo,hi=lo:Min(p),hi:Max(p)
			at+=20
			no+=3
		end
		for _=1,d.nf*3 do
			indices[#indices+1]=first+index(stream,at)
			at+=2
		end
	end
	return {pts=points,indices=indices,main=base,center=(lo+hi)*.5}
end
function Token.load(info,data,sources)
	local env=Light.environment(info.metal,data)
	env.shader=Light
	env.shapes={}
	for kind,name in Shapes do
		local shape=read(info.models[name],data,env.materials)
		env.shapes[kind]=shape
		-- Build the three templates before loading the selected course.
		-- The variable-size builder's temporary reservation is too large
		-- to coexist with both views of the biggest night-time cities.
		local ok,template=pcall(Token.template,shape)
		if ok then
			shape.template=template
			table.insert(sources,template)
		end
	end
	return env
end
local function freeze(mesh,shape)
	local normal=mesh:AddNormal(Vector3.yAxis)
	local ns={normal,normal,normal}
	local plain=mesh:AddUV(Vector2.zero)
	local p,c,tri={},{},shape.indices
	for i,v in shape.pts do
		p[i]=mesh:AddVertex(v[1]-shape.center)
		-- Attribute IDs can change during compaction. Encode a temporary
		-- ordinal to recover each seam, including coincident hard normals.
		c[i]=mesh:AddColor(Color3.fromRGB(i%256,math.floor(i/256),0),1)
	end
	for j=1,#tri,3 do
		local a,b,d=tri[j],tri[j+1],tri[j+2]
		local f=mesh:AddTriangle(p[a],p[b],p[d])
		mesh:SetFaceNormals(f,ns)
		mesh:SetFaceUVs(f,{plain,plain,plain})
		mesh:SetFaceColors(f,{c[a],c[b],c[d]})
	end
	mesh:RemoveUnused()
	return assert(service:CreateEditableMeshAsync(Content.fromObject(mesh),{FixedSize=true}),"Token memory")
end
local function bind(mesh,shape)
	local ids={}
	for _,id in mesh:GetColors() do
		local v=mesh:GetColor(id)
		local i=math.round(v.R*255)+256*math.round(v.G*255)
		assert(i>=1 and i<=#shape.pts and not ids[i],"Token attribute mapping")
		ids[i]=id
	end
	assert(#ids==#shape.pts and #mesh:GetNormals()==1,"Token topology")
	local part=service:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	part.Name="Metal"
	part.Anchored=true
	part.CanCollide,part.CanTouch,part.CanQuery,part.CastShadow=false,false,false,false
	part.Material=Enum.Material.SmoothPlastic
	part.Color=white
	return {part=part,mesh=mesh,normal=mesh:GetNormals()[1],ids=ids,values=table.create(#ids),size=part.Size}
end
function Token.template(shape)
	local scratch=assert(service:CreateEditableMesh(),"Token memory")
	local ok,mesh=pcall(freeze,scratch,shape)
	scratch:Destroy()
	if not ok then error(mesh) end
	return mesh
end
local function allocate(shape,borrow)
	local mesh=if borrow then shape.template else assert(service:CreateEditableMeshAsync(Content.fromObject(shape.template),{FixedSize=true}),"Token memory")
	local good,slot=pcall(bind,mesh,shape)
	if not good then if not borrow then mesh:Destroy() end error(slot) end
	slot.borrow=borrow
	return slot
end
local function show(item,hidden)
	for _,e in item.parts do e.part.Transparency=if hidden then 1 else e.alpha end
end
function Token.new(env,road,display)
	if not env or not env.lights[road.level] then return nil end
	local counts={}
	for _,item in road.items do
		if Shapes[item.kind] then counts[item.kind]=(counts[item.kind] or 0)+1 end
	end
	local light=env.lights[road.level]
	for kind in counts do Light.warm(light,env.shapes[kind].main.layer) end
	if next(counts) then Light.warm(light,env.materials.collectibleDarkMat.layer) end
	local v=display.view
	local gain=v.LightColor.G
	local f=clamp((1-v.Ambient.G)/max(.01,gain),0,1)
	local self=setmetatable({pool={},options=road.options,light=light,env=env,view=v,luminance=f,side=math.sqrt(max(0,1-f*f))},Token)
	for kind in counts do self.pool[kind]={slots={},list={}} end
	if self.options and not self.options.full then return self end
	local order=if road.views==2 then {0,5,6,0} else {0,5,6,0,0,0}
	for j,kind in order do
		local group=self.pool[kind]
		if group and env.shapes[kind].template and #group.slots<counts[kind] then
			local last=kind~=0 or j==#order or #group.slots+1==counts[kind]
			local ok,slot=pcall(allocate,env.shapes[kind],last and display.id==(road.views or 1))
			if not ok then
				warn("CNOLM | distant token response",slot)
				break
			end
			table.insert(group.slots,slot)
		end
	end
	return self
end
function Token:clear(destroy)
	for _,group in self.pool do
		table.clear(group.list)
		for _,slot in group.slots do
			if slot.item then show(slot.item,false) slot.item=nil end
			slot.part.Parent=nil
			if destroy then
				slot.part:Destroy()
				if slot.borrow then
					for i,id in slot.ids do slot.mesh:SetColor(id,Color3.fromRGB(i%256,math.floor(i/256),0)) end
					slot.mesh:SetNormal(slot.normal,Vector3.yAxis)
				else slot.mesh:Destroy() end
			end
		end
	end
end

local function tint(v)
	return rgb(clamp(v.X,0,1),clamp(v.Y,0,1),clamp(v.Z,0,1))
end
function Token:offer(item,frame,cam,sun,focal,paint)
	local group=self.pool[item.kind]
	local shape=self.env.shapes[item.kind]
	local size=item.source.size*(item.factor or 1)
	local q=frame*(shape.center*size)-cam.Position
	local z=q:Dot(cam.LookVector)
	local distance=q.Magnitude/max(.01,size.Y)
	local list,limit=group.list,#group.slots
	if self.options and not self.options.full then limit=0 end
	-- Off-screen pickups retain their last paint until they enter the
	-- margin. Movement and collision still use the live socket.
	local w=self.view.AbsoluteSize
	local visible=z>0 and abs(q:Dot(cam.UpVector))<.55*z/focal+size.Y*2
		and abs(q:Dot(cam.RightVector))<.55*w.X/max(w.Y,1)*z/focal+size.Y*2
	if item.gold and (not visible or (paint==false and limit==0)) then return item.gold,item.inset end
	local y=clamp(.5+q:Dot(cam.UpVector)*focal/max(z,.001),0,1)
	local dir=if q.Magnitude>.001 then -q.Unit else -cam.LookVector
	local n=frame.LookVector
	if n:Dot(dir)<0 then n=-n end
	local pass=Light.tokenPass(item.kind,item.pass)
	local primary=tint(Light.metal(self.light,shape.main,n,dir,sun,y,pass))
	local inset=tint(Light.metal(self.light,self.env.materials.collectibleDarkMat,n,dir,sun,y,pass))
	item.gold,item.inset=primary,inset
	if visible and distance<54 and limit>0 then
		item.distance,item.pose=distance,frame
		local i=#list+1
		while i>1 and list[i-1].distance>distance do
			if i<=limit then list[i]=list[i-1] end
			i-=1
		end
		if i<=limit then list[i]=item end
	end
	return primary,inset
end
local function draw(self,slot,item,shape,cam,sun,factor,tick,cut)
	local frame=item.pose
	local scale=item.source.size*(item.factor or 1)
	local origin=frame*(shape.center*scale)
	local cf=C(origin)*frame.Rotation
	local point=cam.Position-origin
	local eye=if point.Magnitude>.001 then point.Unit else -cam.LookVector
	-- Neutralize the additional ViewportFrame key and its white lobe.
	-- Keep the lighting normal away from the view half-vector.
	local tangent=eye-sun*eye:Dot(sun)
	if tangent.Magnitude<.0001 then tangent=sun:Cross(Vector3.yAxis) end
	slot.mesh:SetNormal(slot.normal,cf:VectorToObjectSpace(sun*self.luminance-tangent.Unit*self.side))
	-- Slot assignment, pose and visible size are independent of relighting.
	slot.part.CFrame=cf
	if slot.scale~=scale then
		slot.part.Size=slot.size*scale
		slot.scale=scale
	end
	local change=slot.item~=item
	if change then
		slot.item=item
		slot.part.Parent=item.root
		show(item,true)
	end
	local period=if item.distance<13 then 1 elseif item.distance<27 then 2 else 3
	if not change and not cut and slot.tick and tick>=slot.tick and tick-slot.tick<period then return end
	slot.tick=tick
	local values,axis,up=slot.values,cam.LookVector,cam.UpVector*factor
	local pass,light=Light.tokenPass(item.kind,item.pass),self.light
	for i,v in shape.pts do
		local q=frame*(v[1]*scale)-cam.Position
		local n=frame:VectorToWorldSpace(v[2])
		local dir=if q.Magnitude>.0001 then -q.Unit else -axis
		if n:Dot(dir)<-.23 and values[i] then continue end
		local y=clamp(.5+q:Dot(up)/max(.001,q:Dot(axis)),0,1)
		values[i]=tint(Light.metal(light,v[3],n,dir,sun,y,pass))
	end
	slot.mesh:BatchSetValues(slot.ids,values)
end
function Token:finish(cam,sun,factor,tick,cut)
	for kind,group in self.pool do
		-- Restore every displaced copy before assigning any slot. In a
		-- swap, the previous slot must not unhide the new owner's parts.
		for i,slot in group.slots do
			if slot.item and slot.item~=group.list[i] then
				show(slot.item,false)
				slot.part.Parent=nil
				slot.item=nil
			end
		end
		for i,item in group.list do draw(self,group.slots[i],item,self.env.shapes[kind],cam,sun,factor,tick,cut) end
		table.clear(group.list)
	end
end
return Token
