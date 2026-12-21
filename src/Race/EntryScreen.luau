-- The entry phone and the goal use the same rippleSharp grid. Here its
-- moving normal also drives the original Standard reflection probe.
local api=if game then nil else require("@lune/roblox")
local Finish=if game then require(script.Parent.Finish) else require("./Finish")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local V=(Vector3 or api.Vector3).new
local rgb=(Color3 or api.Color3).new
local clamp=math.clamp
local Screen={}
Screen.__index=Screen
local count,stride=2074,34
local unit=.5482042
local rise=2*unit/500
local dx,dy=9*unit/33,16*unit/60

-- A diagonal from lower right to upper left spans each quad. The six
-- area-weighted face normals at an interior grid vertex share this stencil.
local function normal(z,i,left,right,down,up)
	local a,b,c,d=z[left],z[right],z[down],z[up]
	local e,f=z[up+left-i],z[down+right-i]
	local x=2*(b-a)+d-e+f-c
	local y=2*(d-c)+e-a+b-f
	return V(-x*(rise/(6*dx)),-y*(rise/(6*dy)),-1).Unit
end

local function index(cf,point)
	local q=cf:VectorToObjectSpace(point)
	local x=math.round(16.5+q.X/dx)
	local y=math.round(30+q.Y/dy)
	assert(x>=0 and x<=33 and y>=0 and y<=60,"128xplane coordinates")
	return 1+x+y*stride
end

function Screen.bind(paint,mesh,part)
	local phone=paint.phone
	local basis=phone.Rotation
	local shape,base,keys,serial,inks={},{},{},{},{}
	local origin=part.center
	for i,p in part.points do serial[i]=index(basis,p) end
	for _,key in mesh:GetColors() do
		local tag=mesh:GetColor(key)
		local i=math.round(tag.R*255)+math.round(tag.G*255)*256
		if i~=0 then inks[serial[i]]=key end
	end
	for _,key in mesh:GetVertices() do
		local p=mesh:GetPosition(key)
		local i=index(basis,p)
		assert(not keys[i] and inks[i],"128xplane mapping")
		local x,y=(i-1)%stride,math.floor((i-1)/stride)
		shape[i]={
			if x==0 then i else i-1,if x==33 then i else i+1,
			if y==0 then i else i-stride,if y==60 then i else i+stride,
		}
		keys[i],base[i]=key,p
	end
	assert(#keys==count and #inks==count)
	local k=paint.ambient+paint.lamp*math.max(0,paint.sun.Y)
	local ratio=V(1/math.sqrt(k.X),1/math.sqrt(k.Y),1/math.sqrt(k.Z))
	return setmetatable({mesh=mesh,field=Finish.grid(),keys=keys,base=base,
		inks=inks,origin=origin-phone.Position,ratio=ratio,paint=paint,
		normalFrame=paint.basis*basis,forward=basis.LookVector,shape=shape,
		xyz=table.create(count),tints=table.create(count)},Screen)
end
function Screen:update(eye,scale,tick,force)
	if tick>132 or scale<.001 then return end
	if self.tick==tick and not force then return end
	self.tick=tick
	if tick<self.field.frames-1 then self.field=Finish.grid() end
	local z=Finish.entry(self.field,tick)
	local xyz,tints,base=self.xyz,self.tints,self.base
	local paint=self.paint
	local offset=eye.Position-paint.phone.Position
	local model,light,sun=paint.materials.tinderCap,paint.light,paint.sun
	local forward,frame=self.forward,self.normalFrame
	local origin,ratio=self.origin,self.ratio
	local basis=paint.basis
	for i,q in self.shape do
		local p=base[i]+forward*(z[i]*rise)
		xyz[i]=p
		local n=frame:VectorToWorldSpace(normal(z,i,q[1],q[2],q[3],q[4]))
		local view=basis:VectorToWorldSpace((offset-(origin+p)*scale).Unit)
		-- _EmissionMap and _MainTex refer to the same image.
		local c=Light.standard(light,model,n,view,sun,1)*ratio
		tints[i]=rgb(clamp(c.X,0,1),clamp(c.Y,0,1),clamp(c.Z,0,1))
	end
	self.mesh:BatchSetValues(self.keys,xyz)
	self.mesh:BatchSetValues(self.inks,tints)
end
return Screen
