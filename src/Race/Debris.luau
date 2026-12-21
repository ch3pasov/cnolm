-- Separately simulated pieces of the two coffin shells. The cuts and first
-- separation velocities are from the supplied game. There is no baked path.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local data=if game then require(script.Parent.BodyData) else require("./BodyData")
local Road=if game then require(script.Parent.Road) else require("./Road")
local Obstacles=if game then require(script.Parent.Obstacles) else require("./Obstacles")
local Debris={}
local gravity=V(0,-9.81,0)
local function vec(t) return V(unpack(t)) end
local function limited(w)
	local mag=w.Magnitude
	return if mag>7 then w*(7/mag) else w
end
local sets={}
for index,rows in {data.pieces,unpack(data.alternatives)} do
	local pack={}
	for i,a in rows do
		local s=vec(a.size)
		local q=s*s
		local com=vec(a.com)
		local support={}
		for j,pt in a.support do support[j]=vec(pt)-com end
		pack[i]={name=a.name,center=vec(a.center),size=s,support=support,com=com,
			velocity=vec(a.speed),spin=limited(vec(a.spin)),
			inv=V(12,12,12)/V(q.Y+q.Z,q.X+q.Z,q.X+q.Y)}
	end
	sets[index]=pack
end
function Debris.new(p,cf,t,hit,failedCut)
	local variant=1
	if not failedCut then
		variant=(p.breakCount or 0)%#sets+1
		p.breakCount=(p.breakCount or 0)+1
	end
	local pieces={}
	for i,d in sets[variant] do
		local rotation=cf.Rotation
		local vel=rotation:VectorToWorldSpace(d.velocity)
		local spin=rotation:VectorToWorldSpace(d.spin)
		if hit then
			-- Outgoing normal velocity and torque at the point of impact.
			local arm=rotation:VectorToWorldSpace(d.center)
			local bounce=hit*(math.min(3.5,math.max(0,-p.smooth:Dot(hit))*.09))
			vel+=bounce
			spin=limited(spin+arm:Cross(bounce)*2)
		end
		local point=cf*d.center
		pieces[i]={index=p.frame.index,name=d.name,size=d.size,pos=point,vel=vel,body=d,
			center=point+rotation:VectorToWorldSpace(d.com),rotation=rotation,spin=spin}
	end
	return {t=t,pieces=pieces,age=0,model=if variant==1 then "Debris" else "Debris"..variant}
end
local function inv(b,torque)
	local r=b.rotation
	return r:VectorToWorldSpace(r:VectorToObjectSpace(torque)*b.body.inv)
end
local function resolve(b,arm,n,depth)
	if depth<=0 then return end
	local v=b.vel+b.spin:Cross(arm)
	local speed=v:Dot(n)
	b.center+=n*math.min(depth,.32)
	if speed>=0 then return end
	local inertia=inv(b,arm:Cross(n))
	local impulse=n*(-1.06*speed/(1+n:Dot(inertia:Cross(arm))))
	local slip=v-n*speed
	local mag=slip.Magnitude
	if mag>1e-5 then impulse-=slip*math.min(.56*impulse.Magnitude/mag,.15) end
	b.vel+=impulse
	b.spin=limited(b.spin+inv(b,arm:Cross(impulse)))
end
local function support(b,n)
	local localN=b.rotation:VectorToObjectSpace(n)
	local min,point=math.huge,nil
	for _,p in b.body.support do
		local h=localN:Dot(p)
		if h<min then min=h point=p end
	end
	return b.rotation:VectorToWorldSpace(point),min
end
function Debris.step(road,crash,dt)
	crash.age+=dt
	for _,b in crash.pieces do
		b.vel+=gravity*dt
		b.center+=b.vel*dt
		b.spin*=1-.05*dt
		local rate=b.spin.Magnitude
		if rate>.001 then b.rotation=CF.fromAxisAngle(b.spin/rate,rate*dt)*b.rotation end
		local f=road:nearest(b.center,b.index)
		b.index=f.index
		local x=(b.center-f.p):Dot(f.r)
		if f.solid and math.abs(x)<f.width+1 then
			local arm=support(b,f.u)
			local lateral=x+arm:Dot(f.r)
			if math.abs(lateral)<=f.width then
				local floor,n,valid=Road.surface(f,lateral)
				if valid~=false then
					local gap=(b.center+arm-floor):Dot(n)
					if gap<.012 and gap>-.9 then
						resolve(b,arm,n,.012-gap)
						b.spin*=.93
						b.vel*=.993
					end
				end
			end
		end
		-- Keep fragments on the correct side of a struck column or blade.
		Obstacles.limbs(road,b,crash.t+crash.age,function(_,_,probe)
			local radius=math.clamp(b.size.Magnitude*.16,.03,.26)
			local n,depth=probe(b.center,radius)
			if n then resolve(b,-n*radius,n,depth) end
		end)
		b.pos=b.center-b.rotation:VectorToWorldSpace(b.body.com)
	end
end
return Debris
