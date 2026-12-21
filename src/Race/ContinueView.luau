-- Full-height OverlayUI for the last life. Use the actual stone,
-- RIP letters, font and animated counter on the same moving transform.
local SceneTime=require(script.Parent.SceneTime)
local Local=require(script.Parent.LocalMeshes)
local Defeat=require(script.Parent.Defeat)
local Meter=require(script.Parent.Meter)
local View={}
View.__index=View
local C,V,A=CFrame.new,Vector3.new,CFrame.Angles
local S=UDim2.fromScale
local slots={-.12937191,.02128330,.09825613,.17609653}
local basis=.4247268
local lifePivot=V(-.20861706,.62227783,.04546)/basis
local scorePivot=V(-.00054467,.6219574,.044794)/basis
local random=Random.new()

function View.new(parent)
	local self=setmetatable({fixed={},letters={},signs={},times={},score={},digits={}},View)
	local root=Instance.new("Frame")
	root.Name="LastLife"
	root.Size=S(1,1)
	root.BackgroundTransparency=1
	root.Visible=false
	root.ZIndex=4
	local shade=Instance.new("Frame")
	shade.Name="Slide"
	shade.AnchorPoint=Vector2.new(0,1)
	shade.Position=S(0,.95)
	shade.BorderSizePixel=0
	shade.BackgroundColor3=Color3.fromRGB(24,22,27)
	shade.BackgroundTransparency=.11
	shade.Parent=root
	local pane=Instance.new("ViewportFrame")
	pane.Name="Headstone"
	pane.Size=S(1,1)
	pane.BackgroundTransparency=1
	pane.Ambient=Color3.fromRGB(255,244,255)
	pane.LightColor=Color3.fromRGB(139,136,135)
	pane.LightDirection=V(-.45,-1,-.35).Unit
	local camera=Instance.new("Camera")
	local lens=120
	camera.CFrame=C(0,0,lens-2)
	camera.FieldOfView=math.deg(2*math.atan(1.18/lens))
	camera.Parent=pane
	pane.CurrentCamera=camera
	pane.Parent=root
	root.Parent=parent
	self.pane,self.root,self.shade,self.camera=pane,root,shade,camera
	Local.place(pane,"Continue",C())
	for _,m in pane:GetChildren() do
		if not m:IsA("BasePart") then continue end
		local name=m.Name
		local entry={part=m,size=m.Size,offset=m.Position}
		if name:match("^Time") then
			self.times[tonumber(name:sub(5))]=entry
		elseif name:match("^Score") then
			self.score[name:sub(6)]=entry
			m.Parent=nil
		elseif name=="Question" then
			self.signs[1]=entry
			for i,color in {Color3.fromRGB(255,0,237),Color3.fromRGB(62,255,0)} do
				local copy=m:Clone()
				copy.Color=color
				copy.Parent=pane
				self.signs[i+1]={part=copy,size=m.Size,offset=m.Position}
			end
		elseif name:match("^Letter") then
			local i=tonumber(name:sub(7))+1
			entry.pivot=if i<=5 then lifePivot else scorePivot
			self.letters[i]=entry
		else
			entry.rip=name:match("^RIP")~=nil
			entry.lid=name:match("^Crown") or name=="Light"
			if name=="Light" then m.Color=Color3.fromRGB(32,100,56) end
			table.insert(self.fixed,entry)
		end
	end
	return self
end
local function place(entry,cf,scale)
	local m=entry.part
	m.Transparency=0
	m.Size=entry.size*scale
	m.CFrame=cf*C(entry.offset*scale)
end
local function release(self,clock)
	local before=Defeat.anchor(20,clock)
	local now,size=Defeat.anchor(21,clock)
	local burst={}
	for _,entries in {self.digits,self.letters} do
		local attached=entries==self.digits
		for _,e in entries do
			local velocity,spin=Defeat.impulse(random,before)
			local origin=if attached then now else before
			table.insert(burst,{entry=e,attached=attached,size=size,velocity=velocity,spin=spin,
				cf=origin*C(e.pivot*size),center=e.offset-e.pivot})
		end
	end
	self.burst,self.tick,self.start=burst,21,clock
	self.origin,self.scale=now,size
end
local function scatter(self,clock,age,cf,scale)
	local frame=math.round(age*60)
	if frame<21 then
		for _,group in {self.letters,self.digits} do
			for _,entry in group do place(entry,cf,scale) end
		end
		return
	elseif frame>=92 then
		if self.tick~=92 then
			for _,group in {self.letters,self.digits} do
				for _,entry in group do entry.part.Transparency=1 end
			end
			self.tick=92
			self.burst=nil
		end
		return
	end
	if not self.burst or self.tick>frame then release(self,clock-age) end
	while self.tick<frame do
		self.tick+=1
		local nextCF,nextScale=Defeat.anchor(self.tick,self.start)
		for _,body in self.burst do Defeat.step(body,self.origin,self.scale,nextCF,nextScale) end
		self.origin,self.scale=nextCF,nextScale
	end
	for _,body in self.burst do
		local entry=body.entry
		entry.part.Size=entry.size*body.size
		entry.part.CFrame=body.cf*C(body.center*body.size)
		entry.part.Transparency=0
	end
end
function View:draw(sim,p,charge)
	if self.player~=p then
		self.player=p
		self.tick,self.burst=nil,nil
		local digits=Meter.text(0,p.points)
		for i,x in slots do
			local item=self.score[digits:sub(i,i)]
			if self.digits[i] then self.digits[i].part:Destroy() end
			local m=item.part:Clone()
			m.Parent=self.pane
			local pivot=V(x,.5489975,.03968)/basis
			self.digits[i]={part=m,size=item.size,offset=item.offset+pivot,pivot=pivot}
		end
	end
	self.root.Visible=true
	local t=p.outAge or 0
	local clock=SceneTime.level(sim)
	local y,scale,yaw,rip,wipe=Defeat.pose(t,clock)
	self.shade.Size=S(1,.9*wipe)
	local cf=C(0,y,-2)*A(0,-yaw,0)
	local pane=self.pane.AbsoluteSize
	-- Preserve the question on the narrow side of a split and in portrait.
	local fit=Defeat.fit(pane.X/math.max(1,pane.Y),scale,yaw+math.rad(20))
	for _,entry in self.fixed do
		if entry.rip then
			if rip>.001 then place(entry,cf*C(V(-.028,1.127,.107)*scale),scale*rip)
			else entry.part.Transparency=1 end
		elseif entry.lid then place(entry,cf*C(0,charge*.5*scale,0),scale)
		else place(entry,cf,scale) end
	end
	scatter(self,clock,t,cf,scale)
	local countdown=sim.phase=="lost"
	local tilt=A(0,math.rad(-20),0)
	local sign=cf*C(V(.045*fit,-.34,.038*fit)*scale)*tilt
	for i,o in self.signs do
		if countdown then place(o,sign*C(0,0,-(i-1)*.25*.11772424*scale*fit),scale*fit)
		else o.part.Transparency=1 end
	end
	local number=Defeat.remaining(sim.finished)
	for i,o in self.times do
		if countdown and number==i then place(o,cf*C(V(-.064,-1.342,.176)*scale)*tilt,scale)
		else o.part.Transparency=1 end
	end
end
function View:destroy()
	for _,e in self.score do e.part:Destroy() end
	self.root:Destroy()
end
return View
