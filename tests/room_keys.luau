-- Walk the keyboard route printed in the demo, accounting for different
-- starting points. Pass real directional buttons, not vectors to the door.
local serde = require("@lune/serde")
local fs = require("@lune/fs")
local Story = require("../src/Race/Story")
local rooms = serde.decode("json",fs.readFile("src/Race/StoryData/Index.txt"))
local idle = {{x=0,y=0}}
local jump = {{x=0,y=0,press=true}}
local left = {{x=-1,y=0}}
local right = {{x=1,y=0}}
local forward = {{x=0,y=1}}
local glass = {{x=1,y=0,divePress=true,dive=true}}
local hold = {{x=1,y=0,dive=true}}
local function run(scene,n,input)
	for _=1,n do
		scene:tick(input or idle)
		if scene.done then break end
	end
end
local function party(scene,avatar)
	local ids,doors=scene:party()
	assert(#ids==1 and ids[1]==avatar,"selection lost")
	return doors[1]
end

local loungeTrials,stationTrials=0,0
for avatar=1,3 do
	for _,duration in {1,4,8,12} do
		local s=Story.new(rooms,"Lounge",0,1)
		local actor=s.actors[1]
		run(s,145)
		run(s,1,jump)
		run(s,96)
		if avatar~=1 then run(s,6,if avatar==2 then left else right) end
		run(s,90)
		assert(actor.id==avatar and actor.mode=="pick")
		run(s,1,jump)
		run(s,90)
		run(s,240,right)
		run(s,1,glass)
		run(s,duration-1,hold)
		run(s,48,right)
		run(s,92)
		assert(actor.mode=="dive" and actor.outside and actor.ground)
		run(s,1,jump)
		run(s,85)
		assert(actor.mode=="walk")
		run(s,280,forward)
		assert(s.done=="Station",string.format("missed bin, hero %d, V held %d ticks",avatar,duration))
		party(s,avatar)
		loungeTrials+=1
	end
	for level=0,8 do
		local function board(door,wait,side,ticks,press)
			local s=Story.new(rooms,"Station",level,1,{avatar})
			run(s,wait)
			if press then
				run(s,1,jump)
				run(s,100)
				assert(s.actors[1].mode=="walk")
			end
			run(s,ticks,side)
			run(s,610,forward)
			assert(s.done=="Race" and party(s,avatar)==door,
				string.format("missed %d, hero %d, level %d, turn %d, wait %d",door,avatar,level,ticks,wait))
			stationTrials+=1
		end
		-- Hold W while falling, after landing, or after getting up with C.
		for _,wait in {0,137,205,221,352} do board(1,wait,idle,0,false) end
		board(1,228,idle,0,true)
		board(1,228,left,26,true)
		for _,ticks in {155,165,180,195,212,228,240} do board(2,228,right,ticks,true) end
	end
end
assert(loungeTrials==12 and stationTrials==378)
print(string.format('{"avatars":3,"lounge":%d,"rails":2,"stages":9,"station":%d}',loungeTrials,stationTrials))
