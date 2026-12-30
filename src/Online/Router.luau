-- All asynchronous work is attached to one server-owned ticket. Finishing
-- an old request after Cancel, a character reset or a teleport is harmless.
local Pool=if game then require(script.Parent.Matchmaking) else require("./Matchmaking")
local Relay=if game then require(script.Parent.Relay) else require("./Relay")
local Router={version=1}
Router.__index=Router

function Router.new(io,stream,final)
	return setmetatable({io=io,stream=stream,final=final,players={},games={},serial=0,clock=0},Router)
end
function Router:active(p,t)
	local state=self.players[p]
	return state and state.ticket==t
end

local function idle(state)
	return state and not (state.ticket or state.game or state.travel or state.arrival)
end
function Router:offer(p,id,host,localHost)
	local io=self.io
	local state=self.players[p]
	if not idle(state) or p.UserId==host then return end
	io.spawn(function()
		local ok,friend=pcall(io.friend,p,host)
		if not ok or not friend or state~=self.players[p] or not idle(state) then return end
		if localHost then
			local s=self.players[localHost]
			if not s or not s.ticket or s.ticket.id~=id or not s.ticket.open then return end
		elseif state.offer then return end
		state.offer={id=id,host=host,check=if not localHost then self.clock+6 else nil,untilTime=self.clock+180}
		io.send(p,"offer")
	end)
end

-- Discovery is optional. A server advertises opaque references to its open
-- friend seats. The actual invitation is still protected by the live lease,
-- the platform friendship check and a deliberate Join on the other client.
function Router:listHost(p,t)
	local io=self.io
	if io.studio or not Pool.guid(io.job) or self.clock<(t.listedUntil or 0) then return end
	t.listedUntil=self.clock+12
	io.spawn(function()
		pcall(io.update,"rooms-"..io.job,function(rows)
			local now=io.now()
			local out={}
			for seat,entry in rows or {} do
				if entry.expires>now then out[seat]=entry end
			end
			if self:active(p,t) then
				out[tostring(t.user)]={id=t.id,expires=now+24}
			end
			return out
		end)
	end)
end

local function liveInvite(io,id)
	local ok,rows=pcall(io.read,"invite-"..id)
	if not ok then return nil,false end
	local row=rows and rows[id]
	return if row and not row.b and not row.committed and row.expires>io.now() then row else nil,true
end

function Router:findFriends(p,s,jobs)
	local io=self.io
	if not io.enabled or io.studio or not idle(s) or s.offer or s.finding or type(jobs)~="table"
		or self.clock<(s.nextLookup or 0) then return end
	s.nextLookup=self.clock+6
	s.finding=true
	io.spawn(function()
		local seen={}
		for i=1,4 do
			if self.players[p]~=s or not idle(s) or s.offer then break end
			local job=jobs[i]
			if not Pool.guid(job) or job==io.job or seen[job] then continue end
			seen[job]=true
			local ok,rows=pcall(io.read,"rooms-"..job)
			if not ok then break end
			local checked=0
			for _,entry in rows or {} do
				if entry.expires<=io.now() or not Pool.guid(entry.id) then continue end
				if checked>=2 then break end
				checked+=1
				local row=liveInvite(io,entry.id)
				if row and row.job==job and self.players[p]==s then self:offer(p,entry.id,row.a) end
			end
		end
		s.finding=nil
	end)
end

function Router:checkInvite(p,s,offer)
	offer.check=nil
	self.io.spawn(function()
		local row,ok=liveInvite(self.io,offer.id)
		if self.players[p]~=s or s.offer~=offer then return end
		if self.clock>=offer.untilTime or (ok and (not row or row.a~=offer.host)) then
			s.offer=nil
			self.io.send(p,"withdraw")
		else offer.check=self.clock+6 end
	end)
end

function Router:localInvite(p)
	for other,s in self.players do
		if other~=p and s.ticket and s.ticket.kind=="host" and s.ticket.open then
			self:offer(p,s.ticket.id,other.UserId,other)
		end
	end
end

