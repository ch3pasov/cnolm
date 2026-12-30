-- VapeLounge, PlayerCamera selection and the GoToLevel trigger.
-- Keep the selected body in the same physical room as the other two.
local api=if game then nil else require("@lune/roblox")
local Roster=if game then require(script.Parent.Roster) else require("./Roster")
local C=(CFrame or api.CFrame).new
local V=(Vector3 or api.Vector3).new
local Lens=if game then require(script.Parent.BarLens) else require("./BarLens")
local Live=if game then require(script.Parent.LoungeDynamics) else require("./LoungeDynamics")
local Room=if game then require(script.Parent.RoomCollision) else require("./RoomCollision")
local Walk=if game then require(script.Parent.LoungeWalker) else require("./LoungeWalker")
local Contact=if game then require(script.Parent.LoungeContact) else require("./LoungeContact")
local Stools=if game then require(script.Parent.BarStools) else require("./BarStools")
local Random=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local Press=if game then require(script.Parent.PressStart) else require("./PressStart")
local dt=1/60
local Bar={}
Bar.__index=Bar
local function cue(st,name,i)
	table.insert(st.cues,{name,i})
end
local function change(p,name)
	p.mode,p.clock=name,0
end
local function bind(bar,p,id)
	local cf=C(unpack(bar.props.people[id].pose))
	p.id=id
	p.pos,p.prevPos=cf.Position,cf.Position
	p.rot,p.prevRot,p.heading=cf.Rotation,cf.Rotation,cf.Rotation
end
function Bar.new(st,bank,seed)
	local data=table.clone(bank:barSetup())
	data.people=table.clone(data.people)
	local live=Live.new(st,bank,seed,data)
	local self=setmetatable({state=st,props=data,live=live,lens=Lens.new(st.meta,data,bank),
		overlay={Press.new(),Press.new()},stools=Stools.build(data),available={1,2,3},guests={},random=live.clay.random},Bar)
	st.physics,st.bar=live,self
	-- SineBob.Start runs before the first input frame. ParticleContainer
	-- has its own stream and must not consume any glass or camera draws.
	self.bob=Random.new(seed or 204):range(0,180)
	if bank.bar and not bank.basic then
		self.mist=require(script.Parent.BarMist).new(bank.index.Lounge.mist,seed or 204)
	end
	for id,d in data.people do
		local guest=Walk.new(nil).root
		guest.center=C(unpack(d.pose)).Position+V(0,1.16,0)
		guest.inv=0
		self.guests[id]=guest
	end
	return self
end
-- Called only once the local appearance is usable. A slow lookup can
-- append an option without reordering a swipe or a two-player selection.
function Bar:addAvatar(portrait)
	local id,d=Roster.avatar,Roster.guest
	if self.props.people[id] then return end
	self.originalCast=self.state.meta
	self.state.meta=Roster.extend(self.state.meta)
	self.props.people[id]=d
	-- The selection lens adds its own offset for the moving phone.
	local frame=if portrait then Roster.spawn*C(0,portrait.height,.70-portrait.depth) else C(unpack(d.frame))
	self.lens.people[id]={frame=frame,height=d.height}
	local guest=Walk.new(nil).root
	guest.center=Roster.spawn.Position+V(0,1.16,0)
	guest.inv=0
	self.guests[id]=guest
	table.insert(self.available,id)
end
function Bar:removeAvatar()
	local id,st=Roster.avatar,self.state
	local slot=table.find(self.available,id)
	if not slot then return false end
	table.remove(self.available,slot)
	st.meta,self.originalCast=self.originalCast,nil
	for _,p in st.actors do
		if p.mode=="pick" and (p.id==id or self.lens.ports[p.index].id==id) then
			if p.id==id then p.choice=1 bind(self,p,self.available[1]) end
			p.lastId,p.interrupted=nil,nil
			self.lens:refocus(p,st)
		end
	end
	self.guests[id],self.props.people[id],self.lens.people[id]=nil,nil,nil
	return true
end
function Bar:join(p)
	local st=self.state
	change(p,"pick")
	st.joined+=1
	p.choice=1
	p.joined,p.switch,p.first=st.time,st.time,st.frames
	bind(self,p,self.available[1])
	self.lens:join(p,st.frames)
	cue(st,"raise",p.index)
