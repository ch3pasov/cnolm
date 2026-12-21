-- AssetService can deny both editable images and meshes. This last tier
-- uses only Parts. It shares the capture, lens, inputs and room state.
local Art=require(script.Parent.Art)
local Shapes={}
local V,C,A=Vector3.new,CFrame.new,CFrame.Angles
local rgb=Color3.fromRGB
local ink,purple,blue,ice=rgb(32,20,68),rgb(97,65,164),rgb(105,160,236),rgb(186,239,255)
local lime,pink,gold=rgb(34,242,166),rgb(255,72,158),rgb(255,200,71)
local disc,ball=Enum.PartType.Cylinder,Enum.PartType.Ball
local up,face=A(0,0,math.pi/2),A(0,math.pi/2,0)
local function part(parent,name,cf,size,color,shape,fade)
	local p=Instance.new("Part")
	p.Name=name
	p.Anchored=true
	p.CanCollide,p.CanQuery,p.CanTouch,p.CastShadow=false,false,false,false
	p.Material=Enum.Material.SmoothPlastic
	p.Size,p.CFrame,p.Color=size,cf,color
	if shape then p.Shape=shape end
	if fade then p.Transparency=fade end
	p.Parent=parent
	return p
end
local function point(v) return V(v[1],v[2],v[3]) end

local function lounge(m,bank)
	local function wall(x,y,z,w,h,d,col,name)
		return part(m,name or "Room",C(x,y,z),V(w,h,d),col)
	end
	wall(-1.5,-.15,-.3,9.2,.3,12,ice)
	wall(.1,-.44,8.38,12.4,.34,5.5,purple)
	wall(2.99,4,-.27,.23,8,11.8,rgb(174,127,205))
	for i=-5,5 do wall(2.86,4,i,.05,8,.026,purple) end
	for i=1,7 do wall(2.86,i,-.27,.05,.026,11.8,purple) end
	wall(2.8,4,.4,.16,1.1,5.2,ink)
	for k=-2,2 do wall(2.7,4,.42+k*.82,.09,.1+.15*math.abs(k),.69,if k>0 then lime else pink) end
	wall(2.28,.71,-.65,1.2,1.42,8,blue)
	wall(2.22,1.42,-.65,1.37,.12,8.16,ice)
	part(m,"Duke",C(2,1.94,-.3),V(.55,.74,.42),ink,ball)
	part(m,"Duke",C(2.1,2.52,-.3),V(.61,.64,.6),rgb(246,166,197),ball)
	for i,v in bank.index.Lounge.stools do
		if i==4 then break end
		local at=C(point(v))
		part(m,"Seat",at*up,V(1.1,.13,.13),purple,disc)
		part(m,"Seat",at*C(0,.5,0)*up,V(.13,.82,.82),ink,disc)
	end
	for i,z in {2.96,-4.12} do
		for j=1,5 do
			local at=C(1.12,5.719,z)*A(0,math.pi*.4*j,0)*C(.55,0,0)
			part(m,"Fan"..i,at,V(1.24,.063,.21),ink)
		end
	end
	wall(-1.54,.7,5.55,9.13,1.4,.27,purple,"WindowFrame")
	wall(-1.54,4.72,5.55,9.13,.32,.27,purple,"WindowFrame")
	for _,x in {-5.27,-3.69,-.465,1.08} do wall(x,3,5.55,.11,3.22,.21,blue,"WindowFrame") end
	for i,p in bank.meta.panes do
		part(m,"Pane"..i,C(point(p)),V(p[4],p[5],p[6]),ice,nil,.56)
	end
	wall(5.8,2,8.07,.27,4.53,5.56,rgb(127,76,155))
	local d=bank.meta.chute
	local x,z=d[1],d[3]
	wall(x,.25,z,2.07,1,3.39,ink)
	for i=-1,1,2 do
		wall(x+i*1.04,.66,z,.14,1.83,3.55,lime)
		wall(x,.66,z+i*1.75,2.1,1.83,.11,lime)
	end
	part(m,"Hatch",C(x+1.28,2.27,z)*A(0,0,-.35),V(.13,1.97,3.49),ink)
end

