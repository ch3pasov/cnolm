-- Two planes through the contact per shell. The exported Unity pieces
-- have open cut edges: interpolate the UVs and normals on both sides of
-- the split and keep the source winding, including the quad diagonal.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local data=if game then require(script.Parent.ShellData) else require("./ShellData")
local fill=if game then require(script.Parent.CutFace) else require("./CutFace")
local Math=if game then require(script.Parent.CutMath) else require("./CutMath")
local Rng=if game then require(script.Parent.PlayerRandom) else require("./PlayerRandom")
local Fracture={}
local dot,cross=V().Dot,V().Cross
local min,max=math.min,math.max
local sources={}
local function geometry()
	if sources[1] then return sources end
	for id,d in data do
		local vertices=table.create(#d.vertices)
		for i,q in d.vertices do
			vertices[i]={p=V(q[1],q[2],q[3]),u=q[4],v=q[5],n=V(q[6],q[7],q[8])}
		end
		local tris=table.create(#d.faces)
		for i,f in d.faces do
			tris[i]={vertices[f[1]],vertices[f[2]],vertices[f[3]]}
		end
		sources[id]={name=d.name,offset=V(unpack(d.offset)),faces=tris}
	end
	return sources
end

local function mix(a,b,t,ceramic)
	local n=a.n+(b.n-a.n)*t
	return {p=if ceramic then Math.blend(a.p,b.p,t) else a.p+(b.p-a.p)*t,u=a.u+(b.u-a.u)*t,v=a.v+(b.v-a.v)*t,
		n=if dot(n,n)>1e-10 then n.Unit else a.n}
end

local function split(faces,n,offset,nextSet,close,epsilon,point)
	local edges=if close then {} else nil
	local upper,lower={},{}
	local lo,hi=math.huge,-math.huge
	for _,tri in faces do
		local a,b,c=tri[1],tri[2],tri[3]
		local x,y,z
		if point then
			x,y,z=Math.side(a.p-point,n),Math.side(b.p-point,n),Math.side(c.p-point,n)
		else x,y,z=dot(a.p,n)-offset,dot(b.p,n)-offset,dot(c.p,n)-offset end
		lo=min(lo,x,y,z)
		hi=max(hi,x,y,z)
		local sa,sb,sc=x>=0,y>=0,z>=0
		if sa==sb and sb==sc then
			local dest=if sa then upper else lower
			dest[#dest+1]=tri
		else
			-- Cyclic order starting at the isolated corner.
			if sa==sb then
				a,b,c=c,a,b
				x,y,z=z,x,y
			elseif sc==sa then
				a,b,c=b,c,a
				x,y,z=y,z,x
			end
			local small,large=upper,lower
			if x<0 then small,large=lower,upper end
			local e,f
			if point then
				-- Source FastHull computes the distance from the single corner
				-- before projection. This also fixes the diagonal on flat caps.
				e=mix(a,b,math.clamp(-x/Math.side(b.p-a.p,n),0,1),true)
				f=mix(a,c,math.clamp(-x/Math.side(c.p-a.p,n),0,1),true)
			else e,f=mix(a,b,x/(x-y)),mix(a,c,x/(x-z)) end
			if edges and (e.p-f.p).Magnitude>1e-3*epsilon then
				edges[#edges+1]=if x<0 then {e.p,f.p} else {f.p,e.p}
			end
			small[#small+1]={a,e,f}
			large[#large+1]={e,b,c}
			large[#large+1]={f,e,c}
		end
	end
	local span=hi-lo
	if span<(epsilon or .01) then return end
	if edges and #edges>2 then
		-- Keep FastHull's cw -> ccw traversal after reflecting Z.
		-- Negating the plane preserves the order of candidate ears.
		fill(edges,-n,lower,upper,epsilon/.01)
	end
	if #upper>0 and hi>=span*.05 then nextSet[#nextSet+1]=upper end
	if #lower>0 and -lo>=span*.05 then nextSet[#nextSet+1]=lower end
end

-- Use a local random stream. Varying the number of fragments must never
-- change the course, pickups, steering or a second player's random state.
function Fracture.planes(seed,cf)
	local rng=Rng.new(seed)
	local planes={}
	for i=1,4 do
		local n=rng:sphere()
		planes[i]=if cf then cf:VectorToObjectSpace(n).Unit else n
	end
	return planes
end

local function shape(shell,faces,index)
	local low,high=faces[1][1].p,faces[1][1].p
	local vertices,indices,seen,points,unique={},{},{},{},{}
	for _,tri in faces do
		for _,v in tri do
			local id=seen[v]
			if not id then
				local p=v.p
				id=#vertices+1
				vertices[id]=v
				seen[v]=id
				if not unique[p] then
					unique[p]=true
					points[#points+1]=p
					low=low:Min(p)
					high=high:Max(p)
				end
			end
			indices[#indices+1]=id
		end
	end
	local pivot=(low+high)*.5
	return {name=shell.name..index,lid=shell.name=="Lid",offset=shell.offset,pivot=pivot,
		size=high-low,vertices=vertices,indices=indices,points=points}
end

-- Vase pieces can split a second time. Keep faces in the same rest
-- coordinates for both generations and close each plane before the next.
function Fracture.ceramic(faces,point,planes,scale,localPoints)
	local groups={faces}
	for i,n in planes do
		local a=if localPoints then localPoints[i] else point
		local offset=dot(n,a)
		local parts={}
		for _,group in groups do split(group,n,offset,parts,true,.01*scale,a) end
		groups=parts
	end
	local result={}
	for i,group in groups do
		local d=shape({name="Vase",offset=V()},group,i)
		d.faces=group
		result[i]=d
	end
	return result
end

function Fracture.cut(point,planes)
	local out={}
	for j,shell in geometry() do
		local sets={shell.faces}
		for k=j*2-1,j*2 do
			local n=planes[k]
			local offset=dot(n,point)
			local fragments={}
			for _,faces in sets do split(faces,n,offset,fragments) end
			sets=fragments
		end
		for k,tris in sets do out[#out+1]=shape(shell,tris,k) end
	end
	return out
end
return Fracture
