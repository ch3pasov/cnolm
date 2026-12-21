-- Quantized, rigid bone poses captured in the character's local space.
-- Interpolate rotations as quaternions. No per-frame vertex transfers.
local api=if game then nil else require("@lune/roblox")
local C=(CFrame or api.CFrame).new
local V=(Vector3 or api.Vector3).new
local Clip={}
Clip.__index=Clip

function Clip.new(info,stream)
	local size=info.width*14*info.count
	assert(buffer.len(stream)==size+(if info.markers then info.count*12 else 0),"Incomplete pose track")
	return setmetatable({info=info,raw=stream,size=size,cache={}},Clip)
end
function Clip:frame(index)
	local cached=self.cache[index]
	if cached then return cached end
	local i,b=self.info,self.raw
	local read=buffer.readi16
	local k=(index-1)*i.width*14
	local step=i.step
	local pose=table.create(i.width)
	for j=1,i.width do
		local x,y,z,w=read(b,k+6),read(b,k+8),read(b,k+10),read(b,k+12)
		local f=1/math.sqrt(x*x+y*y+z*z+w*w)
		pose[j]=C(read(b,k)*step,read(b,k+2)*step,read(b,k+4)*step,x*f,y*f,z*f,w*f)
		k+=14
	end
	self.cache[index]=pose
	return pose
end
function Clip:pair(t,loop)
	local info=self.info
	local time=if loop then t%info.duration else math.clamp(t,0,info.duration)
	local u=math.clamp(time/info.duration,0,1)*(info.count-1)
	local a=math.min(info.count-2,math.floor(u))
	return a+1,u-a
end
function Clip:marker(t)
	local i,k=self:pair(t,false)
	local b=self.raw
	local p=self.size+12*(i-1)
	local read=buffer.readf32
	local a=V(read(b,p),read(b,p+4),read(b,p+8))
	local z=V(read(b,p+12),read(b,p+16),read(b,p+20))
	return a:Lerp(z,k)
end
function Clip:sample(t,loop,out,remap)
	local i,k=self:pair(t,loop)
	local a,b=self:frame(i),self:frame(i+1)
	if remap then
		for n,j in remap do out[n]=a[j]:Lerp(b[j],k) end
	else
		for n,cf in a do out[n]=cf:Lerp(b[n],k) end
	end
	return out
end
return Clip
