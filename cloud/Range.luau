-- Reproducible private integration course. Only analytic shapes are used.
-- Road performs spline evaluation. PartRoad and Contact read the same triangles.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local Road=if game then require(script.Parent.Road) else require("./Road")
local Range={}

function Range.new()
	local points={}
	for _, knot in {
		{0, 32, 0}, {0, 23, 23}, {0, 10, 52}, {2, -4, 87},
		{8, -13, 122}, {13, -12, 151}, {8, -23, 187},
		{-2, -44, 226}, {-10, -54, 272}, {-8, -57, 305},
		{0, -72, 345}, {2, -88, 384}, {2, -94, 414},
	} do
		table.insert(points,{knot[1],knot[2],knot[3],0,0,0,1,1,1,1})
	end
	local half={{0,0},{2.5,0},{4,.29},{5.45,1.15},{6,2.45}}
	local shape,pairs={},{}
	for i=1-#half,#half-1 do
		local pt=half[1+math.abs(i)]
		table.insert(shape,{pt[1]*math.sign(i),pt[2]})
		if #shape>1 then table.insert(pairs,{#shape-1,#shape}) end
	end
	local road=Road.new({
		level=-1,props={},boxes={},gates={},
		chunks={{origin={0,0,0},cp=points,profile=half,cut={0,1,.021},mat="Blue",shell=shape,edges=pairs}},
	})
	local section=road.chunks[1]
	section.strips={}
	for i=0,120 do
		local frame=road:atTF(1,i/120)
		local vertices={}
		for j,q in shape do vertices[j]=frame.p+frame.r*q[1]+frame.u*q[2] end
		section.strips[i+1]={vertices=vertices,tf=frame.tf}
	end
	section.spawn.p+=section.spawn.u*.56
	road.authored,road.rigid=true,true
	local function item(k,s,x)
		local here=road:at(s)
		local p=Road.surface(here,x,0)
		local pad=k==3
		p+=here.u*(if pad then .115 else .6)
		table.insert(road.items,{
			s=s,kind=k,chunk=1,angle=37*s,cf=Road.lookAt(p,p+here.f,here.u),
			size=if pad then V(4.3,.24,3.4) else V(.53,.62,.53),
			bob=here.u,half=here.u*.28,radius=.47,bound=6,
		})
	end
	for _,q in {{0,26,0},{0,33,0},{0,40,0},{3,60,0},{6,89,1},{0,105,-2},
		{0,126,1},{3,144,-.75},{6,175,0},{0,220,2},{3,245,0},
		{0,270,-2},{0,277,-2},{6,284,-2},{3,322,1},{0,365,1.5},{6,383,0}} do
		item(table.unpack(q))
	end
	local goal=road:at(road.length-9)
	road.trigger={cf=Road.lookAt(goal.p+goal.u*3,goal.p+goal.u*3+goal.f,goal.u), size=V(12,9,2)}
	return road
end

return Range
