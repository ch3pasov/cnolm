-- The final spline and its 32 supports use TrackMatTile_Yellow 1,
-- a Standard/Cool material with a different ramp from the dancer.
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local R=if not game then require("@lune/roblox") else nil
local Vec=if game then Vector3 else R.Vector3
local V,white=Vec.new,Vec.one
local color=(if game then Color3 else R.Color3).new
local clamp,max,min=math.clamp,math.max,math.min
local Marble={}
local tile=Light.material({.15,0,.35,{1,1,1},{1,1,1},{0,0,0},0,{0,0,0},1})

-- whiteblack is bilinear, 128x128 and repeats in both axes. The first
-- half in UV space is black. The shader uses the distance from white.
function Marble.ramp(d)
	local u=(d/.6)%1
	local v=clamp(min(max(-u,u-.5),1-u)*128+.5,0,1)
	return max(0,1-1.7320508075688772*(1-v))
end
-- At D=0 the bilinear tap straddles the wrap seam. Its value of
-- .5 still contributes 1-sqrt(3)/2 of the projected gradient. The
-- ramp and rim are additions, not part of the colour of the marble.
local strip=V(1/.855,1/.832,1/.724)
local support=white*(1/.958)
local shaded=Marble.ramp(0)
function Marble.shade(light,n,eye,sun,height,pass)
	local edge=n:Dot(eye)
	local rim=if edge<.3 then tile.rim*Light.rim(edge) else 0
	if pass==0 then
		local base=tile.diffuse*(light.a+(light.b+light.c*n.Y)*n.Y)
		return base*(1-shaded)+strip*(shaded*height+rim)
	end
	local d=Light.diffuse(n:Dot(sun),edge,clamp(eye:Dot(sun),-1,1),.85)
	local w=Marble.ramp(d)
	local add=support*(w*height+rim)
	return if w==1 then add else Light.standard(light,tile,n,eye,sun,1)*(1-w)+add
end
local function point(b,k)
	local r=buffer.readf32
	return V(r(b,k),r(b,k+4),r(b,k+8))
end
local function normal(b,k)
	local r=buffer.readi8
	return V(r(b,k),r(b,k+1),r(b,k+2)).Unit
end
function Marble.bind(mesh,part,d,b,env)
	local s={mesh=mesh,ids={},vertices={},normals={},pass=if d.marble=="chamber" then 0 else 1,colors={},light=env.sky,gain=env.gain}
	for i,id in mesh:GetColors() do
		local c=mesh:GetColor(id)
		local slot=math.round(255*c.R)+math.round(255*c.G)*256-1
		s.ids[i]=id
		s.vertices[i]=point(b,d.offset+20*slot)+part.Position
		s.normals[i]=normal(b,d.normals+3*slot)
	end
	return s
end
function Marble.draw(layers,cam,sun,tick,force)
	if not layers then return end
	local cf=cam.CFrame
	local eye,axis,up=cf.Position,cf.LookVector,cf.UpVector
	local slope=.5/math.tan(math.rad(cam.FieldOfView)*.5)
	for _,s in layers do
		if not force and tick==s.tick and s.cam==cf then continue end
		s.cam,s.tick=cf,tick
		local colors=s.colors
		for i,p in s.vertices do
			local q=p-eye
			local z=q:Dot(axis)
			if z< -16 and colors[i] then continue end
			local h=clamp(.5+q:Dot(up)*slope/max(.01,z),0,1)
			local v=if q:Dot(q)<1e-10 then -axis else -q.Unit
			local n=s.normals[i]
			local pass=s.pass
			local rgb=Marble.shade(s.light,n,v,sun,h,pass)*s.gain
			colors[i]=color(clamp(rgb.X,0,1),clamp(rgb.Y,0,1),clamp(rgb.Z,0,1))
		end
		s.mesh:BatchSetValues(s.ids,colors)
	end
end
return Marble
