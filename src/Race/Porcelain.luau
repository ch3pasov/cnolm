-- ShatterOnCollision -> ShatterTool.Shatter2 in MiniVapeLounge.
-- Unlike the two coffin shells, a vase is hollow, fills the new caps and
-- gives its fragments the velocity of a point on the parent rigid body.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local C=(CFrame or api.CFrame).new
local Fracture=if game then require(script.Parent.Fracture) else require("./Fracture")
local Hull=if game then require(script.Parent.FragmentHull) else require("./FragmentHull")
local Solver=if game then require(script.Parent.Breakup) else require("./Breakup")
local Joint=if game then require(script.Parent.Ragdoll) else require("./Ragdoll")
local O=V()
local gravity=V(0,-9.81,0)
local Rng=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local Clay={}
Clay.__index=Clay
function Clay.mesh(data)
	local vertices,faces={},{}
	for i,q in data.vertices do
		vertices[i]={p=V(q[1],q[2],q[3]),u=0,v=0,n=V(q[4],q[5],q[6])}
	end
	for i,t in data.faces do faces[i]={vertices[t[1]],vertices[t[2]],vertices[t[3]]} end
	return faces,vertices
end
local function original(faces,vertices,origin,scale)
	local points={}
	local low,high
	for i,v in vertices do
		local p=(v.p-origin)*scale
		points[i]=p
		low,high=if low then low:Min(p) else p,if high then high:Max(p) else p
	end
	local shape={points=points,faces=faces,pivot=O,size=high-low}
	local hull=assert(Hull.cook(shape))
	hull.x,hull.y,hull.z=hull.x*.05,hull.y*.05,hull.z*.05
	return {shape,hull}
end
local function body(slot,shape,hull,pose,generation,mass)
	return {slot=slot,shape=shape,body=hull,gen=generation,inv=1/mass,
		pos=pose*shape.pivot,center=pose*hull.center,rotation=pose.Rotation,
		v=O,w=O,vel=O,spin=O,axes={},vertices={},touch={},time=0,asleep=0}
