local Display=require(script.Parent.Display)
local Lens=require(script.Parent.StoryCamera)
local Scene=require(script.Parent.StoryScene)
local Phone=require(script.Parent.ProfilePhone)
local HUD=require(script.Parent.StoryHUD)
local Bank=require(script.Parent.StoryBank)
local Layout=require(script.Parent.TouchLayout)
local View={}
View.__index=View
local ui,rect=Display.ui,Display.rect
local S,O,V=UDim2.fromScale,UDim2.fromOffset,Vector2.new
local rgb=Color3.fromRGB
local white,black=Color3.new(1,1,1),Color3.new()
local function plate(parent,name)
	local box=rect(parent,0,0,1,1,black,1)
	box.ClipsDescendants=true
	box.Name=name
	return box
end
local function logo(self,key)
	local bank=self.bank
	if bank.basic then
		local text=if key=="miragecat" then "mirage cat" else "SNAKEOIL"
		local face=Display.label(self.set,text,.5,.5,.35,.24,rgb(36,17,56))
		face.AnchorPoint=V(.5,.5)
		face.ZIndex,face.TextStrokeTransparency=2,1
		local caption=if key=="miragecat" then "P H Y S I C   S Y S T E M" else "E  N  G  I  N  E"
		local subtitle=Display.label(face,caption,0,.88,1,.21,face.TextColor3,Enum.Font.RobotoMono)
		subtitle.TextStrokeTransparency=1
		face:GetPropertyChangedSignal("TextTransparency"):Connect(function() subtitle.TextTransparency=face.TextTransparency end)
		if key=="snakeoil" then face.Rotation=-7 end
		return face
	end
	return ui("ImageLabel",self.set,{Name=key,ImageContent=Content.fromObject(bank:image(key)),
		BackgroundTransparency=1,AnchorPoint=V(.5,.5),Position=S(.5,.5),ZIndex=2,ScaleType=Enum.ScaleType.Fit})
end
function View:intro()
	local bg=rect(self.set,0,0,1,1,white)
	Scene.gradient(bg,{rgb(189,253,244),rgb(224,254,253),rgb(254,251,255)})
	self.cat=logo(self,"miragecat")
	self.snake=logo(self,"snakeoil")
	self.opacity=if self.bank.basic then "TextTransparency" else "ImageTransparency"
	self.iris=rect(self.set,0,0,1,1,white,1)
	self.iris.ZIndex=3
	if self.bank.basic then
		local face=rect(self.set,0,0,1,1,rgb(238,226,239))
		face.ZIndex=2
		Display.label(face,"ARCANE  KIDS",.105,.34,.79,.21,rgb(255,202,80)).Rotation=-3
		Display.label(face,"T O K Y O    B R A N C H",.43,.565,.45,.057,rgb(69,37,98),Enum.Font.RobotoMono).Rotation=-3
		self.logo=face
		return
	end
	local v,cam=Scene.window(self.set,"Arcane",16,2)
	v.BackgroundTransparency=0
	v.BackgroundColor3=rgb(224,219,226)
	v.Ambient=rgb(248,239,245)
	v.LightColor=rgb(139,142,150)
	v.LightDirection=Vector3.new(-.52,-.11,.74).Unit
	cam.CFrame=CFrame.new(unpack(self.bank.index.Arcane.camera))
	local model=self.bank:clone("Arcane",v)
	self.logo=v
	self.pyramid=model.pyramid
	self.pivot=self.pyramid.CFrame
end
local function ease(t) return 1-(1-math.clamp(t,0,1))^3 end
local function elastic(t)
	if t<=0 or t>=1 then return math.clamp(t,0,1) end
	local u=t*2-1
	local v=math.sin((u-.1125)*(2*math.pi)/.45)
	if u<0 then return -.5*2^(10*u)*v end
	return 1+.5*2^(-10*u)*v
end
function View:roll(st,acc)
	local age=math.max(0,(st.frames-st.cardStart-1)/60+acc)
	local t=5*(st.card-1)+age
	local w,h=self.set.AbsoluteSize.X,self.set.AbsoluteSize.Y
	local base=math.min(w,h*1.62)
	self.cat.Visible=t<7 and not (st.card==2 and st.cleared)
	self.snake.Visible=t>=5 and t<11 and not (st.card==3 and st.cleared)
	self.logo.Visible=t>=11
	if t<=7 then
		self.cat.Size=O(base*.30,h*(if self.bank.basic then .095 else .22))
		self.cat[self.opacity]=math.clamp(1-ease(t*.25)+ease((t-5)*.5),0,1)
	end
	if self.snake.Visible then
		self.snake.Size=O(base*.47,h*(if self.bank.basic then .16 else .43))
		self.snake.Position=S(.5,1.31-.81*elastic(t-5))
		self.snake[self.opacity]=1-ease((t-5)*.5)
	end
	if self.logo.Visible and self.pyramid then
		self.logo.CurrentCamera.FieldOfView=math.clamp(math.deg(2*math.atan(math.tan(math.rad(8))*1.62/math.max(.5,w/math.max(h,1)))),12,56)
		self.pyramid.CFrame=self.pivot*CFrame.Angles(0,math.rad(12)*(t-10),0)
	end
	self.iris.BackgroundTransparency=if t<11 then 1-ease(t-10) elseif t<12 then ease(t-11) else 1-ease(t-15)
