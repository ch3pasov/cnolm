-- Project both polygons along the chosen reference normal. Emit corners
-- of the reference polygon first, incident corners second, then pairs of
-- crossing edges. These are different lever arms, especially when the
-- track's vertices pass through the underside of the player at a fold.
local lib=if game then nil else require("@lune/roblox")
local V=(Vector3 or lib.Vector3).new
local dot,cross=V().Dot,V().Cross
local min,max,abs,floor=math.min,math.max,math.abs,math.floor
local Hull=if game then require(script.Parent.Hull) else require("./Hull")
local Facet={}
local nose={{3,4,2,1},{3,5,6,4},{7,8,6,5},{7,9,10,8},{10,9,11,12},{2,12,11,1}}
Facet.sides=nose
local bottom={11,9,7,5,3,1}
local lid={2,4,6,8,10,12}

local function contains(poly,n,v,sign)
	local p=poly[#poly]
	for _,q in poly do
		if dot(v-p,cross(q-p,n))*sign<0 then return false end
		p=q
	end
	return true
end

local function reduce(hits,offset,num)
	local count=#hits-offset
	if count<5 then return end
	if count==num then
		local deepest=1
		for i=2,count do
			if hits[offset+i].gap<hits[offset+deepest].gap then deepest=i end
		end
		local extra=true
		for i=0,3 do
			local j=1+floor(i*num/4)
			if j==deepest then extra=false end
			hits[offset+1+i]=hits[offset+j]
		end
		if extra then hits[offset+5]=hits[offset+deepest] end
		for j=offset+count,offset+(if extra then 6 else 5),-1 do hits[j]=nil end
	end
end

function Facet.project(g,p,cf,points,hits,separation,axis,best)
	local late=best~=axis
	local low,side=abs(best.Y),0
	for i,v in Hull.normals do
		local s=-dot(best,v)
		if s>low then low,side=s,i end
	end
	local face=if side~=0 then nose[side] elseif best.Y>=0 then bottom else lid
	local hullNormal=if side~=0 then cf:VectorToWorldSpace(Hull.normals[side])
		elseif best.Y>0 then -cf.UpVector else cf.UpVector
	local direction=if late then cf:VectorToWorldSpace(best) else g.n
	local body=table.create(#face)
	for i,j in face do body[i]=points[j] end
	Facet.polygon(g,p,hits,separation,direction,body,hullNormal,late)
end

-- The caller owns the scratch polygon. Room meshes have the opposite
-- winding to the road. Both use the same projected contacts.
function Facet.polygon(g,p,hits,separation,direction,body,hullNormal,late,room)
	local flip=abs(dot(direction,hullNormal))>abs(dot(direction,g.n))
	local distance=.01+max(0,separation)
	local shift=direction*distance
	local tri=if room then {g.c-p,g.b-p,g.a-p} else {g.a-p,g.b-p,g.c-p}
	for i,a in body do body[i]=a-shift end
	local ref,other,n,m=tri,body,g.n,hullNormal
	if flip then ref,other,n,m=body,tri,hullNormal,g.n end
	local outward=if flip then -n else n
	local cos=-dot(n,m)
	local priority=(g.priority or 0)+(if late then 100000 else 0)
	local start=#hits
	local function append(arm,depth)
		hits[#hits+1]={point=arm,n=outward,gap=depth+distance,cap=g.cap,face=g,
			late=late,priority=priority,rank=#hits+1-start}
	end
	local A,B=table.create(#ref),table.create(#other)
	if cos>=1e-7 then
		local sign=if dot(other[3]-other[1],cross(other[2]-other[1],n))>=0 then 1 else -1
		local inside=0
		for i,a in ref do
			if contains(other,n,a,sign) then
				inside+=1
				A[i]=true
				local height=dot(a-other[1],m)
				if height<0 then append(if flip then a+shift else a,height/cos) end
			end
		end
		reduce(hits,start,inside)
		if inside==#ref then return end
	end
	local sign=if dot(ref[3]-ref[1],cross(ref[2]-ref[1],n))>=0 then 1 else -1
	local offset=#hits
	local inside=0
	for i,a in other do
		if contains(ref,n,a,sign) then
			inside+=1
			B[i]=true
			local height=dot(a-ref[1],n)
			if height<0 then append(if flip then a else a+shift,height) end
		end
	end
	reduce(hits,offset,inside)
	if inside==#other then return end
	for j,a in other do
		local nextJ=j%#other+1
		if B[j] and B[nextJ] then continue end
		local b=other[nextJ]
		local edge=b-a
		local boundary=cross(edge,n)
		local length=dot(boundary,boundary)
		if length<=1e-18 then continue end
		local k=cross(n,boundary)
		for i,u in ref do
			local nextI=i%#ref+1
			if A[i] and A[nextI] then continue end
			local v=ref[nextI]
			local f=dot(u-a,boundary)
			local h=dot(v-a,boundary)
			if f*h>0 or f==h then continue end
			local t=dot((u-a)+(v-u)*(f/(f-h)),k)/length
			if t>0 and t<1 then
				local z=a+edge*t
				local height=dot(z-ref[1],n)
				if height<=0 then append(if flip then z else z+shift,height) end
			end
		end
	end
end
return Facet
