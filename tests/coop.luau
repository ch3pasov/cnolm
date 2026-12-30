-- No Studio, network credentials, platform calls or private assets.
local Stream=require("../src/Race/CoopStream")
local Pool=require("../src/Online/Matchmaking")
local Relay=require("../src/Online/Relay")
local Router=require("../src/Online/Router")
local function empty() return {x=0,y=0} end
local function id(i) return string.format("%08x-0248-448a-99cf-000000000000",i) end
local function ticket(user,i,job)
	return {id=id(i),job=job or "a",user=user,kind="quick",tutorial=false}
end

-- Two allocators can race and the MemoryStore callback can be retried.
local a,b,c=ticket(1,1),ticket(2,2,"b"),ticket(3,3,"c")
local first=Pool.step(nil,a,0)
local claimed=Pool.step(first,b,1)
assert(not first[a.id].b and claimed[a.id].b==2 and not claimed[a.id].committed)
local twice=Pool.step(claimed,b,1)
assert(not twice[b.id] and twice[a.id].other==b.id)
local blocked=Pool.step(twice,c,2)
assert(blocked[c.id] and blocked[a.id].b==2)
assert(not Pool.find(Pool.step(twice,ticket(2,4),1),ticket(2,4)))
local left=Pool.remove(blocked,b,2)
assert(not left[a.id].b and not left[b.id])
assert(not Pool.find(Pool.remove(left,a,3),a))
local committed=Pool.step(blocked,a,3)
assert(Pool.find(committed,b).committed and not Pool.find(committed,b).localPair)
assert(not Pool.find(Pool.step(first,b,21),a))
assert(not Pool.find(Pool.step(claimed,b,25),a))
assert(Pool.find(Pool.step(claimed,b,25),b).a==2)
local info=Pool.destination(committed[a.id],4,1)
local join={SourcePlaceId=9,SourceGameId=15,TeleportData=info}
assert(Pool.invite("cnolm:"..a.id)==a.id and not Pool.invite("cnolm:../key") and not Pool.invite({}))
assert(Pool.arrival(join,1,5,1,9,15,a.id)==info)
assert(not Pool.arrival(join,3,5,1,9,15,a.id))
assert(not Pool.arrival(join,1,500,1,9,15,a.id))
assert(not Pool.arrival(join,1,5,2,9,15,a.id))
assert(not Pool.arrival(join,1,5,1,9,15,b.id))
assert(not Pool.arrival(join,1,5,1,8,15,a.id))
assert(not Pool.arrival(join,1,5,1,9,16,a.id))

-- A tap down and up can arrive before the next 60 Hz sample. Keep the
-- edge, drop the held state and never repeat it in the next sample.
local bad=buffer.create(9)
local keys={"A","D","W","S","Space","V"}
local device,decoded=Stream.decodeProfile(Stream.profile("keyboard",keys))
assert(device=="keyboard" and table.concat(keys)==table.concat(decoded))
assert(not Stream.decodeProfile("any") and not Stream.decodeProfile(buffer.create(0)))
assert(not Stream.decodeProfile(buffer.create(13)))
local forged=Stream.profile("keyboard",keys)
buffer.writeu16(forged,1,1003)
assert(not Stream.decodeProfile(forged))
buffer.writeu16(forged,1,buffer.readu16(forged,3))
assert(not Stream.decodeProfile(forged))
assert(not Stream.profile("unrecognised",keys))
assert(buffer.len(Stream.profile("touch",keys))==1)
buffer.writeu8(bad,8,64)
assert(not Stream.valid(bad) and not Stream.valid("bad") and not Stream.valid(buffer.create(10)))
for _,x in {0/0,1/0,-2,1.1} do
	assert(not Stream.valid(Stream.pack({x=x,y=0})))
	assert(not Stream.valid(Stream.pack({x=0,y=x})))
end
local channels={Stream.new(),Stream.new()}
local events={}
local function send(i,op,...)
	table.insert(events,{i,op,...})
	if op=="frames" then
		local _,last,buf=...
		assert(channels[i]:push(last,buf))
	end