end
function Clay.new(data,seed,worldToRoom)
	local self=setmetatable({pots={},fragments={},cuts=0,random=Rng.new(seed or 1),revision=0,remote={},
		worldToRoom=worldToRoom or C()},Clay)
	local cache={}
	self.pivot=V(unpack(data.pivot))
	local faces,vertices=Clay.mesh(data)
	for name,entry in data.parts do
		local pose,scale=C(unpack(entry[1])),entry[2]
		-- The five vessels have identical topology but different scales.
		scale*=data.scale
		local id=math.round(scale*100000)
		local a=cache[id]
		if not a then a=original(faces,vertices,self.pivot,scale) cache[id]=a end
		local pot=body(name,a[1],a[2],pose,1,1)
		pot.scale=scale
		pot.home=pose:Inverse()
		pot.stationary=true
		self.pots[#self.pots+1]=pot
	end
	table.sort(self.pots,function(a,b)return a.slot<b.slot end)
	return self
end

-- VapeScene glass uses the same FastHull, but the source cube has
-- nonuniform scale. Cut in unscaled mesh space, then cook in metres.
local function windowFaces(data)
	local raw={vertices={},faces=data.pane[2]}
	for i,p in data.pane[1] do raw.vertices[i]={p[1],p[2],p[3]} end
	for _,t in raw.faces do
		local a,b,c=V(unpack(data.pane[1][t[1]])),V(unpack(data.pane[1][t[2]])),V(unpack(data.pane[1][t[3]]))
		local n=(b-a):Cross(c-a).Unit
		for _,j in t do
			local p=raw.vertices[j]
			p[4],p[5],p[6]=n.X,n.Y,n.Z
		end
	end
	return Clay.mesh(raw)
end
-- Rest transforms of the three panes after gravity settles them on
-- the frame. The same sleeping pose occurs in all 24 bar traces
-- (prop, tick 30). Keep the authored pose as the mesh's home matrix.
local settled={
	C(-2.090007,2.99626374,5.55773067,1,-4.60332375e-06,-5.33412224e-07,4.60238531e-06,0.999998474,-0.00174684913,5.41452739e-07,0.00174684902,0.999998474),
	C(0.282999247,2.99620581,5.554976,1,-4.99034846e-07,-6.4224973e-08,4.99035884e-07,1,1.53227626e-05,6.42173231e-08,-1.53227628e-05,1),
	C(-4.464001,2.99620581,5.55497646,1,-5.21175076e-07,-1.93961851e-07,5.21177939e-07,1,1.49387262e-05,1.93954076e-07,-1.49387267e-05,1),
}

function Clay.glass(data,seed)
	local self=setmetatable({pots={},fragments={},cuts=0,random=Rng.new(seed or 1),revision=0,
		worldToRoom=C(),remote={},pivot=O,window=true},Clay)
	local faces,vertices=windowFaces(data)
	for _,d in data.props do
		if not d.count then continue end
		local slot=if d.name=="BreakAbleGlassPane" then 1 elseif d.name=="BreakAbleGlassPane (1)" then 2 else 3
		local pose,scale=C(unpack(d.pose)),V(unpack(d.scale))
		local f=original(faces,vertices,O,scale)
		local hull=f[2]
		hull.x,hull.y,hull.z=hull.x/d.mass,hull.y/d.mass,hull.z/d.mass
		local b=body(slot,f[1],hull,settled[slot],1,d.mass)
		b.resting=true
		Solver.transform(b)
		b.home,b.scale=pose:Inverse(),scale
		b.count,b.minimum,b.last,b.cooldown=d.count,d.speed,2,d.cooldown
		b.stationary=true
		self.pots[slot]=b
	end
	return self
end
local function volume(shape)
	local d=shape.size
	return d.X*d.Y*d.Z
end
-- FragmentHull, contact response and the live display use metres.
-- Keep the original unscaled face data for a second generation cut.
function Clay.pieces(faces,point,planes,origin,scale,localPoints)
	local groups=Fracture.ceramic(faces,point,planes,1,localPoints)
	for _,shape in groups do
		shape.pivot=(shape.pivot-origin)*scale
		shape.size*=scale
		for i,p in shape.points do shape.points[i]=(p-origin)*scale end
		for i,v in shape.vertices do
			shape.vertices[i]={p=(v.p-origin)*scale,n=if localPoints then (v.n/scale).Unit else v.n}
		end
	end
	return groups
end
function Clay:split(pot,point,planes)
	self.cuts+=1
	local cut=planes
	if not cut then
		-- First-generation glass uses a randomized pitch before Shatter2.
		if pot.gen==1 then self.random:discard(1) end
		cut={}
		for i=1,pot.count or 2 do cut[i]=self.worldToRoom:VectorToWorldSpace(self.random:sphere()) end
	end
	local basis=pot.rotation+(pot.pos-pot.rotation:VectorToWorldSpace(pot.shape.pivot))
	local p=self.pivot+basis:PointToObjectSpace(point)/pot.scale
	local localPlanes={}
	local localPoints=if self.window then {} else nil
	for i,n in cut do
		local q=basis:VectorToObjectSpace(n)
		if localPoints then
			local h=n*n:Dot(point)
			localPoints[i]=basis:PointToObjectSpace(h)/pot.scale
			q=(q*pot.scale).Unit
		end
		localPlanes[i]=q
	end
	local shapes=Clay.pieces(pot.shape.faces,p,localPlanes,self.pivot,pot.scale,localPoints)
	local total=0
	local bodies={}
	for i,shape in shapes do
		local hull=Hull.cook(shape)
		if not hull then continue end
		total+=volume(shape)
		bodies[i]=hull
	end
	if total<1e-9 then return false end
	-- CreateNewGameObjects2 clones without a parent. The clone's initial
	-- local transform becomes a world transform. They coincide only in
	-- rooms at the origin. Point velocity must use the new mass centre.
	local clone=if pot.gen==1 then self.worldToRoom*basis else basis
	for i,hull in bodies do
		local shape=shapes[i]
		local mass=volume(shape)/(total*pot.inv)
		-- FragmentHull integrates for the .05 kg coffin pieces.
		local inv=.05/mass
		hull.x,hull.y,hull.z=hull.x*inv,hull.y*inv,hull.z*inv
		local chip=body(pot.slot,shape,hull,clone,pot.gen+1,mass)
		chip.v=pot.v+pot.w:Cross(chip.center-pot.center)
		chip.w,chip.scale,chip.last=pot.w,pot.scale,pot.last
		chip.vel,chip.spin=chip.v,chip.w
		if (chip.center-V(0,0,16)).Magnitude>32 then
			-- Outside all lounge contact and render bounds.
			self.remote[#self.remote+1]=chip
		else self.fragments[#self.fragments+1]=chip end
	end
	pot.broken=true
	-- Split2 clears the parent MeshCollider before cloning. Only the
	-- replacement hulls may contact the player and one another.
	self.revision+=1
	return true
end

local function near(b,actors)
	for _,actor in actors do
		if (b.center-actor.hip).Magnitude<math.max(2.6,b.body.reach+1.6) then return true end
	end
	return false
end
local function prepare(r,b,dt)
	b.previous,b.before=b.pos,b.rotation
	b.v+=gravity*dt
	b.w=Joint.limited(b.w*(1-.05*dt))
	Solver.transform(b)
	r.pieces[#r.pieces+1]=b
end
local function measure(b,other,arm,speed)
	if not b.slot or b.broken or b.gen>=(b.last or 3) or b.split then return end
	if not b.touch[other] and b.time>=(b.cooldown or .5) and speed>=(b.minimum or .5) then
		b.split=b.center+arm
		b.impact=speed
	end
	b.seen[other]=true
end
-- A nearby player alone cannot disturb a sleeping pane. Probe only
-- the moving colliders, then rebuild their contacts in the normal
-- solver order on the step on which the pane wakes.
local function struck(r,pot,actors,fragments)
	local start=#r.hits
	if near(pot,actors) then
		for _,actor in actors do
			for _,c in actor.bodies do Solver.bodyContact(r,pot,c,c.def,c.center) end
		end
	end
	if #r.hits==start then
		for _,chip in fragments do
			if (chip.center-pot.center).Magnitude>pot.body.reach+chip.body.reach+.02 then continue end
			Solver.transform(chip)
			Solver.pair(r,pot,chip)
			if #r.hits>start then break end
		end
	end
	if #r.hits==start then return false end
	for i=#r.hits,start+1,-1 do r.hits[i]=nil end
	return true
end
function Clay:prepare(r,actors,dt,room)
	local list=r.pieces
	table.clear(list)
	for _,pot in self.pots do
		if pot.broken then continue end
		pot.time+=dt
		if pot.resting then
			if not struck(r,pot,actors,self.fragments) then continue end
			pot.resting,pot.stationary=false,false
		elseif pot.stationary and not near(pot,actors) then continue end
		pot.seen={}
		prepare(r,pot,dt)
	end
	for _,b in self.fragments do
		b.time+=dt
		if b.asleep>=.5 and not near(b,actors) then continue end
		b.seen={}
		prepare(r,b,dt)
	end
	local first=#r.hits+1
	for i,b in list do
		for _,actor in actors do
			for _,c in actor.bodies do Solver.bodyContact(r,b,c,c.def,c.center) end
		end
		for j=1,i-1 do Solver.pair(r,list[j],b) end
		room:polygon(r,b)
	end
	for k=first,#r.hits do
		local hit=r.hits[k]
		local a,b=hit.a,hit.b
		local speed=(a.v-b.v).Magnitude
		local row=hit.rows[1]
		measure(a,b,row.arm,speed)
		measure(b,a,row.other,speed)
	end
end
function Clay:finish(r,dt,broken)
	Solver.finish(r,dt)
	for _,b in r.pieces do
		b.touch,b.seen=b.seen,nil
		if b.v:Dot(b.v)+b.w:Dot(b.w)*.07<.006 then b.asleep+=dt else b.asleep=0 end
		if b.gen==1 and b.v.Magnitude>.1 then b.stationary=false end
		if b.split then
			local hit=b.split
			b.split=nil
			if self:split(b,hit) and broken then broken(b.slot,b.gen,hit,b.impact) end
		end
	end
	for i=#self.fragments,1,-1 do
		local b=self.fragments[i]
		if b.broken then table.remove(self.fragments,i) end
	end
end
return Clay
