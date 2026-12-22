-- ViewportFrames have one directional light and no post effects,
-- projected shadows or Trail rendering. Keep all of these local to each camera.
local SceneTime=require(script.Parent.SceneTime)
local Road=require(script.Parent.Road)
local Local=require(script.Parent.LocalMeshes)
local Tombstone=require(script.Parent.Tombstone)
local Boost=require(script.Parent.Boost)
local Sight=require(script.Parent.Sight)
local Tape=require(script.Parent.Tape)
local Tube=require(script.Parent.TubeFrame)
local VapourView=require(script.Parent.VapourView)
local CastView=require(script.Parent.CastView)
local WakeView=require(script.Parent.WakeView)
local Spark=require(script.Parent.Spark)
local Fx={}
Fx.__index=Fx
local V,C,S=Vector3.new,CFrame.new,UDim2.fromScale
local rgb=Color3.fromRGB
local black=rgb(22,16,35)
local white=rgb(255,255,255)
local function new(kind,parent,properties)
	local o=Instance.new(kind)
	for k,v in properties do o[k]=v end
	o.Parent=parent
	return o
end
local function part(parent,name)
	return new("Part",parent,{Name=name,Anchored=true,CanCollide=false,CanTouch=false,CanQuery=false,
		CastShadow=false,Color=black,Material=Enum.Material.SmoothPlastic,Transparency=1})
end
local function box(parent,x,y,w,h,color)
	return new("Frame",parent,{Position=S(x,y),Size=S(w,h),BackgroundColor3=color,BorderSizePixel=0})
end
local function stone(parent)
	local base=box(parent,.5,1.052,.65,.165,rgb(111,92,112))
	base.Name="Tombstone"
	base.AnchorPoint=Vector2.new(.5,1)
	new("UIAspectRatioConstraint",base,{AspectRatio=1.48,DominantAxis=Enum.DominantAxis.Height,AspectType=Enum.AspectType.ScaleWithParentSize})
	local function arch(o)
		new("UICorner",o,{CornerRadius=UDim.new(.4,0)})
		new("UIGradient",o,{Rotation=83,Color=ColorSequence.new(white,rgb(194,183,209))})
	end
	arch(base)
	local edge=box(base,.014,.019,.972,1,rgb(241,230,235))
	arch(edge)
	local face=box(edge,.014,.024,.972,1,rgb(201,190,201))
	arch(face)
	local function text(x,y,h,value)
		return new("TextLabel",face,{BackgroundTransparency=1,Position=S(x,y),Size=S(.424,h),Font=Enum.Font.Garamond,
			TextColor3=rgb(35,24,40),TextScaled=true,RichText=true,Text=value})
	end
	text(.07,.063,.217,"Lives")
	text(.506,.063,.217,"Points")
	return {root=base,lives=text(.07,.258,.35,""),points=text(.506,.258,.35,"")}
end
local function sprite(parent,content)
	return new("ImageLabel",parent,{Name="Vapor",BackgroundTransparency=1,ImageContent=content,
		AnchorPoint=Vector2.new(.5,.5),Visible=false})
end
function Fx.sky(parent,road)
	local sky=box(parent,0,0,1,1,white)
	sky.Name="Horizon"
	sky.Visible=false
	local k=ColorSequenceKeypoint.new
	if road and road.sky then
		-- AxKSkyBox interpolates display RGB in screen space. Roblox
		-- blends in linear light, so the two end colours alone wash out
		-- the horizon. Sample the source ramp before handing it to the GUI.
		local a,b=Color3.new(unpack(road.sky[1])),Color3.new(unpack(road.sky[2]))
		local points={}
		for i=0,16 do points[i+1]=k(i/16,a:Lerp(b,i/16)) end
		return new("UIGradient",sky,{Rotation=90,Color=ColorSequence.new(points)})
	end
	return new("UIGradient",sky,{Rotation=90,Color=ColorSequence.new({
		k(0,rgb(14,255,193)),k(.17,rgb(50,229,203)),k(.325,rgb(90,204,211)),
		k(.45,rgb(129,179,222)),k(.55,rgb(194,204,231)),
		k(.65,white),k(.78,rgb(240,247,255)),k(1,rgb(199,215,230))})})
