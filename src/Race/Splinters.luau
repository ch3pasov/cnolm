-- Each rider can break both shells twice. The cuts are common to both
-- views. The reflected environment and specular highlights are per eye.
local service=game:GetService("AssetService")
local Light=require(script.Parent.StandardCool)
local Sun=require(script.Parent.Sun)
local Splinters={}
local pools={}
local V=Vector3.new
local white=Color3.new(1,1,1)
local brass=Color3.new(.8308824,.603490233,.1466263)
local tint=Color3.new
local sqrt,clamp=math.sqrt,math.clamp

-- Studio allows only a few variable-topology meshes at once. Allocate
-- compact fixed-size triangle lists, largest first. Each corner has its
-- own position and colour. Keep UVs and smooth normals on the cut shape
-- for computing the finish. Prelit metal needs no per-corner GPU copies.
-- The last unused triangles collapse to the centre of the shard.
local capacity={900,580,430,360,280,220,190,168}
local function template(slot,limit)
	local source=assert(service:CreateEditableMesh(),"Shard mesh budget")
	slot.mesh=source
	local pos={V(-.5,-.5,-.5),V(.5,-.5,.5),V(0,.5,.5)}
	local up=source:AddNormal(Vector3.yAxis)
	local flat={up,up,up}
	local plain=source:AddUV(Vector2.zero)
	for i=1,limit do
		local vi,ci={},{}
		for k,v in pos do
			local offset=(i-1)/limit
			vi[k]=source:AddVertex(v*(1-offset*.5))
			local j=(i-1)*3+k
			ci[k]=source:AddColor(Color3.fromRGB(j%256,math.floor(j/256),0),1)
		end
		local f=source:AddTriangle(vi[1],vi[2],vi[3])
		source:SetFaceNormals(f,flat)
		source:SetFaceUVs(f,{plain,plain,plain})
		source:SetFaceColors(f,ci)
	end
	source:RemoveUnused()
	return source
end

