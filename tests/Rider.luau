-- Black-box driving fixture. Reads the current state and produces only
-- discrete left / right / up / down / jump / dive flags. Used offline and
-- in a disposable Studio copy. Never installed in the playable place.
local Rider={}
Rider.__index=Rider
-- Each takeoff sets a distance, jump duration, thrust duration, pitch
-- duration (signed) and earliest second press relative to the first.
Rider.routes={
	[0]={jumps={{731,54},{1052,9,31,13}},
		dives={{1460,1495}}},
	[1]={jumps={{1177,3,24}},
		phone=1177,
		hold={{560,562},{563,572},{853,858}},
		dives={{1190,1191.5}}},
	[2]={jumps={{598,4},{701,6,14},{912,7,21,9},{1092,9,28,4},{1251,4,25}},
		phone=1259,
		hold={{998,1022}},
		move={{884,975,1},{975,1144,5}},
		pitch={{1031,1042}}},
	[3]={jumps={{199,6,30,21},{345,3,15},{603,4,23,-5},{1497,1,24,-11}},
		phone=1494,
		move={{1180,1260,3}},
		override={{590,610,1}}},
	[4]={jumps={{272,8,25},{433,1},{693,8,23,-4},{870,5,23,6},{1016,10,29,-12}},
		phone=1020,
		hold={{835,840}},
		move={{219,337,3},{972,1020,5}},
		pitch={{1008,1021},{350,358}},
		dives={{945,955},{992,1001},{1080,1130}}},
	[5]={jumps={{455,10,31,25},{691,6,18,12},{893,11,26,-10},{985,5,30,20},{1098,11,28,-5}},
		phone=1101,
		hold={{603,627}},
		move={{993,1012,-6},{949,971,1}},
		override={{1029,1034,-1}},
		dives={{1080,1091}}},
	[6]={jumps={{419,2},{593,4},{980,5,25,8},{1385,3,26,7},{2015,2,15}},
		phone=2014,
		hold={{1502,1512}},
		move={{1363,1380,2},{1266,1283,-9},{535,751,-2},{716,790,-5},{790,910,6},{1041,1205,6}},
		override={{549,564,-1},{1109,1122,1}}},
	[7]={jumps={{75,2,15},{207,7,24},{337,1,18,-10},{511,4,21},{684,4,22,-4},{853,4,31,4},{1314,7,25,17},{1493,9,19,4},{1686,9,31,19},{1866,2,18,-7}},
		phone=1866,
		hold={{1647,1655}},
		move={{766,770,6},{1560,1630,-2}}},
	[8]={jumps={{540,9,31,6},{870,8,11},{1070,5,18},{1230,2}},
		move={{867,911,3}}},
}
local function inside(spans,s)
	for _,t in spans or {} do if s>t[1] and s<t[2] then return t[3] or 1 end end
	return 0
end
function Rider.new(road,route)
	local level=road.level
	return setmetatable({level=level,route=route or Rider.routes[level],road=road,
		steer=0,memory=0,clock=0,vertical=0,cursor=1,last=false},Rider)
end
function Rider:read(p)
	local plan=self.route
	local f=p.frame
	local s=f.s
	local x=(p.pos-f.p):Dot(f.r)
	local v=p.vel:Dot(f.r)
	local offset=inside(plan.move,s)
	local target=math.clamp((offset-x)*(plan.k or .44)-v*(plan.brake or .43),-1,1)
	local i=self.clock
	local attempt=plan.jumps[self.cursor]
	if attempt and s>attempt[1] and (p.ground or s>attempt[1]+(plan.buffer or 3) or p.mode=="bones") then
		self.active=attempt
		self.start=i
		self.ignition=nil
		self.cursor+=1
	end
	local jump,y=false,inside(plan.pitch,s)
	local dive=inside(plan.dives,s)>0
	local k=self.active
	if k then
		local age=i-self.start
		if age<k[2] then
			jump=true
		elseif age>=math.max(k[2]+1,k[5] or 0) and (k[3] or 0)>0 then
			if not self.ignition and p.canBoost and not p.ground and p.charge>0 then self.ignition=i end
			if self.ignition then
				local t=i-self.ignition
				jump=t<k[3]
				if k[4] and t<math.abs(k[4]) then y=math.sign(k[4]) end
				if k[6] and t>=k[6] and t<k[6]+(k[7] or 5) then dive=true end
			end
		end
	end
	if plan.phone and s>plan.phone then
		local d=self.road.goal.Position-p.pos
		target=math.clamp((d:Dot(f.r)/math.max(.2,d:Dot(f.f)/28)-v)*.21,-1,1)
	end
	self.target=target
	if inside(plan.hold,s)>0 then jump=true end
	if i%(plan.step or 5)==0 then
		self.memory+=target
		self.steer=math.clamp(math.round(self.memory),-1,1)
		self.memory-=self.steer
	end
	local forced=inside(plan.override,s)
	local horizontal=if forced~=0 then forced else self.steer
	local m={x=horizontal,y=math.sign(y),press=jump and not self.last,jump=jump,dive=dive}
	self.last=jump
	self.clock=i+1
	return m
end
function Rider.feed(model,m)
	model:button(1,1,m.x<0)
	model:button(1,2,m.x>0)
	model:button(1,3,m.y>0)
	model:button(1,4,m.y<0)
	model:button(1,5,m.jump)
	model:button(1,6,m.dive)
end
return Rider
