-- Localised key caps use the live bindings for the lane. The block of
-- controls sits below the hands or above the mobile thumb zones.
local Display=require(script.Parent.Display)
local Actions=require(script.Parent.TouchActions)
local Input=require(script.Parent.InputModel)
local Media=require(script.Parent.Media)
local VCR=require(script.Parent.VCR)
local Prompt=require(script.Parent.RoomPrompt)
local Overlay=require(script.Parent.OverlayView)
local Meter=require(script.Parent.Meter)
local Stone=require(script.Parent.Tombstone)
local Local=require(script.Parent.LocalMeshes)
local ui,rect,label=Display.ui,Display.rect,Display.label
local S,O,V=UDim2.fromScale,UDim2.fromOffset,Vector2.new
local rgb=Color3.fromRGB
local black,white=rgb(11,5,12),rgb(255,251,236)
local HUD={}
HUD.__index=HUD

local function region(parent,name,x,y,w,h)
	local f=rect(parent,x,y,w,h,black,1)
	f.Name=name
	return f
end
local function caption(face,fg)
	local set=VCR.line(region(face,"Text",.048,.08,.904,.84),"",fg)
	return set
end
local function button(frame,name,callback)
	local button=ui("TextButton",frame,{Name=name,Text="",Size=S(1,1),Selectable=false,
		BackgroundTransparency=1,AutoButtonColor=false})
	button.Activated:Connect(callback)
	return button
end
local function score(root,saved)
	local data={mode="wait",points=if saved then saved.points else 0,lives=if saved then saved.lives else 4,charge=0}
	if Local.available("Tombstone") then
		local meter=Stone.new(root)
		meter:draw(data,0,true)
		meter:draw(data,2,false)
		return meter
	end
	local chip=rect(root,.5,1,0,.14,rgb(124,94,115))
	chip.AnchorPoint=V(.5,.88)
	ui("UIAspectRatioConstraint",chip,{AspectType=Enum.AspectType.ScaleWithParentSize,
		DominantAxis=Enum.DominantAxis.Height,AspectRatio=1.31})
	ui("UICorner",chip,{CornerRadius=UDim.new(.5,0)})
	local text=Meter.text(data.lives,data.points)
	for i,s in {"Lives Points",text:sub(1,1).."  "..text:sub(2)} do
		local l=label(chip,s,.11,if i==1 then .17 else .36,.78,if i==1 then .19 else .4,black,Enum.Font.Garamond)
		l.TextStrokeTransparency=1
	end
end
function HUD.new(root,state,model,action,hints,light,bank)
	local self=setmetatable({state=state,model=model,action=action,hints=hints,root=root,
		views={},media=Media.new(script.Parent.TitleData)},HUD)
	if not light then
		local ok,atlas=pcall(self.media.load,self.media,"font",512,288)
		if ok then self.font=atlas end
	end
	if not bank.basic and state.scene=="Lounge" then
		local filtered=bank.signal and bank.meta.overlay~=nil
		local ok,atlas
		if filtered then ok,atlas=pcall(require(script.Parent.TapeArt).words,bank) end
		if not ok or not atlas then
			filtered=false
			ok,atlas=pcall(bank.image,bank,"RoomWords")
		end
		if ok and atlas then
			if bank.bar and bank.meta.overlay then
				self.overlay=table.clone(bank.meta.overlay)
				self.overlay.content=Content.fromObject(atlas)
				self.overlay.signal=filtered
			elseif bank.meta.words then self.words={art=Content.fromObject(atlas),map=bank.meta.words} end
		end
	end
	if state.scene=="Intro" then
		self.tabs=button(root,"Advance",function() action("Use") end)
		self.tabs.ZIndex=8
	else
		self.tabs=Actions.new(root,"Menu",function() action("Menu") end)
	end
	if state.scene=="Lounge" then
		-- GoToLevel starts one ten-second countdown when the first
		-- player reaches the exit. The station has no countdown.
		local timer=region(root,"Countdown",.5,.16,.14,.105)
		timer.AnchorPoint=V(.5,.5)
		timer.Visible=false
		timer.ZIndex=5
		self.timer=timer
		self.counter=caption(timer,white)
	end
	return self
end
function HUD:lane(i,parent,saved)
	local s={}
	s.base=region(parent,"Prompts",0,0,1,1)
	s.base.ZIndex=6
	if self.state.scene=="Lounge" then
		local use=function() self.action("Use",i) end
		if self.overlay then s.panel=Overlay.new(self.root,self.overlay,i,use)
		else
			s.prompt=Prompt.new(s.base,self.words,use,false)
			if i==2 then s.prompt.root.AnchorPoint=V(1,1) end
		end
	end
	if self.state.scene=="Station" and not self.state.shared then s.stone=score(s.base,saved) end
	if self.state.scene=="Lounge" and i==1 then
		local join=function() self.action("Join") end
		if self.overlay then s.spare=Overlay.new(self.root,self.overlay,2,join)
		else s.other=Prompt.new(s.base,self.words,join,true) end
		s.join=true
	end
	self.views[i]=s
