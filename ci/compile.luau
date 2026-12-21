-- Parse the whole tracked client, including scenes that use the private media pack.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local args = require("@lune/process").args
assert(#args >= 1, "No Luau sources")
for _, path in args do
    local ok, reason = pcall(luau.compile, fs.readFile(path))
    assert(ok, path .. " — " .. (if ok then "" else tostring(reason)))
end
print("Luau compiled", #args, "files")
