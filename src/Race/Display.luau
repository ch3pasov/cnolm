local SceneTime=require(script.Parent.SceneTime)
local Art=require(script.Parent.Art)
local Detail=require(script.Parent.Detail)
local Cool=require(script.Parent.Cool)
local Funnel=require(script.Parent.Funnel)
local Composite=require(script.Parent.Composite)
local Local=require(script.Parent.LocalMeshes)
local DancerView=require(script.Parent.DancerView)
local Road=require(script.Parent.Road)
local Impact=require(script.Parent.Impact)
local RideEffects=require(script.Parent.RideEffects)
local Chase=require(script.Parent.Chase)
local RenderPose=require(script.Parent.RenderPose)
local Boost=require(script.Parent.Boost)
local Props=require(script.Parent.Props)
local LessonView=require(script.Parent.LessonView)
local FinishView=require(script.Parent.FinishView)
local VehicleLight=require(script.Parent.VehicleLight)
local lighting=Impact.lighting
local function light(view,road)
	if road.light then
		local e=road.light
		local gain=e[2]
		view.Ambient=Color3.new(e[1],e[1],e[1])
		view.LightColor=Color3.new(gain*e[6],gain*e[7],gain*e[8])
		view.LightDirection=Vector3.new(e[3],e[4],e[5]).Unit
		if road.level>=5 and road.viewport then
			view.Ambient=Color3.new(unpack(road.viewport[1]))
			view.LightColor=Color3.new(unpack(road.viewport[2]))
		end
		return
	end
	local a,i=lighting.ambient,lighting.intensity
	view.Ambient=Color3.new(a,a,a)
	view.LightColor=Color3.new(i,i,i)
	view.LightDirection=Vector3.new(unpack(lighting.direction)).Unit
end
local Obstacles=require(script.Parent.Obstacles)
local PartRoad=require(script.Parent.PartRoad)
local Display={}
Display.__index=Display
local V,C=Vector3.new,CFrame.new
local S,O=UDim2.fromScale,UDim2.fromOffset
local rgb=Color3.fromRGB
local ink,mint,pink,gold,white=rgb(19,10,45),rgb(87,255,207),rgb(255,67,148),rgb(255,203,77),rgb(255,247,232)
local bold,mono=Enum.Font.GothamBlack,Enum.Font.RobotoMono
local ui=require(script.Parent.Widget)
local function rect(parent,x,y,w,h,c,alpha)
	return ui("Frame",parent,{Position=S(x,y),Size=S(w,h),BackgroundColor3=c,BackgroundTransparency=alpha or 0,BorderSizePixel=0})
end
local function label(parent,value,x,y,w,h,color,font,align)
	return ui("TextLabel",parent,{Position=S(x,y),Size=S(w,h),BackgroundTransparency=1,Font=font or bold,TextScaled=true,Text=value,
		TextColor3=color,TextXAlignment=align or Enum.TextXAlignment.Center,TextStrokeColor3=ink,TextStrokeTransparency=.6})
