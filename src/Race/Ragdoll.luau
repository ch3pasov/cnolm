-- The rig has 11 rigid bodies. Velocities are stored at the individual
-- centres of mass. Skin matrices, collision volumes and joint constraints
-- all use the same rest coordinates, expressed relative to the chest pivot.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local C,axisAngle=CF.new,CF.fromAxisAngle
local data=if game then require(script.Parent.BodyData) else require("./BodyData")
local physics=if game then require(script.Parent.SkeletonData) else require("./SkeletonData")
local Breakup=if game then require(script.Parent.Breakup) else require("./Breakup")
local Road=if game then require(script.Parent.Road) else require("./Road")
local Obstacles=if game then require(script.Parent.Obstacles) else require("./Obstacles")
local Contact=if game then require(script.Parent.Contact) else require("./Contact")
local Ragdoll={}
local zero=V()
local gravity=V(0,-9.81,0)
local rest=C(0,0,0,unpack(data.rest))
local socket=V(unpack(physics.offset))
local headBind=C(V(unpack(data.bodies[3].pivot)))*C(0,0,0,unpack(physics.head))
local order={9,11,5,7,10,8,3,4,6,2}
local bones={}
local rad,clamp,min,max=math.rad,math.clamp,math.min,math.max
-- CharacterJoint limits use the tangent of a quarter turn angle.
-- Scale by four so the error has the same slope as radians at rest.
local function limit(degrees)
	return 4*math.tan(rad(degrees)*.25)
end
for i,d in data.bodies do
	local param=physics.parts[i]
	local lo,hi,sw,sw2=unpack(d.limits)
	local mass=param.mass
	local twist=-V(unpack(d.axis)).Unit
	local swing=-V(unpack(d.swing)).Unit
	local center,pivot=V(unpack(d.center)),V(unpack(d.pivot))
	bones[i]={center=center,pivot=pivot,span=V(unpack(d.span)),mass=mass,inv=1/mass,radius=d.radius,
		parent=d.parent,twist=twist,swing=swing,lo=limit(lo),hi=limit(hi),sw=limit(sw),
		minAngle=rad(lo),maxAngle=rad(hi),maxTilt=rad(sw),
		principal=C(0,0,0,unpack(param.basis)),inverse=V(1,1,1)/V(unpack(param.tensor))}
	bones[i].basis=CF.fromMatrix(zero,twist,swing,twist:Cross(swing))
	local box=if param.box then V(unpack(param.box)) else nil
	bones[i].box=box
	bones[i].reach=.02+(if box then box.Magnitude else d.radius+bones[i].span.Magnitude)
	assert(sw2==0,"Unexpected free second swing")
end
local chest=bones[1]
Ragdoll.chest=chest
local function limited(w)
	local speed=w:Dot(w)
	return if speed>49 then w*(7/math.sqrt(speed)) else w
end
local function inverse(body,torque)
	return body.x*torque.X+body.y*torque.Y+body.z*torque.Z
end
local function tensor(body,mat,f)
	local x,y,z=mat.RightVector,mat.UpVector,-mat.LookVector
	body.x=x*(f.X*x.X)+y*(f.Y*y.X)+z*(f.Z*z.X)
	body.y=x*(f.X*x.Y)+y*(f.Y*y.Y)+z*(f.Z*z.Y)
	body.z=x*(f.X*x.Z)+y*(f.Y*y.Z)+z*(f.Z*z.Z)
end

