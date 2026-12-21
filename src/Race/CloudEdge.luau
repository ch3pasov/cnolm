-- level9:1091 and level6:603, Cloud Edge Particles. Both arcs are fixed
-- in the world. The second emitter is tilted, with a stronger updraft.
local R=if game then nil else require("@lune/roblox")
local V,C=(Vector3 or R.Vector3).new,(CFrame or R.CFrame).new
local Edge={}
Edge.__index=Edge
local funnelScale=if game then require(script.Parent.Funnel).scale else .008
local count=250
local radius=861.4419555664062
local arc=math.rad(161.1000061)
local lift=44.145
local step=1.2 -- physics ticks per birth
local position=V(0,-387,679)
local gothCenter=V(-30.28897,-1651,-610)
local gothY=V(3.25841228e-7,-.133309364,-.991074443)
local function scalar(t,lo,hi) return math.clamp((t-lo)/(hi-lo),0,1) end

-- v' = .9 * (v + 30g/60). The first update only integrates the
-- fraction of that tick following emission. Sum the geometric series.
function Edge.rise(ticks,partial,goth)
	local f=math.min(ticks,partial)
	local first=4.905*.9*f
	local whole=math.max(0,ticks-f)
	local decay=.9^whole
	local speed=lift+(first-lift)*decay
	local h=(first*f+lift*whole+(first-lift)*9*(1-decay))/60
	if goth then return h*(100/30),speed*(100/30) end
	return h,speed
end
function Edge.shape(t)
	local size=.48593860865+t*t*(.03030044+t*.24566579)
	local alpha=scalar(t,0,10601/65535)*(1-scalar(t,40670/65535,1))
	return size,alpha
end
function Edge.origin(angle,goth)
	if goth then
		return gothCenter+(gothY*math.sin(angle)-V(math.cos(angle),0,0))*1546.30004883
	end
	return position+V(-radius*math.cos(angle),0,-radius*math.sin(angle))
end
function Edge.sample(i,seed,goth)
	-- Address dots by their birth instant, including the prewarmed cycle.
	-- Culling a view cannot change the sequence observed by the other one.
	local x=(seed+(i+count+1)*104729)%2147483647
	local function fraction()
		x=x*48271%2147483647
		return x/2147483647
	end
	fraction()
	local center=Edge.origin((if goth then math.pi else arc)*fraction(),goth)
	local size=if goth then 750+1250*fraction() else 200+300*fraction()
	local spin=math.rad(90*fraction()-45)
	local start=(6*i-1)/5
	return {index=i,start=start,partial=math.ceil(start)-start,
		base=center,cos=math.cos(spin),sin=math.sin(spin),size=size}
end

function Edge.prime()
	require(script.Parent.CardMesh)(count,Vector3.zAxis,true)
end
local function allocate(self,texture)
	local mesh,ids,colors=require(script.Parent.CardMesh)(count,Vector3.zAxis)
	self.mesh,self.ids,self.colors=mesh,ids,colors
	local base=if self.goth then Color3.new(1,1,1) else Color3.new()
	for _,cid in colors do mesh:SetColor(cid,base) mesh:SetColorAlpha(cid,0) end
	local part=game:GetService("AssetService"):CreateMeshPartAsync(Content.fromObject(mesh),
		{CollisionFidelity=Enum.CollisionFidelity.Box})
	self.part=part
	part.Name="CloudEdge"
	part.Anchored=true
	part.CanCollide=false
	part.CanQuery=false
	part.CanTouch=false
	part.CastShadow=false
	part.TextureContent=texture
	part.Color=base
	part.Material=Enum.Material.SmoothPlastic
	part.Transparency=.001
	if self.goth then
		-- The two triangles already face the lens. Double-sided
		-- lighting would flip the neutral normal at grazing angles.
		self.normal=mesh:GetNormals()[1]
		self.neutral=require(script.Parent.StandardCool).neutral
	else
		pcall(function() part.DoubleSided=true end)
	end
end

