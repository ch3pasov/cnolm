-- The rotating black hole shares a material with the pickups, but its
-- screen ramp matches the sky, including in the untextured outer ring.
local Light=require(script.Parent.StandardCool)
local V,C=Vector3.new,Color3.new
local clamp=math.clamp
local Funnel={scale=.008}
function Funnel.bind(view,part,mesh)
	local tint=part.Name=="Scene_FunnelTint"
	local list={}
	local ids={}
	for _,v in mesh:GetVertices() do
		local id=mesh:GetVertexColors(v)[1]
		if not id then continue end
		local p=mesh:GetPosition(v)
		if tint then
			ids[p]=id
			mesh:SetColorAlpha(id,0)
		else
			ids[#ids+1]=id
			list[#list+1]={p,mesh:GetNormal(mesh:GetVertexNormals(v)[1])}
		end
	end
	if tint then
		view.tint,view.byPosition=mesh,ids
	else
		view.base,view.points,view.ids=mesh,list,ids
	end
end
local function resolve(view)
	view.tintIDs={}
	local ratio=Funnel.scale/.16
	for i,b in view.points do
		local id=view.byPosition[b[1]]
		if not id then return false end
		view.tintIDs[i]=id
	end
	for _,pair in view.points do pair[1]*=ratio end
	view.byPosition=nil
	view.previous,view.scale,view.ramp={},{},{}
	return true
end
function Funnel.draw(view,object,cam,sun)
	if not view or not view.base or not view.tint then return end
	if not view.previous and not resolve(view) then return end
	local frame=object.CFrame
	local eye=cam.CFrame
	local hfov=cam.FieldOfView
	if view.frame==frame and view.eye==eye and view.fov==hfov then return end
	view.frame,view.eye,view.fov=frame,eye,hfov
	local origin=frame:PointToObjectSpace(eye.Position)
	local light=frame:VectorToObjectSpace(sun)
	local up=frame:VectorToObjectSpace(eye.UpVector)*(.5/math.tan(math.rad(hfov)*.5))
	local axis=frame:VectorToObjectSpace(eye.LookVector)
	local vertical=frame:VectorToObjectSpace(Vector3.yAxis)
	local a,b=view.scale,view.ramp
	for i,pair in view.points do
		local delta=pair[1]-origin
		local normal=pair[2]
		local dir=if delta.Magnitude>.0001 then -delta.Unit else -axis
		local r,g,blue,weight=Light.funnel(normal:Dot(light),normal:Dot(dir),dir:Dot(light),normal:Dot(vertical))
		local t=clamp(.5-delta:Dot(up)/math.max(delta:Dot(axis),.001),0,1)
		a[i]=C(math.min(1,r),math.min(1,g),math.min(1,blue))
		b[i]=C(.1944727/.66*t,0,.43382353/.66*t)
		if weight~=view.previous[i] then
			view.tint:SetColorAlpha(view.tintIDs[i],weight)
			view.previous[i]=weight
		end
	end
	view.base:BatchSetValues(view.ids,a)
	view.tint:BatchSetValues(view.tintIDs,b)
end
return Funnel