function Router:connect(p,arrival,invite)
	if self.players[p] then return end
	local io=self.io
	local state={credit=90,last=self.clock,nextSearch=0,arrival=arrival}
	self.players[p]=state
	io.send(p,"hello",io.enabled,io.studio,not not arrival)
	if not io.enabled then return end
	if arrival then
		state.timeout=self.clock+105
		for other,s in self.players do
			local q=s.arrival
			if other~=p and q and q.pair==arrival.pair and q.a==arrival.a and q.b==arrival.b
				and q.training==arrival.training and other.UserId~=p.UserId then
				if p.UserId==q.a then self:pair(p,other,q.training)
				else self:pair(other,p,q.training) end
				break
			end
		end
		return
	end
	if Pool.guid(invite) then
		io.spawn(function()
			local row=liveInvite(io,invite)
			if row and self.players[p]==state then
				self:offer(p,invite,row.a)
			elseif self.players[p]==state and not state.ticket and not state.game then
				io.send(p,"expired")
			end
		end)
		return
	end
	self:localInvite(p)
end

function Router:pair(a,b,training)
	local left,right=self.players[a],self.players[b]
	if not left or not right or left.game or right.game or a==b then return end
	self.serial+=1
	local serial=self.serial
	local io=self.io
	local seats={a,b}
	local function fire(i,op,...)
		io.send(seats[i],op,serial,...)
	end
	local link=Relay.new(self.stream,fire,io.seed,training,self.final)
	self.games[link]=seats
	for i,player in seats do
		local state=self.players[player]
		state.ticket,state.offer,state.arrival,state.timeout=nil,nil,nil,nil
		state.game,state.seat,state.serial=link,i,serial
		fire(i,"pair",i,seats[3-i].UserId)
	end
	link:load("Lounge")
end
function Router:finish(link)
	local seats=self.games[link]
	if not seats then return end
	for _,p in seats do
		local s=self.players[p]
		if s and s.game==link then s.game,s.seat,s.serial=nil,nil,nil end
	end
	self.games[link]=nil
end
function Router:remove(ticket)
	local io=self.io
	io.spawn(function()
		pcall(io.update,Pool.key(ticket),function(rows)
			return Pool.remove(rows,ticket,io.now())
		end)
		if ticket.listedUntil then
			pcall(io.update,"rooms-"..io.job,function(rows)
				local out=table.clone(rows or {})
				local key=tostring(ticket.user)
				if out[key] and out[key].id==ticket.id then out[key]=nil end
				return out
			end)
		end
	end)
end
function Router:cancel(p,reason,leaving)
	local s=self.players[p]
	if not s then return end
	local wasSearching=s.ticket or s.arrival
	if s.ticket then
		local ticket=s.ticket
		s.ticket=nil
		self:remove(ticket)
		for other,state in self.players do
			if state.offer and state.offer.id==ticket.id then
				state.offer=nil
				self.io.send(other,"withdraw")
			end
		end
	end
	s.arrival,s.timeout=nil,nil
	if reason then self.io.send(p,"error",reason) end
	-- The host may have opened a seat while this player was busy.
	-- The same server is deliberately omitted from friend lookups.
	if wasSearching and not leaving then self:localInvite(p) end
end
function Router:disconnect(p)
	local s=self.players[p]
	if not s then return end
	if s.game then
		s.game:stop("left",s.seat)
		self:finish(s.game)
	end
	self:cancel(p,nil,true)
	self.players[p]=nil
end

function Router:failed(p,trip)
	local s=self.players[p]
	if not s or not trip or s.travel~=trip then return end
	if trip.tries<2 then
		trip.retry=self.clock+2
	else
		s.travel=nil
		self.io.send(p,"error","travel")
	end
end
function Router:travel(p,trip)
	local io=self.io
	trip.tries+=1
	trip.retry=nil
	trip.deadline=self.clock+35
	io.spawn(function()
		if not self.players[p] or self.players[p].travel~=trip then return end
		local ok=pcall(io.teleport,p,trip)
		if not ok then self:failed(p,trip) end
	end)
end
function Router:route(p,request,row)
	local s=self.players[p]
	if row.localPair then
		for other,state in self.players do
			local t=state.ticket
			if other~=p and t and Pool.find({row},t) then
				self:remove(if t.id==row.id then t else request)
				if row.a==p.UserId then self:pair(p,other,row.tutorial or row.secondTutorial)
				else self:pair(other,p,row.tutorial or row.secondTutorial) end
				return
			end
		end
		self:cancel(p,"expired")
	elseif row.committed then
		s.ticket=nil
		s.travel={info=Pool.destination(row,self.io.now(),Router.version),tries=0}
		self.io.send(p,"travel")
		self:travel(p,s.travel)
	end
