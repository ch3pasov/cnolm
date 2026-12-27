-- PlayerCamera.Sel, AxKVapeUpdate, ScreenLord and VapeLounge.CamUpdate.
-- Two independent cameras follow a shared list of available characters.
-- A switch waits for the hand to swipe. The eye keeps moving meanwhile.
local api=if game then nil else require("@lune/roblox")
local Rotation=if game then require(script.Parent.Rotation) else require("./Rotation")
local Road=if game then require(script.Parent.Road) else require("./Road")
local Motion=if game then require(script.Parent.HandsetMotion) else require("./HandsetMotion")
local CF=CFrame or api.CFrame
local V=(Vector3 or api.Vector3).new
local C=CF.new
local tan=math.tan(math.rad(25))
local dt=1/60
local Lens={}
Lens.__index=Lens
local function camera(start,index)
	return {index=index,eye=start,previous=start,width=1,viewport=if index==1 then 1 else .001,enabled=index==1,swaps=0,pending={}}
end
function Lens.new(meta,data,bank)
	local initial=C(unpack(data.initial))
	local self=setmetatable({look=C(unpack(meta.look)),hand=data.hand,bank=bank,people={},split=1,before=1,
		ports={camera(initial,1),camera(initial,2)}},Lens)
	for i,a in data.people do
		self.people[i]={frame=C(unpack(a.frame)),height=a.height}
	end
	return self
end
-- Renderer.bounds.size.y for MenuArm.phone projected from its two
-- animated, camera-relative edges. The plane's local thickness is zero.
local function extent(rotation,edges)
	local up=rotation:VectorToObjectSpace(V(0,1,0))
	return math.abs(up:Dot(V(edges[1],edges[2],edges[3])))+math.abs(up:Dot(V(edges[4],edges[5],edges[6])))
end
local function choose(self,q,id,height)
	local info=self.people[id]
	local ref=info.frame
	local distance=(.5*info.height+height)/tan
	local pos=ref.Position+ref.LookVector*distance
	q.target=CF.fromMatrix(pos,-ref.RightVector,ref.UpVector,ref.LookVector)
	q.from=q.current
	q.id=id
	q.left=if q.swaps==0 then 2 else 1
end
function Lens:join(p,k)
	local q=self.ports[p.index]
	if not self.owner then
		self.owner=p.index
		for i,x in self.ports do x.viewport=if i==p.index then 1 else 0 end
		self.split=if p.index==1 then 1 else 0
	end
	q.current=q.eye
	q.join=k
	choose(self,q,p.id,extent(q.eye,self.hand.raiseAxes[1]))
end
function Lens:swipe(p,k)
	local q=self.ports[p.index]
	q.queued=true
	table.insert(q.pending,k+18)
end
local function speed(q)
	return if q.swaps==0 then 2.2 elseif q.queued then 5 else 1.2
end
local function pan(q,left)
	local f=1-math.clamp(left,0,1)^2
	return Rotation.spherical(q.from,q.target,f)
end
local function sway(ref,t)
	return (ref.UpVector*math.sin(t)+ref.RightVector*math.cos(t))*.02
