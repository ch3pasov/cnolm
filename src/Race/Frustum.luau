-- Conservative culling for scenery copies. Sizes are world-space AABBs
-- enclosing all eight corners. Test a supporting corner of the whole box
-- against each camera plane. A centre test cuts off banks on sharp turns.
local Frustum={}
Frustum.__index=Frustum
local V=(Vector3 or require("@lune/roblox").Vector3).new
local abs=math.abs
local padding=V(.65,.65,.65)
local function extent(a)
	return V(abs(a.X),abs(a.Y),abs(a.Z))
end
function Frustum.new()
	return setmetatable({open=true},Frustum)
end
function Frustum.bounds(cf,size,box)
	box=box or {}
	box.cf,box.size=cf,size
	box.pos=cf.Position
	box.radius=(extent(cf.RightVector)*size.X+extent(cf.UpVector)*size.Y+extent(cf.LookVector)*size.Z)*.5+padding
	return box
end
function Frustum:fit(eye,tangent,width,height,portion)
	self.open=width<=1 or height<=1 or tangent<=0 or portion<=0
	if self.open then return end
	local x,y,z=eye.RightVector,eye.UpVector,eye.LookVector
	local h=tangent*width/height
	local v=tangent
	self.x,self.y,self.z=x,y,z
	self.h,self.v=h,v
	-- Extra margins must only add coverage. Rotating a clipping
	-- plane instead can remove a long box that straddles the eye.
	-- Bound the overscan from the box's furthest positive depth.
	self.dx,self.dy=h*.075,v*(1.075/portion-1)
	self.back=extent(z)
	self.left,self.right=extent(z*h+x),extent(z*h-x)
	self.low,self.high=extent(z*v+y),extent(z*v-y)
end
function Frustum:sees(point,radius)
	if self.open then return true end
	local depth=point:Dot(self.z)
	local far=depth+radius:Dot(self.back)
	if far<0 then return false end
	local x=point:Dot(self.x)
	local width=depth*self.h+far*self.dx
	if x>width+radius:Dot(self.right) or -x>width+radius:Dot(self.left) then return false end
	local y=point:Dot(self.y)
	local height=depth*self.v+far*self.dy
	return y<=height+radius:Dot(self.high) and -y<=height+radius:Dot(self.low)
end
return Frustum
