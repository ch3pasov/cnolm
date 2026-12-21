-- OverlayUI.PressStart, TutKey and JoyStickArt. These are updated from
-- the same sampled controls as VapeLoungePlayer. Drawing is read-only.
local Press={}
Press.__index=Press
local clamp=math.clamp
local function back(t)
	local a=clamp(t,0,1)-1
	return 1+2.70158*a^3+1.70158*a^2
end
local function pop(k)
	return if k<=18 then 0 else back((k-18)/30)
end
local function dismiss(base,k)
	return base*(1-clamp(k/18,0,1))^2
end
function Press.new()
	return setmetatable({stage=1,at=0,join=0,cycle=0,controls=0,up=0,dive=1,loose=false,
		x=0,stick=0,glow={0,0},held={0,0,0,0,0,0},jump=0},Press)
end
local function button(held,i,down)
	held[i]=clamp(held[i]+(if down then 1.1 else -.2),0,1)
end
local function controls(self,u)
	local x=if math.abs(u.x)>.3 then math.sign(u.x) else 0
	local stick=if math.abs(u.x)<.3 then 0 elseif u.x*u.x>.1 then x else u.x
	self.stick=(self.stick*3+stick)*.25
	for i=1,2 do
		local dir=if i==1 then -1 else 1
		local active=self.stick*dir>.4
		self.glow[i]=clamp(self.glow[i]+(if active then 5 else -2)/60,0,1)
		button(self.held,i,x==dir and self.x~=x)
	end
	self.x=x
	button(self.held,5,u.press)
	button(self.held,6,u.divePress)
	-- This gamepad group is wired to GetJump even on its X button.
	-- The unassigned join key alone has controller1=1 (hold).
	self.jump=clamp(self.jump+(if u.jump then .1 else -.2),0,1)
end
function Press:step(k,joined,selected,loose,u)
	if u then controls(self,u) end
	if self.stage==1 and joined then
		self.stage,self.at,self.from=2,k,self.join
	elseif self.stage==2 and selected then
		self.stage,self.at,self.from=3,k,self.cycle
	end
	local age=k-self.at
	if self.stage==1 then
		self.join=pop(age)
	elseif self.stage==2 then
		self.join=dismiss(self.from,age)
		self.cycle=pop(age)
	else
		self.join=0
		self.cycle=dismiss(self.from,age)
		self.controls=pop(age)
		if loose~=self.loose then self.switch,self.loose=k,loose end
		if self.switch then
			local t=k-self.switch
			local value=if t<=0 then 0 else back(t/24)
			self.up=if loose then value else 0
			self.dive=if loose then 0 else value
		end
	end
end
function Press:current(hints)
	if self.join>0 then return "TO JOIN",self.join,1 end
	if self.cycle>0 then return "CYCLE",self.cycle,1 end
	if hints and self.controls>0 then
		if self.dive>0 then return "DIVE",self.controls,self.dive end
		if self.up>0 then return "GET UP",self.controls,self.up end
	end
	return nil
end
-- Each lane anchors its Transform ten monitor pixels from its own edge.
-- A portrait device may have less than two panel widths available.
function Press.root(w,h,lane)
	local inset=math.min(w*.04,10)
	local scale=math.max(1,math.min(h,(w*.5-inset)/.428))
	return if lane==1 then inset else w-inset,h-scale,scale
end
-- Combine the independently scaled group and ragdoll child before the
-- orthographic projection. All distances in the asset use screen height.
function Press.project(group,scale,child,item)
	local a,b=group.pivot,group.child
	local c=child*scale
	local x=a[1]+(b[1]-a[1])*scale+(item[4]-b[1])*c
	local y=a[2]+(b[2]-a[2])*scale+(item[5]-b[2])*c
	return x,y,c*item[6],c*item[7]
end
return Press
