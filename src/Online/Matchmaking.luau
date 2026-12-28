-- A queue is a small, leased document. MemoryStore may run a transform
-- more than once. Never send, yield or generate tokens inside a transform.
-- Studio uses the same transforms with a process-local store.
local Pool={lease=18,ttl=60,limit=48}
local function live(rows,now)
	local fresh={}
	local n=0
	for key,row in rows or {} do
		if row.expires>now then
			fresh[key]=table.clone(row)
			n+=1
		end
	end
	return fresh,n
end

-- A ticket is unique to a single press of Find / Invite. A late cancel or
-- an old server on the same account cannot remove a newer search.
function Pool.find(rows,ticket)
	for _,row in rows or {} do
		if (row.id==ticket.id and row.a==ticket.user)
			or (row.other==ticket.id and row.b==ticket.user) then return row end
	end
	return nil
end

function Pool.remove(rows,ticket,now)
	local result=live(rows,now)
	local row=Pool.find(result,ticket)
	if row and not row.committed then
		if ticket.id==row.id then
			result[row.id]=nil
		else
			row.other,row.b,row.secondTutorial=nil,nil,nil
		end
	end
	return result
end

function Pool.step(rows,ticket,now)
	local result,n=live(rows,now)
	local own=Pool.find(result,ticket)
	if own then
		if own.id==ticket.id and not own.committed then
			-- The first server must still be present after a claim. The
			-- claimant cannot renew the original host's lease by polling.
			if own.b then
				own.committed=true
				own.expires=now+30
			else
				own.expires=now+Pool.lease
			end
		end
		return result
	end
	local target
	for _,row in result do
		if not row.committed and (row.a==ticket.user or row.b==ticket.user) then return result end
		if ticket.kind=="host" or row.b then continue end
		if ticket.kind=="join" and (ticket.invite~=row.id or ticket.host~=row.a) then continue end
		-- Prefer a local pair to an unnecessary pair of teleports. Take
		-- the oldest compatible rider when both destinations are remote.
		if not target or (row.job==ticket.job and target.job~=ticket.job)
			or ((row.job==ticket.job)==(target.job==ticket.job) and row.born<target.born) then
			target=row
		end
	end
	if target then
		target.other,target.b,target.secondTutorial=ticket.id,ticket.user,ticket.tutorial
		target.localPair=target.job==ticket.job
	elseif ticket.kind~="join" and n<Pool.limit then
		result[ticket.id]={id=ticket.id,a=ticket.user,job=ticket.job,born=now,
			tutorial=ticket.tutorial,expires=now+Pool.lease}
	end
	return result
end

-- Keys are scoped by place and wire version in the adapter. Never accept a
-- MemoryStore key, seat, destination or reserved server ID from a client.
function Pool.key(ticket)
	if ticket.kind=="quick" then return "quick" end
	return "invite-"..(ticket.invite or ticket.id)
end

function Pool.guid(value)
	return type(value)=="string" and #value==36
		and value:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$")~=nil
end

function Pool.invite(value)
	if type(value)=="string" and #value==42 and value:sub(1,6)=="cnolm:" then
		local id=value:sub(7)
		if Pool.guid(id) then return id end
	end
end

function Pool.destination(row,now,version)
	return {protocol=version,pair=row.id,a=row.a,b=row.b,training=row.tutorial or row.secondTutorial,
		expires=now+180}
end
function Pool.arrival(data,user,now,version,place,universe,private)
	if not data or data.SourcePlaceId~=place or data.SourceGameId~=universe then return end
	local info=data.TeleportData
	if type(info)~="table" or info.protocol~=version or not Pool.guid(info.pair) or info.pair~=private
		or type(info.expires)~="number" or not (info.expires>=now and info.expires<=now+190)
		or type(info.training)~="boolean" or type(info.a)~="number" or type(info.b)~="number"
		or info.a==info.b or (info.a~=user and info.b~=user) then return end
	return info
end
return Pool
