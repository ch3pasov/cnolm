-- Client-only wardrobe. No Player.Character, uploaded assets, names or
-- networked character physics. Load once alongside the opening cards.
local Players=game:GetService("Players")
local Pose=require(script.Parent.R15Pose)
local Avatar={}
Avatar.__index=Avatar
-- A split-screen cabinet has one optional fourth guest. Online, the
-- first seat owns that outfit on both machines. Keep the local template
-- for returning to solo and discard late results from a departed pair.
local personal={id=Players.LocalPlayer.UserId}
local outfit=personal
function Avatar.use(id)
	id=id or personal.id
	if outfit.id==id then return end
	if outfit~=personal then
		outfit.retired=true
		if outfit.template then outfit.template:Destroy() end
	end
	outfit=if id==personal.id then personal else {id=id}
end
-- Modern packages can mount rig and accessory attachments below
-- bones (for example, torso -> spine -> chest -> clavicle). Resolve
-- their bind frames in the owning part, before resizing the model.
local function localFrame(item,part)
	local cf=item.CFrame
	local up=item.Parent
	while up~=part do
		if not up or not up:IsA("Attachment") then return nil end
		cf=up.CFrame*cf
		up=up.Parent
	end
	return cf
end
local function sockets(model)
	local result={}
	for _,part in model:GetChildren() do
		if not part:IsA("BasePart") then continue end
		local points={size=part.Size}
		for _,item in part:GetDescendants() do
			if item:IsA("Attachment") then
				local name=item.Name:match("^(.*)RigAttachment$")
				local cf=name and localFrame(item,part)
				if cf then points[name]=cf.Position end
			end
		end
		result[part.Name]=points
	end
	return result
end
local function prepare(model,joints)
	model.Name="LocalOutfit"
	model.Archivable=true
	local human=assert(model:FindFirstChildOfClass("Humanoid"))
	human.DisplayDistanceType=Enum.HumanoidDisplayDistanceType.None
	human.AutomaticScalingEnabled=false
	human.RequiresNeck=false
	human.BreakJointsOnDeath=false
	human.EvaluateStateMachine=false
	for _,item in model:GetDescendants() do
		if item:IsA("BaseScript") or item:IsA("ModuleScript") or item:IsA("Sound") or item:IsA("Tool")
			or item:IsA("Animator") then
			item:Destroy()
		elseif item:IsA("BasePart") then
			item.Anchored=true
			item.CanCollide=false
			item.CanTouch=false
			item.CanQuery=false
			item.CastShadow=false
			if item.Name=="HumanoidRootPart" then item.Transparency=1 end
		elseif item:IsA("Motor6D") or item:IsA("Constraint") then
			item.Enabled=false
		end
	end
	local dimensions=sockets(model)
	-- Validate every required attachment before exposing a fourth choice.
	Pose.new(dimensions,joints)
	return dimensions
end
local function request(joints,retry)
	local job=outfit
	if job.template or job.loading or (job.retryAt and os.clock()<job.retryAt) then return end
	job.loading,job.retryJoints,job.retryAt=true,nil,nil
	task.defer(function()
		local model,desc
		local ok,result=pcall(function()
			desc=Players:GetHumanoidDescriptionFromUserIdAsync(job.id)
			model=Players:CreateHumanoidModelFromDescriptionAsync(desc,Enum.HumanoidRigType.R15)
			return prepare(model,joints)
		end)
		if desc then desc:Destroy() end
		if job.retired then
			if model then model:Destroy() end
		elseif ok then
			job.template,job.parts=model,result
		else
			if model then model:Destroy() end
			-- One retry while the player is still in the picker. Later
			-- attempts require opening a new lounge after the cooldown.
			job.retryAt=os.clock()+(if retry then 20 else 5)
			if not retry then job.retryJoints=joints end
			warn("CNOLM | Avatar unavailable, keeping the original cast",result)
		end
		job.loading=false
	end)
end
function Avatar.request(joints)
	request(joints,false)
end
function Avatar.ready()
	if outfit.retryJoints and os.clock()>=outfit.retryAt then request(outfit.retryJoints,true) end
	return outfit.template~=nil
end

-- WrapLayer needs a connected skeleton. Anchoring every limb puts
-- jackets and trousers back in their unbound mesh pose. Drive both
-- generations of R15 joints from the very same sampled skin as the
-- other guests, with no animator, contacts or live character physics.
local function skeleton(model)
	local root=model:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local list,names={},{}
	for _,j in model:GetDescendants() do
		if not (j:IsA("Motor6D") or j:IsA("AnimationConstraint")) then continue end
		local a,b=j.Part0,j.Part1
		if not a or not b or a.Parent~=model or b.Parent~=model or names[b.Name] then continue end
		names[b.Name]=true
		table.insert(list,{joint=j,parent=if a==root then "LowerTorso" else a.Name,child=b.Name})
	end
	if #list~=15 or not names.LowerTorso then return end
	for _,link in list do
		local joint=link.joint
		if joint:IsA("AnimationConstraint") then joint.IsKinematic=true end
		joint.Enabled=true
	end
	for _,part in model:GetDescendants() do
		if part:IsA("BasePart") then part.Anchored=part==root end
	end
	return {root=root,joints=list,layered=model:FindFirstChildWhichIsA("WrapLayer",true)~=nil}
