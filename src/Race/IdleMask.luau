-- A Rest loop has 500 poses. Use the same projected spans as
-- GroundShadow and CounterLight at the three authored spawn positions.
-- Deforming bodies, fragments and every non-idle pose remain live.
local Idle={}
Idle.__index=Idle
local read,fill=buffer.readu32,buffer.fill
local band,shift=bit32.band,bit32.rshift
local min,max=math.min,math.max
function Idle.decode(data)
	assert(buffer.readstring(data,0,4)=="SHD1","unknown lounge shadow format")
	local n=buffer.readu16(data,4)
	assert(n>0 and buffer.readu8(data,6)==3 and buffer.readu8(data,7)==4)
	assert(read(data,8)==12+n*48 and read(data,8+n*48)==buffer.len(data))
	return setmetatable({data=data,period=n},Idle)
end
local shared
function Idle.load()
	if not shared then
		local file=script.Parent:FindFirstChild("IdleShadows")
		if not file then return end
		local e=game:GetService("EncodingService")
		local source=e:Base64Decode(buffer.fromstring(file.Value))
		shared=Idle.decode(e:DecompressBuffer(source,Enum.CompressionAlgorithm.Zstd))
	end
	return shared
end
function Idle:slot(id,t)
	return 8+((id-1)*self.period+t%self.period)*16
end
function Idle:apply(slot,r)
	local data=self.data
	local w,mask,lo,hi=r.w,r.mask,r.lo,r.hi
	for i=read(data,slot),read(data,slot+4)-4,4 do
		local span=read(data,i)
		local x=band(span,1023)
		local y=band(shift(span,10),1023)
		local length=shift(span,20)
		fill(mask,y*w+x,1,length)
		local j=y+1
		lo[j]=min(lo[j],x)
		hi[j]=max(hi[j],x+length-1)
	end
end
return Idle
