-- Shortest-arc rotations as measured in the Windows player.
-- Quaternion.Lerp normalizes the chord. Its Slerp also uses that chord
-- when dot(a,b) > .95. Replacing both by CFrame:Lerp shifts the path
-- through a corner and the camera when leaving the lounge.
local api=if game then nil else require("@lune/roblox")
local CF=CFrame or api.CFrame
local Rotation={}
local function blend(a,b,k,spherical)
	if k<=0 then return a elseif k>=1 then return b end
	-- Relative quaternion in a's basis, with nonnegative w.
	local d=a.Rotation:ToObjectSpace(b.Rotation)
	local i,j,m=d.XVector,d.YVector,d.ZVector
	local c=.5*math.sqrt(math.max(0,1+i.X+j.Y+m.Z))
	if spherical and c<=.95 then return a:Lerp(b,k) end
	if c<.001 then
		local axis,angle=d:ToAxisAngle()
		if angle>math.pi then axis,angle=-axis,2*math.pi-angle end
		local v=2*math.atan2(k*math.sin(angle*.5),1+k*(math.cos(angle*.5)-1))
		return (a.Rotation*CF.fromAxisAngle(axis,v)):Orthonormalize()+a.Position:Lerp(b.Position,k)
	end
	local t=k/(4*c)
	local x,y,z,w=(j.Z-m.Y)*t,(m.X-i.Z)*t,(i.Y-j.X)*t,1+(c-1)*k
	local h=1/math.sqrt(x*x+y*y+z*z+w*w)
	return (a.Rotation*CF.new(0,0,0,x*h,y*h,z*h,w*h)):Orthonormalize()+a.Position:Lerp(b.Position,k)
end
function Rotation.linear(a,b,k)
	return blend(a,b,k,false)
end
function Rotation.spherical(a,b,k)
	return blend(a,b,k,true)
end
return Rotation
