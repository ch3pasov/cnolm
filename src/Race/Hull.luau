-- The player collider is a convex hexagonal prism. Unity's mesh has 34
-- points because of UV and normal seams. The jump script visits all 34.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local Hull={radius=1.025,com=V(0,0,-.0471863262),inertia=V(.283588678,.326929837,.0583411381)}
local clamp,abs,sqrt=math.clamp,math.abs,math.sqrt
local a,b,h,w=.249310121,.492840052,.980967,.4313968
local dy=.15
local zero=V()
local rim={V(-a,0,-h),V(a,0,-h),V(b,0,-w),V(a,0,h),V(-a,0,h),V(-b,0,-w)}
local edges,normals,vertices,weights={},{},{},{}
for i,u in rim do
	local d=rim[i%6+1]-u
	edges[i]=d.Unit
	normals[i]=V(d.Z,0,-d.X).Unit
	for j=1,2 do
		local sign=if j==1 then -1 else 1
		local pos=u+V(0,dy*sign,0)
		local offset=(u+V(0,sign,0)).Unit*.15
		local count=if abs(u.X)>.4 then 2 elseif j==2 and u.X<0 then 4 else 3
		table.insert(vertices,pos)
		table.insert(weights,{weight=count,sensor=pos+offset,force=-offset*(2.7*count)})
	end
