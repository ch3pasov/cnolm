-- Export exactly the procedural masks already used in the local game.
-- The fourth channel carries the scan coverage. Do not premultiply it.
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local packed = require("../tests/packed")
local texture = require("../src/Race/SignalTexture")
local entries = {
    {"Ride_matte", "StoryData/Ride_matte_1.txt", 512, 128, "signal_texture.py/tube_mask"},
    {"Ride_tracking", "StoryData/Ride_tracking_1.txt", 128, 2, "signal_texture.py/tube_mask"},
    {"TapeField", "TapeField.txt", 144, 400, "tape_art.py/field"},
    {"TapeEdge", "TapeEdge.txt", 192, 400, "tape_art.py/imprint"},
}
local output = "build/AssetReview"
local lock = serde.decode("json", fs.readFile("ci/content.lock.json"))
local function hash(data) return serde.hash("sha256", data) end
local function u32(n) return string.pack(">I4", n) end
local bit = bit32
local crcTable = {}
for b=0,255 do
    local c = b
    for _=1,8 do
        c = bit.bxor(bit.rshift(c, 1), if bit.band(c, 1)==1 then 0xedb88320 else 0)
    end
    crcTable[b] = c
end
local function chunk(kind, content)
    local data = kind..content
    local crc = 0xffffffff
    for i=1,#data do
        crc = bit.bxor(crcTable[bit.band(bit.bxor(crc, data:byte(i)), 255)], bit.rshift(crc, 8))
    end
    return u32(#content)..data..u32(bit.bnot(crc))
end
local function png(raw, width, height)
    assert(#raw == width * height * 4)
    local rows = table.create(height)
    for j=1,height do
        rows[j] = "\0"..raw:sub(1 + (j-1)*width*4, j*width*4)
    end
    local header = u32(width)..u32(height).."\8\6\0\0\0"
    local pixels = serde.compress("zlib", table.concat(rows))
    return "\137PNG\13\10\26\10"..chunk("IHDR",header)..chunk("IDAT",pixels)..chunk("IEND","")
end
if not fs.isDir(output) then fs.writeDir(output) end
local manifest = {}
for _,entry in entries do
    local key,path,w,h,source = unpack(entry)
    local pixels,width,height=texture[key]()
    assert(width==w and height==h,key)
    local raw=buffer.tostring(pixels)
    if fs.isFile("src/Race/"..path) then
        local encoded = fs.readFile("src/Race/"..path)
        assert(#encoded == lock[path][1] and hash(encoded) == lock[path][2], path)
        local decoded = packed.b64(nil,buffer.fromstring(encoded))
        assert(serde.decompress("zstd",buffer.tostring(decoded))==raw,path)
    end
    local file = png(raw,w,h)
    local name = "CNOLM_"..key.."_"..hash(raw):sub(1,12)..".png"
    local dest = output.."/"..name
    if fs.isFile(dest) then
        assert(fs.readFile(dest) == file, "Unexpected existing file: "..name)
    else
        fs.writeFile(dest,file)
    end
    local asset=texture.assets[key]
    local reuse=asset~=nil and asset.rgba==hash(raw)
    manifest[key] = {source=source, path=path, originalHash=lock[path][2], width=w, height=h,
        status=if reuse then "reuse" else "unregistered",
        image=if reuse then asset.image else nil, decal=if reuse then asset.decal else nil,
        filename=name, size=#file, sha256=hash(file), rgbaHash=hash(raw)}
    print(name, w, h, #file,manifest[key].status)
end
fs.writeFile(output.."/signal.json",serde.encode("json",manifest,true).."\n")
