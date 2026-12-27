-- One articulated character. Bones are expressed in the original
-- station metres. rot maps the neutral mesh pose to the moving body.
local api=if game then nil else require("@lune/roblox")
local Joint=if game then require(script.Parent.Ragdoll) else require("./Ragdoll")
local CF=CFrame or api.CFrame
local V=(Vector3 or api.Vector3).new
local C=CF.new
local O=V()
local Y=V(0,1,0)
local gravity=V(0,-9.81,0)
local Body={}
Body.__index=Body
local function rotation(row) return C(0,0,0,unpack(row)) end
local function vector(row) return V(row[1],row[2],row[3]) end
-- Each limb's local forward is different in the unposed Mixamo rig.
-- Use the per-link principal frame, not the model's transform.
local function part(d)
	local R=rotation(d.basis)
	local span=R.UpVector*(d.length or 0)
	local box=if d.box then vector(d.box) else nil
	local b={name=d.name,skin=d.skin,inv=20,center=vector(d.center),pivot=vector(d.pivot),parent=d.parent,
		box=box,boxRotation=R,span=span,radius=d.radius,principal=R*rotation(d.spin),
		inverse=V(1,1,1)/vector(d.tensor),reach=.02+(if box then box.Magnitude else d.radius+span.Magnitude)}
	if d.parent then
		local twist=vector(d.twist).Unit
		local swing=vector(d.swing).Unit
		local lo,hi,sw=unpack(d.limits)
		b.lo,b.hi,b.sw=Joint.limit(lo),Joint.limit(hi),Joint.limit(sw)
		b.minAngle,b.maxAngle,b.maxTilt=math.rad(lo),math.rad(hi),math.rad(sw)
		b.basis=CF.fromMatrix(O,twist,swing,twist:Cross(swing))
	end
	return b
end

-- Joint order after enabling the three bar rigs. Recovered from the
-- motion of each pair of successive poses in the Windows traces. Rows
-- within a batch touch disjoint bodies. The station enables its own rig.
local loungeOrder={
	{6,3,5,8,11, 4,7, 2,9, 10},
	{3,4,7,11, 2,5,8,9, 6, 10},
	{11,4,9,8,3, 7,5,2, 6, 10},
}
function Body.new(data,level,stream,fall,barHero)
	local release=data.release[level+1]
	local parts,bodies,joints={},{},{}
	for i,d in data.parts do
		parts[i]=part(d)
		bodies[i]={center=O,rot=C(),v=O,w=O,inv=20,def=parts[i],index=i,bar=barHero~=nil}
		if d.parent then joints[i]={} end
	end
	local self=setmetatable({parts=parts,bodies=bodies,joints=joints,rows={},skin=data.skin,
		release=release,heading=rotation(release.heading),clip=stream,neutral=fall,
		-- Default station order. Spine1 precedes the arms, then the two legs.
		order=loungeOrder[barHero] or {6,11,10,9,8,7,5,4,3,2},frames={},previous={},scratch={}},Body)
	if fall then
		self.inverse={}
		for i,b in parts do self.inverse[i]=fall[b.skin]:Inverse() end
	end
	return self
end

function Body:remember()
	for i,frame in self.frames do self.previous[i]=frame end
end

function Body:sync(reset)
	for i,c in self.bodies do
		local b=c.def
		local frame=c.rot+(c.center-c.rot:VectorToWorldSpace(b.center))
		self.frames[i]=frame
		if reset then self.previous[i]=frame end
	end
	self.hip=self.frames[1].Position
end

-- The entire 128xplane interaction occurs between 1.0s and 1.5s.
-- This short, non-interactive clip ends in free flight, with velocities
-- and angular velocities from the same fixed step. No landing track.
function Body:portal(tick)
	self:remember()
	local t=(tick-60)/60
	local release=self.release
	local contact=release.touch[tick-59]
	local at=self.clip:marker(t)
	local frames=if tick<90 then self.clip:sample(t,false,self.scratch) else nil
	local localSpace=if not frames then C(unpack(release.room)):Inverse() else nil
	for i,c in self.bodies do
		if bit32.btest(contact,bit32.lshift(1,i-1)) then c.recent=tick end
		if frames then
			local pose=frames[i]
			c.center=at+pose*c.def.center
			c.rot=pose.Rotation
		else
			-- Pass through the same raw joint pose and mass-space velocity
			-- as the solver. The skin clip is lossy by a few micrometres.
			local x=release.state[i]
			local frame=localSpace*C(x[1],x[2],-x[3],-x[4],-x[5],x[6],x[7])
			c.rot=frame.Rotation*c.def.boxRotation:Inverse()
			c.center=frame.Position+c.rot:VectorToWorldSpace(c.def.center-c.def.pivot)
			c.v=localSpace:VectorToWorldSpace(V(x[8],x[9],-x[10]))
			c.w=localSpace:VectorToWorldSpace(V(-x[11],-x[12],x[13]))
		end
	end
	self:sync(tick==60)
end

-- Walk -> dive keeps the actor's actual heading and animation phase.
function Body:detach(at,poses,velocity)
	for i,c in self.bodies do
		local f=at*poses[c.def.skin]*self.inverse[i]
		c.center=f*c.def.center
		c.rot=f.Rotation
		c.v,c.w=velocity,O
	end
	self:setKinematic(false)
	self:sync(true)
end
function Body:setKinematic(flag)
	local c=self.bodies[1]
	c.inv=if flag then 0 else c.def.inv
	if flag then c.x,c.y,c.z,c.v,c.w=O,O,O,O,O end
end
function Body:impulse(velocity)
	for _,c in self.bodies do if c.inv>0 then c.v+=velocity end end
end
function Body:forces(input,dt)
	local c=self.bodies[1]
	local localForce=V(input.x*.9,0,-input.y*1.5)*2.5
	c.v+=(c.rot*c.def.boxRotation):VectorToWorldSpace(localForce)*(dt*c.inv)
end
function Body:prepare(dt)
	for _,c in self.bodies do
		local b=c.def
		c.arm=c.rot:VectorToWorldSpace(b.span)
		if c.inv~=0 then
			Joint.tensor(c,c.rot*b.principal,b.inverse)
			c.v+=gravity*dt
			c.w=Joint.limited(c.w*(1-.05*dt))
		end
	end
	Joint.prepareLinks(self,self.parts,self.order,dt)
end
function Body:pass(pass)
	Joint.linkPass(self,pass<7)
end
function Body:predict()
	for _,c in self.bodies do c.advance,c.spin=c.v,c.w end
end
function Body:finish(dt)
	for _,c in self.bodies do
		if c.inv==0 then continue end
		local speed=c.spin.Magnitude
		if speed>1e-7 then c.rot=(CF.fromAxisAngle(c.spin/speed,speed*dt)*c.rot):Orthonormalize() end
		c.center+=c.advance*dt
	end
	self:sync()
end

function Body:pose(rig,alpha)
	local links=self.scratch
	for i,f in self.frames do links[i]=self.previous[i]:Lerp(f,alpha) end
	local at=C(links[1].Position)
	local back=at:Inverse()
	for i,f in links do links[i]=back*f end
	for i,j in self.skin do rig.poses[i]=links[j]*self.neutral[i] end
	if self.recovery and self.player.mode=="stand" then self.recovery:draw(self,rig,at,alpha) end
	rig:apply(rig.poses,at)
end
return Body
