-- Use the actual oriented corners as an independent, more precise test.
-- A loose test may keep extra scenery. A false rejection is a hole.
local F=require("../src/Race/Frustum")
local Roblox=require("@lune/roblox")
local V,C,R=Roblox.Vector3.new,Roblox.CFrame.new,Roblox.CFrame.Angles
local f=F.new()
local seed=848204
local function random()
	seed=seed*16807%2147483647
	return seed/2147483647
end
local function sym() return random()*2-1 end
local function rotation() return R(sym()*1.45,sym()*3.12,sym()*.84) end
local zero=V()
local corners={}
for x=-1,1,2 do
	for y=-1,1,2 do
		for z=-1,1,2 do table.insert(corners,V(x*.5,y*.5,z*.5)) end
	end
end
local function clip(eye,at,size,x,y)
	local visible,left,right,bottom,top=false,false,false,false,false
	for _,corner in corners do
		local p=eye:PointToObjectSpace(at*(corner*size))
		if p.Z<=0 then visible=true end
		if p.X>=p.Z*x then left=true end
		if -p.X>=p.Z*x then right=true end
		if p.Y>=p.Z*y then bottom=true end
		if -p.Y>=p.Z*y then top=true end
	end
	return visible and left and right and bottom and top
end
local trials,rejected,over=0,0,0
local box={}
for _,aspect in {.29,.55,.82,1,1.42,16/9,2.83,4.5} do
	for _,portion in {.62,.81,1} do
		for _,degrees in {46,58,67,93} do
			local tangent=math.tan(math.rad(degrees/2))
			for case=1,340 do
				local eye=C(sym()*650,sym()*200,sym()*650)*rotation()
				f:fit(eye,tangent,aspect*768,768,portion)
				local size=V(random()^3*105,random()^3*260,random()^3*825)+V(.01,.01,.01)
				local cf=eye*C(sym()*349,sym()*230,sym()*425)*rotation()
				F.bounds(cf,size,box)
				local exact=clip(eye,cf,size,tangent*aspect,tangent/portion)
				local keep=f:sees(box.pos-eye.Position,box.radius)
				assert(keep or not exact,"edge lost at aspect "..aspect)
				if keep and not exact then over+=1 end
				if not keep then rejected+=1 end
				trials+=1
			end
		end
	end
end
assert(rejected>trials*.35)
-- Stage 4, tick 267. Bottom corners behind the camera can pass an
-- individual plane even when the remaining corners are all outside.
-- Keep that borderline support when adding overscan for the counter.
do
	local eye=C(-.06675714,-25.156906,-96.33744,.999997556,.001174355,-.001879536,
		.000413957,.734172702,.678962648,.002177247,-.678961813,.734170377)
	local pole=C(25,-25.1681156,-80.9817352)
	local dim=V(9.637683,81.958786,1.300105)
	local t=math.tan(math.rad(25))
	assert(clip(eye,pole,dim,t*1402/446.4,t))
	local support=F.bounds(pole,dim)
	f:fit(eye,t,1402,446.4,.9)
	assert(f:sees(support.pos-eye.Position,support.radius),"overscan lost a line pole")
end
f:fit(C(),1,100,100,1)
assert(f:sees(V(50,0,-20),V(31,1,1)))
assert(not f:sees(V(50,0,-20),V(10,1,1)))
assert(not f:sees(V(0,0,49),V(2,2,2)))
f:fit(C(),1,0,0,1)
assert(f:sees(V(0,0,49),zero))
print("Frustum |",trials,"poses,",rejected,"culled,",over,"extra, no false rejections")
