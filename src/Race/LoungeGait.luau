-- Two active Mecanim states and interruptible destination transitions.
-- Evaluate local joint rotations before composing the skeleton. Each
-- endpoint is a full original loop at the same 60 Hz as the controller.
local api=if game then nil else require("@lune/roblox")
local Rotation=if game then require(script.Parent.Rotation) else require("./Rotation")
local C=(CFrame or api.CFrame).new
local V=(Vector3 or api.Vector3).new
local Gait={}
Gait.__index=Gait
local function read(bank,s)
	local clip=bank:clip(s.clip)
	return {clip=clip,before=s.before and bank:clip(s.before),length=clip.info.count-1,duration=s.duration*60,threshold=s.threshold}
end

function Gait.new(bank,id)
	local info=bank.index["Rest"..id].gait
	local self=setmetatable({idle=read(bank,info.idle),walk=read(bank,info.walk),order={},
		localPose={},frozen={},bones={},previous={},skin={},stretch=info.stretch,toes={},legs={}},Gait)
	for j,r in info.order do self.order[j]={r[1],r[2],C(unpack(r[3]))} end
	local nextBone={}
	for j,v in info.legs do
		local leg=table.clone(v)
		leg.offset=V(v[4],v[5],v[6])
		self.legs[j]=leg
		nextBone[leg[3]]=true
	end
	for _,joint in self.order do
		if nextBone[joint[2]] then
			nextBone[joint[1]]=true
			self.toes[#self.toes+1]=joint
		end
	end
	return self
end
local function key(s,k,raw)
	local clip=if raw and s.before then s.before else s.clip
	return clip:frame(1+k%s.length)
end
function Gait:reset(age)
	self.current,self.time,self.destination,self.hold=self.idle,(age or 1)-1,nil,false
	self:step(0)
	for i,f in self.skin do self.previous[i]=f end
end
-- Work with soles so a change of pitch never rotates the point on the
-- floor about the ankle. Preserve the bend plane from the uncorrected
-- pose. The quadratic stretch starts at 1 - avatar.legStretch.
local function steer(bone,old,new,pos)
	local a,b=old.Unit,new.Unit
	local v=a:Cross(b)
	local w=1+math.clamp(a:Dot(b),-1,1)
	if w<1e-7 then return bone.Rotation+pos end
	local f=1/math.sqrt(w*w+v:Dot(v))
	return C(0,0,0,v.X*f,v.Y*f,v.Z*f,w*f)*bone.Rotation+pos
end
local function place(self,leg,goal)
	local hip,knee,foot=leg[1],leg[2],leg[3]
	local bones=self.bones
	local p,q,r=bones[hip],bones[knee],bones[foot]
	local start=p.Position
	local ankle=goal.Position-goal:VectorToWorldSpace(leg.offset)
	local axis=ankle-start
	local dist=axis.Magnitude
	if dist<1e-6 then return end
	axis/=dist
	local u,v=leg[7],leg[8]
	local t=self.stretch
	local extension=math.clamp(dist/(u+v)-(1-t),0,2*t)
	local scale=if t>0 then 1+extension*extension/(4*t) else 1
	u*=scale
	v*=scale
	local reach=math.min(dist,u+v)
	local along=(reach*reach+u*u-v*v)/(2*reach)
	local span=math.sqrt(math.max(0,u*u-along*along))
	local upper,lower=q.Position-start,r.Position-q.Position
	local pole=axis:Cross(upper:Cross(lower))
	if pole.Magnitude<1e-6 then pole=axis:Cross(p.RightVector) end
	if pole.Magnitude<1e-6 then return end
	local bend=start+axis*along+pole.Unit*span
	ankle=start+axis*reach
	bones[hip]=steer(p,upper,bend-start,start)
	bones[knee]=steer(q,lower,ankle-bend,bend)
	bones[foot]=goal.Rotation+ankle
end
local function feet(self,a,b,k,apply)
	local n=#self.order
	for j,leg in self.legs do
		local index=n+j
		local from=a[index]
		local goal=if b then Rotation.linear(from,b[index],k) else from
		self.localPose[index]=goal
		if apply then place(self,leg,goal) end
	end
	if not apply then return end
	for _,joint in self.toes do
		self.bones[joint[1]]=self.bones[joint[2]]*self.localPose[joint[1]]
	end
end
function Gait:step(speed)
	local wasWalking=self.current==self.walk
	local state=self.destination or self.current
	local nextState
	if state==self.walk then
		if speed<state.threshold then nextState=self.idle end
	elseif speed>state.threshold then nextState=self.walk end
	self.time+=1
	if nextState then
		-- InterruptionSource.Destination keeps the last evaluated
		-- blended pose, while the new clip starts at phase zero.
		self.hold=self.destination~=nil
		if self.hold then table.move(self.localPose,1,#self.order+2,1,self.frozen) end
		self.destination,self.elapsed,self.duration=nextState,0,state.duration
	elseif self.destination then
		self.elapsed+=1
		if self.elapsed>=self.duration then
			self.current,self.time=self.destination,self.elapsed
			self.destination,self.hold=nil,false
		end
	end
	local a=if self.hold then self.frozen else key(self.current,self.time,self.destination)
	local b=self.destination and key(self.destination,self.elapsed,true)
	local k=if b then self.elapsed/self.duration else 0
	local pose,bones=self.localPose,self.bones
	for _,joint in self.order do
		local i,parent=joint[1],joint[2]
		local x=if b then Rotation.linear(a[i],b[i],k) else a[i]
		pose[i]=x
		bones[i]=if parent==0 then x else bones[parent]*x
	end
	if b or wasWalking and self.current==self.idle then feet(self,a,b,k,wasWalking or self.destination==self.walk) end
	self.hip=bones[self.order[1][1]].Position
	local skin=self.previous
	self.previous=self.skin
	self.skin=skin
	for _,joint in self.order do
		local i=joint[1]
		skin[i]=bones[i]*joint[3]
	end
end

function Gait:draw(rig,alpha,at)
	local dst=rig.poses
	for i,f in self.skin do dst[i]=self.previous[i]:Lerp(f,alpha) end
	rig:apply(dst,at)
end
return Gait
