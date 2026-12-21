-- Bounded road for clients without EditableMesh, and for the editor
-- preview. These Parts are scenery. Contact keeps the original triangles.
local lib=if game then nil else require("@lune/roblox")
local Instance=Instance or lib.Instance
local Enum=Enum or lib.Enum
local V=(Vector3 or lib.Vector3).new
local C=CFrame or lib.CFrame
local rgb=(Color3 or lib.Color3).fromRGB
local block,wedge=Enum.PartType.Block,Enum.PartType.Wedge
local PartRoad={}
PartRoad.__index=PartRoad
local bands={Red=rgb(193,119,101),Blue=rgb(86,213,226),Green=rgb(102,205,129),Yellow=rgb(240,192,95),
	TrackMatGoth=rgb(119,88,161),TrackMatTricky=rgb(255,77,165),TrackMatSlime=rgb(59,185,143)}
local light,dark=rgb(255,248,233),rgb(67,54,113)

-- Merge nearly straight runs in a cross section. Traverse the authored
-- edges in increasing x order. A break between loops stays an open gap.
local function simplify(chunk)
	local runs,points={},{}
	local function cut(a,b)
		if a>=b then return end
		local l,r=points[a],points[b]
		local p,q=chunk.shell[l],chunk.shell[r]
		local split,limit=nil,.155
		local dx,dy=q[1]-p[1],q[2]-p[2]
		local length=math.sqrt(dx*dx+dy*dy)
		for i=a+1,b-1 do
			local v=chunk.shell[points[i]]
			local delta=math.abs((v[2]-p[2])*dx-(v[1]-p[1])*dy)/length
			if delta>limit then split,limit=i,delta end
		end
		if split then cut(a,split) cut(split,b)
		else runs[#runs+1]={l,r} end
	end
	local nextId,previous={},{}
	for _,e in chunk.floors do
		nextId[e[1]]=e[2]
		previous[e[2]]=true
	end
	for _,e in chunk.floors do
		if previous[e[1]] then continue end
		-- Sorting vertices by X alone would join the top of a pipe to
		-- its floor. Walk each monotonically increasing loop separately.
		local k=e[1]
		while k do
			points[#points+1]=k
			k=nextId[k]
		end
		cut(1,#points)
		table.clear(points)
	end
	return runs
end
local function at(road,c,strip)
	local t=math.clamp(strip.tf,0,1)*c.n
	local j=math.min(c.n-1,math.floor(t))
	local l,r=road.nodes[c.start+j].s,road.nodes[c.start+j+1].s
	return l+(r-l)*(t-j)
end
function PartRoad.layout(road)
	local cells={}
	for i,c in road.chunks do
		if not c.visible or not c.shell then continue end
		local edges=simplify(c)
		local tag=(c.material or ""):match("TrackMatTile_(%w+)") or c.material
		local tint=bands[tag] or bands.Red
		local other=if tag=="TrackMatTricky" or tag=="TrackMatGoth" or tag=="TrackMatSlime" then dark else light
		for j=1,#c.strips-1 do
			local a,b=c.strips[j],c.strips[j+1]
			cells[#cells+1]={chunk=i,s=at(road,c,a),stop=at(road,c,b),left=a.vertices,right=b.vertices,
				edges=edges,color=if j%2==0 then tint else other}
		end
	end
	return cells
end
function PartRoad.new(layout)
	return setmetatable({cells=layout,active={},free={},capacity=0},PartRoad)
end
local function put(self,kind,cf,size)
	local free=self.free
	local p=free[#free]
	if p then
		free[#free]=nil
	else
		self.capacity+=1
		p=Instance.new("Part")
		p.Anchored=true
		p.CanCollide,p.CanQuery,p.CanTouch,p.CastShadow=false,false,false,false
		p.Material=Enum.Material.SmoothPlastic
	end
	p.Shape,p.Color,p.Size,p.CFrame=kind,self.band.color,size,cf
	self.used[#self.used+1]=p
	p.Parent=self.parent
end
local function triangle(self,a,b,c)
	local ab,ac,bc=b-a,c-a,c-b
	local x,y,z=ab:Dot(ab),ac:Dot(ac),bc:Dot(bc)
	if x>math.max(y,z) then c,a=a,c elseif y>z then a,b=b,a end
	ab,ac,bc=b-a,c-a,c-b
	local n=ac:Cross(ab)
	if n:Dot(n)<1e-10 then return end
	local side,back=n.Unit,bc.Unit
	local up=back:Cross(side)
	local h=math.abs(ab:Dot(up))+.018
	put(self,wedge,C.fromMatrix((a+b)*.5,side,up,back),V(.048,h,math.abs(ab:Dot(back))+.018))
	put(self,wedge,C.fromMatrix((a+c)*.5,-side,up,-back),V(.048,h,math.abs(ac:Dot(back))+.018))
end
local function distant(self,a,b,c,d)
	-- Beyond the next jump only the silhouette needs to be exact. Fit a
	-- single strip over the four corners, at the same stripe frequency.
	local x,y=(b-a)+(d-c),(c-a)+(d-b)
	local normal=y:Cross(x)
	if normal:Dot(normal)<1e-9 then return end
	local right,up=x.Unit,normal.Unit
	local back=right:Cross(up)
	local origin=(a+b+c+d)*.25
	local function span(axis)
		return 2*math.max(math.abs((a-origin):Dot(axis)),math.abs((b-origin):Dot(axis)),
			math.abs((c-origin):Dot(axis)),math.abs((d-origin):Dot(axis)))+.042
	end
	local h=math.min(.58,span(up))
	local basis=C.fromMatrix(origin-up*(h*.41),right,up,back)
	put(self,block,basis,V(span(right),h,span(back)))
end
local function quad(self,a,b,c,d)
	-- Flat rectangular asphalt takes one part. For a turn or a bank,
	-- use two triangle pairs and retain the diagonal of the source.
	local x,y=b-a,c-a
	local error=d-b-y
	if error:Dot(error)<.0025 and x.Magnitude>.003 and y.Magnitude>.003 then
		local side=x.Unit
		local shear=math.abs(y:Dot(side))
		if shear<.04 and shear<y.Magnitude*.25 then
			local up=y:Cross(side).Unit
			local basis=C.fromMatrix((a+b+c+d)*.25,side,up,side:Cross(up))
			local seam=.02+error.Magnitude
			put(self,block,basis,V(x.Magnitude+shear+seam,.048,y.Magnitude+seam))
			return
		end
	end
	triangle(self,a,c,b)
	triangle(self,c,d,b)
end
function PartRoad:draw(parent,s,behind,ahead,editor)
	if self.last and math.abs(s-self.last)<2 and self.parent==parent then return end
	self.parent,self.last=parent,s
	local begin,finish=s-(behind or 31),s+(ahead or 180)
	local near=if editor then finish else s+32
	for c,parts in self.active do
		if c.stop>=begin and c.s<=finish and (c.s>near)==parts.far then continue end
		self.active[c]=nil
		for i=1,#parts do local p=parts[i] p.Parent=nil self.free[#self.free+1]=p end
	end
	for _,c in self.cells do
		if self.active[c] or c.stop<begin or c.s>finish then continue end
		self.used,self.band={far=c.s>near},c
		self.active[c]=self.used
		local draw=if self.used.far then distant else quad
		local x,y=c.left,c.right
		for _,e in c.edges do
			draw(self,x[e[1]],x[e[2]],y[e[1]],y[e[2]])
		end
	end
end
function PartRoad:destroy()
	for _,parts in self.active do for i=1,#parts do parts[i]:Destroy() end end
	for _,p in self.free do p:Destroy() end
	table.clear(self.active)
	table.clear(self.free)
end
return PartRoad
