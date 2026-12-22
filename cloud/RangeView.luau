-- Integration presentation. Parts work without a catalog, texture permissions
-- or an external desktop process. Only the local client creates these objects.
local ui=require(script.Parent.Widget)
local PartRoad=require(script.Parent.PartRoad)
local Road=require(script.Parent.Road)
local Hull=require(script.Parent.Hull)
local Dummy=require(script.Parent.CrashDummy)
local Film=require(script.Parent.FilmOutput)
local Tube=require(script.Parent.TubeFrame)
local Tape=require(script.Parent.Tape)
local Art=require(script.Parent.TapeArt)
local View={}
View.__index=View

local V,C,A=Vector3.new,CFrame.new,CFrame.Angles
local RGB,S=Color3.fromRGB,UDim2.fromScale
local midnight,plum,pink=RGB(25,15,57),RGB(83,38,115),RGB(255,63,139)
local mint,lemon,ivory=RGB(71,255,209),RGB(255,217,76),RGB(255,247,226)
local function box(parent,name,color,size,cf)
	return ui("Part",parent,{
		Name=name,Color=color,Size=size,CFrame=cf,Anchored=true,
		CanCollide=false,CanQuery=false,CanTouch=false,CastShadow=false,
		Material=Enum.Material.SmoothPlastic,
	})
end
local function frame(parent,name,color,x,y,w,h)
	return ui("Frame",parent,{Name=name,BorderSizePixel=0,Position=S(x,y),Size=S(w,h),BackgroundColor3=color})
end
local function horizon(parent)
	local sky=frame(parent,"Dusk",ivory,0,0,1,1)
	ui("UIGradient",sky,{Rotation=90,Color=ColorSequence.new({
		ColorSequenceKeypoint.new(0,RGB(65,33,135)),ColorSequenceKeypoint.new(.32,RGB(247,89,154)),
		ColorSequenceKeypoint.new(.59,RGB(255,172,110)),ColorSequenceKeypoint.new(1,RGB(109,58,172)),
	})})
	local sun=frame(sky,"Sun",RGB(255,231,126),.7,.32,.32,.32)
	sun.AnchorPoint=Vector2.new(.5,.5)
	ui("UIAspectRatioConstraint",sun,{AspectRatio=1,DominantAxis=Enum.DominantAxis.Height})
	ui("UICorner",sun,{CornerRadius=UDim.new(1,0)})
	for i=1,6 do
		local y=.50+i*.07
		local w=.975*math.sqrt(1-(2*y-1)^2)
		frame(sun,"Band",RGB(255,152,125),(.999-w)/2,y,w,.008+i*.002)
	end
	return sun
end
local function skyline(world,road)
	local rng=Random.new(7301)
	for side=-1,1,2 do
		for j=1,53 do
			local z=-j*10+4
			local far=if j%2==0 then 2 else 1
			local x=side*(20*far+rng:NextNumber(7,28))
			local top=32+z*.32+rng:NextNumber(-29,22)*far
			local base=if far==2 then RGB(139,69,159) else RGB(76,44,126)
			local w=rng:NextNumber(4,13)
			local pose=C(x,top,z)*A(0,math.rad(j*17),0)
			box(world,"Tower",base,V(w,90,w),pose*C(0,-45,0))
			box(world,"Crown",if j%3==0 then lemon else pink,V(w+.1,.56,w+.1),pose*C(0,-1,0))
		end
	end
	for s=12,road.length-13,17 do
		local f=road:at(s)
		for sign=-1,1,2 do
			local pos=f.p+f.r*sign*6.21+f.u*2
			local post=Road.lookAt(pos,pos+f.f,f.u)
			box(world,"Guide",plum,V(.16,4,.16),post)
			box(world,"Beacon",lemon,V(.27,.78,.27),post*C(0,2,0))
		end
	end
	local gate=road.trigger.cf
	for side=-1,1,2 do
		box(world,"Gate",midnight,V(.6,6.5,.55),gate*C(side*5.7,.2,0))
		box(world,"Trim",mint,V(.29,6.5,.12),gate*C(side*5.7,.2,.3))
	end
	for i=0,19 do
		for j=0,1 do
			box(world,"Flag",if (i+j)%2==0 then midnight else ivory,V(.6,.6,.45),gate*C((i-9.5)*.6,3.1+j*.6,0))
		end
	end
end
local function runner(world)
	local model=ui("Model",world,{Name="Sled",WorldPivot=C()})
	box(model,"Plate",midnight,V(.76,.28,1.77),C())
	box(model,"Canopy",plum,V(.66,.14,1.33),C(0,.14,-.1))
	for side=-1,1,2 do
		box(model,"Rail",pink,V(.115,.22,1.2),C(side*.4,.01,-.25))
		box(model,"Inset",mint,V(.064,.05,1.02),C(side*.4,.13,-.25))
		box(model,"Lamp",lemon,V(.19,.085,.06),C(side*.21,.01,.883))
		box(model,"Chevron",ivory,V(.055,.022,.38),C(side*.108,.22,-.13)*A(0,side*.64,0))
	end
	return model
end
local function pickups(world,road)
	local items={}
	for i,item in road.items do
		if item.kind==3 then
			box(world,"Strip",plum,item.size,item.cf)
			for j=-1,1 do
				for sign=-1,1,2 do
					box(world,"Pad",mint,V(1.72,.05,.34),item.cf*C(sign*.72,.13,j*.96)*A(0,-sign*.37,0))
				end
			end
		else
			local part=box(world,"Orb",if item.kind==6 then pink else lemon,V(.68,.68,.68),item.cf)
			items[i]=part
		end
	end
	return items