end

function Fx.mist(parent)
	local mist=box(parent,0,0,1,1,white)
	mist.Visible=false
	mist.Name="Haze"
	return new("UIGradient",mist,{Rotation=90})
end

-- Fade toward the far edge of the city, not the bottom of the screen.
-- Project at the current pitch. The old translated mask clipped its ramp
-- on steep drops and put a dark seam across the skyline.
local function smooth(t)
	t=math.clamp(t,0,1)
	return t*t*(3-2*t)
end
local function atmosphere(self,camera,descent)
	local cf=camera.CFrame
	local down=-cf.LookVector.Y
	local bank=math.atan2(cf.RightVector.Y,cf.UpVector.Y)
	local angle=math.clamp(bank,-.28,.28)
	local mist=self.mist
	local offset=-.71*down-.41*down^2-.068*descent+.069*smooth((.27-down)/.24)
	if not mist then return offset,0 end
	local aspect=mist.Parent.AbsoluteSize.X/math.max(1,mist.Parent.AbsoluteSize.Y)
	local incline=math.tan(angle)*aspect
	local slope=math.tan(math.rad(camera.FieldOfView)*.5)*2
	if not self.pitch or math.abs(self.pitch-down)>.003 or math.abs(self.alt-descent)>.01
		or math.abs(self.incline-incline)>.009 or self.slope~=slope then
		self.pitch,self.alt,self.incline,self.slope=down,descent,incline,slope
		mist.Rotation=90+math.deg(angle)
		local keys=table.create(19)
		local up=math.sqrt(math.max(0,1-down*down))
		for j=0,18 do
			local v=j/18
			local y=.5+(v-.5)*(1+math.abs(incline))
			local dy=(y-.5)*slope
			local elevation=(down+up*dy)/math.sqrt(1.14+dy*dy)
			local upper=smooth((y-offset-.436)/.239)
			local lower=1-smooth((elevation+.054*descent-.216)/.448)
			-- Above the first city polygons a steep camera may look
			-- through to the sky. Hide that rim in the white cloud deck.
			local blend=smooth((down-.4)/.19)*smooth((.33-elevation)/.22)
			lower=lower+(1-lower)*blend
			keys[j+1]=NumberSequenceKeypoint.new(v,1-.985*upper*lower)
		end
		mist.Transparency=NumberSequence.new(keys)
	end
	return offset,incline
end

local function marker(view)
	local group=new("Model",view,{Name="BoostAim"})
	local rings={}
	local mesh=Local.available("CoffinBoostVisual")
	for i,d in {Boost.near,Boost.far} do
		local m=new("Model",group,{Name=if i==1 then "NearTarget" else "FarTarget"})
		local pieces={}
		if mesh then
			Local.place(m,"CoffinBoostVisual",C())
			for _,p in m:GetChildren() do
				local rim=p.Name=="coffinboostvisring2"
				p.Color=if rim then rgb(48,44,57) else white
				table.insert(pieces,{p,p.CFrame,p.Size,if rim then .36 else .19})
			end
		else
			for j=1,18 do
				local p=part(m,"Line")
				local cf=CFrame.Angles(0,0,j*math.pi/9)*C(0,.234,0)
				p.Color=white
				table.insert(pieces,{p,cf,V(.086,.034,.025),.06})
				local rim=part(m,"Rim")
				rim.Color=rgb(37,25,54)
				table.insert(pieces,{rim,cf*C(0,0,-.022),V(.097,.077,.022),.08})
			end
		end
		-- Sizes and ring-local offsets never change during a ride. One
		-- PivotTo per ring also bounds the work of the Part fallback.
		local k=if i==2 then 1 else Boost.scale
		for _,entry in pieces do
			local p,offset,size,alpha=unpack(entry)
			p.CFrame=C(offset.Position*k)*offset.Rotation
			p.Size=size*k
			p.Transparency=alpha
		end
		m.WorldPivot=C()
		rings[i]={distance=d,pieces=pieces,model=m}
	end
	-- The two sight meshes themselves form the pointer. The separate
	-- juice-driven RingHolder in resources:1665 has no enabled renderer.
	return {group=group,rings=rings,mesh=mesh}