end
-- The renderer bounds still describe the last presented pose. A fast
-- switch can be interrupted by another swipe or by Select before its
-- coroutine wakes. Use that same animation clock for the lens and hand.
local function glassHeight(self,q,p,k)
	local bank=self.bank
	local t=(k-1)*dt
	local clock=if p.chosen then (k-1-p.chosen)*dt else 0
	local anim,seconds=Motion.pose(bank.index.PhoneWorld,p,clock,t)
	local sample=math.round(seconds/dt)+1
	if anim=="Swipe" then
		local edges=self.hand.swipeAxes
		return extent(q.eye,edges[math.min(sample,#edges)])
	end
	local clip=bank:clip(anim)
	local hand=bank.index.Hand
	local glass=clip:frame(math.min(sample,clip.info.count))[hand.glass]
	local corner=hand.screen[1]
	local face=q.eye*glass
	return (math.abs(face.UpVector.Y*corner[2])+math.abs(face.RightVector.Y*corner[1]))*2/hand.scale
end
-- Select resumes after WaitForSeconds but before AxKVapeUpdate reads
-- this frame's horizontal input. At exactly 0.3 s the old pan starts
-- first, then Next queues a new one and accelerates the current pan.
local function resume(self,q,p,k,available)
	while q.pending[1] and k>=q.pending[1] do
		table.remove(q.pending,1)
		q.swaps+=1
		q.queued=false
		-- A confirm may have removed this entry while the swipe
		-- was in progress. Keep the previous framing in that case.
		local id=available[p.choice]
		if id then choose(self,q,id,glassHeight(self,q,p,k)) end
	end
end
local function phone(self,q,p,t)
	q.left-=dt*speed(q)
	q.current=pan(q,q.left)
	local ref=self.people[p.id].frame
	q.eye=q.current+sway(ref,t)
	q.pickTime,q.frame=t,ref
end
-- Options can retire the portrait in the middle of a swipe. Reframe
-- behind the menu so the phone never pans to an empty place at the bar.
function Lens:refocus(p,st)
	local q=self.ports[p.index]
	table.clear(q.pending)
	q.queued=false
	choose(self,q,p.id,glassHeight(self,q,p,st.frames+1))
	q.left=0
	phone(self,q,p,st.time)
	q.previous=q.eye
end
function Lens:layout(st)
	local count=st.joined
	local a,b=st.actors[1],st.actors[2]
	local width=1
	if count==2 then
		local p1=a.mode=="pick"
		local p2=b.mode=="pick"
		if p1 or p2 then width=if p1 then .5 else .501 end
	elseif count==1 and a.mode=="join" then width=.001 end
	self.before=self.split
	self.split+=(width-self.split)*10*dt
	for i,q in self.ports do
		if q.pending[1] and st.actors[i] then resume(self,q,st.actors[i],st.frames,st.bar.available) end
		local target=if i==1 then width elseif count==2 and b.mode=="pick" then .5
			elseif count==2 and a.mode=="pick" then .501 elseif width<.01 then 1 else .001
		q.viewport+=(target-q.viewport)*10*dt
		-- ScreenLord disables tiny panes without assigning their Rect.
		-- The offscreen camera still runs CamUpdate using its previous
		-- full-screen aspect, until its owner joins.
		q.enabled=q.viewport>.003
		if q.enabled then q.width=q.viewport end
	end
end
local function lounge(self,q,st,aspect,t,subjects)
	local ref=self.look
	local maximum,sum=-.48,-.48
	local visible=q.width>.01
	local depth,span=0,5
	if visible then
		for i,p in st.actors do
			if not p.physical or i>q.index and p.chosen==st.frames then continue end
			local at=(subjects and subjects[i]) or p.joint
			maximum=math.max(maximum,at.Z)
			sum+=at.Z
		end
		depth=math.clamp(.5*(maximum+sum),-.48,7)
	end
	local focus=V(ref.X,ref.Y,depth)
	local dist=8
	if visible then
		for i,p in st.actors do
			if not p.physical or i>q.index and p.chosen==st.frames then continue end
			local at=(subjects and subjects[i]) or p.joint
			local bound=V(math.min(at.X,ref.X),math.max(at.Y,ref.Y),at.Z)
			span=math.max(span,2.5*(bound-focus).Magnitude)
		end
		dist=(span+10)/aspect*.5/tan
	end
	local v=ref.Position+ref.LookVector*dist
	local dst=V(v.X,v.Y,depth)+(ref.UpVector*math.sin(t)+ref.RightVector*math.cos(t))*.3
	local rot=Rotation.spherical(q.eye.Rotation,Road.lookAt(dst,focus,ref.UpVector).Rotation,dt*3)
	q.eye=C(q.eye.Position:Lerp(dst,dt))*rot
end
local function flat(v)
	local a=V(v.X,0,v.Z)
	return if a.Magnitude>.00001 then a.Unit else V()
end
function Lens:tick(st,subjects)
	local k,t=st.frames,st.time
	local aspect=st.aspect or 16/9
	for i,q in self.ports do
		local p=st.actors[i]
		q.previous=q.eye
		q.pickTime=nil
		if p and (p.mode=="pick" or (p.chosen and k-p.chosen<49)) then
			phone(self,q,p,t)
		else
			local w=if i==1 then self.split else 1-self.split
			local ratio=if q.enabled then math.max(.002,aspect*w) else (st.monitor or aspect*.9)
			lounge(self,q,st,ratio,t,subjects)
		end
		if p then p.forward,p.right=flat(q.eye.LookVector),flat(q.eye.RightVector) end
	end
end
function Lens:eye(i,alpha)
	local q=self.ports[i]
	-- AxKVapeUpdate and MenuArm are presented on the current Update.
	-- Evaluate that same easing curve between fixed steps. Only tick()
	-- may change a target, consume a pending switch or steer the body.
	if q.pickTime then
		if alpha<=0 then return q.eye end
		local extra=dt*alpha
		return pan(q,q.left-extra*speed(q))+sway(q.frame,q.pickTime+extra)
	end
	return q.previous:Lerp(q.eye,alpha)
end
return Lens