-- Poses for rendering stay connected even on the first frame after a
-- violent impact. Never feed this projection back into the rigid bodies.
local function pose(r)
	local out=r.frames
	local top=r.bodies[1]
	-- The imported weighted skin already bridges the small joint
	-- separations seen in the measured poses. Use the actual transforms
	-- for that mesh, keeping a closed linkage for the fallback model.
	for i,c in r.bodies do
		local bind=bones[i].center
		r.skin[i]=c.rot+(c.center-c.rot:VectorToWorldSpace(bind))
	end
	r.head=r.skin[3]*headBind
	r.rotation=top.rot
	r.root=top.rot*chest.principal
	out[1]=top.rot*C(-chest.pivot)
	for i=2,#bones do
		local b,j=bones[i],r.joints[i]
		local parent=out[b.parent]
		local sw=axisAngle(b.swing,j.tilt)
		local tw=axisAngle(b.twist,j.angle)
		out[i]=parent*C(b.pivot)*(if i==2 then sw*tw else tw*sw)*C(-b.pivot)
	end
end
function Ragdoll.launch(p,cf)
	p.pos=cf*socket
	local rot=cf.Rotation*rest
	local r={spin=zero,skin={},frames={},joints={},rows={},touch={},contacts=0,age=0,bodies={}}
	for i,b in bones do
		local cen=rot:VectorToWorldSpace(b.center-chest.pivot)
		local part={rot=rot,center=cen,v=if i==1 then p.vel else zero,w=zero,inv=b.inv}
		r.bodies[i]=part
		if i>1 then r.joints[i]={angle=0,tilt=0} end
	end
	pose(r)
	return r
end

-- A row describes the velocity of the child relative to its parent
-- along one axis. The two angular Jacobians include the lever arms for
-- a positional constraint. Reuse the rows and the two tensor products.
local function row(r,j,n,goal,linear,side)
	local k=r.n+1
	r.n=k
	local q=r.rows[k]
	if not q then q={} r.rows[k]=q end
	local a,c=j.a,j.c
	local u=if linear then j.ra:Cross(n) else n
	local v=if linear then j.rc:Cross(n) else n
	local ta,tc=inverse(a,u),inverse(c,v)
	q.a,q.c,q.u,q.v,q.ta,q.tc=a,c,u,v,ta,tc
	q.n=if linear then n else nil
	q.eff=1/(u:Dot(ta)+v:Dot(tc)+(if linear then a.inv+c.inv else 0))
	q.goal=goal
	q.side=side
	q.acc=0
end
local margin=.2
local function bounds(r,j,n,angle,lo,hi,rate)
	if angle-lo<margin then row(r,j,n,(lo-angle)*rate,false,1) end
	if hi-angle<margin then row(r,j,n,(hi-angle)*rate,false,-1) end
end
local function relative(j,b)
	local a,c=j.a,j.c
	local m,n=c.rot*b.basis,a.rot*b.basis
	-- The chest joint is attached to the pelvis in reverse.
	local sign=-1
	if j.hip then m,n=n,m sign=1 end
	local d=m:ToObjectSpace(n)
	local left,up,back=d.RightVector,d.UpVector,d.ZVector
	local w=.5*math.sqrt(max(0,1+left.X+up.Y+back.Z))
	local u,v,k
	if w>1e-5 then
		local f=.25/w
		u,v,k=(up.Z-back.Y)*f,(back.X-left.Z)*f,(left.Y-up.X)*f
	else
		local axis,angle=d:ToAxisAngle()
		local q=axis*math.sin(angle*.5)
		u,v,k=q.X,q.Y,q.Z
	end
	-- Project the relative quaternion onto the twist axis. Removing
	-- that twist leaves the swing component with scalar part radius.
	local radius=math.sqrt(w*w+u*u)
	local twist,swing=0,0
	if radius>1e-7 then
		twist=sign*4*u/(w+radius)
		if b.sw>0 then swing=sign*4*(w*v-u*k)/(radius*(1+radius)) end
	end
	-- The connected fallback skin uses radians and never drives physics.
	j.angle=clamp(4*math.atan(twist*.25),b.minAngle,b.maxAngle)
	j.tilt=clamp(4*math.atan(swing*.25),-b.maxTilt,b.maxTilt)
	return twist,swing,m,n.RightVector,sign,w,u,v,k
