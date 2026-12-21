-- ArcaneText_FullScreenGradient. The two rows are extruded meshes fixed
-- in the lounge. Their unlit colour is determined by projected height,
-- so each eye needs its own sampling of the ramp, even when both eyes
-- share the room and all its meshes.
local R=if not game then require("@lune/roblox") else nil
local V=(Vector3 or R.Vector3)
local U=(Vector2 or R.Vector2)
local clamp,max,sqrt=math.clamp,math.max,math.sqrt
local Sign={}
Sign.__index=Sign
local width,height=144,24
local left,top,span,rise=-7.65,6.53,15.3,2.47
local dx,dy=span/width,rise/height
local center=V.new(0,top-rise*.5,10.62)

-- Each extruded side keeps its original two triangles and its split
-- normals. Give it four samples with a one-texel gutter around the quad.
-- Front and rear faces use the high resolution strip at the top.
local atlas=144
local base=28
local floor=math.floor
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")

function Sign.uv(p,withEdges)
	local h=if withEdges then height/atlas else 1
	return U.new((p.X-left)/span,h*(top-p.Y)/rise)
end
local function place(id,padding)
	local serial=id-1
	local group=floor(serial/4)
	local x=4*(group%36)
	local y=base+floor(group/36)*4
	return x+(serial%2)*padding,y+floor(serial%4/2)*padding
end
function Sign.corner(id)
	local x,y=place(id,1)
	return U.new((x+1.5)/width,(y+1.5)/atlas)
end
function Sign.edges(d,data)
	local points,normals,addresses={},{},{}
	local center,step=V.new(unpack(d.center)),V.new(unpack(d.step))
	local first=d.sideUV+d.nf*6
	for id=1,d.edgeSamples do
		local i=buffer.readu16(data,first+(id-1)*2)
		local ptr=d.at+i*6
		points[id]=center+step*V.new(buffer.readi16(data,ptr),buffer.readi16(data,ptr+2),buffer.readi16(data,ptr+4))
		local at=d.at+6*d.nv+2*i
		local x,y=buffer.readi8(data,at)/127,buffer.readi8(data,at+1)/127
		local z=1-math.abs(x)-math.abs(y)
		if z<0 then
			x,y=(1-math.abs(y))*(if x<0 then -1 else 1),(1-math.abs(x))*(if y<0 then -1 else 1)
		end
		normals[id]=V.new(x,y,z).Unit
		local u,v=place(id,2)
		addresses[id]=(v*width+u)*4
	end
	return {points=points,normals=normals,addresses=addresses}
end

local function drawEdges(self,eye,focal)
	local s=self.sides
	local data,ramp=self.raw,self.ramp
	local ink,baseRGB=self.top-self.bottom,self.bottom
	local rim=self.spec.rim*self.gain
	local pos,up,dir=eye.Position,eye.UpVector,eye.LookVector
	local stride=width*4
	local update=false
	for i,p in s.points do
		local ray=p-pos
		local z=ray:Dot(dir)
		if z<.001 then continue end
		local y=clamp(256+focal*ray:Dot(up)/z,0,512)
		local nv=-s.normals[i]:Dot(ray)/ray.Magnitude
		local code
		if nv<.3 then
			local c=baseRGB+ink*(y/512)+rim*Light.rim(nv)
			code=0xff000000+math.round(clamp(c.X,0,255))+math.round(clamp(c.Y,0,255))*256+math.round(clamp(c.Z,0,255))*65536
		else
			code=ramp[math.round(y)]
		end
		local at=s.addresses[i]
		if buffer.readu32(data,at)==code then continue end
		update=true
		buffer.writeu32(data,at,code)
		buffer.writeu32(data,at+4,code)
		buffer.writeu32(data,at+stride,code)
		buffer.writeu32(data,at+stride+4,code)
	end
	return update
end


local function toLight(a,b)
	return (1-a)/math.clamp(b,.0001,1.51)
