-- The source intro uses a tracked world camera, a profile camera per
-- joining player and a separate arm lens. Keep them independent.
local api=if game then nil else require("@lune/roblox")
local Rotation=if game then require(script.Parent.Rotation) else require("./Rotation")
local CF=CFrame or api.CFrame
local Road=if game then require(script.Parent.Road) else require("./Road")
local V=(Vector3 or api.Vector3).new
local C=CF.new
local Camera={}
Camera.__index=Camera
local function frame(t) return C(unpack(t)) end
local function read(list)
	local out={}
	for i,f in list do out[i]=frame(f) end
	return out
end
local unit=math.clamp
local tan=math.tan(math.rad(25))
local function ease(t) return 1-(1-unit(t,0,1))^2 end
function Camera.back(t)
	local a=unit(t,0,1)-1
	return 1+2.70158*a^3+1.70158*a^2
end
local function sway(cf,t,k)
	return cf.UpVector*(math.sin(t)*k)+cf.RightVector*(math.cos(t)*k)
end
local function phoneSway(aim,t)
	return (aim.UpVector*math.sin(t)-aim.RightVector*math.cos(t))*.02
end
local function follow(camera,at,target,up,dt)
	local pos=camera.Position:Lerp(at,1-(1-1/60)^(dt*60))
	local aim=Rotation.spherical(camera.Rotation,Road.lookAt(at,target,up).Rotation,1-.95^(dt*60))
	return C(pos)*aim
end
function Camera.new(meta,station)
	local self=setmetatable({portrait=read(meta.portrait),spawn=read(meta.avatar),
		lobby=frame(meta.look),mini=frame(meta.miniLook),phone=frame(meta.miniPhone),
		arrival=frame(meta.miniFrom),top=frame(meta.miniTo),bottom=frame(meta.miniEnd),
		wide=frame(if station then meta.miniCam else meta.attract),port={},coffin=read(meta.coffin),rides={}},Camera)
	self.rest={}
	-- Recorded close-ups include the menu camera's .02 m idle movement.
	-- Its local right points away from the phone frame's own right.
	for i,tick in {288,372,462} do
		local portrait=self.portrait[i]
		local time=tick/60+.082
		self.portrait[i]=portrait-phoneSway(portrait,time)
	end
	for i,point in meta.rest do self.rest[i]=V(unpack(point)) end
	for i,ride in meta.rides do
		self.rides[i]={poses=read(ride.positions),eyes=read(ride.eyes)}
	end
	return self
end
-- The third-person eye lags the runner. Fade only while the wall is
-- between the eye and the runner. Consider the shoulders when diving.
function Camera.wall(eyeZ,actor)
	local shoulder=if actor.mode=="dive" then .34 else 0
	local lead=unit((actor.pos.Z+shoulder-5.49)*2.1,0,1)
	local behind=unit((6.17-eyeZ)*2.25,0,1)
	local k=lead*behind
	return k*k*(3-2*k)
