-- Local directional shadows for the two-sided collectible discs. The surface
-- is static, so find its tangent plane once per prop, outside the render loop.
local Road=if game then require(script.Parent.Road) else require("./Road")
local CF=if game then CFrame else require("@lune/roblox").CFrame
local V=if game then Vector3 else require("@lune/roblox").Vector3
local Shadow={}

function Shadow.receiver(road,item,light)
	local center=item.cf.Position+item.cf.UpVector*item.size.Y
	local frame=road:at(item.s)
	local drop=center
	local point,up
	for _=1,3 do
		local x=(drop-frame.p):Dot(frame.r)
		if not frame.solid or math.abs(x)>frame.width or frame.chunk.id~=item.chunk then return end
		local actual
		point,up,actual=Road.surface(frame,x)
		if not actual or light:Dot(up)>-.18 then return end
		local distance=(point-center):Dot(up)/light:Dot(up)
		if distance<0 or distance>6 then return end
		drop=center+light*distance
		if (point-drop).Magnitude<.045 then break end
		frame=road:nearest(drop,frame.index)
	end
	if (point-drop).Magnitude>.22 then return end
	return {sun=light/light:Dot(up),point=point,up=up,radius=item.size*.75}
end

function Shadow.project(plane,cf,scale)
	local n,sun=plane.up,plane.sun
	local radius=plane.radius*(scale or 1)
	local center=cf.Position+cf.UpVector*(radius.Y/.75)
	local origin=center+sun*(plane.point-center):Dot(n)
	local r,u=cf.RightVector,cf.UpVector
	local a=(r-sun*r:Dot(n))*radius.X
	local b=(u-sun*u:Dot(n))*radius.Y
	-- Rotate the original circle basis into the principal axes of its
	-- projected ellipse. A small lower bound accounts for the metal rim.
	local theta=.5*math.atan2(2*a:Dot(b),a:Dot(a)-b:Dot(b))
	local x=a*math.cos(theta)+b*math.sin(theta)
	local y=b*math.cos(theta)-a*math.sin(theta)
	local dir=x.Unit
	return CF.fromMatrix(origin+n*.022,n,dir,n:Cross(dir)),
		V.new(.009,math.clamp(x.Magnitude*2,.10*math.min(1,scale or 1),3.4),math.clamp(y.Magnitude*2,.10*math.min(1,scale or 1),3.4))
end

return Shadow
