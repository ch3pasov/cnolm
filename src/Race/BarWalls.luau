-- The marble tile pass keeps its baked NormalMap response. Its second
-- pass and the untextured parts of the room sample the moving screen ramp.
local api=if game then nil else require("@lune/roblox")
local Light=if game then require(script.Parent.StandardCool) else require("./StandardCool")
local V=(Vector3 or api.Vector3).new
local color=(Color3 or api.Color3).new
local one=V(1,1,1)
local proj=.5/math.tan(math.rad(25))
local max,clamp=math.max,math.clamp
local Wall={}
Wall.__index=Wall
local bands=5

function Wall.new(data)
	local self=setmetatable({surfaces={},materials={},slot=1,eyes={},batches={}},Wall)
	for i=1,bands do self.surfaces[i]={} end
	for name,row in data.tones do
		local m=Light.material(row)
		m.ramp=row[10]
		self.materials[name]=m
	end
	return self
end

function Wall:bind(mesh,surface)
	local k=surface.kind
	local tint=k=="WallTone"
	local material=self.materials[if tint then "vapeLoungeBackWall" else k]
	local batch={mesh=mesh,ids={},values={}}
	table.insert(self.batches,batch)
	for i,id in mesh:GetColors() do
		local serial=mesh:GetColor(id)
		local n=math.round(serial.R*255)+256*math.round(serial.G*255)
		if n==0 then continue end
		local entry={point=surface.center+surface.points[n],normal=surface.normal[n],material=material,
			tint=tint,batch=batch,id=id,radius=surface.reach[n]+.075}
		if not tint then
			entry.occlusion=buffer.readu8(surface.raw,surface.direct+n-1)
			if k=="vapeLoungeBackWall" or k=="brickWall" then entry.occlusion=0 end
		end
		table.insert(self.surfaces[i%bands+1],entry)
	end
end

local function shade(pass,item,view,g)
	local m=item.material
	local ink=m.lo+m.slope*g
	if item.tint then return ink/.8 end
	local n=item.normal
	local lit=ink
	if m.effect<1 then
		lit+=Light.standard(pass.light,m,n,view,pass.sun,item.occlusion)*(1-m.effect)
	end
	local nv=n:Dot(view)
	if nv<.3 then lit+=one*(m.rim*Light.rim(nv)) end
	if not item.rays then item.rays=pass:fixedLamps(item.point,n) end
	return lit+pass:fixedFill(item.rays,view,m,n)
end
function Wall:update(pass,eye,all,reduced)
	local pos,up,forward=eye.Position,eye.UpVector,eye.LookVector
	local right=eye.RightVector
	local x,y=pass.width or math.huge,.5/proj
	local normX,normY=math.sqrt(1+x*x),math.sqrt(1+y*y)
	-- In the lower preset, a fast pan covers every band in two frames.
	-- The first frame of a new view always has the entire room ready.
	local span=if not all then 1 elseif reduced then 3 else bands
	for i,group in self.surfaces do
		if (i-self.slot)%bands>=span then continue end
		local last=self.eyes[i]
		if not all and last and (last.Position-pos).Magnitude<.012 and up:Dot(last.UpVector)>.99999
				and forward:Dot(last.LookVector)>.99999 then continue end
		self.eyes[i]=eye
		for _,item in group do
			local delta=pos-item.point
			local z=-forward:Dot(delta)
			local dy=up:Dot(delta)
			-- Refresh any triangle that can reach a clipping plane, including
			-- vertices that are themselves behind the eye.
			if item.last then
				local r=item.radius
				if z< -r or math.abs(dy)>y*z+normY*r or math.abs(right:Dot(delta))>x*z+normX*r then continue end
			end
			local g=clamp(.5-proj*dy/max(z,.001),0,1)
			local c=shade(pass,item,if delta.Magnitude>.001 then delta.Unit else -forward,g)
			c=if pass.channels then V(pass.channels(c.X,c.Y,c.Z,pass.signalQ))
				else V(clamp(c.X,0,1),clamp(c.Y,0,1),clamp(c.Z,0,1))
			if not item.last or (item.last-c).Magnitude>.005 then
				local queue=item.batch
				local j=#queue.ids+1
				queue.ids[j]=item.id
				queue.values[j]=color(c.X,c.Y,c.Z)
				item.last=c
			end
		end
	end
	for _,q in self.batches do
		if #q.ids>0 then
			q.mesh:BatchSetValues(q.ids,q.values)
			table.clear(q.ids)
			table.clear(q.values)
		end
	end
	self.slot=(self.slot-1+span)%bands+1
end
return Wall
