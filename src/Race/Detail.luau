-- A user-selected detail setting takes precedence over both the Roblox
-- graphics level and automatic load shedding. Never touch physics ticks.
local Detail={}
Detail.__index=Detail
function Detail.new()
	return setmetatable({focused=true},Detail)
end
function Detail:reset(level)
	self.manual=false
	self.low=level~=nil and level>=1 and level<=3
	self:restart()
	return not self.low
end
function Detail:restart()
	self.warm=1.5
	self.pressure=0
	self.pauseGuard=0
	self.period,self.limited,self.previous,self.urgent=nil,nil,nil,nil
	self.waiting,self.idleGap,self.idleTime=nil,nil,nil
end
function Detail:focus(value)
	self.focused=value
	self:restart()
end
function Detail:choose()
	self.manual=true
end
-- Ignore level loads, window switches, two or three bad frames, and
-- displays capped at 30 Hz with ample headroom. A sustained sub-26 Hz
-- render or a busy client at 30 Hz is enough to enter the low preset.
function Detail:observe(dt,cost)
	if self.manual or self.low or not self.focused or dt<=0 then return false end
	-- Allow one long pause for loading. On a severely limited device the
	-- following frames can also take >160 ms. Resetting the timer on
	-- every one would keep the most expensive mode enabled indefinitely.
	if dt>.16 and self.pauseGuard<=0 then
		self:restart()
		self.pauseGuard=6
		return false
	end
	dt=math.min(dt,.16)
	self.pauseGuard=math.max(0,self.pauseGuard-dt)
	if self.warm>0 then self.warm-=dt return false end
	local slow=dt>1/26 or (dt>1/35 and cost>.009)
	self.pressure=math.max(0,self.pressure+dt*(if slow then 1 else -2))
	if self.pressure<3 then return false end
	self.low=true
	return true
end

-- Called for each committed online input, including catch-up ticks.
-- Present both endpoints of a new gesture. At zero remainder the
-- interpolation is still showing the previous simulation sample.
function Detail:command(u)
	local last=self.previous
	if u.press or u.divePress or not last or u.jump~=last.jump or u.dive~=last.dive
		or math.abs(u.x-last.x)>.15 or math.abs(u.y-last.y)>.15 then
		self.urgent=2
	end
	self.previous=u
end

-- Screen-space probes on both lanes showed bursts of identical frames
-- followed by a jump when both viewports invalidated on every render.
-- Alternate stable views. Spawn, cuts and the winner always draw now.
-- This function is called after inputs, physics and both camera samples.
function Detail:lane(sim,views,dt,resize,seat,waiting)
	local wake=self.waiting~=waiting
	self.waiting=waiting
	if #views~=2 or resize or dt<=0 or sim.phase~="race" or sim.firstOut or wake then
		self.idleGap,self.idleTime=0,0
		self.nextView,self.peerTime,self.gap=nil,nil,nil
		return 0
	end
	for i,d in views do
		local p=sim.players[i]
		if d.sim~=sim or d.respawns~=p.respawns or d.litMode~=p.mode or d.litInside~=p.inside then
			self.nextView,self.peerTime,self.gap=nil,nil,nil
			return 0
		end
	end
	if seat or waiting then
		-- Keep a smooth local view where the device has headroom.
		-- Above the frame budget, spread the two cameras across frames
		-- except when a fresh command needs immediate visible feedback.
		local sample=math.min(dt,.067)
		local period=self.period or sample
		period+=(sample-period)*.12
		self.period=period
		if period>.022 then self.limited=true elseif period<.0185 then self.limited=false end
		local priority=(self.urgent or 0)>0
		if priority then self.urgent-=1 end
		-- Only a settled actor who has yet to press Jump can be idle.
		-- If their partner is far down the track, spend the spare draws
		-- there. Keep the room moving and wake both views on the first
		-- get-up tick, including a jump from the remote keyboard.
		if waiting then
			self.idleGap+=1
			self.idleTime+=dt
			if (priority and seat==waiting) or (self.idleGap>=3 and self.idleTime>=1/12-1e-6) then
				self.idleGap,self.idleTime=0,0
				return if self.limited and not priority then waiting else 0
			end
			return 3-waiting
		end
		self.gap=(self.gap or 0)+1
		self.peerTime=(self.peerTime or 0)+dt
		-- Give the other rider at least every third frame, every
		-- second below 34 Hz. Cap at 30 updates on faster displays.
		local spacing=if period>1/34 then 2 else 3
		if self.gap>=spacing and self.peerTime>=1/30-1e-6 then
			self.peerTime=math.clamp(self.peerTime-1/30,0,1/30)
			self.gap=0
			return if self.limited and not priority then 3-seat else 0
		end
		return seat
	end
	local side=self.nextView or 2
	self.nextView=3-side
	return side
