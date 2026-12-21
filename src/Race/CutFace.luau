-- Close both sides of a split on a hollow surface. The oriented edges
-- run around the outside in one direction and the inside in the other.
-- A cut across the neck must leave the hole in the middle of the pot.
local Math=if game then require(script.Parent.CutMath) else require("./CutMath")
local side,cross=Math.side,Math.cross
local function stitch(edges,n)
	local loops={}
	local start=1
	for i,edge in edges do
		local nextId=start
		local dist=(edge[2]-edges[start][1]).Magnitude
		for j=i+1,#edges do
			local d=(edge[2]-edges[j][1]).Magnitude
			if d<dist then nextId,dist=j,d end
			if d==0 then break end
		end
		if nextId==start and i>start or i==#edges then
			if i>=start+2 then
				local path={}
				for k=start,i do
					local p=edges[k][1]
					path[#path+1]={p=p,top={p=p,n=-n,u=0,v=0},base={p=p,n=n,u=0,v=0}}
				end
				loops[#loops+1]=path
			end
			start=i+1
		elseif nextId~=start and i<#edges then
			edges[i+1],edges[nextId]=edges[nextId],edges[i+1]
		end
	end
	return loops
end

local function inside(a,b,c,p,n)
	local u,v,w=a.p-p.p,b.p-p.p,c.p-p.p
	return side(cross(u,v),n)>=0 and side(cross(v,w),n)>=0 and side(cross(w,u),n)>=0
end
local function update(path,i,n)
	local size=#path
	local id=(i-1)%size+1
	local a,b,c=path[(id-2)%size+1].p,path[id].p,path[id%size+1].p
	path[id].reflex=side(c-b,cross(b-a,n))>0
end
local function concave(path,n)
	for i=1,#path do update(path,i,n) end
end
local function vertex(p)
	-- A bridge has two distinct corners that share the same attributes.
	return {p=p.p,top=p.top,base=p.base}
end
local function candidate(path,a,b,c,n,loops,threshold)
	local valid=cross(b.p-a.p,c.p-a.p).Magnitude>=threshold
	if valid then
		for _,p in path do
			if p.reflex and p.top~=a.top and p.top~=b.top and p.top~=c.top and inside(a,b,c,p,n) then return false end
		end
	end
	local best,which,point=math.huge
	if valid then
		local test=cross(n,b.p-a.p)
		for id,other in loops do
			if other==path or #other<3 then continue end
			for j,p in other do
				if p.reflex and inside(a,b,c,p,n) then
					local d=side(p.p-a.p,test)
					if d<best then best,which,point=d,id,j end
				end
			end
		end
	end
	return true,which,point
end

local function bridge(path,at,other,j)
	local result={}
	for i=1,at-1 do result[#result+1]=path[i] end
	result[#result+1]=vertex(path[at])
	for step=0,#other-1 do result[#result+1]=other[(j-1+step)%#other+1] end
	result[#result+1]=vertex(other[j])
	for i=at,#path do result[#result+1]=path[i] end
	table.clear(path)
	table.move(result,1,#result,1,path)
end
local function emit(a,b,c,upper,lower)
	upper[#upper+1]={a.top,c.top,b.top}
	lower[#lower+1]={a.base,b.base,c.base}
end
local function seal(edges,n,upper,lower,scale)
	local threshold=1e-5*scale*scale
	local loops=stitch(edges,n)
	for _,loop in loops do concave(loop,n) end
	for _,path in loops do
		local step,blocked=1,0
		while #path>=3 do
			if step>#path then step,blocked=1,0 end
			local j=step%#path+1
			local a,b,c=path[step],path[j],path[j%#path+1]
			local ok,which,point=false
			if not b.reflex then ok,which,point=candidate(path,a,b,c,n,loops,threshold) end
			if not ok then
				blocked+=1
				step+=1
				if blocked>=#path then break end
			elseif which then
				bridge(path,step,loops[which],point)
				table.clear(loops[which])
				concave(path,n)
				blocked=0
			else
				emit(a,b,c,upper,lower)
				-- Replace the outgoing edge, then erase the first edge.
				-- At the seam this rotates the loop differently from erasing
				-- the middle vertex. The next cut sees those diagonals.
				path[j]=path[step]
				table.remove(path,step)
				local k=if j==1 then 1 else step
				update(path,k,n)
				update(path,k+1,n)
				blocked=0
			end
		end
	end
	-- A nearly collinear loop can remain after roundoff.
	for _,path in loops do
		for j=3,#path do emit(path[2],path[j],path[j%#path+1],upper,lower) end
	end
end
return seal