end
local function crop(box,x,y,w,h,dim,intro)
	local width,height=w*dim.X,h*dim.Y
	-- The logos fill the monitor. The rooms use a 16:9 lens. Cap
	-- letterboxing on tablets and on phones held vertically.
	local gap=if intro then .006 else math.clamp((1-width*.996/height*9/16)*.5,.014,.085)
	box.Position=S(x+.002*w,y+h*gap)
	box.Size=S(w*.996,h*(1-2*gap))
end
function View:add(i,st,save)
	local pane=plate(self.set,"Lane"..i)
	local unit={pane=pane}
	local station=st.scene=="Station"
	if self.bank.bar and not self.basic and not self.staticRoom then
		local paint=require(script.Parent.BarLight).new(self.bank,i)
		paint.palette=require(script.Parent.BarPalette).new(paint)
		self.bank.paint=paint
	end
	if not station or i==1 then
		local group=if station then self.set else pane
		if station then pane.ZIndex=5 end
		unit.scene=Scene.new(group,self.bank,st,self.lens,self.light)
		if not station then unit.phone=Phone.new(pane,unit.scene) end
	elseif station then pane.ZIndex=5 end
	self.units[i]=unit
	self.hud:lane(i,if self.bank.bar then self.root else pane,if save then save[i] else nil)
end
function View:create(parent,st,controls,settings,action,saved,staticRoom)
	local root=rect(parent,0,0,1,1,black)
	root.Visible=false
	root.Name=st.scene
	root.ZIndex=2
	self.root=root
	self.set=plate(root,"Film")
	self.bank=Bank.new(self.light,self.basic,st.shared)
	self.staticRoom=staticRoom
	self.bank.level=if st.shared then st.level else 1
	self.bank.bar=st.scene=="Lounge" and not script.Parent:GetAttribute("Compact")
	if self.bank.bar and settings.vhs and not self.basic then
		self.signal=self.bank.index.Lounge.lighting.signal
		self.bank.signal=self.signal
		local Tube=require(script.Parent.TubeFrame)
		self.tube=Tube.tracking(self.set,Content.fromObject(self.bank:image("Ride_tracking")),1,ui,8)
		self.tube:mask(self.set,Content.fromObject(self.bank:image("Ride_matte")),ui,9)
	end
	-- The shared room has white placeholders for the metal and panels.
	-- A slow previous race can reduce actor detail, but the room still
	-- needs its own material pass. Only drop it on allocation failure.
	if st.shared and not staticRoom and not self.basic then
		self.bank.paint=require(script.Parent.StationLight).new(self.bank,st.level)
	end
	self.hud=HUD.new(root,st,controls.model,action,settings.hints,self.light,self.bank)
	if st.scene=="Intro" then self:intro() return end
	self.lens=Lens.new(st.meta,st.scene=="Station")
	if st.shared then root.BackgroundTransparency=1 end
	for i=1,st.count do self:add(i,st,saved) end
	if self.basic and st.scene=="Station" then
		self.name=Display.label(self.set,st.meta.levels[st.level+1],.18,.09,.64,.07,rgb(255,218,95))
		self.name.ZIndex=4
	end
end
function View.new(parent,st,controls,settings,action,saved,light,basic,staticRoom)
	local self=setmetatable({units={},light=light,basic=basic},View)
	local ok,msg=pcall(self.create,self,parent,st,controls,settings,action,saved,staticRoom)
	if not ok then self:destroy() error(msg) end
	return self
end
function View:resize(st,dim,touch)
	if self.bounds==dim and self.count==st.count and self.touch==touch then return end
	self.bounds,self.count,self.touch=dim,st.count,touch
	crop(self.set,0,0,1,1,dim,st.scene=="Intro")
	for i,v in self.units do
		local x,y,w,h=Layout.lane(st.count,i,dim.X<dim.Y,.5,false)
		v.pane.Position=S(x,y)
		v.pane.Size=S(w,h)
	end
	return true
