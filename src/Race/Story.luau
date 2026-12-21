-- Local, deterministic front end. World axes here are reflected Unity metres,
-- just like the course solver. Rendering and asset availability never gate input.
local api=if game then nil else require("@lune/roblox")
local Rotation=if game then require(script.Parent.Rotation) else require("./Rotation")
local CF=CFrame or api.CFrame
local Road=if game then require(script.Parent.Road) else require("./Road")
local V=(Vector3 or api.Vector3).new
local C=CF.new
local O,Y=V(),V(0,1,0)
local dt=1/60
local function flat(v) return V(v.X,0,v.Z) end
local function xyz(v) return V(v[1],v[2],v[3]) end
local function rotation(v) return Road.lookAt(O,v) end
local function turn(p,v)
	if v.Magnitude>.001 then p.heading=rotation(v.Unit) end
	p.rot=Rotation.spherical(p.rot,p.heading,6*dt)
end
local function set(p,name)
	p.mode=name
	p.clock=0
end
local function snap(p)
	p.prevPos,p.prevRot,p.prevWeight,p.prevWalk=p.pos,p.rot,p.weight,p.walk
end

local Story={}
Story.__index=Story
Story.step=dt
-- Loader/mainData, LoadManager. Three five-second cards followed by
-- the last card's one-second End coroutine. Input is locked per card.
Story.intro=16
Story.launchTime=33*dt
Story.boardTime=.49
local function emit(self,name,index)
	table.insert(self.cues,{name,index})
end

local function makeActor(meta,i,id,station)
	local f=C(unpack(if station then meta.land[id] else meta.avatar[id]))
	local rot=f.Rotation
	local p={
		index=i,id=id,clock=0,joined=0,mode=if station then "fall" else "join",
		pos=f.Position,
		rot=rot,heading=rot,vel=O,walk=0,weight=0,latched=false,ground=true,hops=0,
		switch=0,pending=false,ready=false,sign=0,
	}
	snap(p)
	return p
end
function Story.new(index,scene,level,count,ids)
	local meta=index.catalog
	local self=setmetatable({meta=meta,scene=scene,level=level,actors={},frames=0,time=0,
		occupied={},panes={},vases={},cues={},done=false,joined=0,clear=0,count=count,
		chair=index.Lounge.stools,decor={},bulbs=0,walkForward=V(1,0,0)},Story)
	if scene=="Intro" then
		self.card,self.cardStart=1,0
		emit(self,"intro")
		return self
	end
	local station=scene=="Station"
	for i=1,count do
		local id=if ids then ids[i] else i
		self.actors[i]=makeActor(meta,i,id,station)
	end
	if station then
		self.walkForward=-flat(C(unpack(meta.miniLook)).LookVector).Unit
		for _,s in index.Station.surfaces do
			if s.tag:sub(1,4)=="Vase" then self.decor[s.tag]=xyz(s.center) end
		end
		emit(self,"phone")
	end
	return self
end
function Story:party()
	local ids,doors,used={},{},{}
	for i,p in self.actors do
		-- A swipe can still point at a character the other player has
		-- just picked. Preserve confirmed choices on a manual skip.
		if not self.bar or p.chosen then
			ids[i]=p.id
			used[p.id]=true
		end
		doors[i]=p.door
	end
	if self.bar then
		for i,p in self.actors do
			if ids[i] then continue end
			for j=0,2 do
				local id=(p.id+j-1)%3+1
				if not used[id] then ids[i],used[id]=id,true break end
			end
		end
	end
	return ids,doors
end
function Story:available(p,step)
	for k=1,3 do
		local id=(p.id-1+k*step)%3+1
		local available=true
		for _,other in self.actors do
			if p~=other and other.id==id then available=false break end
		end
		if available then return id end
	end
	return p.id
end
function Story:addPlayer()
	if self.scene~="Lounge" or self.count~=1 or self.clear>0 then return false end
	local p=makeActor(self.meta,2,self:available(self.actors[1],1),false)
	self.actors[2]=p
	self.count=2
	return true
end
function Story:join(p)
	if p.mode~="join" then return end
	if self.bar then self.bar:join(p) return end
	set(p,"pick")
	self.joined+=1
	p.joined=self.time
	p.switch=self.time
	emit(self,"raise",p.index)
