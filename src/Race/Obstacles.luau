-- Local physical world. Only colliders reported enabled in the level are
-- included. A decorative mesh may be much larger than the actual solid.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Reward=if game then require(script.Parent.Reward) else require("./Reward")
local Lessons=if game then require(script.Parent.Lessons) else require("./Lessons")
local Obstacles={}
local abs,clamp,min,max=math.abs,math.clamp,math.min,math.max
local zero=V()
local function get(key)
	if game then return require(script.Parent.Geometry[key]) end
	return require("./Geometry/"..key)
end
local function point(t,i) return V(t[i],t[i+1],-t[i+2]) end
local function near(delta,h,r)
	return abs(delta.X)<=h.X+r and abs(delta.Y)<=h.Y+r and abs(delta.Z)<=h.Z+r
end
local function bounds(d,s,r)
	return abs(d.X)<=s+r and abs(d.Y)<=s+r and abs(d.Z)<=s+r
end
function Obstacles.setup(road,data)
	road.hazards={}
	for i,g in data.hazards or {} do
		local h={key=g.key,name=g.name,ground=g.layer==10,sticky=g.sticky,basis=g.basis,
			center=point(g.bounds,1),size=V(g.bounds[4],g.bounds[5],g.bounds[6])}
		road.hazards[i]=h
	end
	road.capsules={}
	for i,v in data.capsules or {} do
		local s=v.shape
		local center=point(s,1)
		local half=point(s,4)
		road.capsules[i]={name=v.name,center=center,half=half,radius=s[7],bound=s[7]+half.Magnitude,mill=v.mill}
	end
end

