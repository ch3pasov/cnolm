-- The two holders aim along the same axis that accelerates the coffin.
local Road=if game then require(script.Parent.Road) else require("./Road")
local CF=if game then CFrame else require("@lune/roblox").CFrame
local V=if game then Vector3 else require("@lune/roblox").Vector3
local Boost={near=3.855,far=5.3,scale=1.5797737,turnSpeed=math.rad(900)}

-- CoffinController scales local Y from the rear cap of each cylinder.
-- The exporter aligns that axis with local -Z, including the 9.4 degree
-- angle to the coffin. Keep the fixed end in place on every charge change.
function Boost.gauge(at,size,charge,cylinder)
	local fill=math.clamp(2*charge,0,1)
	-- The Part-only tube points along local +X. Its back cap stays fixed too.
	if cylinder then
		return at*CF.new((fill-1)*size.X*.5,0,0),V.new(fill*size.X,size.Y,size.Z)
	end
	return at*CF.new(0,0,(1-fill)*size.Z*.5),V.new(size.X,size.Y,fill*size.Z)
end

local function advance(current,target,dt,authored)
	-- MoveTowards receives the raw pair, including the diagonal outside
	-- the unit disk. Only then does CoffinController clamp the result.
	if not authored and target.Magnitude>1 then target=target.Unit end
	local delta=target-current
	if delta.Magnitude>5*dt then delta=delta.Unit*(5*dt) end
	local nextAim=current+delta
	if authored and nextAim.Magnitude>1 then nextAim=nextAim.Unit end
	return nextAim
end

-- The renderer can sample a fractional tick without changing the two
-- solver-owned components or reading a button edge.
function Boost.sample(p,dt,axes)
	if not axes or dt<=1e-7 then return p.aimX,p.aimY end
	local v=advance(V.new(p.aimX,p.aimY,0),axes,math.min(dt,1/60),true)
	return v.X,v.Y
end

function Boost.move(p,m,dt,authored)
	local aim=advance(V.new(p.aimX,p.aimY,0),V.new(m.x,m.y,0),dt,authored)
	p.aimX,p.aimY=aim.X,aim.Y
end

function Boost.direction(p,ground,initial,remainder,axes)
	local f=p.frame
	if initial then return f.f end
	local x,y=Boost.sample(p,remainder or 0,axes)
	local offset=if ground then f.f*(2+y) else f.f+f.u*y
	return (offset+f.r*x).Unit
end

function Boost.sight(p,remainder,axes)
	-- Both branches of CoffinController point the helper transform down
	-- the spline first. Adding to the world position before normalising
	-- matters on distant bends. The local stick only changes forward,
	-- except when ignition keeps the helper's full bank for one step.
	local f=p.frame
	local basis=Road.lookAt(p.pos,p.pos+f.f,f.bank or f.u)
	if p.boostTime>0 and p.boostTime<=1/60 then return basis end
	local x,y=Boost.sample(p,remainder or 0,axes)
	local stick=if p.ground then V.new(x,0,-2-y) else V.new(x,y,-1)
	local dir=basis:VectorToWorldSpace(stick.Unit)
	return Road.lookAt(V.zero,dir,V.yAxis)+p.pos
end

-- Quaternion.RotateTowards always uses the shorter arc. Depending on
-- the quaternion sign, ToAxisAngle can also describe the complementary
-- rotation, e.g. 250 degrees instead of -110 on a nose-up exit.
function Boost.arc(delta)
	local axis,angle=delta:ToAxisAngle()
	if angle>math.pi then return -axis,2*math.pi-angle end
	return axis,angle
end

-- RotateTowards with a per-second cap. Rendering never feeds the smoothed
-- transform back into the collision solver or changes the trajectory.
function Boost.pose(actor,p,fallback,dt,reset)
	local rotation=actor.rotation
	if reset or p.respawns~=actor.spawn or not rotation then
		rotation=fallback.Rotation
		actor.spawn=p.respawns
		actor.recovery=0
	end
	if p.boostTime>0 then
		local aim=Boost.sight(p).Rotation
		local _,angle=Boost.arc(rotation:Inverse()*aim)
		local step=Boost.turnSpeed*math.min(.1,dt)
		rotation=if angle<=step or angle<1e-5 then aim else rotation:Lerp(aim,step/angle)
		actor.recovery=1
	else
		local look=fallback.Rotation
		if not p.ground and p.vel.Magnitude>1 then
			local velocity=Road.lookAt(V.zero,p.vel,p.frame.u).Rotation
			look=look:Lerp(velocity,math.min(1,p.air*6))
		end
		actor.recovery=math.max(0,actor.recovery-dt*(if p.ground then 6 else 1.7))
		rotation=rotation:Lerp(look,1-math.exp(-dt*(22-19*actor.recovery)))
	end
	actor.rotation=rotation
	return CF.new(p.pos)*rotation
end
return Boost
