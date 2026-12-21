-- MenuArm is drawn at presentation scale but the light is fixed in the
-- lounge. Work in the moving frame of the display, before its stencil
-- removes fingers from the aperture. Only cast onto the solid bezel.
local Raster=if game then require(script.Parent.GroundShadow) else require("./GroundShadow")
local triangle=Raster.triangle
local get=buffer.readu8
local floor=math.floor
local Device={}
local w,h,scale=64,112,44
local plane=-.025
function Device.new()
	return {w=w,h=h,mask=buffer.create(w*h),lo=table.create(h,w),hi=table.create(h,-1),
		x={},y={},z={},parts={}}
end

function Device.draw(r,center,sun)
	local l=center:VectorToObjectSpace(sun)
	r.on=l.Z<-.06
	if not r.on then return end
	local rx,ry=l.X/l.Z,l.Y/l.Z
	r.xz,r.yz,r.center=rx,ry,center
	buffer.fill(r.mask,0,0)
	local x,y,z=r.x,r.y,r.z
	for _,mesh in r.parts do
		for i,v in mesh.items do
			local p=center:PointToObjectSpace(v.live)
			x[i]=w*.5+scale*(p.X-(p.Z-plane)*rx)
			y[i]=h*.5+scale*(p.Y-(p.Z-plane)*ry)
			z[i]=p.Z
		end
		local f=mesh.triangles
		for i=1,#f,3 do
			local a,b,c=f[i],f[i+1],f[i+2]
			if (z[a]<plane or z[b]<plane or z[c]<plane)
					and (x[a]>=0 or x[b]>=0 or x[c]>=0) and (x[a]<w or x[b]<w or x[c]<w)
					and (y[a]>=0 or y[b]>=0 or y[c]>=0) and (y[a]<h or y[b]<h or y[c]<h) then
				triangle(r,x[a],y[a],x[b],y[b],x[c],y[c])
			end
		end
	end
end

function Device.visibility(r,p)
	if not r.on then return 1 end
	local q=r.center:PointToObjectSpace(p)
	local x=floor(w*.5+scale*(q.X-(q.Z-plane)*r.xz))
	local y=floor(h*.5+scale*(q.Y-(q.Z-plane)*r.yz))
	if x<1 or y<1 or x>=w-1 or y>=h-1 then return 1 end
	-- Five close samples retain the hard directional shadow while
	-- covering a partially shaded texel on the moving silhouette.
	local data,i=r.mask,x+w*y
	return 1-.2*(get(data,i-w)+get(data,i+w)+get(data,i)+get(data,i-1)+get(data,i+1))
end
return Device
