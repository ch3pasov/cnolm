-- Source music cues. The current slot is independent of the active race
-- object so that Retry restarts playback but opening Options never does.
local Mix=if game then require(script.Parent.SoundMix) else require("./SoundMix")
local Score={}
Score.__index=Score

function Score.new(emit,index,slow)
	return setmetatable({emit=emit,index=index,slow=slow,music=10,sfx=10},Score)
end

function Score:message(event,now)
	self.sent=now
	self.emit(string.format("%s %s %d %d",event,self.slot,self.music,self.sfx))
end

function Score:settings(options,action,now)
	local m,s=math.clamp(math.round(options.music),0,10),math.clamp(math.round(options.sfx),0,10)
	if m~=self.music or s~=self.sfx then
		self.music,self.sfx=m,s
		if self.slot then self:message("gain",now) end
	end
	if action=="starting" then self.emit("hit laugh")
	elseif self.slot=="title" and self.index and action and action~="music" then
		self.emit("select")
	end
end

function Score:fixed(sim)
	if self.sim==sim and self.mix and self.phase=="race" then self.mix:sample(sim,self.sfx*.1) end
end

local sounds={
	intro="intro",arcane="arcane",swipe="swipe",select="select",
	phone="phone",glass="glass",vase="glass",bump="bump",dive="actorDive",
	board="launch",lamp="repost",laugh="laugh",
}
function Score:room(slot,now)
	assert(slot=="Intro" or slot=="Lounge" or slot=="Station" or slot=="Finale")
	self.sim,self.mix,self.prepared=nil,nil,nil
	self.phase,self.slot="waiting",slot
	self:message("play",now)
end

function Score:story(event,level,now)
	if event=="court" and self.slot=="Finale" then
		self.slot="Court"
		self:message("play",now)
	end
	if event=="board" and self.slot=="Station" then
		-- In the source the first collider to touch a coffin starts the
		-- music. The second player has an independent launch sound.
		self.slot=tostring(level)
		self.prepared=self.slot
		self:message("play",now)
	end
	local sound=sounds[event]
	if sound then self.emit("hit "..sound) end
	return sound
end

function Score:keep(now)
	if self.slot and now-self.sent>=5 then self:message("keep",now) end
end

-- A trip to the menu should not start a second track or replay the
-- launch and respawn cues. Silence just the beds and retain their state.
function Score:pause()
	local mix=self.mix
	if not mix or not mix.players[1] then return end
	local quiet="0,0,0,0,100000"
	self.emit("ride "..quiet..(if mix.players[2] then " "..quiet else ""))
	-- Resume can land on the same simulation tick, with unchanged gains.
	mix.lastMessage,mix.last=nil,-1
end

function Score:step(sim,now)
	local slot=if sim then tostring(sim.road.level or 1) else "title"
	if self.slot~=slot or self.sim~=sim then
		self.sim,self.slot=sim,slot
		self.phase="race"
		self.mix=if self.index and sim then Mix.new(self.index,self.slow) else nil
		if self.prepared~=slot then self:message("play",now) end
		self.prepared=nil
	else self:keep(now) end
	if not sim or not self.mix then return end
	self:fixed(sim)
	self.mix:flush(self.emit)
	if self.phase~=sim.phase and (sim.phase=="won" or sim.phase=="lost") then
		self.emit(sim.phase)
	end
	self.phase=sim.phase
end

function Score:stop()
	if self.slot then self.emit("stop") end
	self.slot,self.mix,self.sim,self.prepared=nil,nil,nil,nil
end
return Score
