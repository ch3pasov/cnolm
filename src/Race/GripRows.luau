-- The hand is animated in eye space. Split its existing triangles where
-- a tape line repeats, before committing positions and colours together.
-- Each repeated fragment has the depth and width of its source scanline.
local api=if game then nil else require("@lune/roblox")
local V=(Vector3 or api.Vector3).new
local min,max=math.min,math.max
local Rows={}
Rows.__index=Rows

function Rows.new()
	return setmetatable({v={},t={},s={},u={},limits={}},Rows)
end

local function tri(out,a,b,c,r,g,h)
	local n=out.n
	local p,t=out.p,out.c
	p[n+1],p[n+2],p[n+3]=a,b,c
	t[n+1],t[n+2],t[n+3]=r,g,h
	out.n=n+3
end

-- A single odd corner is on one side of the ray plane, two on the
-- other. Rotate rather than reverse the input to keep its winding.
local function half(out,a,b,c,r,g,h,x,y,z)
	local s,t=x/(x-y),x/(x-z)
	local m,n=a:Lerp(b,s),a:Lerp(c,t)
	local q,l=r:Lerp(g,s),r:Lerp(h,t)
	if x>=0 then
		tri(out,a,m,n,r,q,l)
	else
		tri(out,m,b,c,q,g,h)
		tri(out,m,c,n,q,h,l)
	end
end
local function keep(out,a,b,c,r,g,h,x,y,z)
	if (x>=0)==(y>=0) then
		if (x>=0)==(z>=0) then
			if x>=0 then tri(out,a,b,c,r,g,h) end
		else half(out,c,a,b,h,r,g,z,x,y) end
	elseif (x>=0)==(z>=0) then half(out,b,c,a,g,h,r,y,z,x)
	else half(out,a,b,c,r,g,h,x,y,z) end
end
local function span(out,top,bottom,a,b,c,r,g,h,x,y,z)
	local s,t=x/(x-y),x/(x-z)
	local m,n=a:Lerp(b,s),a:Lerp(c,t)
	if m.Z>=0 or n.Z>=0 then return end
	local q,l=r:Lerp(g,s),r:Lerp(h,t)
	if m.X*n.Z<m.Z*n.X then m,n,q,l=n,m,l,q end
	out.left=min(out.left,-m.X/m.Z)
	local tl,bl=V(m.X,-top*m.Z,m.Z),V(m.X,-bottom*m.Z,m.Z)
	local tr,br=V(n.X,-top*n.Z,n.Z),V(n.X,-bottom*n.Z,n.Z)
	tri(out,tl,bl,br,q,q,l)
	tri(out,br,tr,tl,l,l,q)
end
local function section(out,top,bottom,source,a,b,c,r,g,h)
	if a.Z>=0 or b.Z>=0 or c.Z>=0 then return end
	local x,y,z=a.Y+a.Z*source,b.Y+b.Z*source,c.Y+c.Z*source
	if (x>=0)==(y>=0) then
		if (x>=0)~=(z>=0) then span(out,top,bottom,c,a,b,h,r,g,z,x,y) end
	elseif (x>=0)==(z>=0) then span(out,top,bottom,b,c,a,g,h,r,y,z,x)
	else span(out,top,bottom,a,b,c,r,g,h,x,y,z) end
end

local function cut(self,p,t,n,top,bottom,source,capacity)
	self.n=0
	self.left=math.huge
	local where=self.thumb
	if where==0 then self.limit=math.huge end
	for i=1,n,3 do
		local a,b,c=p[i],p[i+1],p[i+2]
		if self.first and i<=where and a:Dot(b:Cross(c))>=0 then
			if i+2==where then self.thumb,self.limit=self.n,self.left end
			continue
		end
		local x,y,z=a.Y+a.Z*top,b.Y+b.Z*top,c.Y+c.Z*top
		local j=self.n
		if min(x,y,z)>=0 then
			self.p[j+1],self.p[j+2],self.p[j+3]=a,b,c
			self.c[j+1],self.c[j+2],self.c[j+3]=t[i],t[i+1],t[i+2]
			self.n=j+3
		else
			local f,g,h=a.Y+a.Z*bottom,b.Y+b.Z*bottom,c.Y+c.Z*bottom
			if max(f,g,h)<=0 then
				self.p[j+1],self.p[j+2],self.p[j+3]=a,b,c
				self.c[j+1],self.c[j+2],self.c[j+3]=t[i],t[i+1],t[i+2]
				self.n=j+3
			else
				local r,d,k=t[i],t[i+1],t[i+2]
				keep(self,a,b,c,r,d,k,x,y,z)
				keep(self,a,b,c,r,d,k,-f,-g,-h)
				section(self,top,bottom,source,a,b,c,r,d,k)
			end
		end
		if i+2==where then self.thumb,self.limit=self.n,self.left end
		if self.n>capacity then
			for j=capacity+1,self.n do self.p[j],self.c[j]=nil,nil end
			return false
		end
	end
	return true
end

function Rows:apply(p,c,n,capacity,field,view,thumb)
	table.clear(self.limits)
	self.thumb=thumb or 0
	self.first=true
	if not field or field.held==0 then return p,c,n end
	local height=view.AbsoluteSize.Y
	if height<2 then return p,c,n end
	local start=view.AbsolutePosition.Y
	local middle=start+height*.5
	local pitch=2*math.tan(math.rad(view.CurrentCamera.FieldOfView*.5))/height
	local top,bottom=math.round(start),math.round(start+height)
	local src,colors,count=p,c,n
	for i=1,field.held do
		local row=field.holds[i]
		local a,b=max(top,row.first),min(bottom,row.stop)
		if b-a<2 or row.source<top or row.source>=bottom then continue end
		self.p,self.c=self.v,self.t
		local good=cut(self,src,colors,count,(middle-a)*pitch,(middle-b)*pitch,(middle-row.source)*pitch,capacity)
		-- A denser character can exhaust the fixed pool. Display the
		-- intact gesture in this case, without losing any finger faces.
		if not good then
			for j=1,field.held do self.limits[j]=0 end
			return p,c,n
		end
		-- A second viewport draws the bezel. It must end before the
		-- thumb, whose pixels already come from this very mesh.
		if self.limit<math.huge then self.limits[i]=math.floor(view.AbsoluteSize.X*.5+self.limit/pitch)-1 end
		self.first=false
		src,colors,count=self.p,self.c,self.n
		self.v,self.t,self.s,self.u=self.s,self.u,self.v,self.t
	end
	return src,colors,count
end
return Rows
