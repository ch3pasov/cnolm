-- Two samples per pilot, shared by both viewports. The solver, crash
-- steering (p.eye), inputs and pickup queries only use the fixed poses.
local api=if game then nil else require("@lune/roblox")
local V=Vector3 or api.Vector3
local CF=CFrame or api.CFrame
local Boost=if game then require(script.Parent.Boost) else require("./Boost")
local Chase=if game then require(script.Parent.Chase) else require("./Chase")
local Road=if game then require(script.Parent.Road) else require("./Road")
local RenderPose={}
RenderPose.__index=RenderPose

function RenderPose.new()
	return setmetatable({before={},after={}},RenderPose)
end

-- Integrate only the completed input interval. Predicting the next
-- sample from live keys made a reversal between ticks jump backwards.
local function slope(x,y,ground)
	if ground then return V.new(x/(2+y),0,0) end
	return V.new(x,y,0)
end

-- A crash mutates both the joint palette and all piece positions in
-- place. Retain only the poses, never a copy of the cut mesh or solver.
local function snapshot(now,p)
	local r,crash=p.rig,p.crash
	now.rig,now.crash=r,crash
	if r then
		now.age,now.head,now.rotation=r.age,r.head,r.rotation
		now.skin=now.skin or table.create(#r.skin)
		table.move(r.skin,1,#r.skin,1,now.skin)
	end
	if crash then
		now.debrisAge=crash.age
		now.pieces=now.pieces or table.create(#crash.pieces)
		for i,piece in crash.pieces do
			now.pieces[i]=CF.new(piece.pos)*piece.rotation
		end
	end
end

local function broken(self,p,a,b,k)
	if b.rig and b.rig==p.rig and b.rig==a.rig then
		local actor=self.puppet
		if not actor then
			actor={rig={skin=table.create(#p.rig.skin)}}
			self.puppet=actor
		end
		local rig=actor.rig
		actor.pos=a.pos:Lerp(b.pos,k)
		rig.age=a.age+(b.age-a.age)*k
		rig.rotation=a.rotation:Lerp(b.rotation,k)
		rig.head=a.head:Lerp(b.head,k)
		for i=1,#p.rig.skin do rig.skin[i]=a.skin[i]:Lerp(b.skin[i],k) end
		self.actor=actor
	end
	-- The breakup solver keeps its original order. The renderer sorts
	-- by mesh capacity so publish the shared result by part name.
	if b.crash and b.crash==p.crash and b.crash==a.crash then
		self.parts=self.parts or {}
		for i,piece in b.crash.pieces do
			self.parts[piece.name]=a.pieces[i]:Lerp(b.pieces[i],k)
		end
		self.fragments=self.parts
		self.age=a.debrisAge+(b.debrisAge-a.debrisAge)*k
	end
end

function RenderPose:capture(p,camera,time)
	local now,last=self.before,self.after
	self.before,self.after=last,now
	-- Chassis exists on the launch frame, before Flight has taken a
	-- single step. Without this endpoint the first two renders coincide.
	local body
	if p.mode=="ride" then
		body=if p.flight then p.flight.cf elseif p.body then CF.new(p.pos)*p.body.rotation else nil
	end
	self.cut=not last.clock or self.owner~=p or self.life~=p.respawns or self.mode~=p.mode
		or self.inside~=p.inside or time<=last.clock or time-last.clock>.025
		or (p.pos-last.pos).Magnitude>math.max(3.5,p.vel.Magnitude*.04)
	self.owner,self.life,self.mode,self.inside=p,p.respawns,p.mode,p.inside
	now.clock,now.pos,now.body=time,p.pos,body
	now.camera=camera and Chase.expose(camera,p,time)
	if p.rig or p.crash or now.rig or now.crash then snapshot(now,p) end
	if not body then now.aim=nil return end
	local f=p.frame
	now.base=Road.lookAt(p.pos,p.pos+f.f,f.u)
	-- BoostVisual points down the tangent on the first boost tick.
	local desired=if p.boostTime>0 and p.boostTime<=1/60 then V.zero else slope(p.aimX,p.aimY,p.ground)
	now.aim=desired
end

function RenderPose:sample(p,rest)
	local a,b=self.before,self.after
	self.actor,self.fragments,self.age=nil,nil,nil
	if self.owner~=p or self.life~=p.respawns or self.mode~=p.mode or b.pos~=p.pos then
		self.body,self.camera,self.ray=nil,nil,nil
		return
	end
	-- Draw the last completed interval. A long render frame may run
	-- several ticks, so take both endpoints inside the fixed-step loop.
	local k=math.clamp(rest*60,0,1)
	if self.cut or (b.body and not a.body) then
		self.body,self.camera=b.body,b.camera
		self.ray=if b.body then Boost.sight(p) else nil
		return
	end
	self.camera=if a.camera and b.camera then a.camera:Lerp(b.camera,k) else b.camera
	if b.rig or b.crash then broken(self,p,a,b,k) end
	if not b.body then
		self.body,self.ray=nil,nil
		return
	end
	self.body=a.body:Lerp(b.body,k)
	local base=a.base:Lerp(b.base,k)
	local aim=a.aim:Lerp(b.aim,k)
	local direction=base.LookVector+base.RightVector*aim.X+base.UpVector*aim.Y
	self.ray=Road.lookAt(base.Position,base.Position+direction,V.yAxis)
end
return RenderPose
