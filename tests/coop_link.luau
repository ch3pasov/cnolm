-- End-to-end local transport. No content banks, HTTP, notifications,
-- secrets, or Studio. Both users run the actual input and co-op clients.
local Client=require("../src/Race/CoopClient")
local Router=require("../src/Online/Router")
local Stream=require("../src/Race/CoopStream")
local Model=require("../src/Race/InputModel")
local http=0
local rows,peers={},{}
local function nop() end
local function id()
	http+=1
	return string.format("%08x-0248-448a-99cf-000000000000",http)
end
local platform={enabled=true,studio=true,job="studio",guid=id,spawn=function(cb) cb() end,
	seed=function()return 999 end,now=function()return 10 end,
	update=function(k,fn) rows[k]=fn(rows[k]) return rows[k] end,
	send=function(p,...) peers[p].receive(...) end,friend=function()return true end}
local router=Router.new(platform,Stream,8)
local function create(uid,arrival,delay)
	local gui={SetAttribute=function(self,k,v) self[k]=v end}
	local title={visible=true,settings={vanilla=false,tutorial=false},front={},opacity=nop,layout=nop,
		invite=function(self,on) self.invited=on end}
	local model=Model.new()
	model.handheld=true
	local controls={model=model,stop=function(self) self.active=false model:clear() end}
	local p={UserId=uid,controls=controls,title=title,hooks={},log={},frames={},canDress=true}
	peers[p]=p
	local menu={step=nop,hide=nop,invitation={},slot=function(self,n)self.number=n end,
		show=function(self,caption,note,choices) self.caption,self.note,self.choices=caption,note,choices end,
		key=function(self,name) if name=="M" then p.client:action("back") end end}
	local io={menu=menu,avatar=function(id) p.outfit=id end,
		invite=function(token,valid,failed)
			p.token,p.valid,p.failed=token,valid,failed
		end}
	function io.connect(receive,bind)
		p.receive=receive
		bind(function(op,...)
			if op=="input" then p.packets=(p.packets or 0)+1 end
			if op=="hello" then
				if delay then p.greet=function() router:connect(p,arrival) end
				else router:connect(p,arrival) end
			else
				router:receive(p,op,...)
			end
		end)
	end
	function p.hooks.canInvite() return not title.visible end
	function p.hooks.pauseSolo() title.visible=true title.onResume=nop end
	function p.hooks.load(scene,level)
		local c=p.client
		assert(c.seed==999 and c.id and c.seat==model.onlineSeat)
		table.insert(p.log,{scene,level})
		title.visible,title.onResume=false,nil
		model:start(1,{})
		return p.canDress
	end
	function p.hooks.cast(available) p.four=available end
	function p.hooks.resume() controls.active=true end
	function p.hooks.pause() assert(not controls.active) end
	function p.hooks.finish(final)
		title.visible=true
		p.finished=if final then "finale" else "title"
		assert(not model.onlineSeat and not model.onlineFrame)
	end
	p.client=Client.new(gui,title,controls,p.hooks,io)
	function p:draw(dt,each)
		local c=self.client
		if c:step(dt or 1/60) then return end
		while c:pending() do
			local u=c:read()
			if each then each(self,u,c.stream.used) end
			assert(model.onlineFrame==u and model:axes(1)==u[1].x and model:axes(2)==u[2].x)
			table.insert(self.frames,buffer.tostring(Stream.pack(u[1]))..buffer.tostring(Stream.pack(u[2])))
		end
	end
	p:draw()
	return p
