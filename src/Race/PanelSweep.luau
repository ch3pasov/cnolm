-- The original chassis has continuous dynamic contact enabled until it
-- disappears at frame end. The pieces themselves are discrete. On that
-- first step a panel can cross the moving shell while spinning around a
-- centre of mass well away from its mesh origin.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local CF=CFrame or lib.CFrame
local dot,cross=V().Dot,V().Cross
local min,max=math.min,math.max
local Sweep={}

local function predicted(b,dt)
	local turn=b.turn
	local speed=turn.Magnitude
	local rotation=b.rotation
	if speed>1e-6 then
		rotation=CF.fromAxisAngle(turn/speed,speed*dt)*rotation
	end
	-- Apply the new orientation about the original mesh pivot first.
	-- Only the remaining pivot translation is swept.
	local hull=b.body
	local offset=rotation:VectorToWorldSpace(hull.center)-b.rotation:VectorToWorldSpace(hull.center)
	local start=b.center+offset
	local motion=b.advance*dt-offset
	local vertices=table.create(#hull.support)
	local axes=table.create(#hull.planes)
	local edges=table.create(#hull.edges)
	for i,v in hull.support do vertices[i]=rotation:VectorToWorldSpace(v) end
	for i,p in hull.planes do axes[i]=rotation:VectorToWorldSpace(p.n) end
	for i,e in hull.edges do edges[i]=rotation:VectorToWorldSpace(e.dir) end
	return {start=start,motion=motion,rotation=rotation,axes=axes,points=vertices,edges=edges,hull=hull}
end

local function edgeAxes(a,b,offset,test)
	-- A candidate edge normal must fall between both pairs of
	-- adjacent faces. Its supporting vertices are then known.
	for i,x in a.edges do
		local s=a.hull.edges[i]
		local l,r=a.axes[s.first],a.axes[s.last]
		local origin
		for j,y in b.edges do
			if dot(l,y)*dot(r,y)>=0 then continue end
			local t=b.hull.edges[j]
			local m,n=b.axes[t.first],b.axes[t.last]
			if dot(m,x)*dot(n,x)>=0 then continue end
			local normal=cross(x,y)
			local side=dot(normal,l+r)
			if side*dot(normal,m+n)>=0 then continue end
			if dot(normal,normal)<1e-10 then continue end
			normal=if side>0 then -normal.Unit else normal.Unit
			origin=origin or offset+a.rotation:VectorToWorldSpace(s.p)
			local distance=dot(normal,origin-b.rotation:VectorToWorldSpace(t.p))
			if not test(normal,distance) then return false end
		end
	end
	return true
end

local function current(b)
	local axes=b.edgeAxes
	if not axes or b.edgeRotation~=b.rotation then
		axes=axes or table.create(#b.body.edges)
		for i,e in b.body.edges do axes[i]=b.rotation:VectorToWorldSpace(e.dir) end
		b.edgeRotation,b.edgeAxes=b.rotation,axes
	end
	return {edges=axes,rotation=b.rotation,hull=b.body,axes=b.axes}
end

-- When the primary planes do not meet, an edge of each body can
-- delimit a smaller overlap. Orient the result from a towards b.
function Sweep.witness(a,b,gap,margin)
	local d=b.center-a.center
	local best
	local function test(n,h)
		if h>gap then
			if h>margin then return false end
			best,gap=n,h
		end
		return true
	end
	if edgeAxes(current(b),current(a),d,test) and best then
		return if dot(best,d)<0 then -best else best,gap
	end
end

local function firstHit(a,b)
	local offset=a.start-b.start
	local v=b.motion-a.motion
	local threshold=a.hull.sweepRadius+b.hull.sweepRadius
	if dot(v,v)<threshold*threshold then return end
	local enter,leave=-math.huge,1
	local separation=-math.huge
	local axis,closest
	local function test(n,d)
		local rate=dot(v,n)
		if d>separation then closest,separation=n,d end
		if rate>1e-7 then
			if d>enter*rate then enter,axis=d/rate,n end
		elseif rate< -1e-7 then
			leave=min(leave,d/rate)
		elseif d>1e-6 then return false end
		return leave>=max(0,enter)
	end
	local function faces(x,y,delta,sign)
		for i,u in x.axes do
			local high,low=-math.huge,math.huge
			for _,p in y.points do
				local w=dot(p,u)
				high,low=max(high,w),min(low,w)
			end
			local f=x.hull.planes[i]
			local h=dot(delta,u)
			if not test(u*sign,h+low-f.h) then return false end
			if not f.low then
				local h0=math.huge
				for _,p in x.hull.support do h0=min(h0,dot(p,f.n)) end
				f.low=h0
			end
			if not test(-u*sign,f.low-h-high) then return false end
		end
		return true
	end
	if not faces(b,a,offset,1) or not faces(a,b,-offset,-1) then return end
	if not edgeAxes(a,b,offset,test) then return end
	local n=if separation<=0 then closest else axis
	if not n or enter>=1 then return end
	local speed=dot(n,v)
	if speed<threshold then return end
	return n,max(0,enter),max(0,-separation),speed
end

function Sweep.apply(r,dt)
	local original=r.original
	local chassis=predicted(original,dt)
	local pending={}
	for _,b in r.pieces do
		local n,t,depth,speed=firstHit(predicted(b,dt),chassis)
		if n then
			table.insert(pending,{b=b,n=n,t=t,depth=depth,speed=speed})
		end
	end
	table.sort(pending,function(a,b) return a.t<b.t end)
	for i,hit in pending do
		local b,n=hit.b,hit.n
		local v=dot(b.v-original.v,n)
		local force=max(0,hit.depth*10-v)/(b.inv+original.inv)
		b.v+=n*(force*b.inv)
		if i==1 then original.v-=n*(force*original.inv) end
		if hit.t>0 then
			b.advance*=hit.t
			b.turn*=hit.t
		else
			-- For an initial overlap the engine makes a short step with
			-- the outgoing velocity, proportional to the smaller inradius.
			local fraction=.15*min(b.body.sweepRadius,original.body.sweepRadius)/hit.speed
			b.advance=b.v*fraction
			b.turn=b.w*fraction
		end
	end
end
return Sweep
