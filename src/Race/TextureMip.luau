-- Unity's low quality preset selects mip 1 for scene materials.
-- Do the box filter at load time. Two packed channels per sum, with a
-- spare byte between channels to absorb carries and round independently.
local band,shr=bit32.band,bit32.rshift
local read,write=buffer.readu32,buffer.writeu32
local mask=0x00ff00ff
local function channels(a,b,c,d)
	local sum=band(a,mask)+band(b,mask)+band(c,mask)+band(d,mask)
	return band(shr(sum+0x00020002,2),mask)
end
return function(w,h,src)
	assert(buffer.len(src)==w*h*4)
	if w<128 or h<128 or w%2~=0 or h%2~=0 then return w,h,src end
	local dst=buffer.create(w*h)
	local stride,pos=w*4,0
	for y=0,h-1,2 do
		for x=0,w-1,2 do
			local k=stride*y+4*x
			local a,b=read(src,k),read(src,k+4)
			local c,d=read(src,k+stride),read(src,k+stride+4)
			local rb=channels(a,b,c,d)
			local ga=channels(shr(a,8),shr(b,8),shr(c,8),shr(d,8))
			write(dst,pos,rb+256*ga)
			pos+=4
		end
	end
	return w/2,h/2,dst
end
