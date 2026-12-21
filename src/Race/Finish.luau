-- Game-space units. The phone looks back at the track. Its display sits
-- slightly behind the centre of the body and the two prompts start inside.
local api=if game then nil else require("@lune/roblox")
local CF=CFrame or api.CFrame
local Road=if game then require(script.Parent.Road) else require("./Road")
local V=(Vector3 or api.Vector3).new
local Finish={fov=50,seconds=2,distance=(11.79352+2)*.5/math.tan(math.rad(25))}
local C=CF.new
local floor,clamp=math.floor,math.clamp
local abs=math.abs
local up=V(0,1,0)

function Finish.camera(current,device,clock,dt)
	local centre=device*V(0,0,.114081)
	local goal=centre+device.LookVector*Finish.distance
		+device.UpVector*math.sin(clock)+device.RightVector*math.cos(clock)
	local blend=clamp(3*dt,0,1) -- PlayerCamera.AxKWinUpdate
	local eye=current.Position:Lerp(goal,blend)
	local rotation=if (centre-eye).Magnitude>.01 then Road.lookAt(eye,centre,up).Rotation else current.Rotation
	return C(eye)*current.Rotation:Lerp(rotation,blend)
end

function Finish.prompts(t,leaving)
	if leaving then
		return clamp(leaving/.5,0,1)^2,clamp(leaving/.7,0,1)^2
	end
	return .86*clamp(1-t/1.5,0,1)^2,.9*clamp(1-t/1.7,0,1)^2
end

function Finish.fly(start,device,elapsed)
	local t=clamp(elapsed/Finish.seconds,0,1)
	local x=t*t*(2.70158*t-1.70158)
	local dest=device.Position+device.LookVector*.3
	-- The target rotation is expressed as +480 degrees around the Unity Z
	-- axis, interpolated on the shortest quaternion arc.
	return C(start.Position:Lerp(dest,x))*start.Rotation*CF.Angles(0,0,math.rad(120)*t*t)
end

-- rippleSharp. The 34 by 61 vertices form a rectangular grid. The two
-- alternating height fields are integral even when the damping is fractional.
local cols,rows,stride=33,60,34
local count=stride*(rows+1)
local force=500
local function splash(buffer,index)
	for j=-stride,stride,stride do
		buffer[index+j-1],buffer[index+j],buffer[index+j+1]=force,force,force
	end
end
function Finish.impact(device,position,velocity)
	-- Intersect the path with the screen, in the captured 128xplane frame.
	local at=device:PointToObjectSpace(position)
	local delta=device:VectorToObjectSpace(velocity)
	if abs(delta.Z)>.0001 then at-=delta*(at.Z/delta.Z) end
	local u=1-clamp(abs(at.X-2.389879)/4.8,.05,.95)
	local v=1-clamp(abs(at.Y-4.444444)/8.6,.05,.95)
	return floor(u*cols)+stride*floor(v*rows)+1
end
function Finish.grid(quiet)
	local field={a=table.create(count,0),b=table.create(count,0),frames=0}
	if not quiet then splash(field.a,floor(cols/2)+stride*floor(rows/2)+1) end
	return field
end
local function flow(field)
	local n=field.frames
	local a,b=field.a,field.b
	local read,write=a,b
	if n%2==1 then read,write=b,a end
	for y=1,rows-2 do
		local ix=y*stride+1
		for i=ix+1,ix+cols-1 do
			local nextHeight=floor((read[i-1]+read[i+1]+read[i-stride]+read[i+stride])*.5)-write[i]
			write[i]=math.modf(nextHeight*.999)
		end
	end
	field.frames=n+1
	field.last=write
	return write
end
function Finish.wave(field,point)
	local n=field.frames
	if point and (n<6 or n>=30 and n<36) then splash(field.a,point) end
	return flow(field)
end

-- CoffinSelection.SpawnIn calls SplashAt after rippleSharp.Update on
-- the tick at one second. The line through the phone centre hits cell
-- (15,29). Start had already set the 3x3 centre impulse at (16,30).
local entryHit=floor((1-2.48998427/4.8)*cols)+stride*floor((1-4.309993/8.6)*rows)+1
function Finish.entry(field,tick)
	while field.frames<=tick do
		flow(field)
		if field.frames==61 then splash(field.a,entryHit) end
	end
	return field.last
end
-- A frozen crest can cover PRESS or NEXT LEVEL indefinitely. Leave the
-- integer wave simulation intact and taper only its last second on screen.
Finish.lastWave=360
function Finish.amplitude(frame)
	local w=clamp((Finish.lastWave-frame)/60,0,1)
	return w*w*(3-2*w)
end
function Finish.bind(mesh)
	local vertices={}
	for _,id in mesh:GetVertices() do
		local pos=mesh:GetPosition(id)
		local x=math.round((.5+pos.X/4.933838)*cols)
		local y=math.round((.5+pos.Y/8.771268)*rows)
		local index=1+x+y*stride
		assert(x>=0 and x<=cols and y>=0 and y<=rows and not vertices[index],"Phone grid changed")
		vertices[index]={id,pos,0}
	end
	assert(#vertices==count,"Missing display vertices")
	return {mesh=mesh,vertices=vertices}
end
function Finish.paint(surface,heights,frame)
	local mesh=surface.mesh
	local gain=if frame then Finish.amplitude(frame) else 1
	for i,v in surface.vertices do
		local z=if heights then heights[i]*gain else 0
		if z~=v[3] then
			mesh:SetPosition(v[1],v[2]-V(0,0,z*(2*.5482042/force)))
			v[3]=z
		end
	end
end

return Finish
