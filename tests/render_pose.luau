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
