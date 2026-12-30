-- Chase camera from the first course. All coordinates below are Roblox space.
local Road=if game then require(script.Parent.Road) else require("./Road")
local Rotation=if game then require(script.Parent.Rotation) else require("./Rotation")
local Contact=if game then require(script.Parent.Contact) else require("./Contact")
local math3=if game then nil else require("@lune/roblox")
local V=(Vector3 or math3.Vector3).new
local CF=CFrame or math3.CFrame
local up=V(0,1,0)
local Rng=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local Chase={fov=50}
Chase.__index=Chase

local function slerp(a,b,k)
	local u,v=a.Unit,b.Unit
	local length=a.Magnitude+(b.Magnitude-a.Magnitude)*k
	local angle=math.acos(math.clamp(u:Dot(v),-1,1))
	if angle<.001 then return u:Lerp(v,k).Unit*length end
	return (u*math.sin((1-k)*angle)+v*math.sin(k*angle))*(length/math.sin(angle))
end

-- PlayerCamera reads Curvy's authored orientation vector. It can be tilted
-- relative to the tangent, unlike the orthogonal basis used to extrude the mesh.
local function orientation(chunk,t)
	local cp=chunk.cp
	local f=math.clamp(t,0,1)*(#cp-1)
	local i=math.min(#cp-1,math.floor(f)+1)
	return cp[i].up:Lerp(cp[i+1].up,f-i+1)
end
local function along(cache,tf)
	local f=math.clamp(tf,0,1)*(#cache-1)
	local i=math.min(#cache-1,math.floor(f)+1)
	return cache[i].s+(cache[i+1].s-cache[i].s)*(f-i+1)
end
local function bracket(rows,s)
	local l,h=1,#rows
	while h-l>1 do
		local i=math.floor((l+h)/2)
		if rows[i].s<=s then l=i else h=i end
	end
	local a,b=rows[l],rows[h]
	return a,b,math.clamp((s-a.s)/math.max(1e-6,b.s-a.s),0,1)
end

local function compile(road)
	local paths,edges={},{}
	local total=0
	for j,chunk in road.chunks do
		local rows={}
		-- The exported track uses three cached positions per spline interval.
		local steps=3*(#chunk.cp-1)
		for i=0,steps do
			local frame=road:atTF(j,i/steps)
			if i>0 then total+=(frame.p-rows[i].p).Magnitude end
			rows[i+1]={p=frame.p,s=total,u=orientation(chunk,i/steps),f=frame.f}
		end
		rows.lo=along(rows,chunk.lo)
		rows.hi=along(rows,chunk.hi)
		rows.entry={p=chunk.entry.p,u=orientation(chunk,chunk.lo),s=rows.lo}
		rows.exit={p=chunk.exit.p,u=orientation(chunk,chunk.hi),s=rows.hi}
		if j==#road.chunks then
			-- Curvy extrapolates past the phone using the last one-hundredth
			-- of the final interval, not the derivative at the endpoint.
			local last=rows[#rows]
			last.f=(last.p-road:atTF(j,1-.01/(#chunk.cp-1)).p).Unit
		end
		paths[j]=rows
		edges[j]=total
	end
	return {paths=paths,ends=edges}
end
function Chase.new(road)
	if not road.chasePath then road.chasePath=compile(road) end
	return setmetatable({path=road.chasePath,road=road,roll=up},Chase)
end
function Chase:ahead(frame,d)
	local paths,ends=self.path.paths,self.path.ends
	local i=(frame.controlChunk or frame.chunk).id
	local at=along(paths[i],frame.controlTF or frame.tf)+d
	while i<#paths and at>ends[i] do i+=1 end
	local rows=paths[i]
	if at>ends[i] then
		local last=rows[#rows]
		return last.p+last.f*(at-last.s),last.u
	end
	-- Across a cut, the camera looks along the straight line joining the lips.
	local a,b
	if at<rows.lo and i>1 then
		a,b=paths[i-1].exit,rows.entry
	elseif at>rows.hi then
		a,b=rows.exit,if paths[i+1] then paths[i+1].entry else rows[#rows]
	end
	if a then
		local k=math.clamp((at-a.s)/math.max(1e-6,b.s-a.s),0,1)
		return a.p:Lerp(b.p,k),slerp(a.u,b.u,k)
	end
	local low,high,k=bracket(rows,at)
	return low.p:Lerp(high.p,k),low.u:Lerp(high.u,k)
end
local function horizontal(v)
	local len=math.sqrt(v.X*v.X+v.Z*v.Z)
	return if len>.00001 then V(v.X/len,0,v.Z/len) else V()
end
local function rate(gain,dt)
	return 1-(1-gain/60)^(math.min(.16,dt)*60)
end
-- The Windows camera first tests the segment *from* the rider. On a
-- miss it keeps its pitch, including the end of a fall into empty space.
-- Moving the eye to a nearby road height can snap it onto an upper lip.
function Chase:clearance(eye,p,offset,dt)
	if not Contact.ground(self.road,p.pos,eye-p.pos,true) then return eye end
	local frame=p.frame
	local chunk=frame.controlChunk or frame.chunk
	local guide,normal=Road.project(chunk,eye,frame)
	if guide.tf<=1e-7 and chunk.id==1 then
		local direction=if p.vel.Magnitude>1e-5 then p.vel.Unit else frame.f
		return self.cf.Position:Lerp(p.pos-direction*offset,rate(15,dt))
	end
	local center=guide.p+normal*.5
	local delta=eye-center
	local t=Contact.ground(self.road,center,delta)
	if t then return center+delta*t-delta.Unit*.05 end
	return eye
end

-- Grazing a thin edge head-on can turn a small obstruction into a
-- multi-stud zoom. First try a lens-width step in the screen plane.
local function clearBank(road,cf,subject,goal,ray,previous,t,normal)
	local depth=-ray:Dot(normal)
	local lift=.12+(1-t)*depth
	local lifted=ray+normal*lift
	if lift<=.35 and lifted:Dot(ray)>0 and not Contact.ground(road,subject,lifted,true) then
		return lifted
	end
	local returning=previous and not Contact.ground(road,subject,goal,true)
	if not returning and lift>.35 and depth>.2*ray.Magnitude then
		local right=cf.RightVector*.27
		local vertical=cf.UpVector*.27
		if normal:Dot(right)<0 then right=-right end
		if normal:Dot(vertical)<0 then vertical=-vertical end
		for _,side in {right,vertical,-right,-vertical} do
			local candidate=ray+side
			if candidate:Dot(goal)>0 and not Contact.ground(road,subject,candidate,true) then return candidate end
		end
	end
	-- A vertical lip may face across the road. Stay just outside the
	-- previous edge instead of sliding sideways by several studs.
	if previous and lift>.45 and previous.Magnitude<3 then
		local hold=goal+previous+previous.Unit*.22
		if hold:Dot(goal)>0 and not Contact.ground(road,subject,hold,true) then return hold end
	end
	if lift>.35 and (not returning or lift<=math.max(.45,previous.Magnitude))
		and lifted:Dot(ray)>0 and not Contact.ground(road,subject,lifted,true) then return lifted end
	if returning then
		-- Only the easing hits this bank. Keep its longest clear segment.
		local lo,hi=0,1
		for _=1,4 do
			local mid=(lo+hi)*.5
			if Contact.ground(road,subject,goal:Lerp(ray,mid),true) then hi=mid else lo=mid end
		end
		return goal:Lerp(ray,lo)
	end
	return ray*math.max(t*.6,t-.22/ray.Magnitude)
end

-- The guide can clear the camera and still leave the rider behind a
-- bank, especially after shake or interpolation across a ridge. Test
-- the final sight line. Never feed this offset back into physics,
-- ragdoll direction or the next fixed camera step.
function Chase:protect(cf,subject,dt,cut)
	local goal=cf.Position-subject
	if cut or goal.Magnitude<.05 then self.avoid=nil end
	local ray=goal
	if self.avoid then
		local offset=self.avoid*math.exp(-math.min(dt,.25)*8)
		if offset.Magnitude>.003 and (goal+offset):Dot(goal)>0 then ray+=offset
		else self.avoid=nil end
	end
	local t,n=Contact.ground(self.road,subject,ray)
	if not t and not self.avoid then return cf end
	if t then ray=clearBank(self.road,cf,subject,goal,ray,self.avoid,t,n) end
	self.avoid=ray-goal
	-- Carry the rider's original screen position and the track roll.
	local axis=goal:Cross(ray)
	local rot=cf.Rotation
	if axis.Magnitude>1e-6 then
		rot=CF.fromAxisAngle(axis.Unit,math.atan2(axis.Magnitude,goal:Dot(ray)))*rot
	end
	return rot+(subject+ray)
end
-- A clear line of sight is not enough on a steep bank or in a narrow
-- split view. Compress just the last part of each screen coordinate,
-- with matching slope where the correction starts. Rotate about the
-- eye so this can never introduce a new obstacle on the sight line.
local slope=math.tan(math.rad(Chase.fov*.5))
local function edge(value,half)
	local q=math.abs(value)/half
	if q<=.72 then return value end
	return math.sign(value)*half*(.72+.13*(1-math.exp(-((q-.72)/.13))))
end
function Chase.frame(cf,subject,width,height)
	if width<=1 or height<=1 then return cf end
	local p=cf:PointToObjectSpace(subject)
	local depth=-p.Z
	if depth<.05 then return cf end
	local dy=depth*slope
	local dx=dy*width/height
	if math.abs(p.X)<=dx*.72 and math.abs(p.Y)<=dy*.72 then return cf end
	local target=V(edge(p.X,dx),edge(p.Y,dy),p.Z)
	local axis=target:Cross(p)
	local length=axis.Magnitude
	if length<1e-6 then return cf end
	-- A fall past the lens must not whip the camera around.
	local angle=math.min(math.atan2(length,target:Dot(p)),.34)
	local fade=math.clamp((depth/p.Magnitude-.1)/.4,0,1)
	return cf*CF.fromAxisAngle(axis.Unit,angle*fade)
end

-- At the end of a long jump the spline target can pass directly
-- underneath the eye. The guide then rolls by almost a half-turn.
-- Approach the guide from the last displayed orientation, before
-- framing the rider. A slow frame must leave room for that correction.
local function approach(previous,cf,dt)
	if previous and dt>0 then
		local limit=math.min(dt*math.rad(210),.22)
		local axis,angle=previous:ToObjectSpace(cf.Rotation):ToAxisAngle()
		-- Equivalent rotations can be returned on either arc.
		if angle>math.pi then axis,angle=-axis,2*math.pi-angle end
		if angle>limit then
			return (previous*CF.fromAxisAngle(axis,limit)):Orthonormalize()+cf.Position
		end
	end
	return cf
end

-- Carry an unfinished turn into the fall, but never across a respawn,
-- the finish phone or a switch to the station camera.
function Chase:release(cf,dt,falling)
	self.avoid,self.arm=nil,nil
	local nextView=if falling then approach(self.bearing,cf,dt) else cf
	self.bearing=if nextView~=cf then nextView.Rotation else nil
	return nextView
end

-- The guide can switch edges on adjacent ticks. Limit just the arm
-- relative to the moving rider. A blocked intermediate position must
-- give way to an immediate correction, even at a very high frame rate.
function Chase:compose(cf,subject,dt,cut,width,height)
	local clear=self:protect(cf,subject,dt,cut)
	local arm=clear.Position-subject
	local prior=self.arm
	if prior and not cut and dt>0 and arm:Dot(prior)>0 then
		local delta=arm-prior
		local limit=32*dt
		if delta.Magnitude>limit then
			local eye=subject+(prior+delta.Unit*limit)
			local candidate=eye-subject
			if not Contact.ground(self.road,subject,candidate,true) then
				clear=clear.Rotation+eye
				arm=candidate
			end
		end
	end
	self.arm=arm
	if not cut then clear=approach(self.bearing,clear,dt) end
	local view=Chase.frame(clear,subject,width,height)
	self.bearing=view.Rotation
	return view
end
-- The last life changes the target from the spline to the moving head.
-- The body freezes after a second but the camera continues to settle.
local face=CF.new(0,0,-1.5)*CF.Angles(0,math.pi,0)
function Chase.final(eye,head,dt)
	return Rotation.spherical(eye,head*face,rate(3,dt))
end
-- Player.AxKStart aims from the spline, three units behind the
-- starting tangent. A respawn runs m_Spawn without a second AxKStart.
-- Do one LateUpdate at the initial pose and one per physics tick.
function Chase:fixed(p)
	local frame=p.frame
	if self.owner~=p or self.spawn~=p.respawns then
		local first=self.owner~=p
		local axis=if frame.chunk.launch and p.pos==frame.chunk.spawn.p then frame.chunk.launch else frame.f
		local foot=frame.controlPoint or frame.p
		if first and p.fromStation then
			-- ScreenLord changes camera behaviour but keeps the live
			-- transform, including the orientation from the previous tick.
			self.cf,self.roll=p.fromStation,up
			p.fromStation=nil
		elseif first and p.entryEye then
			self.cf=p.entryEye
			self.roll=up
			self.owner,self.spawn=p,p.respawns
			self.fixedPose=self.cf
			self.position=p.pos
			p.eye=self.cf.Position
			p.entryEye=nil
			return self.cf
		elseif first then
			self.roll=up
			self.cf=Road.lookAt(foot-axis*3,p.pos+axis,up)
		else
			self.cf=Road.lookAt(p.pos-axis*4,p.pos,up)
		end
		self.owner,self.spawn=p,p.respawns
	end
	self.fixedPose=self:step(p,1/60,false)
	self.position=p.pos
	p.eye=self.fixedPose.Position
	return self.fixedPose
end

function Chase:step(p,dt,reset)
	local frame=p.frame
	local vel=p.vel
	local normal=frame.bank or orientation(frame.chunk,frame.tf).Unit
	local direction=if frame.controlTF then frame.f else Road.tangent(frame)
	local reach=math.clamp(math.abs(vel:Dot(direction)),20,150)
	local center,axis=self:ahead(frame,reach)
	self.center,self.axis=center,axis
	local target=center+axis*.1
	local toward=target-p.pos
	toward=if toward.Magnitude>.001 then toward.Unit else direction
	local turn=math.clamp(horizontal(toward):Dot(horizontal(direction)),.1,1)
	local follow=p.pos-toward*(7*turn)+normal*(1.25*(1+turn))
	if reset or not self.cf then
		self.roll=up
		self.cf=Road.lookAt(follow,target,up)
	end
	local eye=self.cf.Position:Lerp(follow,rate(5,dt))
	eye=self:clearance(eye,p,7*turn,dt)
	local look=Road.lookAt(eye,target,self.roll)
	self.roll=slerp(self.roll,normal,rate(.2,dt))
	self.cf=CF.new(eye)*Rotation.linear(self.cf.Rotation,look.Rotation,rate(20,dt))
	return self.cf
end
-- PlayerCamera.ApplyScreenShake perturbs the view matrix, never the follow
-- transform. A repeatable sample per physics tick keeps both displays in sync
-- with a replay while preserving the original ball/disk distributions.
function Chase.expose(cf,p,time)
	local amount=(p.shake or 0)+(p.kick or 0)
	if amount<=0 then return cf end
	local seed=(math.round(time*60)+1)*97+p.id*787
	local rng=Rng.new(seed)
	local shift=rng:ball()*(-amount*.1)
	local angles=rng:disk()*math.rad(amount)
	local rot=CF.Angles(0,angles.Y,0)*CF.Angles(angles.X,0,0)
	return cf*(CF.new(shift)*rot):Inverse()
end
return Chase