end
function Story:pick(p,u)
	local active=math.abs(u.x)>.3
	if active and not p.latched then p.sign=if u.x<0 then 1 else -1 end
	p.latched=active
	-- Early confirm is buffered while the hand is still rising.
	if u.press then p.pending=true end
	local age=self.time-p.switch
	if p.sign~=0 and p.clock>.67 and age>.36 then
		p.lastId=p.id
		p.id=self:available(p,p.sign)
		local anchor=C(unpack(self.meta.avatar[p.id]))
		p.pos,p.rot,p.heading=anchor.Position,anchor.Rotation,anchor.Rotation
		snap(p)
		p.switch=self.time
		p.sign=0
		emit(self,"swipe",p.index)
		age=0
	end
	if p.pending and p.clock>=.9 and age>=.31 then
		set(p,"select")
		p.pending=false
		emit(self,"select",p.index)
	end
end
function Story:reset(p)
	local station=self.scene=="Station"
	local point=xyz(if station then self.meta.miniRespawn else self.meta.respawn)
	if self.physics then
		self.physics:reset(self,p,point)
		snap(p)
		return
	end
	p.pos=point+V((p.index-1)*1.4,0,0)
	p.vel=O
	p.outside=not station
	p.ground=false
	p.hops=3
	p.lift=0
	p.pending=false
	p.impact=false
	p.startDive=p.rot
	set(p,"dive")
	snap(p)
end
local function stopAt(v,c,r)
	local off=flat(v-c)
	if off.Magnitude>=r then return v end
	return c+(if off.Magnitude<.001 then V(-r,0,0) else off.Unit*r)+Y*(v.Y-c.Y)
end
function Story:enter(p)
	set(p,"exit")
	p.prevExit=p.pos
	p.vel=O
	self.clear+=1
	self.timeout=self.timeout or self.time+10
	emit(self,"drop",p.index)
end
function Story:board(p,k)
	set(p,"board")
	p.door=k
	p.from=p.pos
	p.vel=O
	self.occupied[k]=p.index
	if not self.shared then self.timeout=self.timeout or self.time+10 end
	-- BeginCoffinTween sets a timer independent of the half-second
	-- topJoint easing. A trigger in Physics is seen by this frame's
	-- Update. A trigger after Update is first counted next frame.
	p.contact,p.intoCoffin=self.frames,Story.boardTime
	p.startJoint=p.joint
	p.seat=C(unpack(self.meta.coffin[k]))
	local door=C(unpack(self.meta.doors[self.level+1]))
	local cf=door*p.seat
	local function abs(v) return V(math.abs(v.X),math.abs(v.Y),math.abs(v.Z)) end
	local bounds=abs(cf.RightVector)*.385+abs(cf.UpVector)*.175+abs(cf.LookVector)*.99
	local aim=cf.Position-cf.UpVector*bounds.Y+(cf.Position-bounds-door*p.from).Unit*.3
	p.destination=door:PointToObjectSpace(aim)
	if self.physics then self.physics:mount(self,p) end
	emit(self,"board",p.index)
end
function Story:breakPane(p,point)
	for k,s in self.meta.panes do
		if math.abs(point.X-s[1])<=s[4]*.5+.065 then
			if not self.panes[k] and self.time>.5 and p.vel.Magnitude>=1.6 then
				self.panes[k]=self.time
				emit(self,"glass",p.index)
			end
			if self.panes[k] then return k end
		end
	end
	return nil
end
local function dive(p,self,v)
	if p.mode~="dive" then
		p.vel=v*2+Y*3.6
		p.lift=.5
		p.hops=3
		p.impact=false
		p.startDive=if v.Magnitude>.1 then rotation(v.Unit) else p.rot
		set(p,"dive")
	elseif p.hops>0 then
		p.hops-=1
		p.vel+=(v+Y*1.3).Unit*2.2
		p.impact=false
	else return end
	p.ground=false
	emit(self,"dive",p.index)
end
local function terrain(p,v,floor,self)
	if v.Y<=floor and p.vel.Y<=0 then
		p.ground=true
		if p.mode=="dive" then
			if not p.impact and p.vel.Y<-.9 then emit(self,"bump",p.index) end
			p.impact=true
			p.hops=2
		end
		p.vel=flat(p.vel)
		return V(v.X,floor,v.Z)
	end
	p.ground=false
	return v
end
-- Direction along the pavement to the chute. A long held dive can
-- land the player beyond it. Use the same bounds for guidance and entry.
function Story:chuteSide(point)
	local box=self.meta.chute
	local delta=point.Z-box[3]
	if math.abs(delta)<box[6]*.5+.26 then return 0 end
	return if delta>0 then -1 else 1
