-- Collision fixture for a code-only course. No exported models or motion tracks.
-- Segment numbering matches the joint order consumed by Ragdoll.
local identity = {0, 0, 0, 1}
local dummy = {
	rest = identity, bodies = {}, pieces = {}, alternatives = {},
	lighting = {ambient=.48, intensity=1, direction={-1,-2,-1}},
	skeleton = {head=identity, offset={0,.12,0}, parts={}},
}
local function segment(parent,x,y,dx,dy,r)
	local i = #dummy.bodies + 1
	local mass = (r*2)^2 * (math.abs(dx+dy)+2*r) * 90
	local across = mass * ((math.abs(dx+dy)+2*r)^2 + 4*r*r) / 12
	local along = mass * r*r*.5
	dummy.bodies[i] = {
		parent=parent, radius=r, center={x+dx/2,y+dy/2,0}, pivot={x,y,0},
		axis={0,0,1}, swing={1,0,0}, limits={-50,50,35,0}, span={dx/2,dy/2,0},
	}
	dummy.skeleton.parts[i] = {
		mass=mass, basis=identity, tensor={if dx==0 then across else along, if dy==0 then across else along, across},
	}
end

segment(0, 0,0, 0,.28,.135)
segment(1, 0,0, 0,-.13,.115)
segment(1, 0,.42, 0,.015,.128)
for _, side in {-1,1} do
	local joint = #dummy.bodies + 1
	segment(1, .19*side,.28, .24*side,0,.067)
	segment(joint, .43*side,.28, .23*side,0,.055)
end
for _, side in {-1,1} do
	local joint = #dummy.bodies + 1
	segment(2, .10*side,-.17, 0,-.33,.077)
	segment(joint, .10*side,-.5, 0,-.33,.064)
end

-- Eight corners, six faces. This simple collision solid goes through the same
-- two random cutting planes and the same rigid-body solver as the full client.
local shell = {name="Sled", offset={0,0,0},vertices={},faces={}}
for _, z in {-1,1} do
	for _, y in {-1,1} do
		for _, x in {-1,1} do
			table.insert(shell.vertices,{x*.37,y*.15,z*.91,(x+1)/2,(z+1)/2,x*.577,y*.577,z*.577})
		end
	end
end
for _, f in {{1,3,4,2},{5,6,8,7},{1,5,7,3},{2,4,8,6},{1,2,6,5},{3,7,8,4}} do
	table.insert(shell.faces,{f[1],f[2],f[3]})
	table.insert(shell.faces,{f[1],f[3],f[4]})
end
dummy.shells={shell}
return dummy
