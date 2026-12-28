-- Game.Start puts the lounge and the course in the same scene. Keep
-- walking in lounge coordinates. Move the avatar, the board trigger and
-- the cameras into road coordinates through a single spawn transform.
local api=if game then nil else require("@lune/roblox")
local Roster=if game then require(script.Parent.Roster) else require("./Roster")
local Recovery=if game then require(script.Parent.RecoveryPose) else require("./RecoveryPose")
local V=(Vector3 or api.Vector3).new
local Camera=if game then require(script.Parent.StoryCamera) else require("./StoryCamera")
local Boarding=if game then require(script.Parent.Boarding) else require("./Boarding")
local Dynamics=if game then require(script.Parent.LoungeDynamics) else require("./LoungeDynamics")
local Station={}
Station.__index=Station
local dt=1/60
local function flat(v)
	local h=V(v.X,0,v.Z)
	return if h.Magnitude>.001 then h.Unit else V()
end
-- Player.GetPosition reads topJoint. It is independent of the object
-- origin until GetUp finishes. Use the same animation and bind pose as
-- the actual displayed mesh on both the fixed and render clocks.
local function followBone(clip,s,i,bind)
	local a,k=clip:pair(s,true)
	return clip:frame(a)[i]:Lerp(clip:frame(a+1)[i],k)*bind
end
local function joint(actor,lens,t)
	if actor.physical and actor.physical.active then return actor.physical.hip end
	local bank=lens.bank
	local id=Roster.motion(actor.id,lens.meta)
	if bank then
		local mode=actor.mode
		if mode=="fall" then
			if t<1 then return lens.phone.Position+V(0,1.23,0) end
			return bank:clip("Fall"..id):marker(t-1)
		end
		if mode=="board" then
			local src=actor.startJoint or actor.from+V(0,1.22,0)
			return src:Lerp(actor.destination,math.clamp(actor.clock/.5,0,1)^3)
		end
		if mode=="walk" and actor.gait then
			return actor.pos+actor.rot:VectorToWorldSpace(actor.gait.hip)
		end
		local i,bind=lens.bone,lens.bind
		local hip=followBone(bank:clip("Idle"..id),t+id*.171,i,bind)
		if mode=="walk" then
			if actor.weight>.001 then
				local stride=followBone(bank:clip("Walk"..id),actor.walk,i,bind)
				hip=hip:Lerp(stride,math.min(1,actor.weight))
			end
			return actor.pos+actor.rot:VectorToWorldSpace(hip)
		elseif mode=="stand" and actor.getFrom=="fall" then
			local sec,mix=Recovery.light(actor.clock)
			local sample=bank:clip("Stand"..id):marker(sec)
			return sample:Lerp(actor.pos+actor.rot:VectorToWorldSpace(hip),mix)
		end
	end
	if actor.mode=="fall" then return lens.rest[actor.id] end
	local at=actor.pos+V(0,1.2,0)
	if actor.mode=="stand" and actor.getFrom=="fall" then
		local ease=1-(1-math.clamp(actor.clock/.75,0,1))^2
		return lens.rest[actor.id]:Lerp(at,ease)
	elseif actor.mode=="board" then
		return (actor.from+V(0,1.22,0)):Lerp(actor.destination,math.clamp(actor.clock/.5,0,1)^3)
	elseif actor.mode=="dive" then
		return at-V(0,.94*math.min(1,actor.clock/.82),0)
	end
	return at
end
local function controls(actor,cf)
	actor.forward,actor.right=flat(cf.LookVector),flat(cf.RightVector)
end
function Station.new(st,sim,charge,random,bank)
	local self=setmetatable({state=st,sim=sim,charge=charge,origin=Boarding.door(sim.road,st.meta),
		lenses={},split=1,before=1,visibility={}},Station)
	st.shared,st.lightRandom=true,random
	if bank and bank.bodySetup and bank.index.BodySetup and (st.online or (not bank.basic and not bank.light)) then
		local seed=sim.road.edgeSeed or (if random then math.floor(random()*2147483) else 204)
		st.physics=Dynamics.new(st,bank,seed)
	end
	for i,p in sim.players do
		local actor=st.actors[i]
		local lens=Camera.new(st.meta,true)
		lens.meta=st.meta
		if bank then
			local anchor=bank.index["Hero"..Roster.motion(actor.id,st.meta).."Lite"].joints.Hips
			lens.bank,lens.bone,lens.bind=bank,anchor[1],V(anchor[2],anchor[3],anchor[4])
		end
		lens.previous,lens.framed=lens.wide,lens.wide
		self.lenses[i]=lens
		controls(actor,lens.wide)
		p.mode,p.parked,p.flash,p.signalAt="station",true,0,-100
		p.body,p.sensors,p.flight=nil,nil,nil
		actor.joint=joint(actor,lens,0)
		p.pos=self.origin*actor.joint
		p.vel,p.speed=V(),0
		p.charge=charge and charge[i] or 0
	end
	sim:scene(0)
	return self
end
function Station:eye(i,alpha)
	local lens=self.lenses[i]
	return self.origin*lens.previous:Lerp(lens.framed,alpha)
end
function Station:tick(inputs,aspect,touch)
	local st,sim=self.state,self.sim
	self.before=self.split
	for i,p in sim.players do
		local actor=st.actors[i]
		local lens=self.lenses[i]
		if actor.boarded and not self.visibility[i] then
			self.visibility[i]=true
			if not self.started then
				self.started=st.frames
				sim.time=-(Boarding.exit+1)*dt
			end
			Boarding.mount(sim,p,st.meta,actor.door,p.charge)
			p.fromStation=self.origin*lens.framed
		elseif p.launch then Boarding.step(sim,p)
		elseif p.mode=="station" then
			actor.joint=joint(actor,lens,st.time)
			p.pos=self.origin*actor.joint
		end
	end
	-- ScreenLord interpolates the two camera rectangles after the first
	-- pilot boards. The other pilot can still get up, walk and choose.
	if st.count==2 and self.started then
		self.split+=(.5-self.split)*(10*dt)
		if self.split-.5<.0005 then self.split=.5 end
	end
	for i,lens in self.lenses do
		if self.visibility[i] then continue end
		local width=if not self.started then 1 elseif i==1 then self.split else 1-self.split
		lens.previous=lens.framed
		lens:updateWide(st,st.time,dt,aspect*math.max(.5,width),touch)
		controls(st.actors[i],lens.framed)
	end
	if self.started then
		sim:tick(inputs)
		if sim.phase~="race" then st.done="Race" end
		return true
	end
	sim:scene(st.time)
	return false
end
return Station
