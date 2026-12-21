-- Orthographic OverlayUI pivots. Meshes and glyphs come from tools/stone.py.
local Meter=require(script.Parent.Meter)
local Local=require(script.Parent.LocalMeshes)
local ContinueView=require(script.Parent.ContinueView)
local Tombstone={}
Tombstone.__index=Tombstone
local C,V=CFrame.new,Vector3.new
local half=1.18
local zLens=24
local sparePivot=V(-.121664055,-1.01599121,-1.95793986)
local lifePivot=V(-.128856257,-1.0510025,-1.96032357)
local scorePivot=V(.09319865,-1.01608276,-1.95779049)
local numberPivot=V(.09877177,-1.0510025,-1.96031523)
local function record(part)
	return {part=part,origin=part.CFrame,size=part.Size}
end
local function pose(obj,pivot,scale,childPivot,childScale)
	local point=obj.origin.Position
	if childPivot then point=childPivot+(point-childPivot)*childScale end
	local size=scale*(childScale or 1)
	local p=obj.part
	-- The life digit is briefly 0.0004 of its full height.
	p.Transparency=if size<.008 then 1 else 0
	if size>=.008 then
		p.Size=obj.size*size
		p.CFrame=C(pivot+(point-pivot)*scale)*obj.origin.Rotation
	end
end
local slots={-.12937191,.02128330,.09825613,.17609653}
local height=.27

function Tombstone.new(parent)
	local self=setmetatable({templates={},slots={},lid={},charge=0,lives=0,points=0},Tombstone)
	local view=Instance.new("ViewportFrame")
	self.root=view
	view.Name="Tombstone"
	view.BackgroundTransparency=1
	view.AnchorPoint=Vector2.new(.5,1)
	view.Position=UDim2.fromScale(.5,1)
	view.Size=UDim2.fromScale(1,height)
	local square=Instance.new("UIAspectRatioConstraint",view)
	square.AspectType=Enum.AspectType.ScaleWithParentSize
	square.DominantAxis=Enum.DominantAxis.Height
	square.AspectRatio=1
	view.Ambient=Color3.fromRGB(255,244,255)
	view.LightColor=Color3.fromRGB(139,136,135)
	view.LightDirection=Vector3.new(-.45,-1,-.35).Unit
	local camera=Instance.new("Camera",view)
	-- Keep the original depth order with a long lens centred on the
	-- cropped output. At the pivot a unit occupies exactly H/(2*1.18).
	camera.CFrame=C(0,-(1-height)*half,zLens-2)
	camera.FieldOfView=math.deg(2*math.atan(height*half/zLens))
	view.CurrentCamera=camera
	Local.place(view,"Tombstone",C())
	for _,p in view:GetChildren() do
		if p.Name:match("^Digit") then
			self.templates[p.Name:sub(-1)]=p
			p.Parent=nil
		elseif p.Name=="SpareLabel" then self.spare=record(p)
		elseif p.Name=="PointsLabel" then self.label=record(p)
		elseif p.Name=="Foot0" then self.band=p
		elseif p.Name:match("^Crown") or p.Name=="Light" then
			table.insert(self.lid,record(p))
			if p.Name=="Crown0" then self.edge=p end
			if p.Name=="CrownSpill" then self.spill=p end
			if p.Name=="Light" then self.light=p end
		end
	end
	view.Parent=parent
	local function fit()
		local s=parent.AbsoluteSize
		local maxWidth=s.X*.34
		local h=math.min(height,maxWidth/math.max(1,s.Y))
		view.Size=UDim2.fromScale(1,h)
	end
	parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return self
end
function Tombstone:draw(p,dt,instant,sim)
	local active=p.mode=="ride"
	if instant then self.charge=0 end
	self.charge=Meter.charge(self.charge,p.charge,dt,active)
	if p.mode=="out" and Local.available("Continue") then
		self.root.Visible=false
		self.ending=self.ending or ContinueView.new(self.root.Parent)
		self.ending:draw(sim,p,self.charge)
		return
	elseif self.ending then
		self.root.Visible=sim.road.level~=0
		self.ending.root.Visible=false
		self.ending.player=nil
	end
	local shift=C(0,self.charge*.5*.4247268,0)
	for _,o in self.lid do o.part.CFrame=shift*o.origin end
	local intensity=Meter.intensity(self.charge)/8
	self.light.Color=Color3.fromRGB(9,117+138*intensity,18+19*intensity)
	-- The cap moves with the two 0.37-unit point lights. Their spill on
	-- the lower metal band decreases as the cap rises.
	if self.spill then self.spill.Transparency=1-.99*intensity end
	if self.edge then self.edge.Color=Color3.fromRGB(111,86+36*intensity,114) end
	if self.band then self.band.Color=Color3.fromRGB(108,90+126*intensity*(1-self.charge),103) end
	local life,digit,points,changed=Meter.step(self,p.lives,p.points,dt)
	if changed or not self.slots[1] then
		local values=Meter.text(p.lives,p.points)
		for i,x in slots do
			local id=values:sub(i,i)
			local old=self.slots[i]
			if old and old.part.Name=="Digit"..id then continue end
			if old then old.part:Destroy() end
			local glyph=self.templates[id]:Clone()
			glyph.CFrame=C(x,0,0)*glyph.CFrame
			glyph.Parent=self.root
			self.slots[i]=record(glyph)
		end
	end
	if changed or self.a~=life or self.b~=digit then
		pose(self.spare,sparePivot,life)
		pose(self.slots[1],sparePivot,life,lifePivot,digit)
		self.a,self.b=life,digit
	end
	if changed or self.c~=points then
		pose(self.label,scorePivot,points)
		for i=2,4 do pose(self.slots[i],scorePivot,points,numberPivot,points) end
		self.c=points
	end
end
function Tombstone:destroy()
	if self.ending then self.ending:destroy() end
	for _,p in self.templates do p:Destroy() end
	self.root:Destroy()
end
return Tombstone
