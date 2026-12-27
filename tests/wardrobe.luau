-- Standalone, synthetic player account and articulated R15. Exercise the
-- production outfit loader, pose solver and camera transforms without a
-- network connection, Studio, game assets or an actual user's appearance.
local r=require("@lune/roblox")
local fs=require("@lune/fs")
local luau=require("@lune/luau")
local Pose=require("../src/Race/R15Pose")
local Recovery=require("../src/Race/RecoveryPose")
local C,V,A=r.CFrame.new,r.Vector3.new,r.CFrame.Angles
local function near(a,b)
	assert((a-b).Magnitude<.00005,tostring(a).." ~= "..tostring(b))
end
local function object(parent,class,name)
	local item=r.Instance.new(class)
	item.Name=name
	item.Parent=parent
	return item
end
local scale={}
r.implementMethod("Model","GetScale",function(m) return scale[m] or 1 end)
r.implementMethod("Model","ScaleTo",function(m,value)
	assert(value>0)
	local factor=value/m:GetScale()
	scale[m]=value
	for _,piece in m:GetDescendants() do
		if piece:IsA("BasePart") then piece.Size*=factor end
	end
end)

local joints,skin={},{}
local function joint(name,x,y,z)
	local i=#skin+1
	joints[name]={i,x,y,z}
	skin[i]=C()
end
joint("Hips",0,1,0)
joint("Spine2",0,1.45,0)
joint("Head",0,1.8,0)
for _,side in {"Left","Right"} do
	local s=if side=="Left" then -1 else 1
	joint(side.."Arm",.22*s,1.54,0)
	joint(side.."ForeArm",.54*s,1.54,0)
	joint(side.."Hand",.86*s,1.54,0)
	joint(side.."UpLeg",.13*s,1,0)
	joint(side.."Leg",.13*s,.58,.02)
	joint(side.."Foot",.13*s,.14,0)
end
local function mannequin()
	local model=object(nil,"Model","Outfit")
	object(model,"Humanoid","Humanoid")
	object(model,"LocalScript","Animate")
	object(model,"Sound","Run")
	object(model,"Shirt","Jacket")
	local function part(name,h)
		local b=object(model,"Part",name)
		b.Size=V(.6,h,.55)
		return b
	end
	local function socket(owner,name,x,y)
		object(owner,"Attachment",name.."RigAttachment").CFrame=C(x,y,0)
	end
	part("HumanoidRootPart",2)
	local lower,upper=part("LowerTorso",.8),part("UpperTorso",1.2)
	socket(lower,"Waist",0,.4)
	socket(upper,"Waist",0,-.6)
	socket(upper,"Neck",0,.6)
	socket(part("Head",1),"Neck",0,-.5)
	for _,dir in {"Left","Right"} do
		local sign=if dir=="Left" then -1 else 1
		local shoulder=object(upper,"Bone",dir.."Clavicle")
		shoulder.CFrame=C(.32*sign,.3,0)
		socket(shoulder,dir.."Shoulder",.18*sign,.05)
		socket(lower,dir.."Hip",.23*sign,-.4)
		for _,kind in {"Arm","Leg"} do
			local a,b,c,h
			if kind=="Arm" then a,b,c,h="Shoulder","Elbow","Wrist",.72
			else a,b,c,h="Hip","Knee","Ankle",.94 end
			local top=part(dir.."Upper"..kind,h)
			local bottom=part(dir.."Lower"..kind,h)
			local endPiece=part(dir..(if kind=="Arm" then "Hand" else "Foot"),.32)
			socket(top,dir..a,0,h*.5)
			socket(top,dir..b,0,-h*.5)
			socket(bottom,dir..b,0,h*.5)
			socket(bottom,dir..c,0,-h*.5)
			socket(endPiece,dir..c,0,.16)
		end
	end
	local hair=object(object(model,"Accessory","Hair"),"Part","Handle")
	object(hair,"Attachment","HairAttachment").CFrame=C(0,-.2,0)
	object(model.Head,"Attachment","HairAttachment").CFrame=C(0,.5,0)
	local pin=object(object(model,"Accessory","Pin"),"Part","Handle")
	local weld=object(pin,"Weld","AccessoryWeld")
	weld.Part0,weld.Part1=pin,upper
	weld.C0,weld.C1=C(0,.18,0),C(0,.2,.32)
	return model