end
local function updateAim(self,p,remainder,input,ray)
	local target=self.target
	local axes
	if not ray and input and remainder and remainder>1e-7 then
		local x,y=input:axes(p.id)
		axes=V(x,y,0)
	end
	local cf=ray or Boost.sight(p,remainder,axes)
	local cam=self.d.camera
	local scene=self.d.scene.AbsoluteSize
	local aspect=math.max(.01,scene.X/math.max(1,scene.Y))
	local scale,fov=Sight.crop(cam.CFrame,cf,cam.FieldOfView,aspect,self.zoom)
	if scale~=self.zoom then
		self.sight.Size=S(scale,scale)
		self.zoom=scale
	end
	self.sight.CurrentCamera.CFrame=cam.CFrame
	self.sight.CurrentCamera.FieldOfView=fov
	for _,ring in target.rings do ring.model:PivotTo(cf*C(0,0,-ring.distance)) end
end

local colors={likeMat=rgb(255,201,28),repostMat=rgb(166,229,69),heartMat=rgb(255,64,138),
	coffinGoldTrim=rgb(226,163,83),coffinBoostGlass=rgb(211,255,143),skyShape=rgb(98,117,255)}
local function tune(self,p,color,alpha)
	self.restore[p]={p.Color,p.Transparency}
	if color then p.Color=color end
	if alpha then p.Transparency=alpha end
end
function Fx.new(display,sky,mist)
	local view=display.view
	local cloud=Local.image("Ride_cloud")
	local haze={}
	if cloud then
		-- The final sky has a real arc of black fog. Its weather camera
		-- is intentionally absent, including in the low-detail mode.
		local night=display.road.native and display.road.level>=6
		for i=1,(if display.weather or night then 0 else 12) do
			local puff=sprite(sky.Parent,cloud)
			puff.Visible=true
			puff.ImageTransparency=.08*math.sin(i*4.2)^2
			puff.Size=S(.41+.09*math.sin(i*5),.48+.13*math.cos(i*7.5))
			haze[i]=puff
		end
	end
	local triangles={}
	local triangle=Local.image("Ride_triangle")
	local sight=new("ViewportFrame",display.scene,{Name="Sight",AnchorPoint=Vector2.new(.5,.5),
		Position=S(.5,.5),Size=S(1,1),
		Visible=false,BackgroundTransparency=1,Ambient=white,LightColor=rgb(56,56,56),LightDirection=V(-1,-1,-1).Unit})
	sight.CurrentCamera=new("Camera",sight,{CameraType=Enum.CameraType.Scriptable})
	local world=new("Folder",nil,{Name="RideEffects"})
	local walls={}
	for _,tile in display.tiles do
		local gate=tile.m.Name:match("^Gate(%d)$")
		if gate and Local.available("GateWall") and Local.image("Ride_Wall"..gate) then
			for _,p in tile.m:GetChildren() do
				if p:IsA("Part") then
					local wall=new("Model",world,{Name="Support"..gate})
					Local.place(wall,"GateWall",p.CFrame,p.Size)
					Local.rideTexture(wall.GateWall,true,"Wall"..gate)
					walls[p]=true
				end
			end
		end
	end
	-- OverlayUI is independent of the cropped world in every mode.
	local hud=if display.road.native and Local.available("Tombstone") then Tombstone.new(display.root) else stone(display.root)
	hud.root.Visible=false
	local self=setmetatable({d=display,sky=sky,hud=hud,world=world,sight=sight,target=marker(sight),paths={},restore={},active=false},Fx)
	self.mist=mist or false
	self.walls=walls
	if display.road.native then
		if not display.road.options or display.road.options.full then
			self.cast=CastView.new(display.road,world)
		end
		-- A single ribbon mesh replaces dozens of animated Parts in
		-- Lite too. The original Part path remains the budget fallback.
		self.wake=WakeView.new(world,display.camera,display.road.views)
	end
	self.haze=haze
	if cloud then
		self.vapour=VapourView.new(world,cloud,Local.exhaust(),display)
	end
	if triangle and display.road.native and (not display.road.options or display.road.options.full) then
		self.sparks=VapourView.new(world,triangle)
		if self.sparks then self.sparks.sparks=true self.sparks.part.Name="CollectibleParticles" end
	end
	if triangle and not self.sparks then
		for i=1,33 do triangles[i]=sprite(display.scene,triangle) end
	end
	self.triangles,self.visibleSparks=triangles,0
	local Art=require(script.Parent.TapeArt)
	local tracking=Local.image("Ride_tracking") or Art.restricted("Ride_tracking")
	self.tube=Tube.tracking(display.scene,tracking,if display.road.level>=5 then .996 else .981,new)
	self.signal=Tape.new(display,hud.root)
	self.flash=box(display.scene,0,0,1,1,white)
	self.flash.BackgroundTransparency=1
	self.flash.Visible=false
	-- Supply the shadow-lift component of the gamma curve on the
	-- active picture. FilmOutput supplies the shared gain component.
	local point=NumberSequenceKeypoint.new
	new("UIGradient",self.flash,{Rotation=90,Transparency=NumberSequence.new({
		point(0,.30),point(.15,.27),point(.4,.06),point(.65,.05),point(1,.04)})})
	self.tube:mask(display.scene,Local.image("Ride_matte") or Art.restricted("Ride_matte"),new)
	return self