end

function Router:poll(p,t)
	local io=self.io
	t.busy=true
	io.spawn(function()
		local ok,rows=pcall(io.update,Pool.key(t),function(old)
			if not self:active(p,t) then return Pool.remove(old,t,io.now()) end
			return Pool.step(old,t,io.now())
		end)
		if not self:active(p,t) then
			-- A successful, already paired local claim needs no further
			-- cleanup. A cancellation racing the write may need a second one.
			if ok and Pool.find(rows,t) then self:remove(t) end
			return
		end
		t.busy=false
		t.poll=self.clock+(if t.kind=="host" then 3 else 2)
		if not ok then
			t.errors+=1
			if t.errors>=3 then self:cancel(p,"unavailable") end
			return
		end
		t.errors=0
		local row=Pool.find(rows,t)
		if not row then
			self:cancel(p,if t.kind=="join" then "expired" else "busy")
		elseif row.b then
			self:route(p,t,row)
		elseif t.kind=="host" then
			self:listHost(p,t)
			if t.open then return end
			t.open=true
			io.send(p,"invite",t.id)
			-- Friends already in this server need no trip through the app.
			for other in self.players do self:offer(other,t.id,p.UserId,p) end
		end
	end)
end
function Router:search(p,s,kind,training)
	if not self.io.enabled or s.ticket or s.game or s.travel or s.arrival then return end
	if kind~="host" and kind~="quick" and kind~="join" then return end
	if kind=="join" and not s.offer then self.io.send(p,"error","expired") return end
	if self.clock<s.nextSearch then
		self.io.send(p,"error","busy")
		-- Starting a search hides Join on the client. The rate limit
		-- refused this request without consuming the offer.
		if s.offer then self.io.send(p,"offer") end
		return
	end
	s.nextSearch=self.clock+1
	local t={kind=kind,tutorial=training==true,job=self.io.job,user=p.UserId,id=self.io.guid(),
		poll=0,errors=0,deadline=self.clock+180}
	if kind=="join" then
		t.invite,t.host=s.offer.id,s.offer.host
	end
	s.ticket,s.offer=t,nil
	self.io.send(p,"searching",kind)
	self:poll(p,t)
end

-- A player is the identity supplied by OnServerEvent. No request takes a
-- Player, seat number or other person's token as an argument.
function Router:receive(p,op,a,b,c,d,e)
	local s=self.players[p]
	if not s or type(op)~="string" or #op>12 then return end
	s.credit=math.min(90,s.credit+(self.clock-s.last)*90)
	s.last=self.clock
	if s.credit<1 then return end
	s.credit-=1
	if op=="search" then self:search(p,s,a,b)
	elseif op=="findFriends" then self:findFriends(p,s,a)
	elseif op=="cancel" and not s.game and not s.travel then self:cancel(p)
	elseif s.game and a==s.serial then
		local link=s.game
		if op=="leave" then link:stop("left",s.seat)
		elseif op=="fault" then link:stop("sync")
		else link:command(s.seat,op,b,c,d,e) end
		if link.phase=="end" then self:finish(link) end
	end
end
function Router:step(dt)
	self.clock+=dt
	for p,s in self.players do
		local t=s.ticket
		local travel=s.travel
		if t then
			if self.clock>t.deadline then self:cancel(p,"timeout")
			elseif not t.busy and self.clock>=t.poll then self:poll(p,t) end
		elseif travel then
			if travel.retry and self.clock>=travel.retry then self:travel(p,travel)
			elseif self.clock>=travel.deadline then
				s.travel=nil
				self.io.send(p,"error","travel")
			end
		elseif s.arrival and self.clock>=s.timeout then self:cancel(p,"timeout")
		elseif s.offer and s.offer.check and self.clock>=s.offer.check then self:checkInvite(p,s,s.offer) end
	end
	for link in self.games do
		link:step(dt)
		if link.phase=="end" then self:finish(link) end
	end
end
return Router
