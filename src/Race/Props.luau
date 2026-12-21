-- Keep the visible pickup and its collision capsule at the same animated socket.
local SceneTime=require(script.Parent.SceneTime)
local Cool=require(script.Parent.Cool)
local Hull=require(script.Parent.Hull)
local Reward=require(script.Parent.Reward)
local Local=require(script.Parent.LocalMeshes)
local Shadow=require(script.Parent.Shadow)
local Sun=if script.Parent.Sun then require(script.Parent.Sun) else nil
local Checkpoint=if script.Parent.CheckpointLight then require(script.Parent.CheckpointLight) else nil
local Portal=if script.Parent.PortalLight then require(script.Parent.PortalLight) else nil
local Token=if script.Parent.TokenView then require(script.Parent.TokenView) else nil
local Props={}
Props.__index=Props
local C,A=CFrame.new,CFrame.Angles
local rgb=Color3.fromRGB
-- CheckpointPortal on the Orb prefab, resources.assets:2978.
local rose,green=Color3.new(.992647052,.167874113,.4579667),Color3.new(.5724138,1,.08823532)
local function contact(model)
	local part=Instance.new("Part")
	part.Name="TokenShadow"
	part.Shape=Enum.PartType.Cylinder
	part.Anchored=true
	part.CanCollide,part.CanQuery,part.CanTouch=false,false,false
	part.CastShadow=false
	part.Color=rgb(25,14,42)
	part.Transparency=1
	part.Parent=model
	return part
end

function Props.new(display,road)
	local self=setmetatable({items={},phone={},poses={},camera=display.camera,id=display.id,view=display.view},Props)
	if not road.native then return self end
	if Token then self.tokens=Token.new(Local.metal,road,display) end
	for i,model in display.items do
		local item=road.items[i]
		local k=item.kind
		if k~=0 and k~=2 and k~=3 and k~=5 and k~=6 then continue end
		local record={kind=k,root=model,base=item.cf,parts={},source=item}
		-- Both rings in the running level point back along the spline.
		-- Rotate around the socket, not the asymmetric hand's mesh centre.
		if k==2 then
			record.base=item.cf*A(0,math.pi,0)
			record.level=road.level
			record.depth=Local.gateLight and Local.gateLight(i,display.id)
			record.hardware=Checkpoint and Local.checkpoint and Local.checkpoint(i,display.id)
			record.sun=math.clamp(record.base.LookVector:Dot(-display.view.LightDirection.Unit),0,1)
			record.palm=C(item.size*Vector3.new(.024467386,.010661153,.021851745))
		end
		for _,part in model:GetChildren() do
			local desc={part=part,at=part.CFrame,color=part.Color,alpha=part.Transparency,size=part.Size}
			desc.metal=record.hardware and record.hardware[part.Name]
			desc.deferred=k==3 or (k==2 and (part.Name=="portal" or part.Name:sub(1,10)=="checkpoint"))
			desc.offset=item.cf:ToObjectSpace(part.CFrame)
			if part.Name=="portal" and Local.image("Ride_portalLive") then
				local live=part:Clone()
				live.Name="ChargedSwirl"
				live.Transparency=1
				live.Color=rgb(255,255,255)
				Local.rideTexture(live,true,"portalLive")
				live.Parent=model
				desc.live={part=live}
				if Portal then
					desc.palette=Portal.palette(road.level,false)
					desc.live.palette=Portal.palette(road.level,true)
				end
			elseif part.Name=="batteryIndicator1" then
				-- The authored scale is .99371. The fill grows from one end
				-- of the socket, not from the centre of the flattened mesh.
				desc.pivot=.120687*item.size.X-desc.offset.X
			end
			table.insert(record.parts,desc)
		end
		if k==2 or k==3 then
			-- One sphere per socket, including the animated hands and
			-- battery. Keep the moving parts together when a gate is
			-- briefly visible across a bend of the course.
			local radius=0
			for _,e in record.parts do
				local reach=e.offset.Position.Magnitude+.5*e.size.Magnitude
				if e.pivot then reach+=math.abs(e.pivot) end
				radius=math.max(radius,reach)
			end
			record.radius=if k==2 then radius+2*record.palm.Position.Magnitude+.016*item.size.Y+.5
				else radius*2+.5
		end
		if k==0 or k==5 or k==6 then
			local radius=0
			for _,entry in record.parts do
				-- The source viewport is hidden. Hand the bob, spin and tint
				-- directly to its visible copy. Avoid two property writes and
				-- an engine readback on every face of every pickup.
				entry.Name=entry.part.Name
				entry.CFrame,entry.Color=entry.at,entry.color
				self.poses[entry.part]=entry
				radius=math.max(radius,entry.offset.Position.Magnitude+.5*entry.size.Magnitude)
			end
			-- Include the maximum elastic pulse and the full bob trajectory.
			record.radius=radius*1.25+.15*item.bob.Magnitude+.25
			record.receiver=Shadow.receiver(road,item,display.view.LightDirection.Unit)
			if record.receiver then record.shadow=contact(model) end
		end
		self.items[i]=record
	end
	-- Goal.Update points the phone toward the oncoming player. Keep the
	-- collision frame oriented along travel as required by the solver.
	local goal=road.goal
	local facing=goal*A(0,math.pi,0)
	for _,tile in display.tiles do
		for _,part in tile.m:GetChildren() do
			if part.Name=="IphoneGoalMat" or part.Name=="tinderCap" then
				if part.Name=="tinderCap" then self.screen=part end
				table.insert(self.phone,{part=part,key="Ride_"..part.Name,at=part.CFrame,face=facing*goal:ToObjectSpace(part.CFrame),color=part.Color})
			end
		end
	end
	return self
