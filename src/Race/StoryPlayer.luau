local UIS=game:GetService("UserInputService")
local Http=game:GetService("HttpService")
local Story=require(script.Parent.Story)
local Roster=require(script.Parent.Roster)
local Avatar=require(script.Parent.Avatar)
local StoryView=require(script.Parent.StoryView)
local Local=require(script.Parent.LocalMeshes)
local Audio=require(script.Parent.Audio)
local Station=require(script.Parent.Station)
local Player={}
Player.__index=Player

local function prepare(root,state,controls,settings,callback,save)
	local lite=not settings.full
	if state.scene=="Finale" then
		return require(script.Parent.FinaleView).new(root,state,callback,lite,controls.model,settings.vhs)
	end
	local ok,view=pcall(StoryView.new,root,state,controls,settings,callback,save,lite)
	if not ok and (not lite or state.shared or state.scene=="Lounge") then
		warn("CNOLM | Loading lighter character meshes",view)
		ok,view=pcall(StoryView.new,root,state,controls,settings,callback,save,true,false,true)
	end
	if not ok then
		warn("CNOLM | Using Part characters",view)
		return StoryView.new(root,state,controls,settings,callback,save,true,true)
	end
	return view
end
local function canJoin(self)
	return not self.online and self.state.scene=="Lounge" and self.state.count==1 and not self.controls.model.handheld
		and UIS.PreferredInput~=Enum.PreferredInput.Touch and not next(self.controls.fingers)
end
function Player:command(name,slot)
	local s=self.state
	if s.scene=="Finale" then
		if name=="Menu" or (s.ready and (name=="Use" or name=="Skip")) then
			self.next="Title"
		elseif name=="Skip" then s:skip() end
		return
	end
	if s.scene=="Intro" then
		if name=="Use" then s:advanceCard() end
	elseif name=="Menu" then self.next="Pause"
	elseif name=="Use" then
		if not self.online then self.pulses[slot]=true
		elseif slot==self.online.seat then self.online:pulse() end
	elseif name=="Join" and canJoin(self) then self.add=true end
end
local function create(parent,controls,settings,room,level,n,device,ids,saved)
	local index=Http:JSONDecode(script.Parent.StoryData:WaitForChild("Index").Value)
	if not settings.vanilla and (room=="Intro" or room=="Lounge") then
		Avatar.request(index["Hero"..Roster.body.."Lite"].joints)
	end
	local state=if room=="Finale" then require(script.Parent.Finale).new(index.catalog.ending,level,n,saved)
		else Story.new(index,room,level,n,ids)
	local self=setmetatable({parent=parent,controls=controls,settings=settings,state=state,device=device,save=saved,acc=0,pulses={}},Player)
	self.control=function(name,i) self:command(name,i) end
	return self
end

-- Build only the hidden picture. Do not register inputs, start audio, pick a
-- random seed or advance the simulation until Play actually opens the bar.
function Player.preload(parent,controls,settings)
	local opts=table.clone(settings)
	local job={options=opts,pending=true}
	local function build()
		local self=create(parent,controls,opts,"Lounge",0,1)
		self.view=StoryView.new(parent,self.state,controls,opts,self.control,nil,not opts.full,nil,nil,job)
		return self
	end
	task.defer(function()
		if not job.cancelled then
			-- A low memory device can retry with the menu textures freed.
			-- Never commit a simplified scene during speculative loading.
			local ok,object=pcall(build)
			if ok then
				if job.cancelled then object:destroy() else job.object=object end
			end
		end
		job.pending=false
	end)
	return job
end
function Player.cancel(job)
	if not job then return end
	job.cancelled=true
	if job.object then job.object:destroy() job.object=nil end
end
local function take(job,parent,controls,settings,level,device)
	if job.options.full~=settings.full or job.options.vhs~=settings.vhs or job.options.vanilla~=settings.vanilla then return end
	job.claimed=true
	local deadline=os.clock()+12
	while job.pending and not job.cancelled and os.clock()<deadline do task.wait() end
	local self=job.object
	if not self or self.parent~=parent or self.controls~=controls then return end
	job.object=nil
	self.device,self.settings,self.state.level=device,settings,level
	self.view.hud.hints=settings.hints
	return self
