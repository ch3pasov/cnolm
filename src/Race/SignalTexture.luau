-- Generate the same four procedural textures as the local desktop build.
-- All pixel generation is local. Only the published CNOLM client can fall
-- back to the four pre-rendered masks when editable images are unavailable.
local Signal=if script then require(script.Parent.VideoSignal) else require("./VideoSignal")
local Texture={}
-- Creator Hub returns the Decal ID on upload. ImageContent needs its child
-- Image ID instead. The suffix in each asset name is the RGBA hash prefix.
Texture.assets={
    Ride_matte={image=92316015138455,decal=85437082439501,
        rgba="9b0d9fa49890364e746e51dca9bbf56bd6d6ed4f272642e69a7847ed999ac549"},
    Ride_tracking={image=91583926938165,decal=102926174930144,
        rgba="4adbb6c78561d9511a4f87232de51796fecfc788393020d18c1316d8a7cea30c"},
    TapeField={image=116770665640948,decal=131246956775686,
        rgba="9b48f3a39f951a5d406db9880b34e813dec04556531dc3d1890d054c90743213"},
    TapeEdge={image=76910335025586,decal=105115410809032,
        rgba="e771982b5aa1d03c7e09d46a3a0782e5e60f53ba34ef2c37cf1902dbfaad9095"},
}
local clamp,floor,round=math.clamp,math.floor,math.round
local function byte(v)
    local x=255*clamp(v,0,1)
    -- Match the original baker's round-to-nearest-even on exact half steps.
    if x%2==.5 then return floor(x) end
    return round(x)
end

function Texture.Ride_matte()
    local data=buffer.create(512*128*4)
    local function edge(n,flat,dx,dy,first,last)
        for i=0,n-1 do
            local t=2*i/(n-1)-1
            local curve=flat+(1-flat)*t*t
            for j=0,15 do
                local a=byte(.5+6*(curve-(j+.5)/16))
                buffer.writeu8(data,4*(first+i*dx+j*dy)+3,a)
                buffer.writeu8(data,4*(last+i*dx-j*dy)+3,a)
            end
        end
    end
    edge(480,.14,1,512,16,127*512+16)
    edge(96,.21,512,1,16*512,16*512+511)
    return data,512,128
end

function Texture.Ride_tracking()
    -- NumPy default_rng(2015) from signal_texture.py. Sixteen-bit limbs
    -- keep the 128-bit PCG64 state exact in Luau's floating-point numbers.
    local state={15444,62667,30592,34091,8770,63256,17071,61396}
    local factor={63045,40908,57188,17285,23972,8134,60677,9056}
    local step={57201,20125,60805,58309,37038,10208,12575,56564}
    local nextState=table.create(8,0)
    local data=buffer.create(128*2*4)
    for i=0,255 do
        local carry=0
        for j=1,8 do
            local value=carry+step[j]
            for k=1,j do value+=state[k]*factor[j+1-k] end
            nextState[j]=value%65536
            carry=floor(value/65536)
        end
        state,nextState=nextState,state
        local lo=bit32.bxor(state[1]+65536*state[2],state[5]+65536*state[6])
        local hi=bit32.bxor(state[3]+65536*state[4],state[7]+65536*state[8])
        local rotation=floor(state[8]/1024)
        if rotation>=32 then hi,lo=lo,hi rotation-=32 end
        local top=bit32.bor(bit32.rshift(hi,rotation),bit32.lshift(lo,32-rotation))
        local low=bit32.bor(bit32.rshift(lo,rotation),bit32.lshift(hi,32-rotation))
        local value=(top+bit32.rshift(low,11)/2097152)/4294967296
        buffer.writeu32(data,4*i,0xffffff+0x1000000*byte(value*value))
    end
    return data,128,2
end

-- The local 22-tap filter sees a single vertical colour transition here.
-- Cache the two phases of that step instead of taking 22 samples per texel.
local weights
local function responses()
    local yt,ct=Signal.step(32,1)
    local delay=Signal.delay(1)
    local result={}
    for phase=0,1 do
        local row={}
        for col=0,23 do
            local x=col-8+phase-.5+delay
            -- All filter taps are half a pixel from the integer texel grid.
            local left=floor(x-.5)+.5
            local f=x-left
            local y0,c0=Signal.step(left,1)
            local y1,c1=Signal.step(left+1,1)
            local y,c=y0+(y1-y0)*f,c0+(c1-c0)*f
            row[col]={yt-y,ct-c,y,c}
        end
        result[phase]=row
    end
    return result
end
local function quantize(v)
    return round(round(byte(v)*63/255)*255/63)
end
local function rgba(r,g,b,a)
    a=quantize(a)
    if a==0 then return 0 end
    return quantize(r)+256*quantize(g)+65536*quantize(b)+16777216*a
end
local function blend(a,t)
    return (a[1]*(1-t)+a[4]*t)/255,(a[2]*(1-t)+a[5]*t)/255,(a[3]*(1-t)+a[6]*t)/255
end
local function coverage(ink,base)
    return if ink>=base then (ink-base)/math.max(1/255,1-base) else (base-ink)/math.max(1/255,base)
end
local function strip(data,width,start,left,right)
    if not weights then weights=responses() end
    for row=0,399 do
        local t=row/399
        local fade=math.min(1,16*math.min(t,1-t))
        local lr,lg,lb=blend(left,t)
        local rr,rg,rb=blend(right,t)
        local ly,li,lq=Signal.encode(lr,lg,lb)
        local ry,ri,rq=Signal.encode(rr,rg,rb)
        local w=weights[row%2]
        for col=0,23 do
            local f=w[col]
            local r,g,b=Signal.decode(ly*f[1]+ry*f[3],li*f[2]+ri*f[4],(lq*f[2]+rq*f[4])*Signal.q,1)
            local x,y,z=lr,lg,lb
            if col>=8 then x,y,z=rr,rg,rb end
            local a=math.max(coverage(r,x),coverage(g,y),coverage(b,z))
            local div=math.max(1/255,a)
            local pixel=rgba(x+(r-x)/div,y+(g-y)/div,z+(b-z)/div,a*(1-math.abs(col-8)/18)*fade)
            buffer.writeu32(data,4*(row*width+start+col),pixel)
        end
    end
end
function Texture.TapeField()
    local data=buffer.create(144*400*4)
    for row=0,399 do
        local phase=2*(row%2)-1
        local fade=.7+.3*math.cos(row*.79)^2
        for x=0,95 do
            local wave=.5+.25*math.cos(x*.22+row*.44)+.25*math.sin(x*.35-row*.13)
            local ink=rgba(.5+.28*phase,.5-.21*phase,.59+.36*phase,(.034+.031*wave)*fade)
            buffer.writeu32(data,4*(row*144+x),ink)
        end
    end
    local black,light={0,0,0,0,0,0},{198,193,234,183,212,215}
    strip(data,144,96,black,light)
    strip(data,144,120,light,black)
    return data,144,400
end
function Texture.TapeEdge()
    local data=buffer.create(192*400*4)
    local room,shell={106,37,177,54,187,203},{170,200,255,52,48,53}
    local glass,metal={255,237,150,194,156,255},{28,30,59,236,230,201}
    local sky,shade={26,241,202,207,130,243},{65,59,79,61,70,81}
    for i,pair in {{room,shell},{metal,glass},{sky,shade},{shade,glass}} do
        strip(data,192,48*(i-1),pair[1],pair[2])
        strip(data,192,48*(i-1)+24,pair[2],pair[1])
    end
    return data,192,400
end
return Texture