end
function View:step(st,acc,dt,touch,pad)
	local dim=self.root.AbsoluteSize
	if dim.X<=1 or dim.Y<=1 then return end
	local resized=self:resize(st,dim,touch)
	self.hud:layout(touch,pad)
	local t=math.max(0,st.time-1/60+acc)
	if st.scene=="Intro" then self:roll(st,acc) return end
	if self.tube then self.tube:draw(true,dim,self.signal.fisheyeBend,self.signal.bleedAmount,t) end
	local alpha=math.clamp(acc*60,0,1)
	local size=if st.scene=="Station" then self.set.AbsoluteSize else self.units[1].pane.AbsoluteSize
	local aspect=size.X/math.max(1,size.Y)
	if self.name then self.name.Visible=t>3.6 and not st.launch end
	local barLens=st.bar and st.bar.lens
	local field=barLens and self.tape and self.tape:barField(st.time+acc)
	local cover=false
	if barLens then
		local split=if st.count<2 then 1 else barLens.before+(barLens.split-barLens.before)*alpha
		for i,v in self.units do
			local width=if i==1 then split else 1-split
			if width<.003 then width=0 elseif width>.997 then width=1 else cover=true end
			local pos=if i==1 then 0 else split
			v.pane.Visible=width>0
			v.pane.Position=S(pos,0)
			v.pane.Size=S(width,1)
			v.width=width
		end
	elseif not st.shared then self.lens:updateWide(st,t,dt,aspect,touch) end
	-- Split-screen shares the expensive room lighting budget. During a
	-- gesture both cameras and both hands still present on every frame.
	-- Refresh both sets of materials immediately on a cut or resize.
	local lane=0
	if st.scene=="Lounge" and st.count==2 and dt>0 and not resized and (not barLens or cover) then
		lane=self.due or 2
		for i,v in self.units do
			local p=st.actors[i]
			if v.mode~=p.mode or v.hero~=p.id then lane=0 break end
		end
	end
	self.due=if lane~=0 then 3-lane else nil
	for i,v in self.units do
		local p=st.actors[i]
		if v.scene and v.width~=0 then
			local eye=if self.station then self.station.origin:ToObjectSpace(self.station:eye(i,alpha))
				elseif barLens then barLens:eye(i,alpha) else self.lens:eye(p,t,st)
			local picking=barLens and (p.mode=="pick" or p.mode=="select")
			local deferred=lane~=0 and lane~=i
			if picking or not deferred then
				local changed=v.mode~=p.mode or v.hero~=p.id
				v.mode,v.hero=p.mode,p.id
				local animate=changed or barLens~=nil or not self.light or not v.last or t-v.last>=1/30-1e-5 or st.launch~=nil
				if animate then v.last=t end
				local ratio=if barLens then math.max(1.14,st.aspect or 16/9) else aspect
				v.scene:render(st,t,alpha,eye,ratio,animate,deferred,picking)
				if v.phone then
					local snap=if barLens then barLens.ports[i] else self.lens.port[i]
					v.phone:render(p,snap,p.clock+acc,st.time+acc,field)
				end
			end
		end
		self.hud:draw(i,st,touch)
	end
end
function View:connect(station,screens)
	self.station=station
	local window=self.units[1].scene.window
	window.Visible=false
	local title=self.units[1].scene.title
	local panel=self.units[1].scene.room:FindFirstChild("Panel")
	local group={origin=station.origin,window=window,letters=title and title:FindFirstChild("Title"),
		panel=panel,signs={},boards={},near=self.bank.meta.roomNear or .2}
	for i,d in screens do
		d.station=group
		if panel then group.boards[i]=require(script.Parent.StationBoard).camera(self.bank,i) end
		if group.letters then group.signs[i]=require(script.Parent.StationSign).camera(self.bank,i) end
	end
end
function View:course(screens,rest,dt,touch,pad,model)
	local station=self.station
	local sim=station.sim
	sim.renderRemainder=rest
	local dim=self.root.AbsoluteSize
	local alpha=math.clamp(rest*60,0,1)
	local width=station.before+(station.split-station.before)*alpha
	local count=if not station.started then 1 else station.state.count
	local portrait=touch and dim.X<dim.Y
	for _,d in screens do d:sample(sim) end
	for i,d in screens do
		d.root.Visible=i<=count and (i==1 or width<.997)
		if not d.root.Visible then continue end
		local x,y,w,h=Layout.lane(count,i,portrait,width)
		d.root.Position=S(x,y)
		d.root.Size=S(w,h)
		if station.visibility[i] then
			d.stationEye=nil
		else
			local aspect=w*dim.X/math.max(1,h*dim.Y*.9)
			d.stationEye=station:eye(i,alpha)
			d.stationFov=if touch and aspect<1.14 then math.clamp(math.deg(2*math.atan(.532/aspect)),50,83) else 50
		end
		d:draw(sim,dt,false,pad,nil,touch,model)
	end
end
function View:destroy()
	for _,v in self.units do
		if v.phone and v.phone.destroy then v.phone:destroy() end
		if v.scene then v.scene:destroy() end
	end
	if self.hud then self.hud:destroy() end
	-- The lounge picture can be mounted on the common film output.
	if self.set then self.set:Destroy() end
	if self.root then self.root:Destroy() end
	if self.bank then self.bank:destroy() end
end
return View