end
function Story:lounge(p,v)
	local loose=p.mode=="dive"
	if not p.outside then
		local x=math.clamp(v.X,-5.32,1.1)
		local z=math.clamp(v.Z,-5.7,6.25)
		v=V(x,v.Y,z)
		if not loose then
			for _,s in self.chair do v=stopAt(v,xyz(s),.48) end
			v=stopAt(v,V(1.76,0,4.49),1.05)
		end
		if v.Z>=5.13 then
			-- The upper body may touch glass while the feet are at the sill.
			-- Maintain momentum through the opening rather than trapping a
			-- point collider on its inside edge after the pane shatters.
			local k=if loose and p.vel.Z>0 then self:breakPane(p,v) else nil
			if k then
				local pane=self.meta.panes[k]
				local x1=math.clamp(v.X,pane[1]-pane[4]*.5+.13,pane[1]+pane[4]*.5-.13)
				v=V(x1,math.max(v.Y,1.27),v.Z)
				p.vel=V(p.vel.X*.96,math.max(p.vel.Y,.18),math.max(p.vel.Z,3.45))
				if v.Z>=5.78 then
					p.outside=true
					p.vel=V(p.vel.X,math.clamp(p.vel.Y,.65,1.15),math.clamp(p.vel.Z,3.2,3.65))
				end
			else
				v=V(v.X,v.Y,5.125)
				p.vel=V(p.vel.X,p.vel.Y,0)
			end
		end
	else
		v=V(math.clamp(v.X,-5.38,5.14),v.Y,math.clamp(v.Z,5.86,10.35))
		local target=self.meta.chute
		if self:chuteSide(v)==0 and v.X>=target[1]-target[4]*.5-.08 then
			p.pos=v
			self:enter(p)
			return
		end
	end
	p.pos=terrain(p,v,if p.outside then -.29 else -.035,self)
end
function Story:shatter(name,p,landing)
	if self.vases[name] or not self.decor[name] then return end
	local kind=if landing then p.id else 1
	local start=self.meta.pottery.contact[kind]
	if start==0 then return end
	if not landing and (self.time<.5 or p.vel.Magnitude<self.meta.pottery.speed) then return end
	local angle=if landing then 0 else math.atan2(-p.vel.X,-p.vel.Z)
	self.vases[name]={time=self.time,kind=kind,start=start,angle=angle,actor=if landing then p else nil}
	emit(self,"vase",p.index)
end
function Story.potFrame(hit,t,meta)
	local after=math.max(0,(t-hit.time)*60)
	local actor=hit.actor
	if not actor then return math.min(meta.last,hit.start+after) end
	local frame=hit.start+after
	if frame<=meta.stand then return frame end
	if not actor.rise then return meta.stand end
	local resume=math.max(actor.rise,hit.time+(meta.stand-hit.start)/60)
	return math.min(meta.last,meta.stand+math.max(0,(t-resume)*60))
end
function Story:station(p,v)
	v=V(math.clamp(v.X,-10.3,10.3),v.Y,math.clamp(v.Z,11.45,26.65))
	v=stopAt(v,V(0,0,12),1.49)
	for name,center in self.decor do
		if not self.vases[name] and flat(v-center).Magnitude<.71 and v.Y<.64 then
			self:shatter(name,p,false)
		end
	end
	for k,box in self.meta.markers do
		if math.abs(v.X-box[1])<box[4]*.5+.27 and math.abs(v.Z-box[3])<box[6]*.5+.28 and v.Y<box[2]+box[5]*.5 then
			if not self.occupied[k] then
				p.pos=v
				self:board(p,k)
				return
			end
		end
	end
	local dais=math.clamp((3.3-math.sqrt(v.X*v.X+(v.Z-16.45)^2))*3,0,1)
	p.pos=terrain(p,v,-.005-.132*dais,self)
end

