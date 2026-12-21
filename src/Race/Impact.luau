-- Pure fixed-step collision and articulated pose solver, shared by Lune and the client.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local data=if game then require(script.Parent.BodyData) else require("./BodyData")
local Road=if game then require(script.Parent.Road) else require("./Road")
local Debris=if game then require(script.Parent.Debris) else require("./Debris")
local Ragdoll=if game then require(script.Parent.Ragdoll) else require("./Ragdoll")
local Breakup=if game then require(script.Parent.Breakup) else require("./Breakup")
local Impact={lighting=data.lighting}
local zero=V()
Impact.chest=Ragdoll.chest
local function unit(v)
	return if v:Dot(v)>1e-10 then v.Unit else zero
end

function Impact.breaks(p,normal,speed)
	if speed<1 or not normal then return false end
	local axis=if p.id then p.frame.f else unit(p.smooth or p.vel)
	return math.abs(normal:Dot(axis))>(if p.id then .65 else .85)
end

-- Return a separating normal even for a glancing hit on the rim of a gate.
function Impact.gate(g,pos,velocity,radius)
	local k=g.size.X
	local v=g.cf:PointToObjectSpace(pos)/k
	-- Inner edge of the 20-sided opening, in the source mesh's coordinates.
	local margin=if radius then radius/k else 0
	local dz=(if radius then 2.25+margin else 2.4)-math.abs(v.Z)
	if dz<0 or v.Y< -5.32-margin then return end
	local h=v.Y-3.939
	local r=math.sqrt(v.X^2+h*h)
	local outer=math.sqrt(v.X^2+math.max(h,0)^2)
	local sector=math.pi/10
	local inner=2.848*math.cos(sector*.5)/math.cos(math.atan2(h,v.X)%sector-sector*.5)-margin
	if outer>14.15+margin or r<inner then return end
	local n=V(0,0,if v.Z>=0 then 1 else -1)
	local depth=dz
	-- Deep overlap on the first sample: infer the entering face from motion.
	if velocity and dz>1.8 and r>3.4 and math.abs(velocity:Dot(g.cf.LookVector))>.85*velocity.Magnitude then
		return g.cf.LookVector*(if velocity:Dot(g.cf.LookVector)>0 then -1 else 1),depth*k
	end
	if r-inner<depth then n=V(-v.X/r,-h/r,0) depth=r-inner end
	if 14.15+margin-outer<depth then n=unit(V(v.X,math.max(0,h),0)) depth=14.15+margin-outer end
	return g.cf:VectorToWorldSpace(n),depth*k
end
function Impact.launch(p,cf)
	return Ragdoll.launch(p,cf or Impact.coffin(p))
end
function Impact.pose(p,dt,road,time)
	if p.rig then Ragdoll.update(p,road,dt,time) end
end
function Impact.stopped(p)
	if not p.rig or p.vel:Dot(p.vel)>=2 then return false end
	local count=0
	for _,untilTime in p.rig.touch do
		if untilTime>p.rig.age then count+=1 end
	end
	return count>3
end
function Impact.skin(frames,point,weights)
	local v=zero
	for i=1,#weights,2 do
		v+=(frames[weights[i]]*point)*weights[i+1]
	end
	return v
end

function Impact.coffin(p)
	if p.body and p.mode=="ride" then return CF.new(p.pos)*p.body.rotation end
	local f=p.frame.f
	if p.vel.Magnitude>1 then f=f:Lerp(p.vel.Unit,.48).Unit end
	local u=p.normal:Lerp(p.frame.u,math.clamp(p.air*2,0,1))
	return Road.lookAt(p.pos,p.pos+f,u)*CF.Angles(p.pitch,0,p.roll)
end

function Impact.debris(p,t,hit,cf,contact)
	if cf then
		local crash=Breakup.new(p,cf,t,contact)
		if crash then return crash end
	end
	-- A failed cut already consumed its serial. The playable build keeps
	-- one complete fallback set for this case, shared across both views.
	return Debris.new(p,cf or Impact.coffin(p),t,hit,cf~=nil)
end
function Impact.stepDebris(road,crash,dt)
	if crash.dynamic then Breakup.step(road,crash,dt) else Debris.step(road,crash,dt) end
end
return Impact
