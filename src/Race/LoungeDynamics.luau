-- Fixed step shared by the two characters, the telephone launch,
-- breakable pots and the animated transfer into each coffin.
local api=if game then nil else require("@lune/roblox")
local Roster=if game then require(script.Parent.Roster) else require("./Roster")
local Rotation=if game then require(script.Parent.Rotation) else require("./Rotation")
local V=(Vector3 or api.Vector3).new
local C=(CFrame or api.CFrame).new
local Body=if game then require(script.Parent.LoungeBody) else require("./LoungeBody")
local Contact=if game then require(script.Parent.LoungeContact) else require("./LoungeContact")
local Clay=if game then require(script.Parent.Porcelain) else require("./Porcelain")
local Y,O,dt=V(0,1,0),V(),1/60
local clamp=math.clamp
local Live={}
Live.__index=Live

local function emit(st,name,id) table.insert(st.cues,{name,id}) end
local function mode(p,name) p.mode,p.clock=name,0 end
local Room=if game then require(script.Parent.RoomCollision) else require("./RoomCollision")
local Walk=if game then require(script.Parent.LoungeWalker) else require("./LoungeWalker")
local Recovery=if game then require(script.Parent.RecoveryPose) else require("./RecoveryPose")
local Gait=if game then require(script.Parent.LoungeGait) else require("./LoungeGait")
function Live.new(st,bank,seed,bar)
	local data=bank:bodySetup()
	local clay=if bar then Clay.glass(bar,seed)
		else Clay.new(data.clay,seed,C(unpack(st.meta.doors[st.level+1])):Inverse())
	local self=setmetatable({bank=bank,bar=bar,data=data,clay=clay,world=Contact.begin(dt),
		room=Room.new(bank:roomHull(bar~=nil),bar~=nil),colliders={},rigs={}},Live)
	if not bar then
		for _,p in st.actors do self:attach(st,p) end
	end
	return self
end
function Live:attach(st,p)
	local id=Roster.motion(p.id,st.meta)
	local d=self.data.actors[id]
	local clip=self.bank:clip(d.release[st.level+1].name)
	local body=Body.new(d,st.level,clip,self.bank:clip("Fall"..id):frame(1),if self.bar then id else nil)
	p.physical=body
	body.player=p
	body.idle,body.walk={},{}
	p.proxy=Walk.new(p)
	for _,c in body.bodies do c.player=p end
	local phone=C(unpack(st.meta.miniPhone))
	body.rootOffset=body.heading:VectorToObjectSpace(clip:marker(0)-phone.Position)
	if self.bar then
		p.gait=Gait.new(self.bank,id)
		p.gait:reset(st.frames+2)
		p.joint=p.pos+p.rot:VectorToWorldSpace(p.gait.hip)
	else p.heading,p.rot,p.prevRot=body.heading,body.heading,body.heading end
end
local function loosen(bank,st,p,v)
	local rig=p.physical
	if p.gait and p.gait.current then
		rig:detach(C(p.pos)*p.rot,p.gait.skin,v)
		rig.active=true
		return
	end
	local id=Roster.motion(p.id,st.meta)
	local poses=bank:clip("Idle"..id):sample(st.time+id*.171,true,rig.idle)
	if p.weight>.001 then
		local walk=bank:clip("Walk"..id):sample(p.walk,true,rig.walk)
		for i,now in poses do poses[i]=now:Lerp(walk[i],p.weight) end
	end
	rig:detach(C(p.pos)*p.rot,poses,v)
	rig.active=true
end
-- GoRagdoll, move the hierarchy by its top joint, KillVelocities.
-- The original clears linear velocity and the hop counter, retaining
-- angular velocity. DisableInput still permits GetJump_IMMEDIATE.
function Live:reset(st,p,point)
	local rig=p.physical
	if not rig.active then loosen(self.bank,st,p,O) end
	local delta=point-rig.hip
	rig:setKinematic(false)
	for _,c in rig.bodies do
		c.center+=delta
		c.v=O
	end
	rig:sync(true)
	rig.input=nil
	p.proxy.force,p.proxy.input=nil,nil
	p.vel,p.pos,p.joint=O,point,point
	p.pending,p.ready,p.ground,p.outside=false,false,false,st.scene=="Lounge"
	p.lift,p.hops=0,0
	mode(p,"fall")
