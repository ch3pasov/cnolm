-- MiniVapeLounge's two metal sleeves are part of the room mesh, not
-- road tiles. Their inner rings are regular 20-gons, extruded along Z.
-- Use the actual panels for both the hull solver and CollisionCache.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local C=(CFrame or api.CFrame).new
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Contact=if game then require(script.Parent.Contact) else require("./Contact")
local Tube={}
local normals={}
for i=0,19 do
	local a=(i+.5)*math.pi/10
	normals[i+1]=V(math.sin(a),math.cos(a),0)
end
local apothem=1.2*math.cos(math.pi/20)
local edge=1.2*math.sin(math.pi/20)
local front,back=1.92453957,10.86925268
-- Preserve the diagonal of each quad. A vertex crossing the seam can
-- generate a third contact on the same polygon as the other two.
local vertices,faces={},{}
for i=0,19 do
	local a=i*math.pi/10
	local x,y=1.2*math.sin(a),-1.2*math.cos(a)
	vertices[i*2+1]=V(x,y,back)
	vertices[i*2+2]=V(x,y,front)
	local l,r=i*2+1,(i+1)%20*2+1
	for _,k in {l,l+1,r+1,l,r+1,r} do faces[#faces+1]=k end
end
local shell={{leaves={{center=V(0,0,(front+back)*.5),size=V(1.2,1.2,(back-front)*.5),
	vertices=vertices,faces=faces,start=1,stop=#faces}}}}
function Tube.new(door,id)
	local x=if id==1 then -3.92508054 else 3.85182738
	return {name="Tube"..id,cf=door*C(x,1.12416029,0)}
end
local function plane(v)
	local a=math.atan2(v.X,v.Y)
	local normal=normals[math.floor(a*(10/math.pi))%20+1]
	return normal,apothem-v:Dot(normal)
end
function Tube.query(tube,cf,weights,touches,hits)
	local localBody=tube.cf:ToObjectSpace(cf)
	if localBody.Z<front-1.75 or localBody.Z>back+3 then return false end
	for i,w in weights do
		local v=localBody*w.sensor
		local n,d=plane(v)
		local z=math.max(0,front-v.Z,v.Z-back)
		local x=math.max(0,math.abs(v.X*n.Y-v.Y*n.X)-edge)
		-- At the exit 40 triangles close the annulus between the
		-- 1.2 and 2.0 rings. A probe outside the inner wall can
		-- still touch the flat end face from beyond its lip.
		local cap=front-v.Z
		if cap>=0 and cap<.33 and d<=0 and n:Dot(v)<=2*math.cos(math.pi/20) then
			touches[i]=true
		elseif z*z+x*x+d*d<.33^2 then
			touches[i]=true
		elseif v.Z>=9.9 then
			-- At the entrance the lower probes still touch pCylinder1
			-- and the glass beneath it. Its outer edge is parallel to X
			-- along both ramps. A probe can reach the edge from below.
			local height=v.Y+1.12416029-.03042
			local reach=math.max(0,10.26276-v.Z)
			if reach*reach+height*height<.33^2 then touches[i]=true end
		end
	end
	if hits then
		local found={}
		Contact.scenery(shell,localBody,found)
		for _,h in found do
			h.point=tube.cf:VectorToWorldSpace(h.point)
			h.n=tube.cf:VectorToWorldSpace(h.n)
			h.face,h.ramp=nil,tube
			hits[#hits+1]=h
		end
	end
	return true
end
return Tube