end
local l,r=create(101,false),create(102)
local a,b=l.client,r.client
assert(a.enabled and l.title.onCoop and not a.page and not a.search and not b.page,"no arrival on Studio launch")
l.title.settings.vanilla=true
l.title.onCoop()
assert(not a.page and not router.players[l].ticket)
l.title.settings.vanilla=false
l.title.onResume=nop
l.title.onCoop()
assert(a.page=="lobby")
a:action("quick")
assert(a.page=="switch" and a.menu.choices[3][2]=="QUICK MATCH" and not router.players[l].ticket)
a:key("M")
a:action("host")
assert(a.page=="switch" and a.menu.choices[3][2]=="INVITE A FRIEND" and l.title.onResume==nop)
a:action("switch")
assert(a.search=="host")
a:action("cancel")
a:key("M")
assert(l.title.onResume==nop and not a.page and l.title.front.Interactable)
router:step(2)
l.title.onResume=nil
l.title.onCoop()
assert(a.page=="lobby" and not l.title.front.Interactable)
a:action("host")
l:draw() r:draw()
assert(not l.valid and r.title.invited)
r.title.visible=false
r:draw()
assert(b.menu.invitation.Visible and not b.page)
b:action("invitation")
assert(b.menu.choices[1][1]=="join")
assert(b.menu.choices[2][1]=="quick" and b.menu.choices[3][1]=="host" and b.menu.choices[4][1]=="back")
b:action("join")
assert(b.page=="switch" and b.intent=="join" and b.menu.choices[3][2]=="JOIN FRIEND")
a:action("cancel")
r:draw()
assert(not r.title.invited and b.page=="notice" and r.title.onResume==nop)
b:action("again")
assert(b.menu.choices[1][1]=="quick")
r.title.onResume=nil
a:key("M")
b:key("M")
assert(l.title.front.Interactable and r.title.front.Interactable)
router:step(2)
l.title.onCoop()
a:action("quick")
a:action("cancel")
r.title.settings.tutorial=true
r.canDress=false
router:step(2)
a:action("quick")
r.title.onCoop()
b:action("quick")
l:draw() r:draw() l:draw() r:draw()
assert(a.phase=="running" and b.phase=="running")
assert(l.log[1][1]=="Lounge" and r.log[1][2]==0 and a.seat==1 and b.seat==2)
assert(not l.four and not r.four and not l.outfit and r.outfit==101)
assert(a.menu.number==1 and b.menu.number==2 and a.gui.OnlineSeat==1 and b.gui.OnlineSeat==2)
local one,two=l.controls.model,r.controls.model
one:button(2,2,true)
one:button(2,5,true)
assert(one:read(1).x==0 and not one:read(2).press)
one.touch.x=-.75
two.touch.x=.375
two:button(1,5,true)
two:button(1,5,false)
local leftEdge,rightEdge,selectTap=false,false,false
local function inspect(p,u,tick)
	if tick==1 then assert(u[1].press and u[2].press) end
	if tick<=2 then return end
	if u[1].x==-.75 then leftEdge=true end
	if u[2].x==.375 then rightEdge=true end
	if u[2].press then selectTap=true end
	assert(not u[1].press and not u[1].result)
end
local function run(n,each)
	for k=1,n do
		router:step(1/120)
		l:draw(1/120,each)
		if k%5==0 then r:draw(1/24,each) end
	end
end
run(170,inspect)
assert(leftEdge and rightEdge and selectTap)
local sent1,sent2=l.packets,r.packets
run(120,function(p,u)
	assert(u[1].x==-.75 and u[2].x==.375)
	assert(not u[1].press and not u[2].press and not u[2].jump)
end)
assert(l.packets-sent1==10 and r.packets-sent2>=7 and r.packets-sent2<=10)
-- A press released between samples must still get through immediately.
local start=a.stream.sent
one:button(1,5,true)
one:button(1,5,false)
local seen=0
run(30,function(p,u,t)
	if u[1].press then
		assert(t<=start+2 and not u[1].jump)
		seen+=1
	end
end)
assert(seen==2)
print("Idle acknowledgments bounded at 10 Hz, continuous held axes and single-tick taps on both clients")
for _,model in {one,two} do
	for seat=1,2 do
		local device,keys=model:prompt(seat,false)
		assert(device=="keyboard" and keys[1]=="A" and keys[5]=="C")
	end
