-- This driver is never placed in the game. The controls and runtime use the
-- same Session object. A successful load alone is not a passing test.
local Session=require("./Race/RangeSession")
local Input=require("./Race/InputModel")
local PartRoad=require("./Race/PartRoad")
local api=require("@lune/roblox")
local session=Session.new()
local sim,p=session.sim,session.driver
local mesh=PartRoad.new(PartRoad.layout(session.road))
local world=api.Instance.new("Model")
local pads,previous=0,0
for i=1,1800 do
	local f=p.frame
	local offset=(p.pos-f.p):Dot(f.r)
	local lateral=p.vel:Dot(f.r)
	local nextDir=sim.road:at(math.min(sim.road.length,f.s+8)).f
	local anticipation=nextDir:Dot(f.r)*p.speed*p.speed/8
	local x=math.clamp((anticipation-4*offset-3*lateral)/10,-1,1)
	session:step({x=x,y=0})
	local pose=session:sample(.009)
	assert(pose.body and pose.camera and pose.ray, "Lost a presentation pose")
	assert((pose.camera.Position-p.pos).Magnitude<40, "Camera discontinuity")
	if p.eventId~=previous and p.notice=="PAD" then pads+=1 end
	previous=p.eventId
	if i%90==0 then mesh:draw(world,f.s,24,120) end
	if sim.phase~="race" then break end
end
assert(sim.phase=="won" and p.lives==4 and p.points>=4 and pads>=2,"Drive did not complete")
assert(#world:GetChildren()>0 and mesh.capacity<4500,"Unbounded road renderer")
print("Finish",session.ticks,"ticks",p.points,"points",pads,"pads",mesh.capacity,"pooled pieces")
mesh:destroy()
for _=1,125 do session:step({x=0,y=0}) end
assert(session.sim~=sim and session.driver.points==0,"Finish must lead to a fresh run")

local kb=Input.new()
kb:start(1,{})
session:reset()
p=session.driver
for i=1,135 do
	if i==90 or i==102 then kb:button(1,5,true)
	elseif i==99 or i==117 then kb:button(1,5,false)
	elseif i==120 then kb:button(1,6,true) end
	session:step(kb:read(1))
	if i==90 then assert(p.notice=="JUMP" and p.boostTime==0) end
	if i==110 then assert(p.boostTime>.1 and p.charge<.45 and p.air>.1) end
	if i==129 then assert(p.diving and p.boostTime==0) end
end

session:reset()
p=session.driver
for tick=1,1400 do
	session:step({x=0,y=0})
	if p.respawns==2 then break end
end
assert(p.respawns==2 and p.lives==3,"Neutral run should fall and recover")
session.sim:shatter(p)
session:step({x=0,y=0})
assert(#p.crash.pieces>=2 and #p.rig.skin==11)
print("Jump, recharge, boost, dive, recovery and fracture passed")