end

-- Some packages only have sockets. Position their rigid parts directly.
local function accessory(part,model)
	local weld=part:FindFirstChild("AccessoryWeld")
	if weld and weld:IsA("Weld") then
		if weld.Part0==part and weld.Part1 and weld.Part1.Parent==model then
			return weld.Part1.Name,weld.C1*weld.C0:Inverse()
		elseif weld.Part1==part and weld.Part0 and weld.Part0.Parent==model then
			return weld.Part0.Name,weld.C0*weld.C1:Inverse()
		end
	end
	for _,a in part:GetChildren() do
		if not a:IsA("Attachment") then continue end
		for _,body in model:GetChildren() do
			if not body:IsA("BasePart") then continue end
			local b=body:FindFirstChild(a.Name,true)
			local cf=b and b:IsA("Attachment") and localFrame(b,body)
			if cf then return body.Name,cf*a.CFrame:Inverse() end
		end
	end
end
function Avatar:copy()
	local world=Instance.new("WorldModel")
	world.Name="Guest4"
	local model=self.template:Clone()
	local rig=skeleton(model)
	local scale=model:GetScale()*self.pose.scale
	if rig then
		model:ScaleTo(scale)
		model.Parent=world
		return {world=world,model=model,scale=scale,k=1,rig=rig}
	end
	local pieces={}
	for _,part in model:GetDescendants() do
		if not part:IsA("BasePart") then continue end
		local name,relative
		if part.Parent==model then
			name=if part.Name=="HumanoidRootPart" then "LowerTorso" else part.Name
		else
			name,relative=accessory(part,model)
		end
		if not name then
			part.Transparency=1
			continue
		end
		if relative then relative=relative.Rotation+relative.Position*self.pose.scale end
		table.insert(pieces,{part=part,name=name,relative=relative})
	end
	model:ScaleTo(scale)
	model.Parent=world
	return {world=world,model=model,scale=scale,k=1,pieces=pieces}
end
function Avatar.new(joints,parent)
	local self=setmetatable({pose=Pose.new(outfit.parts,joints),template=outfit.template},Avatar)
	self.body=self:copy()
	self.body.world.Parent=parent
	return self
end
-- Scale depth around the optical centre, using the same projection as
-- the other guests. Never replace the live body with a thumbnail.
function Avatar:place(copy,transform,k,origin)
	if copy.k~=k then
		-- Rebind the clothing cage at the new optical scale. Resizing
		-- an active layered model can leave one eye using the previous
		-- scale even when every attachment has the correct position.
		local rebind=copy.rig and copy.rig.layered
		if rebind then copy.model.Parent=nil end
		copy.model:ScaleTo(copy.scale*k)
		if rebind then copy.model.Parent=copy.world end
		copy.k=k
	end
	if copy.rig then
		local frames=self.pose.frames
		local root=frames.LowerTorso
		if not root then return end
		if transform then root=transform*root end
		if k~=1 then root=root.Rotation+origin:Lerp(root.Position,k) end
		copy.rig.root.CFrame=root
		for _,link in copy.rig.joints do
			local joint=link.joint
			local relative=frames[link.parent]:ToObjectSpace(frames[link.child])
			if k~=1 then relative=relative.Rotation+relative.Position*k end
			joint.Transform=joint.C0:Inverse()*relative*joint.C1
		end
		return
	end
	for _,p in copy.pieces do
		local cf=self.pose.frames[p.name]
		if not cf then continue end
		if p.relative then cf*=p.relative end
		if transform then cf=transform*cf end
		if k~=1 then cf=cf.Rotation+origin:Lerp(cf.Position,k) end
		p.part.CFrame=cf
	end
end
function Avatar:apply(poses,at)
	self.pose:sample(poses,at)
	if not self.projected then self:place(self.body,nil,1) end
end
function Avatar:portrait(eye,k)
	self.projected=true
	self:place(self.body,eye:Inverse(),k,Vector3.zero)
end
function Avatar:restore()
	if not self.projected then return end
	self.projected=false
	self:place(self.body,nil,1)
end
function Avatar:station(view,copy,transform,k)
	if not self.body.world.Parent or not self.pose.frames.LowerTorso then
		if copy then copy.world.Parent=nil end
		return copy
	end
	copy=copy or self:copy()
	self:place(copy,transform,k,Vector3.zero)
	copy.world.Parent=view
	return copy
end
return Avatar
