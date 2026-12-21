-- Each stool has a box around its base and a capsule through the seat.
-- A character can push it sideways or topple it with a dive. Both
-- contacts act on the same centre of mass, including opposing impulses.
local api=if game then nil else require("@lune/roblox")
local Joint=if game then require(script.Parent.Ragdoll) else require("./Ragdoll")
local Contact=if game then require(script.Parent.LoungeContact) else require("./LoungeContact")
local CF=CFrame or api.CFrame
local V=(Vector3 or api.Vector3).new
local C=CF.new
local O,Y=V(),V(0,1,0)
local Piece={}
Piece.__index=Piece
local function decode(a)
	return V(a[1],a[2],a[3])
end
local function new(d)
	local cf=C(unpack(d.pose))
	local q=d.rotation
	local basis=C(0,0,0,-q[1],-q[2],q[3],q[4])
	local com=decode(d.com)
	local b={center=cf*com,rot=cf.Rotation,v=O,w=O,inv=1/d.mass,principal=basis,inverse=V(1,1,1)/decode(d.inertia)}
	local self=setmetatable({name=d.name,source=cf,frame=cf,last=cf,bodies={b},shapes={},com=com,
		id=tonumber(d.name:match("%((%d+)%)")),root=b,idle=0},Piece)
	for _,s in d.shapes do
		local part=C(unpack(s.pose))
		local e=decode(s.extent)
		local def={}
		if s.kind=="BoxCollider" then
			def.box=e*.5
			def.reach=def.box.Magnitude+.02
			def.boxRotation=part.Rotation
			def.span=O
		else
			def.radius=e.Y
			def.span=part.UpVector*(e.Z*.5-e.Y)
			def.reach=.5*e.Z+.02
		end
		local shape={def=def,rigid=b,inv=b.inv,localOffset=part*decode(s.center)-com}
		self.shapes[#self.shapes+1]=shape
	end
	return self
end
function Piece:prepare(room,world)
	local b=self.root
	self.last=self.frame
	Joint.tensor(b,b.rot*b.principal,b.inverse)
	b.v-=Y*(9.81/60)
	b.w=Joint.limited(b.w*(1-.05/60))
	for _,c in self.shapes do
		c.offset=b.rot:VectorToWorldSpace(c.localOffset)
		c.rot,c.center,c.arm=b.rot,b.center+c.offset,b.rot:VectorToWorldSpace(c.def.span)
		Contact.ground(world,c,room)
	end
end
function Piece:pass() end
function Piece:predict()
	local b=self.root
	b.advance,b.turn=b.v,b.w
end
function Piece:finish(dt)
	local b=self.root
	b.center+=b.advance*dt
	local mag=b.turn.Magnitude
	if mag>1e-6 then b.rot=(CF.fromAxisAngle(b.turn/mag,mag*dt)*b.rot):Orthonormalize() end
	self.frame=b.rot+(b.center-b.rot:VectorToWorldSpace(self.com))
	if b.v:Dot(b.v)+b.w:Dot(b.w)*.13<.005 then self.idle+=1 else self.idle=0 end
	if self.idle>=30 then b.v,b.w=O,O end
end
function Piece:pose(alpha)
	return self.last:Lerp(self.frame,alpha)*self.source:Inverse()
end
function Piece.build(data)
	local list={}
	for _,prop in data.props do
		if prop.name:sub(1,14)=="LevelGeo/stool" then
			local p=new(prop)
			list[#list+1]=p
		end
	end
	return list
end
local function wake(p,list,actors)
	if p.idle<30 then return true end
	for _,other in actors do
		if (other.hip-p.root.center).Magnitude<2.1 then return true end
	end
	for _,other in list do
		if other.idle<30 and (other.root.center-p.root.center).Magnitude<1.6 then return true end
	end
	return false
end
function Piece.step(list,room,world,actors,active,guests)
	for i,p in list do
		p.awake=p.root.center.Y> -30 and wake(p,list,actors)
		if not p.awake then continue end
		p:prepare(room,world)
		active[#active+1]=p
		for _,c in p.shapes do
			for _,a in actors do
				for _,b in a.bodies do Contact.pair(world,c,b) end
			end
			for _,b in guests do Contact.pair(world,c,b) end
			for j=1,i-1 do
				if list[j].awake then
					for _,b in list[j].shapes do Contact.pair(world,c,b) end
				end
			end
		end
	end
end
return Piece