end
function Fx:set(active)
	if self.active==active then return end
	self.active=active
	Local.lighting(active)
	local d=self.d
	d.props:set(active)
	if d.back and active then d.back.Parent.ImageColor3=rgb(247,253,255) end
	self.tube:set(active and (not d.road.options or d.road.options.vhs))
	self.signal:clear()
	d.scene.Position=if active then S(0,.05) else S(0,0)
	d.scene.Size=if active then S(1,.9) else S(1,1)
	self.hud.root.Visible=active and d.road.level~=0
	self.flash.Visible=active
	self.sky.Parent.Visible=active
	if self.mist then self.mist.Parent.Visible=active end
	if d.back then
		local tube=d.back.Parent:FindFirstChild("skyShape")
		if tube then Local.rideTexture(tube,active) end
		local city=d.back.Parent:FindFirstChild("CityBG")
		if city then Local.rideTexture(city,active) end
	end
	self.world.Parent=if active then d.view else nil
	for _,v in d.actors do
		local body=v.coffin:FindFirstChild("coffinBasic")
		if body and not v.finish then Local.rideTexture(body,active) end
	end
	for _,t in d.tiles do
		for _,p in t.m:GetChildren() do
			if p.Name:match("^TrackMatTile_") then Local.rideTexture(p,active)
			elseif t.m.Name:match("^Gate") then
				if p.Name=="lambert1" then Local.rideTexture(p,active,t.m.Name) end
				if active then
					local color=if t.m.Name=="Gate1" then rgb(182,55,152) else rgb(166,178,198)
					if p.Name=="lambert1" and Local.image("Ride_"..t.m.Name) then color=white end
					tune(self,p,color,if self.walls[p] then 1 else nil)
				end
			end
		end
	end
	if not active then
		for p,old in self.restore do p.Color=old[1] p.Transparency=old[2] end
		table.clear(self.restore)
		self.sight.Visible=false
		if d.back then d.back.Parent.ImageTransparency=0 d.back.Parent.ImageColor3=white end
		d.view.Ambient=self.ambient
		d.view.LightColor=self.light
		self:clear()
		return
	end
	self.ambient=d.view.Ambient
	self.light=d.view.LightColor
	if d.road.viewport then
		d.view.Ambient=Color3.new(unpack(d.road.viewport[1]))
		d.view.LightColor=Color3.new(unpack(d.road.viewport[2]))
	elseif not d.road.light or d.road.level<=4 then
		d.view.Ambient=rgb(233,232,246)
		d.view.LightColor=rgb(166,168,145)
	end
	if d.back and d.road.sky then
		-- Distant scenery is already lit. Keep the silhouette black
		-- against the clouds and leave building windows emissive.
		d.back.Parent.Ambient=white
		d.back.Parent.LightColor=if d.road.level==8 then Color3.new(0,0,0) else black
	end
	if d.back and not d.road.sky then
		d.back.Parent.ImageTransparency=.025
		for _,p in d.back.Parent:GetChildren() do
			if p:IsA("BasePart") then
				if p.Name=="CityBG" then tune(self,p,rgb(240,247,255),.04)
				elseif p.Name=="bgMountain1" then tune(self,p,nil,.87)
				elseif p.Name:match("^CloudWall") then tune(self,p,rgb(246,253,255),.915)
				elseif p.Name=="skyShape" then tune(self,p,if Local.image("Ride_skyShape") then white else colors.skyShape,0) end
			end
		end
	end
	for _,item in d.items do
		for _,p in item:GetChildren() do
			if colors[p.Name] then tune(self,p,colors[p.Name])
			elseif p.Name=="collectibleDarkMat" and item.Name=="Juice_Like" then tune(self,p,rgb(125,76,23)) end
		end
	end
	for _,v in d.actors do
		if v.finish then continue end
		for _,p in v.coffin:GetChildren() do
			if p.Name=="Gauge" then tune(self,p,rgb(136,224,49))
			elseif p.Name=="coffinGoldTrim" then v.trim=p tune(self,p,colors.coffinGoldTrim)
			elseif colors[p.Name] then tune(self,p,colors[p.Name])
			elseif p.Name=="coffinBasic" then tune(self,p,rgb(151,78,60)) end
		end
	end