end

-- Counter the additional directional light in the shared render pass.
-- With no _Ramp map the Cool term fully replaces the base pass.
-- Normals still contribute to the rim around the extruded characters.
function Sign.basis(paint)
	local a,b,sun=paint.ambient,paint.lamp,paint.localSun
	local nl=clamp(max(toLight(a.X,b.X),toLight(a.Y,b.Y)),0,1)
	local side=V.zAxis-sun*sun.Z
	if side.Magnitude<.0001 then side=V.yAxis else side=side.Unit end
	-- Keep the visible normals pointing out of the face. Backward
	-- normals turn away from the key in a double-sided viewport pass,
	-- especially under the strong directional light at the miniboss.
	return sun*nl+side*sqrt(1-nl*nl),a+b*nl
end

function Sign.new(paint,spec,image,sides)
	local normal,power=Sign.basis(paint)
	local function channel(j,t)
		local value=spec.bottom[j]+(spec.top[j]-spec.bottom[j])*t
		local energy=if j==1 then power.X elseif j==2 then power.Y else power.Z
		return math.round(255*clamp(value/sqrt(max(.01,energy)),0,1))
	end
	local ramp={}
	for i=0,512 do
		local t=i/512
		ramp[i]=0xff000000+channel(3,t)*65536+channel(2,t)*256+channel(1,t)
	end
	local rows=if sides then atlas else height
	local gain=V.new(255/sqrt(power.X),255/sqrt(power.Y),255/sqrt(power.Z))
	return setmetatable({image=image,normal=normal,spec=spec,ramp=ramp,raw=buffer.create(width*rows*4),
		top=gain*V.new(unpack(spec.top)),bottom=gain*V.new(unpack(spec.bottom)),gain=gain,
		sides=sides,rows=rows},Sign)
end

function Sign.camera(bank,viewer)
	local spec=bank.meta.entrySign
	if not bank.paint or not spec then return end
	local key="Label"..bank.paint.level
	local d=bank.index[key].surfaces[1]
	if d.sideUV and not bank.paint.edges then bank.paint.edges=Sign.edges(d,bank.media:buffer(key)) end
	local ok,image=pcall(bank.media.load,bank.media,"RoomTitleEye"..viewer,width,if d.sideUV then atlas else height)
	if not ok then return end
	local sign=Sign.new(bank.paint,spec,image,bank.paint.edges)
	sign.texture=Content.fromObject(image)
	return sign
end

function Sign:draw(eye,fov)
	if self.eye==eye and self.fov==fov then return end
	self.eye,self.fov=eye,fov
	if eye.LookVector:Dot(center-eye.Position)<-8 then return end
	local lines=self.spec.lines
	local view=if eye.Position.Z>center.Z then 1 else 2
	local focal=256/math.tan(math.rad(fov*.5))
	local data,ramp=self.raw,self.ramp
	local at,changed=0,if self.sides then drawEdges(self,eye,focal) else false
	local up,dir=eye.UpVector,eye.LookVector
	for row=0,height-1 do
		local y=top-(row+.5)*dy
		local plane=lines[if y>5.6 then 2 else 1][view]
		local x=left+dx*.5
		local first=V.new(x,y,plane[1]+plane[2]*x)-eye.Position
		local h,z=focal*first:Dot(up),first:Dot(dir)
		local dh,dz=dx*focal*(up.X+up.Z*plane[2]),dx*(dir.X+dir.Z*plane[2])
		for _=1,width do
			local code=ramp[clamp(math.round(256+h/max(.001,z)),0,512)]
			if code~=buffer.readu32(data,at) then
				changed=true
				buffer.writeu32(data,at,code)
			end
			at+=4
			h+=dh
			z+=dz
		end
	end
	if changed and self.image then self.image:WritePixelsBuffer(U.zero,U.new(width,self.rows),data) end
	return changed
end

Sign.width,Sign.height=width,height
return Sign
