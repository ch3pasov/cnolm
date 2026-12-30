-- Per-view Standard shading for the ridden coffin. The original UV islands,
-- pivots and facet normals come from Coffin_PLAYER. Keep the heavy meshes
-- fixed-size. Only colour IDs and one neutral lighting normal change.
local service=game:GetService("AssetService")
local Light=require(script.Parent.StandardCool)
local Sun=require(script.Parent.Sun)
local Vehicle={}
Vehicle.__index=Vehicle
local V=Vector3.new
local white=Color3.new(1,1,1)
local clamp,max=math.clamp,math.max
local build=require(script.Parent.FacetTemplate)
function Vehicle.load(env,info,data,sources)
	env.hull={}
	for _,desc in info.models.Coffin_PLAYER do
		local shape={name=desc.name,samples={},material=if desc.frame then "coffinBoostBar" else desc.name}
		local ok,err=pcall(build,shape,desc,data,env.materials)
		if shape.scratch then shape.scratch:Destroy() shape.scratch=nil end
		if not ok then
			env.hull=nil
			warn("CNOLM | vehicle material fallback",err)
			break
		end
		env.hull[shape.name]=shape
		table.insert(sources,shape.template)
	end
end
local function surface(part)
	if part.Name~="Gauge" then return part.Name end
	return if part.CFrame.X<0 then "boostBarLeft" else "boostBarRight"
