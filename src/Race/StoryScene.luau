-- An isolated 3D stage. No Instances are parented to Workspace and no
-- network physics are needed for a local two-player game.
local Roster=require(script.Parent.Roster)
local Recovery=require(script.Parent.RecoveryPose)
local Display=require(script.Parent.Display)
local Lens=require(script.Parent.StoryCamera)
local Story=require(script.Parent.Story)
local Scene={}
Scene.__index=Scene
local ui,rect=Display.ui,Display.rect
local S=UDim2.fromScale
local V,C,rot=Vector3.new,CFrame.new,CFrame.Angles
local white=Color3.new(1,1,1)
local rgb=Color3.fromRGB
local O=V()
local Y=V(0,1,0)
local function xyz(v) return V(v[1],v[2],v[3]) end
local function solid(parent,label,at,size,tint,alpha,shape)
	return ui("Part",parent,{Name=label,Anchored=true,CanCollide=false,CanTouch=false,CanQuery=false,
		CastShadow=false,Material=Enum.Material.SmoothPlastic,Shape=shape or Enum.PartType.Block,
		CFrame=at,Size=size,Color=tint,Transparency=alpha})
end
local function shade(part,direction)
	part.LightDirection=direction.Unit
	part.Ambient=rgb(181,192,223)
	part.LightColor=rgb(196,220,222)
end
function Scene.window(parent,name,fov,layer)
	local view=ui("ViewportFrame",parent,{Name=name,Position=S(0,0),Size=S(1,1),BackgroundTransparency=1,ZIndex=layer or 1})
	shade(view,V(.87,-1,-.55))
	local camera=ui("Camera",view,{Name="Lens",CFrame=C(),FieldOfView=fov})
	view.CurrentCamera=camera
	return view,camera