end
local function setup(r,i,rate,rig)
	local links=rig or bones
	local b,j=links[i],r.joints[i]
	local a,c=r.bodies[b.parent],r.bodies[i]
	j.a,j.c,j.hip=a,c,not rig and i==2
	local twist,swing,m,x,sign,w,u,v,k=relative(j,b)
	local y=m.UpVector
	-- Lock unwanted rotations before correcting the pivot. On a hinge,
	-- the two rows are the y/z derivatives of the relative quaternion.
	if b.sw==0 then
		row(r,j,m:VectorToWorldSpace(V(-k,w,u)),-sign*2*v*rate)
		row(r,j,m:VectorToWorldSpace(V(v,-u,w)),-sign*2*k*rate)
	else
		local axis=x:Cross(y)
		if axis:Dot(axis)>1e-10 then row(r,j,axis,-sign*x:Dot(y)*rate) end
	end
	local pa=a.center+a.rot:VectorToWorldSpace(b.pivot-links[b.parent].center)
	local pc=c.center+c.rot:VectorToWorldSpace(b.pivot-b.center)
	local pivot=if j.hip then pc else pa
	j.ra,j.rc=pivot-a.center,pivot-c.center
	local delta=(pa-pc)*rate
	local dx,dz=m.RightVector,m.ZVector
	row(r,j,dx,delta:Dot(dx),true)
	row(r,j,y,delta:Dot(y),true)
	row(r,j,dz,delta:Dot(dz),true)
	-- Swing is solved before twist. Reversing the impulses alters
	-- the neck's response to a side impact and the whole body's arc.
	if b.sw>0 then bounds(r,j,y,swing,-b.sw,b.sw,rate) end
	bounds(r,j,x,twist,b.lo,b.hi,rate)
end
local function solve(q,position)
	local a,c,n=q.a,q.c,q.n
	local v=c.w:Dot(q.v)-a.w:Dot(q.u)
	if n then v+=(c.v-a.v):Dot(n) end
	local amount=((if position then q.goal else 0)-v)*q.eff
	if q.side then
		amount=if q.side==1 then max(-q.acc,amount) else min(-q.acc,amount)
		q.acc+=amount
	end
	if n then
		a.v-=n*(amount*a.inv)
		c.v+=n*(amount*c.inv)
	end
	a.w-=q.ta*amount
	c.w+=q.tc*amount
end

-- The character in the lounge has the same CharacterJoint solver.
-- Its root is the pelvis and each avatar has different mass properties.
function Ragdoll.prepareLinks(r,links,indices,dt)
	r.n=0
	for _,i in indices do setup(r,i,1/dt,links) end
end
function Ragdoll.linkPass(r,position)
	for i=1,r.n do solve(r.rows[i],position) end
end
Ragdoll.tensor=tensor
Ragdoll.limited=limited
Ragdoll.limit=limit

local function surfaceRow(group,q,n,goal)
	local body=group.b
	local arm=q:Cross(n)
	local turn=inverse(body,arm)
	return {point=q,n=n,lambda=0,spin=turn,arm=arm,inv=1/(body.inv+arm:Dot(turn)),target=goal}
