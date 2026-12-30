-- Render more than one view between physics ticks. An extra view must never
-- consume another player's button or influence the next physics tick.
local rb=require("@lune/roblox")
local C,V=rb.CFrame,rb.Vector3
local Render=require("../src/Race/RenderPose")
local Wake=require("../src/Race/Wake")
local Boost=require("../src/Race/Boost")
local dt=1/60
local function close(a,b,message) assert((a-b).Magnitude<.00005,message or (tostring(a).." "..tostring(b))) end
local f={f=-V.zAxis,u=V.yAxis,r=V.xAxis}
local p={id=1,frame=f,mode="ride",respawns=1,aimX=0,aimY=0,boostTime=0,ground=true,pos=V.zero,vel=-V.zAxis*30,flight={cf=C.identity}}
local rig=Render.new()
local eye=C.new(0,2,8)
local direction=1
local function fixed(n,move)
	if move then Boost.move(p,{x=direction,y=0},dt,true) end
	p.pos=V.new(0,0,-.5*n)
	p.flight.cf=C.new(p.pos)*C.Angles(0,.021*n,0)
	rig:capture(p,eye+p.pos,n*dt)
	Wake.tick(p,n*dt)
end
fixed(0)
rig:sample(p,dt*.5)
close(rig.body.Position,p.pos)
close(rig.camera.Position,eye.Position)
local largest=0
local prev
for n=1,40 do
	if n==16 then direction=-1 elseif n==33 then direction=0 end
	fixed(n,true)
	local aim=p.aimX
	local path=p.wake
	local history=path[1][1].p
	for j=0,7 do
		local k=j/8
		rig:sample(p,dt*k)
		local pos=V.new(0,0,-(n-1+k)*.5)
		close(rig.body.Position,pos)
		close(rig.camera.Position,pos+eye.Position)
		close(rig.ray.Position,pos)
		local heading=rig.ray.LookVector
		if prev then largest=math.max(largest,(prev-heading).Magnitude) end
		prev=heading
		local start
		local camera=C.new(0,0,5)
		Wake.emit(path,camera,.52,function(a,b,c,d)
			if not start then start=camera*((a+d)*.5) end
		end,rig.body)
		if n>1 or j>0 then
			close(start,rig.body*V.new(-.122,.0164,.955),"trail detached")
		end
		assert(p.aimX==aim and p.pos==p.flight.cf.Position and history==path[1][1].p)
	end
end
assert(largest<.0075,largest)
-- A break, hard cut or respawn must not cross-fade the coffin through
-- space, and a caller inspecting a captured pose after teleporting gets nil.
p.respawns+=1
fixed(41)
assert(rig.cut)
rig:sample(p,0)
close(p.pos,rig.body.Position)
p.mode="bones"
p.flight=nil
rig:capture(p,eye,42*dt)
rig:sample(p,.005)
assert(rig.body==nil and rig.ray==nil and rig.camera==eye)
p.flight={}
p.mode="ride"
fixed(43)
assert(rig.cut)
p.pos+=V.new(9,0,0)
rig:sample(p,.003)
assert(rig.ray==nil and rig.body==nil and rig.camera==nil)
p.flight.cf=C.new(p.pos)
rig:capture(p,eye,44*dt)
assert(rig.cut)
rig:capture(p,eye,47*dt)
assert(rig.cut)
print(string.format("PASS 320 in-between frames, cuts and respawns, independent trail tips, max substep %.6f",largest))

-- The very first frame must agree with a stationary chassis. In
-- particular the camera cannot jump directly to the pose after tick one.
do
	local v=Render.new()
	local driver={id=1,frame=f,mode="ride",respawns=1,aimX=0,aimY=0,boostTime=0,ground=false,
		pos=V.new(1,2,3),vel=V.new(0,0,-8),body={rotation=C.Angles(.2,0,0)}}
	local at=driver.pos
	v:capture(driver,eye,0)
	driver.pos+=driver.vel*dt
	driver.flight={cf=C.new(driver.pos)*driver.body.rotation}
	v:capture(driver,eye+V.yAxis,dt)
	v:sample(driver,0)
	close(v.body.Position,at)
	close(v.camera.Position,eye.Position)
	v:sample(driver,.5*dt)
	close(v.body.Position,(at+driver.pos)*.5)
	close(v.camera.Position,eye.Position+V.yAxis*.5)
	print("PASS Chassis launch pose available before Flight integration")
end

