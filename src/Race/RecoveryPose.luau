-- Compose a get-up around the live pelvis. The recorded station motions
-- start two ticks before GetUp and include the source Animator restarting
-- after it. Only use the part between those events. Never write rendered
-- joints back into physics, the camera or a subsequent dive.
local api=if game then nil else require("@lune/roblox")
local C=(CFrame or api.CFrame).new
local I=C()
local Recovery={}
Recovery.__index=Recovery
local function smooth(t)
	t=math.clamp(t,0,1)
	return t*t*(3-2*t)
end
-- The capture begins at frame 210. GetUp starts at frame 212, and
-- the last reliable source pose precedes the Animator being restarted.
local function sampleTime(tick)
	return math.min(44,tick+2)/60
end
function Recovery.light(clock)
	local tick=math.max(0,clock*60)
	-- The lightweight clock returns control on step 45. Complete the
	-- blend by the last interpolated frame before the mode changes.
	-- The light simulation enters stand at frame 210 (the first
	-- recorded pose), two ticks before the full-body GetUp call.
	return math.min(44,tick)/60,smooth((tick-30)/13)
end
function Recovery.new(bank,id)
	local info=bank.index["Rest"..id].gait
	local self=setmetatable({order={},a={},b={},world={},sample={},bank=bank,id=id},Recovery)
	for n,j in info.order do
		local bind=C(unpack(j[3]))
		self.order[n]={j[1],j[2],bind,bind:Inverse()}
	end
	return self
end
-- Interpolating world skin matrices sends the hands straight through
-- the body on opposed poses. Blend joint-local frames in parent order,
-- then reapply the inverse bind. The first input can also be the output.
function Recovery:blend(out,a,spaceA,b,spaceB,k)
	local wa,wb,world=self.a,self.b,self.world
	wa[0],wb[0],world[0]=C(),C(),C()
	for _,node in self.order do
		local i,parent,bind,inverse=node[1],node[2],node[3],node[4]
		wa[i]=spaceA*a[i]*inverse
		wb[i]=spaceB*b[i]*inverse
		local from=wa[parent]:ToObjectSpace(wa[i])
		local to=wb[parent]:ToObjectSpace(wb[i])
		world[i]=world[parent]*from:Lerp(to,k)
		out[i]=world[i]*bind
	end
end
function Recovery:start(body,actor,station)
	self.correction=nil
	if not (station and actor.getFrom=="fall") then return end
	self.clip=self.bank:clip("Stand"..self.id)
	local heading=C(unpack(self.bank.index.catalog.land[self.id])).Rotation
	self.align=actor.rot*heading:Inverse()
	local origin=C(body.upFrom):Inverse()
	local ref=self.clip:sample(sampleTime(0),false,self.sample)
	local wa,wb=self.a,self.b
	wa[0],wb[0]=I,I
	-- Freeze one relative rotation per joint. Choosing a fresh shortest
	-- arc against a moving target can flip from +180 to -180 degrees
	-- halfway through the rise, especially after a sideways landing.
	self.correction={}
	for _,node in self.order do
		local i,parent,inverse=node[1],node[2],node[4]
		wa[i]=origin*body.frames[body.skin[i]]*body.neutral[i]*inverse
		wb[i]=self.align*ref[i]*inverse
		local from=wa[parent]:ToObjectSpace(wa[i])
		local to=wb[parent]:ToObjectSpace(wb[i])
		self.correction[i]=to:ToObjectSpace(from)
	end
end
local span=18
function Recovery:draw(body,rig,at,alpha)
	local p=body.player
	local tick=math.max(0,p.clock*60-1+alpha)
	local poses=rig.poses
	if tick==0 then return end
	if self.correction then
		local ref=self.clip:sample(sampleTime(tick),false,self.sample)
		if tick<span then
			local k=smooth(tick/span)
			local wb,world=self.b,self.world
			wb[0],world[0]=I,I
			for _,node in self.order do
				local i,parent,bind,inverse=node[1],node[2],node[3],node[4]
				wb[i]=self.align*ref[i]*inverse
				local target=wb[parent]:ToObjectSpace(wb[i])
				world[i]=world[parent]*target*self.correction[i]:Lerp(I,k)
				poses[i]=world[i]*bind
			end
		else
			for i,f in ref do poses[i]=self.align*f end
		end
	end
	-- At launch the physical limbs still respond to gravity. Ease them
	-- (or the end of the station take) into the actual next walking pose.
	if tick>30 then
		local target=C(body.upFrom-at.Position)*p.rot
		self:blend(poses,poses,C(),p.gait.skin,target,smooth((tick-30)/15))
	end
end
return Recovery
