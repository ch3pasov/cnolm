-- Device-independent input. Only a 60 Hz simulation step may consume an edge.
-- Source PlayerInput queues key-down and samples held state separately.
local Input={}
Input.__index=Input
Input.defaults={{"A","D","W","S","C","V"},{"Left","Right","Up","Down","Period","Slash"}}
Input.actions={"Left","Right","Up","Down","Jump","Dive"}
local shortcuts={O=true,R=true,M=true,Escape=true,Return=true,Unknown=true,
	Tab=true,Backquote=true,LeftMeta=true,RightMeta=true,LeftSuper=true,RightSuper=true}
local pretty={Slash="/",Period=".",Comma=",",Semicolon=";",LeftBracket="[",RightBracket="]",Quote="'",
	BackSlash="\\",Minus="-",Equals="=",LeftShift="L SHIFT",RightShift="R SHIFT",LeftControl="L CTRL",RightControl="R CTRL"}

function Input.display(key)
	return pretty[key] or string.upper(key)
end

function Input.stick(x,y)
	-- InControl processes the two axes together, including the outer 10% dead ring.
	local d=math.sqrt(x*x+y*y)
	if d<=.2 then return 0,0 end
	local scale=math.min(1,(d-.2)/.7)/d
	return x*scale,y*scale
end

function Input:resetKeys()
	self.keys={table.clone(Input.defaults[1]),table.clone(Input.defaults[2])}
end

function Input:find(name)
	for k,group in self.keys do
		for j,key in group do
			if key==name then return k,j end
		end
	end
	return nil,nil
end

function Input:bind(group,id,key)
	if self.keys[group][id]==key then return true end
	if shortcuts[key] then return false,"RESERVED" end
	if self:find(key) then return false,"IN USE" end
	-- Tutorial views use the row identity to know when to redraw a
	-- keycap. A remap during a pause can leave the same lesson active.
	self.keys[group]=table.clone(self.keys[group])
	self.keys[group][id]=key
	return true
end

local function empty()
	return {x=0,y=0}
end

function Input:clear()
	self.keyboard={empty(),empty()}
	self.touch,self.touch2=empty(),empty()
	self.pads={}
	self.press={false,false}
	self.divePress={false,false}
end

function Input:start(count,padIds,starter)
	-- The device starting a race keeps the first lane. With a keyboard start
	-- and a single connected pad, leave the pad to the other player.
	self.count=count
	self.group=if starter==2 then {2,1} else {1,2}
	self.slots={}
	self.last={}
	self:clear()
	if type(starter)=="string" then self:connect(starter,1) end
	for _,pad in padIds do
		self:connect(pad,if #padIds==1 and count==2 and type(starter)~="string" then 2 else nil)
	end
	if type(starter)=="number" then self.last[1]="keyboard" end
end

function Input:connect(id,slot)
	if self.slots[id] then return self.slots[id] end
	local used={}
	for _,i in self.slots do used[i]=true end
	local i=slot or (if not used[1] then 1 else 2)
	if i>self.count or used[i] then return nil end
	self.slots[id]=i
	self.last[i]=self.last[i] or "gamepad"
	return i
end

function Input:disconnect(id)
	local i=self.slots[id]
	self.pads[id]=nil
	self.slots[id]=nil
	if i then
		self.press[i],self.divePress[i]=false,false
		if self.last[i]=="gamepad" then self.last[i]=nil end
	end
end

function Input:axis(id,x,y)
	if not self.slots[id] then return end
	local source=self.pads[id] or empty()
	self.pads[id]=source
	source.x,source.y=Input.stick(x,y)
	if source.x~=0 or source.y~=0 then self.last[self.slots[id]]="gamepad" end
end

function Input:button(id,action,down)
	local slot,state
	if id=="touch" then
		slot,state=1,self.touch
	elseif id=="touch2" then
		slot,state=2,self.touch2
	elseif type(id)=="number" then
		slot=if id==self.group[1] then 1 else 2
		state=self.keyboard[id]
	else
		slot=self.slots[id]
		if not slot then return end
		state=self.pads[id] or empty()
		self.pads[id]=state
	end
	if slot>self.count or state[action]==down then return end
	state[action]=down
	if down then
		self.last[slot]=if type(id)=="number" then "keyboard" elseif id=="touch" or id=="touch2" then "touch" else "gamepad"
		if action==5 then self.press[slot]=true end
		if action==6 then self.divePress[slot]=true end
	end
end

-- A split screen can have a keyboard on one side and a pad on the other.
-- Reading a prompt never consumes an input edge.
function Input:prompt(i,mobile)
	if self.onlineSeat then
		if i~=self.onlineSeat then
			return self.peerDevice or "keyboard",self.peerKeys or Input.defaults[1]
		end
		i=1
	end
	local device=self.last[i]
	if mobile and device~="gamepad" then device="touch"
	elseif not mobile and device=="touch" then device=nil end
	return device or "keyboard",self.keys[self.group[i]]
end

local function hardware(self,i)
	local k=self.keyboard[self.group[i]]
	local x,y=(k[2] and 1 or 0)-(k[1] and 1 or 0),(k[3] and 1 or 0)-(k[4] and 1 or 0)
	local jump,dive=k[5],k[6]
	for id,player in self.slots do
		local pad=self.pads[id]
		if player==i and pad then
			if pad.x~=0 or pad.y~=0 then x,y=pad.x,pad.y end
			jump,dive=jump or pad[5],dive or pad[6]
		end
	end
	local touch=if i==1 then self.touch else self.touch2
	if touch.x~=0 or touch.y~=0 then x,y=touch.x,touch.y end
	jump,dive=jump or touch[5],dive or touch[6]
	return x,y,jump,dive
end

-- A network lane always displays its own last committed sample, even
-- when this device supplies the second rider's controls.
function Input:axes(i)
	if self.onlineSeat then
		local frame=self.onlineFrame and self.onlineFrame[i]
		if frame then return frame.x,frame.y,frame.jump,frame.dive end
		return 0,0,false,false
	end
	return hardware(self,i)
end

function Input:read(i)
	local x,y,jump,dive=hardware(self,i)
	local press,divePress=self.press[i],self.divePress[i]
	self.press[i],self.divePress[i]=false,false
	-- PlayerInput queues Jump and Honk only. PlayerCamera compares
	-- the sampled horizontal axis with the previous frame.
	return {x=x,y=y,press=press,divePress=divePress,jump=jump==true,dive=dive==true}
end

function Input.new()
	local self=setmetatable({},Input)
	self:resetKeys()
	self:start(1,{})
	return self
end
return Input
