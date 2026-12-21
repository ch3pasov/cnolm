-- Compare both lanes against CoffinController.AxKFixedUpdate. Sideways
-- travel is an observation, not a target for straightening the impulse.
local Chassis=require("../src/Race/Chassis")
local Hull=require("../src/Race/Hull")
local R=require("@lune/roblox")
local measured,banked,worst=0,0,0
local function reference(p)
	local body=p.body
	local r=body.rotation
	local total,normal,count=R.Vector3.zero,R.Vector3.zero,0
	for i,timer in body.timers do
		if timer<=0 then continue end
		local group=(body.weights or Hull.weights)[i]
		local offset=(p.pos+r*Hull.vertices[i])-(p.pos+r*group.sensor)
		-- The source visits all 34 points, including duplicated seams.
		for _=1,group.weight do
			total+=offset*2.7
			normal+=offset
			count+=1
		end
	end
	assert(count>0 and body.lock==0 and body.cool==0)
	local mean=normal/count
	local middle=if mean.Magnitude>1e-5 then mean.Unit*2.7 else R.Vector3.zero
	for _,up in {0,1} do
		local b=table.clone(body)
		b.timers=table.clone(body.timers)
		for k=0,12 do
			local actual=Chassis.launch(table.clone(p),b,r,{press=k==0,jump=true,y=up,x=0})
			local expected=total*(.05+.15*(.2-k*.016666660085320473))
			if k==0 then expected+=total+middle end
			worst=math.max(worst,(actual-expected).Magnitude)
			measured+=1
			if math.abs(expected:Dot(p.frame.r))>.25 and expected:Dot(p.frame.u)>0 then banked+=1 end
		end
	end
end
local fs=require("@lune/fs")
local serde=require("@lune/serde")
local courses=require("../src/Race/Courses")
local Road=require("../src/Race/Road")
local Sim=require("../src/Race/Simulation")
local Boarding=require("../src/Race/Boarding")
local Boost=require("../src/Race/Boost")
local Input=require("../src/Race/InputModel")
local Rider=require("./Rider")
local index=serde.decode("json",fs.readFile("src/Race/StoryData/Index.txt"))
local function run(road,lane,boost,early)
	local sim=Sim.new(road,1,true,false)
	Boarding.start(sim,index.catalog,{lane})
	local p=sim.players[1]
	local model=Input.new()
	local first,ground,base,velocity=nil,0,0,0
	local side,aim
	for i=1,435 do
		if p.mode~="ride" then break end
		if p.ground then ground+=1 else ground=0 end
		if not first and ground>=12 and i>45 then
			first=i
			reference(p)
			base=(p.pos-p.frame.p):Dot(p.frame.r)
			velocity=p.vel:Dot(p.frame.r)
		end
		local t=if first then i-first else -1
		local jump=(t>=0 and t<5) or (boost and t>=11 and t<41)
		local noseUp=if early then i>=35 else t>=0
		Rider.feed(model,{x=0,y=if noseUp and t<41 then 1 else 0,jump=jump,dive=false})
		sim:tick({model:read(1)})
		if not p.body or p.mode~="ride" then break end
		local f=p.frame
		if t==4 then
			-- A contact may brake existing drift. Only an increase in
			-- lateral speed is an added sideways kick.
			side=math.max(0,math.abs(p.vel:Dot(f.r))-math.abs(velocity))
			aim=math.abs(Boost.sight(p).LookVector:Dot(f.r))
		end
		if t==50 then
			return math.abs((p.pos-f.p):Dot(f.r)-base),side,aim,p.vel:Dot(f.f),math.abs(p.body.rotation.RightVector:Dot(f.u))
		end
	end
	assert(not first,"Lost a previously landable start")
end
for _,mode in {"jump","boost","held"} do
	local boost,early=mode~="jump",mode=="held"
	local count,sum,delta,angle,forward,tilt=0,0,0,0,0,0
	for stage=0,8 do
		local road=Road.new(require("../src/Race/"..courses[stage].module))
		for entry=1,2 do
			local travel,kick,aim,speed,bank=run(road,entry,boost,early)
			if not travel then
				assert(stage==7 or (stage==3 and entry==2) or (early and stage==8 and entry==2),"Unexpected missing landing")
				continue
			end
			count+=1
			sum+=travel
			delta+=kick
			angle=math.max(angle,aim)
			forward+=speed
			tilt+=bank
		end
	end
	print(string.format("%d straight starts, %s, lateral travel %.3f m, lateral kick %.3f m/s, forward %.3f m/s, peak off-axis %.7f, mean roll sine %.3f",
		count,mode,sum/count,delta/count,forward/count,angle,tilt/count))
	if early then
		assert(count==14 and forward/count>30 and tilt/count<.30 and angle<.0002)
	else
		assert(count==15 and forward/count>25 and angle<.0002)
		if boost then assert(forward/count>28 and tilt/count<.34) end
	end
end
print(("Jump impulses %d samples, %d banked, max error %.8f"):format(measured,banked,worst))
assert(measured==44*26 and banked>0 and worst<.00002)
