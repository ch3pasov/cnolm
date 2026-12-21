-- A perspective strip on the moving thumb must carry a single source
-- colour along its whole height. The handset must not paint over it.
local R=require("@lune/roblox")
local Rows=require("../src/Race/GripRows")
local Motion=require("../src/Race/HandsetMotion")
local V,C=R.Vector3.new,R.Color3.new
local hand=Rows.new()
local view={AbsolutePosition={Y=20},AbsoluteSize={X=640,Y=360},CurrentCamera={FieldOfView=90}}
local field={held=1,holds={{first=182,stop=218,source=200}}}
local p={V(-.5,-.5,-1),V(.5,-.5,-1),V(0,.5,-1)}
local t={C(0,0,0),C(1,0,0),C(.5,1,0)}
local a,c,n=hand:apply(p,t,3,144,field,view,3)
assert(n==15 and a~=p and c~=t and hand.limits[1]==274,"bezel overlap")
local function near(x,y) return math.abs(x-y)<.00001 end
local inside=0
for i=1,n,3 do
	assert(a[i]:Dot(a[i+1]:Cross(a[i+2]))<0,"backwards face")
	local mid=(a[i].Y+a[i+1].Y+a[i+2].Y)/3
	for j=i,i+2 do
		local q,s=a[j],c[j]
		assert(near(s.R,q.X+.5) and near(q.Z,-1))
		if math.abs(mid)<.1 then
			assert(near(math.abs(q.X),.25) and near(math.abs(q.Y),.1))
			assert(near(s.G,.5),"wrong line")
			inside+=1
		else
			assert(math.abs(q.Y)>=.1-1e-6 and near(s.G,q.Y+.5))
		end
	end
end
assert(inside==6)
-- A different eye has its own clip coordinates, even in a narrow pane.
view.AbsoluteSize.X=350
local b=hand:apply(p,t,3,144,field,view,3)
assert(b~=p and hand.limits[1]==129)
-- On overflow submit the complete, unsliced hand in the original order.
local r,s,q=hand:apply(p,t,3,3,field,view,3)
assert(r==p and s==t and q==3 and hand.limits[1]==0)
assert(p[1]==V(-.5,-.5,-1) and t[1]==C(0,0,0))
field.holds[1]={first=8,stop=15,source=14}
assert(hand:apply(p,t,3,3,field,view,3)==p and hand.limits[1]==nil)
field.held=0
assert(hand:apply(p,t,3,3,field,view,3)==p)
-- From the fast 2nd swipe. The old 0.36 scale clipped the entire face.
local depth,z=.713,.206
assert(z*.36<.1 and z*Motion.portrait(depth,.36)>.1)
assert(Motion.portrait(1.143,.36)==.36)
assert(.102*Motion.portrait(.602,.36)>.1)
assert(Motion.portrait(2.95,.36)==Motion.portrait(3.2,.36))
for i=0,800 do
	local d=i*.01
	local k=Motion.portrait(d,.36)
	assert(k>0 and (d+(if d<1 then .15 else .53))*k<=1.16001)
end
print("Grip rows: colour, depth, clip edge, overflow, close portrait OK")
