-- One palette and one presentation time for the entire Baroness.
-- The former hybrid rig moved the seam vertices on the mesh upload
-- clock, the bulk of the torso on the Bone clock and the aperture on
-- the part clock. A single world-space pass avoids the moving seam.
local Window=if game then require(script.Parent.ChestWindow) else require("./ChestWindow")
local DancerView={}
local vec=if game then Vector3.new else vector.create

-- Build the palette only for joints used by this surface. Native
-- three-component vectors keep the per-frame pass free of CFrame
-- allocations and per-vertex calls across the engine boundary.
local function prepareJoint(b,palette)
	local k=b.k
	if not palette[k] then palette[k]={} end
	b.columns=palette[k]
	local p=b.p
	b.bind=vec(p.X,p.Y,p.Z)
end

-- FigureLight has already decoded the original bind transforms and
-- per-vertex weights, including joints with different scales. Associate
-- them by face corner, since fixed mesh IDs can be reordered.
function DancerView.prepare(part,surface)
	local mesh=surface.mesh
	local byColor={}
	for _,batch in surface.batches do
		for i,id in batch.ids do byColor[id]=batch.vertices[i] end
	end
	local ids,points,seen,palette={},{},{},{}
	for _,face in mesh:GetFaces() do
		local vertices=mesh:GetFaceVertices(face)
		for i,color in mesh:GetFaceColors(face) do
			local id=vertices[i]
			if not seen[id] then
				seen[id]=true
				ids[#ids+1]=id
				local v=assert(byColor[color],"Missing figure joint weights")
				if v.links then
					for _,b in v.links do prepareJoint(b,palette) end
				else prepareJoint(v.bone,palette) end
				points[#points+1]=v
			end
		end
	end
	assert(#ids>0 and #ids==#mesh:GetVertices(),"Incomplete Baroness surface")
	local center=part.Position
	return {mesh=mesh,center=vec(center.X,center.Y,center.Z),points=points,ids=ids,xyz=table.create(#ids),palette=palette}
end

function DancerView.blend(streams,dancer)
	local stamp=dancer.stamp or dancer.tick
	local pose=dancer.pose
	for _,s in streams do
		if s.last==dancer and s.stamp==stamp then continue end
		local xyz,center=s.xyz,s.center
		for k,cols in s.palette do
			local x,y,z,xx,xy,xz,yx,yy,yz,zx,zy,zz=pose[k]:GetComponents()
			cols.p=vec(x,y,z)-center
			cols.x,cols.y,cols.z=vec(xx,yx,zx),vec(xy,yy,zy),vec(xz,yz,zz)
		end
		for i,v in s.points do
			local b=v.bone
			local c,q=b.columns,b.bind
			local p=c.p+c.x*q.X+c.y*q.Y+c.z*q.Z
			local links=v.links
			if links then
				p*=b.w
				for j=2,#links do
					local w=links[j]
					local t,l=w.columns,w.bind
					p+=(t.p+t.x*l.X+t.y*l.Y+t.z*l.Z)*w.w
				end
			end
			xyz[i]=p
		end
		s.mesh:BatchSetValues(s.ids,xyz)
		s.stamp,s.last=stamp,dancer
	end
end
function DancerView.place(model,road)
	local view={rings={},model=model}
	for _,part in model:GetChildren() do
		if part.Name=="Scene_Gold" then
			view.gold=part
		elseif part.Name=="Scene_ChestPokeTru" then
			view.aperture=part
			view.window=Window.new(road.chunks[3])
		else
			continue
		end
		table.insert(view.rings,{part=part,rest=part.CFrame})
	end
	return view
end
function DancerView.draw(view,dancer,inside,world)
	-- The gold pipe stays visible on the far side of the chest.
	if view.gold and view.inside~=inside then
		view.gold.Parent=if inside then world else view.model
	end
	view.inside=inside
	for _,r in view.rings do r.part.CFrame=dancer.chest*r.rest end
end
return DancerView
