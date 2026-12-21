-- Exercise a rolling line against a known tilted surface, then against
-- the two real bridge views and the ridged turn from the motion test.
local r=require("@lune/roblox")
local C,V=r.CFrame.new,r.Vector3.new
local serde,fs=require("@lune/serde"),require("@lune/fs")
local Signal=require("../src/Race/VideoSignal")
local Pack=require("./packed")
local S=require("../src/Race/RoadSlice")
local function close(x,y)
	assert(math.abs(x-y)<1e-5,tostring(x).." ~= "..tostring(y))
end

-- The front of this slope is z+y=-4. At sample 0 the span is exactly
-- [-.25,.25]. Both edges of the hold must clear the nearer depth 4/1.01.
local function plane()
	local d={offset=0,nv=4,nf=2,normals=92,rgb=104,cull=true,occlusion={count=1,at=116}}
	local data=buffer.create(118)
	for i,p in {{-1,-1,-3,0,0},{1,-1,-3,1,0},{1,1,-5,1,1},{-1,1,-5,0,1}} do
		for j,v in p do buffer.writef32(data,(i-1)*20+(j-1)*4,v) end
		buffer.writei8(data,d.normals+(i-1)*3+1,90)
		buffer.writei8(data,d.normals+(i-1)*3+2,90)
		for k=0,2 do buffer.writeu8(data,d.rgb+(i-1)*3+k,63) end
	end
	for i,n in {0,1,2,2,3,0} do buffer.writeu16(data,80+2*(i-1),n) end
	local cast={values={r.Color3.new(0,0,0)}}
	local lane=S.new(d,data,cast,0)
	-- The raw course can be discarded after packing.
	buffer.fill(data,0,0)
	local rows={{sample=0,top=.01,bottom=-.01}}
	local view={clip=.1,slope=.0025,edge=.79}
	local draw={n=0,limit=192,total=0}
	function draw:quad(row,l,h,z,w,u,v,du,dv,nl,nr,cl,cr)
		self.n+=1
		self.total+=h-l
		assert(h>l and l>=-.25 and h<=.25)
		for _,depth in {z,w} do
			assert(depth<4/1.01 and depth>3.93)
		end
		close(u.X,l*2+.5)
		close(v.X,h*2+.5)
		close(u.Y,.5)
		close(v.Y,.5)
		assert(du.Magnitude<.001 and dv.Magnitude<.001)
		close(nl:Dot(nr),1)
		for i,c in {cl,cr} do
			local target=if (if i==1 then l else h)==.25 then 1 else (1+cast.values[1].R)*.5
			close(c.X,target)
		end
	end
	for _,v in {0,.32,1} do
		cast.values[1]=r.Color3.new(v,v,v)
		draw.n,draw.total=0,0
		lane:draw(C(),1,view,rows,draw)
		assert(draw.n==2)
		close(draw.total,.5)
	end
	draw.n,draw.limit=0,1
	lane:draw(C(),1,view,rows,draw)
	assert(draw.n==1)
	draw.n=0
	for _,at in {C(0,0,7),C(8,0,0),C(0,4,0),C()*r.CFrame.Angles(0,math.pi,0)} do
		lane:draw(at,1,view,rows,draw)
		assert(draw.n==0)
	end
end
plane()

-- Model the fixed mesh returned by Studio. The numbered handles must
-- not be treated as packed indices. Front and rear supports share a
-- silhouette but only the nearer one needs repeats, in either order.
local function support()
	local mesh={tint=r.Color3.new(.375,1,.625),normal=V(1,0,0)}
	local points={[77]=V(-1,-1,0),[40]=V(1,-1,0),[5]=V(1,1,0),[903]=V(-1,1,0)}
	function mesh:GetVertices() return {5,40,903,77} end
	function mesh:GetPosition(id) return points[id] end
	function mesh:GetVertexNormals(id) return {id*3} end
	function mesh:GetVertexColors(id) return {id*2} end
	function mesh:GetFaces() return {535,19} end
	function mesh:GetFaceVertices(id) return if id==535 then {77,40,5} else {5,903,77} end
	function mesh:GetNormal(id) assert(points[id/3]) return self.normal end
	function mesh:GetColor(id) assert(points[id/2]) return self.tint end
	local panel=S.live(mesh,true)
	local mask=S.coverage()
	local lens={clip=.05,slope=.0025,edge=.8,columns=640}
	local rows={{sample=0,top=.01,bottom=-.01},{sample=.125,top=.125,bottom=.1}}
	local sink={limit=192,n=0}
	function sink:quad(row,left,right,z,w,_,_,_,_,nl,nr,cl,cr)
		assert(row==rows[1] or row==rows[2])
		assert(right>left and left>=-.25 and right<=.25)
		close(z,.996*4)
		close(w,z)
		close(nl:Dot(mesh.normal),1)
		close(nr:Dot(mesh.normal),1)
		close(cl.X,mesh.tint.R)
		close(cr.Z,mesh.tint.B)
		self.n+=1
	end
	for _,order in {{8,4},{4,8}} do
		mask:begin(rows)
		sink.n=0
		for _,dist in order do panel:draw(C(0,0,-dist),dist/4,lens,rows,mask) end
		assert(mask:resolve(sink)==4 and sink.n==4)
		mesh.tint=r.Color3.new(.125,.25,.875)
		mesh.normal=V(0,1,0)
	end
	sink.n,sink.limit=0,1
	assert(mask:resolve(sink)==4 and sink.n==1)
	mask:begin(rows)
	panel:draw(C(0,0,-4)*r.CFrame.Angles(0,math.pi,0),1,lens,rows,mask)
	assert(mask:resolve(sink)==0)