-- Render interpolation can move the final lens below a bank even if
-- both fixed camera samples cleared it. A clear sight line must never
-- change the original pose, including after a cut or a new life.
do
	local Chase=require("../src/Race/Chase")
	local Contact=require("../src/Race/Contact")
	local function ring(z)
		return {vertices={V.new(8,0,z),V.new(-8,0,z)}}
	end
	local road={chunks={{strips={ring(-10),ring(10)},edges={{1,2}},solid=true,shell=true}}}
	local chase=setmetatable({road=road,cf=C.new(0,4,1)},Chase)
	local target=V.new(0,.75,0)
	local clear=C.lookAt(V.new(0,2,6),target)
	local blocked=C.lookAt(V.new(.1,-1,6),target)*C.Angles(.04,.02,.1)
	assert(Chase.protect(chase,clear,target,dt,true)==clear)
	assert(Contact.ground(road,target,blocked.Position-target))
	local corrected=chase:protect(blocked,target,dt,false)
	assert(not Contact.ground(road,target,corrected.Position-target))
	close(corrected:PointToObjectSpace(target).Unit,blocked:PointToObjectSpace(target).Unit)
	assert(corrected.Position.Y>0 and chase.cf==C.new(0,4,1))
	local first=chase:protect(clear,target,dt,false)
	assert(first.Position.Y>clear.Position.Y)
	for _=1,50 do chase:protect(clear,target,dt,false) end
	assert(chase:protect(clear,target,dt,false)==clear)
	chase:protect(blocked,target,dt,false)
	assert(chase:protect(clear,target,dt,true)==clear and not chase.avoid)
	-- A bank can put the rider below the frame even with no obstacle.
	-- Keep ordinary poses and the unobstructed eye. Reframe the actual
	-- projected subject independently for each aspect ratio.
	local eye=C.new(2,4,-8)*C.Angles(.21,-.5,.43)
	local dy=8*math.tan(math.rad(Chase.fov*.5))
	for _,aspect in {.58,.89,1,1.78,2.6} do
		local dx=dy*aspect
		local function frame(x,y)
			local subject=eye*V.new(x*dx,y*dy,-8)
			local cf=Chase.frame(eye,subject,600*aspect,600)
			close(cf.Position,eye.Position)
			local v=cf:PointToObjectSpace(subject)
			local u,w=-v.X*8/v.Z/dx,-v.Y*8/v.Z/dy
			assert(math.abs(u)<.851 and math.abs(w)<.851)
			if math.abs(x)<=.71 then assert(math.abs(u-x)<.0001) end
			if math.abs(y)<=.71 then assert(math.abs(w-y)<.0001) end
			return cf
		end
		assert(frame(.7,-.7)==eye)
		frame(1.22,.32)
		frame(-1.18,-1.25)
		frame(.1,1.12)
		frame(-.25,-1.32)
	end
	assert(Chase.frame(eye,eye.Position,800,600)==eye)
	assert(Chase.frame(eye,eye*V.new(2,2,2),800,600)==eye)
	assert(Chase.frame(eye,target,0,600)==eye)
	-- Step with the rider at speed, soften a sudden arm extension and
	-- drop all history on a respawn. Never ease through the floor.
	local move=V.new(2,0,0)
	local long=C.lookAt(V.new(0,2,9),target)
	for _,hz in {30,60,120} do
		local tick=1/hz
		assert(chase:compose(clear,target,tick,true,600,600)==clear)
		assert(chase:compose(clear+move,target+move,tick,false,600,600)==clear+move)
		local limited=chase:compose(long+move,target+move,tick,false,600,600)
		close(limited.Position,clear.Position+move+V.new(0,0,32*tick))
		assert(chase:compose(long,target,tick,true,600,600)==long)
		chase.arm=blocked.Position-target-V.yAxis
		local safe=chase:compose(clear,target,tick,false,600,600)
		close(safe.Position,clear.Position)
		assert(not Contact.ground(road,target,safe.Position-target,true))
		local _,angle=long.Rotation:ToObjectSpace(safe.Rotation):ToAxisAngle()
		assert(math.abs(angle)<=math.rad(210)*tick+.0001)
	end
	-- The next spline target can pass directly below the eye after
	-- a missed jump. Follow the shorter turn through the fall. Cut
	-- immediately to the phone or respawn when gameplay changes.
	local flipped=clear*C.Angles(0,0,math.rad(-155))
	for _,hz in {15,30,60,120,144} do
		local tick=1/hz
		local previous=chase:compose(clear,target,tick,true,348,600)
		for i=1,hz do
			local nextView=if i<=3 then chase:compose(flipped,target,tick,false,348,600)
				else chase:release(flipped,tick,true)
			local _,angle=previous.Rotation:ToObjectSpace(nextView.Rotation):ToAxisAngle()
			assert(math.abs(angle)<=math.min(tick*math.rad(210),.22)+.0001)
			if i==1 then assert(nextView.RightVector:Dot(clear.UpVector)<0) end
			close(nextView.Position,clear.Position)
			close(nextView.LookVector,clear.LookVector)
			previous=nextView
		end
		assert(previous==flipped and not chase.bearing)
		assert(chase:compose(clear,target,tick,true,348,600)==clear)
		assert(chase:compose(flipped,target,tick,false,348,600)~=flipped)
		assert(chase:compose(flipped,target,tick,true,348,600)==flipped)
		assert(chase:release(clear,tick,false)==clear and not chase.bearing and not chase.arm)
	end
	print("PASS chase and fall share a smooth roll, reset at a cut, 15 to 144 Hz")
	print("PASS camera arm follows speed, smooths sudden leaps and yields to obstacles and cuts")
	print("PASS banked turns and narrow split views, centre, roll and clear eye preserved")
	print("PASS bank clearance, composition, roll, release and instant reset")
end