end
local function attach(state,model,env,wood,last)
	for _,old in model:GetChildren() do
		local name=surface(old)
		local s=env.hull[name]
		if not s then continue end
		local mesh=if last then s.template else assert(service:CreateEditableMeshAsync(Content.fromObject(s.template),{FixedSize=true}),name)
		local slot={old=old,mesh=mesh,trim=name=="coffinGoldTrim",shape=s,ids={},tags=last and {},values=table.create(#s.samples)}
		state.pieces[#state.pieces+1]=slot
		for _,id in mesh:GetColors() do
			local value=mesh:GetColor(id)
			local i=math.round(value.R*255)+256*math.round(value.G*255)
			assert(i>=1 and i<=#s.samples and not slot.ids[i],name.." colours")
			slot.ids[i]=id
			if last then slot.tags[id]=value end
			mesh:SetColor(id,white)
		end
		assert(#slot.ids==#s.samples and #mesh:GetNormals()==1,name.." topology")
		slot.normal=mesh:GetNormals()[1]
		local p=service:CreateMeshPartAsync(Content.fromObject(mesh),{CollisionFidelity=Enum.CollisionFidelity.Box})
		slot.part=p
		p.Name=old.Name
		p.Anchored=true
		p.CanCollide,p.CanTouch,p.CanQuery,p.CastShadow=false,false,false,false
		slot.emissive=name=="boostBarLeft" or name=="boostBarRight"
		p.Material=if slot.emissive then Enum.Material.Neon else Enum.Material.SmoothPlastic
		p.Color=white
		p.Transparency=old.Transparency
		p.CFrame=old.CFrame
		p.Size=old.Size
		slot.rest=p.Size
		if name=="coffinBasic" then p.TextureContent=wood end
	end
	assert(#state.pieces==5,"Incomplete vehicle")
	for _,slot in state.pieces do
		slot.part.Parent=model
		slot.old:Destroy()
		slot.old=nil
	end
end
-- Shared materials are driven by their owner's view. The second
-- viewport can move before the first, or keep drawing after a win.
-- Resolve both gauges while they are still in model space.
function Vehicle:follow(model)
	for _,part in model:GetChildren() do
		local name=surface(part)
		for _,slot in self.pieces do
			if slot.shape.name==name then slot.owner=part break end
		end
	end
end
function Vehicle.new(model,road,env,wood,last)
	if not env or not env.hull or not env.lights[road.level] or not wood then return end
	local light=env.lights[road.level]
	for _,surface in env.hull do
		local sample=surface.samples[1]
		if sample then Light.warm(light,sample.material.layer) end
	end
	local state=setmetatable({pieces={},light=light,map=road.sun},Vehicle)
	local ok,err=pcall(attach,state,model,env,wood,last)
	if not ok then
		state:destroy()
		warn("CNOLM | static vehicle finish",err)
		return nil
	end
	return state
end
function Vehicle:destroy()
	for _,s in self.pieces do
		if s.part then s.part:Destroy() end
		-- Borrow the original only after every other copy has been made.
		-- Restore its ordinal map before another course can use the template.
		if s.tags then
			for id,value in s.tags do s.mesh:SetColor(id,value) end
			if s.normal then s.mesh:SetNormal(s.normal,Vector3.yAxis) end
		else s.mesh:Destroy() end
	end
	table.clear(self.pieces)
end

local function coat(light,slot,part,origin,angle,sun,neutral,pass,reciprocal)
	local frame=part.CFrame
	local m=slot.mesh
	m:SetNormal(slot.normal,frame:VectorToObjectSpace(neutral))
	local points=slot.shape.samples
	local out=slot.values
	local gain=if slot.shape.name=="coffinBasic" then 1/.72 else 1
	-- The Standard fade pass has no screen-space shadow sampler.
	if slot.shape.name=="coffinBoostGlass" then pass=1 end
	local scale=part.Size/slot.rest
	for i,p in points do
		local offset=origin-frame*(p.p*scale)
		local dir=if offset.Magnitude>.001 then offset.Unit else angle
		local n=frame:VectorToWorldSpace(p.n)
		-- Preserve the last value of back-facing patches. Keep a margin
		-- for interpolated normals along the bevels of the lid.
		if n:Dot(dir)<-.27 and out[i] then continue end
		local lit=Light.standard(light,p.material,n,dir,sun,pass)
		if slot.emissive then
			-- In a ViewportFrame Neon is independent of both lights. A
			-- neutral ramp gives RGB_out = 3.6 * RGB_in^2 to saturation.
			out[i]=Color3.new(math.sqrt(max(0,lit.X)/3.6),math.sqrt(max(0,lit.Y)/3.6),math.sqrt(max(0,lit.Z)/3.6))
		else
			lit*=gain*reciprocal
			out[i]=Color3.new(clamp(lit.X,0,1),clamp(lit.Y,0,1),clamp(lit.Z,0,1))
		end
	end
	m:BatchSetValues(slot.ids,out)
end
-- At a cast edge, interpolate coverage across the projected hull. Do
-- not attenuate the sky, the gauge emission, or the reflection probe.
local function visibility(map,cf)
	if not map then return 1 end
	local p=cf.Position+.075*cf.UpVector
	local front,side=cf.LookVector*.72,cf.RightVector*.28
	local center=Sun.visible(map,p)
	local corners=Sun.visible(map,p+front+side)+Sun.visible(map,p+front-side)
		+Sun.visible(map,p-front+side)+Sun.visible(map,p-front-side)
	return .2*(center+corners)
end
function Vehicle:draw(cf,cam,view,pass,paint,trim)
	local eye=cam.Position-cf.Position
	if eye:Dot(cam.LookVector)>1.28 or eye.Magnitude>90 then return end
	pass=pass or visibility(self.map,cf)
	local edge=self.pass~=pass
	if trim==nil then trim=paint end
	self.pass=pass
	local dir=if eye.Magnitude<.001 then -cam.LookVector else eye.Unit
	local sun=-view.LightDirection.Unit
	local normal,reciprocal=Light.neutral(view,dir,sun)
	for _,slot in self.pieces do
		local part=slot.owner or slot.part
		local visible=part.Transparency<1
		if visible then
			if edge or not slot.visible or (if slot.trim then trim else paint)~=false then
				coat(self.light,slot,part,cam.Position,dir,sun,normal,pass,reciprocal)
			else
				-- The frame still moves between paint passes. Keep the
				-- viewport's neutral normal aligned to avoid a second flash.
				slot.mesh:SetNormal(slot.normal,part.CFrame:VectorToObjectSpace(normal))
			end
		end
		slot.visible=visible
	end
end
return Vehicle
