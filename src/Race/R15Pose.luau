-- Retarget a sampled skin (including a live ragdoll) to one R15 skeleton.
-- A skin matrix takes a point from bind space to actor space. R15 arms
-- hang down in bind space, while the source arms point sideways. Carry
-- this difference through the rotations and join at the avatar's own
-- sockets. Copying the source joint positions would pull outfits apart.
local api=if game then nil else require("@lune/roblox")
local CF=CFrame or api.CFrame
local V=Vector3 or api.Vector3
local C=CF.new
local Pose={}
Pose.__index=Pose
local limbs={
	{"UpperTorso","LowerTorso","Waist","Spine2"},
	{"Head","UpperTorso","Neck","Head"},
}
for _,side in {"Left","Right"} do
	local function limb(part,parent,socket,joint,nextPart,tip)
		table.insert(limbs,{side..part,parent,side..socket,side..joint,
			nextPart and side..nextPart,tip and side..tip})
	end
	limb("UpperArm","UpperTorso","Shoulder","Arm","Elbow","ForeArm")
	limb("LowerArm",side.."UpperArm","Elbow","ForeArm","Wrist","Hand")
	limb("Hand",side.."LowerArm","Wrist","Hand")
	limb("UpperLeg","LowerTorso","Hip","UpLeg","Knee","Leg")
	limb("LowerLeg",side.."UpperLeg","Knee","Leg","Ankle","Foot")
	limb("Foot",side.."LowerLeg","Ankle","Foot")
end
local function bind(j)
	return V.new(j[2],j[3],j[4])
end
local function align(a,b)
	if a.Magnitude<1e-5 or b.Magnitude<1e-5 then return C() end
	local u,v=a.Unit,b.Unit
	local axis=u:Cross(v)
	local dot=math.clamp(u:Dot(v),-1,1)
	if axis.Magnitude>1e-5 then return CF.fromAxisAngle(axis.Unit,math.acos(dot)) end
	if dot>=0 then return C() end
	return CF.fromAxisAngle(u:Cross(if math.abs(u.X)>.9 then V.yAxis else V.xAxis).Unit,math.pi)
end

-- Sockets are the actual RigAttachment positions for the user's package.
-- Compute stature from the skeleton, ignoring hair, wings, hats and tools.
function Pose.new(parts,joints)
	local hip=joints.Hips
	local self=setmetatable({root=hip[1],bind=bind(hip),nodes={},frames={}},Pose)
	local neutral={LowerTorso=V.zero}
	local alignments={}
	for _,link in limbs do
		local part,parent,socket,bone,distal,tip=unpack(link)
		local a,b=parts[parent][socket],parts[part][socket]
		local j=joints[bone]
		local correction=C()
		if distal then
			correction=align(parts[part][distal]-b,bind(joints[tip])-bind(j))
		elseif part=="LeftHand" or part=="RightHand" then
			correction=alignments[parent]
		end
		neutral[part]=neutral[parent]+a-b
		alignments[part]=correction
		table.insert(self.nodes,{name=part,parent=parent,index=j[1],rotation=correction,a=a,b=b})
	end
	local floor=math.min(neutral.LeftFoot.Y-parts.LeftFoot.size.Y*.5,neutral.RightFoot.Y-parts.RightFoot.size.Y*.5)
	local crown=neutral.Head.Y+parts.Head.size.Y*.5
	assert(crown-floor>.01,"Invalid avatar height")
	self.scale=2.16/(crown-floor)
	self.offset=V.new(0,-floor*self.scale-self.bind.Y,0)
	-- At 50 degrees the animated glass covers 0.33 world units per
	-- unit of depth. Frame the head and shoulders, allowing for sway.
	local head=parts.Head.size*self.scale
	local torso=parts.UpperTorso.size*self.scale
	local distance=math.clamp(math.max(head.X*3.65,torso.X*3.1)+head.Z*.5,2.15,4.15)
	self.portrait={height=(neutral.Head.Y-floor)*self.scale-distance*.11,depth=distance}
	for _,node in self.nodes do node.a*=self.scale node.b*=self.scale end
	return self
end
function Pose:sample(skin,at)
	local frames=self.frames
	local hip=at*skin[self.root]
	frames.LowerTorso=hip*C(self.bind+self.offset)
	for _,node in self.nodes do
		local pivot=frames[node.parent]*node.a
		local rotation=at.Rotation*skin[node.index].Rotation*node.rotation
		frames[node.name]=rotation+(pivot-rotation:VectorToWorldSpace(node.b))
	end
	return frames
end
return Pose
