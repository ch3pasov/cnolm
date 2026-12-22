-- Usage: lune run tools/routes 1 [temporary-route.json] [logging-interval] [out] [test] [rail] [prior charge]
local args=require("@lune/process").args
local fs=require("@lune/fs")
local serde=require("@lune/serde")
local Road=require("../src/Race/Road")
local Sim=require("../src/Race/Simulation")
local Input=require("../src/Race/InputModel")
local stages=require("../src/Race/Courses")
local Rider=require("../tests/Rider")
local id=tonumber(args[1]) or 1
local road=Road.new(require("../src/Race/"..stages[id].module))
local route=if args[2] and args[2]~="-" then serde.decode("json",fs.readFile(args[2])) else nil
local rate=tonumber(args[3]) or 120
local station=args[6]=="station" and require("../tests/StationRuns")
if station and not route then route=station.plan(id,Rider.routes[id]) end
local pilot=Rider.new(road,route)
local sim=Sim.new(road,1,id==0)
if args[6] then
	local catalog=serde.decode("json",fs.readFile("src/Race/StoryData/Index.txt")).catalog
	require("../src/Race/Boarding").start(sim,catalog,{if station then station.doors[id] else assert(tonumber(args[6]))},{tonumber(args[7]) or 0})
end
local model=Input.new()
local p=sim.players[1]
local old,mode,ground,cp,chunk,event="",p.mode,p.ground,0,0,0
local nearest,localEnd=math.huge,nil
local stream={}
for i=1,9000 do
	local f,pos=p.frame,p.pos
	local m=pilot:read(p)
	Rider.feed(model,m)
	local command=model:read(1)
	assert(command.x==m.x and command.y==m.y and command.jump==m.jump and command.press==m.press and command.dive==m.dive)
	local mask=(if m.x<0 then 1 elseif m.x>0 then 2 else 0)+(if m.y>0 then 4 elseif m.y<0 then 8 else 0)
		+(if m.jump then 16 else 0)+(if m.dive then 32 else 0)
	if stream[#stream]==mask then stream[#stream-1]+=1 else stream[#stream+1]=1 stream[#stream+1]=mask end
	local height=(pos-f.p):Dot(f.u)
	local side=(pos-f.p):Dot(f.r)
	local inc=(pos-road.goal.Position).Magnitude
	if inc<nearest then nearest=inc localEnd=road.goal:PointToObjectSpace(pos) end
	local status=if m.jump then "C" elseif m.dive then "V" else "-"
	if rate>0 and (i%rate==1 or old~=status or p.mode~=mode or f.chunk.id~=chunk or sim.checkpoint~=cp
		or (ground~=p.ground and (p.air>.2 or p.ground)) or p.eventId~=event or p.mode=="wait" or sim.phase~="race") then
		print(string.format("%4d %d.%03d %6.1f %5.1f %5.1f %5.1f %5.1f  %s %s %4s %d %d %s %s",i,f.chunk.id,f.tf*1000,f.s,side,height,
			p.vel:Dot(f.r),p.vel.Y,p.ground and "G" or " ",status,p.mode,p.speed,p.charge*100,
			p.eventId~=event and p.notice or "-",p.contactTime and p.age-p.contactTime<.05 and p.contactName or "-"))
	end
	old,mode,ground,cp,chunk,event=status,p.mode,p.ground,sim.checkpoint,f.chunk.id,p.eventId
	if sim.phase~="race" or p.mode=="wait" or p.mode=="out" then break end
	sim:tick({command})
end
if args[4] and args[4]~="-" then fs.writeFile(args[4],serde.encode("json",stream)) end
print(string.format("level %d %s %s %.2fs s %.1f, cp %d, %d points, %d lives, nearest %.2f at %.1f %.1f %.1f",id,sim.phase,p.mode,sim.time,p.frame.s,
	sim.checkpoint,p.points,p.lives,nearest,localEnd.X,localEnd.Y,localEnd.Z))
if args[5]=="test" then
	assert(sim.phase=="won" and sim.winner==1 and p.respawns==1 and p.lives>=4,"Route failed on "..stages[id].name)
	assert(if id==8 then p.sticky and p.mode=="bones" else p.atGoal and p.mode=="ride","Wrong finish")
end
