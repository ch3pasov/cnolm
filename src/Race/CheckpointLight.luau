-- Standard, resources.assets:22. The USB plug, wire, hand and battery
-- housing use the same painted texture. Their normals see the current
-- level's sky, sun and reflection probe. A second camera needs its own
-- specular highlights, but can reuse the templates and material tables.
local service=game:GetService("AssetService")
local build=require(script.Parent.FacetTemplate)
local Light=require(script.Parent.StandardCool)
local Sun=require(script.Parent.Sun)
local Checkpoint={}
local clamp=math.clamp
local white=Color3.new(1,1,1)
local C=Color3.new
local channels={checkpoint="checkpoint",checkpointHand="checkpoint",checkpointLining="checkpoint",batteryIndicator1="batteryIndicator1"}

function Checkpoint.load(env,info,data,sources)
	if not env.materials.checkpoint then return end
	local shapes={}
	for _,d in info.models.Orb_Checkpoint do
		local key=channels[d.name]
		if not key or not d.normals then continue end
		local shape={name=d.name,material=key,textured=key=="checkpoint",samples={},cells=3}
		local ok,err=pcall(build,shape,d,data,env.materials)
		if shape.scratch then shape.scratch:Destroy() shape.scratch=nil end
		if not ok then
			warn("CNOLM | static checkpoint material",err)
			continue
		end
		table.insert(sources,shape.template)
		shapes[d.name]=shape
	end
	env.checkpoints=shapes
end

-- The fixed mesh may renumber attributes when cloned. Colour tags in
-- the template identify each patch irrespective of the clone's ordering.
local function attach(slot,source)
	local shape=slot.shape
	local mesh=assert(service:CreateEditableMeshAsync(Content.fromObject(shape.template),{FixedSize=true}),shape.name)
	slot.mesh=mesh
	local ids=slot.ids
	for _,id in mesh:GetColors() do
		local c=mesh:GetColor(id)
		local i=math.round(c.R*255)+256*math.round(c.G*255)
		assert(i>=1 and i<=#shape.samples and not ids[i],shape.name.." colour")
		ids[i]=id
		mesh:SetColor(id,white)
	end
	assert(#ids==#shape.samples and #mesh:GetNormals()==1,shape.name.." topology")
	slot.normal=mesh:GetNormals()[1]
	local p=service:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
	slot.part=p
	p.Name=source.Name
	p.Anchored=true
	p.CanCollide,p.CanTouch,p.CanQuery,p.CastShadow=false,false,false,false
	p.Material=Enum.Material.SmoothPlastic
	p.Color=white
	p.Transparency=source.Transparency
	p.Size=source.Size
	p.CFrame=source.CFrame
	p.TextureContent=source.TextureContent
	pcall(function() p.DoubleSided=source.DoubleSided end)
end

function Checkpoint.create(shape,source,light,map)
	local slot={shape=shape,rest=source.Size,light=light,map=map,base=shape.name=="checkpoint",
		battery=shape.material=="batteryIndicator1",ids={},values=table.create(#shape.samples),visibility={}}
	local ok,err=pcall(attach,slot,source)
	if not ok then
		if slot.part then slot.part:Destroy() end
		if slot.mesh then slot.mesh:Destroy() end
		warn("CNOLM | checkpoint material fallback",err)
		return nil
	end
	Light.warm(light,shape.samples[1].material.layer)
	return slot
end

function Checkpoint.draw(slot,part,cam,sun,view,fill,cut)
	local frame=part.CFrame
	local offset=cam.Position-frame.Position
	local range=offset.Magnitude
	local dir=if range>.001 then offset.Unit else -cam.LookVector
	-- The wire is static. Its shadow changes only when a different
	-- course is loaded. Rotating and moving pieces use fresh probes.
	if not cut and slot.last then
		local dot=dir:Dot(slot.last)
		local stride=if range>220 then .005 elseif range>95 then .001 else .00005
		if not slot.battery and dot>1-stride and frame.LookVector:Dot(slot.axis)>1-stride then return end
	end
	slot.last,slot.axis=dir,frame.LookVector
	local scale=part.Size/slot.rest
	local normal,gain=Light.neutral(view,dir,sun)
	slot.mesh:SetNormal(slot.normal,(frame:VectorToObjectSpace(normal)*scale).Unit)
	local material=slot.shape.samples[1].material
	local pigment
	if slot.battery then
		-- The battery is a Standard material with animated _Color.
		-- Its asset already contains the starting colour. Substitute
		-- the live pigment before evaluating specular and diffuse.
		pigment=Vector3.new(fill.R,fill.G,fill.B)
		material=slot.fill or table.clone(material)
		slot.fill=material
		material.diffuse=pigment*.77908365
	end
	local origin=frame:PointToObjectSpace(cam.Position)
	local incoming=frame:VectorToObjectSpace(sun)
	local out=slot.values
	local dynamic=if slot.base then nil else Sun.visible(slot.map,frame.Position)
	for i,patch in slot.shape.samples do
		local p=patch.p*scale
		local n=(patch.n/scale).Unit
		local ray=origin-p
		if n:Dot(ray)<-.28*ray.Magnitude and out[i] then continue end
		local visible=dynamic or slot.visibility[i]
		if not visible and n:Dot(incoming)>0 then
			visible=Sun.visible(slot.map,frame*p)
			slot.visibility[i]=visible
		end
		local eye=if ray.Magnitude>.00001 then frame:VectorToWorldSpace(ray.Unit) else dir
		local rgb=Light.standard(slot.light,material,frame:VectorToWorldSpace(n),eye,sun,visible or 1)*gain
		out[i]=C(clamp(rgb.X,0,1),clamp(rgb.Y,0,1),clamp(rgb.Z,0,1))
	end
	slot.mesh:BatchSetValues(slot.ids,out)
end
return Checkpoint