end
function HUD:layout(touch)
	self.tabs.Visible=touch
	if self.timer then
		local st=self.state
		local left=if st.timeout and st.clear<st.joined then math.ceil(st.timeout-st.time-1e-6) else 0
		self.timer.Visible=left>0
		if left>0 then
			if self.last~=left then
				self.last=left
				self.counter(tostring(left),self.font)
			end
			local dt=left-(st.timeout-st.time)
			local pulse=if dt<.11 then 1+.12*(1-2^(-100*dt)) else 1+.12*(1-2^(10*math.min(0,(dt-.36)/.25)))
			local scale=(if left==10 then 1+(dt/.9-1)^2*(2.70158*math.min(0,dt/.9-1)+1.70158) else 1)*pulse
			self.timer.Size=S(.14*scale,.105*scale)
		end
	end
end
function HUD:draw(i,st,touch)
	local p,s=st.actors[i],self.views[i]
	-- The teammate's phone is visible. Its action prompts are not
	-- buttons on this device, and must not compete with the local stick.
	if self.model.onlineSeat and i~=self.model.onlineSeat then
		if s.panel then s.panel.root.Visible=false end
		if s.prompt then s.prompt.root.Visible=false end
		return
	end
	local device,keys=self.model:prompt(i,touch)
	local mobile=device=="touch"
	local solo=(touch or self.model.handheld) and (st.count==1 or self.model.onlineSeat~=nil)
	local pad=device=="gamepad" or mobile
	local dim=s.base.AbsoluteSize
	local mode=p.mode
	local key=if pad then "A" else Input.display(keys[5])
	-- Online players can arrive and board at different times. The
	-- station needs a fresh press once the ragdoll settles. Show it
	-- only on the controlling side, including after the split.
	if st.scene=="Station" then
		if not st.online or not self.hints then return end
		local loose=mode=="fall" or mode=="dive"
		local ready=if st.physics then p.ready else p.ground or st.frames>=210
		if not loose or not ready or st.time<3.5 then
			if s.rise then s.rise.root.Visible=false end
			s.settled=nil
			return
		end
		s.settled=s.settled or st.time
		s.rise=s.rise or Prompt.new(s.base,nil,function() self.action("Use",i) end,false)
		s.rise:show("GET UP",pad,key,keys,dim,i==2,solo,st.time-s.settled,false)
		return
	end
	local verb=""
	if mode=="join" and st.time>.85 then verb="TO JOIN"
	elseif mode=="pick" and p.clock>.51 then verb="SELECT"
	elseif mode=="fall" and (if st.physics then p.ready else st.time>2.32)
		or mode=="dive" and p.ground then verb="GET UP"
	elseif mode=="walk" and self.hints then
		key=if pad then "X" else Input.display(keys[6])
		verb="DIVE"
	end

	-- OverlayUI.PressStart belongs to the character-selection lounge.
	if s.panel then
		s.panel:draw(st.bar.overlay[i],keys,pad,true,self.hints,solo)
	elseif s.prompt then
		local display,age,dismiss=verb,1,false
		if mode=="join" then
			display,age="TO JOIN",st.time-.3
		elseif mode=="pick" then
			dismiss=p.clock<.3
			display,age=if dismiss then "TO JOIN" else "SELECT",if dismiss then p.clock else p.clock-.3
		elseif mode=="select" then
			dismiss=p.clock<.3
			display=if dismiss then "SELECT" elseif self.hints then "DIVE" else ""
			age=if dismiss then p.clock else p.clock-.3
			if not dismiss then key=if pad then "X" else Input.display(keys[6]) end
		elseif mode=="fall" or mode=="dive" then
			display=if self.hints then "GET UP" else ""
			age=p.clock
		elseif mode=="stand" and st.bar then
			display=if self.hints then "DIVE" else ""
			key=if pad then "X" else Input.display(keys[6])
			age=p.clock
		end
		s.prompt:show(display,pad,key,keys,dim,i==2,solo,age,dismiss)
	else return end
	if s.join then
		local free=not touch and not self.model.handheld and st.count==1 and st.clear==0
		local other=self.model.keys[self.model.group[2]]
		if s.spare then s.spare:draw(st.bar.overlay[2],other,touch,free,self.hints)
		else s.other:show(if free then "TO JOIN" else "",touch,if touch then "A" else Input.display(other[5]),other,dim,true,false,st.time-.3,false) end
	end
end
function HUD:destroy()
	for _,v in self.views do if v.stone then v.stone:destroy() end end
	self.media:destroy()
end
return HUD
