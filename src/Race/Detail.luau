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

-- Screen-space probes on both lanes showed bursts of identical frames
-- followed by a jump when both viewports invalidated on every render.
-- Alternate stable views. Spawn, cuts and the winner always draw now.
-- This function is called after inputs, physics and both camera samples.
function Detail:lane(sim,views,dt,resize)
	if #views~=2 or resize or dt<=0 or sim.phase~="race" or sim.firstOut then
		self.nextView=nil
		return 0
	end
	for i,d in views do
		local p=sim.players[i]
		if d.sim~=sim or d.respawns~=p.respawns or d.litMode~=p.mode or d.litInside~=p.inside then
			self.nextView=nil
			return 0
		end
	end
	local side=self.nextView or 2
	self.nextView=3-side
	return side
end
function Detail:advance(d,side,dt)
	if side~=0 and side~=d.id then
		d.frameGap=dt
		return nil
	end
	local elapsed=dt+(d.frameGap or 0)
	d.frameGap=nil
	return elapsed
end

-- Only the frequency of material uploads changes. Every camera, item,
-- hand and bone still moves on the same timeline. Use elapsed ticks
-- instead of modulus so a 30 Hz render cannot starve half the slots.
function Detail.lights(display,tick,full,cut)
	if cut or not display.envTick or tick<display.envTick or display.litFull~=full then
		display.litFull=full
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
	display.paint=tick-display.paintTick>=(if full then 1 else 4)
	display.trim=if full then display.paint else tick-display.trimTick>=4
	if display.trim then display.trimTick=tick end
	display.environment=tick-display.envTick>=(if full then 2 else 5)
	display.disc=tick>=display.nextDisc
	if display.disc then display.nextDisc=tick+(if full then 2 else 5) end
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
		if d> -24 then
			if riding and sim.road.native and item.kind==2 then
				-- Large rings stay visible across switchbacks, regardless of
				-- the intervening length of spline.
				local offset=item.cf.Position-eye.Position
				local gate=props and props.items[i]
				-- Once touched keep the light and its timer live, including
				-- on the second player's approach to the same ring.
				visible=offset.Magnitude<720 and (sim.collected[i]==true or not gate or not gate.radius
					or window.X<=1 or window.Y<=1 or Detail.onScreen(offset,eye,horizontal,vertical,gate.radius))
			elseif d<250 and (not sim.collected[i] or sim.shrinking and sim.shrinking[i]~=nil) then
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