function Story:move(p,u)
	local f=p.forward or self.walkForward
	local v=(f*u.y+(p.right or V(-f.Z,0,f.X))*u.x)*2
	if u.divePress then dive(p,self,v) end
	if p.mode=="dive" then
		if u.press then p.pending=true end
		if p.ground and p.pending then
			p.pending=false
			p.vel=O
			p.getFrom="dive"
			set(p,"stand")
			emit(self,"stand",p.index)
			return
		end
		if p.lift>0 and u.dive then
			p.lift-=dt
			p.vel+=(v+Y*2)*(2*dt)
		else p.lift=0 end
		if p.ground then
			p.vel*=.78
			if p.vel.Magnitude<.01 then p.vel=O end
		end
	else
		turn(p,v)
		local k=if p.ground then 1 else .4
		p.vel+=(v-flat(p.vel))*k
		local speed=v.Magnitude
		p.weight+=((if speed>.001 then math.min(1,speed) else 0)-p.weight)*.24
		p.walk+=dt*math.min(speed*.5,1.25)
	end
	p.vel-=Y*(9.81*dt)
	local nextPos=p.pos+p.vel*dt
	if self.scene=="Station" then self:station(p,nextPos)
	else self:lounge(p,nextPos) end
	if p.pos.Y<(if self.scene=="Station" then -10 else -15) then self:reset(p) end
end

function Story:advanceCard()
	if self.scene=="Intro" and self.card<=3 and self.frames-self.cardStart>=60 then
		self.menuPress=true
	end
end
function Story:tick(inputs)
	if self.done then return end
	self.frames+=1
	self.time=self.frames*dt
	if self.bar then self.bar:tick(inputs) return end
	if self.scene=="Intro" then
		local age=self.frames-self.cardStart
		if self.card==4 then
			if age>=60 then self.done="Title" end
		elseif self.menuPress or age>=300 then
			self.cleared=self.menuPress and age<300
			self.menuPress=nil
			self.card+=1
			self.cardStart=self.frames
			if self.card==2 then emit(self,"snake")
			elseif self.card==3 then emit(self,"arcane") end
		end
		return
	end
	local station=self.scene=="Station"
	for i,p in self.actors do
		local u=inputs[i]
		snap(p)
		p.clock+=dt
		if self.physics and self.physics:control(self,p,u) then continue end
		if p.mode=="join" then
			if u.press then self:join(p) end
		elseif p.mode=="pick" then self:pick(p,u)
		elseif p.mode=="select" then
			if p.clock>=.2 and p.clock-dt<.2 then emit(self,"camera",i) end
			if p.clock+1e-6>=.8 then set(p,"walk") end
		elseif p.mode=="walk" or p.mode=="dive" then self:move(p,u)
		elseif p.mode=="fall" then
			if u.press then p.pending=true end
			if self.frames==self.meta.pottery.contact[p.id] then self:shatter("Vase",p,true) end
			if self.frames==60 then emit(self,"drop",i) end
			if self.frames==127 then emit(self,"bump",i) end
			if self.frames>=210 and (p.pending or math.abs(u.x)+math.abs(u.y)>.22) then
				p.pending=false
				p.getFrom="fall"
				p.rise=self.time
				set(p,"stand")
				emit(self,"stand",i)
			end
		elseif p.mode=="stand" then
			if p.clock+1e-6>=.75 then
				p.weight=0
				set(p,"walk")
			end
		elseif p.mode=="exit" and p.clock>=.77 then set(p,"gone") end
	end
	if self.physics then self.physics:advance(self) end
	if self.timeout and self.time>=self.timeout and self.clear<self.count then
		for _,p in self.actors do
			if station then
				if not p.door then self:board(p,if self.occupied[1] then 2 else 1) end
			elseif p.mode~="exit" and p.mode~="gone" then self:enter(p) end
		end
	end
	if not station then
		if self.clear==self.count then
			for _,p in self.actors do if p.mode~="gone" then return end end
			self.done="Station"
		end
		return
	end
	for i,p in self.actors do
		if p.mode~="board" then continue end
		p.intoCoffin-=dt
		if p.intoCoffin<=0 then
			self.clear+=1
			p.boarded=self.frames
			if p.physical then p.physical.active=false end
			set(p,"seated")
			emit(self,"lid",i)
		end
	end
	if self.bulbs<self.level and self.time>=(self.nextLight or 5.4) then
		self.bulbs+=1
		self.lights=self.lights or {}
		self.lights[self.bulbs]=self.time
		local wait=if self.physics then self.physics:lampDelay() else .36*(if self.lightRandom then self.lightRandom() else .5)
		self.nextLight=self.time+.25+wait
		emit(self,"lamp")
		if self.bulbs==8 then emit(self,"laugh") end
	end
	if self.physics then self.physics:cameras(self) end
	if self.clear==self.count then
		if not self.launch then
			self.launch=self.time
			emit(self,"launch")
		end
		if self.time-self.launch+1e-6>=Story.launchTime then self.done="Race" end
	end
end
return Story
