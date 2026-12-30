-- The metal roads repeat up to 150 diamonds across the surface. The
-- exported D3D material has mipmaps. The live editable normal and
-- occlusion maps in a Roblox viewport need their own prefilter.
local Steel={}
local floor,min,max=math.floor,math.min,math.max
local band,shr=bit32.band,bit32.rshift
local read,write=buffer.readu32,buffer.writeu32
local mask=0x00ff00ff
local function mix(a,b)
	return band(shr(band(a,mask)+band(b,mask)+0x10001,1),mask)
end
-- Box average in tangent space. Do not mix stripes or neighbouring
-- periods. The colour map contains black ink over the vertex lighting.
local function half(buf,w,h,vertical)
	local step=if vertical then w*4 else 4
	local dst=buffer.create(w*h*2)
	local at=0
	for start=0,w*h*4-1,step*2 do
		for k=start,start+step-1,4 do
			local a,b=read(buf,k),read(buf,k+step)
			write(dst,at,mix(a,b)+256*mix(shr(a,8),shr(b,8)))
			at+=4
		end
	end
	return dst
end
local function gray(buf,w,h,light,dark)
	if light==1 and dark==1 then return end
	for i=3,w*h*4-1,4 do
		local gain=if i<w*h*2 then dark else light
		local radiance=255-buffer.readu8(buf,i)
		buffer.writeu8(buf,i,255-math.min(255,math.round(radiance*gain)))
	end
end
-- Only the short dimension of a face needs to fit inside one period
-- of the packed texture. U is narrow on the bridge and V on the bowl.
-- Each row below lists width, height, changeover distance and stripe
-- compensation after the normal map loses its sharp glints.
local function layout(key,vertical,repeats,levels)
	local w,h=0,0
	for _,l in levels do
		l.start=if vertical then h else w
		w=if vertical then max(w,l[1]) else w+repeats*l[1]
		h=if vertical then h+repeats*l[2] else max(h,l[2])
	end
	assert(w<=1024 and h<=1024)
	return {key=key,vertical=vertical,repeats=repeats,w=w,h=h,levels=levels}
end
local narrow=layout("Bridge",false,10,{
	{32,256,10,1,1},{16,128,13,1.03,.99},{8,64,17,1.13,1},
	{4,32,39,1.27,1.01},{4,16,math.huge,1.12,.90},
})
-- The upper deck blocks the key light. The colour stored in the mesh
-- already accounts for that shadow, but a second directional highlight
-- in the live slope map can still light every ridge on the underside.
-- Keep two shadow samples in the same material. The ceiling sees the
-- cool ambient light, while the strip beneath it is in cast shadow.
narrow.indirect={8,64,start=narrow.w}
narrow.w+=narrow.repeats*narrow.indirect[1]
narrow.ceiling={8,64,start=narrow.w}
narrow.w+=narrow.repeats*narrow.ceiling[1]
local wide=layout("Slope",false,23,{
	{16,128,10,1,1},{8,128,13,1.03,.99},{8,64,17,1.13,1},
	{4,32,39,1.27,1.01},{2,16,math.huge,1.12,.90},
})
local bowl=layout("Bowl",true,7,{
	{32,64,13,1,1},{16,32,20,1.08,1},{8,32,27,1.18,.99},{4,16,math.huge,1.29,.97},
})
local slime=layout("Slime",false,1,{{4,64,math.huge,1.01,1.09}})
-- Snake City's two long twists stretch a diamond over much more
-- surface (about 1.5 and 2.8 U repeats per unit, versus 7–17 elsewhere).
-- A second fixed map keeps the pattern visible there. Filtering the
-- tighter bends this way makes their distant highlights shimmer.
local twist=layout("SlimeTwist",false,1,{{8,128,math.huge,1.01,1.09}})
local goth={Road1=bowl,Road2=wide,Road3=narrow}
function Steel.layout(level,group,name)
	if level==5 and name=="TrackMatGoth" then return goth[group] end
	if level==6 and name=="TrackMatSlime" then
		return if group=="Road2" or group=="Road7" then twist else slime
	end
	return nil
end
local function stamp(dst,desc,src,l)
	local w,h=l[1],l[2]
	if desc.vertical then
		local bytes=desc.w*4
		local offset=l.start*bytes
		for y=0,h-1 do
			for x=0,desc.w-1 do
				local px=floor((x+.5)*w/desc.w)
				write(dst,offset+(y*desc.w+x)*4,read(src,(y*w+px)*4))
			end
		end
		for n=1,desc.repeats-1 do
			buffer.copy(dst,offset+n*bytes*h,dst,offset,bytes*h)
		end
	else
		for y=0,desc.h-1 do
			local py=floor((y+.5)*h/desc.h)
			local start=(y*desc.w+l.start)*4
			for n=0,desc.repeats-1 do
				buffer.copy(dst,start+n*w*4,src,py*w*4,w*4)
			end
		end
	end
end
local function indirect(l,raw,isInk,ceiling)
	local dst=buffer.create(buffer.len(raw))
	if isInk then
		local detail=if ceiling then .57 else .30
		for j=0,1 do
			local first=j*l[1]*l[2]*2+3
			local last=first+l[1]*l[2]*2-1
			local sum=0
			for i=first,last,4 do sum+=buffer.readu8(raw,i) end
			local avg=sum*2/(l[1]*l[2])
			local gain=if ceiling then (if j==0 then 1.40 else 1.16) else (if j==0 then .92 else .76)
			for i=first,last,4 do
				local a=avg+detail*(buffer.readu8(raw,i)-avg)
				buffer.writeu8(dst,i,255-min(255,math.round((255-a)*gain)))
			end
		end
	else
		local slope=if ceiling then .617 else .22
		for i=0,buffer.len(dst)-1,4 do
			for d=0,1 do
				buffer.writeu8(dst,i+d,math.round(127.5+slope*(buffer.readu8(raw,i+d)-127.5)))
			end
			buffer.writeu16(dst,i+2,65535)
		end
	end
	return dst
end
function Steel.filter(desc,raw,isInk)
	assert(buffer.len(raw)==64*512*4)
	local result=buffer.create(desc.w*desc.h*4)
	local w,h=64,512
	for _,l in desc.levels do
		while w>l[1] do raw=half(raw,w,h,false) w/=2 end
		while h>l[2] do raw=half(raw,w,h,true) h/=2 end
		if desc.indirect and w==desc.indirect[1] and h==desc.indirect[2] then
			stamp(result,desc,indirect(desc.indirect,raw,isInk,false),desc.indirect)
			stamp(result,desc,indirect(desc.ceiling,raw,isInk,true),desc.ceiling)
		end
		if isInk and (l[4]~=1 or l[5]~=1) then
			local adjusted=buffer.create(w*h*4)
			buffer.copy(adjusted,0,raw)
			gray(adjusted,w,h,l[4],l[5])
			stamp(result,desc,adjusted,l)
		else
			stamp(result,desc,raw,l)
		end
	end
	return result
end
return Steel