end
function Scene.gradient(parent,colors,alpha,angle)
	local stops={}
	for i,c in colors do stops[i]=ColorSequenceKeypoint.new((i-1)/(#colors-1),c) end
	local gradient=ui("UIGradient",parent,{Color=ColorSequence.new(stops),Rotation=angle or 90})
	if alpha then
		local points={}
		for i,a in alpha do points[i]=NumberSequenceKeypoint.new((i-1)/(#alpha-1),a) end
		gradient.Transparency=NumberSequence.new(points)
	end
	return gradient
end
local function variant(bank,id,light,parent)
	local key="Hero"..id
	if (light and not (bank.paint and bank.paint.palette)) or not bank.index[key] then return bank:rig(key.."Lite",parent) end
	local ok,body=pcall(bank.rig,bank,key,parent)
	if ok then return body end
	-- A cancelled menu preload is already being torn down. Do not
	-- allocate another character just to discard it on the next part.
	if bank.preload and bank.preload.cancelled then error(body,0) end
	warn("CNOLM | Reduced profile mesh",id,body)
	return bank:rig(key.."Lite",parent)
end
local function follow(shadow,pos,ground,station)
	if station then
		ground=if pos.Z<18.87 and math.abs(pos.X)<2.44 then -.087 else .046
	end
	local distance=math.max(0,pos.Y-ground)
	local alpha=math.min(1,(if station then .66 else .51)+distance*.11)
	local dx,dz=if station then .11 else .42,if station then .13 else -.32
	shadow.CFrame=C(pos.X+dx,ground,pos.Z+dz)*rot(0,if station then .67 else -1.0,math.pi/2)
	shadow.Transparency=alpha
end
local function record(o)
	return {part=o,at=o.CFrame,size=o.Size,fade=o.Transparency}
end
local function shards(scene,k,anchor,reach,count,color)
	local pieces={}
	for i=1,count do
		local u,v=(i*.618)%1-.5,(i*.419)%1-.5
		local size=.10+(i%7)*.055
		local part=solid(scene.window,"Piece",C(anchor),V(size,size*1.38,.039),color,.3)
		pieces[i]={piece=part,start=anchor+V(reach.X*u,reach.Y*v,0),v=V(6*u,1.4+4*v,1+(i*.431)%2),spin=u*11}
	end
	scene.debris[k]=pieces
end
local function fragments(scene,k,now,anchor,reach,color)
	local pieces=scene.debris[k]
	if not pieces and now<1.4 then
		shards(scene,k,anchor,reach,if scene.light then 7 else 18,color)
		pieces=scene.debris[k]
	end
	if not pieces then return end
	for _,s in pieces do
		if now>=1.4 then s.piece:Destroy() continue end
		local pos=s.start+s.v*now-Y*4.905*now*now
		local spin=s.spin*now
		s.piece.CFrame=C(pos.X,math.max(.08,pos.Y),pos.Z)*rot(spin,spin*.7,-spin*1.2)
		s.piece.Transparency=.23+.77*math.clamp((now-.78)*1.7,0,1)
	end
	if now>=1.4 then scene.debris[k]=false end
end
local function showLamp(scene,index,age)
	local group=scene.groups["Progress"..index]
	if group then
		local f=math.max(.001,Lens.back(age/.36))
		for _,light in group do
			light.part.Transparency=0
			light.part.Size=light.size*f
		end
		return
	end
	local p=scene.lamps[index]
	if not p then
		local at=C(xyz(scene.meta.lights[index]))
		local a=solid(scene.window,"Ring",at,V(.16,.85,.85),rgb(80,66,118),0,Enum.PartType.Cylinder)
		a.CFrame=at*rot(0,math.pi/2,0)
		local dot=solid(scene.window,"Lit",at*rot(0,math.pi/2,0),V(.18,.67,.67),rgb(248,221,115),0,Enum.PartType.Cylinder)
		p={ring=a,dot=dot}
		scene.lamps[index]=p
	end
	if not p.done then
		local f=math.max(.001,Lens.back(age/.36))
		p.ring.Size=V(.16,.85,.85)*f
		p.dot.Size=V(.18,.67,.67)*f
		p.done=age>=.36
	end
end

-- Keep the cloud line below the camera horizon. Project its slope
-- from this frame's lens so the drop and the pan down to the two rails
-- reveal the same sky in split views and on narrower screens.
local function horizon(self,eye)
	local dir=eye.LookVector
	local factor=.5/math.tan(math.rad(self.camera.FieldOfView)*.5)
	local height=math.clamp(.69+dir.Y*factor/math.max(.44,eye.UpVector.Y),-.3,1.4)
	-- A low horizon compresses the coloured band. Sliding the whole
	-- gradient would leave a pink sky above the character on landing.
	self.haze.Position=S(0,height-.29)
	if not self.clouds then return end
	local turn=math.atan2(dir.X,-dir.Z)/math.pi*3
	local slope=math.clamp(eye.RightVector.Y,-.3,.3)
	for i,puff in self.clouds do
		local x=((i-1)/#self.clouds-turn)%1*1.62-.31
		puff.Position=S(x,height+.041*math.sin(i*3.71)+(x-.5)*slope)
	end
end
local function lobbySky(self,sky,bank)
	self.sky=rect(sky,0,0,1,1,white)
	Scene.gradient(self.sky,{rgb(15,255,193),rgb(138,168,222),rgb(252,89,242)})
	-- Keep the sunrise stationary. Only cloud cover follows the horizon.
	self.haze=rect(sky,0,0,1,1.88,white)
	Scene.gradient(self.haze,{white,white},{1,0}).Transparency=NumberSequence.new({
		NumberSequenceKeypoint.new(0,1),NumberSequenceKeypoint.new(.052,.97),
		NumberSequenceKeypoint.new(.132,.46),NumberSequenceKeypoint.new(.2,0),NumberSequenceKeypoint.new(1,0)})
	if bank.basic then return end
	local ok,cloud=pcall(bank.image,bank,"StationCloud")
	if not ok or not cloud then return end
	local layer=Content.fromObject(cloud)
	self.clouds={}
	for i=1,if self.light then 5 else 11 do
		self.clouds[i]=ui("ImageLabel",sky,{Name="Cloud",ImageContent=layer,
			AnchorPoint=Vector2.new(.5,.5),BackgroundTransparency=1,
			Size=S((if self.light then .6 else .39)+.07*math.sin(i*5),.47+.105*math.cos(i*7.5)),ImageTransparency=.15})
	end
end

-- The glass fragments use the same variable-topology surface as the
-- vases. Compute the view-dependent highlight from their live normals.
local glass={glass=true,basis=C(),sun=Y}
function glass:paint(_,n,v,h)
	local dot=math.abs(n:Dot(v))
	local fresnel=(1-math.min(1,dot))^4
	local env=2*n:Dot(v)*n.Y-v.Y
	local a=math.clamp(.5+.5*env,0,1)
	local light=math.max(0,n.Y)*.33+.46*fresnel+.24*h
	return V(.44+.27*a+light,.72+.24*a+light,.87+.2*a+light)
end
function Scene:addAvatar()
	local id=Roster.avatar
	if self.rigs[id] then return self.rigs[id].avatar.pose.portrait end
	local rig=self.bank:avatar(self.window,Roster.motion(id,self.meta))
	self.rigs[id]=rig
	self.lens.spawn[id],self.lens.portrait[id]=Roster.spawn,Roster.portrait
	if self.bank.bar and not self.bank.basic then
		rig.idle=require(script.Parent.LoungeGait).new(self.bank,Roster.body)
	end
	if not self.ground or not self.station then
		self.shadows[id]=solid(self.window,"GuestShadow",C(),V(.02,.73,1.32),rgb(51,27,80),.55,Enum.PartType.Cylinder)
	end
	return rig.avatar.pose.portrait
end
function Scene:removeAvatar()
	local id=Roster.avatar
	local rig,shadow=self.rigs[id],self.shadows[id]
	if rig then rig.model:Destroy() end
	if shadow then shadow:Destroy() end
	self.rigs[id],self.shadows[id],self.played[id]=nil,nil,nil
	self.lens.spawn[id],self.lens.portrait[id]=nil,nil
end
function Scene.new(parent,bank,st,lens,light)
	local station=st.scene=="Station"
	local self=setmetatable({meta=st.meta,lens=lens,bank=bank,rigs={},shadows={},groups={},lamps={},light=light,
		debris={},station=station,played={},paint=bank.paint},Scene)
	if not st.shared then
		local sky=rect(parent,0,0,1,1,white)
		sky.Name="Sky"
		if station then lobbySky(self,sky,bank)
		elseif bank.bar and bank.index.Lounge.lighting then
			local backdrop=bank.index.Lounge.lighting.backdrop
			local a,b=Color3.new(unpack(backdrop[1])),Color3.new(unpack(backdrop[2]))
			local steps=table.create(17)
			for i=0,16 do steps[i+1]=a:Lerp(b,i/16) end
			Scene.gradient(sky,steps)
		else Scene.gradient(sky,{rgb(6,255,189),rgb(138,167,222),rgb(252,76,244)}) end
	end
	self.window,self.camera=Scene.window(parent,"Set",50,2)
	local view=self.window
	if station then
		view.Ambient=rgb(185,198,225)
		view.LightColor=rgb(178,219,248)
		view.LightDirection=V(-.25,-1,-.43).Unit
	else
		self.sun=xyz(bank.meta.sun)
		self.fans={}
		if bank.bar and not bank.basic then
			self.glaze=require(script.Parent.PotteryView).new(view,glass)
			self.mist=require(script.Parent.BarMistView).new(bank,view)
			if self.paint then
				bank.floor=bank.floor or require(script.Parent.GroundShadow).new(bank,{1,2,3})
				self.ground=bank.floor
			end
		end
		view.LightDirection=self.sun
		if bank.bar and not bank.basic then
			view.Ambient=white
			view.LightColor=Color3.new()
		else
			view.Ambient=rgb(123,122,195)
			view.LightColor=white
			local tint=rect(parent,0,0,1,1,white)
			tint.Name="ReflectedLight"
			tint.ZIndex=3
			self.reflected=Scene.gradient(tint,{rgb(153,0,235),rgb(109,54,232),rgb(74,239,249),rgb(24,244,218)},{.65,.85,.79,.55},91)
		end
	end
	self.room=if bank.basic then require(script.Parent.StoryShapes).room(bank,st.scene,view) else bank:clone(st.scene,view)
	for _,p in self.room:GetChildren() do
		local name=p.Name
		if self.ground and self.ground.counter then self.ground.counter:attach(self.paint,bank.media,p) end
		self.groups[name]=self.groups[name] or {}
		table.insert(self.groups[name],record(p))
		if name:sub(1,4)=="Tube" and not st.shared then p.Transparency=1 end
		if name:sub(1,8)=="Progress" then p.Transparency=1 end
	end
	if station and not bank.basic then
		self.title=bank:clone("Label"..st.level,view)
		self.pottery={}
		-- Preload a single rigid rig before presentation. Reuse its mesh
		-- for every broken pot. Never yield on a collision.
		if bank.paint and not light then
			self.glaze=require(script.Parent.PotteryView).new(view,bank.paint)
			local ids={}
			for i,p in st.actors do ids[i]=p.id end
			self.ground=require(script.Parent.GroundShadow).new(bank,ids,st.meta)
		end
		if not self.glaze then self.ceramic=pcall(bank.template,bank,"Ceramic") end
		for name,at in st.decor do
			if self.ground then break end
			local ground=if at.Z<18.87 and math.abs(at.X)<2.44 then -.087 elseif at.Z>25 then -.207 else .027
			self.pottery[name]=solid(view,"VaseShade",C(at.X-.26,ground,at.Z-.15)*rot(0,-.96,math.pi/2),
				V(.02,.57,1.04),rgb(87,62,107),.39,Enum.PartType.Cylinder)
		end
	end
	for i=1,if station then st.count else #st.meta.avatar do
		local id=if station then st.actors[i].id else i
		if id==Roster.avatar then self:addAvatar() continue end
		self.rigs[id]=variant(bank,id,light,view)
		if bank.bar and not bank.basic then
			self.rigs[id].idle=require(script.Parent.LoungeGait).new(bank,id)
		end
		if not self.ground then
			self.shadows[id]=solid(view,"Shadow",C(),V(.02,.73,1.32),rgb(51,27,80),.55,Enum.PartType.Cylinder)
		end
	end
	return self
end

-- Only the fans move across the light map. Project their five blades
-- onto the tile wall along the captured sun vector. Blade width changes
-- with foreshortening, leaving the total shadow area roughly constant.
local function castFan(scene,i,center,angle)
	local sun=scene.sun
	local fan=scene.fans[i]
	if not fan then
		fan={}
		for j=1,5 do
			fan[j]=solid(scene.window,"Blade",C(),V(1,.18,.008),rgb(28,9,69),.22)
		end
		scene.fans[i]=fan
	end
	local at=center-Y*.093
	local point=at+sun*((2.872-at.X)/sun.X)
	local phase=math.rad(if i==1 then -17.135 else 21.893)-angle
	for j,blade in fan do
		local a=phase+j*math.pi*.4
		local d=V(math.cos(a),0,math.sin(a))
		local dir=d-sun*(d.X/sun.X)
		local length=dir.Magnitude
		local x=dir/length
		blade.CFrame=CFrame.fromMatrix(point+dir*.624,x,Vector3.xAxis:Cross(x),Vector3.xAxis)
		blade.Size=V(1.24*length,.203/length,.008)
	end
end
-- The original camera travels directly through the lintel. Keep the
-- trajectory and fade only the obstructing frame while crossing it.
local function crossWindow(self,st)
	local z=self.camera.CFrame.Z
	local fade=0
	for _,actor in st.actors do
		if actor.outside or next(st.panes) then fade=math.max(fade,Lens.wall(z,actor)) end
	end
	if self.occlusion==fade or (not self.occlusion and fade==0) then return end
	self.occlusion=fade
	for _,o in self.groups.WindowFrame do o.part.Transparency=o.fade+(1-o.fade)*fade end
	for i=1,3 do
		if not st.panes[i] then
			for _,o in self.groups["Pane"..i] or {} do o.part.Transparency=o.fade+(1-o.fade)*fade*.91 end
		end
	end
end
function Scene:updateLounge(st,t,alpha)
	if st.bar then
		for _,seat in st.bar.stools do
			local delta=seat:pose(alpha)
			for _,o in self.groups["Stool"..seat.id] or {} do o.part.CFrame=delta*o.at end
		end
		for _,sheet in st.physics.clay.pots do
			if sheet.broken then continue end
			local delta=(sheet.rotation+sheet.pos)*sheet.home
			for _,o in self.groups["Pane"..sheet.slot] or {} do o.part.CFrame=delta*o.at end
		end
	else crossWindow(self,st) end
	local angle=-math.rad(20)*(t-5/60)
	local y=1.33*math.exp(-t)-1.29
	for i=1,2 do
		-- The hinged fan settles 1.29 m below its start in about 5 s.
		local pivot=C(1.12,5.719,if i==1 then 2.96 else -4.12)
		local moved=pivot*C(0,y,0)
		local transform=moved*rot(0,angle,0)*pivot:Inverse()
		for _,o in self.groups["Fan"..i] or {} do o.part.CFrame=transform*o.at end
		for _,o in self.groups["Motor"..i] or {} do o.part.CFrame=o.at+Y*y end
		if not self.light then castFan(self,i,moved.Position,angle) end
	end
	local delta=if st.bar then .563-(self.bank.index.Lounge.bartender or .563) else 0
	local bob=Y*(delta+.1*math.sin(t*2+(if st.bar then st.bar.bob else 0)))
	for _,o in self.groups.Duke or {} do o.part.CFrame=o.at+bob end
	for k,when in st.panes do
		if self.debris[k]==false then continue end
		for _,o in self.groups["Pane"..k] or {} do o.part.Transparency=1 end
		if self.glaze then self.debris[k]=false continue end
		local b=self.meta.panes[k]
		fragments(self,k,math.max(0,t-when),xyz(b),V(b[4],b[5],.06),rgb(155,229,255))
	end
end

local hiddenPiece=C(0,-85,0)
local function porcelain(scene,name,hit,st,t)
	local meta=scene.meta.pottery
	local point=st.decor[name]
	local debris=scene.debris[name]
	if not debris then
		local anchor=C(point)*rot(0,hit.angle,0)
		local body=scene.bank:rig("Ceramic",scene.window)
		debris={rig=body,anchor=anchor}
		scene.debris[name]=debris
	end
	local frame=Story.potFrame(hit,t,meta)
	if debris.at==frame then return end
	debris.at=frame
	local rig=debris.rig
	local samples=scene.bank:clip("Pot"..hit.kind)
	local poses=samples:sample((frame-hit.start)/60,false,rig.poses)
	for i,range in meta.visible do
		if range[1]~=hit.kind or frame+1e-6<range[2] or frame+1e-6>=range[3]+2 then poses[i]=hiddenPiece end
	end
	rig:apply(poses,debris.anchor)
end
function Scene:updateStation(st,t,alpha)
	local light=self.bank.paint
	if light and st.physics then
		for _,b in st.physics.clay.pots do
			if b.broken then
				light.hidden[b.slot]=true
			elseif b.previous and not b.stationary then
				-- Align the solid model, its highlights and its floor
				-- shadow until the first generation actually separates.
				local pos=b.previous:Lerp(b.pos,alpha)
				local rot=b.before:Lerp(b.rotation,alpha)
				local delta=(rot+pos)*b.home
				for _,q in self.groups[b.slot] do q.part.CFrame=delta*q.at end
				light.moving[b.slot]=delta
			end
		end
	end
	if not self.phoneGone then
		local center=self.lens.phone.Position
		-- Goal_Iphone has a local scale of .6 before the entry tween.
		local scale=.6*(if t<=1.4 then Lens.back(t/1.1) else 1-math.clamp((t-1.4)/.8,0,1)^5)
		if light then
			light.phoneScale=scale
			light.hidden.Portal=scale<.02
		end
		for _,o in self.groups.Portal do
			o.part.Transparency=if scale<.02 then 1 else o.fade
			if scale>=.02 then
				o.part.CFrame=C(center+(o.at.Position-center)*scale)*o.at.Rotation
				o.part.Size=o.size*scale
			end
		end
		self.phoneGone=t>2.21
	end
	if self.paint then self.paint.bulbs=st.bulbs end
	for i=1,st.bulbs do showLamp(self,i,t-st.lights[i]) end
	for name,hit in st.vases do
		if self.debris[name]==false then continue end
		if self.pottery and self.pottery[name] then self.pottery[name].Transparency=1 end
		for _,o in self.groups[name] do o.part.Transparency=1 end
		if hit.physical and self.glaze then
			self.debris[name]=false
		elseif hit.physical and self.ceramic then
			local fallback={kind=1,time=hit.time,start=self.meta.pottery.contact[1],angle=0}
			porcelain(self,name,fallback,st,t)
		elseif self.ceramic then
			porcelain(self,name,hit,st,t)
		else
			fragments(self,name,math.max(0,t-hit.time),st.decor[name],V(.7,.78,.56),rgb(246,198,189))
		end
	end
	if st.shared then
		for slot,i in st.occupied do
			if st.actors[i].boarded then
				for _,o in self.groups["Coffin"..slot] or {} do o.part.Transparency=1 end
			end
		end
	elseif st.launch then
		local elapsed=t-st.launch
		for slot in st.occupied do
			local at=Lens.rail(self.lens.rides[slot].poses,elapsed)
			local delta=at*self.lens.coffin[slot]:Inverse()
			for _,o in self.groups["Coffin"..slot] do o.part.CFrame=delta*o.at end
			for _,o in self.groups["Mouth"..slot] or {} do o.part.Transparency=math.clamp((elapsed-.09)*6,0,1) end
			for _,o in self.groups["Tube"..slot] or {} do
				o.part.Transparency=math.clamp(1-(elapsed-.19)*4,.16,1)
			end
		end
	end
end
local function position(p,k)
	return p.prevPos:Lerp(p.pos,k),p.prevRot:Lerp(p.rot,k)
end
local function drawActor(self,rig,id,p,t,alpha)
	local shade=self.shadows[id]
	local motion=Roster.motion(id,self.meta)
	rig.shadowPose=nil
	if not p or p.mode=="join" or p.mode=="pick" or (p.mode=="select" and not p.gait) then
		if self.light and not rig.idle then t=math.floor(t*24)/24 end
		if rig.idle then
			-- All three Mecanim controllers started on room load. Their
			-- idle clocks keep running under the phone until selection.
			local u=t*60+2
			local tick=math.floor(u)
			if rig.idle.time~=tick+1 then
				if rig.idle.time~=tick then rig.idle:reset(tick) end
				rig.idle:step(0)
			end
			local spawn=self.lens.spawn[id]
			rig.idle:draw(rig,u-tick,spawn)
			rig.shadowPose=math.floor(u+.5)
			if shade then follow(shade,spawn.Position,.013) end
			return
		end
		local tick=t+motion*.171
		if tick==self.played[id] then return end
		self.played[id]=tick
		local spawn=self.lens.spawn[id]
		rig:walk(motion,tick,0,0,spawn)
		if shade then follow(shade,spawn.Position,.013) end
		return
	end
	local pos,rotation=position(p,alpha)
	local mode=p.mode
	local clock=math.max(0,p.clock-(1-alpha)*Story.step)
	local hidden=mode=="seated" or mode=="gone" or (mode=="fall" and t<1)
	if hidden then
		if rig.model.Parent then rig.model.Parent=nil end
		if shade then shade.Transparency=1 end
		return
	end
	if not rig.model.Parent then rig.model.Parent=self.window end
	local shadowAt=pos
	local floor=if p.outside then -.23 else .013
	if p.physical and p.physical.active then
		p.physical:pose(rig,alpha)
		shadowAt=p.physical.hip
	elseif mode=="walk" or mode=="select" then
		local weight=p.prevWeight+(p.weight-p.prevWeight)*alpha
		local dist=p.prevWalk+(p.walk-p.prevWalk)*alpha
		if p.gait then p.gait:draw(rig,alpha,C(pos)*rotation)
		else rig:walk(motion,t+motion*.171,dist,weight,C(pos)*rotation) end
	elseif mode=="fall" or (mode=="stand" and p.getFrom=="fall") then
		local clip=(if mode=="fall" then "Fall" else "Stand")..motion
		local sec,mix=Recovery.light(clock)
		if mode=="fall" then sec=math.clamp(t-1,0,2.5) end
		local root=self.bank:clip(clip):marker(sec)
		shadowAt=root
		if mode=="fall" then
			if t<3.55 or self.played[id]~="down" then
				rig:animate(clip,sec,C(root),false)
				if sec>=2.5 then self.played[id]="down" end
			end
		else
			rig:transition(clip,sec,C(root:Lerp(pos,mix)),nil,motion,mix,t+motion*.171,rotation)
		end
	elseif mode=="dive" or mode=="stand" then
		local blend=if mode=="stand" then math.clamp(clock/.61,0,1) else 0
		local sec=if mode=="dive" then math.min(1.23,clock) else 1.23
		local height=1.2-.94*math.clamp(sec/.82,0,1)
		local basis=(p.startDive or rotation):Lerp(rotation,blend)
		rig:transition("Dive",sec,C(pos+Y*(height*(1-blend)))*basis,rig.info.dive,motion,blend,t+motion*.171)
	elseif mode=="exit" then
		local target=xyz(self.meta.chute)
		local k=math.clamp(clock/.74,0,1)
		local arc=pos:Lerp(target,k)+Y*(.5+math.sin(k*math.pi)*2.85)
		rig:animate("Dive",clock*1.5,C(arc)*rotation*rot(-math.pi*k,0,0),false,rig.info.dive)
		shadowAt=arc
	elseif mode=="board" then
		local k=math.clamp(clock/.5,0,1)^3
		local root=(p.startJoint or p.from+Y*1.22):Lerp(p.destination,k)
		rig:animate("Board",clock,C(root)*rotation,false,rig.info.dive)
		shadowAt=root
	end
	if shade then follow(shade,shadowAt,floor,self.station) end
end
-- The room animators and the lighting pass need real world coordinates.
-- Only the final render of a MenuArm shot uses a camera-space stage.
-- Keep the whole room and the entire cast in the same depth buffer.
function Scene:presentRoom(props)
	local world=self.roomFrame
	if not world then
		world=Instance.new("Model")
		world.Name="LoungeWorld"
		world.WorldPivot=CFrame.identity
		world.Parent=self.window
		self.roomFrame=world
	end
	for _,item in self.window:GetChildren() do
		-- The R15 WorldModel already received this eye in Avatar:portrait.
		if item~=world and item~=props and not item:IsA("WorldModel")
			and (item:IsA("Model") or item:IsA("BasePart")) then
			item.Parent=world
		end
	end
	world:PivotTo(self.eye:Inverse())
	self.relative=true
end
function Scene:render(st,t,alpha,eye,aspect,animate,deferLighting,handset,shareLight)
	if self.relative then
		self.roomFrame:PivotTo(CFrame.identity)
		self.relative=false
	end
	self.eye=eye
	self.handset=handset and not self.bank.basic
	if self.handset then
		self.camera.CFrame=CFrame.identity
		self.window.LightDirection=eye:VectorToObjectSpace(self.sun)
	else
		self.camera.CFrame=eye
		if self.roomFrame then self.window.LightDirection=self.sun end
	end
	self.camera.FieldOfView=if aspect>=1.14 then 50 else math.clamp(math.deg(2*math.atan(.532/aspect)),50,83)
	if self.station then
		if self.paint then self.paint:scroll(t) end
		if self.haze then horizon(self,eye) end
	elseif self.reflected then
		local close=math.clamp(-eye.LookVector.X+.08,0,1)
		self.reflected.Parent.BackgroundTransparency=close*.47
	end
	if not animate then return end
	if self.station then self:updateStation(st,t,alpha) else self:updateLounge(st,t,alpha) end
	for id,rig in self.rigs do
		local player
		for _,p in st.actors do if p.id==id and (not st.bar or p.physical) then player=p break end end
		drawActor(self,rig,id,player,t,alpha)
	end
	-- Room lighting shades thousands of material samples. The
	-- surface clock, silhouettes and actors still follow every pose.
	local tick=st.frames
	local lightInterval=if self.light then 3 else 2
	local refresh=not (self.station or shareLight) or not self.litAt or tick<self.litAt or tick-self.litAt>=lightInterval
		or (eye.Position-self.litFrom.Position).Magnitude>.5 or eye.LookVector:Dot(self.litFrom.LookVector)<.98
	if self.paint and not deferLighting and refresh then
		self.litAt,self.litFrom=tick,eye
		if st.bar then
			local size=self.window.AbsoluteSize
			self.paint.width=size.X/math.max(1,size.Y)*math.tan(math.rad(self.camera.FieldOfView*.5))
		end
		self.paint:update(eye,t)
	end
	if self.glaze and st.physics then self.glaze:draw(st.physics.clay,eye,alpha) end
	if self.ground and st.physics then
		-- Only the fallback needs to re-rasterise all three Rest loops.
		local idle=st.bar~=nil and not self.ground.idle
		for _,p in st.actors do if p.physical then idle=false break end end
		local interval=if idle then (if self.light then 8 else 5) elseif self.station then lightInterval else 2
		-- Offset the shadow pass from station lighting. Count simulation
		-- ticks, so a 30 Hz client still refreshes on every frame.
		local key=tick-(tick+1)%interval
		self.ground:draw(self.rigs,st.physics.clay,alpha,key)
	end
	if self.ground and self.ground.counter and self.paint.faces and not deferLighting and refresh then
		self.ground.counter:update(self.paint,eye)
	end
	if self.mist and st.bar then self.mist:draw(st.bar.mist,eye,alpha) end
end
function Scene:destroy()
	if self.glaze then self.glaze:destroy() end
	for _,r in self.rigs do if not r.model.Parent then r.model:Destroy() end end
end
return Scene
