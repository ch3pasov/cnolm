-- Tutorial.cs / TutKey.cs, fixed to the same 60 Hz clock as the rider.
-- Each rider has independent one-shot triggers in the training course.
local Clips=if game then require(script.Parent.LessonClips) else require("./LessonClips")
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local lib=if game then nil else require("@lune/roblox")
local C,V=(CFrame or lib.CFrame).new,(Vector3 or lib.Vector3).new
local Lessons={}
Lessons.__index=Lessons
local clamp=math.clamp
local triggers={}
for _,b in Clips.zones do
	table.insert(triggers,{name=b[1],height=b[2],box=C(b[3],b[4],-b[5],-b[6],-b[7],b[8],b[9]),size=V(b[10],b[11],b[12])})
end
Lessons.zones=triggers

function Lessons.new()
	return setmetatable({seen={}},Lessons)
end
function Lessons.ease(ticks)
	local t=clamp(ticks/54,0,1)-1
	return 1+t*t*(2.70158*t+1.70158)
end

function Lessons:enter(zone)
	self.seen[zone.name]=true
	self.name=zone.name
	self.height=zone.height
	self.x,self.y=.5,.5
	self.age,self.lastDraw=0,0
	self.held=table.create(6,0)
	self.glow=table.create(4,0)
	self.dx,self.dy=0,0
end
function Lessons:step(m,cf)
	if cf then
		for _,t in triggers do
			if not self.seen[t.name] and Hull.trigger(cf,t.box,t.size) then self:enter(t) end
		end
	end
	if not self.name then return end
	self.age+=1
	local x,y=m.x or 0,m.y or 0
	local tap=self.name=="Jump"
	local function hold(i,on,pulse)
		self.held[i]=clamp(self.held[i]+(if on then (if pulse then 1.1 else .1) else -.2),0,1)
	end
	hold(1,x<0)
	hold(2,x>0)
	hold(3,y>0)
	hold(4,y<0)
	hold(5,if tap then m.press else m.jump,tap)
	hold(6,m.dive)
	if math.abs(x)<.3 then x=0 end
	if self.name~="Boost" or math.abs(y)<.3 then y=0 end
	local r=x*x+y*y
	if r>.1 then x,y=x/math.sqrt(r),y/math.sqrt(r) end
	self.dx=(3*self.dx+x)/4
	self.dy=(3*self.dy+y)/4
	local function mark(i,v)
		self.glow[i]=clamp(self.glow[i]+(if v>.4 then 5/60 else -2/60),0,1)
	end
	mark(1,-self.dx)
	mark(2,self.dx)
	mark(3,self.dy)
	mark(4,-self.dy)
end

-- x/y use the camera's bottom-left viewport coordinates. Apply the same
-- 2:1 filter to the target even if a frame spans multiple physics updates.
function Lessons:track(x,y)
	local r=(2/3)^(self.age-self.lastDraw)
	self.lastDraw=self.age
	self.x=self.x*r+clamp(x,0,.8)*(1-r)
	self.y=self.y*r+clamp(y,self.height*.5,1-self.height*.5)*(1-r)
	local scale=Lessons.ease(self.age)
	if self.duration then scale*=clamp((self.duration-self.age)/13,0,1) end
	return self.x,1-self.y,scale
end
-- The Strafe and Jump keycaps extend below the title sprite. Include
-- both layouts in the bounds so changing input device cannot move the
-- hint across the rider. The stick has an extra 15 px of travel.
-- Touch uses the same round A and X buttons as the on-screen controls.
function Lessons.pieceWidth(piece,touch,label)
	if piece[1]>=5 then
		if touch then return piece[7] end
		-- Jump and Dive sit on their own row. Give a named key such
		-- as SPACE a readable face without moving the direction keys.
		if label and utf8.len(label)>1 then return 140 end
	end
	return piece[6]
end
local bounds={}
for _,data in Clips.clips do
	local minX,maxX,minY,maxY=0,0,0,0
	for _,items in {data.base,data.keyboard,data.gamepad} do
		for _,piece in items do
			local w,h=Lessons.pieceWidth(piece,items==data.gamepad)*.5,piece[7]*.5
			if piece[1]==0 and items==data.gamepad then w+=25 h+=25 end
			minX=math.min(minX,piece[2]-w)
			maxX=math.max(maxX,piece[2]+w)
			minY=math.min(minY,piece[3]-h)
			maxY=math.max(maxY,piece[3]+h)
		end
	end
	bounds[data.base[1]]={minX,maxX,minY,maxY}
end
function Lessons.layout(w,h,x,y,device,clip)
	local a,b,c,d=unpack(bounds[clip])
	local touch=device=="touch"
	local pad=math.max(3,math.min(w,h)*.019)
	-- MENU and RETRY are anchored to the whole display. On a phone in
	-- portrait the first player's lane can be just half that height.
	local minY=if touch then math.min(.25*h,math.max(58,.029*h+52)) else .066*h
	local scale=h/960
	if touch then scale=math.max(scale,math.min(.47,w*.84/390)) end
	-- Leave the centre clear even with a fully deflected sight. Follow
	-- the original smoothed anchor beyond it instead of chasing the ring.
	local corridor=.26*h
	local room=w*.5-corridor-pad
	-- Even on a wide phone, the right side is occupied by A and X.
	local top=touch or room<(b-a)*scale*.98
	if top then
		scale=math.min(scale,(w-2*pad)/(1.1*(b-a)),(.443*h-minY)/(1.1*(d-c)))
	else
		scale=math.min(scale,room/(1.1*(b-a)),(.9*h-minY)/(1.1*(d-c)))
	end
	local overshoot=1.1*scale
	local left=pad-a*overshoot
	local right=math.max(left,w-pad-b*overshoot)
	local ceiling=minY-c*overshoot
	local bottom=math.max(ceiling,h*.947-d*overshoot)
	local px,py
	if top then
		px=w*.5-(a+b)*scale*.5
		py=math.min(y*h-(d*scale+h*.09),h*.108-c*scale,.443*h-d*overshoot)
	else
		px=math.max(x*w,w*.5+corridor-a*overshoot)
		py=y*h
	end
	return clamp(px,left,right),clamp(py,ceiling,bottom),scale
end
return Lessons
