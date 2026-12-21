-- The source uses a stencil pass. Render the far section from the live eye
-- onto the moving aperture, using the very same strip vertices as collision.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local data=if game then require(script.Parent.DancerData) else require("./DancerData")
local Window={}
Window.__index=Window
local abs,ceil,min,max=math.abs,math.ceil,math.min,math.max
local function xyz(v,i) return V(v[i],v[i+1],-v[i+2]) end
local aperture=data.aperture
local normal=xyz(aperture,7).Unit
local origin=xyz(aperture,1)+normal*.225
local right,down=xyz(aperture,4).Unit,xyz(aperture,10).Unit
local diameter=13.26697
local hues={
	{255,255,255},{51,35,97},{98,58,142},{81,81,155},
	{50,49,98},{80,70,177},{138,95,206},{107,90,189},
	{58,79,122},{28,49,90},{39,67,110},{235,227,255},
}
-- Draw the inner wall in the stencil pass. With a separate depth buffer
-- the solid, skinned torso would otherwise hide the back of the gold pipe.
-- The two cap planes and inner radius come from pCylinder1 and pPipe1.
local pipeDepth,pipeRadius=4.473,5.401
local wallStart=#hues+1
for j=0,64 do
	local t=j/64
	table.insert(hues,{math.floor(255-149*t),math.floor(24+231*t),math.floor(22-22*t)})
end
local columns={}
for _,v in data.columns do
	local p=xyz(v,1)
	local d=V(v[4]*.5,0,0)
	local h=V(0,v[5]*.5,0)
	table.insert(columns,{p+h-d,p+h+d,p-h-d,p-h+d})
end

-- Fill half-open scan-line spans so neighbouring triangles have no cracks.
local function triangle(self,a,b,c,k)
	if a.Y>b.Y then a,b=b,a end
	if a.Y>c.Y then a,c=c,a end
	if b.Y>c.Y then b,c=c,b end
	local n=self.n
	if c.Y<0 or a.Y>=n or min(a.X,b.X,c.X)>=n or max(a.X,b.X,c.X)<0 then return end
	local i=max(0,ceil(a.Y))
	local stop=min(n,ceil(c.Y))
	if i>=stop then return end
	local j=ceil(b.Y)
	local slope=(c.X-a.X)/(c.Y-a.Y)
	local top=(b.X-a.X)/max(.000001,b.Y-a.Y)
	local bottom=(c.X-b.X)/max(.000001,c.Y-b.Y)
	local pixels,row=self.pixels,self.rows[k]
	for y=i,stop-1 do
		local x1=ceil(a.X+(y-a.Y)*slope)
		local x2=ceil(if y<j then a.X+(y-a.Y)*top else b.X+(y-b.Y)*bottom)
		if x1>x2 then x1,x2=x2,x1 end
		x1,x2=max(0,x1),min(n,x2)
		if x2>x1 then buffer.copy(pixels,(y*n+x1)*4,row,0,(x2-x1)*4) end
	end
end
local function quad(self,a,b,c,d,k)
	triangle(self,a,b,c,k)
	triangle(self,b,c,d,k)
end

function Window.new(section,n)
	n=n or 232
	local rows={}
	for i,col in hues do
		local b=buffer.create(n*4)
		for x=0,n-1 do
			buffer.writeu32(b,x*4,col[1]+col[2]*256+col[3]*65536+4278190080)
		end
		rows[i]=b
	end
	return setmetatable({road=section,n=n,rows=rows,pixels=buffer.create(n*n*4),left={},right={}},Window)