end
local function gradient(parent,colors)
	local s={}
	for i,c in ipairs(colors) do s[i]=ColorSequenceKeypoint.new((i-1)/(#colors-1),c) end
	return ui("UIGradient",parent,{Color=ColorSequence.new(s),Rotation=90})
end
local function sky(parent)
	local base=rect(parent,0,0,1,1,Color3.new(1,1,1))
	gradient(base,{rgb(38,17,96),rgb(176,73,181),rgb(255,137,157),rgb(255,193,139),rgb(177,74,178),rgb(69,36,141)})
	local rng=Random.new(22)
	for _=1,72 do
		local star=rect(base,rng:NextNumber(),rng:NextNumber(0,.55),0,0,white,rng:NextNumber(.05,.6))
		local n=rng:NextInteger(1,3)
		star.Size=O(n,n)
		star.Rotation=45
	end
	local sun=rect(base,.7,.255,.5,.37,white)
	sun.AnchorPoint=Vector2.new(.5,.5)
	ui("UIAspectRatioConstraint",sun,{AspectRatio=1,DominantAxis=Enum.DominantAxis.Height,AspectType=Enum.AspectType.ScaleWithParentSize})
	ui("UICorner",sun,{CornerRadius=UDim.new(.5,0)})
	gradient(sun,{rgb(255,255,191),rgb(255,217,100),rgb(255,80,135)})
	for i=1,7 do
		local y=.42+.073*i
		local d=math.sqrt(1-(y-.5)^2*4)
		rect(sun,.5-d/2,y,d,.002+i*.004,rgb(230,111,169))
	end
	local skyline=rect(base,-.25,.46,1.5,.54,ink,1)
	for layer=1,3 do
		local col=({rgb(182,79,161),rgb(122,55,147),rgb(68,32,119)})[layer]
		for j=1,64 do
			local h=rng:NextNumber(.06,.4)
			local w=rng:NextNumber(.01,.04)
			local b=rect(skyline,j/64-.03,.23*layer-h,w,1.5,col)
			if j%5==0 then rect(b,.47,-.08,.07,.08,col) end
			if j%3==1 then rect(b,.15,.01,.7,.004,pink,.3) end
			if j%4==0 then rect(b,.08,.02,.07,.2,gold,.62) end
		end
	end
	return sun,skyline
end
local function hud(parent,i)
	local root=rect(parent,0,0,1,1,ink,1)
	local color=i==1 and mint or pink
	local shade=rect(root,0,0,1,.155,ink)
	ui("UIGradient",shade,{Rotation=90,Transparency=NumberSequence.new(.16,1)})
	local bar=rect(root,.044,.073,.912,.007,ink,.13)
	local fill=rect(bar,0,0,0,1,color)
	local title=label(root,"",.225,.019,.55,.04,white,bold)
	local stage=label(root,"",.72,.026,.23,.034,color,mono,Enum.TextXAlignment.Right)
	local panel=rect(root,.043,.824,.29,.126,ink,.09)
	panel.Rotation=-2
	rect(panel,0,0,.022,1,color)
	local score=label(panel,"",.08,.065,.52,.52,white,mono,Enum.TextXAlignment.Left)
	local lives=label(panel,"",.6,.12,.35,.38,pink)
	local meter=rect(panel,.08,.696,.85,.15,rgb(81,57,108))
	local boost=rect(meter,0,0,0,1,mint)
	local dial=rect(root,.78,.824,.177,.126,ink,.09)
	dial.Rotation=2
	rect(dial,.966,0,.034,1,color)
	local speed=label(dial,"",.07,.062,.79,.55,white,bold,Enum.TextXAlignment.Right)
	label(dial,"KM/H",.07,.64,.79,.265,gold,mono,Enum.TextXAlignment.Right)
	local notice=label(root,"",.13,.24,.74,.087,gold)
	local flash=rect(root,0,0,1,1,white,1)
	return {root=root,title=title,stage=stage,fill=fill,score=score,lives=lives,boost=boost,speed=speed,notice=notice,flash=flash}
end
function Display.new(container,road,groups,id)
	local root=rect(container,0,0,1,1,rgb(0,0,0))
	root.ClipsDescendants=true
	local frame=rect(root,0,0,1,1,ink)
	frame.ClipsDescendants=true
	local sun,city,back,horizon,mist,weather,skybank,columns
	if road.authored then
		gradient(rect(frame,0,0,1,1,Color3.new(1,1,1)),{rgb(129,255,224),rgb(255,154,244)})
		horizon=RideEffects.sky(frame,road)
		if road.native and road.sky and road.level~=6 and road.level~=7 and road.level~=8 and (not road.options or road.options.full) then
			skybank=ui("ViewportFrame",frame,{Name="Clouds",Size=S(1,1),BackgroundTransparency=1,
				-- A non-unit default light vector produces a black triangle on
				-- translucent cube faces, even with LightColor set to zero.
				Ambient=Color3.new(1,1,1),LightColor=Color3.new(0,0,0),LightDirection=V(-1,-1,-1).Unit})
			weather=ui("Camera",skybank,{FieldOfView=50})
			skybank.CurrentCamera=weather
			Art.clouds(skybank)
		end
		if road.native then
			local world=ui("ViewportFrame",frame,{Size=S(1,1),BackgroundTransparency=1})
			light(world,road)
			back=ui("Camera",world,{FieldOfView=70})
			world.CurrentCamera=back
			columns=Art.scenery(world,id)
			if road.level==5 and skybank then
				-- The cloud layer in this scene is in front of the
				-- giant distant silhouette, behind the columns.
				skybank.Parent=nil
				skybank.Parent=frame
			end
			if not road.sky then mist=RideEffects.mist(frame) end
		end
	else sun,city=sky(frame) end
	local viewport=ui("ViewportFrame",frame,{Size=S(1,1),BackgroundTransparency=1,Ambient=rgb(188,162,215),
		LightColor=rgb(255,228,192),LightDirection=V(-.4,-1,.25).Unit})
	local camera=ui("Camera",viewport,{FieldOfView=70})
	viewport.CurrentCamera=camera
	local self=setmetatable({root=root,scene=frame,sun=sun,city=city,view=viewport,camera=camera,tiles={},items={},actors={},ghosts={},id=id,hud=hud(root,id)},Display)
	self.columns=columns
	self.back=back
	self.backScale=if road.level==8 then Funnel.scale else .16
	if (road.level==6 or road.level==7) and back then
		self.vortex={}
		for _,name in {"Scene_blackHole1","Scene_blackHoleClouds"} do
			local part=back.Parent:FindFirstChild(name)
			if part then table.insert(self.vortex,{part=part,rest=part.CFrame,cloud=name=="Scene_blackHoleClouds"}) end
		end
	end
	if (road.level==5 or road.level==8) and back then
		local texture=Local.image(road.edgeMap or "Ride_cloud")
		if texture and (not road.options or road.options.full) then
			road.edgeSeed=road.edgeSeed or Random.new():NextInteger(1,10000000)
			self.edge=require(script.Parent.CloudEdge).new(back,texture,road.edgeSeed,road.level==5,Local.visibleTexture)
		end
	end
	if road.level==8 and back then
		local data=require(script.Parent.DancerData)
		self.swirl={}
		local scale=Funnel.scale/.16
		self.finalSky=back.Parent:FindFirstChild("Scene_FinalSky")
		if self.finalSky then
			back.Parent.BackgroundColor3=Color3.new(0,0,0)
			back.Parent.BackgroundTransparency=0
		end
		self.tint=back.Parent:FindFirstChild("Scene_FunnelTint")
		if self.tint then self.tint.Size*=scale end
		for i,key in {"Scene_blackHoleStencil","Scene_blackHoleClouds"} do
			local part=back.Parent:FindFirstChild(key)
			if part then
				part.Size*=scale
				local rest=C(part.Position*scale)*part.CFrame.Rotation
				table.insert(self.swirl,{part=part,rest=rest,speed=data.swirl[i],disk=i==1})
			end
		end
	end
	self.road=road
	self.mounted={}
	if not road.native and road.partRoad then self.compat=PartRoad.new(road.partRoad) end
	if road.level==0 then self.lesson=LessonView.new(self) end
	self.finish=FinishView.new(self,road)
	self.weather=weather
	if road.authored then light(viewport,road) end
	for i,g in groups do self.tiles[i]={m=if id==1 then g.m else Local.replica(g.m),s=g.s} end
	if road.native then
		for i,item in road.items do self.items[i]=Art.item(item,true,i,id) end
	else
		-- The Part silhouettes cost more instances. Keep only nearby ones.
		self.makeItem=Art.item
	end
	for i=1,road.views or 1 do
		local shared=road.sharedFinish and id==2 and road.finishes[i]
		local coffin=if shared then shared.coffin:Clone() else Art.coffin(i,road.native)
		local finish
		if shared then
			finish=shared.finish
			if finish and id==i then finish:follow(coffin) end
		elseif horizon and road.native then
			local last=i==(road.views or 1) and (road.sharedFinish or id==(road.views or 1))
			finish=VehicleLight.new(coffin,road,Local.metal,Local.image("Ride_WoodGrain"),last)
			if road.sharedFinish then road.finishes[i]={coffin=coffin,finish=finish} end
		end
		local gauges={}
		for _,v in coffin:GetChildren() do
			if v.Name=="Gauge" then
				table.insert(gauges,{part=v,size=v.Size,at=v.CFrame,alpha=v.Transparency,cylinder=v:IsA("Part")})
			end
		end
		self.actors[i]={coffin=coffin,finish=finish,skeleton=Art.skeleton(road.native,i,id),gauges=gauges}
	end
	if horizon then
		self.composite=Composite.new(self)
		if road.native then self.lines=Local.roadLines() end
		self.fx=RideEffects.new(self,horizon,mist)
		self.props=Props.new(self,road)
		self.chase=Chase.new(road)
		self.pose=RenderPose.new()
	end
	return self
end
local function feedback(h,match,p)
	local s=p.frame.s
	local name=match.road.label or (match.training and "TRAINING" or "PURGATORY ETC")
	h.title.Text="P"..p.id.."   /   "..name
	h.stage.Text=string.format("%02d  /  %02d",p.frame.chunk.id,#match.road.chunks)
	h.fill.Size=S(s/match.road.length,1)
	h.score.Text=string.format("%03d",math.clamp(p.points,0,999))
	h.lives.Text=if match.training then "∞" else "♥ "..p.lives
	h.boost.Size=S(math.clamp(p.charge*2,0,1),1)
	h.speed.Text=string.format("%03d",math.floor(p.speed*3.6))
	h.notice.Text=if p.noticeTime>0 and p.notice~="JUMP" then p.notice else ""
	h.notice.TextStrokeTransparency=math.clamp(1-p.noticeTime*2,.55,1)
	h.notice.TextTransparency=math.clamp(1-p.noticeTime*3,0,1)
	h.flash.BackgroundTransparency=1-p.flash*.6
end
function Display:portal(sim,force,figure)
	local rig=self.dancer
	if not rig or not sim.dancer then return end
	figure=figure or sim.dancer
	local inside=sim.players[self.id].inside
	self.view.BackgroundColor3=Color3.new(1,1,1)
	self.view.BackgroundTransparency=if inside then 0 else 1
	if self.back and not inside then
		local cf=C(self.camera.CFrame.Position*self.backScale)*self.camera.CFrame.Rotation
		self.back.CFrame=cf
		if self.finalSky then
			local fov=self.back.FieldOfView
			if self.skyFov~=fov then
				self.skyFov=fov
				self.finalSky.Size=V(300,40*math.tan(math.rad(fov)*.5),.01)
			end
			self.finalSky.CFrame=cf*C(0,0,-20)
		end
		if self.edge then self.edge:draw(SceneTime.animation(sim)) end
	end
	if inside then
		Local.interior(self.camera,-self.view.LightDirection.Unit,sim.dancer.tick,force,self.id)
		if rig.gold and self.id==1 and (rig.gold.Position-self.camera.CFrame.Position):Dot(self.camera.CFrame.LookVector)>-12 then
			Local.shade(figure,self.camera,-self.view.LightDirection.Unit,force,true)
		end
		if self.plume then
			-- The smoke comes into view just before the crest. Each camera
			-- has its own fade even when their shared particle mesh is live.
			local near=math.clamp((-self.camera.CFrame.Position.Z-554)/18,0,1)
			self.plume.Transparency=1-.999*near*near*(3-2*near)
			if near>0 then Local.smoke(sim.dancer,self.camera.CFrame,force,self.id) end
		end
		return
	end
	for _,layer in self.swirl or {} do
		layer.part.CFrame=layer.rest*CFrame.Angles(0,0,layer.speed*(sim.dancer.tick-24)/60)
		if layer.disk and self.tint then
			self.tint.CFrame=layer.part.CFrame-self.back.CFrame.LookVector*.00035
			if force or self.disc then Funnel.draw(Local.funnel(self.id),layer.part,self.back,-self.view.LightDirection.Unit) end
		end
	end
	if force or self.environment then
		Local.reflect(self.camera,-self.view.LightDirection.Unit,self.envTick,force,self.id)
		if self.id==1 or sim.players[1].inside then
			Local.shade(figure,self.camera,-self.view.LightDirection.Unit,force)
		end
	end
	if rig.window then rig.window:draw(rig.aperture,self.camera,figure,force) end
end
function Display:fixed(sim)
	if not self.chase or (sim.phase~="race" and sim.phase~="lost") then return end
	local p=sim.players[self.id]
	if p and p.mode=="out" then
		-- The eliminated pilot has a moving head and a separate clock.
		-- Chase.final runs on the display clock, outside the solver.
		self.pose:capture(p,nil,sim.time+(if sim.phase=="lost" then sim.finished else 0))
	elseif p and (p.mode=="ride" or p.mode=="bones" or p.mode=="wait") then
		local camera=self.chase:fixed(p)
		self.pose:capture(p,camera,sim.time)
	end
end
function Display:sample(sim)
	if not self.pose or (sim.phase~="race" and sim.phase~="lost") then return end
	local p=sim.players[self.id]
	self.pose:sample(p,sim.renderRemainder or 0)
	sim.poses=sim.poses or {}
	sim.poses[self.id]=self.pose
end
function Display:draw(sim,dt,menu,pad,winKey,mobile,input)
	local p=sim.players[self.id]
	local f=p.frame
	if self.lines then self.lines.chunk=f.chunk and f.chunk.id end
	local s=f.s
	local riding=self.fx and not menu
	local figure=sim.dancer and sim.dancer:sample(if sim.phase=="race" then sim.renderRemainder else nil)
	local poses=riding and (sim.phase=="race" or sim.phase=="lost") and sim.poses
	local phone=self.finish.enabled and sim.winner==self.id
	if not phone and self.finish.owner then self.finish:clear() end
	local instant=self.respawns~=p.respawns or self.sim~=sim or self.menu~=menu
	local cut=instant or self.litMode~=p.mode or self.litInside~=p.inside or self.litPhase~=sim.phase
	self.litMode,self.litInside,self.litPhase=p.mode,p.inside,sim.phase
	Detail.lights(self,math.floor(SceneTime.animation(sim)*60+.5),not self.road.options or self.road.options.full,cut,
		#sim.players==2 and sim.phase=="race" and not sim.firstOut)
	if self.fx then self.fx:set(not menu) end
	if self.compat then self.compat:draw(self.view,s) end
	for _,tile in self.tiles do
		local active=sim.road.authored or (tile.s>s-68 and tile.s<s+315)
		if sim.dancer then
			local name=tile.m.Name
			if name=="MistRings" and not self.plume then self.plume=tile.m:FindFirstChild("Clouds") end
			if name=="Beyond" or name=="Prisms" or name=="MistRings" or name=="Hearts" then active=p.inside==true
			elseif name=="BaronessBody" then active=not p.inside
			elseif name=="Opening" or name=="Figure" then
				active=not p.inside
				if active and name=="Opening" then
					tile.origin=tile.origin or tile.m:GetPivot()
					tile.m:PivotTo(figure.chest*tile.origin)
				elseif active then
					if not tile.boxes then
						tile.boxes={}
						for i in sim.road.boxes do tile.boxes[i]=tile.m["Box"..i] end
					end
					for i,box in sim.road.boxes do tile.boxes[i].CFrame=box.cf end
				end
			end
		end
		if active~=tile.active then tile.active=active tile.m.Parent=if active then self.view else nil end
		if tile.m.Name=="BaronessBody" and figure then
			if not p.inside then Local.dance(figure) end
			if not tile.rig then tile.rig=DancerView.place(tile.m,sim.road) end
			self.dancer=tile.rig
			DancerView.draw(tile.rig,figure,p.inside,self.view)
		end
		if tile.m.Name=="Windmill" then
			local xf=Obstacles.turn(sim.road,SceneTime.animation(sim))
			if not tile.origin then tile.origin=tile.m:GetPivot() end
			tile.m:PivotTo(xf*tile.origin)
			self.windmill=xf
		end
	end
	for i,v in self.actors do
		local q=sim.players[i]
		local a,b=v.coffin,v.skeleton
		if phone and sim.finished>.075 then
			a.Parent=nil
			b.Parent=nil
			if v.shards then v.shards:Destroy() v.shards=nil v.lastDebris=nil end
			continue
		end
		local crash=q and q.crash
		if crash then
			if v.lastDebris~=crash then
				if v.shards then v.shards:Destroy() end
				v.shards=Art.shards(self.view,crash,sim.road.native,self.id,self.road)
				v.lastDebris=crash
			end
			local pose=poses and poses[i]
			local fragments=pose and pose.fragments
			local alpha=math.clamp(((pose and pose.age or crash.age)-1)*2,0,1)
			for _,piece in crash.pieces do
				local part=v.shards:FindFirstChild(piece.name)
				if not part then continue end
				part.CFrame=fragments and fragments[piece.name] or C(piece.pos)*piece.rotation
				part.Transparency=alpha
			end
		elseif v.shards then
			v.shards:Destroy()
			v.shards=nil
			v.lastDebris=nil
		end
		if q and q.mode=="ride" then
			b.Parent=nil
			a.Parent=self.view
			if riding and q.flight and sim.phase=="race" then
				local pose=poses and poses[i]
				a:PivotTo(pose and pose.body or q.flight.cf)
				v.rotation=q.flight.rotation
				v.spawn=q.respawns
				v.recovery=0
			else
				local pose=Impact.coffin(q)
				a:PivotTo(if riding then Boost.pose(v,q,pose,dt,instant or not v.present) else pose)
			end
			v.present=true
			if #v.gauges>0 then
				local pivot=a:GetPivot()
				for _,g in v.gauges do
					local at,size=Boost.gauge(g.at,g.size,q.charge,g.cylinder)
					g.part.CFrame=pivot*at
					if (if g.cylinder then size.X else size.Z)>.001 then
						g.part.Size=size
						g.part.Transparency=g.alpha
					else g.part.Transparency=1 end
				end
			end
		else
			v.present=false
			a.Parent=nil
			b.Parent=if q and q.rig and (q.mode=="bones" or q.mode=="out" or q.mode=="wait") then self.view else nil
		end
	end
	for q,m in self.ghosts do if q.removed or q.age>9 or sim~=self.sim then m:Destroy() self.ghosts[q]=nil end end
	for _,q in sim.spares do
		local m=self.ghosts[q]
		if not m then m=Art.coffin(0,sim.road.native) self.ghosts[q]=m end
		m.Parent=self.view
		m:PivotTo(Impact.coffin(q))
	end
	self.respawns=p.respawns
	self.sim=sim
	self.menu=menu
	local last=p.mode=="out" and p.rig~=nil
	local chase=riding and (last or ((p.mode=="ride" or p.mode=="bones" or p.mode=="wait") and sim.phase=="race"))
	local view=chase and poses and poses[self.id]
	-- Chase and station cameras already have a finished pose. Only
	-- the fallback camera and the flat skyline sample this spline.
	local lead
	if self.sun or not (self.stationEye or phone or chase) then
		lead=f.f:Lerp(sim.road:at(s+12).f,.32).Unit
	end
	if self.stationEye then self.camera.CFrame=self.stationEye
	elseif phone then self.camera.CFrame=self.finish:camera(sim,dt)
	elseif chase and last then
		local actor=view and view.actor or p
		self.camera.CFrame=Chase.final(self.camera.CFrame,actor.rig.head+actor.pos,dt)
	elseif view and view.camera then self.camera.CFrame=view.camera
	elseif chase and self.chase.owner==p and self.chase.position==p.pos then
		self.camera.CFrame=self.chase.fixedPose
	elseif chase then
		-- Preview jumps to a new position without advancing the simulation.
		self.camera.CFrame=self.chase:step(p,dt,instant or not self.wasRiding)
	else
		local u=V(0,1,0):Lerp(f.u,.34).Unit
		local eye=p.pos-f.f*4.15+u*2.12
		local aim=p.pos+lead*6.1+u*.22
		if menu then
			eye=p.pos-f.f*4.7+u*2.65+f.r*1.55
			aim=p.pos+lead*6-f.r*6.3
		end
		local shake=math.min(p.land or 0,.075)+math.min(.07,p.boostTime*.2)
		eye+=f.r*(math.sin(sim.time*67)*shake)
		local cf=Road.lookAt(eye,aim,u)
		if sim.phase=="won" then cf=cf:Lerp(sim.road.goal*C(0,0,5),math.min(1,sim.finished*.85)) end
		self.camera.CFrame=if instant then cf else self.camera.CFrame:Lerp(cf,1-math.exp(-dt*19))
	end
	self.wasRiding=chase
	if not (view and view.camera) then
		p.eye=self.camera.CFrame.Position
		if chase then self.camera.CFrame=Chase.expose(self.camera.CFrame,p,sim.time) end
	end
	if chase and p.mode=="ride" and not self.stationEye and not phone then
		local subject=if view and view.body then view.body.Position else p.pos
		local window=self.scene.AbsoluteSize
		self.camera.CFrame=self.chase:compose(self.camera.CFrame,subject,dt,cut or (view and view.cut),window.X,window.Y)
	elseif self.chase then
		local falling=chase and not instant and not self.stationEye and not phone and not last
		local prior=self.camera.CFrame
		local released=self.chase:release(prior,dt,falling)
		if released~=prior then self.camera.CFrame=released end
	end
	self.camera.FieldOfView=if self.stationEye then self.stationFov or Chase.fov elseif chase or phone then Chase.fov
		else math.min(94,65+p.speed*.27+math.min(8,p.boostTime*34))
	-- Both view-dependent finishes use the camera after chase and shake.
	for i,actor in self.actors do
		local rider=sim.players[i]
		local pose=poses and poses[i]
		if actor.skeleton.Parent then
			Art.pose(actor.skeleton,pose and pose.actor or rider,i,sim.road.native,self.view,self.camera.CFrame,self.road,self.id)
		end
		if actor.shards and rider and rider.crash then
			Art.polish(actor.shards,rider.crash,self.view,self.camera.CFrame,self.road,self.id,pose and pose.fragments)
		end
	end
	if self.weather then
		self.weather.CFrame=self.camera.CFrame.Rotation
		self.weather.FieldOfView=self.camera.FieldOfView
	end
	if self.back then
		self.back.CFrame=C(self.camera.CFrame.Position*self.backScale)*self.camera.CFrame.Rotation
		self.back.FieldOfView=self.camera.FieldOfView
		if self.edge and self.road.level==5 then self.edge:draw(SceneTime.animation(sim),self.view) end
		if self.columns and self.environment then Cool.cityFrame(self.columns,self.camera,-self.view.LightDirection.Unit) end
		if self.vortex then
			local clock=SceneTime.animation(sim)+(sim.renderRemainder or 0)
			for _,layer in self.vortex do
				layer.part.CFrame=layer.rest*CFrame.Angles(0,Cool.vortex(clock,layer.cloud),0)
			end
		end
	elseif self.sun then
		self.sun.Position=S(.715+lead.X*.13,.25+lead.Y*.14)
		self.city.Position=S(-.25-lead.X*.1,.43+lead.Y*.15)
	end
	if figure then self:portal(sim,cut,figure)
	elseif self.back and self.road.sky then
		if self.environment then
			Local.reflect(self.camera,-self.view.LightDirection.Unit,self.envTick,cut,self.id,self.windmill)
		elseif self.litFull and self.paint then
			Local.reflect(self.camera,-self.view.LightDirection.Unit,self.paintTick,false,self.id,self.windmill,true)
		end
	end
	-- Resolve visibility against this frame's eye, including the first
	-- frame after a reset or a jump to a distant checkpoint.
	Detail.items(self,sim,s,riding)
	self.hud.root.Visible=not menu and not riding
	if riding then
		self.props:draw(sim,self.paint,cut)
		self.fx:draw(sim,p,instant,dt,input)
		if phone then self.finish:draw(sim,winKey,pad,mobile) end
	elseif not menu then feedback(self.hud,sim,p) end
	if self.lesson and input and not self.stationEye then self.lesson:draw(sim,p,input,mobile) end
	if self.road.native and self.road.level==5 then Local.steel(self.camera,self.scene.AbsoluteSize.Y,self.id) end
	if self.composite then self.composite:draw(sim) end
end
function Display:destroy()
	if self.lines then self.lines:destroy() end
	if self.composite then self.composite:destroy() end
	if self.compat then self.compat:destroy() end
	if self.edge then self.edge:destroy() end
	if self.lesson then self.lesson:destroy() end
	if self.dancer and self.dancer.window then self.dancer.window:destroy() end
	self.finish:clear()
	if self.props then self.props:release(true) end
	if self.fx then self.fx:destroy() end
	for _,m in self.ghosts do m:Destroy() end
	for _,t in self.tiles do t.m:Destroy() end
	for _,m in self.items do m:Destroy() end
	for _,v in self.actors do
		if v.finish and (not self.road.sharedFinish or self.id==1) then v.finish:destroy() end
		v.coffin:Destroy()
		v.skeleton:Destroy()
	end
	self.root:Destroy()
end
Display.ui=ui
Display.rect=rect
Display.label=label
return Display
