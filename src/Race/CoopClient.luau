-- The game still owns both local views. This adapter samples a single
-- physical lane, then lets the cabinet consume only agreed pairs of inputs.
local Stream=if game then require(script.Parent.CoopStream) else require("./CoopStream")
local Client={}
Client.__index=Client

local function platform(gui,callback)
	local player=game:GetService("Players").LocalPlayer
	local social=game:GetService("SocialService")
	local store=game:GetService("ReplicatedStorage")
	local io={menu=require(script.Parent.CoopMenu).new(gui,callback),avatar=require(script.Parent.Avatar).use}
	local input=game:GetService("UserInputService")
	function io.touch() return input.PreferredInput==Enum.PreferredInput.Touch end
	-- Look only at friends already playing this place. No account names,
	-- social graph or destinations outside CNOLM go to the game server.
	function io.friends(done)
		task.defer(function()
			local ok,rows=pcall(function() return player:GetFriendsInUniverseAsync() end)
			local jobs={}
			if ok and type(rows)=="table" then
				for _,row in rows do
					local job=row.GameId
					if row.PlaceId==game.PlaceId and type(job)=="string" and job~=game.JobId
						and not table.find(jobs,job) then table.insert(jobs,job) end
				end
			end
			if gui.Parent then done(jobs) end
		end)
	end
	function io.connect(receive,attach)
		task.defer(function()
			local remote=store:WaitForChild("CNOLMOnline",90)
			if not remote or not gui.Parent then return end
			local sub=remote.OnClientEvent:Connect(receive)
			gui.Destroying:Connect(function() sub:Disconnect() end)
			attach(function(...) remote:FireServer(...) end)
		end)
	end
	function io.invite(token,valid,failed)
		task.defer(function()
			local ok,allowed=pcall(social.CanSendGameInviteAsync,social,player)
			if not valid() then return end
			if not ok or not allowed then failed() return end
			local options=Instance.new("ExperienceInviteOptions")
			options.LaunchData="cnolm:"..token
			local sent=pcall(social.PromptGameInvite,social,player,options)
			options:Destroy()
			if not sent and valid() then failed() end
		end)
	end
	return io
end

local notices={
	left="The other player left the game.",
	timeout="The connection timed out. Try again.",
	busy="Please wait a moment, then try again.",
	unavailable="Matchmaking is unavailable. Try again later.",
	expired="That invitation has expired.",
	travel="Could not reach the server. Please try again.",
	sync="The two games lost sync. Please reconnect.",
	invite="Roblox invites are unavailable for this account.",
}
local cancel={[3]={"cancel","CANCEL"}}
local leave={[3]={"leave","LEAVE CO-OP"}}
local matchAction={quick="QUICK MATCH",host="INVITE A FRIEND",join="JOIN FRIEND"}
local function atTitle(self)
	local t=self.title
	return t.visible and not t.open and not t.starting and not t.settings.vanilla
end
function Client.new(gui,title,controls,hooks,adapter)
	local self=setmetatable({gui=gui,title=title,controls=controls,hooks=hooks,
		inbox={},delay=0,steps=0,age=0},Client)
	local io=adapter or platform(gui,function(action) self:action(action) end)
	self.io,self.menu=io,io.menu
	-- Reserve the title slot before the first fade. Connect during the cards,
	-- but only process an arrival once the title can actually be replaced.
	title.onCoop=function() self:lobby() end
	io.connect(function(...)
		table.insert(self.inbox,table.pack(...))
	end,function(send)
		self.send=send
		send("hello")
	end)
	return self
end

function Client:show(page,heading,note,choices,progress)
	local refresh=page=="lobby" and self.page==page
	self.page=page
	self.title.front.Interactable=false
	if self.title.newGame then self.title.newGame.Interactable=false end
	self.menu:show(heading,note,choices,self.title.font,progress,refresh)
end
function Client:hide()
	self.menu:hide()
	self.page=nil
	self.intent=nil
	if self.title.newGame then self.title.newGame.Interactable=true end
	if atTitle(self) then self.title.front.Interactable=true end
end
function Client:lobby()
	if self.enabled==false or self.id or self.search or not atTitle(self) then return end
	self.intent=nil
	if self.enabled==nil then
		self.connectTime=0
		self:show("connecting","ONLINE CO-OP","Connecting to the server...",{[3]={"back","BACK"}},true)
		return
	end
	if not self.offer then self.lookupIn=math.min(self.lookupIn or 0,1) end
	-- An incoming invitation should never block inviting another friend.
	local choices={{"quick",matchAction.quick},{"host",matchAction.host},{"back","BACK"}}
	if self.offer then table.insert(choices,1,{"join",matchAction.join}) end
	self:show("lobby","ONLINE CO-OP",if self.offer then "A friend is waiting for you." else "Split screen. One rider each.",choices)