function Edge.new(camera,texture,seed,goth,visibility)
	local self=setmetatable({camera=camera,seed=seed,slots={},pts={},visible=0,goth=goth,visibility=visibility},Edge)
	local ok,err=pcall(allocate,self,texture)
	if not ok then
		self:destroy()
		warn("CNOLM | Cloud edge",err)
		return nil
	end
	if visibility then self.sprite={part=self.part} end
	return self
end
function Edge:draw(time,lighting)
	local camera=self.camera
	local goth=self.goth
	local scale=if goth then .16 else funnelScale
	local cf=camera.CFrame
	local frame=math.floor(time*60+.5)
	if self.previous==cf and self.frame==frame then return end
	self.previous,self.frame=cf,frame
	local tick=math.floor((frame+.2)/step)
	local origin=cf.Position/scale
	local right,up,look=cf.RightVector,cf.UpVector,cf.LookVector
	local focal=.5/math.tan(math.rad(camera.FieldOfView)*.5)
	local viewport=camera.Parent.AbsoluteSize
	local width=if viewport.Y>1 and viewport.X>1 then .5*viewport.X/viewport.Y else 1.4
	local pts,mesh=self.pts,self.mesh
	local used=0
	if goth and self.axis~=look then
		-- The source uses unlit translucent sprites. A fixed +Z normal
		-- made a white specular streak follow the camera over the cloud.
		-- The sky camera provides the projection. Composite renders
		-- these cards under the foreground light, not the sky light.
		local normal=self.neutral(lighting,-look,-lighting.LightDirection.Unit)
		mesh:SetNormal(self.normal,normal)
		self.axis=look
	end
	for j=tick-count+1,tick do
		local slot=j%count+1
		local p=self.slots[slot]
		if not p or p.index~=j then
			p=Edge.sample(j,self.seed,goth)
			self.slots[slot]=p
		end
		local age=frame-p.start
		local pos=p.base-origin+Vector3.yAxis*Edge.rise(age,p.partial,goth)
		local z=pos:Dot(look)
		if z<1 then continue end
		local size,alpha=Edge.shape(age/300)
		local half=math.min(size*p.size,3.77*z/(2*focal))
		if alpha<.001 or math.abs(pos:Dot(up))>.5*z/focal+1.415*half then continue end
		if goth and math.abs(pos:Dot(right))>width*z/focal+1.415*half then continue end
		local i=used*4
		local x=(right*p.cos-up*p.sin)*(half*scale)
		local y=(up*p.cos+right*p.sin)*(half*scale)
		local q=pos*scale
		pts[i+1],pts[i+2],pts[i+3],pts[i+4]=q-x-y,q+x-y,q+x+y,q-x+y
		used+=1
		if goth then
			-- Particles/Alpha Blended multiplies the RGB by two. The
			-- green and blue channels rise from 41 to 255 over 0.897 s.
			local tint=2*(41+214*math.min(1,age*(65535/(300*11758))))/(255*255)
			local fog=1-math.exp(-.00008*z)
			-- Match the translucent layer over the distant silhouette.
			-- Measured with and without the emitter at the same eye.
			local light=.88
			mesh:SetColor(self.colors[used],Color3.new(0,
				light*(77*tint*(1-fog)+.26531434*fog),light*(70*tint*(1-fog)+.35294116*fog)))
		end
		mesh:SetColorAlpha(self.colors[used],alpha)
	end
	for i=used+1,self.visible do mesh:SetColorAlpha(self.colors[i],0) end
	for i=used*4+1,count*4 do pts[i]=Vector3.zero end
	self.visible=used
	-- A long stretch facing away from the emitter can leave a stale
	-- texture handle. Re-enter with the same pixels and share them
	-- across both players, as for the other offscreen props.
	if self.sprite then self.visibility(self.sprite,used~=0) end
	if used==0 then self.part.Parent=nil return end
	mesh:BatchSetValues(self.ids,pts)
	self.part.CFrame=C(cf.Position)
	if not self.part.Parent then self.part.Parent=camera.Parent end
end
function Edge:destroy()
	if self.sprite then self.visibility(self.sprite,false) self.sprite=nil end
	if self.part then self.part:Destroy() end
	if self.mesh then self.mesh:Destroy() end
end
return Edge
