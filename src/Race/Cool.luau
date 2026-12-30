-- Standard/Cool response from the supplied material parameters. The ramp
-- samples direct light. Its replacement colour is a screen-space gradient,
-- including the negative rim on the Baroness and the bright rim on the ring.
local Cool={}
local V=Vector3.new
local clamp,max,min,abs=math.clamp,math.max,math.min,math.abs
local color=Color3.new
local function unit(v)
	return if v:Dot(v)>1e-10 then v.Unit else Vector3.yAxis
end
-- The thin pickups have two opposing faces. Use the visible one for the
-- front plate and the inset. Unlike the scenery their ramp is continuous.
function Cool.token(cf,cam,sun,factor)
	local q=cf.Position-cam.Position
	local eye=-unit(q)
	local n=cf.LookVector
	if n:Dot(eye)<0 then n=-n end
	local y=clamp(.5+q:Dot(cam.UpVector)*factor/max(.01,q:Dot(cam.LookVector)),0,1)
	local nd=n:Dot(sun)
	local light=clamp(1-math.sqrt(3)*(1-clamp(nd/.60,0,1)),0,1)
	local rim=clamp(1-n:Dot(eye)/.3,0,1)
	local spec=max(0,n:Dot(unit(eye+sun)))^64
	local g=spec*.85+rim*rim*(3-2*rim)*.32
	local k=1-light
	local gold=color(min(1,g+k+light*(.70+.39*y)),
		min(1,g*.92+k*(.78+.16*y)+light*(.24+.65*y)),
		min(1,g*.74+k*(.24+.22*y)+light*(.087+.13*y)))
	local inset=color(min(1,g+.88*light+k*(.21-.12*y)),
		min(1,g+.79*light+k*(.29-.24*y)),
		min(1,g+.70*light+k*(.26-.10*y)))
	return gold,inset
end

