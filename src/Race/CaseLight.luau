-- Sample Standard on the rigid phone in scene units before compressing
-- the foreground. The source albedo is uniform. Share samples only for
-- vertices with the same face orientation and nearby shadow coordinates.
local api=if game then nil else require("@lune/roblox")
local Costume=if game then require(script.Parent.Costume) else require("./Costume")
local Device=if game then require(script.Parent.DeviceShadow) else require("./DeviceShadow")
local V=(Vector3 or api.Vector3).new
local V2=(Vector2 or api.Vector2).new
local Case={}
Case.__index=Case
local round,floor=math.round,math.floor
local function group(item)
	local n=item.geom
	local grid=if n.Z<-.99 then 8 else 1
	-- Around the earpiece a small change in normal crosses the sun
	-- during a swipe. Keep the bevel separate from the flat cover.
	local k=if n.Z<-.96 then 22 else 3
	local key=round(n.X*k)*4096+round(n.Y*k)*64+round(n.Z*k)
	return key*2048+floor(item.point.X*grid)*32+floor(item.point.Y*grid)
end
function Case.new(pass,d,raw,target)
	local self=setmetatable({target=target,samples={},shadow=Device.new()},Case)
	local groups,vertex={},{}
	for i=1,d.nv do
		local item=Costume.wristSample(raw,d,i,pass.hand)
		local key=group(item)
		local entry=groups[key]
		if not entry then
			entry=item
			groups[key]=entry
			entry.offsets={}
			entry.count=1
			table.insert(self.samples,entry)
		else
			entry.point+=item.point
			entry.geom+=item.geom
			entry.count+=1
		end
		vertex[i]=entry.offsets
	end
	for _,entry in self.samples do
		entry.geom=entry.geom.Unit
		entry.detail=entry.geom
		entry.point/=entry.count
	end
	local function put(at,offset)
		local list=vertex[buffer.readu16(raw,at)+1]
		list[#list+1]=offset
	end
	local at=d.patch[1]-6*d.nf
	for i=0,d.nf-1 do
		local p=i%128*8+floor(i/128)*2048
		put(at,p)
		put(at+2,p+4)
		put(at+4,p+1024)
		put(at+2,p+1028)
		at+=6
	end
	self.pass=pass
	self.light=table.clone(pass)
	self.light.channels=nil
	local scale=pass.reflection or 0
	self.device=V(.103,.098,.146)*scale
	self.skin=V(.069,.074,.104)*scale
	return self
end
local function mapped(pass,c)
	if pass.channels then return V(pass.channels(c.X,c.Y,c.Z,pass.signalQ)) end
	return V(math.min(1,c.X),math.min(1,c.Y),math.min(1,c.Z))
end
function Case:draw(hand,poses,eye)
	local light,pass=self.light,self.pass
	local shadow=self.shadow
	for _,v in hand.thumb.items do
		local tint,p=Costume.handVertex(light,poses,v,eye)
		v.live=p
		v.last=mapped(pass,tint+self.skin)
	end
	local parts=shadow.parts
	parts[1],parts[2],parts[3]=hand.thumb,hand.grip,hand.palm
	Device.draw(shadow,poses[pass.glass],eye:VectorToObjectSpace(pass.sun))
	local s=self.target
	local pixels=s.bytes
	local dirty=false
	for _,v in self.samples do
		local c=mapped(pass,Costume.handVertex(light,poses,v,eye,shadow)+self.device)
		local q=4278190080+round(c.X*255)+256*round(c.Y*255)+65536*round(c.Z*255)
		if v.color~=q then
			v.color=q
			dirty=true
			for _,at in v.offsets do buffer.writeu32(pixels,at,q) end
		end
	end
	if dirty then s.image:WritePixelsBuffer(V2(),s.dim,pixels) end
end
return Case