end
assert(two:bind(1,5,"Space"))
run(40)
local device,keys=one:prompt(2,false)
assert(device=="keyboard" and keys[5]=="Space" and one.keys[1][5]=="C")
two:connect("Gamepad1",1)
two:axis("Gamepad1",.6,0)
run(40)
assert(one:prompt(2,false)=="gamepad" and one:prompt(1,false)=="keyboard")
two:disconnect("Gamepad1")
a.io.touch=function()return true end
run(40)
assert(two:prompt(1,false)=="touch" and one:prompt(2,true)=="keyboard")
a.io.touch=nil
assert(two:bind(1,5,"C"))
run(40)
assert(two:prompt(1,false)=="keyboard" and select(2,one:prompt(2,false))[5]=="C")
print("P1/P2 keyboard, rebound Jump, gamepad, touch and return to keyboard are visible on both devices")
for i=1,math.min(#l.frames,#r.frames) do assert(l.frames[i]==r.frames[i]) end
a:key("M")
run(15)
assert(a.phase=="paused" and b.paused==1 and not r.controls.active)
local before=b.stream.used
a:action("leave")
assert(a.page=="leaving" and b.page=="paused")
a:action("back")
run(3000) -- 25 seconds on the pause screen, longer than the input timeout
assert(a.page=="paused" and b.stream.used==before)
b:action("resume")
run(20)
assert(a.phase=="running" and r.controls.active and not b.page)
local gate=math.max(a.stream.sent,b.stream.sent)+8
local function exit(p,u,tick)
	if p.client.epoch==1 and tick==gate then p.client:boundary("station",23) end
end
run(70,exit)
assert(a.epoch==2 and b.epoch==2 and l.log[2][1]=="Station" and r.log[2][2]==0)
local edge=math.max(a.stream.sent,b.stream.sent)+5
local function board(p,u,tick) if tick==edge then p.client:riding(21) end end
run(50,board)
assert(router.players[r].game.scene=="Race")
b:reset()
run(25)
assert(l.log[3][1]=="Race" and b.epoch==3)
b:result()
local tapped={}
local function nextStage(p,u,tick)
	if p.client.epoch~=3 then return end
	if u[2].result then
		assert(not u[1].result and not tapped[p])
		tapped[p]=tick
		p.client:boundary("advance",456)
	end
end
run(65,nextStage)
assert(tapped[l] and tapped[l]==tapped[r] and l.log[4][1]=="Next" and r.log[4][2]==1)
a:pause()
run(10)
b:action("leave")
b:action("quit")
run(10)
assert(not a.id and not b.id and a.page=="notice" and not b.page and not r.outfit)
assert(not b.gui.OnlineSeat and not b.menu.number and not next(router.games))
assert(not one.peerDevice and not two.peerKeys)
a:action("back")
assert(l.title.front.Interactable)
print("Co-op link: Studio startup, Vanilla, both menus, 120/24 Hz, one lane each, pause, boarding, reset and carry")

-- Native invitation handles cannot outlive a cancelled search. If the
-- platform refuses access, the user can still return to the local title.
platform.studio=false
router:step(2)
local h=create(103)
local c=h.client
h.title.onCoop()
c:action("host")
h:draw()
assert(h.token and h.valid())
c:action("cancel")
h.failed()
assert(not h.valid() and c.page=="lobby")
router:step(2)
c:action("host")
h:draw()
h.failed()
assert(c.page=="notice" and not router.players[h].ticket)
c:action("again")
assert(c.page=="lobby")
router:step(2)
c:action("host")
h:draw()
l:draw()
assert(l.title.invited)
l.title.onResume=nop
l.title.onCoop()
a:action("join")
assert(a.page=="switch" and l.title.onResume~=nil)
a:action("switch")
h:draw() l:draw() h:draw() l:draw()
assert(a.seat==2 and c.seat==1 and l.four and h.four and l.outfit==103)
router:disconnect(h)
l:draw()
assert(not a.id and a.page=="notice" and l.title.visible and not l.outfit)
local reservation={a=104,b=105,pair=id(),training=false}
local d=create(104,reservation)
assert(d.client.search=="arrival")
local e=create(105,reservation)
d:draw() e:draw() d:draw()
assert(d.client.seat==1 and e.client.seat==2 and d.client.phase=="running")
e.receive("frames",e.client.id,1,999,buffer.create(Stream.pair))
e:draw() d:draw()
assert(not d.client.id and not e.client.id and e.client.page=="notice")
local slow=create(107,nil,true)
assert(slow.title.onCoop and not slow.client.enabled)
slow.title.onCoop()
assert(slow.client.page=="connecting")
slow.greet()
slow:draw()
assert(slow.client.page=="lobby" and slow.client.enabled)
slow.client:action("back")
assert(slow.title.front.Interactable)
print("Early co-op button, delayed handshake, solo resume, invitation during play, cancellation, expiry and confirmed join")
do
	local p=create(109)
	local c=p.client
	local lookups,found=0,nil
	c.studio=false
	c.io.friends=function(callback) lookups+=1 found=callback end
	local query
	c.send=function(op,jobs)
		assert(op=="findFriends" and #jobs<=4)
		query=jobs
	end
	p.title.visible=false
	p.title.settings.vanilla=true
	p:draw(1)
	assert(lookups==0)
	p.title.settings.vanilla=false
	p:draw(1)
	p:draw(1)
	assert(lookups==1)
	p.title.settings.vanilla=true
	found({id()})
	assert(not query)
	p.title.settings.vanilla=false
	p:draw(16)
	found({"1","2","3","4","5"})
	assert(query[1]=="1" and query[4]=="4")
	p:draw(16)
	found({"1","2","3","4","5"})
	assert(query[1]=="5")
	p.title.visible,p.title.open=true,true
	p:draw(16)
	assert(lookups==3,"do not poll while adjusting options")
	p.title.open=false
	p:draw(1)
	assert(lookups==4 and not c.page,"show a friend waiting at the title without opening a dialog")
	found({"6"})
	p.receive("offer")
	p:draw(16)
	assert(p.title.invited and not c.page and lookups==4)
	p.receive("withdraw")
	p:draw()
	assert(not p.title.invited and not c.page)
	print("Bounded discovery in solo and at the title, including toggling Vanilla during a lookup")
end
platform.enabled=false
local disabled=create(106)
assert(not disabled.title.onCoop and not disabled.client.enabled)
print("Co-op link: stale invite, privacy failure, guest outfit, friend pairing, disconnect, arrival, sync loss and one-player place")
