-- The dedicated local build has its own player. In Roblox, Music selects
-- a verified recording or the corresponding arrangement for each cue.
local Score=require(script.Parent.Score)
local Audio={}
local sounds={}
local levels={}
local old={}
local match
local host=game:GetService("SoundService")
local studio=game:GetService("RunService"):IsStudio()
local native=studio and script.Parent:GetAttribute("NativeMix")==3
local music
local stock
local notation=game:GetService("HttpService"):JSONDecode(script.Parent:WaitForChild("Notation"):WaitForChild("Index").Value)
local score=Score.new(function(cue)
	if native then print("CNOLM | Audio.3 "..cue) return end
	if music then
		local ok,msg=pcall(music.cue,music,cue)
		if not ok then
			warn("CNOLM | Music unavailable",msg)
			music:destroy()
			music=nil
			stock()
		end
	end
end,notation,native)
local effectLevel=1
local out=Instance.new("AudioDeviceOutput")
out.Name="Arcade"
out.Parent=host
if not native then
	local ok,value=pcall(function() return require(script.Parent.Music).new(out) end)
	if ok then music=value else warn("CNOLM | Stock sound fallback",value) end
end
local function sound(name,asset,gain,rate,loop)
	local a=Instance.new("AudioPlayer")
	a.Name=name
	a.Asset="rbxasset://sounds/"..asset
	levels[name]=gain
	a.Volume=gain
	a.PlaybackSpeed=rate
	a.Looping=loop==true
	a.Parent=out
	local link=Instance.new("Wire")
	link.SourceInstance=a
	link.TargetInstance=out
	link.Parent=out
	sounds[name]=a
	if loop and not native and not music then a:Play() end
end
stock=function()
	if sounds.JUMP then return end
	sound("JUMP","action_jump.mp3",.3,1.15)
	sound("LAND","action_jump_land.mp3",.23,1.18)
	sound("SHATTER","impact_explosion_03.mp3",.28,1.7)
	sound("RETRY","action_jump_land.mp3",.38,.65)
	sound("PICKUP","volume_slider.ogg",.18,1.65)
	sound("CHECKPOINT","volume_slider.ogg",.33,1.18)
	sound("PAD","action_get_up.mp3",.4,1.6)
	sound("WIND","action_falling.ogg",0,1,true)
	sound("JET","action_falling.ogg",0,1.72,true)
	sound("SELECT","volume_slider.ogg",.135,1.55)
	sound("SWIPE","action_get_up.mp3",.12,1.48)
end
if not native and not music then stock() end
local cue={["+1"]="PICKUP",["+3"]="PICKUP",["+1 LIFE"]="CHECKPOINT",SAVED="CHECKPOINT",OUT="RETRY"}
local function play(key)
	local a=sounds[key]
	if a then a.TimePosition=0 a:Play() end
end
function Audio.configure(options,action)
	local now=os.clock()
	score:settings(options,action,now)
	effectLevel=score.sfx*.1
	if native then return end
	if music then music:volume(score.music,score.sfx) return end
	for name,s in sounds do
		if not s.Looping then s.Volume=levels[name]*effectLevel end
	end
	if action and action~="music" and action~="starting" then play("SELECT") end
end
function Audio.room(room,level)
	score:room(room,os.clock())
	if music and room=="Station" then music:prime(tostring(level)) end
end
local fallback={phone="CHECKPOINT",glass="SHATTER",launch="LAND",actorDive="JUMP"}
function Audio.story(state)
	local now=os.clock()
	for _,event in state.cues do
		local id=score:story(event[1],state.level,now)
		if not native and not music and id then play(fallback[id] or string.upper(id)) end
	end
	score:keep(now)
	table.clear(state.cues)
end
function Audio.title(paused)
	if paused then score:keep(os.clock()) else score:step(nil,os.clock()) end
end
function Audio.fixed(sim)
	score:fixed(sim)
end
local function muteStock()
	if sounds.WIND then
		sounds.WIND.Volume=0
		sounds.JET.Volume=0
	end
end
function Audio.pause()
	score:pause()
	muteStock()
end
function Audio.update(sim,muted)
	if muted then
		if music then music.fx:begin(false) end
		muteStock()
		return
	end
	score:step(sim,os.clock())
	if native or music then return end
	local speed,boost=0,0
	if match~=sim then match=sim old={} end
	if not muted then
		if sim.phase=="won" and not old.won then play("CHECKPOINT") old.won=true end
		if sim.phase=="race" then
			for i,p in sim.players do
				local prev=old[i]
				if prev and prev.event~=p.eventId then play(cue[p.notice] or p.notice) end
				if prev and not prev.ground and p.ground and p.land>0 then play("LAND") end
				old[i]={ground=p.ground,event=p.eventId}
				if p.mode=="ride" then
					speed=math.max(speed,p.speed)
					if p.boostTime>0 or p.diving then boost=1 end
				end
			end
		end
	end
	sounds.WIND.Volume=math.min(.14,speed*.004)*effectLevel
	sounds.WIND.PlaybackSpeed=math.min(1.6,.48+speed*.019)
	sounds.JET.Volume=.24*boost*effectLevel
end
return Audio
