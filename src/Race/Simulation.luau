-- Fixed-step local match. Does not depend on Studio physics or rendering.
local V = if game then Vector3 else require("@lune/roblox").Vector3
local Road=if game then require(script.Parent.Road) else require("./Road")
local Impact=if game then require(script.Parent.Impact) else require("./Impact")
local Boost=if game then require(script.Parent.Boost) else require("./Boost")
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Reward=if game then require(script.Parent.Reward) else require("./Reward")
local Spark=if game then require(script.Parent.Spark) else require("./Spark")
local Obstacles=if game then require(script.Parent.Obstacles) else require("./Obstacles")
local Chassis=if game then require(script.Parent.Chassis) else require("./Chassis")
local Dancer=if game then require(script.Parent.Dancer) else require("./Dancer")
local Lessons=if game then require(script.Parent.Lessons) else require("./Lessons")
local Defeat=if game then require(script.Parent.Defeat) else require("./Defeat")
local PlayerRandom=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local Sim={dt=1/60}
Sim.__index=Sim
local dt=Sim.dt
local up=V.new(0,1,0)
local zero=V.new()
local idle={x=0,y=0}
local function hermite(a,b,m,n,t)
	return a+(b-a)*t*t*(3-2*t)+t*(1-t)*(m*(1-t)-n*t)
end
local function drag(speed)
	local t=math.min(1,speed/48)
	local x=.802301
	if t<x then return hermite(.0125,.316385,0,1.126318*x,t/x) end
	return hermite(.316385,.81875,1.126318*(1-x),3.409093*(1-x),(t-x)/(1-x))
end
local function event(p,kind)
	p.notice=kind
	p.noticeTime=.84
	p.eventId+=1
	-- score notices replace one another on screen, audio attacks do not
	if p.soundEvents then table.insert(p.soundEvents,kind) end
end
local function makeBody(s,v)
	return {pos=s.p,vel=v,frame=s,normal=s.u,ground=false,air=0,age=0,roll=0,pitch=0,
		speed=v.Magnitude,samples={},jumpTime=0,cooldown=0,charge=0,aimX=0,aimY=0,
		canBoost=false,boostTime=0,mode="ride",smooth=v,pads={},overlap={},kick=0,shake=0}
