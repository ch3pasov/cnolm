-- Fixed-step unit-mass coffin. Motion, contact, launch and rendering share
-- one orientation. Angular vectors reflect X/Y when mirroring Unity's Z.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Road=if game then require(script.Parent.Road) else require("./Road")
local Contact=if game then require(script.Parent.Contact) else require("./Contact")
local Boost=if game then require(script.Parent.Boost) else require("./Boost")
local Obstacles=if game then require(script.Parent.Obstacles) else require("./Obstacles")
local LaunchTube=if game then require(script.Parent.LaunchTube) else require("./LaunchTube")
local Chassis={}
local zero=V()
local up=V(0,1,0)
-- Single-precision Time.fixedDeltaTime from the Windows build.
local dt=0.016666660085320473
local step=V(0,-9.81*dt,0)
local clamp,min,max,abs=math.clamp,math.min,math.max,math.abs
local inverse=V(1,1,1)/Hull.inertia
local function inertia(rotation,torque)
	return rotation:VectorToWorldSpace(rotation:VectorToObjectSpace(torque)*inverse)
end
local function turn(r,w)
	local rate=w.Magnitude
	if rate>1e-6 then return (CF.fromAxisAngle(w/rate,rate*dt)*r):Orthonormalize() end
	return r
end
local function sample(p)
	local samples=p.samples
	local sum,total=zero,0
	if #samples==7 then table.remove(samples,1) end
	samples[#samples+1]=p.vel
	for _,v in samples do sum+=v total+=v.Magnitude end
	p.smooth=sum/#samples
	p.avgSpeed=total/#samples
end
local function reset(p,r)
	local body={rotation=r,omega=zero,position=p.pos,advance=p.vel,turn=zero,timers=table.create(12,0),
		lock=0,cool=0,contacts=0,count=0,pressed=0}
	p.body=body
	p.sensors=body
	p.samples={}
	p.jumpTime,p.cooldown=0,0
	p.flight=nil
	p.slideLoop=false
	return body
end
function Chassis.spawn(p,road)
	local body=reset(p,CF.new())
	local f=Road.steer(road:nearest(p.pos,p.frame.index),p.pos)
	local t=if f.chunk.launch and p.pos==f.chunk.spawn.p then f.chunk.launch else f.f
	p.frame=f
	p.vel=(t*8+step)*(1-.0125*dt)
	p.speed=p.vel.Magnitude
	p.smooth=zero
	p.avgSpeed=0
	p.samples={zero}
	p.air=dt
	body.advance=p.vel
end
function Chassis.board(p,cf)
	reset(p,cf.Rotation)
end
function Chassis.launch(p,body,r,m)
	local sum,torque=zero,zero
	local jumping=m.press and body.lock==0
	local fire=jumping and body.cool==0
	local count=0
	for i,n in body.timers do
		if n<=0 then continue end
		local group=(body.weights or Hull.weights)[i]
		count+=group.weight
		body.timers[i]=if fire then 0 else n-1
		if fire then
			-- AxKFixedUpdate subtracts two transformed points. Their
			-- world-space precision is visible on the later bends.
			local point=p.pos+r:VectorToWorldSpace(Hull.vertices[i])
			local probe=p.pos+r:VectorToWorldSpace(group.sensor)
			local force=(point-probe)*(2.7*group.weight)
			sum+=force
			torque+=(point-p.pos):Cross(force)
		end
	end
	body.count=count
	p.ground=count>0
	local delta,w=zero,zero
	if jumping then
		body.lock=13
		body.cool=13
		body.force,body.torque=zero,zero
		if fire and count>0 then
			local impulse=sum
			body.force=impulse
			body.torque=torque
			local central=if impulse.Magnitude>2.7e-5*count then impulse.Unit*2.7 else zero
			delta=impulse+central
			w=body.torque-r:VectorToWorldSpace(Hull.com):Cross(impulse)
			body.pressed+=1
		end
	else body.cool=max(0,body.cool-1) end
	if body.lock>0 then
		if m.jump then
			-- Keep the original world-space force and the application point
			-- relative to the pivot, even as the coffin rotates under it.
			local factor=.05+.15*((body.lock-1)*dt)
			delta+=body.force*factor
			w+=(body.torque-r:VectorToWorldSpace(Hull.com):Cross(body.force))*factor
			body.lock-=1
		else body.lock=0 end
	end
	p.cooldown=max(0,body.cool-1)*dt
	p.jumpTime=max(0,body.lock-1)*dt
	-- CoffinController preserves all three components of the contact
	-- impulses, including the lateral component on a banked launch.
	return delta,inertia(r,w),fire and count>0
end

local function accelerate(p,body,m,r)
	local f=p.frame
	local pitch=if r.RightVector:Dot(f.r)<0 then 2*m.y else -2*m.y
	local roll=if r.LookVector:Dot(f.f)<0 then m.x else -m.x
	local torque=V(pitch,0,roll)*clamp(p.air*3,0,1)
	local dw=r:VectorToWorldSpace(torque*inverse)*dt
	local delta,extra,jumped=Chassis.launch(p,body,r,m)
	dw+=extra
	delta+=(f.steering or f.r)*(m.x*10*dt)
	p.diving=m.dive==true
	if p.diving then delta-=up*(20*dt) end
	Boost.move(p,m,dt,true)
	if p.ground then
		if p.air>.05 then
			p.slideLoop=true
			p.landingId=(p.landingId or 0)+1
			if p.air>.25 then p.land=.16 end
		end
		p.air=0
		p.wasOnTrack=true
		p.charge=min(.5,p.charge+.75*dt)
		p.canBoost=false
	else
		-- CoffinController changes the loops before integrating airtime.
		if p.air<.05 then p.slideLoop=false end
		p.air+=dt
		if not m.jump then p.canBoost=true end
	end
	if m.jump and p.canBoost and p.charge>0 then
		p.boostTime+=dt
		-- Unity's captured fixedDeltaTime is .01666666. At .5 units
		-- the small remainder still funds frame 31 of this boost.
		p.charge=max(0,p.charge-dt)
		local aim=Boost.sight(p)
		delta+=aim.LookVector*((20+clamp(40*p.boostTime,1,800))*dt)
		local axis,angle=Boost.arc(aim.Rotation*r:Inverse())
		if angle>.00001 then r=CF.fromAxisAngle(axis,min(angle,Boost.turnSpeed*dt))*r end
	else p.boostTime=0 end
	return delta,dw,r,jumped
end

-- OnCollisionEnter sees the new physical shell. Its child rigidbodies
-- were kinematic before the step and still carry the previous display
-- pose relative to the old rigidbody. Detach them in this moving frame.
function Chassis.detach(previous,body,impact)
	return impact*body:ToObjectSpace(previous)
end

-- The visible transform in Unity is interpolated one step behind the
-- rigidbody. Keep the previous pose while the next velocity is available.
function Chassis.step(sim,p,m,drag)
	local track=sim.road
	local b=p.body
	local start=p.pos
	local r=b.rotation
	local previous=r
	if start==b.position then
		if b.velocity and b.velocity~=p.vel then b.advance+=p.vel-b.velocity end
		-- PhysX advances the mass centre. Keep that position across ticks
		-- instead of rounding both the pivot and the rotation offset.
		local before=b.center or (p.pos+r:VectorToWorldSpace(Hull.com))
		r=turn(r,b.turn)
		b.center=before+b.advance*dt
		-- A newly placed body has no pending displacement. Leave its
		-- supplied transform intact in that case.
		if b.advance~=zero or r~=previous then
			p.pos=b.center-r:VectorToWorldSpace(Hull.com)
		end
	else
		-- External relocation (e.g. recovery or a test reset) invalidates
		-- cached contacts and any previously integrated displacement.
		b=reset(p,r)
	end
	local physical=r
	local f=track:nearest(p.pos,p.frame.index)
	Road.steer(f,p.pos)
	p.frame=f
	sample(p)
	local dv,dw,rotation,jumped=accelerate(p,b,m,r)
	if r~=rotation then b.center=p.pos+rotation:VectorToWorldSpace(Hull.com) end
	r=rotation
	if b.queued then dv+=b.queued b.queued=nil end
	local v=(p.vel+dv+step)*(1-dt*drag(p.avgSpeed))
	local w=(b.omega+dw)*(1-1.3*dt*clamp(p.air*1.2,0,1))
	if w.Magnitude>7 then w=w.Unit*7 end
	local pose=CF.new(p.pos)*r
	local hits,touches=Contact.query(track,pose,b.weights)
	local list=Obstacles.static(track,p.pos,Hull.radius+.1+dt*v.Magnitude)
	if list then Contact.scenery(list,pose,hits) end
	local prior=b.solids
	b.solids=nil
	Obstacles.sensors(sim,pose,touches,hits,b.weights)
	if b.tube and not LaunchTube.query(b.tube,pose,b.weights,touches,hits) then b.tube=nil end
	for i in touches do b.timers[i]=6 end
	b.support=nil
	-- CoffinShatter reads Collision.relativeVelocity before the solver
	-- can remove nearly all forward speed on a head-on strike.
	local incoming=p.vel.Magnitude
	local collision,point
	local normal=zero
	for _,hit in hits do
		normal+=hit.n
		local solid=hit.face and hit.face.solid
		if solid then
			if not b.solids then b.solids={} end
			b.solids[solid]=true
			p.contactName,p.contactTime=solid.name,p.age
			if (not prior or not prior[solid]) and abs(hit.n:Dot(f.f))>.65 and not collision then
				collision,point=hit.n,p.pos+hit.point
			end
		elseif hit.ramp then
			b.support=hit.ramp
			p.contactName=hit.ramp.name
			p.contactTime=p.age
		elseif b.contacts==0 and abs(hit.n:Dot(f.f))>.65 and not collision then
			collision,point=hit.n,p.pos+hit.point
		end
	end
	local sweep
	p.vel,b.omega,b.advance,b.turn,sweep=Contact.resolve(track,pose,hits,v,w,dt,list)
	if sweep then
		normal=sweep.n
		local solid=sweep.solid
		local entered=b.contacts==0
		if solid then
			p.contactName,p.contactTime=solid.name,p.age
			if not b.solids then b.solids={} end
			b.solids[solid]=true
			entered=not prior or not prior[solid]
		end
		if entered and not collision and math.abs(normal:Dot(f.f))>.65 then collision,point=normal,sweep.point end
	end
	if normal.Magnitude>.001 then p.normal=normal.Unit end
	b.contacts=#hits+(if sweep then 1 else 0)
	b.position,b.rotation=p.pos,r
	b.velocity=p.vel
	p.speed=p.vel.Magnitude
	if collision then
		local rot=turn(r,b.turn)
		local pivot=p.pos+b.advance*dt+r:VectorToWorldSpace(Hull.com)-rot:VectorToWorldSpace(Hull.com)
		local shell=rot+pivot
		local before=previous+start
		return collision,jumped,point,{shell=shell,before=before,release=Chassis.detach(before,physical+p.pos,shell),speed=incoming}
	end
	return collision,jumped,point
end
return Chassis
