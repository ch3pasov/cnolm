-- FastHull stores public Vector3 components and dot products as floats.
-- Retain the unrounded intermediate products until the source operation
-- returns. Rounding one vertex early can flip an ear on a flat cut face.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local bytes=buffer.create(4)
local function single(x)
	buffer.writef32(bytes,0,x)
	return buffer.readf32(bytes,0)
end
local Cut={}
function Cut.side(a,b)
	return single(a.X*b.X+a.Z*b.Z+a.Y*b.Y)
end
function Cut.cross(a,b)
	return V(a.Y*b.Z-a.Z*b.Y,a.Z*b.X-a.X*b.Z,a.X*b.Y-a.Y*b.X)
end
function Cut.blend(a,b,t)
	-- Assign one component at a time. Constructing (b-a) as a Vector3
	-- first rounds that intermediate and can change the next split.
	t=single(t)
	return V(a.X+(b.X-a.X)*t,a.Y+(b.Y-a.Y)*t,a.Z+(b.Z-a.Z)*t)
end
return Cut
