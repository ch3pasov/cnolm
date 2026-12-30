local Display=require(script.Parent.Display)
local Detail=require(script.Parent.Detail)
local Lens=require(script.Parent.StoryCamera)
local Scene=require(script.Parent.StoryScene)
local Phone=require(script.Parent.ProfilePhone)
local HUD=require(script.Parent.StoryHUD)
local Bank=require(script.Parent.StoryBank)
local Layout=require(script.Parent.TouchLayout)
local Cards=require(script.Parent.IntroCards)
local View={}
View.__index=View
local ui,rect=Display.ui,Display.rect
local S=UDim2.fromScale
local rgb=Color3.fromRGB
local white,black=Color3.new(1,1,1),Color3.new()
local function plate(parent,name)
	local box=rect(parent,0,0,1,1,black,1)
	box.ClipsDescendants=true
	box.Name=name
	return box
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
function View:create(parent,st,controls,settings,action,saved,staticRoom,job)
	local root=rect(parent,0,0,1,1,black)
	root.Visible=false
	root.Name=st.scene
	root.ZIndex=2
	self.root=root
	self.set=plate(root,"Film")
	self.bank=Bank.new(self.light,self.basic,st.shared)
	self.bank.preload=job
	self.staticRoom=staticRoom
	self.bank.level=if st.shared then st.level else 1
	self.bank.bar=st.scene=="Lounge" and not script.Parent:GetAttribute("Compact")
	if (self.bank.bar or st.scene=="Intro") and settings.vhs and not self.basic then
		self.signal=self.bank.index.Lounge.lighting.signal
		self.bank.signal=self.signal
		self.tube=require(script.Parent.TubeFrame).story(self.set,self.bank,ui,if st.scene=="Intro" then "intro" else "bar")
	end
	-- The shared room has white placeholders for the metal and panels.
	-- A slow previous race can reduce actor detail, but the room still
	-- needs its own material pass. Only drop it on allocation failure.
	if st.shared and not staticRoom and not self.basic then
		self.bank.paint=require(script.Parent.StationLight).new(self.bank,st.level)
	end
	self.hud=HUD.new(root,st,controls.model,action,settings.hints,self.light,self.bank)
	if st.scene=="Intro" then Cards.create(self) return end
	self.lens=Lens.new(st.meta,st.scene=="Station")
	if st.shared then root.BackgroundTransparency=1 end
	for i=1,st.count do self:add(i,st,saved) end
	self.bank.preload=nil
	if self.basic and st.scene=="Station" then
		self.name=Display.label(self.set,st.meta.levels[st.level+1],.18,.09,.64,.07,rgb(255,218,95))
		self.name.ZIndex=4
	end
end
function View.new(parent,st,controls,settings,action,saved,light,basic,staticRoom,job)
	local self=setmetatable({units={},light=light,basic=basic},View)
	local ok,msg=pcall(self.create,self,parent,st,controls,settings,action,saved,staticRoom,job)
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
function View:step(st,acc,dt,touch,pad,skipRoom)
	local dim=self.root.AbsoluteSize
	if dim.X<=1 or dim.Y<=1 then return end
	local resized=self:resize(st,dim,touch)
	self.hud:layout(touch,pad)
	local t=math.max(0,st.time-1/60+acc)
	if self.tube then self.tube:draw(true,dim,self.signal.fisheyeBend,self.signal.bleedAmount,t,st.card) end
	if st.scene=="Intro" then Cards.draw(self,st,acc) return end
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
		if v.scene and v.width~=0 and not skipRoom then
			-- The station uses a single room. Light it from the pilot who
			-- is still inside, even when the first pilot has already left.
			local hallEye=if self.station and self.station.visibility[1] and st.count==2 then 2 else i
			local eye=if self.station then self.station.origin:ToObjectSpace(self.station:eye(hallEye,alpha))
				elseif barLens then barLens:eye(i,alpha) else self.lens:eye(p,t,st)
			local picking=barLens and (p.mode=="pick" or p.mode=="select")
			local deferred=lane~=0 and lane~=i
			if picking or not deferred then
				local changed=v.mode~=p.mode or v.hero~=p.id
				v.mode,v.hero=p.mode,p.id
				local animate=changed or barLens~=nil or not self.light or not v.last or t-v.last>=1/30-1e-5 or st.launch~=nil
				if animate then v.last=t end
				local ratio=if barLens then math.max(1.14,st.aspect or 16/9) else aspect
				local share=picking and lane==0 and dt>0 and not resized and not changed
				v.scene:render(st,t,alpha,eye,ratio,animate,deferred,picking,share)
				if v.phone then
					local snap=if barLens then barLens.ports[i] else self.lens.port[i]
					-- Alternate the wall and handset highlight passes in the
					-- single view. Keep drawing the moving grip on every frame.
					local waitLight=share and v.scene.litAt==st.frames and v.phoneLit and st.frames-v.phoneLit<2
					v.phone:render(p,snap,p.clock+acc,st.time+acc,field,deferred or waitLight)
					if not deferred and not waitLight then v.phoneLit=st.frames end
				end
			end
		end
		self.hud:draw(i,st,touch)
	end
