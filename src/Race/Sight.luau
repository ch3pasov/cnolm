-- The sight source retains its own projection for measurement and framing.
-- Cropping around the optical axis keeps the same focal length in pixels.
-- Composite places the rings in the live road view for the actual draw.
local Boost=if game then require(script.Parent.Boost) else require("./Boost")
local Sight={}

local function bound(point,aspect)
	-- Bounding spheres cover the scaled ring back, tip and outline at every roll.
	local depth=-point.Z-.87
	if depth<.1 then return math.huge end
	return math.max((math.abs(point.X)+.87)/aspect,math.abs(point.Y)+.87)/depth
end

function Sight.crop(camera,ray,field,aspect,last)
	local k=math.tan(math.rad(field*.5))
	local cf=camera:ToObjectSpace(ray)
	local p=cf.Position
	local v=cf.LookVector
	local a=bound(p+v*(Boost.near+.50),aspect)
	local b=bound(p+v*(Boost.far+.26),aspect)
	local extent=math.max(a,b)/k+.015
	local size=if extent<.5 then .5 elseif extent<.75 then .75 else 1
	-- Hysteresis avoids allocating render targets on alternating frames.
	if last and size<last and extent>size-.075 then size=last end
	return size,math.deg(2*math.atan(size*k))
end

return Sight