end
function Detail:advance(d,side,dt)
	if side~=0 and side~=d.id then
		d.frameGap=(d.frameGap or 0)+dt
		-- The other camera is about to change the shared body mesh.
		-- Keep this view's two rigid rings on that same pose. An inside
		-- camera does not update the exterior mesh.
		if d.dancer and not d.dancer.inside and not d.sim.players[side].inside then
			d.composite:followChest(d.sim.dancer:sample(d.sim.renderRemainder).chest)
		end
		return nil
	end
	local elapsed=dt+(d.frameGap or 0)
	d.frameGap=nil
	return elapsed
end

-- Only the frequency of material uploads changes. Every camera, item,
-- hand and bone still moves on the same timeline. Use elapsed ticks
-- instead of modulus so a 30 Hz render cannot starve half the slots.
function Detail.lights(display,tick,full,cut,split)
	if cut or not display.envTick or tick<display.envTick or display.litFull~=full or display.litSplit~=split then
		display.litFull=full
		display.litSplit=split
		display.envTick,display.paintTick=tick,tick
		display.environment,display.paint,display.trim,display.disc=true,true,true,true
		-- On Lite the fine gold bevels use the same 15 Hz lighting
		-- budget as the main shell, half a period later. A cast edge
		-- overrides this schedule in VehicleLight for the entire body.
		display.trimTick=tick-2
		-- Phase the rotating disk separately from the lit character.
		-- After a cut both surfaces must be valid immediately.
		display.nextDisc=tick+(if full then 1 else 2)
		return
	end
	-- In a split race keep full geometry, shading and reflection maps,
	-- but separate their uploads. The hull moves on every displayed
	-- frame. VehicleLight also refreshes immediately at a shadow edge.
	display.paint=tick-display.paintTick>=(if not full then 4 elseif split then 2 else 1)
	display.trim=if full and not split then display.paint else tick-display.trimTick>=4
	if display.trim then display.trimTick=tick end
	display.environment=tick-display.envTick>=(if not full then 5 elseif split then 4 else 2)
	display.disc=tick>=display.nextDisc
	if display.disc then display.nextDisc=tick+(if not full then 5 elseif split then 4 else 2) end
	if display.paint then display.paintTick=tick end
	if display.environment then display.envTick=tick end
end
-- Bounding sphere enlarged by a full projected radius at the near edge.
-- Keep nearby objects and their projected contact shadows even off screen.
-- Only the display list changes. Pickup overlap and rewards use every item.
function Detail.onScreen(offset,eye,horizontal,vertical,radius)
	if offset:Dot(offset)<60*60 then return true end
	local far=offset:Dot(eye.LookVector)+radius
	return far>0 and math.abs(offset:Dot(eye.UpVector))<vertical*far+radius
		and math.abs(offset:Dot(eye.RightVector))<horizontal*far+radius
end

local behind,ahead=24,250

-- A pad can be mounted only while its track coordinate falls inside
-- this window. Sort by distance (the map is in object order) and reuse
-- one material slot for disjoint intervals, separately for each eye.
function Detail.padSlots(items)
	local pads,owner,last={},{},{}
	for i,item in items do
		if item.kind==3 then table.insert(pads,i) end
	end
	table.sort(pads,function(a,b) return items[a].s<items[b].s end)
	for _,i in pads do
		local slot=i
		for _,k in pads do
			if k==i then break end
			if last[k] and items[i].s-last[k]>ahead+behind then slot=k break end
		end
		last[slot]=items[i].s
		owner[i]=slot
	end
	return owner
end

function Detail.items(display,sim,s,riding)
	local mounted=display.mounted
	local models,props=display.items,display.props
	local camera=display.camera
	local eye=camera.CFrame
	local window=display.view.AbsoluteSize
	local vertical=math.tan(math.rad(camera.FieldOfView)*.5)
	local horizontal=vertical*window.X/math.max(1,window.Y)
	for i,item in sim.road.items do
		local d=item.s-s
		local visible=false
		if d> -behind then
			if riding and sim.road.native and item.kind==2 then
				-- Large rings stay visible across switchbacks, regardless of
				-- the intervening length of spline.
				local offset=item.cf.Position-eye.Position
				local gate=props and props.items[i]
				-- Once touched keep the light and its timer live, including
				-- on the second player's approach to the same ring.
				visible=offset.Magnitude<720 and (sim.collected[i]==true or not gate or not gate.radius
					or window.X<=1 or window.Y<=1 or Detail.onScreen(offset,eye,horizontal,vertical,gate.radius))
			elseif d<ahead and (not sim.collected[i] or sim.shrinking and sim.shrinking[i]~=nil) then
				local token=riding and props and props.items[i]
				visible=not token or not token.radius or window.X<=1 or window.Y<=1
					or Detail.onScreen(item.cf.Position-eye.Position,eye,horizontal,vertical,token.radius)
			end
		end
		if visible~=mounted[i] then
			if visible or mounted[i] then
				if display.makeItem then
					if visible then
						models[i]=display.makeItem(item,false)
						models[i].Parent=display.view
					else
						models[i]:Destroy()
						models[i]=nil
					end
				else
					models[i].Parent=if visible then display.view else nil
				end
				if props then props:mount(i,visible) end
			end
			mounted[i]=visible
		end
	end
end

return Detail
