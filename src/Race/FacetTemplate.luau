-- EditableMesh template for Standard materials. Preserve the UVs of
-- textured surfaces, the seams and the local normals of distinct facets.
local service=game:GetService("AssetService")
local V,floor=Vector3.new,math.floor
return function(s,desc,data,materials)
	local scratch=assert(service:CreateEditableMesh(),"Mesh budget for "..s.name)
	s.scratch=scratch
	local vID,uvID,cID={},{},{}
	local vertices,patches,texture={},{},{}
	local normal=scratch:AddNormal(Vector3.yAxis)
	local ns={normal,normal,normal}
	local plain=scratch:AddUV(Vector2.zero)
	local textured=s.textured or s.name=="coffinBasic"
	local mat=assert(materials[s.material or s.name],s.name)
	local pos,no=desc.offset,desc.normals
	local float,byte,index=buffer.readf32,buffer.readi8,buffer.readu16
	local cell=s.cells or (if textured then 4 elseif desc.frame then 1 else 2)
	for i=1,desc.nv do
		local p=V(float(data,pos),float(data,pos+4),float(data,pos+8))
		local n=V(byte(data,no),byte(data,no+1),byte(data,no+2)).Unit
		local vid=vertices[p]
		if not vid then vid=scratch:AddVertex(p) vertices[p]=vid end
		vID[i]=vid
		if textured then
			local key=buffer.readstring(data,pos+12,8)
			local id=texture[key]
			if not id then
				id=scratch:AddUV(Vector2.new(float(data,pos+12),float(data,pos+16)))
				texture[key]=id
			end
			uvID[i]=id
		end
		-- Retain independent colour attributes at creases. A ring, gauge
		-- and wood surface can all meet at the same world position.
		local key=buffer.readstring(data,no,3)..string.char(16+floor(p.X*cell),16+floor(p.Y*cell),16+floor(p.Z*cell))
		local patch=patches[key]
		if not patch then
			local j=#s.samples+1
			patch={p=Vector3.zero,n=n,count=0,material=mat,id=scratch:AddColor(Color3.fromRGB(j%256,floor(j/256),1),1)}
			patches[key]=patch
			s.samples[j]=patch
		end
		patch.p+=p
		patch.count+=1
		cID[i]=patch.id
		pos+=20
		no+=3
	end
	for _,sample in s.samples do sample.p/=sample.count end
	for _=1,desc.nf do
		local i,j,k=index(data,pos)+1,index(data,pos+2)+1,index(data,pos+4)+1
		local f=scratch:AddTriangle(vID[i],vID[j],vID[k])
		scratch:SetFaceNormals(f,ns)
		scratch:SetFaceColors(f,{cID[i],cID[j],cID[k]})
		if textured then scratch:SetFaceUVs(f,{uvID[i],uvID[j],uvID[k]}) else scratch:SetFaceUVs(f,{plain,plain,plain}) end
		pos+=6
	end
	scratch:RemoveUnused()
	s.template=assert(service:CreateEditableMeshAsync(Content.fromObject(scratch),{FixedSize=true}),"Fixed facets for "..s.name)
end