end
local function movement(p,input)
	return (p.forward*input.y+p.right*input.x)*2
end
local function getUp(st,p)
	local rig=p.physical
	rig:setKinematic(true)
	rig.upFrom,rig.upRot=rig.hip,rig.frames[1].Rotation
	rig.upTo=p.rot*rig.heading:Inverse()
	p.pos=rig.hip
	p.ground,p.rise,p.vel=true,st.time,O
	p.getFrom=p.mode
	local id=Roster.motion(p.id,st.meta)
	local bank=st.physics.bank
	p.gait=p.gait or Gait.new(bank,id)
	p.gait:reset()
	rig.recovery=rig.recovery or Recovery.new(bank,id)
	rig.recovery:start(rig,p,st.scene=="Station")
	mode(p,"stand")
	emit(st,"stand",p.index)
end
-- GetJump_IMMEDIATE is edge-triggered and tests the pelvis speed.
-- Moving a stick by itself does not cancel the fall.
function Live:control(st,p,u)
	local rig=p.physical
	if not rig then return false end
	if p.mode=="walk" or p.mode=="select" then
		p.proxy.input=u
		return true
	elseif p.mode=="stand" then
		-- GetUp waits for both eases, a .25s settle and one rendered frame.
		if p.clock>=46*dt-1e-6 then
			p.weight,p.vel=0,O
			p.pos=rig.upFrom
			rig.active=false
			p.proxy.force=nil
			mode(p,"walk")
		end
		return true
	elseif p.mode=="fall" or p.mode=="dive" then
		if not self.bar and st.frames==60 then emit(st,"drop",p.index) end
		if not self.bar and st.frames>=60 and st.frames<=90 then
			rig:portal(st.frames)
			rig.active=true
		end
		rig.input=u
		return true
	end
	return false
end

-- AxKUpdate consumes this tick's CollisionCache and pelvis velocity
-- after simulation, then schedules forces for the next physics step.
local function looseControls(self,st,p,rig)
	local u=rig.input
	rig.input=nil
	local top=rig.bodies[1]
	local touched=0
	for _,c in rig.bodies do if c.recent and st.frames-c.recent<30 then touched+=1 end end
	if touched>2 then p.hops=2 end
	if touched<=6 then
		rig.delay=(rig.delay or .1)-dt
	elseif (rig.delay or .1)<0 then
		-- SoundLord selects one of two bumps and its pitch.
		self.clay.random:discard(2)
		emit(st,"bump",p.index)
		rig.delay=.1
	end
	if not self.bar and st.frames<=90 then return end
	local slow=top.v:Dot(top.v)<.1
	p.ready=slow
	if u.press and slow then
		getUp(st,p)
	elseif p.mode=="dive" then
		local v=movement(p,u)
		if p.lift>0 and u.dive then
			p.lift-=dt
			rig:impulse((v+Y*2)*(2*dt))
		else p.lift=0 end
		if u.divePress and p.hops>0 then
			p.hops-=1
			rig:impulse((v+Y*1.3).Unit*2.2)
			self.clay.random:discard(1)
			emit(st,"dive",p.index)
		end
		rig:forces(u,dt)
	end
end

-- The top joint is kinematic during both tweens. The limbs remain
-- dynamic and respond to that moving attachment at every solver step.
local function pivot(rig,pos,rot)
	local c=rig.bodies[1]
	c.center,c.rot=pos+rot:VectorToWorldSpace(c.def.center),rot
end
local function tween(p)
	local rig=p.physical
	local k=clamp(p.clock*2,0,1)
	if p.mode=="board" then
		pivot(rig,p.startJoint:Lerp(p.destination,k^3),rig.boardRot)
	elseif p.mode=="stand" then
		local f=1+2.70158*(k-1)^3+1.70158*(k-1)^2
		local turn=if k<.5 then 4*k^3 else 1-4*(1-k)^3
		pivot(rig,rig.upFrom+p.rot:VectorToWorldSpace(rig.rootOffset)*f,Rotation.spherical(rig.upRot,rig.upTo,turn))
	end
