-- CoffinController.SafeCoffin. Each rider owns the kinematic interval.
-- The tube, including the first contact and the controls, runs through
-- the normal chassis. No captured poses or velocities steer the launch.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local C=(CFrame or api.CFrame).new
local Chassis=if game then require(script.Parent.Chassis) else require("./Chassis")
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Road=if game then require(script.Parent.Road) else require("./Road")
local Tube=if game then require(script.Parent.LaunchTube) else require("./LaunchTube")
local Boarding={release=13,exit=33}
local zero=V()
function Boarding.door(road,meta)
	return C(unpack(meta.doors[road.level+1]))
end
function Boarding.mount(sim,p,meta,id,charge)
	local door=Boarding.door(sim.road,meta)
	local cf=door*C(unpack(meta.coffin[id]))
	local flat=cf.LookVector*V(1,0,1)
	p.launch={base=cf,forward=flat.Unit,tick=0}
	p.rail,p.parked,p.mode=id,true,"ride"
	p.vel,p.speed,p.avgSpeed,p.smooth=zero,0,0,zero
	p.pos=cf.Position
	p.frame=Road.steer(sim.road:nearest(p.pos),p.pos)
	p.normal=p.frame.u
	p.charge=charge or 0
	p.flash,p.signalAt,p.canBoost,p.ground,p.air=0,-100,false,true,0
	Chassis.board(p,cf)
	p.body.tube=Tube.new(door,id)
	p.body.weights=Hull.probes(cf)
	-- SafeBoarding keeps Coffin_PLAYER parented to MiniVapeLounge.
	-- A replacement spawned after a crash has a new root.
	p.body.inLoungeTree=true
end
-- Called just before the normal physics pass. The first step with
-- velocity has no previous displacement: Unity interpolates the body
-- from the old kinematic pose. Gravity and steering take effect at once.
function Boarding.step(sim,p)
	local l=p.launch
	l.tick+=1
	if l.tick>Boarding.release then
		p.parked,p.launch=nil,nil
		return
	end
	local b=p.body
	local previous=b.rotation+p.pos
	local at=l.base+l.forward*(2*math.min(1,l.tick/12))
	p.pos,b.position=at.Position,at.Position
	p.frame=Road.steer(sim.road:nearest(p.pos,p.frame.index),p.pos)
	p.normal=p.frame.u
	local touches={}
	-- Kinematic trigger callbacks belong to the pose before this
	-- frame's SafeCoffin tween. The sensor placement is world-relative.
	Tube.query(b.tube,previous,b.weights,touches)
	for i in touches do b.timers[i]=6 end
	if l.tick==Boarding.release then
		p.vel=l.forward*30
		p.speed=30
		b.velocity,b.advance=p.vel,zero
	end
end
-- Immediate entrance used by offline driving fixtures and the smaller
-- room fallback. Run the same two-person launch with neutral input.
function Boarding.start(sim,meta,slots,charge)
	local Chase=if game then require(script.Parent.Chase) else require("./Chase")
	local idle={x=0,y=0}
	local origin=Boarding.door(sim.road,meta)
	local cameras,inputs={},{}
	for i,p in sim.players do
		Boarding.mount(sim,p,meta,slots[i],charge and charge[i])
		cameras[i],inputs[i]=Chase.new(sim.road),idle
		p.entryEye=origin*C(unpack(meta.miniCam))
		cameras[i]:fixed(p)
	end
	-- Run the same cache, pickup and player-contact steps as Station.
	-- Both riders share one clock, including the last turn of the tube.
	sim.time=-Boarding.exit/60
	for _=1,Boarding.exit do
		for _,p in sim.players do
			if p.launch then Boarding.step(sim,p) end
		end
		sim:tick(inputs)
		for i,p in sim.players do cameras[i]:fixed(p) end
	end
	for i,p in sim.players do p.entryEye=cameras[i].cf end
end
return Boarding