end
function Player.new(parent,controls,settings,room,level,n,device,ids,saved,course,loungeSeed,job,online)
	local self
	if job then
		if room=="Lounge" and n==1 and not (ids or saved or course) then
			self=take(job,parent,controls,settings,level,device)
		end
		if not self then Player.cancel(job) end
	end
	self=self or create(parent,controls,settings,room,level,n,device,ids,saved)
	local state=self.state
	self.online=online
	state.online=online~=nil
	if course then state.shared=true
	elseif room=="Station" then Local.prepare(nil,true)
	elseif room=="Lounge" or room=="Finale" then Local.release() end
	self.view=self.view or prepare(parent,state,controls,settings,self.control,saved)
	if room=="Lounge" then
		local ok,bar=pcall(require(script.Parent.Bar).new,state,self.view.bank,loungeSeed)
		if not ok then self.view:destroy() error(bar) end
		self.bar=bar
		self.vanilla=settings.vanilla
		self.awaitAvatar=not online and not settings.vanilla
	end
	if course then
		-- Finish the largest transient avatar builders before mounting
		-- the track. The skin and scenery now share immutable resources.
		local ok,session,random=pcall(course.build)
		if not ok then self.view:destroy() error(session) end
		self.course=course
		course.build,course.sim=nil,session
		self.station=Station.new(state,session,course.charge,random,self.view.bank)
		self.view:connect(self.station,course.screens)
	end
	self.view.root.Visible=true
	if room~="Intro" and room~="Finale" then
		controls:start(n,device)
		controls:room(state)
	end
	Audio.room(room,level)
	self:step(0)
	return self
end
function Player:key(name,pad)
	local group,binding=self.controls.model:find(name)
	local state=self.state
	if state.scene=="Intro" then
		-- PlayerLord.CheckForMenuInput checks either jump key or one
		-- of the four face buttons, once per press.
		if binding==5 or (pad and (name=="ButtonA" or name=="ButtonB" or name=="ButtonX" or name=="ButtonY")) then
			self:command("Use")
		end
	elseif name=="M" or name=="ButtonB" then self:command("Menu")
	elseif state.scene=="Finale" then
		if name=="R" or name=="ButtonR1" then self:command("Skip")
		elseif binding==5 or name=="Return" or name=="Space" or name=="ButtonA" or name=="ButtonStart" then self:command("Use") end
	elseif state.count==1 and state.scene=="Lounge" then
		if (binding==5 and group==self.controls.model.group[2]) or (pad and name=="ButtonA" and not self.controls.model.slots[pad]) then
			self:command("Join")
		end
	end
end
function Player:join()
	local state=self.state
	self.add=false
	if not canJoin(self) or not state:addPlayer() then return end
	self.controls:start(2,self.device or 1)
	self.view:add(2,state)
	state:join(state.actors[2])
	self.controls:room(state)
	self.view.root.Parent:SetAttribute("Players",2)
end
local function picking(state)
	for _,p in state.actors do
		if p.mode=="join" or p.mode=="pick" then return true end
	end
	return false
end
local function addAvatar(self)
	local portrait
	for _,unit in self.view.units do portrait=unit.scene:addAvatar() end
	self.bar:addAvatar(if self.online then nil else portrait)
end
local function clearAvatar(self)
	for _,unit in self.view.units do unit.scene:removeAvatar() end
end
-- Freeze the cast before the first shared tick. Both displays have to
-- be able to dress guest four. A late outfit cannot change the swipe order.
function Player:prepareOnlineCast()
	if not self.online or not self.bar then return false end
	local untilTime=os.clock()+3
	while not Avatar.ready() and os.clock()<untilTime do task.wait(.1) end
	if not Avatar.ready() then return false end
	local ok=pcall(addAvatar,self)
	if not ok then clearAvatar(self) end
	return ok