local function prepare(h)
	local columns=h.basis
	local origin,x,y,z=point(columns,1),point(columns,4),point(columns,7),point(columns,10)
	local function map(a,b,c) return origin+x*a+y*b+z*c end
	local function positive(a) return V(abs(a.X),abs(a.Y),abs(a.Z)) end
	local dx,dy,dz=positive(x),positive(y),positive(z)
	local leaves={}
	for index=1,get(h.key) do
		local data=get(h.key..index)
		local vertices=table.create(#data.vertices)
		for i,v in data.vertices do vertices[i]=map(v[1],v[2],v[3]) end
		local start=1
		for _,box in data.leaves do
			local a,b,c,d,e,f,last=unpack(box)
			local p=map((a+d)*.5,(b+e)*.5,(c+f)*.5)
			local size=(dx*(d-a)+dy*(e-b)+dz*(f-c))*.5
			leaves[#leaves+1]={center=p,size=size,vertices=vertices,faces=data.faces,start=start,stop=last}
			start=last+1
		end
	end
	h.leaves=leaves
end
local function triangles(h,p,r,callback)
	if not h.leaves then prepare(h) end
	-- The metal rim rides the animated chest. Keep the tree in bind space
	-- and transform just the triangles that survive the broad phase.
	local motion=h.motion
	if motion then p=motion:PointToObjectSpace(p) end
	for _,leaf in h.leaves do
		if not near(p-leaf.center,leaf.size,r) then continue end
		local v,f=leaf.vertices,leaf.faces
		for i=leaf.start,leaf.stop,3 do
			local a,b,c=v[f[i]],v[f[i+1]],v[f[i+2]]
			if min(a.X,b.X,c.X)>p.X+r or max(a.X,b.X,c.X)<p.X-r
				or min(a.Y,b.Y,c.Y)>p.Y+r or max(a.Y,b.Y,c.Y)<p.Y-r
				or min(a.Z,b.Z,c.Z)>p.Z+r or max(a.Z,b.Z,c.Z)<p.Z-r then continue end
			if motion then callback(motion*a,motion*b,motion*c) else callback(a,b,c) end
		end
	end
end
-- Static scenery participates in the same pre-integration step as
-- the spline. The final articulated machine still uses its moving tree.
function Obstacles.static(road,pos,reach)
	local list
	for _,h in road.hazards do
		if (h.key=="Column" or h.key=="Wall" or h.key=="Gate") and not h.motion and near(pos-h.center,h.size,reach) then
			if not list then list={} end
			list[#list+1]=h
		end
	end
	return list
end
Obstacles.triangles=triangles

function Obstacles.turn(road,time)
	local mill=road.mill
	return mill.cf*CF.Angles(0,0,mill.omega*time)*mill.cf:Inverse()
end
function Obstacles.segment(record,rotation)
	if record.mill then
		return rotation*record.center,rotation:VectorToWorldSpace(record.half)
	end
	return record.center,record.half
end
function Obstacles.sweep(g,cf,delta)
	local center=cf.Position-delta*.5
	local range=Hull.radius+delta.Magnitude*.5
	if not near(center-g.center,g.size,range) then return end
	local best,depth,t0=nil,0,math.huge
	triangles(g,center,range,function(a,b,c)
		local n,d,t=Hull.triangle(cf,a,b,c,delta)
		if n and (t<t0-1e-5 or (abs(t-t0)<1e-5 and d>depth)) then
			best,depth,t0=n,d,t
		end
	end)
	return best,depth,t0
end

-- Closest point on a triangle, including all three edges and vertices.
function Obstacles.closest(p,a,b,c)
	local ab,ac,ap=b-a,c-a,p-a
	local d1,d2=ab:Dot(ap),ac:Dot(ap)
	if d1<=0 and d2<=0 then return a end
	local bp=p-b
	local d3,d4=ab:Dot(bp),ac:Dot(bp)
	if d3>=0 and d4<=d3 then return b end
	local vc=d1*d4-d3*d2
	if vc<=0 and d1>=0 and d3<=0 then return a+ab*(d1/(d1-d3)) end
	local cp=p-c
	local d5,d6=ab:Dot(cp),ac:Dot(cp)
	if d6>=0 and d5<=d6 then return c end
	local vb=d5*d2-d1*d6
	if vb<=0 and d2>=0 and d6<=0 then return a+ac*(d2/(d2-d6)) end
	local va=d3*d6-d5*d4
	if va<=0 and d4>=d3 and d5>=d6 then return b+(c-b)*((d4-d3)/((d4-d3)+(d5-d6))) end
	return a+(ab*vb+ac*vc)/(va+vb+vc)
end
local function ballTriangle(g,p,r)
	local normal,depth=nil,0
	triangles(g,p,r,function(a,b,c)
		local d=p-Obstacles.closest(p,a,b,c)
		local q=d:Dot(d)
		if q<(r-depth)^2 and q>1e-12 then
			depth=r-math.sqrt(q)
			normal=d.Unit
		end
	end)
	return normal,depth
end
function Obstacles.sphereBox(box,pos,radius)
	local localPoint=box.cf:PointToObjectSpace(pos)
	local h=box.size*.5
	local sep=localPoint-V(clamp(localPoint.X,-h.X,h.X),clamp(localPoint.Y,-h.Y,h.Y),clamp(localPoint.Z,-h.Z,h.Z))
	if sep:Dot(sep)>=radius*radius then return end
	if sep:Dot(sep)<1e-11 then
		local x,y,z=localPoint.X,localPoint.Y,localPoint.Z
		local dx,dy,dz=h.X-abs(x),h.Y-abs(y),h.Z-abs(z)
		local function sign(a) return if a<0 then -1 else 1 end
		if dx<=dy and dx<=dz then return box.cf.RightVector*sign(x),dx+radius end
		if dy<=dz then return box.cf.UpVector*sign(y),dy+radius end
		return -box.cf.LookVector*sign(z),dz+radius
	end
	return box.cf:VectorToWorldSpace(sep.Unit),radius-sep.Magnitude
end
local function ballCapsule(center,span,r,pos,radius)
	local delta=pos-center
	local gap=delta-span*clamp(span:Dot(delta)/max(1e-10,span:Dot(span)),-1,1)
	local length=gap.Magnitude
	if length>=r+radius then return end
	return if length>1e-6 then gap.Unit else V(0,1,0),r+radius-length
end
-- CollisionCache also sees triggers, including capsule pickups, pads and
-- the thin non-Ground ramps. These contacts allow a jump without requiring
-- the rigid hull itself to penetrate a support surface.
function Obstacles.rimSensor(q,size)
	-- Checkpoint's collision submesh is a hollow regular 18-gon
	-- extruded about its local Z. The outer and inner radii are 1 and
	-- .95 before the child scale. Reflecting X preserves this shape.
	local half=size.Z*.16573509
	local z=max(0,abs(q.Z)-half)
	if z>=.33 then return false end
	local length=size.X*.519468206
	local r2=q.X*q.X+q.Y*q.Y
	if r2>(length+.33)^2 or r2<(length*.93556736-.33)^2 then return false end
	local a=math.atan2(q.Y,q.X)%(math.pi/9)-math.pi/18
	local r=math.sqrt(r2)
	local u,v=r*math.cos(a),r*abs(math.sin(a))
	local outer=length*.984807753
	local nearest=clamp(u,outer*.95,outer)
	local dx=u-nearest
	local dy=max(0,v-nearest*.176326981)
	if z==0 and dx==0 and dy==0 then
		return math.min(half-abs(q.Z),u-outer*.95,outer-u)<.33
	end
	return dx*dx+dy*dy+z*z<.33^2
end

function Obstacles.sensors(sim,cf,touches,hits,weights)
	local road=sim.road
	local center=cf.Position
	local size=1.51
	local probes
	local function points()
		if not probes then
			probes=table.create(#Hull.weights)
			for i,t in weights or Hull.weights do probes[i]=cf*t.sensor end
		end
		return probes
	end
	local function boxSensors(frame,extents)
		for i,pt in points() do
			if touches[i] then continue end
			local p=frame:PointToObjectSpace(pt)
			local x=max(0,abs(p.X)-extents.X)
			local y=max(0,abs(p.Y)-extents.Y)
			local z=max(0,abs(p.Z)-extents.Z)
			if x*x+y*y+z*z<.33^2 then touches[i]=true end
		end
	end
	local function capsule(mid,half,radius)
		local length=math.max(1e-9,half:Dot(half))
		local r2=(radius+.33)^2
		for i,pt in points() do
			if touches[i] then continue end
			local d=pt-mid
			d-=half*math.clamp(d:Dot(half)/length,-1,1)
			if d:Dot(d)<r2 then touches[i]=true end
		end
	end
	-- The camera and finish triggers listen for the parent collider.
	-- CollisionCache also sees their OnTriggerStay on child spheres,
	-- sometimes a tick before the body itself reaches END_GATE.
	local function trigger(zone)
		local half=zone.size*.5
		if near(zone.cf:PointToObjectSpace(center),half,size) then
			boxSensors(zone.cf,half)
		end
	end
	if road.trigger then trigger(road.trigger) end
	if road.breaker then trigger(road.breaker) end
	if sim.dancer then
		for _,door in sim.dancer.doors do trigger(door) end
	end
	-- CollisionCache.AxKStart(0.1f) disables layer filtering. The two
	-- TutorialSuper trigger boxes overlap exactly. Either can arm the
	-- probes even though neither has a solid contact with the chassis.
	if road.level==0 then
		for _,cue in Lessons.zones do
			local half=cue.size*.5
			if near(cue.box:PointToObjectSpace(center),half,size) then
				boxSensors(cue.box,half)
			end
		end
	end
	for _,o in road.boxes do
		if not bounds(center-o.cf.Position,o.radius,0) then continue end
		local half=o.size*.5
		local at=o.cf:PointToObjectSpace(center)
		if not near(at,half,size) then continue end
		boxSensors(o.cf,half)
		if o.ramp and at.Y>0 then
			local n=o.cf.UpVector
			for _,v in Hull.vertices do
				local arm=cf:VectorToWorldSpace(v)
				local delta=o.cf:VectorToObjectSpace(arm)+at
				local gap=delta.Y-half.Y
				if gap<.02 and gap>-.45 and abs(delta.X)<half.X and abs(delta.Z)<half.Z then
					hits[#hits+1]={point=arm,n=n,gap=gap,ramp=o}
				end
			end
		end
	end
	for i,o in road.items do
		if sim.collected[i] and not (sim.shrinking and sim.shrinking[i]) then continue end
		local offset=center-o.cf.Position
		if offset:Dot(offset)>(o.bound+.6)^2 then continue end
		if o.kind==2 then
			capsule(o.cf.Position,V(),o.size.X*.5)
			for j,v in points() do
				if not touches[j] and Obstacles.rimSensor(o.cf:PointToObjectSpace(v),o.size) then touches[j]=true end
			end
		elseif o.kind==3 then boxSensors(o.cf,o.size*.5)
		else
			local scale=if sim.collected[i] then abs(Reward.factor(sim,i)) else 1
			if scale>0 then capsule(Hull.pickup(sim,i,o),o.half*scale,o.radius*scale) end
		end
	end
	local spin=road.mill and Obstacles.turn(road,sim.sceneTime or sim.time)
	for _,cap in road.capsules do
		local mid,half=Obstacles.segment(cap,spin)
		if bounds(center-mid,cap.bound,size) then capsule(mid,half,cap.radius) end
	end
	for _,g in road.hazards do
		if not near(center-g.center,g.size,size) then continue end
		triangles(g,center,size,function(a,b,c)
			for i,pt in points() do
				if touches[i] then continue end
				local d=pt-Obstacles.closest(pt,a,b,c)
				if d:Dot(d)<.33^2 then touches[i]=true end
			end
		end)
	end
end

function Obstacles.coffin(road,cf,delta,time,respond,support,solids)
	for _,box in road.boxes do
		if box==support or not bounds(cf.Position-box.cf.Position,box.radius,0) then continue end
		local ok,n,d=Hull.box(cf,box.cf,box.size)
		if ok then respond(box.ground,n,d,box.name) end
	end
	for _,g in road.hazards do
		if solids and solids[g] then continue end
		local n,d=Obstacles.sweep(g,cf,delta)
		if n then respond(g.ground,n,d,g.name) end
	end
	local spin=road.mill and Obstacles.turn(road,time)
	for _,cap in road.capsules do
		local mid,half=Obstacles.segment(cap,spin)
		if not bounds(cf.Position-mid,cap.bound,Hull.radius) then continue end
		local distance,n=Hull.segment(cf,mid,half)
		if distance<cap.radius then
			if n.Magnitude<.01 then n=if delta.Magnitude>.01 then -delta.Unit else cf.UpVector end
			respond(true,n,cap.radius-distance,cap.name)
		end
	end
end
function Obstacles.limbs(road,p,time,visit,static)
	-- Use a coarse chest test first. The individual limb spheres are
	-- transformed only when a solid can actually be reached.
	local pos=p.pos
	for _,box in road.boxes do
		if not bounds(pos-box.cf.Position,box.radius,1) then continue end
		visit(box.ground,false,function(x,r) return Obstacles.sphereBox(box,x,r) end)
	end
	for _,g in road.hazards do
		if not near(pos-g.center,g.size,2.4) then continue end
		if static and g.ground and not g.sticky and table.find(static,g) then continue end
		visit(g.ground,g.sticky,function(x,r) return ballTriangle(g,x,r) end)
	end
	local spin=road.mill and Obstacles.turn(road,time)
	for _,cap in road.capsules do
		local mid,half=Obstacles.segment(cap,spin)
		if not bounds(pos-mid,cap.bound,2.4) then continue end
		visit(true,false,function(x,r) return ballCapsule(mid,half,cap.radius,x,r) end)
	end
	local h=road.heart
	if h and bounds(pos-h.pos,h.radius,2.4) then
		visit(false,true,function(x,r) return ballCapsule(h.pos,zero,h.radius,x,r) end)
	end
end
return Obstacles