end
function Bar:select(p,forced)
	local st=self.state
	local id=table.remove(self.available,p.choice)
	-- Removing a lower slot must not move the other phone to a
	-- different guest. In particular, both players can confirm on the
	-- same tick. Preserve the three-person cabinet's original behaviour.
	if st.online or self.originalCast then
		for _,other in st.actors do
			if other==p or other.mode~="pick" then continue end
			if other.id==id then other.claimed=st.frames
			elseif other.choice>p.choice then other.choice-=1 end
		end
	end
	bind(self,p,id)
	self.guests[id]=nil
	p.chosen=st.frames
	change(p,"select")
	self.live:attach(st,p)
	if not forced then
		self.random:discard(1)
		cue(st,"select",p.index)
	end
end
local function profile(self,p,u)
	local st=self.state
	local n=#self.available
	if p.choice>n then p.choice=1 end
	local active=math.abs(u.x)>.3
	if active and not p.latched then
		local direction=if u.x<0 then 1 else -1
		p.choice=(p.choice-1+direction)%n+1
	end
	p.latched=active
	local id=self.available[p.choice]
	if id~=p.id then
		-- Next is called in LateUpdate. This frame still shows the pose
		-- sampled just before the new input, even mid-gesture.
		p.interrupted=if p.lastId then p.switch else nil
		p.lastId,p.switch=p.id,st.time
		bind(self,p,id)
		self.lens:swipe(p,st.frames)
		self.random:discard(1)
		cue(st,"swipe",p.index)
	end
	-- GetJump_IMMEDIATE cannot be queued during the one-second delay.
	if u.press and st.frames-p.first>=60 and p.claimed~=st.frames then self:select(p,false) end
end
function Bar:contacts(world,actors,active)
	Stools.step(self.stools,self.live.room,world,actors,active,self.guests)
	for _,a in actors do
		for _,body in a.bodies do
			for _,b in self.guests do Contact.pair(world,body,b) end
		end
	end
end
local function entered(self,p)
	local rig=p.physical
	if rig.active then
		for _,c in rig.bodies do
			if Room.inside(self.props.entry,c) then return true end
		end
		return false
	end
	local c=p.proxy.root
	c.center=p.pos+V(0,1.16,0)
	return Room.inside(self.props.entry,c)
end
local function after(self,p)
	local st=self.state
	local rig=p.physical
	if not rig or p.mode=="gone" then return end
	p.joint=if rig.active then rig.hip else p.pos+p.rot:VectorToWorldSpace(p.gait.hip)
	p.outside=p.joint.Z>5.6
	if p.joint.Y< -15 then
		st:reset(p)
	elseif entered(self,p) then
		-- GoToLevel disables each unique player. No scripted arc or
		-- additional wait on the final contact.
		change(p,"gone")
		p.vel=V()
		st.clear+=1
		st.timeout=st.timeout or (st.time+10)
		self.countdown=self.countdown or 600
	end
end
function Bar:tick(inputs)
	local st=self.state
	if self.mist then self.mist:tick() end
	for i,p in st.actors do
		p.prevPos,p.prevRot,p.prevWeight,p.prevWalk=p.pos,p.rot,p.weight,p.walk
		p.clock+=dt
		if p.mode=="select" then
			if st.frames==p.chosen+12 then cue(st,"camera",i) end
			if st.frames>=p.chosen+49 then change(p,"walk") end
		end
		local u=inputs[i]
		if p.mode=="join" and u.press then self:join(p)
		else self.live:control(st,p,u) end
	end
	-- Physics consumes last frame's forces. Avatar selection happens
	-- later in PlayerCamera, after ScreenLord has assigned the panes.
	self.live:advance(st)
	self.lens:layout(st)
	for i,p in st.actors do
		after(self,p)
		if p.mode=="pick" then profile(self,p,inputs[i]) end
	end
	if self.countdown then
		self.countdown-=1
		if st.clear==st.joined or self.countdown==0 then
			for _,p in st.actors do
				if p.mode=="pick" then
					if p.choice>#self.available then p.choice=1 end
					self:select(p,true)
				end
			end
			if st.joined<st.count then
				for i=#st.actors,1,-1 do
					if st.actors[i].mode=="join" then table.remove(st.actors,i) end
				end
				st.count=st.joined
			end
			st.done="Station"
		end
	end
	self.lens:tick(st)
	-- OverlayUI.Update observes joining immediately. The camera's avatar
	-- selection is first visible to the overlay on the following frame.
	for i,v in self.overlay do
		local p=st.actors[i]
		local loose=p and (p.mode=="dive" or p.mode=="fall")
		v:step(st.frames,p and p.first,p and p.chosen and st.frames>p.chosen,loose or false,inputs[i])
	end
	-- Both cameras continue to consume shake noise in the bar.
	self.random:discard(10)
end
return Bar
