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
local function atTitle(self)
	local t=self.title
	return t.visible and not t.onResume and not t.open and not t.starting and not t.settings.vanilla
end
function Client.new(gui,title,controls,hooks,adapter)
	local self=setmetatable({gui=gui,title=title,controls=controls,hooks=hooks,
		inbox={},delay=0,steps=0,age=0},Client)
	local io=adapter or platform(gui,function(action) self:action(action) end)
	self.io,self.menu=io,io.menu
	io.connect(function(...)
		table.insert(self.inbox,table.pack(...))
	end,function(send) self.send=send end)
	return self
end

function Client:show(page,heading,note,choices,progress)
	self.page=page
	self.title.front.Interactable=false
	self.menu:show(heading,note,choices,self.title.font,progress)
end
function Client:hide()
	self.menu:hide()
	self.page=nil
	if atTitle(self) then self.title.front.Interactable=true end
end
function Client:lobby()
	if not self.enabled or self.id or self.search or not atTitle(self) then return end
	local choices=if self.offer then {{"join","JOIN FRIEND"},{"quick","QUICK MATCH"}}
		else {{"quick","QUICK MATCH"},{"host","INVITE A FRIEND"}}
	choices[3]={"back","BACK"}
	self:show("lobby","ONLINE CO-OP",if self.offer then "A friend is waiting for you." else "Split screen. One rider each.",choices)
end
function Client:notice(reason)
	if not atTitle(self) then return end
	self:show("notice","ONLINE CO-OP",notices[reason] or notices.unavailable,
		{[2]={"again","FIND A GAME"},[3]={"back","BACK"}})
end
function Client:offered(active)
	self.offer=active
	self.title:invite(active)
	if self.page=="lobby" then self:lobby() end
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
	if not self.page or self.handling then return end
	if self.page=="leaving" then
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
		self:waiting(action)
		self:offered(false)
		self.send("search",action,self.title.settings.tutorial)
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
	local avatar=self.hooks.load(scene,level)
	self.controls:stop()
	self.phase="ready"
	self.send("ready",self.id,epoch,avatar==true)
end
function Client:resume()
	self:hide()
	self.paused,self.press,self.tap=nil,nil,nil
	self.age,self.delay=0,0
	self.phase="running"
	self.menu:slot(self.seat)
	self.hooks.resume()
end
function Client:receive(op,id,a,b,c,d)
	if op=="hello" then
		self.enabled,self.studio=id,a
		if not self.enabled then return end
		local t=self.title
		t.onCoop=function() self:lobby() end
		if t.visible then
			t:layout()
			t:opacity(t.mainAlpha,t.panelAlpha)
		end
		if b then
			if atTitle(self) then self:waiting("arrival") else self.send("cancel") end
		end
	elseif op=="offer" then self:offered(true)
	elseif op=="withdraw" then self:offered(false)
	elseif op=="expired" then self:notice("expired")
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
	return (if self.stream.stalled then 1 else self.stream.time)/Stream.hz
end
function Client:step(dt)
	if self.handling then return true end
	if self.send and not self.connected and self.title.visible then
		self.connected=true
		self.send("hello")
	end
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
	self.age+=dt
	if not self.id then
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
	self.delay-=dt
	if self.delay<=0 then
		self.delay=math.max(0,self.delay+1/Stream.hz)
		local u=self.controls.model:read(1)
		u.press=u.press or self.press
		u.result=self.tap
		self.press,self.tap=nil,nil
		self.send("input",self.id,self.epoch,self.stream.used,Stream.pack(u))
	end
	self.steps=self.stream:budget(dt)
	return false
end
return Client
