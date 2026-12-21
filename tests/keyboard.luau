-- Direction inputs are exactly A / neutral / D, sampled every 5 frames.
-- Drive the whole course without changing player state, checkpoint or clock.
local Road=require("../src/Race/Road")
local Sim=require("../src/Race/Simulation")
local road=Road.new(require("../src/Race/Purgatory"))
local race=Sim.new(road,1,false)
local p=race.players[1]
local last,launch,steer=false,0,0
local checkpoints={1}
local steps=0
local memory=0
for i=1,5400 do
	local f=p.frame
	local s=f.s
	local x=(p.pos-f.p):Dot(f.r)
	local v=p.vel:Dot(f.r)
	local target=math.clamp(-x*.44-v*.43,-1,1)
	local jump=s>560 and s<572 and (s<562 or s>563) or s>853 and s<858
	if s>1177 and launch==0 and p.ground then launch=i end
	if launch>0 then
		local delta=road.goal.Position-p.pos
		target=math.clamp((delta:Dot(f.r)/math.max(.2,delta:Dot(f.f)/28)-v)*.21,-1,1)
		jump=i-launch<3 or (i-launch>11 and i-launch<36)
	end
	if (i-1)%5==0 then
		memory+=target
		steer=math.clamp(math.round(memory),-1,1)
		memory-=steer
	end
	race:tick({{x=steer,y=0,jump=jump,press=jump and not last}})
	if race.checkpoint~=checkpoints[#checkpoints] then table.insert(checkpoints,race.checkpoint) end
	last=jump
	steps=i
	if race.phase~="race" or p.mode~="ride" then break end
end
local report=string.format("%s %.3fs · s=%.2f · %d points · %d lives · %s · checkpoints %s",race.phase,steps/60,p.frame.s,p.points,p.lives,p.mode,table.concat(checkpoints,"-"))
assert(race.phase=="won" and race.winner==1 and p.respawns==1 and p.lives==4,report)
assert(table.concat(checkpoints,"-")=="1-3-5" and p.points>0,report)
for i=1,121 do race:tick({{}}) end
race:tick({{press=true}})
assert(race.phase=="advance")
print(report)
return report