end
function Client:lookForFriends(dt)
	if not self.enabled or self.studio or not self.io.friends or self.lookupActive then return end
	self.lookupIn=(self.lookupIn or 0)-dt
	if self.lookupIn>0 or self.offer or self.search or self.title.settings.vanilla then return end
	-- A player waiting at the title may not know to open the lobby
	-- first. Let that same button announce a waiting friend there too.
	local titleReady=not self.page and atTitle(self)
	if not titleReady and self.page~="lobby" and not (self.hooks.canInvite and self.hooks.canInvite()) then return end
	self.lookupActive=true
	self.io.friends(function(jobs)
		self.lookupActive=false
		self.lookupIn=15
		if #jobs==0 or self.id or self.offer or self.search or self.title.settings.vanilla then return end
		-- Bound each lookup and rotate when a lot of friends are playing.
		local sample={}
		for _=1,math.min(#jobs,4) do
			self.friendIndex=(self.friendIndex or 0)%#jobs+1
			table.insert(sample,jobs[self.friendIndex])
		end
		self.send("findFriends",sample)
	end)
end
function Client:notice(reason)
	if not atTitle(self) then return end
	self:show("notice","ONLINE CO-OP",notices[reason] or notices.unavailable,
		{[2]=if self.enabled~=false then {"again","FIND A GAME"} else nil,[3]={"back","BACK"}})
end
function Client:offered(active)
	self.offer=active
	self.title:invite(active)
	if not active and self.intent=="join" then
		self.intent=nil
		self:notice("expired")
		return
	end
	if self.page=="lobby" then self:lobby() end
end
function Client:searchFor(action)
	if not atTitle(self) or not self.enabled or self.search then return end
	if action=="join" and not self.offer then self:notice("expired") return end
	self.intent=nil
	self:waiting(action)
	self:offered(false)
	self.send("search",action,self.title.settings.tutorial)
end
function Client:waiting(kind)
	self.search=kind
	self.age=0
	local note=if kind=="host" then "Waiting for your friend..."
		elseif kind=="join" then "Connecting to your friend..."
		elseif kind=="travel" then "Joining a two-player server..."
		elseif kind=="arrival" then "Waiting for your partner..."
		else "Looking for a second rider..."
	self:show("waiting","ONLINE CO-OP",note,if kind=="travel" then {} else cancel,true)
end
function Client:invite(token)
	if self.search~="host" then return end
	if self.studio then
		self:show("waiting","INVITE A FRIEND","Choose Join Friend on the other client.",cancel,true)
		return
	end
	self.token=token
	local function valid() return self.search=="host" and self.token==token end
	self.io.invite(token,valid,function()
		if not valid() then return end
		self.send("cancel")
		self.search,self.token=nil,nil
		self:notice("invite")
	end)
end
function Client:pauseMenu()
	self:show("paused","PAUSED",if self.paused==self.seat then "You paused both screens." else "Your partner paused the game.",
		{[1]={"resume","RESUME"},[3]={"leave","LEAVE CO-OP"}})
end
function Client:action(action)
	if action=="invitation" and self.offer and not self.page and not self.id and not self.handling
		and not self.title.settings.vanilla and self.hooks.canInvite and self.hooks.canInvite() then
		self.hooks.pauseSolo()
		if atTitle(self) then self:lobby() end
		return
	end
	if not self.page or self.handling then return end
	if self.page=="switch" then
		if action=="switch" and self.intent then self:searchFor(self.intent)
		elseif action=="back" then self:lobby() end
	elseif self.page=="leaving" then
		if action=="quit" then
			self.send("leave",self.id,self.epoch)
			self:show("closing","ONLINE CO-OP","Returning to the title...",{},true)
		elseif self.paused then self:pauseMenu()
		else self:show("ready","ONLINE CO-OP","Waiting for your partner...",leave,true) end
	elseif self.page=="paused" or self.page=="ready" then
		if action=="leave" then
			self:show("leaving","LEAVE CO-OP?","This will end the run for both players.",
				{[1]={"back","STAY"},[3]={"quit","END RUN"}})
		elseif self.paused and (action=="back" or action=="resume") then
			self.send("resume",self.id,self.epoch)
		end
	elseif self.page=="waiting" then
		if self.search~="travel" and (action=="back" or action=="cancel") then
			self.search,self.token=nil,nil
			self.send("cancel")
			self:lobby()
		end
	elseif action=="back" then self:hide()
	elseif action=="again" then self:lobby()
	elseif self.page=="lobby" and (action=="quick" or action=="join" or action=="host") then
		if not atTitle(self) or (action=="join" and not self.offer) then return end
		if self.title.onResume then
			-- A search never discards the paused world. Only an accepted
			-- pair (or a transfer to a matched server) replaces that world.
			self.intent=action
			self:show("switch","START CO-OP?","Joining a match ends your current run.",
				{[1]={"back","GO BACK"},[3]={"switch",matchAction[action]}})
		else self:searchFor(action) end
	end
end
function Client:key(name)
	if self.page then
		if not self.handling then self.menu:key(name) end
		return true
	end
	if not self.id then return false end
	if self.phase~="running" then return true end
	if name=="R" or name=="ButtonR1" then self:reset() return true end
	if name=="M" or name=="ButtonB" then self:pause() return true end
	return false
end

function Client:finish(reason,who)
	local mine=who==self.seat
	self.id,self.seat,self.epoch,self.stream,self.phase=nil,nil,nil,nil,nil
	self.search,self.token,self.paused,self.seed=nil,nil,nil,nil
	self.steps,self.age=0,0
	self.controls:stop()
	self.controls.model.onlineSeat,self.controls.model.onlineFrame=nil,nil
	self.controls.model.peerDevice,self.controls.model.peerKeys=nil,nil
	self.gui:SetAttribute("OnlineSeat",nil)
	self.menu:slot(nil)
	self:hide()
	self.io.avatar(nil)
	self.hooks.finish(reason=="finale")
	if reason~="title" and reason~="finale" and not (reason=="left" and mine) then self:notice(reason) end
end
function Client:fault()
	if not self.id then return end
	self.send("fault",self.id,self.epoch)
	self:finish("sync")
end
function Client:load(epoch,scene,level,seed)
	self:hide()
	self.phase,self.epoch,self.seed="loading",epoch,seed
	self.controls.model.onlineFrame=nil
	self.paused,self.press,self.tap=nil,nil,nil
	self.age,self.delay,self.steps=0,0,0
	self.stream=Stream.new()
	self.device,self.sentKeys,self.profileDelay=nil,nil,0
	local avatar=self.hooks.load(scene,level)
	self.controls:stop()
	self.phase="ready"
	self.send("ready",self.id,epoch,avatar==true)
end
function Client:resume()
	self:hide()
	self.paused,self.press,self.tap=nil,nil,nil
	self.age,self.delay=0,0
	self.lastInput,self.sinceInput=nil,0
	self.phase="running"
	self.menu:slot(self.seat)
	self.hooks.resume()
end
function Client:receive(op,id,a,b,c,d)
	if op=="hello" then
		self.enabled,self.studio=id,a
		local t=self.title
		if not self.enabled then
			t.onCoop=nil
			if self.page=="connecting" then self:notice("unavailable") end
			if t.visible then t:layout() t:opacity(t.mainAlpha,t.panelAlpha) end
			return
		end
		if b then
			if atTitle(self) then self:waiting("arrival") else self.send("cancel") end
		elseif self.page=="connecting" then self:lobby() end
	elseif op=="offer" then self:offered(true)
	elseif op=="withdraw" then self:offered(false)
	elseif op=="expired" then
		self:offered(false)
		if self.page=="lobby" then self:notice("expired") end
	elseif op=="invite" then self:invite(id)
	elseif op=="travel" then self:waiting("travel")
	elseif op=="error" and not self.id and self.search then
		self.search,self.token=nil,nil
		self:notice(id)
	elseif op=="pair" then
		if not self.search or not atTitle(self) then self.send("leave",id,0) return end
		self.search,self.token=nil,nil
		self.id,self.seat,self.epoch=id,a,0
		self.controls.model.onlineSeat=a
		self.gui:SetAttribute("OnlineSeat",a)
		self.io.avatar(if a==2 then b else nil)
		self:offered(false)
		self:hide()
	elseif self.id and id==self.id then
		self.age=0
		if op=="end" then self:finish(a,b)
		elseif op=="load" and a>self.epoch then self:load(a,b,c,d)
		elseif a~=self.epoch then return
		elseif op=="go" then
			self.hooks.cast(b)
			self:resume()
		elseif op=="profile" then
			local device,keys=Stream.decodeProfile(b)
			if device then
				self.controls.model.peerDevice,self.controls.model.peerKeys=device,keys
			end
		elseif op=="frames" then
			if not self.stream:push(b,c) then self:fault() end
		elseif op=="pause" and self.phase=="running" then
			self.phase,self.paused="paused",b
			self.controls:stop()
			self.hooks.pause()
			self:pauseMenu()
		elseif op=="resume" and self.paused then self:resume() end
	end
end

function Client:pause()
	if self.phase=="running" then self.send("pause",self.id,self.epoch) end
end
function Client:reset()
	if self.phase=="running" then self.send("reset",self.id,self.epoch) end
end
function Client:pulse()
	if self.phase=="running" then self.press=true end
end
function Client:result()
	if self.phase=="running" then self.tap=true end
end
function Client:riding(code)
	self.send("ride",self.id,self.epoch,self.stream.used,code)
end
function Client:boundary(kind,code)
	self.steps=0
	self.phase="boundary"
	self.age=0
	self.controls:stop()
	self.hooks.pause()
	self.send("edge",self.id,self.epoch,kind,self.stream.used,code)
end
function Client:pending()
	return self.steps>0
end
function Client:read()
	self.steps-=1
	local inputs=self.stream:pop()
	self.controls.model.onlineFrame=inputs
	return inputs
end
function Client:remainder()
	return self.stream:alpha()/Stream.hz
end
function Client:syncPrompt(dt)
	self.profileDelay-=dt
	if self.profileDelay>0 then return end
	local device,keys=self.controls.model:prompt(self.seat,self.io.touch and self.io.touch())
	if device==self.device then
		if device~="keyboard" then return end
		local changed=false
		for i=1,6 do if self.sentKeys[i]~=keys[i] then changed=true break end end
		if not changed then return end
	end
	local profile=Stream.profile(device,keys)
	if not profile then return end
	self.profileDelay=.15
	self.device,self.sentKeys=device,table.clone(keys)
	self.send("profile",self.id,self.epoch,profile)
end
function Client:step(dt)
	if self.handling then return true end
	if not self.connected and not self.title.visible then return false end
	self.connected=true
	if #self.inbox>0 then
		-- Preparing a view may span several PreRender calls. Subsequent
		-- messages wait in the next inbox, in RemoteEvent order.
		self.handling=true
		local messages=self.inbox
		self.inbox={}
		for _,m in messages do
			local ok,err=pcall(self.receive,self,table.unpack(m,1,m.n))
			if not ok then
				warn("CNOLM | Co-op message failed",m[1],err)
				self:fault()
				break
			end
		end
		self.handling=false
	end
	self.menu:step(dt)
	if self.page=="connecting" then
		self.connectTime+=dt
		if self.connectTime>12 then self:notice("unavailable") end
	end
	if self.menu.invitation then
		local visible=self.offer and not self.id and not self.page and not self.title.settings.vanilla
			and self.hooks.canInvite and self.hooks.canInvite() or false
		if self.menu.invitation.Visible~=visible then self.menu.invitation.Visible=visible end
	end
	self.age+=dt
	if not self.id then
		self:lookForFriends(dt)
		if self.search and self.age>195 then
			self.search,self.token=nil,nil
			self.send("cancel")
			self:notice("timeout")
		end
		return false
	end
	if self.phase~="running" then
		if self.age>1 and not self.page then
			self:show("ready","ONLINE CO-OP","Waiting for your partner...",leave,true)
		end
		if self.age>130 then self:fault() end
		return true
	end
	if self.age>25 then self:fault() return true end
	self:syncPrompt(dt)
	self.sinceInput+=dt
	self.delay-=dt
	if self.delay<=0 then
		local u=self.controls.model:read(1)
		u.press=u.press or self.press
		u.result=self.tap
		self.press,self.tap=nil,nil
		-- The reliable relay holds axes and buttons and consumes edges
		-- exactly once. Refresh an unchanged sample every six ticks to
		-- acknowledge the stream, well inside its 48-tick window.
		local prev=self.lastInput
		if not prev or u.press or u.divePress or u.result
			or prev.x~=u.x or prev.y~=u.y or prev.jump~=u.jump or prev.dive~=u.dive
			or self.sinceInput>=.1-1e-6 then
			self.delay=math.max(0,self.delay+1/Stream.hz)
			self.lastInput,self.sinceInput=u,0
			self.send("input",self.id,self.epoch,self.stream.used,Stream.pack(u))
		else
			self.delay=0
		end
	end
	self.steps=self.stream:budget(dt,self.seat)
	return false
end
return Client
