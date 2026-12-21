-- Directional shadow where the animated body meets the end of the steel
-- spline. Both cameras share this world-space result, even in the station.
local color=(if game then Color3 else require("@lune/roblox").Color3).new
local read=buffer.readu8
local Draw={}

local function rgb(data,i)
	return color(read(data,i)/63,read(data,i+1)/63,read(data,i+2)/63)
end

function Draw.pose(s,tick)
	local t=tick%s.frames
	if s.tick==t then return end
	s.tick=t
	local out,day,night=s.values,s.day,s.night
	local at=t*s.pitch
	local flags=0
	for i=1,#day do
		if (i-1)%8==0 then
			flags=read(s.bits,at)
			at+=1
		end
		out[i]=if bit32.band(flags,1)==0 then day[i] else night[i]
		flags=bit32.rshift(flags,1)
	end
	s.mesh:BatchSetValues(s.ids,out)
end

function Draw.bind(mesh,d,b,base)
	local spec=d.occlusion
	local count=spec.count
	local start=base+spec.at
	local bits=buffer.create(spec.pitch*spec.frames)
	buffer.copy(bits,0,b,start+5*count,buffer.len(bits))
	local s={mesh=mesh,frames=spec.frames,pitch=spec.pitch,bits=bits,
		ids=table.create(count),day=table.create(count),night=table.create(count),values=table.create(count)}
	-- EditableMesh may reorder every ID during conversion to FixedSize.
	-- Recover the one-based slot packed in the first two colour channels.
	local ids,values=mesh:GetColors(),{}
	local bySlot={}
	for i,id in ids do
		local tag=mesh:GetColor(id)
		local slot=math.round(255*tag.R)+256*math.round(255*tag.G)
		bySlot[slot]=i
		values[i]=rgb(b,d.rgb+3*(slot-1))
	end
	mesh:BatchSetValues(ids,values)
	for i=1,count do
		local slot=buffer.readu16(b,start+2*(i-1))+1
		local index=assert(bySlot[slot],"Missing road shadow colour")
		s.ids[i]=ids[index]
		s.day[i]=values[index]
		s.night[i]=rgb(b,start+2*count+3*(i-1))
	end
	Draw.pose(s,0)
	return s
end

return Draw
