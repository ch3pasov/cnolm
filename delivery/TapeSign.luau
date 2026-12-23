-- The Tape Beyond, set once in the Roblox server's copy of the lounge.
-- A standalone script T needs a continuous swash. The T in "The" shares
-- a loop with its h, so that pair cannot be used as a single letter.
local function stroke(lines,x0,y0,x1,y1,x2,y2,x3,y3)
	local x,y=x0,y0
	for i=1,10 do
		local t=i/10
		local u=1-t
		local px=u*u*u*x0+3*u*t*(u*x1+t*x2)+t*t*t*x3
		local py=u*u*u*y0+3*u*t*(u*y1+t*y2)+t*t*t*y3
		local vx,vy=px-x,py-y
		table.insert(lines,{x,y,vx,vy,1/(vx*vx+vy*vy)})
		x,y=px,py
	end
end

local function distance(lines,x,y)
	local best=100
	for i=1,#lines do
		local segment=lines[i]
		local a,b=x-segment[1],y-segment[2]
		local vx,vy=segment[3],segment[4]
		local f=math.clamp((vx*a+vy*b)*segment[5],0,1)
		local dx,dy=a-vx*f,b-vy*f
		best=math.min(best,dx*dx+dy*dy)
	end
	return math.sqrt(best)
end

return function(pixels)
	assert(buffer.len(pixels)==512*256*4,"Unexpected lounge sign size")
	local lines={}
	stroke(lines,123,115,131,99,166,121,179,105)
	stroke(lines,156,111,148,119,138,149,125,149)
	stroke(lines,125,149,120,149,117,146,119,142)
	local read=buffer.readu8
	local core={174,124,132}
	local glow={40,24,44}
	for y=97,157 do
		-- Follow the left stroke of the 'a' and preserve its bloom.
		local edge=math.clamp(163+(135-y)*.75,159,180)
		for x=110,185 do
			local d=distance(lines,x,y)
			local tube=math.clamp(1.04-d,0,1)
			local halo=math.exp(-d*d/19)
			local keep=math.clamp((x-edge)*.45+.58,0,1)
			local point=4*(y*512+x)
			for c=0,2 do
				local base=read(pixels,x*4+c)
				local existing=(read(pixels,point+c)-base)*keep
				local light=core[1+c]*tube+glow[1+c]*halo
				buffer.writeu8(pixels,point+c,math.min(255,math.round(base+math.max(existing,light))))
			end
		end
	end
end
