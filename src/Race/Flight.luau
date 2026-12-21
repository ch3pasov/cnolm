-- Visual angular motion of the player coffin. The translational solver and
-- collision probes remain independent of the interpolated model.
local math3=if game then nil else require("@lune/roblox")
local V=(Vector3 or math3.Vector3).new
local CF=CFrame or math3.CFrame
local Road=if game then require(script.Parent.Road) else require("./Road")
local Boost=if game then require(script.Parent.Boost) else require("./Boost")
local Flight={}
local zero=V()
-- Values reported by the running convex MeshCollider. Its auxiliary box
-- is disabled at runtime. The centre of mass lies forward of the pivot.
local inertia=V(.283588678,.326929837,.0583411381)
local center=V(0,0,-.0471863262)
local function limited(w)
	local magnitude=w.Magnitude
	return if magnitude>7 then w*(7/magnitude) else w
end
function Flight.free(r,omega,f,prevAir,air,x,y,dt)
	-- Pose at the start of the step uses the previous angular velocity.
	-- Relative torque then uses the updated principal axes. Angular vectors
	-- acquire the opposite X and Y signs when reflecting Unity Z.
	local rate=omega.Magnitude
	if rate>1e-6 then
		r=CF.fromAxisAngle(omega/rate,math.min(7,rate)*dt)*r
	end
	local pitch=if r.RightVector:Dot(f.r)<0 then 2*y else -2*y
	local roll=if r.LookVector:Dot(f.f)<0 then x else -x
	local torque=V(pitch,0,roll)*math.clamp(prevAir*3,0,1)
	local dw=r:VectorToWorldSpace(torque/inertia)*dt
	local drag=1.3*math.clamp(air*1.2,0,1)
	return r,limited((omega+dw)*(1-dt*drag))
end

-- Six unique corners on each broad face. Unity put a trigger on each
-- indexed vertex, including duplicated seam vertices. The two faces
-- consequently produce different pitch and roll impulses.
local corners={
	{-.24931,-.980967,3,4},{.24931,-.980967,3,3},
	{-.24931,.980967,3,4},{.24931,.980967,3,3},
	{-.49284005,-.43139681,2,2},{.49284005,-.43139681,2,2},
}
local function impulse(side)
	local sum=zero
	for _,point in corners do
		local x,z=point[1],point[2]
		local count=point[if side<0 then 3 else 4]
		local arm=V(x,.15*side,z)-center
		local push=V(x,side,z).Unit*(-.15*2.7*count)
		sum+=arm:Cross(push)
	end
	return sum/inertia
end
local base,lid=impulse(-1),impulse(1)
local function support(r,normal)
	local n=r:VectorToObjectSpace(normal)
	return .15*math.abs(n.Y)+math.max(.24931*math.abs(n.X)+.980967*math.abs(n.Z),
		.49284*math.abs(n.X)+.431397*n.Z)
end

-- Approximate ground settling without applying the visible rotation back
-- to the collision hull. Preserve the nearest broad face after a barrel roll.
local function settle(s,p,dt)
	local n=p.normal
	local r=s.rotation
	local facing=r.LookVector-n*r.LookVector:Dot(n)
	local drive=p.frame.f-n*p.frame.f:Dot(n)
	if drive.Magnitude<.01 then drive=p.frame.r end
	drive=drive.Unit
	if facing.Magnitude<.02 then facing=drive end
	local slip=p.vel-n*p.vel:Dot(n)
	if slip.Magnitude>1 then drive=drive:Lerp(slip.Unit,.38).Unit end
	local polarity=if r.UpVector:Dot(n)<0 then -1 else 1
	local tangent=facing.Unit:Lerp(drive,1-math.exp(-3.2*dt))
	local target=Road.lookAt(zero,tangent,n*polarity)
	local axis,angle=Boost.arc(target*r:Inverse())
	local moved=math.min(7*dt,angle*(1-math.exp(-19*dt)))
	if moved>1e-6 then r=CF.fromAxisAngle(axis,moved)*r end
	if s.grounded and angle<.55 then
		-- Carry bank rotation through a lip. Cross products avoid a
		-- direction ambiguity around a 180-degree heading change.
		local t=s.previousNormal:Cross(n)/dt
		s.omega=s.omega:Lerp(limited(t),1-math.exp(-14*dt))
	else s.omega*=math.exp(-16*dt) end
	s.rotation=r
	s.offset=n*math.clamp(support(r,n)-.18,-.03,.8)
	s.lift=nil
end

function Flight.step(p,m,dt)
	if p.mode~="ride" then p.flight=nil return end
	if p.body then
		local b=p.body
		b.cf=CF.new(p.pos)*b.rotation
		p.flight=b
		return b.cf
	end
	local s=p.flight
	if not s or s.spawn~=p.respawns then
		s={rotation=Road.lookAt(zero,p.frame.f,p.normal),omega=zero,spawn=p.respawns,
			grounded=p.ground,air=0,previousNormal=p.normal,frame=p.frame,offset=zero}
		p.flight=s
	end
	if p.ground then
		settle(s,p,dt)
		s.air=0
	else
		if s.grounded and m.press and p.jumpTime>0 then
			local kick=if s.rotation.UpVector:Dot(s.previousNormal)<0 then lid else base
			s.lift=s.rotation:VectorToWorldSpace(kick)*p.lift
			s.omega=limited(s.omega+s.lift)
		end
		if s.lift and p.jumpTime>0 and m.jump then
			s.omega=limited(s.omega+s.lift*(.05+.15*p.jumpTime))
		else s.lift=nil end
		-- The original ground triggers persist briefly after the centre lifts.
		local air=math.max(0,p.air-1/6)
		s.rotation,s.omega=Flight.free(s.rotation,s.omega,s.frame,s.air,air,m.x or 0,m.y or 0,dt)
		s.air=air
		s.offset*=math.exp(-18*dt)
		if p.boostTime>0 then
			local aim=Boost.sight(p).Rotation
			local _,angle=Boost.arc(s.rotation:Inverse()*aim)
			s.rotation=s.rotation:Lerp(aim,math.min(1,Boost.turnSpeed*dt/math.max(1e-6,angle)))
		end
	end
	s.grounded,s.previousNormal,s.frame=p.ground,p.normal,p.frame
	s.cf=CF.new(p.pos+s.offset)*s.rotation
	return s.cf
end

return Flight