end
local function support(r,p,hits,i,q,n,depth,ground,dt)
	local body=r.bodies[i]
	local patch=hits[#hits]
	if not patch or patch.b~=body or patch.n:Dot(n)<.999 then
		patch={id=i,b=body,n=n,normal={},friction={}}
		hits[#hits+1]=patch
	end
	n=patch.n
	local targets=patch.normal
	targets[#targets+1]=surfaceRow(patch,q,n,depth*.8/dt)
	if ground and depth>=-.02 then
		if r.touch[i]~=r.age+.5 then r.contacts+=1 end
		r.touch[i]=r.age+.5
		p.normal=n
		p.ground=true
	end
end
local function friction(patch)
	local n=patch.n
	local v=patch.b.v
	local x=v-n*v:Dot(n)
	if x:Dot(x)<.1 then
		x=if math.abs(n.X)<.707 then V(0,-n.Z,n.Y) else V(-n.Y,n.X,0)
	end
	x=x.Unit
	local y=n:Cross(x)
	local first,last=Contact.anchors(patch.normal,"point")
	local a,b=first.point,last and last.point
	local out=patch.friction
	out[1],out[2]=surfaceRow(patch,a,x,0),surfaceRow(patch,a,y,0)
	if b then out[3],out[4]=surfaceRow(patch,b,x,0),surfaceRow(patch,b,y,0) end
end
local function contactPass(patch,pass)
	local b=patch.b
	local v,w=b.v,b.w
	local total=0
	for _,q in patch.normal do
		local target=if pass<7 then q.target else min(q.target,0)
		local amount=max(-q.lambda,(target-v:Dot(q.n)-w:Dot(q.arm))*q.inv)
		q.lambda+=amount
		total+=q.lambda
		v+=q.n*(amount*b.inv)
		w+=q.spin*amount
	end
	-- Establish normal impulses before solving the two tangents of each
	-- friction anchor. Both anchors use the load over the entire patch.
	if pass>=4 then
		local cap=total*.6
		for _,q in patch.friction do
			-- The tangent rows are relaxed separately from the normal impulse.
			local amount=clamp(q.lambda-(v:Dot(q.n)+w:Dot(q.arm))*q.inv*0.8,-cap,cap)-q.lambda
			q.lambda+=amount
			v+=q.n*(amount*b.inv)
			w+=q.spin*amount
		end
	end
	b.v,b.w=v,w
end

-- Clip the line of capsule centres to each triangle's edge planes.
-- The projected endpoints also include contacts on interior mesh seams.
local function shorten(lo,hi,d,h)
	if h>1e-7 then return max(lo,-d/h),hi end
	if h< -1e-7 then return lo,min(hi,-d/h) end
	if d<0 then return 1,-1 end
	return lo,hi
end
local function capsule(c,b,p,g,gap,x,y,z,emit)
	local arm,n=c.arm,g.n
	local lo,hi=shorten(-1,1,x,arm:Dot(g.x))
	lo,hi=shorten(lo,hi,y,arm:Dot(g.y))
	lo,hi=shorten(lo,hi,z,arm:Dot(g.z))
	if lo<=hi then
		local dot=arm:Dot(n)
		local h=gap+lo*dot
		local tail=gap+hi*dot
		-- A segment penetrating the strip only contributes edge samples
		-- on the penetrating side. Test the two caps independently.
		local crosses=gap-math.abs(dot)<0 and min(h,tail)<.02
		if h<b.radius+.02 and (lo<=-1 or (h<=0)==crosses) then emit(arm*lo-n*h,n,b.radius-h,if lo>-1 then -2 else lo) end
		if (hi-lo)*arm.Magnitude>.001 then
			h=tail
			if h<b.radius+.02 and (hi>=1 or (h<=0)==crosses) then emit(arm*hi-n*h,n,b.radius-h,if hi<1 then -2 else hi) end
		end
	elseif g.cap or b.span.Magnitude==0 then
		local q=Obstacles.closest(p,g.a,g.b,g.c)-p
		local length=q.Magnitude
		if length>1e-5 and length<b.radius+.02 then emit(q,-q/length,b.radius-length,0,true) end
	end
end
local function box(c,b,p,g,gap,x,y,z,emit)
	local frame=c.rot*b.principal
	local dx,dy,dz=frame.RightVector,frame.UpVector,frame.ZVector
	local n=g.n
	local a,h,k=math.abs(dx:Dot(n)),math.abs(dy:Dot(n)),math.abs(dz:Dot(n))
	local half=b.box
	local u,v,w=dx*half.X,dy*half.Y,dz*half.Z
	if a>h and a>k then u,v=v,u elseif k>h then v,w=w,v end
	local base=if v:Dot(n)>0 then -v else v
	local corners={base-u-w,base+u-w,base+u+w,base-u+w}
	local sep=gap-math.abs(n:Dot(u))-math.abs(n:Dot(v))-math.abs(n:Dot(w))
	if sep>.02 then return end
	local up=-base.Unit
	local low=min(up:Dot(p-g.a),up:Dot(p-g.b),up:Dot(p-g.c))-base.Magnitude
	if low>.02 then return end
	local scale,crop=1,g
	-- Prefer the ground normal on flat joins. At a crest, clip
	-- along the opposing box axis, after ordinary face contacts.
	local deferred=low>sep+.001
	if deferred then
		n,sep=up,low
		scale=n:Dot(g.n)
		local function project(axis) return axis-g.n*(n:Dot(axis)/scale) end
		crop={x=project(g.x),y=project(g.y),z=project(g.z)}
		x,y,z=crop.x:Dot(p-g.a),crop.y:Dot(p-g.b),crop.z:Dot(p-g.c)
	end
	local pts=Contact.clip(corners,crop,x,y,z)
	for _,q in pts do
		local d=(gap+q:Dot(g.n))/scale
		if d<.01+max(0,sep) then
			local rank=table.find(corners,q)
			if not rank then
				local e=q-base
				if deferred then q-=n*d end
				local sx,sz=e:Dot(u)/u:Dot(u),e:Dot(w)/w:Dot(w)
				rank=if sz<-.99999 then 5 elseif sx>.99999 then 6 elseif sz>.99999 then 7 else 8
			end
			emit(q,n,-d,rank,nil,deferred)
		end
	end
end

local function contacts(r,p,road,dt,time)
	r.contacts=0
	local result={}
	local f=p.frame
	-- A hand grazing a pillar may pivot the entire body. Use the box
	-- faces and the full capsule axes on stationary walls and columns.
	local solids=Obstacles.static(road,p.pos,2.4)
	for i,b in bones do
		local body=r.bodies[i]
		local pos=p.pos+body.center
		local candidates,face
		local function emit(q,n,depth,rank,edge,deferred)
			if not candidates then candidates={} end
			candidates[#candidates+1]={point=q,n=n,depth=depth,rank=rank or 0,edge=edge,deferred=deferred,priority=if face then face.priority else 0}
		end
		if f.chunk.shell then
			Contact.near(road,pos,b.reach,function(g,gap,x,y,z)
				face=g
				if b.box then box(body,b,pos,g,gap,x,y,z,emit)
				else capsule(body,b,pos,g,gap,x,y,z,emit) end
			end)
		elseif f.solid then
			local relative=pos-f.p
			local lateral=relative:Dot(f.r)
			if math.abs(lateral)>f.width+b.radius then continue end
			local floor,n,ok=Road.surface(f,lateral,relative:Dot(f.u))
			if ok==false then continue end
			local arm=body.arm*(if body.arm:Dot(n)>0 then -1 else 1)
			local h=(pos+arm-floor):Dot(n)
			if h<b.radius+.02 and h>=-.18 then emit(arm-n*h,n,b.radius-h) end
		end
		if solids then
			for _,h in solids do
				if not h.ground or h.sticky then continue end
				Obstacles.triangles(h,pos,b.reach,function(a,m,c)
					local edge=m-a
					local n=(c-a):Cross(edge)
					if n:Dot(n)<1e-12 then return end
					n=n.Unit
					local d=pos-a
					local gap=d:Dot(n)
					if gap<-.0001 or gap>b.reach then return end
					local g={a=a,b=m,c=c,n=n,x=edge:Cross(n).Unit,y=(c-m):Cross(n).Unit,z=(a-c):Cross(n).Unit,cap=true,priority=0}
					local x,y,z=d:Dot(g.x),(pos-m):Dot(g.y),(pos-c):Dot(g.z)
					if min(x,y,z)<-b.reach then return end
					face=g
					if b.box then box(body,b,pos,g,gap,x,y,z,emit)
					else capsule(body,b,pos,g,gap,x,y,z,emit) end
				end)
			end
		end
		if candidates then
			-- A patch spans both triangles at a seam. Ignore duplicate
			-- edge hits and use a common normal on smoothly joined rings.
			local deepest=candidates[1]
			for _,q in candidates do
				if not q.edge and (deepest.edge or q.depth>deepest.depth) then deepest=q end
			end
			table.sort(candidates,function(u,v)
				if u.deferred~=v.deferred then return v.deferred==true end
				if u.priority~=v.priority then return u.priority<v.priority end
				return u.rank<v.rank
			end)
			for _,q in candidates do
				if q.edge and q~=deepest then continue end
				local n=q.n
				if b.box then
					local cosine=n:Dot(candidates[1].n)
					if cosine>.999 and cosine<.99999 then continue end
				end
				support(r,p,result,i,q.point,n,q.depth,true,dt)
			end
		end
	end

	Obstacles.limbs(road,p,time,function(ground,sticky,probe)
		for i,b in bones do
			local body=r.bodies[i]
			local offset=body.center-body.arm
			local n,d=probe(p.pos+offset,b.radius)
			if body.arm.Magnitude>.001 then
				local other,dx=probe(p.pos+body.center+body.arm,b.radius)
				if other and (not n or dx>d) then n,d,offset=other,dx,body.center+body.arm end
				if body.arm.Magnitude>b.radius then
					other,dx=probe(p.pos+body.center,b.radius)
					if other and (not n or dx>d) then n,d,offset=other,dx,body.center end
				end
			end
			if n then
				if sticky then p.sticky=true return end
				support(r,p,result,i,offset-body.center-n*b.radius,n,d,ground,dt)
			end
		end
	end,solids)
	for _,patch in result do friction(patch) end
	return result
end


function Ragdoll.update(p,road,dt,time)
	local r=p.rig
	if r.release then
		p.vel+=r.impulse
		r=Ragdoll.launch(p,r.release)
		p.rig=r
	end
	local bodies=r.bodies
	-- Transform interpolation in the source exposes the previous pose
	-- together with the most recent velocity, just like the coffin.
	local top=bodies[1]
	if top.advance then
		for _,c in bodies do
			local speed=c.omega.Magnitude
			if speed>1e-7 then c.rot=(axisAngle(c.omega/speed,speed*dt)*c.rot):Orthonormalize() end
			c.center+=c.advance*dt
		end
		local delta=top.center-top.rot:VectorToWorldSpace(chest.center-chest.pivot)
		for _,c in bodies do c.center-=delta end
		if not p.target then p.pos+=delta end
	end
	top.v=p.vel
	for i,c in bodies do
		local b=bones[i]
		c.arm=c.rot:VectorToWorldSpace(b.span)
		tensor(c,c.rot*b.principal,b.inverse)
		c.v+=gravity*dt
		c.w=limited(c.w*(1-.05*dt))
	end
	if r.age==0 then
		-- The launch impulse measured about the chest is dt² on the
		-- original fixed step. Reflection reverses the axial x vector.
		bodies[1].w+=inverse(bodies[1],V(-dt*dt,0,0))
	end
	r.age+=dt
	local hits=if road then contacts(r,p,road,dt,time) else {}
	local crash=if road and p.crash and p.crash.dynamic and not p.target then p.crash else nil
	if crash then Breakup.prepare(crash,road,dt,p,bones) end
	r.n=0
	for _,i in order do setup(r,i,1/dt) end
	-- Advance using the six position iterations, then remove bias from
	-- the velocities carried into the next fixed step.
	for pass=1,7 do
		local position=pass<7
		for k=1,r.n do solve(r.rows[k],position) end
		for _,q in hits do contactPass(q,pass) end
		if crash then Breakup.pass(crash,pass) end
		if pass==6 then
			for _,c in bodies do c.advance,c.omega=c.v,c.w end
		end
	end
	if crash then Breakup.finish(crash,dt) end
	if not p.target then p.vel=top.v end
	r.spin=top.w
	pose(r)
	return hits
end
return Ragdoll
