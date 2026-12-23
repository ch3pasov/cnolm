-- Loader/mainData. The three five-second cards and the last one-second
-- fade share a clock and per-card input guard across both delivery paths.
local Clock={seconds=16}
function Clock.begin(self)
	self.card,self.cardStart=1,0
	table.insert(self.cues,{"intro"})
end
function Clock.advance(self)
	if self.scene=="Intro" and self.card<=3 and self.frames-self.cardStart>=60 then
		self.menuPress=true
	end
end
function Clock.tick(self)
	local age=self.frames-self.cardStart
	if self.card==4 then
		if age>=60 then self.done="Title" end
	elseif self.menuPress or age>=300 then
		self.cleared=self.menuPress and age<300
		self.menuPress=nil
		self.card+=1
		self.cardStart=self.frames
		if self.card==2 then table.insert(self.cues,{"snake"})
		elseif self.card==3 then table.insert(self.cues,{"arcane"}) end
	end
end
return Clock