end

-- Fallback strips for spares and devices without a fixed mesh budget.
local function segment(path,i,a,b,age,up,eye,view)
	local length=(a-b).Magnitude
	local p=path.lines[i]
	if not p then p=part(path.group,"Ribbon") path.lines[i]=p end
	if length<.002 or length>10 then p.Transparency=1 return end
	-- Cut a ribbon at the camera's near plane before orienting its part.
	-- On a jump the camera can fly through the previous two samples.
	local z1,z2=(a-eye):Dot(view),(b-eye):Dot(view)
	local near=.52
	if math.max(z1,z2)<=near then p.Transparency=1 return end
	if z1<near then a=a:Lerp(b,(near-z1)/(z2-z1))
	elseif z2<near then b=b:Lerp(a,(near-z2)/(z1-z2)) end
	length=(a-b).Magnitude
	if length<.003 then p.Transparency=1 return end
	local face=up
	if (b-a):Cross(eye-a).Magnitude>.001 then
		face=(eye-(a+b)*.5).Unit
	end
	p.Size=V(.1-.075*age,.005,length+.005)
	p.CFrame=Road.lookAt((a+b)*.5,b,face)
	p.Transparency=0
	p.Color=black
end
local function shade(path,p,road,pass)
	local f=p.frame
	local x=(p.pos-f.p):Dot(f.r)
	local shadow=path.shadow
	shadow.Transparency=1
	if pass==0 or not f.solid or math.abs(x)>f.width then return end
	local ground,n=Road.surface(f,x)
	local h=(p.pos-ground):Dot(n)
	if h<0 or h>6 then return end
	local ray=path.sun
	local at=p.pos+ray*(h/math.max(.32,-ray:Dot(n)))
	if h>.6 then
		local near=road:nearest(at,f.index)
		local across=(at-near.p):Dot(near.r)
		if not near.solid or math.abs(across)>near.width then return end
		at,n=Road.surface(near,across)
	end
	at+=n*.034
	shadow.CFrame=Road.lookAt(at,at+path.forward,n)*CFrame.Angles(0,0,math.pi*.5)
	shadow.Transparency=1-(.47-.066*h)*(pass or 1)
