-- VapeLoungePlayer. Unity integrates the previous VelocityChange before
-- Update reads the camera for the next one. FreezeRotation still allows
-- the controller to slide, climb a step and push a second player.
local api=if game then nil else require("@lune/roblox")
local Rotation=if game then require(script.Parent.Rotation) else require("./Rotation")
local Room=if game then require(script.Parent.RoomCollision) else require("./RoomCollision")
local Contact=if game then require(script.Parent.LoungeContact) else require("./LoungeContact")
local Road=if game then require(script.Parent.Road) else require("./Road")
local V=(Vector3 or api.Vector3).new
local O,Y=V(),V(0,1,0)
local center=Y*1.16
local rootDef={radius=.19,span=Y*.935,reach=1.145}
local clamp=math.clamp
local Walk={}
Walk.__index=Walk
function Walk.new(p)
	local c={def=rootDef,arm=rootDef.span,inv=1,x=O,y=O,z=O,w=O,v=O,player=p,frozen=true,friction=.3}
	return setmetatable({bodies={c},root=c,player=p},Walk)
end
function Walk:prepare(world,room,st,dt)
	local p,c=self.player,self.root
	c.center=p.pos+center
	c.v=p.vel+(self.force or O)-Y*(9.81*dt)
	self.force=nil
	self.hip=c.center
	self.door=if st.scene=="Station" then Room.selector(st.meta.markers,st.occupied,c) else nil
	room:touch(world,c)
	Contact.pair(world,c,room.guard)
end
function Walk:pass() end
function Walk:predict()
	self.speed=self.root.v
end
function Walk:finish(dt)
	local p=self.player
	p.pos+=self.speed*dt
	p.vel=self.root.v
end
function Walk:update(u,dt)
	local p=self.player
	local v=(p.forward*u.y+p.right*u.x)*2
	local d=v-p.vel
	self.force=V(clamp(d.X,-10,10),0,clamp(d.Z,-10,10))*(if p.ground then 1 else .4)
	if v.Magnitude>.001 then p.heading=Road.lookAt(O,v.Unit) end
	p.rot=Rotation.spherical(p.rot,p.heading,6*dt)
	local speed=V(p.vel.X,0,p.vel.Z).Magnitude
	if p.gait then
		p.gait:step(speed)
		return
	end
	p.weight+=((if speed>.001 then math.min(1,speed) else 0)-p.weight)*.24
	p.walk+=dt*math.min(speed*.5,1.25)
end
return Walk