end
function View.new(gui,road)
	local bg=frame(gui,"RaceViews",midnight,0,0,1,1)
	bg.ZIndex=0
	local lens=frame(bg,"Picture",midnight,0,.054,1,.892)
	lens.ClipsDescendants=true
	local sun=horizon(lens)
	local view=ui("ViewportFrame",lens,{Name="Course",Size=S(1,1),BackgroundTransparency=1,
		Ambient=RGB(166,139,193),LightColor=RGB(255,232,211),LightDirection=V(.5,-1,-.45)})
	local camera=ui("Camera",view,{FieldOfView=50})
	view.CurrentCamera=camera
	local world=ui("Model",view,{Name="Range"})
	skyline(world,road)
	local model=runner(world)
	local items=pickups(world,road)
	local meter=frame(lens,"Meter",midnight,.42,.944,.16,.016)
	local charge=frame(meter,"Charge",mint,0,0,1,1)
	local counter=ui("TextLabel",lens,{Name="Score",AnchorPoint=Vector2.new(1,0),Position=S(.974,.04),
		BackgroundTransparency=1,Font=Enum.Font.RobotoMono,TextColor3=ivory,TextStrokeColor3=midnight,
		TextStrokeTransparency=.3,TextScaled=true,TextXAlignment=Enum.TextXAlignment.Right,
		Size=S(.22,.048),Text=""})
	local aim=frame(lens,"Aim",ivory,.5,.5,.055,.055)
	aim.AnchorPoint=Vector2.new(.5,.5)
	aim.BackgroundTransparency=1
	ui("UIAspectRatioConstraint",aim,{AspectRatio=1,DominantAxis=Enum.DominantAxis.Height})
	ui("UICorner",aim,{CornerRadius=UDim.new(1,0)})
	ui("UIStroke",aim,{Color=ivory,Thickness=1.5})
	local pin=frame(aim,"Direction",ivory,.5,.5,.23,.23)
	pin.Rotation=45
	pin.AnchorPoint=Vector2.new(.5,.5)
	local film=Film.new(gui,bg)
	film:set(true)
	-- Match the full client's shared signal pass. Allocate once per session,
	-- and keep the course playable if a device denies editable-image memory.
	local haveTracking,tracking=pcall(Art.tracking)
	local haveMatte,matte=pcall(Art.matte)
	local tube=Tube.tracking(lens,haveTracking and tracking,1,ui,8)
	if haveMatte then tube:mask(lens,matte,ui,9) end
	return setmetatable({view=view,camera=camera,sun=sun,world=world,body=model,items=items,film=film,
		tube=tube,lens=lens,
		dummy={},pieces={},meter=charge,counter=counter,aim=aim,pin=pin,
		road=PartRoad.new(PartRoad.layout(road))},View)
end

local function project(view,camera,point)
	local dim=view.AbsoluteSize
	if dim.X<1 or dim.Y<1 or point.Z>=-.01 then return nil end
	local half=-2*point.Z*math.tan(math.rad(camera.FieldOfView*.5))
	return S(.5+point.X/half*dim.Y/dim.X,.5-point.Y/half)
end
function View:impact(p,pose)
	local actor=pose.actor or p
	for i,b in Dummy.bodies do
		local part=self.dummy[i]
		if not p.rig then
			if part then part.Parent=nil end
			continue
		end
		if not part then
			local span=V(unpack(b.span)):Abs()*2+Vector3.one*(b.radius*2)
			part=box(self.world,"Dummy",if i==3 then lemon else mint,span,C())
			self.dummy[i]=part
		end
		part.CFrame=C(actor.pos)*actor.rig.skin[i]*C(unpack(b.center))
		part.Parent=self.world
	end
	local count=0
	if p.crash then
		for i,d in p.crash.pieces do
			local part=self.pieces[i] or box(self.world,"Fragment",plum,d.size,C())
			self.pieces[i]=part
			part.Size=d.size:Max(V(.03,.03,.03))
			part.CFrame=(pose.fragments and pose.fragments[d.name]) or C(d.pos)*d.rotation
			part.Parent=self.world
			count=i
		end
	end
	for i=count+1,#self.pieces do self.pieces[i].Parent=nil end
end
function View:draw(run,rest,clock)
	local sim,p=run.sim,run.driver
	local pose=run:sample(rest)
	local eye=pose.camera or run.camera.cf
	self.camera.CFrame=eye
	self.road:draw(self.world,p.frame.s,25,175)
	self.body.Parent=if pose.body then self.world else nil
	if pose.body then self.body:PivotTo(pose.body) end
	self:impact(p,pose)
	for i,part in self.items do
		if sim.collected[i] then
			part.Parent=nil
		else
			local at=Hull.pickup(sim,i,sim.road.items[i])
			part.CFrame=C(at)*A(.65,sim.time*2.8+i,.67)
			part.Parent=self.world
		end
	end
	local sun=project(self.view,self.camera,eye:VectorToObjectSpace(V(.27,-.05,-1)))
	if sun then self.sun.Position=sun end
	local aim=pose.ray and project(self.view,self.camera,eye:PointToObjectSpace(pose.ray.Position+pose.ray.LookVector*4.5))
	self.aim.Visible=aim~=nil
	if aim then
		self.aim.Position=aim
		self.pin.Position=S(.5+.29*p.aimX,.5-.29*p.aimY)
	end
	self.meter.Size=S(math.clamp(p.charge*2,0,1),1)
	self.counter.Text=string.format("%d  /  %03d",p.lives,p.points)
	self.counter.TextColor3=if sim.phase=="won" then mint else ivory
	sim.renderRemainder=rest
	local bleed,bend=Tape.sample(Tape.age(sim))
	self.tube:draw(true,self.lens.AbsoluteSize,bend,bleed,clock)
	self.film:draw(sim,clock)
end
return View