local function station(m,bank)
	part(m,"Lobby",C(0,-.33,16.35)*up,V(.69,20.3,20.3),blue,disc)
	part(m,"Lobby",C(0,-.32,16.35)*up,V(.58,23.4,23.4),ice,disc,.44)
	for _,z in {13.6,16.4,19.2,22.0} do
		part(m,"Lobby",C(0,.02,z),V(14,.012,.04),ice)
	end
	part(m,"Glass",C(0,3.32,10.1),V(20,7,.09),ice,nil,.53)
	part(m,"Lobby",C(0,4.26,11.16),V(12.33,1.28,.34),purple)
	part(m,"Lobby",C(0,4.14,11.36),V(11,.09,.07),gold)
	part(m,"Lobby",C(0,1.52,11.24),V(1.66,3.21,.42),ink)
	part(m,"Lobby",C(0,.85,11.95),V(1.76,1.58,1.28),ink)
	part(m,"Duke",C(0,1.95,12),V(.43,.94,.73),purple,ball)
	part(m,"Duke",C(0,2.47,12.08),V(.48,.54,.53),rgb(241,141,144),ball)
	for i,pose in bank.meta.coffin do
		local x=pose[1]
		part(m,"Lobby",C(x,.087,14.25),V(2,.16,5.96),ice)
		for side=-1,1,2 do
			part(m,"Lobby",C(x+side, .41,14.25),V(.064,.6,5.99),blue,nil,.45)
			part(m,"Lobby",C(x+side, .73,14.25),V(.08,.08,5.99),purple)
		end
		part(m,"Lobby",C(x,1.1,10.48)*face,V(.28,3.8,3.8),blue,disc)
		part(m,"Mouth"..i,C(x,1.1,10.65)*face,V(.09,2.77,2.77),ink,disc)
		local vehicle=Art.coffin(i,false)
		vehicle:PivotTo(C(unpack(pose)))
		for _,p in vehicle:GetChildren() do
			if p.Transparency<1 then p.Name="Coffin"..i p.Parent=m end
		end
		vehicle:Destroy()
	end
	for _,s in bank.index.Station.surfaces do
		if s.tag:sub(1,4)=="Vase" then part(m,s.tag,C(point(s.center)),V(.64,.96,.64),rgb(248,179,214),ball) end
	end
	local p=C(unpack(bank.meta.miniPhone))
	part(m,"Portal",p,V(2.83,5.7,.22),ink)
	part(m,"Portal",p*C(0,0,-.15),V(2.56,4.57,.09),ice)
	part(m,"Portal",p*C(0,0,-.21)*A(0,0,math.pi/4),V(.83,.83,.045),pink)
	for _,x in {-1,1} do part(m,"Portal",p*C(.28*x,.29,-.21),V(.815,.815,.06),pink,ball) end
	part(m,"Portal",p*C(0,-2.56,-.13),V(.24,.24,.048),pink,ball)
end
function Shapes.room(bank,scene,parent)
	local m=Instance.new("Model")
	m.Name=scene
	if scene=="Lounge" then lounge(m,bank) else station(m,bank) end
	m.Parent=parent
	return m
end

-- A segmented avatar in the bind pose. Each piece follows its dominant
-- joint with the same world-space transforms used by the skin renderer.
function Shapes.avatar(info,parent,id)
	local m=Instance.new("Model")
	m.Name="Hero"..id
	local pieces={}
	local skin=({rgb(242,167,154),rgb(132,93,89),rgb(217,158,122)})[id]
	local hair=({rgb(168,68,47),ink,rgb(210,203,149)})[id]
	local jacket=({rgb(144,158,244),ice,rgb(50,205,115)})[id]
	local trousers=({ink,blue,purple})[id]
	local function joint(name)
		local p=info.joints[name]
		return V(p[2],p[3],p[4])
	end
	local function box(name,at,size,color,shape)
		local p=part(m,name,at,size,color,shape)
		table.insert(pieces,{p=p,id=info.joints[name][1],at=at})
	end
	local function limb(a,b,w,h,tint)
		local l,r=joint(a),joint(b)
		local size=V(w,h,(r-l).Magnitude+.049)
		local upDir=if math.abs((r-l).Unit.Y)>.97 then Vector3.zAxis else Vector3.yAxis
		box(a,CFrame.lookAt((l+r)*.5,r,upDir),size,tint)
	end
	local head=C(joint("Head"))
	box("Hips",C(joint("Hips"))*C(0,-.03,0),V(.31,.21,.2),trousers)
	box("Spine",C(joint("Spine")),V(.29,.22,.19),jacket)
	box("Spine2",C(joint("Spine2")),V(.367,.26,.21),jacket)
	box("Neck",C(joint("Neck")),V(.117,.225,.13),skin)
	box("Head",head*C(0,.012,-.01),V(.254,.299,.24),skin,ball)
	box("Head",head*C(0,.11,0),V(.28,.162,.263),hair,ball)
	box("Head",head*C(0,-.046,-.129),V(.067,.014,.012),ink)
	if id==1 then
		box("Head",head*C(0,.198,.074),V(.17,.168,.156),hair,ball)
	elseif id==2 then
		box("Head",head*C(0,-.063,-.068),V(.246,.11,.165),ice)
		box("Head",head*C(0,.136,-.049),V(.339,.075,.368),ink)
	else
		box("Head",head*C(0,.008,-.115),V(.295,.054,.044),ink)
	end
	for i,side in {"Left","Right"} do
		local s=if i==1 then -1 else 1
		box("Head",head*C(.058*s,.013,-.12),V(.033,.038,.02),ink,ball)
		limb(side.."Arm",side.."ForeArm",.115,.106,if id==1 then skin else jacket)
		limb(side.."ForeArm",side.."Hand",.091,.087,if id==1 then skin else jacket)
		box(side.."Hand",C(joint(side.."Hand"))*C(s*.04,0,0),V(.146,.099,.097),if id==2 then ink else skin,ball)
		limb(side.."UpLeg",side.."Leg",.156,.16,trousers)
		limb(side.."Leg",side.."Foot",.129,.138,trousers)
		box(side.."Foot",C(joint(side.."Foot"))*C(0,-.056,-.045),V(.138,.123,.256),if id==2 then ink else ice)
	end
	m.Parent=parent
	return m,pieces
end
return Shapes