end
function Sim:spawn(p,retry)
	local s=self.road.chunks[self.checkpoint].spawn
	local charge=p.charge
	for k,v in pairs(makeBody(s,s.f*8)) do p[k]=v end
	p.pos+=s.r*(if #self.players==2 then (p.id==1 and -.72 or .72) else 0)
	p.charge=charge or 0
	p.target=nil
	p.rig=nil
	p.eye=nil
	if not retry then p.crash=nil end
	p.aimTarget=nil
	p.jumps=0
	p.wait=0
	p.diving=false
	p.sticky=false
	p.atGoal=false
	p.contactName,p.contactTime=nil,nil
	p.wallContact=false
	p.bumpAt=-1
	-- Player.Spawn(0) starts co_m_Spawn directly. Only the delayed
	-- m_Spawn after a crash triggers VHSEffectController.ActivateEffects.
	p.flash=if p.respawns==0 then 0 else .4
	p.signalAt=if p.respawns==0 then -100 else self.time
	p.respawns+=1
	if self.road.rigid and s.chunk.shell then
		p.rigid=true
		Chassis.spawn(p,self.road)
		if retry then
			-- m_Spawn runs from Update. The new impulse first appears in
			-- velocity on the following fixed step, not on the spawn frame.
			p.awaitImpulse=true
			p.vel,p.speed,p.air=V.new(),0,0
		else p.awaitImpulse=nil end
	end
end
-- Game.ChangeLevel calls PlayerLord.OnSceneLoad for each joined rider.
-- The counters below also survive a direct change of course. In a
-- campaign, Ride.advance passes JuiceQuantity separately to Boarding.
-- The rigid body, pickups and checkpoint belong to the old scene.
function Sim:carry()
	local saved={}
	for i,p in self.players do
		if p.lives>0 then saved[i]={lives=p.lives,points=p.points} end
	end
	return saved
end

-- Juicer.Start consumes one Random.Range(0,180) in scene order per
-- animated prop. The first Update rotates it once at scene time zero.
-- In a direct race nine more updates precede the first input sample.
-- Its vertical sine is on the application clock, independent of the yaw.
function Sim.animation(seed,clock,station)
	local rng=PlayerRandom.new(seed)
	return {
		clock=clock,age=if station then dt else dt*10,
		offset=function() return rng:range(0,180) end,
	},function() return rng:value() end
end

function Sim.new(road,count,training,hints,saved,animation)
	local self=setmetatable({road=road,players={},spares={},collected={},shrinking={},sparks={},checkpoint=1,training=training,
		time=0,finished=0,phase="race",serial=0},Sim)
	-- One animation per socket per run, shared between both riders. A new
	-- race can reuse the loaded road without changing an earlier simulation.
	self.motion={}
	for i,item in road.items do
		if item.kind==0 or item.kind==5 or item.kind==6 then
			self.motion[i]=if animation then Hull.motion(item,animation.offset(i),animation.clock,animation.age)
				else Hull.motion(item,item.angle,0,0)
		end
	end
	for i=1,count do
		local prior=saved and saved[i]
		self.players[i]={id=i,lives=if prior then prior.lives else 4,points=if prior then prior.points else 0,
			respawns=0,noticeTime=0,eventId=0,nextSpare=0}
	end
	for _,p in self.players do
		if hints~=false and road.level==0 then p.lesson=Lessons.new() end
		self:spawn(p)
	end
	if road.level==8 then
		self.dancer=Dancer.new(road)
		self.dancer:step(0,self.players)
	end
	return self
end
function Sim:die(p)
	if p.mode=="out" or p.mode=="wait" then return end
	-- Player.Died calls Break before consulting the number of lives.
	-- During the wait the spline cache is frozen, the rigid bodies are not.
	if p.mode=="ride" then
		local frame=p.frame
		self:shatter(p)
		p.frame=frame
	end
	if not self.training then p.lives-=1 end
	if p.lives<=0 then
		p.outAge=0
		self.firstOut=self.firstOut or p.id
	end
	p.mode=if p.lives>0 then "wait" else "out"
	p.wait=1
	p.boostTime=0
	p.target=nil
	p.flash=.5
	event(p,p.lives>0 and "RETRY" or "OUT")
end
function Sim:shatter(p,hit,point,entry)
	if p.mode~="ride" then return end
	local cf=if entry then entry.shell else Impact.coffin(p)
	p.mode="bones"
	table.clear(p.pads)
	p.shake=math.max(p.shake,.25)
	if hit and not point then
		-- Primitive sweeps have a separating axis but no contact manifold.
		-- Choose the centre of the support feature facing the obstacle.
		local n=cf:VectorToObjectSpace(hit)
		local low=math.huge
		for _,v in Hull.vertices do low=math.min(low,n:Dot(v)) end
		local sum,count=zero,0
		for _,v in Hull.vertices do
			if n:Dot(v)<low+.003 then sum+=v count+=1 end
		end
		point=cf*(sum/count)
	end
	p.crash=Impact.debris(p,self.time,hit,cf,point)
	local impulse=V.new(p.smooth.X,10,p.smooth.Z)
	if entry then
		-- The first visible frame still has the attached body, at rest.
		-- AddForce is consumed by the following FixedUpdate.
		p.vel=zero
		p.rig=Impact.launch(p,entry.before)
		p.rig.release,p.rig.impulse=entry.release,impulse
	else
		p.vel=impulse
		p.rig=Impact.launch(p,cf)
	end
	p.body,p.sensors=nil,nil
	p.frame=self.road:nearest(p.pos,p.frame.index)
	p.air=0
	p.ground=false
	p.diving=false
	p.jumps=1
	p.boostTime=0
	p.flash=.26
	p.signalAt=self.time
	event(p,"SHATTER")
end
local function board(p,q)
	p.mode="ride"
	p.rig=nil
	p.aimTarget=nil
	if q.vel.Magnitude>p.vel.Magnitude then p.vel=q.vel end
	p.pos=q.pos
	p.frame=q.frame
	p.normal=q.normal
	p.ground=q.ground
	p.roll,p.pitch=0,0
	p.canBoost=false
	p.jumps=0
	p.target=nil
	p.samples={}
	p.smooth=p.vel
	if p.rigid then Chassis.board(p,Impact.coffin(q)) end
	q.removed=true
	event(p,"SAVED")
end
function Sim:skeleton(p,m)
	local s=p.frame
	Road.steer(s,p.pos)
	local right=s.steering or s.r
	p.vel+=right*(13*m.x*dt)
	local input=right*m.x+(s.bank or s.u)*m.y
	if input.Magnitude>1e-6 then input=input.Unit end
	local dir=p.vel+s.f*2.5+input*3
	local eye=p.eye or (p.pos-s.f*4.15+up:Lerp(s.u,.34).Unit*2.12)
	local best,alignment=nil,.3
	for _,q in self.spares do
		if q.removed then continue end
		local delta=q.pos-p.pos
		if delta.Magnitude<1 then board(p,q) return end
		if p.jumps>0 and delta:Dot(delta)<4*p.vel.Magnitude then
			local dot=(q.pos-eye).Unit:Dot(if dir.Magnitude>1e-6 then dir.Unit else s.f)
			if dot>alignment then best=q alignment=dot end
		end
	end
	if p.jumps>0 then
		p.aimTarget=best
		if m.press then
			p.jumps=0
			local jump=s.f*(1+m.y*4)+right*(m.x*4)
			p.vel+=(if jump.Magnitude>1e-6 then jump.Unit else s.f)*18+up*8
			p.start=p.pos
			p.target=best
			p.tween=.4
		end
	end
	if p.target then
		local q=p.target
		if q.removed then p.target=nil p.aimTarget=nil return end
		p.tween-=dt
		local f=math.clamp(1-p.tween/.6,0,1)
		local t=if f<.5 then 2^(20*f-11) else 1-2^(-20*f+9)
		p.pos=p.start:Lerp(q.pos,t)
		p.frame=self.road:nearest(p.pos,s.index)
		Impact.pose(p,dt)
		if p.tween<=0 then board(p,q) end
	end
end
local function control(p,m,authored)
	local s=p.frame
	p.cooldown=math.max(0,p.cooldown-dt)
	p.vel+=s.r*(m.x*10*dt)
	Boost.move(p,m,dt,authored)
	if p.ground then
		p.charge=math.min(.5,p.charge+.75*dt)
		p.canBoost=false
	elseif not m.jump then p.canBoost=true end
	if m.press and (p.ground or (p.air<.1 and p.wasOnTrack)) and p.cooldown<=0 then
		p.cooldown=.2
		p.jumpTime=.2
		p.jumpNormal=p.normal
		-- Bottom vertices and the central impulse. Edge contacts lose lift.
		p.lift=math.clamp((s.width-math.abs((p.pos-s.p):Dot(s.r))+.35)/.7,.35,1)
		p.vel+=p.normal*(2.7+4.9*p.lift)
		p.ground=false
		p.wasOnTrack=false
		p.air=0
		event(p,"JUMP")
	end
	if not m.jump then p.jumpTime=0 end
	if p.jumpTime>0 then
		p.vel+=p.jumpNormal*(4.9*p.lift*(.05+.15*p.jumpTime))
		p.jumpTime-=dt
	end
	p.diving=m.dive==true
	if m.dive then p.vel-=up*(20*dt) end
	if p.canBoost and m.jump and p.charge>0 and not p.ground then
		p.boostTime+=dt
		p.charge=math.max(0,p.charge-dt)
		local aim=Boost.direction(p,false,authored and p.boostTime==dt)
		p.vel+=aim*((20+math.clamp(40*p.boostTime,1,800))*dt)
	else p.boostTime=0 end
	local a=math.min(1,p.air*3)
	p.roll+=(m.x*a*.85-p.roll)*.09
	p.pitch+=(-m.y*a*.65-p.pitch)*.09
end
function Sim:physics(p,m)
	local spare=not p.id
	local bones=p.mode=="bones"
	p.age+=dt
	local prev=p.frame
	local start=p.pos
	local rigid=p.body~=nil and not bones and not spare
	local impact,point,entry
	if not rigid then
		table.insert(p.samples,p.vel)
		if #p.samples>7 then table.remove(p.samples,1) end
		local sum,total=zero,0
		for _,v in p.samples do sum+=v total+=v.Magnitude end
		p.avgSpeed=total/#p.samples
		p.smooth=sum/#p.samples
	end
	local contact=p.ground
	if not rigid then p.ground=false end
	if rigid then
		local jump
		impact,jump,point,entry=Chassis.step(self,p,m or idle,drag)
		if jump then event(p,"JUMP") end
	elseif bones then
		Impact.pose(p,dt,self.road,self.sceneTime or self.time)
	else
		p.vel-=up*(9.81*dt)
		if not spare then p.vel*=1-drag(p.avgSpeed)*dt end
		p.pos+=p.vel*dt
	end
	local s=if rigid then p.frame else self.road:nearest(p.pos,prev.index)
	p.frame=s
	local x=(p.pos-s.p):Dot(s.r)
	local within=math.abs(x)<s.width+.18
	local speed=p.vel.Magnitude
	if not rigid and not bones and s.solid and within then
		local floor,n=Road.surface(s,x)
		local gap=(p.pos-floor):Dot(n)-.18
		-- Sweep the lower edge against the extruded profile, including exposed end faces.
		if not prev.solid and gap<-.42 and gap>-1.25 then impact=-s.f end
		if gap<=.025 and gap> -math.max(.42,math.abs(p.vel:Dot(n))*dt+.08)
			and p.vel:Dot(n)<.35 then
			if not contact and Impact.breaks(p,n,p.vel.Magnitude) then impact=n end
			p.pos-=n*gap
			p.vel-=n*p.vel:Dot(n)
			p.normal=n
			p.ground=true
			local side=s.f:Cross(n).Unit
			local prior=prev.f:Cross(n).Unit
			local forward=p.vel:Dot(s.f)
			local lateral=p.vel:Dot(side)
			-- Rolling contact transfers part of the turn into yaw, with free lateral slip.
			local oldSide=p.vel:Dot(prior)
			local newSide=(lateral*.27+oldSide*.73)*(1-.34*dt)
			p.vel=s.f*(math.sign(forward)*math.sqrt(math.max(0,p.vel:Dot(p.vel)-newSide*newSide)))+side*newSide
		end
	end
	local wallContact=false
	local function obstacle(isGround,normal,depth,label)
		if not normal then return end
		p.contactName=label
		p.contactTime=p.age
		if not isGround then wallContact=true end
		if isGround and not bones and Impact.breaks(p,normal,speed) then
			impact,point,entry=normal,nil,nil
			return
		end
		-- Non-frontal contacts slide along the wall instead of breaking the coffin.
		p.pos+=normal*depth
		p.vel-=normal*math.min(0,p.vel:Dot(normal))
		if normal:Dot(s.u)>.6 then p.normal=normal p.ground=true end
	end
	local track=self.road
	local area=track.trigger
	if bones then
		if area then
			local center=p.pos+p.rig.frames[1]*Impact.chest.center
			p.atGoal=Obstacles.sphereBox(area,center,Impact.chest.radius)~=nil
		end
	else
		local cf=Impact.coffin(p)
		if not spare then
			if self.dancer and not p.inside and self.dancer:enters(cf) then p.inside=true end
			local force=track.breaker
			if force and Hull.trigger(cf,force.cf,force.size) then
				self:shatter(p)
				return
			end
			p.atGoal=area and Hull.trigger(cf,area.cf,area.size)
		end
		if not p.atGoal then
			Obstacles.coffin(track,cf,p.pos-start,self.sceneTime or self.time,obstacle,p.body and p.body.support,p.body and p.body.solids)
			-- A test drop or a checkpoint reset can start deep inside an
			-- arch, without crossing an exterior triangle this frame.
			if not impact then
				for _,gate in track.gates do
					if (p.pos-gate.cf.Position).Magnitude>gate.size.X*19 then continue end
					local n,d=Impact.gate(gate,p.pos,p.vel)
					if n and d>gate.size.X*.5 then obstacle(true,n,d) end
				end
			end
		end
		if p.id then
			if wallContact and not p.wallContact then p.bumpAt=p.age end
			p.wallContact=wallContact
		end
	end
	if p.sticky or p.atGoal then return end
	if impact and not bones and Impact.breaks(p,impact,if entry then entry.speed else speed) then
		if spare then p.removed=true else self:shatter(p,impact,point,entry) return end
	end
	if bones and Impact.stopped(p) then self:die(p) end
	if rigid then
		local b=p.body
		if p.pos~=b.position or p.vel~=b.velocity then
			b.advance+=p.vel-b.velocity
			if p.pos~=b.position then b.center=nil end
			b.position=p.pos
			b.velocity=p.vel
		end
	elseif p.ground then
		if not bones and not spare and not contact and p.air>.05 then
			p.landingId=(p.landingId or 0)+1
			if p.air>.25 then p.land=.16 end
		end
		p.air=0
		p.wasOnTrack=true
	else p.air+=dt end
	p.speed=p.vel.Magnitude
	-- Player.AxKUpdate compares Y against the same spline projection
	-- as the controls. Across gaps this can be on another segment.
	if bones and track.authored then Road.steer(s,p.pos) end
	local guide=s.controlPoint or s.p
	local beyond=not track.authored and s.s>=track.length-.1 and (p.pos-guide):Dot(s.f)>14
	if p.pos.Y<guide.Y-14 or beyond then
		if spare then p.removed=true else self:die(p) end
	end
end
function Sim:pickups(p)
	local cf=Impact.coffin(p)
	for i,item in ipairs(self.road.items) do
		if self.collected[i] and not self.shrinking[i] then continue end
		local k=item.kind
		local d=item.cf.Position-p.pos
		if d:Dot(d)>(item.bound+(if self.shrinking[i] then .5 else 0))^2 then
			if self.shrinking[i] then p.overlap[i]=nil end
			if k==3 then p.pads[i]=nil end
			continue
		end
		local hit
		if k==2 then
			hit=if p.mode=="bones" then d.Magnitude<=item.size.X*.5+.16 else Hull.orb(cf,item.cf.Position,item.size.X*.5,p.body)
		elseif k==3 then
			-- Prop.OnTriggerEnter is per collider. Pad's serialized events
			-- do not despawn the pad or lock out the other player.
			local inside=p.mode=="ride" and Hull.trigger(cf,item.cf,item.size)
			hit=inside and not p.pads[i]
			p.pads[i]=inside or nil
		else
			local scale=if self.shrinking[i] then math.abs(Reward.factor(self,i)) else 1
			local inside=scale>0 and p.mode=="ride" and Hull.capsule(cf,Hull.pickup(self,i,item),item.half*scale,item.radius*scale)
			-- OnTriggerEnter is per coffin. Exiting and entering the moving
			-- capsule again can score twice, without resetting SpawnTimer.
			hit=inside and not p.overlap[i]
			p.overlap[i]=inside or nil
		end
		if not hit or (p.mode=="bones" and k~=2) then continue end
		if k==2 then
			self.checkpoint=item.chunk
			event(p,"CHECKPOINT")
		elseif k==3 then
			-- BoostVelocity uses AddForce(VelocityChange) inside OnTriggerEnter.
			-- The impulse applies in the next physics step. The sound and
			-- camera kick already start on the frame that touched the pad.
			local impulse=item.cf.LookVector*10
			if p.body then p.body.queued=(p.body.queued or zero)+impulse else p.vel+=impulse end
			p.shake=math.max(p.shake,.25)
			p.kick+=.5
			event(p,"PAD")
			continue
		elseif k==5 then
			p.lives+=1
			event(p,"+1 LIFE")
		else
			p.charge+=.5
			local points=if k==6 then 3 else 1
			p.points+=points
			event(p,"+"..points)
		end
		if k~=2 then
			if not self.shrinking[i] then self.shrinking[i]=self.time end
			Spark.emit(self,i,item,Hull.pickup(self,i,item))
		end
		self.collected[i]=true
	end
end
function Sim:spareFor(p)
	if self.time<p.nextSpare then return end
	for _,q in self.spares do
		local d=(q.pos-p.pos):Dot(p.frame.f)
		if d>0 and d<10 then return end
	end
	p.nextSpare=self.time+1
	local at=p.frame.s+math.max(6,math.abs(p.vel:Dot(p.frame.f))*2)
	for _,chunk in self.road.chunks do
		if at>chunk.exit.s then continue end
		local s=self.road:at(math.max(chunk.entry.s,at))
		for _,other in self.spares do
			if (other.pos-s.p).Magnitude<2 then return end
		end
		local q=makeBody(s,s.f*6-s.u*4)
		self.serial+=1
		q.serial=self.serial
		table.insert(self.spares,q)
		return
	end
end
-- Oriented rounded-box contact in the local Frenet frame. At the tapered ends
-- the side separation shrinks, so a glancing hit can slide past the nose.
local function collide(a,b)
	if a.parked or b.parked then return end
	if a.mode~="ride" or b.mode~="ride" or a.removed or b.removed then return end
	local delta=b.pos-a.pos
	if delta:Dot(delta)>5 then return end
	local forward=a.frame.f
	local side=a.frame.r
	local u=a.frame.u
	local y=delta:Dot(u)
	local x,z=delta:Dot(side),delta:Dot(forward)
	local dx,dz=.94-.22*math.abs(z)-math.abs(x),1.96-math.abs(z)
	if dx<=0 or dz<=0 or math.abs(y)>.34 then return end
	local normal,depth
	if math.abs(y)>.23 and .34-math.abs(y)<math.min(dx,dz) then
		normal,depth=u*math.sign(y),.34-math.abs(y)
	elseif dz<dx then
		normal,depth=forward*math.sign(z),dz
	else
		normal,depth=(side*(x>=0 and 1 or -1)+forward*(.22*math.sign(z))).Unit,dx
	end
	local relative=(a.vel-b.vel):Dot(normal)
	local share=if a.id and not b.id then .32 else .5
	a.pos-=normal*(depth*share)
	b.pos+=normal*(depth*(1-share))
	if relative>0 then
		a.vel-=normal*(relative*1.23*share)
		b.vel+=normal*(relative*1.23*(1-share))
		if relative>3 then
			a.land=.12 b.land=.12
			if a.id and a.age-a.bumpAt>.16 then a.bumpAt=a.age end
			if b.id and b.age-b.bumpAt>.16 then b.bumpAt=b.age end
		end
	end
end

function Sim:resultReady(touch)
	if self.phase=="lost" then return self.finished+1e-6>=Defeat.retryDelay end
	if self.phase~="won" then return false end
	-- Handheld players can tap after the phone's first second. The
	-- original controller and keyboard keep their two-second delay.
	return if touch then self.finished+1e-6>=1 else self.finished>2
end
function Sim:continueRace(id,touch)
	if self.phase=="won" and self:resultReady(touch) and id==self.winner then
		self.phase="advance"
		self.departure=0
	end
end

-- Keep the final launch in view until the skeleton freezes. Only the
-- countdown advances the menu. A single eliminated rider cannot end a duel.
local function afterLoss(sim,p,clock)
	p.outAge=(p.outAge or 0)+dt
	p.flash=math.max(0,p.flash-dt)
	if p.rig and p.outAge<Defeat.freeze+1e-6 then
		p.ground=false
		Impact.pose(p,dt,sim.road,clock)
		p.frame=sim.road:nearest(p.pos,p.frame.index)
		p.speed=p.vel.Magnitude
	elseif p.crash then
		Impact.stepDebris(sim.road,p.crash,dt)
	end
	if p.crash and p.crash.age>=1.5 then p.crash=nil end
end

-- Scene motion starts at Game.Start. The stopwatch starts at the tube
-- exit. Quick starts retain the reference-run clock used by Game.Reset.
function Sim:scene(time)
	self.sceneTime=time
	if self.dancer then
		-- Animator was nine frames into its loop at sample zero of the
		-- original direct-start capture. A new scene begins on frame one.
		self.dancer:step(math.round(time*60)-9,self.players)
	end
end
function Sim:tick(inputs)
	if self.phase~="race" then
		self.finished+=dt
		if self.phase=="advance" then self.departure+=dt
		elseif self.phase=="won" and inputs[self.winner].press then self:continueRace(self.winner) end
		if self.phase=="lost" then
			for _,p in self.players do afterLoss(self,p,self.time+self.finished) end
			if self.finished>=Defeat.timeout-1e-6 then self.phase="menu" end
		end
		return
	end
	self.time+=dt
	if math.abs(self.time)<1e-9 then self.time=0 end
	Reward.step(self)
	Spark.step(self)
	if self.sceneTime then self:scene(self.sceneTime+dt)
	elseif self.dancer then self.dancer:step(math.round(self.time*60),self.players) end
	local alive=0
	for i,p in ipairs(self.players) do
		if p.parked then alive+=1 continue end
		local m=inputs[i]
		if p.mode=="out" then afterLoss(self,p,self.time) continue end
		p.noticeTime-=dt
		p.kick=0
		p.shake=math.max(0,p.shake-dt)
		p.flash=math.max(0,p.flash-dt)
		if p.crash then
			if not (p.crash.dynamic and (p.mode=="bones" or p.mode=="wait") and not p.target) then
				Impact.stepDebris(self.road,p.crash,dt)
			end
			if p.crash.age>=1.5 then p.crash=nil end
		end
		p.land=math.max(0,(p.land or 0)-dt)
		alive+=1
		if p.mode=="wait" then
			p.ground=false
			Impact.pose(p,dt,self.road,self.sceneTime or self.time)
			p.speed=p.vel.Magnitude
			if p.crash and p.crash.age>=1.5 then p.crash=nil end
			-- Single-precision subtraction leaves a tiny positive remainder
			-- at tick 60. The recorded one-second delay ends on tick 61.
			p.wait-=.01666666
			if p.wait<=0 then self:spawn(p,true) end
			continue
		end
		if p.awaitImpulse then
			p.awaitImpulse=nil
			Chassis.spawn(p,self.road)
			continue
		end
		-- The original spawns AI coffins only in a connected Seganet match.
		if self.road.spareCoffins then self:spareFor(p) end
		if p.mode=="bones" then self:skeleton(p,m) elseif not p.body then control(p,m,self.road.authored) end
		if not p.target then self:physics(p,m) end
		if p.crash and p.crash.age>=1.5 then p.crash=nil end
		if p.mode=="wait" or p.mode=="out" then continue end
		if p.lesson and self.time>0 then p.lesson:step(m,if p.mode=="ride" then Impact.coffin(p) else nil) end
		self:pickups(p)
		if p.mode=="ride" then
			if p.diving then p.kick+=.05 end
			if p.boostTime>0 then
				p.shake=math.max(p.shake,.05)
				p.kick+=.05+math.min(.8,p.boostTime*.5)
			end
		end
		local finish=p.sticky or p.atGoal
		if not self.road.heart and not self.road.trigger then
			local g=self.road.goal:PointToObjectSpace(p.pos)
			finish=math.abs(g.Z+.28)<1.05 and math.abs(g.X)<2.9 and math.abs(g.Y)<4.5
		end
		if finish then
			self.phase="won"
			self.winner=i
			return
		end
	end
	if alive==0 then self.phase="lost" end
	if #self.players==2 then collide(self.players[1],self.players[2]) end
	for i,p in self.players do
		for _,q in self.spares do collide(p,q) end
	end
	for i=#self.spares,1,-1 do
		local q=self.spares[i]
		for j=1,i-1 do collide(q,self.spares[j]) end
		if not q.removed then self:physics(q) end
		if q.removed or q.age>9 then table.remove(self.spares,i) end
	end
end
return Sim