end
local link=Relay.new(Stream,send,function()return 4 end,true,8)
link:load("Lounge")
link:command(1,"ready",1,true)
link:command(1,"ready",1,false)
link:step(3)
assert(link.frames==0 and link.phase=="loading")
link:command(2,"ready",1,false)
assert(events[#events][2]=="go" and not events[#events][4])
link:step(2/60)
for _,channel in channels do
	local firstTick=channel:pop()
	assert(firstTick[1].press and firstTick[2].press and not channel:pop()[1].press)
end
link:command(1,"input",1,2,Stream.pack({x=-1,y=.5,jump=true,press=true}))
link:command(1,"input",1,2,Stream.pack({x=-1,y=.5}))
link:command(2,"input",1,2,Stream.pack({x=.25,y=-1,dive=true,divePress=true}))
link:command(1,"input",0,2,Stream.pack(empty()))
link:command(3,"input",1,2,Stream.pack(empty()))
assert(not link:input(1,1,bad) and not link:input(2,99999,bad))
link:step(2/60)
for _,channel in channels do
	local u,v=channel:pop(),channel:pop()
	assert(u[1].x==-1 and u[1].press and not u[1].jump and u[2].x==.25 and u[2].divePress)
	assert(not v[1].press and v[2].dive and not v[2].divePress)
	assert(not channel:push(9,buffer.create(36)))
end
link:command(1,"pause",1)
link:step(1)
assert(link.frames==4)
link:command(2,"resume",1)
link:command(1,"edge",1,"advance",4,0)
assert(not link.mark)
link:command(1,"edge",1,"station",4,14)
link:step(.5)
assert(link.frames==4 and link.mark)
link:command(2,"edge",1,"station",4,14)
assert(link.epoch==2 and link.scene=="Station" and link.phase=="loading")
link:command(1,"ready",1,true)
assert(link.ready[1]==nil)
local function restart()
	channels={Stream.new(),Stream.new()}
	for k=1,2 do link:command(k,"ready",link.epoch,false) end
	link:step(.05)
end
for i=0,8 do
	assert(link.level==i and link.scene=="Station")
	restart()
	local epoch=link.epoch
	for k=1,2 do link:command(k,"ride",epoch,2,12) end
	assert(link.scene=="Race")
	if i==3 then
		for k=1,2 do link:command(k,"edge",epoch,"retry",2,0) end
		assert(link.level==3 and link.scene=="Race")
		restart()
		epoch=link.epoch
	end
	for k=1,2 do link:command(k,"edge",epoch,"advance",3,1) end
end
assert(link.phase=="end" and events[#events][3]=="finale")

-- Simulate different display rates and burst delivery. The clients must
-- consume identical ordered pairs, despite playing a different tick per draw.
local t=0
local wire={{},{}}
local logs={{},{}}
local net=Relay.new(Stream,function(i,op,epoch,seq,payload)
	if op=="frames" then
		table.insert(wire[i],{due=t+((i==1 and 4 or 16)+seq%13),seq=seq,payload=payload})
	end
end,function()return 15 end,false,8)
net:load("Race")
local step=1/240
local A,B=Stream.new(),Stream.new()
for i=1,2 do net:readyAt(i,false) end
for k=1,2400 do
	t=k
	for i,ch in {A,B} do
		while #wire[i]>0 and wire[i][1].due<=t do
			local msg=table.remove(wire[i],1)
			assert(ch:push(msg.seq,msg.payload))
		end
		local interval=if i==1 then 2 else 10
		if k%interval==0 and (i==1 or k<700 or k>808) then
			if k%4==0 then
				local input={x=math.sin(k/16),y=i-1,press=k%40==0,jump=k%60<30}
				assert(net:input(i,ch.used,Stream.pack(input)))
			end
			for _=1,ch:budget(interval*step,i) do
				local u=ch:pop()
				table.insert(logs[i],buffer.tostring(Stream.pack(u[1]))..buffer.tostring(Stream.pack(u[2])))
			end
		end
	end
	net:step(step)
	assert(net.frames-math.min(A.used,B.used)<=48)
end
local ticks=math.min(#logs[1],#logs[2])
assert(ticks>570 and math.abs(A.used-B.used)<12)
for k=1,ticks do assert(logs[1][k]==logs[2][k]) end
local smooth=Stream.new()
for frame=1,240 do
	if frame%2==0 then assert(smooth:push(frame,buffer.create(Stream.pair*2))) end
	local n=smooth:budget(1/60,2)
	assert(n==(if frame==1 then 0 else 1),"clean 30 Hz packets must render at 60 Hz")
	if n==1 then assert(smooth:pop()) end
end
-- Deliver a press with exactly one surplus command. The owning player
-- can use that spare command immediately. No partner input is fabricated
-- or skipped. Observe fractional poses as well as exact tick counts.
for _,seat in {1,2} do
	for _,rate in {15,30,60,120,144} do
		local localView,peerView=Stream.new(),Stream.new()
		local queued=0
		local phase,edges={-1,-1},{0,0}
		local seen={{},{}}
		for frame=1,rate*6 do
			local due=math.floor(frame*60/rate+1e-5)
			if due>queued then
				local buf=buffer.create((due-queued)*Stream.pair)
				for k=queued+1,due do
					local tap=k%30==1
					Stream.write(buf,(k-queued-1)*Stream.pair+(seat-1)*Stream.stride,
						{x=if k%60<30 then 1 else -1,y=0,jump=tap,press=tap})
				end
				assert(localView:push(due,buf) and peerView:push(due,buf))
				queued=due
			end
			for i,ch in {localView,peerView} do
				local count=ch:budget(1/rate,if i==1 then seat else 3-seat)
				for _=1,count do
					local u=ch:pop()
					if u[seat].press then edges[i]+=1 end
					table.insert(seen[i],buffer.tostring(Stream.pack(u[seat])))
				end
				local position=ch.used-1+ch:alpha()
				assert(position+1e-5>=phase[i] and position<=ch.used+1e-5)
				phase[i]=position
			end
		end
		assert(edges[1]==12 and edges[2]==12 and table.concat(seen[1])==table.concat(seen[2]))
	end
	local stream=Stream.new()
	local pair=buffer.create(Stream.pair*2)
	Stream.write(pair,Stream.pair+(seat-1)*Stream.stride,{x=0,y=0,press=true})
	assert(stream:push(2,pair) and stream:budget(1/60,seat)==2 and stream:alpha()>=.5)
	assert(not stream:pop()[seat].press and stream:pop()[seat].press)
	for k=3,6 do
		assert(stream:push(k,buffer.create(Stream.pair)) and stream:budget(1/60,seat)==1)
		assert(not stream:pop()[seat].press)
	end
	assert(stream:alpha()==0)
end
net:step(21)
assert(net.phase=="end")
print("Co-op stream:",ticks,"identical paired ticks at 120 and 24 Hz, jitter, stalls, edge isolation, 9 levels and retry")

-- Real server router against fake shared platform services. Exercise the
-- normal asynchronous order, local and remote, without sending invitations.
local rows,now,guid,delayed,transfers,mail={},20,30,{},{},{}
local function pump()
	while #delayed>0 do table.remove(delayed,1)() end
end
local unavailable=false
local function server(job,friend)
	local io={enabled=true,job=job,now=function() return now end,seed=function()return 500 end,
		spawn=function(fn) table.insert(delayed,fn) end,
		guid=function()guid+=1 return id(guid) end,
		read=function(key)return rows[key] end,
		update=function(key,transform)
			if unavailable then error("platform offline") end
			rows[key]=transform(rows[key])
			return rows[key]
		end,
		send=function(p,op,...) mail[p]={op,...} end,
		friend=function()return friend end,
		teleport=function(p,trip) transfers[p]=trip end}
	return Router.new(io,Stream,8)
end
local w,x,y,z={UserId=1},{UserId=2},{UserId=3},{UserId=4}
local host=server("one",true)
host:connect(w)
host:connect(x)
host:receive(w,"search","quick",false)
host:receive(w,"cancel")
pump()
assert(not next(rows.quick))
host:step(2)
host:receive(w,"search","quick",false)
host:receive(x,"search","quick",true)
pump()
assert(mail[w][1]=="load" and mail[x][1]=="load" and host.players[w].seat==1 and host.players[x].seat==2)
assert(host.players[x].game.level==0 and not transfers[w])
host:receive(w,"leave",99)
assert(host.players[w].game)
host:disconnect(x)
assert(not host.players[w].game and mail[w][1]=="end" and mail[w][3]=="left")
host:step(2)
host:receive(w,"search","host",false)
pump()
local token=mail[w][2]
assert(mail[w][1]=="invite" and Pool.invite("cnolm:"..token))
local guest=server("two",true)
local stranger=server("three",false)
guest:connect(y,nil,token)
stranger:connect(z,nil,token)
pump()
assert(mail[y][1]=="offer" and not stranger.players[z].offer)
stranger:receive(z,"search","join",false)
assert(mail[z][1]=="error" and not stranger.players[z].ticket)
guest:receive(y,"search","join",false)
pump()
assert(not transfers[y])
host:step(3.2)
pump()
guest:step(2.1)
pump()
local trip=transfers[y]
assert(trip and transfers[w].info.pair==trip.info.pair)
local reserved=server(trip.info.pair,true)
reserved:connect(y,trip.info)
assert(mail[y][1]=="hello" and reserved.players[y].arrival)
reserved:connect(w,transfers[w].info)
assert(reserved.players[w].seat==1 and reserved.players[y].seat==2)
guest:failed(y,trip)
guest:step(3)
pump()
assert(trip.tries==2)
guest:failed(y,trip)
assert(not guest.players[y].travel and mail[y][2]=="travel")
-- Cross-server quick match uses the same two-phase claim as invitations.
guest:receive(y,"search","quick",false)
stranger:receive(z,"search","quick",true)
pump()
guest:step(3)
pump()
stranger:step(3)
pump()
assert(transfers[y]~=trip and transfers[z].info.pair==transfers[y].info.pair)
local test=server("failed",true)
test:connect(w)
unavailable=true
test:receive(w,"search","quick",false)
pump()
for _=1,2 do test:step(3) pump() end
assert(mail[w][1]=="error" and mail[w][2]=="unavailable" and not test.players[w].ticket)
print("Co-op routing: local + cross-server quick match, friends only, cancellation, transfer, departure and outage recovery")

-- A same-server host may have opened the invitation while their friend
-- was still searching. The client deliberately omits its own job from
-- cross-server lookups, so there is no second way to find that seat.
do
	unavailable=false
	local s=server("invite-room",true)
	local first,second={UserId=17},{UserId=18}
	s:connect(first) s:connect(second)
	s:receive(second,"search","quick",false)
	s:receive(first,"search","host",false)
	pump()
	assert(s.players[first].ticket.open and not s.players[second].offer)
	s:receive(second,"cancel")
	pump()
	local seat=s.players[second].offer
	assert(seat and mail[second][1]=="offer","missed invitation after leaving Quick Match")
	-- A fast second click hits the search limit. Keep the invitation
	-- visible instead of having the client wait forever for a new one.
	s:receive(second,"search","join",true)
	pump()
	assert(not s.players[second].ticket and mail[second][1]=="offer")
	s:step(1.1)
	s:receive(second,"search","join",true)
	pump()
	assert(s.players[first].game and s.players[second].game==s.players[first].game)
	s:disconnect(first) s:disconnect(second)
	print("Same-server friend seat recovered after a cancelled search and a quick retry")
end

-- Both players are already in separate solo runs. A server id is only a
-- lookup hint, never enough to see, renew or take somebody's invitation.
do
	unavailable=false
	local job=id(9001)
	local a,b,c=server(job,true),server(id(9002),true),server(id(9003),false)
	local first,second,third={UserId=210},{UserId=220},{UserId=230}
	a:connect(first) b:connect(second) c:connect(third)
	a:receive(first,"search","host",false)
	pump()
	local token=a.players[first].ticket.id
	assert(rows["rooms-"..job]["210"].id==token)
	local function find(router,p)
		router:receive(p,"findFriends",{"not-a-job",job,job})
	end
	find(b,second) find(c,third)
	pump()
	assert(b.players[second].offer.id==token and not c.players[third].offer)
	assert(mail[second][1]=="offer" and not mail[second][2] and not transfers[second])
	a:receive(first,"cancel") pump()
	assert(not next(rows["rooms-"..job]))
	b:step(6.2) pump()
	assert(mail[second][1]=="withdraw" and not b.players[second].offer)
	a:step(2)
	a:receive(first,"search","host",false) pump()
	token=a.players[first].ticket.id
	find(b,second) pump()
	assert(b.players[second].offer.id==token)
	local offer=rows["invite-"..token][token]
	offer.b=1000
	b:step(6.2) pump()
	assert(not b.players[second].offer)
	offer.b=nil
	find(b,second) pump()
	b:receive(second,"search","join",true)
	pump() a:step(3) pump() b:step(2) pump()
	assert(transfers[first].info.pair==token and transfers[second].info.pair==token)
	print("In-game friend lookup across live servers, strangers, cancellation, an occupied seat and deliberate transfer")
end

local transition=Relay.new(Stream,function() end,function() return 8 end,false,8)
transition:load("Station")
transition:readyAt(1,false)
transition:readyAt(2,false)
transition:step(2/60)
transition:command(1,"ride",1,2,12)
transition:command(1,"reset",1)
assert(transition.epoch==1 and transition.resetRequested)
transition:command(2,"ride",1,2,12)
assert(transition.epoch==2 and transition.scene=="Race" and not transition.resetRequested)
print("Co-op reset during boarding waits for both riders")

do
	local last={}
	local function fresh()
		local relay=Relay.new(Stream,function(i,op) last[i]=op end,function() return 4 end,false,8)
		relay:load("Station")
		relay:readyAt(1,false)
		relay:readyAt(2,false)
		relay:step(2/60)
		return relay
	end
	local relay=fresh()
	relay:command(1,"ride",1,2,12)
	relay:command(2,"pause",1)
	relay:step(55)
	relay:command(1,"resume",1)
	relay:step(.05)
	assert(relay.phase=="running" and relay.frames>2,"pause time counted against boarding or input clocks")
	relay:command(2,"ride",1,2,12)
	assert(relay.scene=="Race")
	relay:step(21)
	assert(relay.phase=="end","lost clients must still time out after resuming")
	relay=fresh()
	relay:command(2,"pause",1)
	relay:step(121)
	assert(relay.phase=="end","pause limit must still apply")
	-- A pause and a scene boundary can cross on the wire. The second
	-- rider needs the last few ticks already queued on their machine.
	relay=fresh()
	relay:command(1,"ride",1,1,12)
	relay:command(2,"ride",1,1,12)
	relay:command(1,"pause",1)
	relay:command(2,"edge",1,"retry",2,0)
	assert(relay.mark and not relay.paused and last[1]=="resume" and last[2]=="resume")
	relay:command(1,"edge",1,"retry",2,0)
	assert(relay.epoch==2 and relay.scene=="Race")
	print("Long pause, interrupted boarding, pending retry and timeouts")
end

-- A press on an idle connection must leave on this tick, for either
-- seat. A burst of prompt updates must eventually show the last one.
do
	local received={}
	local link=Relay.new(Stream,function(i,op,epoch,a,b)
		if op=="profile" then received[i]=Stream.decodeProfile(a)
		elseif op=="frames" then
			assert(a>0 and buffer.len(b)==Stream.pair)
			assert(Stream.read(b,0).press==(a==1) and Stream.read(b,9).press==(a==1))
		end
	end,function() return 9 end,false,8)
	link:load("Race")
	for i=1,2 do link:readyAt(i,false) end
	for i=1,2 do
		link:command(i,"input",1,0,Stream.pack({x=0,y=0,press=true}))
		for _,kind in {"keyboard","gamepad","touch"} do link:command(i,"profile",1,Stream.profile(kind,keys)) end
		link:command(i,"profile",1,forged)
	end
	for tick=1,5 do
		link:step(1/60)
		assert(link.frames==tick)
		for i=1,2 do assert(received[i]==(if tick<5 then "keyboard" else "touch")) end
	end
end

-- The partner's viewport may be throttled. A new local action never
-- misses a draw and both clocks integrate exactly the elapsed time.
local Detail=require("../src/Race/Detail")
-- Both split cameras see one animated body. When the partner's view is
-- held, only its two rigid rings need to move with that shared mesh.
for seat=1,2 do
	local policy=Detail.new()
	local chest={}
	local calls=0
	local sim={players={{},{}},renderRemainder=.012,dancer={}}
	function sim.dancer:sample(t)
		assert(t==sim.renderRemainder)
		return {chest=chest}
	end
	local view={id=seat,sim=sim,dancer={},composite={}}
	function view.composite:followChest(frame)
		assert(frame==chest)
		calls+=1
	end
	assert(not policy:advance(view,3-seat,.01) and calls==1)
	sim.players[3-seat].inside=true
	assert(not policy:advance(view,3-seat,.01) and calls==1)
	view.dancer.inside=true
	sim.players[3-seat].inside=false
	assert(not policy:advance(view,3-seat,.01) and calls==1)
	assert(math.abs(policy:advance(view,seat,.01)-.04)<1e-6 and calls==1)
end
for _,fps in {15,23,30,45,60,90,120,144} do
	for seat=1,2 do
		local d=Detail.new()
		local sim={phase="race",players={{mode="ride"},{mode="station"}}}
		local views={{sim=sim,id=1,litMode="ride"},{sim=sim,id=2,litMode="station"}}
		local elapsed,draws={0,0},{0,0}
		for frame=1,fps*2+1 do
			local dt=if frame>fps*2 then 0 else 1/fps
			local lane=d:lane(sim,views,dt,false,seat)
			assert(lane==0 or lane==1 or lane==2)
			for i,v in views do
				local step=d:advance(v,lane,dt)
				if step then elapsed[i]+=step draws[i]+=1 end
			end
		end
		local peers=math.min(60,math.floor(2*fps/(if fps<34 then 2 else 3)))
		assert(draws[3-seat]==peers+1)
		assert(draws[seat]==fps*2+1-(if fps<46 then peers else 0))
		for i=1,2 do assert(math.abs(elapsed[i]-2)<1e-6) end
		d:command({x=0,y=0})
		for frame=1,24 do
			if frame%2==0 then d:command({x=1,y=0,press=true}) end
			local lane=d:lane(sim,views,1/fps,false,seat)
			assert(lane==seat or lane==0,"a new action missed the local frame")
		end
		sim.players[2].mode="ride"
		assert(d:lane(sim,views,1/fps,false,seat)==0)
	end
	for _,seat in {false,1,2} do
		for waiting=1,2 do
			local d=Detail.new()
			local sim={phase="race",players={{mode="ride"},{mode="ride"}}}
			sim.players[waiting].mode="station"
			local v={{id=1,sim=sim,litMode=sim.players[1].mode},{id=2,sim=sim,litMode=sim.players[2].mode}}
			local elapsed,draws={0,0},{0,0}
			for frame=1,2*fps do
				local lane=d:lane(sim,v,1/fps,false,seat,waiting)
				for i,view in v do
					local dt=d:advance(view,lane,1/fps)
					if dt then elapsed[i]+=dt draws[i]+=1 end
				end
			end
			assert(draws[waiting]>=8 and draws[waiting]<=25 and draws[3-waiting]>=fps*1.3)
			if seat then
				d:command({x=0,y=0,press=true})
				local lane=d:lane(sim,v,1/fps,false,seat,waiting)
				assert(lane==0 or lane==seat)
			end
			assert(d:lane(sim,v,1/fps,false,seat)==0,"both views must wake on get-up")
			for i,view in v do
				elapsed[i]+=d:advance(view,0,0)
				assert(math.abs(elapsed[i]-2)<1e-6)
			end
		end
	end
end
print("Single-tick delivery, profile bursts and local-first split views at 15–144 Hz")
