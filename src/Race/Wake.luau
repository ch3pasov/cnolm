-- resources 2713-2718. Each socket retains its own history. Sample in
-- simulation time, before any camera is drawn (including in split screen).
local R=if game then nil else require("@lune/roblox")
local V=(Vector3 or R.Vector3).new
local C=(CFrame or R.CFrame).new
local max,min=math.max,math.min
local Wake={}
local span,step,near=2.5,.1,.2
local attach=V(0,.0164,.955)
local function append(line,t,point)
	while #line>0 and t-line[#line].t>span+.000001 do table.remove(line) end
	if not line[1] or (point-line[1].p).Magnitude>=step then
		table.insert(line,1,{p=point,t=t})
		line[0]=nil
	else
		-- The free tip follows the socket between successive insertions.
		line[0]={p=point,t=t}
	end
end
function Wake.tick(p,t)
	if p.mode~="ride" then p.wake=nil return end
	local cf=if p.body then C(p.pos)*p.body.rotation elseif p.flight then p.flight.cf else nil
	if not cf then return end
	local path=p.wake
	if not path or path.spawn~=p.respawns or t<path.t or (p.pos-path.position).Magnitude>9 then
		path={spawn=p.respawns,born=t,{},{}}
		p.wake=path
	elseif path.t==t then return end
	path.position,path.t=p.pos,t
	local at,offset=cf*attach,cf.RightVector*.122
	append(path[1],t,at-offset)
	append(path[2],t,at+offset)
end

-- Project tangent before normalising. Cross(tangent,eye) in 3D alone
-- shortens the projected width on turns. Use the older neighbour at a
-- joint, then share the two edge vertices between adjacent triangles.
local function axis(a,b,fallback)
	local x=a.Y*b.Z-b.Y*a.Z
	local y=b.X*a.Z-a.X*b.Z
	local len=x*x+y*y
	if len<1e-14 then return fallback end
	return V(x,y,0)/math.sqrt(len)
end
local function emitSegment(a,b,u,v,cut,emit)
	local za,zb=-a.Z,-b.Z
	if za<near then
		if zb<=near then return end
		local t=(near-za)/(zb-za)
		a,u,za=a:Lerp(b,t),u:Lerp(v,t),near
	elseif zb<near then
		local t=(near-zb)/(za-zb)
		b,v,zb=b:Lerp(a,t),v:Lerp(u,t),near
	end
	-- Project clipped edges out to the Roblox near plane along their
	-- original rays. This also keeps the diagonal of the quad continuous.
	if za<cut then local scale=cut/za a,u=a*scale,u*scale end
	if zb<cut then local scale=cut/zb b,v=b*scale,v*scale end
	emit(a+u,b+v,b-v,a-u)
end
function Wake.emit(path,cam,cut,emit,display)
	local slope=.0375/max(.0001,min(span,path.t-path.born))
	-- The fixed history already includes this tick's endpoint. Align just
	-- that endpoint with the visible coffin, without changing the history
	-- used for the following tick or the other player's camera.
	local nose,offset
	if display then nose,offset=display*attach,display.RightVector*.122 end
	for j=1,2 do
		local line=path[j]
		local head=if line[0] then 0 else 1
		if #line<=head then continue end
		local point=if nose then (if j==1 then nose-offset else nose+offset) else line[head].p
		if display and (point-line[head+1].p).Magnitude<.0001 then
			head+=1
			if #line<=head then continue end
		end
		local a=cam:PointToObjectSpace(point)
		local b=cam:PointToObjectSpace(line[head+1].p)
		local dir=axis(a,b,V(1,0,0))
		local u=dir*.05
		for i=head+1,#line do
			local c=if i<#line then cam:PointToObjectSpace(line[i+1].p) else b
			if i<#line then dir=axis(b,c,dir) end
			local v=dir*(.05-(path.t-line[i].t)*slope)
			if a.Z<=-near or b.Z<=-near then emitSegment(a,b,u,v,cut,emit) end
			a,b,u=b,c,v
		end
	end
end
return Wake