end
function View:connect(station,screens)
	self.station=station
	self.detail=Detail.new()
	local window=self.units[1].scene.window
	window.Visible=false
	local title=self.units[1].scene.title
	local panel=self.units[1].scene.room:FindFirstChild("Panel")
	local guest=self.units[1].scene.rigs[require(script.Parent.Roster).avatar]
	local group={origin=station.origin,window=window,avatar=guest and guest.avatar,letters=title and title:FindFirstChild("Title"),
		panel=panel,signs={},boards={},near=self.bank.meta.roomNear or .2}
	for i,d in screens do
		d.station=group
		d.hallUntil=nil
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
	local resize=self.courseDim~=dim or self.coursePortrait~=portrait or self.courseWidth~=width or count<2
	self.courseDim,self.coursePortrait,self.courseWidth=dim,portrait,width
	local waiting
	if count==2 and width==.5 then
		for i,p in station.state.actors do
			if p.mode=="fall" and p.ready and not station.visibility[i]
				and station.visibility[3-i] and not screens[3-i].station then waiting=i end
		end
	end
	local lane=self.detail:lane(sim,screens,dt,resize,model.onlineSeat,waiting)
	-- Once this rider's camera has cleared the tunnel, its frames
	-- no longer use the room. Keep both actors and the HUD on time,
	-- but sample hall meshes, shadows and lighting only on a frame
	-- that presents the room. Each uses the absolute scene clock.
	local skipRoom=lane~=0 and station.visibility[lane] and not screens[lane].station
	self:step(station.state,rest,dt,touch,pad,skipRoom)
	for _,d in screens do d:sample(sim) end
	for i,d in screens do
		d.root.Visible=i<=count and (i==1 or width<.997)
		if not d.root.Visible then d.frameGap=nil continue end
		local elapsed=self.detail:advance(d,lane,dt)
		if not elapsed then continue end
		local x,y,w,h=Layout.lane(count,i,portrait,width)
		d.root.Position=S(x,y)
		d.root.Size=S(w,h)
		if station.visibility[i] then
			d.stationEye=nil
			-- One rider can stay in the hall indefinitely. Release only
			-- this view's copies after its own camera clears the tunnel.
			if d.station and not sim.players[i].launch then
				d.hallUntil=d.hallUntil or sim.time+2.5
				if sim.time>=d.hallUntil then
					d.composite:unloadStation()
					d.station=nil
				end
			end
		else
			local aspect=w*dim.X/math.max(1,h*dim.Y*.9)
			d.stationEye=station:eye(i,alpha)
			d.stationFov=if touch and aspect<1.14 then math.clamp(math.deg(2*math.atan(.532/aspect)),50,83) else 50
		end
		d:draw(sim,elapsed,false,pad,nil,touch,model)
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