end
support()

-- Positions and rotations are the source camera transform, before
-- reversing the forward axis. All three lenses see Road3 at 50 degrees.
local views={
	{5,0.0175432675,-112.852966,561.475342,0.167344764,-0.00337944482,0.0184779651,0.9857195},
	{6,216.585983,-203.7995,287.475372,0.158677638,0.08924167,-0.0824490562,0.9798263},
	{5,0,-104.031574,532,0.245717427,0,0,0.969341501},
}
local root="src/Race/RaceData"
local index=serde.decode("json",fs.readFile(root.."/Index.txt"))
local function data(level)
	local bytes=Pack.raw(root,index,"race"..level)
	local size=buffer.readu32(bytes,0)
	local metadata=serde.decode("json",buffer.readstring(bytes,4,size))
	local lanes={}
	for _,d in metadata.models.Road3 do
		if not d.coat then continue end
		for _,j in {"offset","rgb","normals"} do d[j]+=size+4 end
		table.insert(lanes,{slice=S.new(d,bytes),c=C(unpack(d.center))})
	end
	return lanes
end
local lanes={[5]=data(5),[6]=data(6)}
local rows,draw={},{n=0,limit=192,total=0,peak=0}
local step=2*math.tan(math.rad(25))/360
local optics={clip=.1,slope=step,edge=321*step,columns=640}
function draw:quad(row,left,right,zl,zr,u,v,du,dv,nl,nr,cl,cr)
	self.n+=1
	self.total+=1
	assert(self.n<=self.limit and right>left and right>=-optics.edge and left<=optics.edge)
	assert(zl>.079 and zr>.079 and zl<1e4 and zr<1e4)
	assert(u.Magnitude<1e4 and v.Magnitude<1e4 and du.Magnitude<1e4 and dv.Magnitude<1e4)
	close(nl.Magnitude,1)
	close(nr.Magnitude,1)
	assert(cl.Magnitude<2 and cr.Magnitude<2)
	row.width+=math.max(0,math.min(right,optics.edge)-math.max(left,-optics.edge))
end
local bands,holds={},{}
local seen=0
for _,a in views do
	local eye=C(a[2],a[3],-a[4],-a[5],-a[6],a[7],a[8])
	local count=0
	for i=1,150 do
		local _,n=Signal.bands((i+98)/60,640,1,bands,36,holds)
		table.clear(rows)
		for j=1,n do
			local h=holds[j]
			if h.source<20 or h.source>=380 then continue end
			table.insert(rows,{sample=step*(200-h.source),top=step*(200-math.max(20,h.first)),
				bottom=step*(200-math.min(380,h.stop)),width=0})
		end
		if #rows==0 then continue end
		draw.n=0
		for _,lane in lanes[a[1]] do
			local cf=eye:ToObjectSpace(lane.c)
			lane.slice:draw(cf.Rotation+cf.Position*.16,.16,optics,rows,draw)
		end
		draw.peak=math.max(draw.peak,draw.n)
		for _,row in rows do if row.width>0 then count+=1 end end
	end
	assert(count>100 and draw.peak<draw.limit)
	seen+=count
end
print(string.format("PASS sparse live support IDs, relighting, occlusion, tilted-plane depth, UVs and dynamic shadows, %d real lane holds, %d quads, peak %d",seen,draw.total,draw.peak))