end

local function activate(item,visible)
	if item.visible==visible then return end
	item.visible=visible
	for _,entry in item.parts do
		if entry.deferred then Local.visibleTexture(entry,visible) end
		if entry.live then Local.visibleTexture(entry.live,visible) end
	end
end
function Props:mount(i,visible)
	local item=self.items[i]
	if not item then return end
	self.active=self.active or {}
	self.active[i]=if visible then item else nil
	if not visible and (item.kind==2 or item.kind==3) then activate(item,false) end
end

function Props:release(destroy)
	if self.tokens then self.tokens:clear(destroy) end
	for _,entry in self.phone do Local.finishTexture(entry,0) end
	for _,item in self.items do activate(item,false) end
end

function Props:set(active)
	if not active then self:release() end
	for _,entry in self.phone do
		local part=entry.part
		part.CFrame=if active then entry.face else entry.at
		if active then
			entry.phase=nil
			Local.finishTexture(entry,0)
		else
			Local.rideTexture(part,false)
			part.Color=entry.color
		end
	end
	for _,item in self.items do
		item.hit=nil
		item.factor=nil
		if item.shadow then item.shadow.Transparency=1 end
		for _,entry in item.parts do
			local p=entry.part
			if entry.Name then entry.CFrame,entry.Color=entry.at,entry.color end
			if entry.live then entry.live.part.Transparency=1 end
			if p.Name=="portal" then Local.rideTexture(p,active) end
			if active then
				if item.kind==2 then p.CFrame=item.base*entry.offset end
				if p.Name=="portal" then p.Color=rgb(255,255,255) p.Transparency=.1
				elseif entry.metal then p.Color=rgb(255,255,255)
				elseif p.Name=="checkpoint" or p.Name=="checkpointHand" or p.Name=="checkpointLining" then p.Color=rgb(255,228,234)
				elseif p.Name=="batteryIndicator1" then p.Color=rose end
			else
				p.CFrame,p.Color,p.Size,p.Transparency=entry.at,entry.color,entry.size,entry.alpha
			end
		end
	end
end

local function portal(item,time,collected,whiteDome,cam,sun,view,paint,cut)
	if collected and not item.hit then item.hit=time end
	local dt=if item.hit then math.max(0,time-item.hit) else 0
	-- resources.assets:2978 has two Hermite keys (slopes 2 and 0)
	-- over half a second. Integrate the speed curve for the swirl.
	local u=math.min(1,dt/.5)
	local t=u*(2-u)
	local elapsed=if dt<.5 then .5*u*u*(1-u/3) else dt-1/6
	local spin=math.rad(10*time+290*elapsed)
	if item.depth then item.depth:draw(item.base,item.source.size,cam,spin,time) end
	local c=rose:Lerp(green,t)
	local warm=item.level==2 or item.level==4
	local night=item.level and item.level>=6
	local light=if warm then rgb(255,184,125) elseif night then rgb(137,116,164) else rgb(221,237,245)
	local energy=if night then .58+.43*item.sun else .90+.23*item.sun
	local sheen=if warm then .56 elseif night then .49 else .62
	local battery=c:Lerp(light,sheen)
	battery=Color3.new(math.min(1,battery.R*energy),math.min(1,battery.G*energy),math.min(1,battery.B*energy))
	-- The source uses additive blending. In the white chamber the swirl
	-- is visible only faintly over the darker road, never over the sky.
	local opacity=if whiteDome then .088 else 1
	-- CheckpointPortal.Update runs these two channels at different speeds.
	-- The prefab scale (10,10,1) is cancelled by the holder's (.1,.1,1).
	local y=item.source.size.Y*.1*(.15*math.sin(3.5*time)+.001442331)
	local holder=item.base*C(0,y,0)
	for _,entry in item.parts do
		local p=entry.part
		if p.Name=="portal" then
			p.CFrame=item.base*A(0,0,spin)*entry.offset
			if entry.live then
				local live=entry.live.part
				live.CFrame=p.CFrame
				live.Transparency=1-.98*t*opacity
				p.Transparency=1-.998*(1-t)^2*opacity
			else
				p.Color=rgb(255,254,255):Lerp(c,.44*t)
				p.Transparency=1-(.90+.07*t)*opacity
			end
		elseif p.Name=="checkpointHand" then
			local pivot=item.palm
			p.CFrame=item.base*pivot*A(0,0,math.rad(2.5)*math.sin(time))*pivot:Inverse()*entry.offset
		elseif p.Name=="batteryIndicator1" or p.Name=="checkpointBattery" or p.Name=="checkpointLining" then
			if entry.pivot then
				local fill=if item.hit then (.15+.85*t)/.99371 else 1
				local size=entry.size
				p.Size=Vector3.new(size.X*fill,size.Y,size.Z)
				p.CFrame=holder*C(entry.pivot*(1-fill),0,0)*entry.offset
				if not entry.metal then p.Color=battery end
			else p.CFrame=holder*entry.offset end
		end
		local surface=entry.metal
		if surface and (cut or paint or not surface.last or surface.battery) then
			Checkpoint.draw(surface,p,cam,sun,view,c,cut)
		end
	end