end
local player={LocalPlayer={UserId=123}}
local clock,queue,attempts,warnings=0,{},0,0
local function defer(f) table.insert(queue,f) end
local function run()
	assert(#queue==1,"Duplicate appearance request")
	table.remove(queue,1)()
end
function player:GetHumanoidDescriptionFromUserIdAsync(id)
	assert(id==self.LocalPlayer.UserId)
	attempts+=1
	return r.Instance.new("HumanoidDescription")
end
function player:CreateHumanoidModelFromDescriptionAsync(desc,typ)
	assert(typ==r.Enum.HumanoidRigType.R15 and desc:IsA("HumanoidDescription"))
	local body=mannequin()
	if attempts==1 then body.RightHand:Destroy() end
	return body
end
local env={game={GetService=function() return player end},script={Parent={R15Pose=Pose}},
	require=function(m) return m end,Enum=r.Enum,Instance=r.Instance,Vector3=r.Vector3,CFrame=r.CFrame,
	os={clock=function() return clock end},task={defer=defer},warn=function() warnings+=1 end}
local Avatar=luau.load(fs.readFile("src/Race/Avatar.luau"),{debugName="Avatar",environment=env})()
Avatar.request(joints)
Avatar.request(joints)
run()
assert(attempts==1 and warnings==1 and not Avatar.ready())
clock=4.99
assert(not Avatar.ready() and #queue==0)
clock=5.01
assert(not Avatar.ready())
run()
assert(Avatar.ready() and attempts==2)
Avatar.request(joints)
assert(#queue==0)
local screen=object(nil,"ViewportFrame","Bar")
local guest=Avatar.new(joints,screen)
local outfit=guest.body.model
assert(#guest.pose.nodes==14)
assert(guest.pose.portrait.depth>=2.15 and guest.pose.portrait.depth<=4.15)
assert(guest.pose.portrait.height>0 and guest.pose.portrait.height<2.16)
assert(outfit.Jacket and not outfit:FindFirstChild("Animate") and not outfit:FindFirstChild("Run"))
assert(outfit.Head.Anchored and not outfit.Head.CanCollide and not outfit.Head.CanTouch)
assert(outfit.HumanoidRootPart.Transparency==1)
local other=object(nil,"ViewportFrame","Station")
local copy
local camera=C(-1.5,1.7,-1)*A(.13,.6,.2)
local transform=C(1.4,6,-2)*A(-.6,1.2,-.12)
for i=0,90 do
	local t=i/90
	for j in skin do skin[j]=A(t*.7,math.sin(j*t)*1.2,-t*j*.3) end
	guest:apply(skin,C(.5,0,3)*A(.1,1.2,.2))
	local frames=guest.pose.frames
	for _,node in guest.pose.nodes do
		near(frames[node.parent]*node.a,frames[node.name]*node.b)
	end
	local k=.05+.61*t
	guest:portrait(camera,k)
	local head=camera:PointToObjectSpace(frames.Head.Position)
	local scaleK=guest.pose.scale*k
	near(outfit.Head.CFrame.Position,head*k)
	near(outfit.Hair.Handle.CFrame.Position,outfit.Head.CFrame*V(0,.7*scaleK,0))
	near(outfit.Pin.Handle.CFrame.Position,outfit.UpperTorso.CFrame*(V(0,.02,.32)*scaleK))
	guest:restore()
	near(outfit.Head.CFrame.Position,frames.Head.Position)
	copy=guest:station(other,copy,transform,k)
	near(copy.model.Head.CFrame.Position,transform*frames.Head.Position*k)
	assert(copy.world.Parent==other and #other:GetChildren()==1)
end
guest.body.world.Parent=nil
guest:station(other,copy,transform,1)
assert(not copy.world.Parent)
print("PASS delayed R15, validation and retry, 14 connected joints, clothing, accessories, phone and station")

-- A half-turn of the root must leave the child's bone at full length.
local info={order={{1,0,{0,0,0}},{2,1,{0,-1,0}}}}
local blend=Recovery.new({index={Rest1={gait=info}}},1)
for i=0,45 do
	local turn=A(0,0,2.9)
	local poses={C(),C()}
	blend:blend(poses,poses,C(),{turn,turn},C(),i/45)
	near(poses[1]*V(0,1,0),poses[2]*V(0,1,0))
end
local t0,m0=Recovery.light(0)
local t1,m1=Recovery.light(43/60)
assert(t0==0 and m0==0 and m1==1 and t1<.75)
print("PASS in-place joint-local recovery and light-mode handoff")

-- A landing can point nearly backwards. When the source turns past a
-- half-turn during the rise, the blend must stay on its initial arc.
local take={}
function take:sample(sec,_,out)
	local rot=A(0,0,math.pi+(sec-2/60)*.9)
	out[1],out[2]=rot,rot
	return out
end
local bank={index={catalog={land={{0,0,0}}},Rest1={gait=info}},clip=function(_,id)
	assert(id=="Stand1")
	return take
end}
local actor={getFrom="fall",rot=C(),clock=0,gait={skin={C(),C()}}}
local body={player=actor,frames={C(),C()},skin={1,2},neutral={C(),C()},upFrom=V()}
local rise=Recovery.new(bank,1)
rise:start(body,actor,true)
local last=V(0,1,0)
for k=0,45 do
	actor.clock=(k+1)/60
	local rig={poses={C(),C()}}
	rise:draw(body,rig,C(),0)
	local tip=rig.poses[1]*V(0,1,0)
	near(tip,rig.poses[2]*V(0,1,0))
	assert((tip-last).Magnitude<.38,"Recovery flipped at "..k)
	if k>=18 and k<=30 then near(tip,take:sample((k+2)/60,false,{})[1]*V(0,1,0)) end
	last=tip
end
near(last,V(0,1,0))
assert(body.frames[1]==C() and actor.gait.skin[1]==C())
actor.getFrom="dive"
rise:start(body,actor,true)
assert(not rise.correction)
actor.getFrom="fall"
rise:start(body,actor,false)
assert(not rise.correction)
print("PASS opposite landing, recorded middle frames and seamless return to walking")
