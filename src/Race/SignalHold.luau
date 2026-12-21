-- postVHSPro_First repeats a line of the picture as well as its noise.
-- The lounge only needs the visible phone and its foreground mask.
-- Repeating the room as well would obscure faces during a swipe.
-- No recording, frame uploads or service requests are needed.
local Hold={}
Hold.__index=Hold
local abs,ceil,round=math.abs,math.ceil,math.round
local O=UDim2.fromOffset
local minTan=math.tan(math.rad(.505))

local function strip(src)
	local mask=Instance.new("Frame")
	mask.Name="LineHold"
	mask.ZIndex=src.ZIndex
	mask.BackgroundTransparency=1
	mask.ClipsDescendants=true
	mask.Visible=false
	mask.Parent=src.Parent
	local view=Instance.new("ViewportFrame")
	view.Name="Scan"
	view.BackgroundTransparency=1
	local c=Instance.new("Camera")
	c.CameraType=Enum.CameraType.Scriptable
	c.Parent=view
	view.CurrentCamera=c
	view.Parent=mask
	return {clip=mask,view=view,camera=c,parts={}}
end

local function make(s,p)
	local key={copy=p:Clone(),mesh=p:IsA("MeshPart")}
	s.parts[p]=key
	return key
end

local function copyPose(s,p,key,pass,cf,size,alpha)
	local obj=key.copy
	key.seen=pass
	if key.cf~=cf then obj.CFrame=cf key.cf=cf end
	if key.size~=size then obj.Size=size key.size=size end
	local color=p.Color
	if key.tint~=color then obj.Color=color key.tint=color end
	if key.alpha~=alpha then obj.Transparency=alpha key.alpha=alpha end
	if key.mesh then
		local map=p.TextureContent
		if key.map~=map then obj.TextureContent=map key.map=map end
	end
	if not key.live then
		obj.Parent=s.view
		key.live=true
	end
end

-- The ordinary camera has vertical half-angle tangent A. In eye space
-- the row through v is y + v*z == 0. Shear the projection onto this
-- plane, widening only its vertical sample. The horizontal field stays
-- unchanged. Pad the hidden area to respect the minimum camera FOV.
local function lens(s,src,first,h,row,width)
	local depth=.94
	local base=src.CurrentCamera
	local eye=base.CFrame
	local height=src.AbsoluteSize.Y
	local a=math.tan(math.rad(base.FieldOfView*.5))
	local shift=(1-2*(row-src.AbsolutePosition.Y)/height)*a
	local y=.84
	local x=y/(h*2)
	local tall=h+2*math.max(0,ceil(.5*(minTan*height*depth/(a*x)-h)))
	local camera=s.camera
	local transform=eye*CFrame.new(0,0,0,x,0,0,0,y,0,0,y*shift,depth)
	camera.CFrame=transform
	-- A renderer which normalises the axes cannot show a line slice.
	-- Leave the original view intact on that client.
	if abs(camera.CFrame.XVector.Magnitude-x)>.0001 then return false end
	camera.FieldOfView=math.deg(2*math.atan(a*tall*x/(height*depth)))
	local view=s.view
	view.Size=O(src.AbsoluteSize.X,tall)
	view.Position=O(0,(h-tall)*.5)
	view.LightDirection=src.LightDirection
	view.Ambient=src.Ambient
	view.LightColor=src.LightColor
	view.ImageColor3=src.ImageColor3
	view.ImageTransparency=src.ImageTransparency
	local pos=src.Parent.AbsolutePosition
	s.clip.Position=O(src.AbsolutePosition.X-pos.X,first-pos.Y)
	s.clip.Size=O(width,h)
	s.normal=eye.UpVector-eye.LookVector*shift
	s.radius=.51*s.normal.Magnitude
	s.eye,s.forward,s.delta=eye.Position,eye.LookVector,2*a/height
	return true
end

local function update(s,items,pass)
	local normal,offset,k=s.normal,s.eye,s.radius
	for _,p in items do
		if not p:IsA("BasePart") then continue end
		local alpha=p.Transparency
		if alpha>=.9999 then continue end
		local cf,size=p.CFrame,p.Size
		local key=s.parts[p]
		local v=cf.Position-offset
		if abs(v:Dot(normal))>size.Magnitude*k+abs(v:Dot(s.forward))*s.delta then continue end
		copyPose(s,p,key or make(s,p),pass,cf,size,alpha)
	end
	for p,key in s.parts do
		if key.seen==pass then continue end
		if key.live then key.copy.Parent=nil key.live=false end
		if pass-key.seen>60 then
			key.copy:Destroy()
			s.parts[p]=nil
		end
	end
	s.clip.Visible=true
end

function Hold.new(src)
	return setmetatable({source=src,slots={},pass=0},Hold)
end
function Hold:draw(field,visible,foreground,rows)
	local src=self.source
	local n=0
	self.pass+=1
	if visible and field.held>0 and src.Visible and src.CurrentCamera and src.AbsoluteSize.Y>=2 and src.AbsoluteSize.X>=2 then
		local top=round(src.AbsolutePosition.Y)
		local bottom=round(src.AbsolutePosition.Y+src.AbsoluteSize.Y)
		for i=1,field.held do
			local line=field.holds[i]
			local first=math.max(top,line.first)
			local h=math.min(bottom,line.stop)-first
			if h<2 or line.source<top or line.source>=bottom then continue end
			local width=math.min(src.AbsoluteSize.X,rows and rows.limits[i] or math.huge)
			if width<1 then continue end
			local slot=self.slots[n+1] or strip(src)
			self.slots[n+1]=slot
			if not lens(slot,src,first,h,line.source,width) then
				slot.clip.Visible=false
				break
			end
			update(slot,foreground,self.pass)
			n+=1
			if n==3 then break end
		end
	end
	for i=n+1,#self.slots do self.slots[i].clip.Visible=false end
end
function Hold:destroy()
	for _,s in self.slots do
		for _,key in s.parts do
			if not key.live then key.copy:Destroy() end
		end
		s.clip:Destroy()
	end
	table.clear(self.slots)
end
return Hold
