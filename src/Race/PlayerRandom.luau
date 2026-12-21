-- Random API used by the supplied Windows build. Each consumer owns its
-- stream so extra viewport redraws can't advance fracture or gameplay state.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local band,bxor,shl,shr=bit32.band,bit32.bxor,bit32.lshift,bit32.rshift
local bytes=buffer.create(4)
local function float(x)
	buffer.writef32(bytes,0,x)
	return buffer.readf32(bytes,0)
end
local Random={}
Random.__index=Random
local function expand(a)
	-- Split the 32-bit product to keep its low word intact in a double.
	return band(band(a,65535)*1812433253+shl(shr(a,16)*0x8965,16)+1,0xffffffff)
end

function Random.new(seed)
	local a=band(seed,0xffffffff)
	local b=expand(a)
	local c=expand(b)
	return setmetatable({a=a,b=b,c=c,d=expand(c)},Random)
end

function Random:seed()
	return if self.a>=0x80000000 then self.a-0x100000000 else self.a
end

local function advance(self)
	local t=bxor(self.a,shl(self.a,11))
	self.a,self.b,self.c,self.d=self.b,self.c,self.d,bxor(t,shr(t,8),self.d,shr(self.d,19))
end

function Random:discard(n)
	for i=1,n do advance(self) end
end

function Random:value()
	advance(self)
	return float(band(self.d,0x7fffff)/0x7fffff)
end

function Random:range(lo,hi)
	local u=self:value()
	return float(float(lo*u)+float(hi*float(1-u)))
end

-- All 3D results already have the Unity-to-Roblox Z reflection.
function Random:sphere()
	local z=self:range(-1,1)
	local a=self:range(0,6.2831854820251465)
	local r=float(math.sqrt(math.max(0,1-float(z*z))))
	return V(float(math.cos(a))*r,float(math.sin(a))*r,-z)
end

function Random:ball()
	local normal=self:sphere()
	return normal*float(self:value()^(1/3))
end

function Random:disk()
	local a=self:range(0,6.2831854820251465)
	local r=float(math.sqrt(self:range(0,1)))
	return V(float(math.cos(a))*r,float(math.sin(a))*r,0)
end
return Random