end
function Live:mount(st,p)
	local rig=p.physical
	if not rig.active then loosen(self.bank,st,p,O) end
	rig:setKinematic(true)
	rig.boardRot=rig.frames[1].Rotation
	p.startJoint=rig.hip
end
local function entrance(st,p)
	local rig=p.physical
	for index,b in st.meta.markers do
		if st.occupied[index] then continue end
		for _,c in rig.bodies do
			local at=c.center
			local bound=c.def.radius or .16
			if math.abs(at.X-b[1])>b[4]*.5+bound+math.abs(c.arm.X) then continue end
			if math.abs(at.Y-b[2])>b[5]*.5+bound+math.abs(c.arm.Y) then continue end
			if math.abs(at.Z-b[3])>b[6]*.5+bound+math.abs(c.arm.Z) then continue end
			st:board(p,index)
			return
		end
	end
end
function Live:advance(st)
	local world=Contact.begin(dt,self.world)
	local active,actors=self.rigs,self.colliders
	table.clear(active)
	table.clear(actors)
	for _,p in st.actors do
		local rig=p.physical
		if not rig or p.mode=="gone" then continue end
		if p.mode=="seated" then rig.active=false end
		if rig.active and (self.bar or st.frames>90) then
			rig:remember()
			tween(p)
			rig:prepare(dt)
			active[#active+1]=rig
			if p.mode~="board" then
				Contact.self(world,rig)
				for _,c in rig.bodies do Contact.ground(world,c,self.room) end
				actors[#actors+1]=rig
			end
		elseif (p.mode=="walk" or p.mode=="select") and p.proxy.input then
			local walk=p.proxy
			walk:prepare(world,self.room,st,dt)
			active[#active+1]=walk
			actors[#actors+1]=walk
		end
	end
	if #actors==2 then Contact.between(world,actors[1],actors[2]) end
	if st.bar then st.bar:contacts(world,actors,active) end
	self.clay:prepare(world,actors,dt,self.room)
	for _,h in world.hits do
		if h.a.player then h.a.recent=st.frames end
		if h.b.player then h.b.recent=st.frames end
	end
	Contact.solve(world,active,dt)
	self.clay:finish(world,dt,function(name,generation,point,speed)
		if self.bar then
			st.panes[name]=st.time
			emit(st,"glass",1)
		elseif generation==1 then
			st.vases[name]={time=st.time,point=point,speed=speed,physical=true}
			emit(st,"vase",1)
		end
	end)
	for _,p in st.actors do
		local rig=p.physical
		if rig and rig.input and (p.mode=="dive" or p.mode=="fall") then looseControls(self,st,p,rig) end
	end
	for _,rig in active do
		local p=rig.player
		if not p then continue end
		if p.mode=="walk" or p.mode=="select" then
			local u=rig.input
			rig.input=nil
			if rig.door and not st.occupied[rig.door] then
				st:board(p,rig.door)
			elseif not self.bar and p.pos.Y< -10 then st:reset(p)
			elseif u.divePress then
				local velocity=(movement(p,u)+Y*1.8)*2
				loosen(self.bank,st,p,velocity)
				p.physical:forces(u,dt)
				p.vel,p.ground,p.lift,p.hops=velocity,false,.5,3
				self.clay.random:discard(1)
				mode(p,"dive")
				emit(st,"dive",p.index)
			else rig:update(u,dt) end
		elseif p.mode=="fall" or p.mode=="dive" then
			p.vel=rig.bodies[1].v
			p.pos=rig.hip
			if not self.bar then
				if p.mode=="dive" then entrance(st,p) end
				if rig.hip.Y< -10 then st:reset(p) end
			end
		end
	end
end
-- The pitch of PlayRepost and the wait between lamps are sampled
-- before PlayerCamera runs. Even an unshaken camera uses five draws.
function Live:lampDelay()
	local rng=self.clay.random
	rng:discard(1)
	return rng:range(0,.36)
end
function Live:cameras(st)
	self.clay.random:discard(5*#st.actors)
end
return Live
