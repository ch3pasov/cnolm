-- Sampled MenuArm gesture opacity and ScrollUVs rates. Use the display
-- clock so both the material and the finger move between physics ticks.
local Motion={}
-- Scale about the camera, never about the model origin. All layers
-- project to the same pixels even though the portrait is between them.
function Motion.scale(cf,k)
	return cf.Rotation+cf.Position*k
end
-- All vertices in the exported case have weight one on the phone.
-- A skinned MeshPart can present the previous camera's transform even
-- with a constant joint. Keep the case on the same rigid path as the
-- glass. Retain the ordinary skin path for hands with multiple joints.
function Motion.caseJoint(desc)
	if desc.tag=="device" and desc.bones and #desc.bones==1 then return desc.bones[1]+1 end
end
function Motion.attach(hand,anchor,poses,eye)
	local back=anchor:Inverse()
	for _,piece in hand.segments do
		local k=piece.scale
		if piece.rigid then
			piece.part.CFrame=eye*Motion.scale(poses[piece.rigid]*piece.offset,k)
			continue
		end
		piece.part.CFrame=eye*Motion.scale(anchor,k)
		for i,bone in piece.joints do
			local relative=if poses[i]==anchor then piece.offset else back*poses[i]*piece.offset
			if piece.previous[i]~=relative then
				bone.Transform=Motion.scale(relative,k)
				piece.previous[i]=relative
			end
		end
	end
end
local function opacity(curve,seconds)
	local at=math.clamp(seconds*60+1,1,#curve)
	local i=math.floor(at)
	local a=curve[i]
	return a+((curve[i+1] or a)-a)*(at-i)
end
function Motion.pose(info,p,clock,t)
	local step=1/60-1e-7
	local selecting=p.mode=="select" and (not p.chosen or clock>=step)
	-- PlayerCamera confirms after MenuArm.Update. The first increment
	-- of m_selectTime is on the next tick, and its test is strictly > .2.
	local heart=if selecting then opacity(info.heart,math.max(0,clock-(if p.chosen then 1/60 else 0))) else 0
	local since=p.lastId and p.switch
	if p.first and since and t-since<step then since=p.interrupted end
	if since then
		local seconds=math.max(0,t-since)
		local mix=opacity(info.cross,seconds)
		-- The resting value is below one step on the 8-bit alpha channel.
		local cross=if mix>.003 then mix else 0
		if not selecting then return "Swipe",seconds,cross,0 end
		-- The red marker has its own clock, independent of Select.
		return "Select",clock,cross,heart,if cross>0 then seconds else nil
	end
	if selecting then return "Select",clock,0,heart end
	return "Raise",math.max(0,t-p.joined),0,0
end
-- Selection switches the arm animation but does not reset m_hateTime.
-- Take only the marker's glass-local translation/rotation from Swipe.
function Motion.marker(clip,at,info,glass)
	local i,k=clip:pair(at,false)
	local a,b=clip:frame(i),clip:frame(i+1)
	local left=a[info.glass]:ToObjectSpace(a[info.No])
	local right=b[info.glass]:ToObjectSpace(b[info.No])
	return glass*left:Lerp(right,k)
end
function Motion.offset(info,time)
	local t=time+info.lead
	local rate=info.speed
	-- V points down in the packed mesh. Bound both offsets to one tile.
	return (t*rate[1])%1,-((t*rate[2])%1)
end
-- PlayerCamera brings the near plane forward when it attaches MenuArm.
-- The viewport has a fixed near plane. Use more of the available depth
-- for a face as the eye crosses its seat, without changing projection.
function Motion.portrait(depth,base)
	-- The head sweeps about 0.64 units ahead of the root in the
	-- seated animation. Keep one stable size outside the near plane.
	if depth<1 then
		-- The near subject is seen from above. Its head passes in
		-- front of the root, leaving only the torso behind it.
		local near=.11/math.max(.07,depth-.64)
		return math.min(1.16/math.max(.74,depth+.15),math.max(base,near))
	end
	-- Resizing a skinned mesh continuously can leave its previous
	-- pose on screen for a frame. Reserve a depth range per size.
	local far=1.16/(depth+.53)
	local k=base
	while k>far do k*=.8 end
	return k
end
return Motion