end
function Camera.rail(samples,t)
	local tick=unit(t*60,0,32)
	-- Capture every fixed frame through 20, then every fourth.
	local at=if tick<=20 then tick else 20+(tick-20)*.25
	local key=math.min(#samples-2,math.floor(at))
	return samples[key+1]:Lerp(samples[key+2],at-key)
end
function Camera:updateWide(st,t,dt,aspect,touch)
	local eye,focus,up
	local scale=if st.shared and not touch then unit(aspect,.6,16/9)
		else unit(aspect,1,16/9)*math.max(1,1.21/math.max(.76,aspect))
	local near=self.mini
	if st.scene=="Lounge" then
		local look=self.lobby
		local peak,sum=-.48,-.48
		for _,p in st.actors do
			if p.mode=="walk" or p.mode=="exit" or p.mode=="dive" or p.mode=="stand" then
				sum+=p.pos.Z
				peak=math.max(peak,p.pos.Z)
			end
		end
		local z=unit((peak+sum)*.5,-.48,7)
		focus=V(look.X,look.Y,z)
		local extent=5
		for _,p in st.actors do
			if p.mode=="join" or p.mode=="pick" or p.mode=="gone" then continue end
			local at=V(math.min(p.pos.X,look.X),math.max(p.pos.Y+1.18,look.Y),p.pos.Z)
			extent=math.max(extent,(at-focus).Magnitude*2.5)
		end
		local target=look.Position+look.LookVector*((extent+10)/scale*.5/tan)
		eye=V(target.X,target.Y,z)+sway(look,t+.082,.3)
		up=look.UpVector
		self.to,self.focus,self.up=eye,focus,up
	elseif (if st.shared then t else t+1/60)<4-1e-6 then
		eye=self.arrival.Position+sway(self.arrival,t,.3)
		-- A live room supplies the just-finished fixed tick. The
		-- standalone view interpolates from the preceding one.
		local elapsed=if st.shared then t else t+1/60
		focus=self.top.Position:Lerp(self.bottom.Position,Camera.back((elapsed-1.2)*2))
		up=self.arrival.UpVector
	else
		focus=near.Position
		local extent=6
		for _,p in st.actors do
			if p.mode=="seated" then continue end
			local center=p.pos+V(0,1.2,0)
			if p.joint then center=p.joint
			elseif p.mode=="fall" then center=self.rest[p.id]
			elseif p.mode=="stand" and p.getFrom=="fall" then
				center=self.rest[p.id]:Lerp(center,ease(p.clock/.75))
			end
			extent=math.max(extent,(center-focus).Magnitude*2.5)
		end
		-- The original lookSpot multiplies the fit distance by 1.3.
		eye=focus+near.LookVector*((extent+4)/scale*.65/tan)+sway(near,t,.3)
		up=near.UpVector
	end
	self.wide=follow(self.wide,eye,focus,up,dt)
	-- During the turn from the falling character to the two doors a thumb
	-- covers the lower left of the view. Pan early enough to keep the
	-- character visible. Do not feed this correction into the launch rail.
	local dx,dy=0,0
	if touch and st.scene=="Station" and t>3.15 and t<6.9 and not st.launch then
		local x,y,z,n=0,0,0,0
		for _,p in st.actors do
			local point=self.wide:PointToObjectSpace(p.pos+V(0,.79,0))
			if point.Z<-.5 then
				x+=point.X y+=point.Y z-=point.Z n+=1
			end
		end
		if n>0 then
			local margin=math.max(1.14,aspect)*tan*z*.31
			dx=(x-unit(x,-margin,margin))/n
			dy=math.min(y+tan*z*.26,0)/n
		end
	end
	local k=1-math.exp(-dt*11)
	self.pan=(self.pan or V()):Lerp(V(dx,dy,0),k)
	self.framed=self.wide+self.wide:VectorToWorldSpace(self.pan)
end
function Camera:eye(p,t,st)
	local i=p.index
	local snap=self.port[i]
	if p.mode=="pick" or p.mode=="select" then
		if not snap then
			snap={id=p.id,from=self.wide,current=self.wide,when=p.joined}
			self.port[i]=snap
		end
		if snap.id~=p.id and t+2/60-p.switch+1e-6>=.3 then
			snap.id=p.id
			snap.from=snap.current
			snap.when=p.switch+.3
			snap.swipe=true
		end
		local elapsed=t-snap.when+2/60
		local progress=if snap.swipe then elapsed*1.2 else elapsed*2.2-1
		local portrait=self.portrait[snap.id]
		snap.current=Rotation.spherical(snap.from,portrait,ease(progress))
		local aim=self.portrait[p.id]
		local time=t+1/60+.082
		snap.last=snap.current+phoneSway(aim,time)
		return snap.last
	end
	if st.launch and not st.shared then
		local elapsed=t-st.launch
		local target=Camera.rail(self.rides[p.door].eyes,elapsed)
		return self.framed:Lerp(target,ease(elapsed/.24))
	end
	if snap then
		-- Start with the last portrait, then aim towards the live player.
		-- Each half of a split view can leave the picker at its own time.
		-- Blending to an already settled wide view hid the first steps.
		if not snap.release then
			snap.release=st.time-p.clock-1/60
			snap.last=snap.current+phoneSway(self.portrait[p.id],snap.release+1/60+.082)
		end
		local dt=math.max(0,t-(snap.at or snap.release))
		snap.at=t
		if t-snap.release<7 then
			snap.last=follow(snap.last,self.to,self.focus,self.up,dt)
			return snap.last
		end
		self.port[i]=nil
	end
	return self.framed
end
return Camera