end
Hull.rim,Hull.edges,Hull.normals,Hull.vertices,Hull.weights=rim,edges,normals,vertices,weights
-- AxKStartLocal adds the 15 cm displacement in WORLD space, then parents
-- the probe. Each coffin keeps those local offsets until it is replaced.
-- Only a level start with the identity rotation uses the default weights.
function Hull.probes(basis)
	local result=table.create(#weights)
	for i,w in weights do
		local v=vertices[i]
		-- AxKStartLocal creates the detector in world space, then parents
		-- it to the coffin. Preserve rounding at the launch coordinates
		-- before transforming the relative position to local space.
		local world=(basis*v)+(w.sensor-v)
		local sensor=basis:VectorToObjectSpace(world-basis.Position)
		result[i]={weight=w.weight,sensor=sensor,force=(v-sensor)*(2.7*w.weight)}
	end
	return result
end
-- Closest point in the solid. Mirror the two equal sides, then test the
-- nose, shoulder, waist and tail in the horizontal plane.
local function closest(x,y,z)
	local sx=if x<0 then -1 else 1
	x=abs(x)
	local zz=clamp(z,-h,h)
	if x<=a then return V(x*sx,clamp(y,-dy,dy),zz) end
	local dx,dz=b-a,if z< -w then -h+w else h+w
	local m=x-b
	if m<=0 and (z+w)*dx/dz<=-m then return V(x*sx,clamp(y,-dy,dy),z) end
	-- Project onto the sloping edge on this side of the shoulder.
	local t=clamp((-m*dx+(z+w)*dz)/(dx*dx+dz*dz),0,1)
	return V(sx*(b-t*dx),clamp(y,-dy,dy),-w+t*dz)
end
Hull.closest=closest
function Hull.distance(cf,point)
	local p=cf:PointToObjectSpace(point)
	return (p-closest(p.X,p.Y,p.Z)).Magnitude
end
-- Prop.OnTriggerEnter always recognises a CoffinController on the
-- collider itself. PlayerLord.GetPlayerByCollider additionally accepts
-- its children only if the root object is the player's coffin. A
-- launch from the room has MiniVapeLounge as its root for this ride.
function Hull.orb(cf,center,radius,body)
	if Hull.distance(cf,center)<=radius then return true end
	if body and body.inLoungeTree then return false end
	local probes=body and body.weights
	local dist=(radius+.33)^2
	local at=cf:PointToObjectSpace(center)
	for _,w in probes or weights do
		local q=at-w.sensor
		if q:Dot(q)<dist then return true end
	end
	return false
end
-- Minimize squared distance from a segment to this solid convex hull.
-- Its derivative has the sign of the dot product with the residual.
function Hull.segment(cf,mid,half,threshold)
	local anchor=cf:PointToObjectSpace(mid)
	local axis=cf:VectorToObjectSpace(half)
	local l,r=-1,1
	local result,best,p,bestPoint
	local q=axis:Dot(axis)
	local t=if q<1e-10 then 0 else clamp(-axis:Dot(anchor)/q,l,r)
	for i=1,11 do
		p=anchor+axis*t
		local hit=closest(p.X,p.Y,p.Z)
		local delta=p-hit
		local d2=delta:Dot(delta)
		if not best or d2<best then best,result,bestPoint=d2,delta,hit end
		if threshold and best<=threshold*threshold then return sqrt(best) end
		local slope=delta:Dot(axis)
		if math.abs(slope)<1e-7 then break end
		if slope<0 then l=t else r=t end
		t=(l+r)*.5
	end
	return sqrt(best),if best>1e-10 then cf:VectorToWorldSpace(-result).Unit else zero,cf*bestPoint
end
function Hull.capsule(cf,mid,span,radius)
	local delta=mid-cf.Position
	if delta:Dot(delta)>(Hull.radius+span.Magnitude+radius)^2 then return false end
	return Hull.segment(cf,mid,span,radius)<=radius
end

-- SAT for the 12-vertex coffin and an oriented box. axes and support
-- functions are in box space. Used by pads, the phone and the final trigger.
local function project(axis,center,right,up,back,size)
	local x=abs(axis:Dot(right))
	local y=abs(axis:Dot(up))*dy
	local z=axis:Dot(back)
	local d=axis:Dot(center)
	local e=abs(axis.X)*size.X+abs(axis.Y)*size.Y+abs(axis.Z)*size.Z+y
	local cap=a*x+h*abs(z)
	local left=e+math.max(cap,b*x+w*z)-d
	local rightDepth=e+math.max(cap,b*x-w*z)+d
	return math.min(left,rightDepth),if left<rightDepth then 1 else -1
end
local axes={V(1,0,0),V(0,1,0),V(0,0,1)}
function Hull.box(cf,box,fullSize,tolerance)
	local half=fullSize*.5
	local center=box:PointToObjectSpace(cf.Position)
	local bound=1.03+(tolerance or 0)
	if abs(center.X)>half.X+bound or abs(center.Y)>half.Y+bound or abs(center.Z)>half.Z+bound then return false end
	local relative=box:ToObjectSpace(cf)
	local right,up,back=relative.RightVector,relative.UpVector,-relative.LookVector
	local best,normal=math.huge,zero
	local function overlap(axis)
		local scale=axis:Dot(axis)
		if scale<1e-9 then return true end
		local depth,sign=project(axis,center,right,up,back,half)
		if depth<0 and (if tolerance then depth*depth>tolerance*tolerance*scale else depth< -1e-5) then return false end
		if depth*depth<best*best*scale then
			local divisor=math.sqrt(scale)
			best=depth/divisor
			normal=axis*(sign/divisor)
		end
		return true
	end
	for _,axis in axes do
		if not overlap(axis) or not overlap(axis:Cross(up)) then return false end
	end
	if not overlap(up) then return false end
	for j=1,6 do
		if j==4 then continue end
		if not overlap(relative:VectorToWorldSpace(normals[j])) then return false end
		local edge=relative:VectorToWorldSpace(edges[j])
		for _,axis in axes do if not overlap(axis:Cross(edge)) then return false end end
	end
	return true,box:VectorToWorldSpace(normal),best
end
-- Static convex mesh / box trigger overlap accepts about 12 mm of
-- separation on this hull. Edge axes here are not unit length. This is
-- a trigger tolerance only, never an extra impulse or a larger sensor.
function Hull.trigger(cf,box,size)
	return Hull.box(cf,box,size,math.sqrt(.00015))
end
-- Continuous separating axes. The triangle is expressed relative to the
-- hull at the end of the tick. A swept interval catches thin faces even
-- when the velocity is enough to pass through them in a single step.
function Hull.triangle(cf,A,B,C,delta)
	local u,v,s=cf:PointToObjectSpace(A),cf:PointToObjectSpace(B),cf:PointToObjectSpace(C)
	local disp=cf:VectorToObjectSpace(delta)
	local entry,exit=-math.huge,1
	local depth,normal=math.huge,zero
	local during,penetration
	local function axis(n)
		local length=n:Dot(n)
		if length<1e-11 then return true end
		local x=abs(n.X)
		local z=n.Z
		local cap=a*x+h*abs(z)
		local top=math.max(cap,b*x-w*z)+dy*abs(n.Y)
		local bottom=math.max(cap,b*x+w*z)+dy*abs(n.Y)
		local pu,pv,ps=n:Dot(u),n:Dot(v),n:Dot(s)
		local first=top-math.min(pu,pv,ps)
		local last=bottom+math.max(pu,pv,ps)
		local step=n:Dot(disp)
		if first<math.min(0,step)-1e-6 or last<math.min(0,-step)-1e-6 then return false end
		if abs(step)>1e-8 then
			local near=1-(if step>0 then first else -last)/step
			local far=1+(if step>0 then last else -first)/step
			if far<exit then exit=far end
			if near>entry then
				entry=near
				during=if step>0 then -n else n
				penetration=if step>0 then first else last
			end
			if entry>exit+1e-5 or exit<0 then return false end
		end
		local d=math.min(first,last)
		if d*d<depth*depth*length then
			local k=1/sqrt(length)
			depth=d*k
			normal=n*(if first<last then -k else k)
		end
		return true
	end
	if not axis((v-u):Cross(s-u)) or not axis(axes[2]) then return end
	for i=1,6 do if i~=4 and not axis(normals[i]) then return end end
	for index=1,3 do
		local edge=if index==1 then v-u elseif index==2 then s-v else u-s
		if not axis(edge:Cross(axes[2])) then return end
		for i=1,6 do if i~=4 and not axis(edge:Cross(edges[i])) then return end end
	end
	if entry<=0 and depth< -1e-6 then return end
	if entry>0 and during then
		depth=penetration/during.Magnitude
		normal=during.Unit
	end
	return cf:VectorToWorldSpace(normal),math.max(0,depth),math.max(0,entry)
end
-- Juicer.Start uses the same random scalar in two different units. Its
-- angle is local, but the sine is evaluated on Unity's application clock.
function Hull.motion(item,offset,clock,age)
	local life=item.kind==5
	local speed=if life then 2 else 1
	local degrees=if life then 250 else 200
	return {phase=offset+clock*speed,yaw=offset+age*degrees,speed=speed,degrees=degrees}
end
function Hull.position(item,time,motion)
	local a=if motion then motion.phase+time*motion.speed else item.angle+time*(if item.kind==5 then 2 else 1)
	return item.cf.Position+item.bob*(.15*math.sin(a))
end
function Hull.pickup(sim,index,item)
	-- Trigger callbacks precede the Juicer.Update that moves the capsule.
	local motion=sim.motion and sim.motion[index]
	return Hull.position(item,math.max(0,(sim.sceneTime or sim.time)-(sim.dt or 1/60)),motion)
end
return Hull
