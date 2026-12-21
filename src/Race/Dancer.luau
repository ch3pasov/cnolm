-- Baroness. The captured IK cycle drives both the rigid shapes and skinned
-- renderers. The look target depends on the live players, even in split screen.
local CF=if game then CFrame else require("@lune/roblox").CFrame
local V=(if game then Vector3 else require("@lune/roblox").Vector3).new
local Road=if game then require(script.Parent.Road) else require("./Road")
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Dancer={}
Dancer.__index=Dancer
local data,keys
local function pose(a)
	return CF.new(a[1],a[2],-a[3],-a[4],-a[5],a[6],a[7])
end
local function load()
	if keys then return end
	data=if game then require(script.Parent.DancerData) else require("./DancerData")
	local all={}
	for i=1,data.blocks do
		local group=if game then require(script.Parent.Choreo["Keys"..i]) else require("./Choreo/Keys"..i)
		for k,track in group do all[k]=track end
	end
	keys=all
end

local function volume(half)
	return V(math.abs(half.X),math.abs(half.Y),math.abs(half.Z))
end
local function bindings(road)
	-- Capture the source transforms once. A restart may reuse this road while
	-- the previous race has left a different pose in its broad-phase bounds.
	if road.dancerBind then return road.dancerBind end
	local records={}
	for _,box in road.boxes do
		local k=data.links[box.name]
		if k then
			table.insert(records,{bone=k,box=box,rest=box.cf})
		end
	end
	for _,cap in road.capsules do
		local k=data.links[cap.name]
		if k then
			table.insert(records,{bone=k,cap=cap,rest=cap.center,half=cap.half})
		end
	end
	for _,h in road.hazards do
		local k=data.links[h.name]
		if k then table.insert(records,{bone=k,mesh=h,rest=h.center,half=h.size}) end
	end
	road.dancerBind=records
	return records
end
function Dancer.new(road)
	load()
	local self=setmetatable({links=bindings(road),doors={},eyes={},pose={},delta={},target=V()},Dancer)
	for i,v in data.doors do
		local size=V(v[8],v[9],v[10])
		self.doors[i]={start=pose(v),size=size,reach=(size.Magnitude*.5+Hull.radius)^2}
	end
	for bone,offset in data.eyes do self.eyes[bone]=pose(offset) end
	self.inverse={}
	for k,track in keys do self.inverse[k]=track[data.bind+1]:Inverse() end
	return self
end
function Dancer:step(tick,players)
	local j=tick%data.period+1
	local frames=self.pose
	if self.tick and tick==self.tick+1 then
		local previous=self.previous or {}
		for k,cf in frames do previous[k]=cf end
		self.previous=previous
	else
		self.previous=nil
	end
	for k,track in keys do frames[k]=track[j] end
	local head=frames[data.head].Position
	local best=math.huge
	for _,player in players do
		local d=player.pos-head
		local dist=d:Dot(d)
		if dist>100 and dist<best then
			best=dist
			self.target=player.pos
		end
	end
	if (head-self.target).Magnitude>.0001 then frames[data.head]=Road.lookAt(head,self.target) end
	for k,offset in self.eyes do frames[k]=frames[data.head]*offset end
	local changes=self.delta
	for k,inv in self.inverse do changes[k]=frames[k]*inv end
	self.chest=changes[data.chest]
	for _,link in self.links do
		local shift=changes[link.bone]
		if link.box then
			link.box.cf=shift*link.rest
		elseif link.cap then
			link.cap.center=shift*link.rest
			link.cap.half=shift:VectorToWorldSpace(link.half)
		else
			local h=link.mesh
			h.motion=shift
			h.center=shift*link.rest
			local half=link.half
			h.size=volume(shift.RightVector)*half.X+volume(shift.UpVector)*half.Y+volume(shift.LookVector)*half.Z
		end
	end
	for _,door in self.doors do door.cf=self.chest*door.start end
	self.tick=tick
end
-- The camera and rider display the last completed interval. Keep the
-- visual joints on that interval too. Physics always sees the fixed pose.
function Dancer:sample(remainder)
	if not self.previous or not remainder then return self end
	local alpha=math.clamp(remainder*60,0,1)
	local view=self.view
	if not view then
		view={pose={}}
		self.view=view
	end
	local stamp=self.tick-1+alpha
	if view.stamp==stamp then return view end
	view.stamp=stamp
	view.tick=math.round(stamp)
	for k,cf in self.pose do view.pose[k]=self.previous[k]:Lerp(cf,alpha) end
	view.chest=view.pose[data.chest]*self.inverse[data.chest]
	return view
end
function Dancer:enters(cf)
	for _,door in self.doors do
		local d=cf.Position-door.cf.Position
		if d:Dot(d)<door.reach and Hull.trigger(cf,door.cf,door.size) then return true end
	end
	return false
end
return Dancer
