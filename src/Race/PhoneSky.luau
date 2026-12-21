-- The 552 faces of "phone world bg" form a 24 x 12 hemisphere.
-- ScrollUVs offsets the texture after interpolation on each triangle.
-- Project a ray to its actual planar face, including the split at the
-- diagonal, rather than evaluating a smooth equirectangular map.
local api=if game then nil else require("@lune/roblox")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local V=(Vector3 or api.Vector3).new
local one,zero=V(1,1,1),V()
local Sky={}
Sky.__index=Sky
local clamp,atan2,asin,floor=math.clamp,math.atan2,math.asin,math.floor
local pi=math.pi
local projection=.5/math.tan(math.rad(25))
local columns=table.create(24)
for i=0,23 do
	local a=(11-i)*pi/12
	local b=a-pi/12
	local l,r=V(math.cos(a),0,math.sin(a)),V(math.cos(b),0,math.sin(b))
	local side=(r-l).Unit
	local width=(r-l).Magnitude
	local list={}
	columns[i]=list
	for j=0,11 do
		local v,w=j*pi/24,(j+1)*pi/24
		local top,bottom=math.cos(v),math.cos(w)
		local a0=l*top-V(0,math.sin(v),0)
		local dv=l*bottom-V(0,math.sin(w),0)-a0
		local plane=side:Cross(dv).Unit
		list[j]={n=plane,d=a0:Dot(plane),top=a0.Y,step=-1/dv.Y,
			side=side,w=width*top,h=width*bottom}
	end
end

function Sky.new(info,pass)
	local m=pass.hand[4]
	assert(m.ramp==0)
	return setmetatable({info=info,pass=pass,center=V(unpack(info.center)),
		scale=one/V(unpack(info.radii)),m=m,lit=one*info.albedo},Sky)
end

function Sky:eye(position)
	self.origin=(position-self.center)*self.scale
	self.near=1-self.origin:Dot(self.origin)
end

function Sky:trace(world)
	local ray=(self.scale*world).Unit
	local origin=self.origin
	local a=origin:Dot(ray)
	local p=origin+ray*(math.sqrt(math.max(0,a*a+self.near))-a)
	local u=(11-atan2(p.Z,p.X)*12/pi)%24
	local v=asin(clamp(-p.Y,0,1))*24/pi
	local i,j=floor(u)%24,math.min(11,floor(v))
	for _=1,4 do
		local t=columns[i][j]
		local h=origin+ray*((t.d-origin:Dot(t.n))/ray:Dot(t.n))
		local f=(t.top-h.Y)*t.step
		local w=t.w+(t.h-t.w)*f
		local side=h:Dot(t.side)+.5*w
		if f>1.000001 and j<11 then j+=1
		elseif f<-.000001 and j>0 then j-=1
		elseif f>=-.000001 and side<-.000001 then i=(i-1)%24
		elseif f>=-.000001 and side>w+.000001 then i=(i+1)%24
		elseif f>=-.000001 then
			f=clamp(f,0,1)
			-- A pole has its own U halfway between its two neighbours.
			local x=if j==11 then side/t.w+f*.5
				elseif side<=f*t.h then side/t.h else f+(side-f*t.h)/t.w
			p,u,v=h,i+clamp(x,0,1),j+f
			break
		else break end
	end
	local tiling=self.info.tiles
	return u*tiling[1]/24,1-(.5+v/24)*tiling[2],-(p*self.scale).Unit,p
end

function Sky:shade(localRay,world,n)
	local pass,m=self.pass,self.m
	local v=-world.Unit
	local y=clamp(.5+projection*localRay.Y/math.max(.001,-localRay.Z),0,1)
	local base=m.lo+m.slope*y+one*(m.rim*Light.rim(v:Dot(n)))
	local a=Light.standard(pass.light,m,n,v,pass.sun,1,zero)
	local b=Light.standard(pass.light,m,n,v,pass.sun,1,self.lit)
	return base+a*(1-m.effect),base+b*(1-m.effect)
end
return Sky