end

function Props:draw(sim,paint,cut)
	local time=SceneTime.animation(sim)
	local viewTime=time+(sim.renderRemainder or 0)
	local cam=self.camera.CFrame
	local eye=cam.Position
	if #self.phone>0 then
		local won=sim.winner==self.id
		local distance=(eye-self.phone[1].face.Position).Magnitude
		local close=distance<(if self.approach then 190 else 160)
		self.approach=close
		local phase=if won then 2 elseif close then 1 else 0
		self.distant=phase==0
		for _,entry in self.phone do Local.finishTexture(entry,phase) end
	end
	local factor=.5/math.tan(math.rad(self.camera.FieldOfView)*.5)
	local sun=-self.view.LightDirection.Unit
	for i,item in self.active or self.items do
		local mounted=self.active~=nil or item.root.Parent~=nil
		if item.kind==2 or item.kind==3 then activate(item,mounted) end
		if not mounted then continue end
		if item.kind==3 then
			Local.lightPad(i,item.source,viewTime,cam,sun,factor,self.id)
			continue
		end
		if item.kind==2 then
			if not sim.collected[i] then item.hit=nil end
			portal(item,viewTime,sim.collected[i],sim.dancer and sim.players[self.id].inside,cam,sun,self.view,paint,cut)
		else
			local amount=if sim.collected[i] then Reward.factor(sim,i,true) else 1
			local scale=math.max(.001,math.abs(amount))
			local resized=scale~=(item.factor or 1)
			item.factor=scale
			local motion=sim.motion[i]
			local at=Hull.position(item.source,viewTime,motion)
			local angle=math.rad(motion.yaw+viewTime*motion.degrees)
			local cf=C(at)*item.base.Rotation*A(0,-angle,if amount<0 then math.pi else 0)
			if Sun and sim.road.sun then
				-- Do not send a second cast shadow through a wall.
				-- The bob is vertical, so refresh when the centre moves.
				local center=cf.Position+cf.UpVector*(item.source.size.Y*scale)
				if not item.test or (center-item.test).Magnitude>.055 then
					item.test=center
					item.pass=Sun.visible(sim.road.sun,center)
				end
			end
			if item.shadow then
				local distance=(eye-cf.Position).Magnitude
				if distance<54 and item.pass~=0 then
					item.shadow.CFrame,item.shadow.Size=Shadow.project(item.receiver,cf,scale)
					item.shadow.Transparency=.62+.38*math.clamp((distance-30)/24,0,1)
				else item.shadow.Transparency=1 end
			end
			local gold,inset
			if self.tokens then gold,inset=self.tokens:offer(item,cf,cam,sun,factor,paint)
			elseif item.kind==0 then gold,inset=Cool.token(cf,cam,sun,factor) end
			for _,entry in item.parts do
				if resized then entry.part.Size=entry.size*scale end
				local offset=entry.offset
				entry.CFrame=cf*(if scale==1 then offset else C(offset.Position*scale)*offset.Rotation)
				if self.tokens then
					entry.Color=if entry.Name=="collectibleDarkMat" then inset else gold
				elseif entry.Name=="likeMat" then
					entry.Color=gold or rgb(255,212,65)
				elseif entry.Name=="repostMat" then
					entry.Color=rgb(111,237,185):Lerp(rgb(152,179,255),math.abs(math.cos(angle)))
				elseif entry.Name=="collectibleDarkMat" and item.kind==0 then
					entry.Color=inset
				end
			end
		end
	end
	if self.tokens then self.tokens:finish(cam,sun,factor,math.floor(time*60+.5),cut) end
end
return Props