-- Screen-space response of the two holeWall faces and sky shapes. Greys
-- are lit metal. On the shaded half the source substitutes a colour ramp
-- driven by clip-space height. The baked normals are in world coordinates.
-- The pillars form a single model spanning hundreds of metres.
-- A test on the model bounds (or on an isolated vertex) is too
-- coarse. Cover every incident triangle in every cell that owns one
-- of its vertices. This also covers the tips of very tall columns.
local cellSpan=24
local function cluster(surface,owners)
	local groups={}
	for _,batch in surface.batches do
		local boxes=table.create(#batch.pos)
		batch.boxes=boxes
		for i,p in batch.pos do
			local key=V(math.floor(p.X/cellSpan),math.floor(p.Y/cellSpan),math.floor(p.Z/cellSpan))
			local box=groups[key]
			if not box then
				box={lo=p,hi=p}
				groups[key]=box
			end
			boxes[i]=box
			owners[batch.vertices[i]]={box=box,p=p}
		end
		batch.vertices=nil
	end
	local mesh=surface.mesh
	for _,id in mesh:GetFaces() do
		local f=mesh:GetFaceVertices(id)
		local a,b,c=owners[f[1]],owners[f[2]],owners[f[3]]
		local lo=a.p:Min(b.p):Min(c.p)
		local hi=a.p:Max(b.p):Max(c.p)
		for _,i in f do
			local box=owners[i].box
			box.lo=box.lo:Min(lo)
			box.hi=box.hi:Max(hi)
		end
	end
	local boxes={}
	for _,box in groups do
		box.center=(box.lo+box.hi)*.5
		box.radius=(box.hi-box.lo)*.5+V(1,1,1)
		box.lo,box.hi=nil,nil
		boxes[#boxes+1]=box
	end
	surface.boxes=boxes
	surface.frustum=require(script.Parent.Frustum).new()
end
function Cool.scenery(part,mesh,sky,level,env,windmill,reach,fog,tile)
	local pylons=part.Name=="Scene_powerLine1"
	local shader=env and env.shader
	local material=shader and env.materials[part.Name:sub(7)]
	local light=material and env.lights[level]
	if light then shader.warm(light,material.layer) end
	local ids=if (not sky or pylons) and light then {} else nil
	local seen={}
	-- Half-sized groups distribute the same number of samples over
	-- consecutive renders. At 30 Hz or below upload the two together.
	local count=if sky or pylons then 16 elseif level==5 then 8 elseif windmill then 1 else 2
	local clustered=light and level==5 and part.Name=="Scene_holeWall"
	local cells={}
	for i=1,count do cells[i]={ids={},pos={},normal={},colors={},live={},vertices=if clustered then {} else nil} end
	local j=1
	local samples=pylons and tile
	for k,id in (if samples then samples.p else mesh:GetVertices()) do
		local cid=if samples then samples.colors[k] else mesh:GetVertexColors(id)[1]
		local nid=if samples then samples.normals[k] else mesh:GetVertexNormals(id)[1]
		if not cid or not nid then continue end
		local cell=cells[j]
		local i=#cell.ids+1
		cell.ids[i]=cid
		if clustered then cell.vertices[i]=id end
		local point=if samples then id else mesh:GetPosition(id)
		cell.pos[i]=(part.Position+point)*(if sky then 6.25 else 1)
		cell.normal[i]=unit(mesh:GetNormal(nid))
		if ids and not seen[nid] then
			ids[#ids+1]=nid
			seen[nid]=true
		end
		j=j%count+1
	end
	-- Bounds include the longest edge of an incident triangle so all
	-- three colours are present whenever a face touches the viewport.
	reach=reach or (part.Size.Magnitude*(if sky then 6.25 else 1))
	local result={mesh=mesh,batches=cells,sky=sky,level=level,reach=reach,
		pylons=pylons,normals=ids,windmill=windmill,light=light,material=material,shader=shader,
		fog=if fog then V(fog[1],fog[2],fog[3]) else nil,density=fog and fog[4]}
	if clustered then cluster(result,{}) end
	return result
end

-- White skybox and a lit foreground use different exposure. A normal
-- perpendicular to the sun removes the viewport's second lighting pass.
-- Only the synthetic lighting normal is changed. Retain every original
-- facet direction for the material and for the moving windmill.
local function neutralise(surface,cam,sun,turn)
	if not surface.normals then return end
	local view=cam.Parent
	local a,b=view.Ambient,view.LightColor
	if not surface.neutral or surface.a~=a or surface.b~=b then
		surface.a,surface.b=a,b
		if surface.level==5 then
			surface.neutral,surface.exposure=surface.shader.neutral(view,Vector3.zAxis,sun)
		else
			surface.neutral=unit(Vector3.yAxis-sun*sun.Y)
			local h=max(0,sun:Dot(surface.neutral))
			surface.exposure=V(1/math.sqrt(a.R*a.R+h*b.R*b.R),1/math.sqrt(a.G*a.G+h*b.G*b.G),1/math.sqrt(a.B*a.B+h*b.B*b.B))
		end
	end
	local normal=if turn then turn:VectorToObjectSpace(surface.neutral) else surface.neutral
	if surface.lastNormal~=normal then
		local ids=surface.normals
		local values=surface.normvalues or table.create(#ids)
		for i=1,#ids do values[i]=normal end
		surface.mesh:BatchSetValues(ids,values)
		surface.normvalues=values
		surface.lastNormal=normal
	end
end
local function facade(surface,cell,origin,up,axis,factor,sun,turn,right,sx,sy)
	local shader,light,m=surface.shader,surface.light,surface.material
	local values,live=cell.colors,cell.live
	table.clear(live)
	table.clear(values)
	local exposure=surface.exposure
	local reach=surface.reach
	local padX=reach*math.sqrt(1+sx*sx)
	local padY=reach*math.sqrt(1+sy*sy)
	local boxes=cell.boxes
	for i,p in cell.pos do
		if boxes and not boxes[i].visible then continue end
		local q=(if turn then turn*p else p)-origin
		local z=q:Dot(axis)
		if z < -reach or abs(q:Dot(right))>sx*z+padX then continue end
		local altitude=q:Dot(up)
		if abs(altitude)>sy*z+padY then continue end
		local n=cell.normal[i]
		if turn then n=turn:VectorToWorldSpace(n) end
		local y=clamp(.5+altitude*factor/max(z,.01),0,1)
		local c=shader.decor(light,m,n,-unit(q),sun,y,1)
		if surface.fog then c=surface.fog:Lerp(c,math.exp(-surface.density*max(z,0))) end
		if exposure then c*=exposure end
		live[#live+1]=cell.ids[i]
		values[#live]=color(clamp(c.X,0,1),clamp(c.Y,0,1),clamp(c.Z,0,1))
	end
	if #live>0 then surface.mesh:BatchSetValues(live,values) end
end
-- The metal collar has a very large projected face. Interpolating its
-- vertex colours would clip the ends of the gradient to the mesh bounds.
-- Move the UVs over a padded ramp instead. Each front corner has a unique
-- UV handle, even if the underlying position borders a darker side face.
function Cool.collar(part,mesh,lamp)
	local ids,points,uv,used,bevel,normals={},{},{},{},{},{}
	local lamps,intensities={},{}
	-- Keep the built-in white specular lobe off the front of the
	-- purple disc. Reflectance is evaluated in the gradient instead.
	local diffuse=V(-.94,.46,.50).Unit
	for _,face in mesh:GetFaces() do
		local vertices=mesh:GetFaceVertices(face)
		local ns=mesh:GetFaceNormals(face)
		for j,id in mesh:GetFaceUVs(face) do
			if used[id] then continue end
			used[id]=true
			local point=mesh:GetUV(id)
			if point.X<.125 then continue end
			local index=#ids+1
			ids[index]=id
			points[index]=part.Position+mesh:GetPosition(vertices[j])
			if point.X<.75 then
				bevel[index]=if point.X<.25 then -1 else 1
				normals[index]=mesh:GetNormal(ns[j])
			else
				local n=mesh:GetNormal(ns[j])
				local delta=lamp-points[index]
				local light=unit(delta)
				local t=delta:Dot(delta)/(26.73*26.73)
				normals[index]=n
				lamps[index]=light
				intensities[index]=max(0,n:Dot(light))*8*clamp((1-t)*5,0,1)/(1+25*t)
			end
			mesh:SetNormal(ns[j],diffuse)
		end
	end
	return {mesh=mesh,points=points,ids=ids,uv=uv,bevel=bevel,normals=normals,
		lamps=lamps,intensities=intensities,center=part.Position}
end
-- The eight tall frames on the approach to the Baroness use the same
-- screen-space ramp. The lit ridges and small bevels have static UVs.
function Cool.panel(part,mesh)
	local points,ids,values,used={},{},{},{}
	for _,face in mesh:GetFaces() do
		local vertices=mesh:GetFaceVertices(face)
		for index,handle in mesh:GetFaceUVs(face) do
			if used[handle] then continue end
			used[handle]=true
			local u=mesh:GetUV(handle).X
			if u>.18 and u<.32 then
				table.insert(ids,handle)
				table.insert(points,part.Position+mesh:GetPosition(vertices[index]))
			end
		end
	end
	return {mesh=mesh,panel=true,points=points,ids=ids,uv=values,
		rear=if part.Name=="Scene_MetalPlate" then -184 else 15}
end
function Cool.projectPanel(surface,origin,up,axis,factor)
	-- The initial straight is behind the camera beyond the first arch.
	if origin.Z<(surface.rear or 15) and axis.Z<0 then return end
	if surface.eye==origin and surface.up==up and surface.axis==axis and surface.factor==factor then return end
	surface.eye,surface.up,surface.axis,surface.factor=origin,up,axis,factor
	local values=surface.uv
	for i,pos in surface.points do
		local p=pos-origin
		-- Interpolate view depth and height, then sample height/depth.
		-- Projecting each vertex first distorts tall, pitched faces.
		local u=clamp((96+p:Dot(axis))/512,.006,.741)
		local v=clamp(.5+p:Dot(up)*factor/512,.006,.994)
		values[i]=Vector2.new(u,v)
	end
	if #values>0 then surface.mesh:BatchSetValues(surface.ids,values) end
end

local function project(surface,origin,up,axis,factor)
	local values=surface.uv
	for i,pos in surface.points do
		local p=pos-origin
		local y=p:Dot(up)*factor/max(.08,p:Dot(axis))
		local slope=surface.bevel[i]
		if slope and slope<0 then
			-- The narrow strip peeking through the slot sees the sun.
			-- Projected cut edges belong to the adjacent Cool ramp.
			local spec=max(0,surface.normals[i]:Dot(unit(surface.sun-unit(p))))^65
			values[i]=Vector2.new(.137+.102*clamp(.13+spec,0,1),.5)
		elseif slope then
			local ndv=-surface.normals[i]:Dot(unit(p))
			-- Keep separate normals at the lip. The source rim is strongest
			-- at grazing incidence, then vanishes as the camera crosses it.
			local u=clamp(ndv,0,1)
			values[i]=Vector2.new((18.5+27*u)/64,clamp(.5+y/3,.02,.98))
		else
			-- Unity's additive point pass survives the directional
			-- shadow. The half-vector moves with the camera during a jump.
			local half=unit(surface.lamps[i]-unit(p))
			local nh=clamp(surface.normals[i]:Dot(half),0,1)
			local glow=surface.intensities[i]*(.113+2.45*nh^244)
			values[i]=Vector2.new((49.5+13*min(glow,1))/64,clamp(.5+y/3,.02,.98))
		end
	end
	if #values>0 then surface.mesh:BatchSetValues(surface.ids,values) end
end
-- Standard/Cool's ramp (sharedassets1:17) falls from white to black.
-- Below the step the gradient replaces the regular Forward colour.
-- The two materials use opposite signed rims. The long green columns
-- turn very dark at grazing angles while the insulators catch a white rim.
function Cool.city(slime,level,y,nd,nv,spec)
	local shadow=clamp((.404-nd)*48,0,1)
	local q=clamp(1-nv/.3,0,1)
	local rim=q*q*(3-2*q)
	local lit=max(0,nd)
	local k=1-shadow
	if slime then
		local contrast=if level==6 then 1 else .69
		local shine=contrast*spec*.33-6.83*rim
		local light=(1-.75*shadow)*contrast
		-- Suppress a surface reflection on dark green glass.
		return color(clamp(shine+light*(.019+.134*lit)+shadow*(.20588-.159*y),0,1),
			clamp(shine+light*(.016+.262*lit)+shadow*(.018+.285*y),0,1),
			clamp(shine+light*(.034+.044*lit)+shadow*(.20588-.0007*y),0,1))
	end
	local gleam=rim+.12*spec
	return color(min(1,gleam+k*(.31+.63*lit)+shadow*(.43288+.56712*y)),
		min(1,gleam+k*(.27+.64*lit)+shadow*(.26968+.59898*y)),
		min(1,gleam+k*(.38+.60*lit)+shadow*(.63235+.09559*y)))
end

-- All 23 stalks have identical topology. Keep their original geometry
-- visible at every distance. Only the closest on-screen stalks need
-- independent colour IDs for the rim and the moving screen gradient.
function Cool.stalk(mesh)
	local ids,pos,normals={},{},{}
	for _,id in mesh:GetVertices() do
		local normal=mesh:GetVertexNormals(id)[1]
		local shade=mesh:GetVertexColors(id)[1]
		if normal and shade then
			table.insert(ids,shade)
			table.insert(pos,mesh:GetPosition(id))
			table.insert(normals,mesh:GetNormal(normal).Unit)
		end
	end
	return {mesh=mesh,ids=ids,p=pos,n=normals}
end

function Cool.cityView(stalks,lights,parent,level)
	local view={stalks=stalks,slots={},level=level,scores={},selected={}}
	for _,entry in lights do
		local part=entry.part:Clone()
		part.Name="SkylineLight"
		part.Transparency=1
		part.Parent=parent
		table.insert(view.slots,{part=part,source=entry.source,values={},offsets={},normals={}})
	end
	return view
end

local function bindColumn(view,slot,index)
	local base=view.stalks[index]
	local part,s=slot.part,slot.source
	base.Transparency=1
	slot.index=index
	part.Size=base.Size
	part.CFrame=base.CFrame
	part.Transparency=0
	local scale=V(1,base.Size.Y/view.stalks[1].Size.Y,1)
	for i,v in s.p do
		slot.offsets[i]=v*scale
		slot.normals[i]=unit(s.n[i]/scale)
	end
end

function Cool.cityFrame(view,cam,sun)
	if #view.slots==0 then return end
	local cf,fov=cam.CFrame,cam.FieldOfView
	if view.last==cf and view.fov==fov and view.sun==sun then return end
	view.last,view.fov,view.sun=cf,fov,sun
	local eye,up,forward=cf.Position*.16,cf.UpVector,cf.LookVector
	local factor=.5/math.tan(math.rad(fov)*.5)
	local slope=forward.Y/math.sqrt(max(.035^2,1-forward.Y^2))
	-- A tall column can fill the frame while its centre is behind the
	-- camera. Rank the point where the sightline reaches its elevation.
	local scores,selected=view.scores,view.selected
	table.clear(selected)
	for i,base in view.stalks do
		local p=base.Position-eye
		local radial=math.sqrt(p.X*p.X+p.Z*p.Z)
		local height=clamp(radial*slope-p.Y,-base.Size.Y*.5,base.Size.Y*.5)
		local q=p+V(0,height,0)
		local z=q:Dot(forward)
		scores[i]=if z>-.2 then (1.9-z/max(q.Magnitude,.001))*max(radial,.01) else math.huge
	end
	for _,slot in view.slots do
		if slot.index then scores[slot.index]*=.94 end
	end
	for _=1,#view.slots do
		local nearest,best=nil,math.huge
		for i,value in scores do if value<best then best=value nearest=i end end
		if not nearest then break end
		selected[nearest]=true
		scores[nearest]=math.huge
	end
	-- Reuse a light even when two adjacent columns exchange ranks.
	-- This also avoids a visible frame with the baked and lit copies on.
	for _,slot in view.slots do
		local i=slot.index
		if not i then continue end
		if selected[i] then
			selected[i]=nil
		else
			view.stalks[i].Transparency=0
			slot.part.Transparency=1
			slot.index=nil
		end
	end
	for _,slot in view.slots do
		if not slot.index then
			local i=next(selected)
			if not i then continue end
			selected[i]=nil
			bindColumn(view,slot,i)
		end
		local s=slot.source
		local center=view.stalks[slot.index].Position-eye
		for i,v in slot.offsets do
			local q=center+v
			local facing=-unit(q)
			local n=slot.normals[i]
			local t=clamp(.5+factor*q:Dot(up)/max(.001,q:Dot(forward)),0,1)
			local shine=max(0,n:Dot(unit(facing+sun)))^54
			slot.values[i]=Cool.city(true,view.level,t,n:Dot(sun),n:Dot(facing),shine)
		end
		s.mesh:BatchSetValues(s.ids,slot.values)
	end
end

-- The distant meshes were exported 34 ticks after the scene loaded.
-- World angles include the parent's +4 degrees/s on the cloud child.
-- Reflecting Unity's Z flips the handedness of the yaw.
function Cool.vortex(time,cloud)
	return math.rad((34/60-time)*(if cloud then 14 else 4))
end

-- ScrollUVs.LateUpdate advances each offset independently. Roblox
-- texture V goes down, Unity V goes up. Only the eighteen UVs change.
function Cool.cloud(mesh,upper)
	local ids,base,seen={},{},{}
	for _,face in mesh:GetFaces() do
		for _,id in mesh:GetFaceUVs(face) do
			if seen[id] then continue end
			seen[id]=true
			table.insert(ids,id)
			table.insert(base,mesh:GetUV(id))
		end
	end
	return {mesh=mesh,cloud=true,ids=ids,base=base,values={},
		step=if upper then Vector2.new(.010,-.025) else Vector2.new(.025,-.050)}
end

function Cool.reflect(surfaces,cam,sun,tick,force,windmill,intermediate)
	if #surfaces==0 then return end
	local cf=cam.CFrame
	local origin,up,axis=cf.Position,cf.UpVector,cf.LookVector
	local factor=.5/math.tan(math.rad(cam.FieldOfView)*.5)
	for _,surface in surfaces do
		local previous=surface.tick
		if not force and previous==tick then continue end
		local batches=surface.batches
		if intermediate and (not batches or #batches==1) then continue end
		local all=force or not previous or tick<previous
		surface.tick=tick
		if surface.cloud then
			local phase=surface.step*(tick/60)
			local delta=Vector2.new(phase.X%1,-((-phase.Y)%1))
			for i,uv in surface.base do surface.values[i]=uv+delta end
			surface.mesh:BatchSetValues(surface.ids,surface.values)
			continue
		end
		if surface.panel then
			Cool.projectPanel(surface,origin,up,axis,factor)
			continue
		end
		if surface.points then
			local delta=surface.center-origin
			if not force and delta:Dot(axis)<-36 then surface.lastProjection=nil continue end
			-- A 30 Hz client can render only odd ticks for an entire turn.
			-- Use elapsed time so distant specular rims still move, even
			-- after a missed frame, a rewind, or re-entry from behind.
			local last=surface.lastProjection
			if not all and last and tick>=last and tick-last<4 and delta.Magnitude>185 then continue end
			surface.lastProjection=tick
			surface.sun=sun
			project(surface,origin,up,axis,factor)
			continue
		end
		-- Rotate independently of render phase and never catch up a
		-- backlog of missed frames. A cut resets the whole surface.
		local start=surface.batch or 0
		local width=if all then #batches else min(2,#batches,tick-previous)
		surface.batch=(start+width)%#batches
		local turn=surface.windmill and windmill
		if surface.light then
			neutralise(surface,cam,sun,turn)
			local size=cam.Parent.AbsoluteSize
			local sy=.5/factor
			local sx=sy*(if size.Y>1 and size.X>1 then size.X/size.Y else 2)
			-- Prelight a margin on distant shapes. Refresh all on cuts
			-- and on rapid turns.
			if surface.sky or surface.pylons or surface.boxes then
				if not surface.axis or surface.axis:Dot(axis)<.971 then all=true end
				surface.axis=axis
				sx+=.16
				sy+=.13
			end
			if surface.boxes then
				-- A cut along a straight stretch can leave the viewing
				-- direction unchanged. Refresh all groups when the eye
				-- moves past half a lighting cell in one update.
				if surface.origin and (origin-surface.origin).Magnitude>cellSpan*.5 then all=true end
				surface.origin=origin
				local frustum=surface.frustum
				frustum:fit(cf,sy,size.X,size.Y,1)
				for _,box in surface.boxes do
					box.visible=frustum:sees(box.center-origin,box.radius)
				end
			end
			for j,cell in batches do
				if all or (j-1-start)%#batches<width then
					facade(surface,cell,origin,up,axis,factor,sun,turn,cf.RightVector,sx,sy)
				end
			end
			continue
		end
		for j,cell in batches do
			if not all and (j-1-start)%#batches>=width then continue end
			local values,sky=cell.colors,surface.sky
			for i,p in cell.pos do
				local q=p-origin
				local z=q:Dot(axis)
				if z<0 and not all then continue end
				local n=cell.normal[i]
				local y=clamp(.5+q:Dot(up)*factor/max(z,.01),0,1)
				local nd=n:Dot(sun)
				local view=-unit(q)
				local face=clamp((.404-nd)*48,0,1)
				local rim=clamp(1-n:Dot(view)/.3,0,1)
				local edge=rim*rim*(3-2*rim)
				local spec=max(0,n:Dot(unit(view+sun)))^54
				if surface.pylons then
					values[i]=Cool.city(false,surface.level,y,nd,n:Dot(view),spec)
				elseif sky then
					local base=(.36+.60*max(0,nd))*(1-.60*face)
					local k=spec*.72+edge*.23
					values[i]=color(min(1,k+base*.41+face*(.167+.833*y)),
						min(1,k+base*.52+face*(.192+.750*y)),
						min(1,k+base*.99+face*(.669-.198*y)))
				else
					local metal=1-face
					local r=spec*.95+edge*.87
					values[i]=color(min(1,r+face*(.058+.645*y)+metal*(.656-.109*y)),
						min(1,r+face*(.06+.144*y)+metal*(.57+.162*y)),
						min(1,r+face*(.104+.556*y)+metal*(.759-.054*y)))
				end
			end
			surface.mesh:BatchSetValues(cell.ids,values)
		end
	end
end
return Cool