end
function Player:confirmOnlineCast(fourth)
	if self.bar and not fourth and self.bar:removeAvatar() then clearAvatar(self) end
end
local function updateCast(self)
	self.vanilla=self.settings.vanilla
	-- Before selection, apply the switch when resuming the picker.
	-- Once either player has picked, keep this party and its colliders.
	for _,p in self.state.actors do
		if p.mode~="join" and p.mode~="pick" then return end
	end
	self.awaitAvatar=not self.vanilla
	if self.vanilla then
		if self.bar:removeAvatar() then clearAvatar(self) end
	else
		Avatar.request(self.view.bank.index["Hero"..Roster.body.."Lite"].joints)
	end
end
function Player:step(dt)
	local state=self.state
	local controls=self.controls
	if self.next then return self.next end
	if self.bar and self.vanilla~=self.settings.vanilla then updateCast(self) end
	-- The personal slot becomes selectable only when every live lens can
	-- render it. Neither a slow lookup nor a failed outfit blocks Play.
	-- Never materialise a new obstacle in the middle of a walk or dive.
	if self.awaitAvatar and picking(state) and Avatar.ready() then
		self.awaitAvatar=false
		local ok,err=pcall(addAvatar,self)
		if not ok then
			clearAvatar(self)
			warn("CNOLM | Could not fit the local outfit",err)
		end
	end
	if self.add then
		self:join()
		-- Initialise the new lens this very frame. Don't feed the same
		-- press to the character picker or advance the room while cloning.
		dt=0
	end
	local touch=UIS.PreferredInput==Enum.PreferredInput.Touch or next(controls.fingers)~=nil
	local pad=not touch and (controls.usingPad or UIS.PreferredInput==Enum.PreferredInput.Gamepad)
	local dim=if self.station then self.course.container.AbsoluteSize else self.parent.AbsoluteSize
	local aspect=math.max(1,dim.X)/math.max(1,dim.Y*.9)
	if self.online then
		-- The walking basis is camera-relative. Keep it identical on a
		-- portrait phone and a widescreen desktop with different graphics.
		aspect=16/9
		state.aspect,state.monitor=aspect,aspect
	elseif self.bar then
		local box=self.view.set.AbsoluteSize
		state.aspect=math.clamp(if box.Y>0 then box.X/box.Y else aspect,.75,16/9)
		local monitor=self.view.root.AbsoluteSize
		state.monitor=monitor.X/math.max(1,monitor.Y)
	end
	dt=math.min(.16,dt)
	if self.online then self.acc=self.online:remainder()
	else self.acc+=dt end
	while (if self.online then dt>0 and self.online:pending() else self.acc+1e-8>=Story.step) do
		if not self.online then self.acc=math.max(0,self.acc-Story.step) end
		if state.scene=="Finale" then
			state:tick()
			continue
		end
		local inputs=if self.online then self.online:read() else {}
		if self.station and self.online then self.view.detail:command(inputs[self.online.seat]) end
		if not self.online then
			for i,p in state.actors do
				local u=controls.model:read(i)
				if self.pulses[i] then
					u.press=true
					self.pulses[i]=nil
				end
				inputs[i]=u
			end
		end
		state:tick(inputs)
		if self.station and self.station:tick(inputs,aspect,touch and not self.online) then
			self.course.motion(self.course.sim,inputs)
		end
		if state.done then
			if not self.station then return state.done end
			break
		end
	end
	Audio.story(state)
	if self.station and self.station.started then Audio.update(self.station.sim,false) end
	if state.scene~="Intro" and state.scene~="Finale" then
		controls:room(state)
		controls:showTouch(touch,true)
	end
	if self.station and not state.done then
		self.view:course(self.course.screens,self.acc,dt,touch,pad,controls.model)
	else
		self.view:step(state,self.acc,dt,touch,pad)
		if self.station then return state.done end
	end
end
function Player:destroy()
	self.view:destroy()
end
return Player
