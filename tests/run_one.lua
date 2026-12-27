-- Single-file spec runner reusing the run.lua harness. Development aid only:
-- the authoritative validation remains the full tests/run.lua suite.
package.path = "tests/?.lua;tests/?/init.lua;" .. package.path
_G.unpack = _G.unpack or table.unpack
local target = arg[1]
assert(type(target) == "string", "usage: lua tests/run_one.lua <spec-file>")
local harness = io.open("tests/run.lua", "r"):read("*a")
local cut = harness:find("local files = discoverTests()")
assert(cut, "harness cut point")
local prefix = harness:sub(1, cut - 1)
local chunk = assert(load(prefix .. "\nreturn { suites = suites, runSuite = runSuite }\n"))
local env = chunk()
local spec = assert(loadfile(target))
spec()
for _, suite in ipairs(env.suites) do env.runSuite(suite, "", {}, {}) end
