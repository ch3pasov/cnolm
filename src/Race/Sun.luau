-- A shadow ray for a moving point in the same geometry used by the
-- course light bake. The GPU in a ViewportFrame has no shadow pass.
local Vector=if game then Vector3 else require("@lune/roblox").Vector3
local V=Vector.new
local u16,u32,f32=buffer.readu16,buffer.readu32,buffer.readf32
local Sun={}
function Sun.bind(stream,start,info)
	local offset,size,n,basis,origin,gain=unpack(info)
	local data=buffer.create(n+size)
	buffer.copy(data,0,stream,start+offset,size+n)
	local function col(j) return V(basis[j],basis[j+1],basis[j+2]) end
	return {data=data,u=col(1),v=col(4),sun=col(7),base=size,last=size+n,
		o=V(unpack(origin)),s=V(unpack(gain))}
end

function Sun.visible(map,pos,bias)
	if not map then return 1 end
	local x=pos:Dot(map.u)
	local y=pos:Dot(map.v)
	local z=pos:Dot(map.sun)+(bias or .095)
	local origin,scale=map.o,map.s
	local u=(x-origin.X)*scale.X+2
	local v=(y-origin.Y)*scale.Y+2
	local depth=(z-origin.Z)*scale.Z+2
	local data,base,top=map.data,map.base,map.last
	local cursor=base
	while cursor<top do
		if depth>=u16(data,cursor+8) or u<u16(data,cursor) or v<u16(data,cursor+2)
			or u>u16(data,cursor+4) or v>u16(data,cursor+6) then
			cursor=base+u32(data,cursor+12)
			continue
		end
		local n=u16(data,cursor+10)
		cursor+=16
		for j=1,n do
			local a=u16(data,cursor)*12
			local b=u16(data,cursor+2)*12
			local c=u16(data,cursor+4)*12
			cursor+=6
			local ax,ay=f32(data,a),f32(data,a+4)
			local dx,dy=x-ax,y-ay
			local bx,by=f32(data,b)-ax,f32(data,b+4)-ay
			local t=bx*dy-by*dx
			if t<0 then continue end
			local cx,cy=f32(data,c)-ax,f32(data,c+4)-ay
			local s=dx*cy-dy*cx
			if s<0 then continue end
			local det=bx*cy-by*cx
			if t+s>det then continue end
			local az=f32(data,a+8)
			if (az-z)*det+(f32(data,b+8)-az)*s+(f32(data,c+8)-az)*t>0 then return 0 end
		end
	end
	return 1
end
return Sun