end
function Fx:trail(p,cf,sim,pass)
	local path=self.paths[p]
	-- Free coffins drop into place. Start their ribbon at first road contact.
	if not path and not p.id and not p.ground then return end
	if not path then
		local group=new("Folder",self.world,{Name="Wake"})
		local shadow=part(group,"Contact")
		shadow.Shape=Enum.PartType.Cylinder
		shadow.Size=V(.009,1.01,2.04)
		path={group=group,lines={},samples={},shadow=shadow,sun=self.d.view.LightDirection.Unit}
		self.paths[p]=path
	end
	path.alive=true
	path.forward=cf.LookVector
	if self.cast then
		path.shadow.Transparency=1
		self.cast:drop(cf,pass)
	else shade(path,p,sim.road,pass) end
	if self.wake and p.id and p.wake and (p.pos-p.wake.position).Magnitude<.05 then
		for i=1,path.visible or 0 do path.lines[i].Transparency=1 end
		path.visible=0
		self.wake:add(p,cf)
		return
	end
	local now=sim.time
	local history=path.samples
	if path.spawn~=p.respawns or (history[1] and (history[1].pos-p.pos).Magnitude>9) then
		table.clear(history)
		path.spawn=p.respawns
	end
	local offset=cf*V(0,.0164,.955)
	local axis=cf.RightVector*.122
	local a,b=offset-axis,offset+axis
	local first,second=a,b
	local count=0
	local camera=self.d.camera.CFrame
	local view,eye=camera.LookVector,camera.Position
	local front=(offset-eye):Dot(view)>-.6
	while #history>0 and now-history[#history].t>2.5 do table.remove(history) end
	for _,sample in history do
		local visible=(sample.center-eye):Dot(view)>-.6
		-- Keep the history for turns and falls, but do not touch the
		-- ViewportFrame parts for segments wholly behind the camera.
		if visible or front then
			local age=(now-sample.t)/2.5
			segment(path,count+1,a,sample.a,age,sample.up,eye,view)
			segment(path,count+2,b,sample.b,age,sample.up,eye,view)
			count+=2
		end
		front=visible
		a,b=sample.a,sample.b
	end
	for i=count+1,path.visible or 0 do path.lines[i].Transparency=1 end
	path.visible=count
	if not history[1] or now-history[1].t>=.095 then
		table.insert(history,1,{t=now,pos=p.pos,a=first,b=second,center=offset,up=cf.UpVector})
	end
end
function Fx:clear()
	for p,path in self.paths do path.group:Destroy() self.paths[p]=nil end
	for _,image in self.triangles do image.Visible=false end
	self.visibleSparks=0
end
function Fx:collect(sim)
	local view=self.d.camera
	local size=self.d.scene.AbsoluteSize
	if self.sparks then self.sparks:draw(sim,view,size) return end
	if #self.triangles==0 then return end
	local now=sim.time+(sim.renderRemainder or 0)
	local focal=.5*size.Y/math.tan(math.rad(view.FieldOfView)*.5)
	local used=0
	for j=#sim.sparks,1,-1 do
		local group=sim.sparks[j]
		for _,dot in ipairs(group) do
			if used==#self.triangles then break end
			local t=now-group.since-dot.delay
			if t<0 or t>=dot.life then continue end
			local width,opacity,tint=Spark.look(group.kind,t/dot.life)
			if width<.001 or opacity<.004 then continue end
			local at=view.CFrame:PointToObjectSpace((Spark.sample(dot,t)))
			if at.Z>-.2 then continue end
			local scale=focal/-at.Z
			local x,y=at.X*scale,-at.Y*scale
			width*=scale*dot.size
			if math.abs(x)>size.X*.5+width or math.abs(y)>size.Y*.5+width then continue end
			used+=1
			local im=self.triangles[used]
			im.Visible=true
			im.Position=UDim2.new(.5,x,.5,y)
			im.Size=UDim2.fromOffset(width,width)
			im.Rotation=math.deg(math.atan2(dot.sin,dot.cos))
			im.ImageColor3=Color3.new(tint.X,tint.Y,tint.Z)
			im.ImageTransparency=1-opacity
		end
	end
	for i=used+1,self.visibleSparks do self.triangles[i].Visible=false end
	self.visibleSparks=used