local function create(slot,limit,existing,discardRest)
	local source=existing or template(slot,limit)
	local mesh=assert(service:CreateEditableMeshAsync(Content.fromObject(source),{FixedSize=true}),"Fixed mesh budget")
	if not existing then source:Destroy() end
	slot.mesh=mesh
	local vi,ci={},{}
	for _,f in mesh:GetFaces() do
		local v,c=mesh:GetFaceVertices(f),mesh:GetFaceColors(f)
		for k=1,3 do
			vi[#vi+1],ci[#ci+1]=v[k],c[k]
		end
	end
	-- Validate the handles referenced by faces after fixing topology.
	local function independent(ids)
		local used={}
		for _,id in ids do
			if used[id] then return false end
			used[id]=true
		end
		return #ids==limit*3
	end
	assert(independent(vi) and independent(ci),"Mesh optimizer merged shard corners")
	slot.vi,slot.ci=vi,ci
	if not existing and not discardRest then
		slot.rest,slot.tags={},{}
		for j,id in vi do
			slot.rest[j]=mesh:GetPosition(id)
			slot.tags[j]=mesh:GetColor(ci[j])
		end
	end
	local part=service:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	slot.part=part
	part.Anchored=true
	part.CanCollide=false
	part.CanQuery=false
	part.CanTouch=false
	part.CastShadow=false
	part.Material=Enum.Material.SmoothPlastic
	pcall(function() part.DoubleSided=false end)
end

-- A short-lived independent list of triangles for the lounge.
-- It never consumes a slot from an active player's shell pool.
function Splinters.surface(limit)
	local slot={}
	local ok,err=pcall(create,slot,limit,nil,true)
	if ok then return slot end
	if slot.mesh then slot.mesh:Destroy() end
	if slot.part then slot.part:Destroy() end
	return nil,err
end
function Splinters.ready(count)
	return pools[count]~=nil
end

function Splinters.trim(all)
	for i=if all then 1 else 2,4 do
		if pools[i] then
			for _,slot in pools[i] do
				slot.part:Destroy()
				slot.mesh:Destroy()
			end
			pools[i]=nil
		end
	end
end

function Splinters.prepare(count,shared)
	-- A previous crash can leave hundreds of collapsed faces at zero.
	-- Restore unique handles before making immutable copies for split play.
	if count==2 and pools[1] and not pools[2] then
		for _,slot in pools[1] do
			if slot.source then
				slot.mesh:BatchSetValues(slot.vi,slot.rest)
				slot.mesh:BatchSetValues(slot.ci,slot.tags)
				slot.source=nil
				slot.piece=nil
			end
		end
	end
	for id=1,if count==1 then 1 elseif shared then 2 else 4 do
		if pools[id] then continue end
		local slots={}
		for k=1,8 do
			slots[k]={}
			local other=pools[1] and pools[1][k]
			local ok,err=pcall(create,slots[k],capacity[k],other and other.mesh)
			if not ok then
				for _,slot in slots do
					if slot.part then slot.part:Destroy() end
					if slot.mesh then slot.mesh:Destroy() end
				end
				warn("CNOLM | recorded fragments",err)
				return
			end
		end
		pools[id]=slots
	end
end

local function recut(slot,shape)
	local size=shape.size:Max(V(.001,.001,.001))
	local ids=shape.indices
	assert(#ids<=#slot.vi,"Fragment exceeds reserved size")
	local pos={}
	local active,keys={},{}
	local samples,patches={},{}
	for j,id in ids do
		local v=shape.vertices[id]
		pos[j]=(v.p-shape.pivot)/size
		local patch=patches[id]
		if not patch then
			patch=#samples+1
			patches[id]=patch
			samples[patch]={p=v.p-shape.pivot,n=v.n}
		end
		active[j]=slot.ci[j]
		keys[j]=patch
	end
	for j=#ids+1,#slot.vi do
		pos[j]=Vector3.zero
	end
	slot.mesh:BatchSetValues(slot.vi,pos)
	slot.active,slot.keys,slot.samples=active,keys,samples
	slot.values,slot.paint=table.create(#active),table.create(#samples)
	return size
end

local function place(parent,pool,crash,lit)
	local pieces=table.clone(crash.pieces)
	table.sort(pieces,function(a,b)
		local x,y=#a.shape.indices,#b.shape.indices
		return x>y or (x==y and a.name<b.name)
	end)
	for j,piece in pieces do
		local slot=pool[j]
		local shape=piece.shape
		if slot.source~=shape then
			slot.source=nil
			slot.size=recut(slot,shape)
			slot.source=shape
		end
		local part=slot.part:Clone()
		part.Name=piece.name
		part:SetAttribute("Triangles",#shape.indices/3)
		part.Size=slot.size
		-- FastHull flattens both submeshes into one. Both materials
		-- subsequently render it. The gold pass wins at equal depth
		-- for both halves in the ordinary and isolated camera controls.
		part.Color=if lit then white else brass
		if lit then part.Material=Enum.Material.Neon end
		slot.piece=piece
		if not lit then slot.mesh:BatchSetValues(slot.active,table.create(#slot.active,white)) end
		part.Parent=parent
	end
	parent:SetAttribute("Cut",true)
end

local function slots(id,viewer)
	return pools[if viewer==2 then id+2 else id]
end
function Splinters.place(parent,crash,viewer,lit)
	local pool=slots(crash.id,viewer) or pools[crash.id]
	if not pool then return false end
	local ok,err=pcall(place,parent,pool,crash,lit)
	if not ok then
		parent:ClearAllChildren()
		warn("CNOLM | cut mesh fallback",err)
	end
	return ok
end

-- The neutral Neon pass has no second light. Its response in this
-- ViewportFrame is the same 3.6 * colour^2 as the boost gauge.
local function channel(c)
	return sqrt(clamp(c,0,1)/3.6)
end
function Splinters.draw(group,crash,view,camera,road,env,viewer,fragments)
	local pool=slots(crash.id,viewer)
	if road.sharedFinish then pool=if crash.id==viewer then pools[crash.id] else nil end
	if not pool or not env or not group:GetAttribute("Cut") then return end
	local light,mat=env.lights[road.level],env.materials.coffinGoldTrim
	local sun,origin=-view.LightDirection.Unit,camera.Position
	for i=1,#crash.pieces do
		local slot=pool[i]
		local piece=slot.piece
		local cf=fragments and fragments[piece.name]
		local rotation=cf or piece.rotation
		local pos=if cf then cf.Position else piece.pos
		local eye=origin-pos
		if eye:Dot(camera.LookVector)>2 or eye.Magnitude>90 then continue end
		local pass=Sun.visible(road.sun,pos)
		local values,paint=slot.values,slot.paint
		for j,q in slot.samples do
			local ray=eye-rotation:VectorToWorldSpace(q.p)
			local dir=if ray.Magnitude>.001 then ray.Unit else -camera.LookVector
			local n=rotation:VectorToWorldSpace(q.n)
			local rgb=Light.standard(light,mat,n,dir,sun,pass)
			paint[j]=tint(channel(rgb.X),channel(rgb.Y),channel(rgb.Z))
		end
		for j,key in slot.keys do values[j]=paint[key] end
		slot.mesh:BatchSetValues(slot.active,values)
	end
end
return Splinters
