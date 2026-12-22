-- A warm player has no outgoing connection. A playing clip has exactly
-- one path to the shared limiter and never overlaps its transcription.
local Recordings={}
Recordings.__index=Recordings
local gain=.38/.8 -- The desktop mix uses .38. The sum bus already applies .8.
local doubled={slide=true,wind=true,boost=true,dive=true,jump=true,thrust=true,
	land=true,shatter=true,repost=true,respawn=true,bump=true,bumpAlt=true,
	checkpoint=true,pad=true,heart=true,actorDive=true,glass=true,launch=true}

function Recordings.new(ids,parent,wire)
	local self=setmetatable({ids=ids,parent=parent,wire=wire,warm={},pools={}},Recordings)
	local early=game:GetService("SoundService"):FindFirstChild("CNOLMOpeningAudio")
	if early then
		for _,p in early:GetChildren() do
			if ids[p.Name] and p:IsA("AudioPlayer") and p.Asset=="rbxassetid://"..ids[p.Name] then
				p.Parent=parent
				self.warm[p.Name]=p
			end
		end
	end
	return self
end
function Recordings:prime(key)
	if not self.ids[key] or self.warm[key] or self.pools[key] then return end
	local p=Instance.new("AudioPlayer")
	p.Name=key
	p.Volume=0
	p.AutoLoad=true
	p.Asset="rbxassetid://"..self.ids[key]
	p.Parent=self.parent
	self.warm[key]=p
end
function Recordings:take(key,parent,loop)
	if not self.ids[key] then return end
	local p=self.warm[key]
	if p then
		self.warm[key]=nil
	else
		p=Instance.new("AudioPlayer")
		p.Name=key
		p.Volume=0
		p.AutoLoad=true
		p.Asset="rbxassetid://"..self.ids[key]
	end
	p.Looping=loop
	p.Parent=parent
	self.wire(p,parent)
	return {player=p}
end
function Recordings:reset(clip)
	if clip and clip.active then
		clip.player.Volume=0
		clip.player:Stop()
		clip.active=nil
	end
end
function Recordings:effect(key,loop)
	local name="sfx"..key
	if not self.ids[name] then return end
	local pool=self.pools[name]
	if not pool then
		pool={next=1,limit=if key=="like" then 4 elseif doubled[key] then 2 else 1}
		self.pools[name]=pool
	end
	local i=pool.next
	pool.next=i%pool.limit+1
	if not pool[i] then pool[i]=self:take(name,self.parent,loop) end
	self:reset(pool[i])
	return pool[i]
end
function Recordings:play(clip,time,volume,speed)
	local p=clip.player
	if not p.IsReady then
		self:reset(clip)
		return false
	end
	p.PlaybackSpeed=speed
	p.Volume=volume*gain
	if not clip.active then
		-- Seek once on hand-off, never once per frame. Small encoder
		-- padding differences must not restart a nearly finished hit.
		local length=p.TimeLength
		if not p.Looping and length>0 and time>=length then return true end
		p.TimePosition=if length>0 and p.Looping then time%length else time
		p:Play()
		clip.active=true
	end
	return true
end
return Recordings