end
function Fx:draw(sim,p,instant,dt,input)
	if instant then self:clear() end
	local d=self.d
	local look=d.camera.CFrame.LookVector
	-- The city sits on a bowl. At a steep pitch its horizon moves up more
	-- rapidly than the zenith. Fade only the background, keeping the road crisp.
	local descent=math.clamp(-d.camera.CFrame.Position.Y/390,0,1)
	local skyOffset,incline=atmosphere(self,d.camera,descent)
	if not d.road.sky then self.sky.Offset=Vector2.new(0,math.clamp(look.Y*.07,-.042,.10)) end
	local turn=math.atan2(look.X,-look.Z)/math.pi*3
	for i,puff in self.haze do
		local x=((i-1)/12-turn)%1
		local sx=x*1.6-.3
		puff.Position=S(sx,.647+skyOffset+.039*math.sin(i*3.71)+(sx-.5)*incline)
	end
	local hud=self.hud
	if hud.draw then hud:draw(p,dt,instant,sim) end
	local exposure,bend,bleed=self.signal:draw(sim,p)
	local enabled=not d.road.options or d.road.options.vhs
	local size=d.root.AbsoluteSize
	if hud.ending and hud.ending.root.Visible then
		local slab=hud.ending.pane
		slab.Position=S(Tape.delay(bleed)/math.max(320,size.X),0)
		slab.ImageTransparency=math.min(.53,.65*exposure+.014*bleed)
	end
	self.tube:draw(enabled,size,bend,bleed,SceneTime.level(sim)+(sim.renderRemainder or 0),d.root)
	if not hud.draw and (hud.lastLives~=p.lives or hud.lastPoints~=p.points) then
		hud.lastLives,hud.lastPoints=p.lives,p.points
		-- TombStone counts the spare lives, excluding the current run.
		hud.lives.Text="<i>"..math.clamp(p.lives-1,0,9).."</i>"
		hud.points.Text=string.format("<i>%03d</i>",math.clamp(p.points,0,999))
	end
	self.flash.BackgroundTransparency=1-exposure
	local riding=p.mode=="ride" and sim.phase=="race"
	self.sight.Visible=riding
	if riding then
		local pose=sim.poses and sim.poses[p.id]
		updateAim(self,p,sim.renderRemainder,input,pose and pose.ray)
	end
	if self.cast then self.cast:begin(d.camera.CFrame) end
	if self.wake then self.wake:begin(d.camera) end
	for i,v in d.actors do
		local q=sim.players[i]
		if q and q.mode=="ride" then
			local cf=v.coffin:GetPivot()
			if v.finish then
				if not d.road.sharedFinish or d.id==i then v.finish:draw(cf,d.camera.CFrame,d.view,nil,d.paint,d.trim) end
			elseif v.trim then
				local reflection=cf.UpVector:Dot(-d.view.LightDirection.Unit-d.camera.CFrame.LookVector)
				local shine=math.clamp((reflection-.65)*1.35,0,1)^4
				v.trim.Color=colors.coffinGoldTrim:Lerp(rgb(255,244,159),shine)
			end
			self:trail(q,cf,sim,v.finish and v.finish.pass)
		end
	end
	for q,m in d.ghosts do
		if (p.pos-q.pos).Magnitude<85 then self:trail(q,m:GetPivot(),sim) end
	end
	for q,path in self.paths do
		if not path.alive then path.group:Destroy() self.paths[q]=nil else path.alive=false end
	end
	if self.cast then self.cast:finish() end
	if self.wake then self.wake:finish() end
	if self.vapour then self.vapour:draw(sim,d.camera,d.scene.AbsoluteSize) end
	self:collect(sim)
end
function Fx:destroy()
	if self.vapour then self.vapour:destroy() end
	if self.sparks then self.sparks:destroy() end
	if self.cast then self.cast:destroy() end
	if self.wake then self.wake:destroy() end
	self.signal:clear()
	if self.active then Local.lighting(false) end
	if self.hud.destroy then self.hud:destroy() end
	self.target.group:Destroy()
	self.world:Destroy()
end
return Fx