end
local function lining(self,eye,origin,r,d,z0,x0,y0,cam)
	local n=self.n
	local scale=n/diameter
	local t=pipeDepth/(z0+pipeDepth)
	local cx,cy=n*.5+x0*scale*t,n*.5+y0*scale*t
	local reach=pipeRadius*scale*(1-t)
	local radius=pipeRadius*scale
	local slope=.5/math.tan(math.rad(cam.FieldOfView*.5))
	local axis=cam.CFrame.LookVector
	local up=cam.CFrame.UpVector
	local delta=origin-eye
	local function fill(y,x,stop)
		local first,last=max(0,ceil(x)),min(n,ceil(stop))
		if first>=last then return end
		local ray=delta+r*((first+last-n)*(.5/scale))+d*((y-n*.5)/scale)
		local level=.5+ray:Dot(up)*slope/max(.01,ray:Dot(axis))
		local row=self.rows[wallStart+math.clamp(math.floor(level*64+.5),0,64)]
		buffer.copy(self.pixels,(y*n+first)*4,row,0,(last-first)*4)
	end
	for y=max(0,ceil(n*.5-radius-1)),min(n-1,math.floor(n*.5+radius+1)) do
		local span=math.sqrt(max(0,(radius+1)^2-(y-n*.5)^2))
		local inner=math.sqrt(max(0,reach^2-(y-cy)^2))
		local left,right=n*.5-span,n*.5+span
		fill(y,left,min(right,cx-inner))
		fill(y,max(left,cx+inner),right)
	end
end
function Window:paint(eye,shift,cam)
	local n=self.n
	local o=shift*origin
	local r,d,f=shift:VectorToWorldSpace(right),shift:VectorToWorldSpace(down),shift:VectorToWorldSpace(normal)
	local view=eye-o
	local z0=view:Dot(f)
	if z0<.001 then return false end
	local x0=view:Dot(r)
	local y0=view:Dot(d)
	local scale=n/diameter
	local function project(point)
		local delta=point-eye
		local t=z0/max(.01,-delta:Dot(f))
		return V((x0+delta:Dot(r)*t)*scale+n*.5,(y0+delta:Dot(d)*t)*scale+n*.5,0)
	end
	for y=0,n-1 do buffer.copy(self.pixels,y*n*4,self.rows[1]) end
	for i,beam in columns do
		local a,b,c,e=project(beam[1]),project(beam[2]),project(beam[3]),project(beam[4])
		quad(self,a,b,c,e,if i%2==0 then 9 else 10)
	end
	local prev,nextRow=self.left,self.right
	local road=self.road
	for j=#road.strips,1,-1 do
		for i,v in road.strips[j].vertices do nextRow[i]=project(v) end
		if j<#road.strips then
			for i,pair in road.edges do
				local l,h=pair[1],pair[2]
				local a,b,c,e=prev[l],prev[h],nextRow[l],nextRow[h]
				-- Omit the back faces, just as in the main viewport.
				if (b-a):Cross(c-a).Z<=0 then continue end
				local face=if i==2 or i==11 or i==15 then 2+(j%2) else 4+i%4
				quad(self,a,b,c,e,face)
			end
		end
		prev,nextRow=nextRow,prev
	end
	-- Front cap of the three-lane road. The central trough is lower.
	local function lip(a,b,c,d,k) quad(self,prev[a],prev[b],prev[c],prev[d],k) end
	lip(1,3,6,5,8)
	lip(3,15,5,11,12)
	lip(15,16,11,13,8)
	if cam and z0<125 then lining(self,eye,o,r,d,z0,x0,y0,cam) end
	return true
end
function Window:draw(part,cam,dancer,force)
	local delta=part.Position-cam.CFrame.Position
	if delta:Dot(cam.CFrame.LookVector)<-7 or delta.Magnitude>500 then return end
	if delta.Magnitude>150 and math.abs(delta:Dot(cam.CFrame.UpVector))>delta.Magnitude*.6 then return end
	local step=if delta.Magnitude>150 then 8 elseif delta.Magnitude>45 then 4 else 2
	if not force and self.cycle==dancer and dancer.tick-self.tick<step then return end
	self.tick=dancer.tick
	self.cycle=dancer
	if not self.image then
		local image=game:GetService("AssetService"):CreateEditableImage({Size=Vector2.new(self.n,self.n)})
		if not image then return end
		self.image=image
		part.TextureContent=Content.fromObject(image)
	end
	if self:paint(cam.CFrame.Position,dancer.chest,cam) then
		self.image:WritePixelsBuffer(Vector2.zero,self.image.Size,self.pixels)
	end
end
function Window:destroy()
	if self.image then self.image:Destroy() self.image=nil end
end
return Window
