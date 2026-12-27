-- Slot identity travels through the campaign. Only the skeleton, contact
-- geometry and animation clips are shared with an existing guest.
local api=if game then nil else require("@lune/roblox")
local CF=CFrame or api.CFrame
local V=(Vector3 or api.Vector3).new
local Road=if game then require(script.Parent.Road) else require("./Road")
local Roster={avatar=4,body=2}
function Roster.motion(id,meta)
	if id~=Roster.avatar then return id end
	return (meta and meta.guestBody) or Roster.body
end

-- The open end of the counter, beyond the third guest and the last stool.
-- The phone and world lenses both aim at the guest in room coordinates.
local place=V(.49,0,2.96)
local pose=Road.lookAt(place,place+V(-1,0,-.19))
local frame=pose*CF.new(0,1.55,-2.24)
local camera=frame*CF.new(0,0,-.72)*CF.Angles(0,math.pi,0)
Roster.guest={pose={pose:GetComponents()},frame={frame:GetComponents()},height=.49}
Roster.spawn=pose
Roster.portrait=camera
function Roster.extend(source,body)
	if source.avatar[Roster.avatar] then return source end
	local meta=table.clone(source)
	for _,k in {"avatar","portrait","land","rest"} do meta[k]=table.clone(source[k]) end
	meta.avatar[4],meta.portrait[4]=Roster.guest.pose,{camera:GetComponents()}
	-- A shared station launches both players at the same instant. Use
	-- a free landing and its matching animation if guest two also plays.
	meta.guestBody=body or Roster.body
	meta.land[4],meta.rest[4]=source.land[meta.guestBody],source.rest[meta.guestBody]
	return meta
end
return Roster
