-- Guards the shipped locale files against duplicate key assignments. Lua tables
-- silently overwrite earlier values, so a duplicated key hides one of the two
-- texts; this regression happened with SEASONAL_ROSTER_DRAFT_SAVED, where the
-- shared policy draft and the season configuration draft needed different
-- messages but only the second assignment survived.

local function readFile(path)
  if type(io.open) ~= "function" then return nil end
  local file = io.open(path, "rb")
  if not file then return nil end
  local content = file:read("*a")
  file:close()
  return content
end

local function collectKeys(path)
  local content = readFile(path)
  if not content then return nil end
  local keys, duplicates, seen = {}, {}, {}
  for line in content:gmatch("[^\r\n]+") do
    local key = line:match("^L%.([A-Za-z0-9_]+)%s*=")
    if key then
      if seen[key] then table.insert(duplicates, key) end
      seen[key] = true
      keys[#keys + 1] = key
    end
  end
  return keys, duplicates, seen
end

describe("Locale key integrity", function()
  it("has no duplicate key assignments in English or French", function()
    if type(io.open) ~= "function" then return end
    for _, path in ipairs({ "src/locales/enUS.lua", "src/locales/frFR.lua" }) do
      local keys, duplicates = collectKeys(path)
      assert_not_nil(keys, "unable to read " .. path)
      assert_equal(0, #duplicates, path .. " duplicate keys: " .. table.concat(duplicates, ", "))
    end
  end)

  it("defines the same key set in English and French", function()
    if type(io.open) ~= "function" then return end
    local enKeys, _, enSeen = collectKeys("src/locales/enUS.lua")
    local frKeys, _, frSeen = collectKeys("src/locales/frFR.lua")
    assert_not_nil(enKeys, "unable to read enUS locale")
    assert_not_nil(frKeys, "unable to read frFR locale")
    local missingFr, missingEn = {}, {}
    for _, key in ipairs(enKeys) do
      if not frSeen[key] then missingFr[#missingFr + 1] = key end
    end
    for _, key in ipairs(frKeys) do
      if not enSeen[key] then missingEn[#missingEn + 1] = key end
    end
    assert_equal(0, #missingFr, "missing in frFR: " .. table.concat(missingFr, ", "))
    assert_equal(0, #missingEn, "missing in enUS: " .. table.concat(missingEn, ", "))
  end)

  it("keeps distinct messages for the policy draft and season configuration draft", function()
    if type(io.open) ~= "function" then return end
    local _, _, enSeen = collectKeys("src/locales/enUS.lua")
    assert_not_nil(enSeen, "unable to read enUS locale")
    assert_true(enSeen.SEASONAL_ROSTER_POLICY_DRAFT_SAVED == true, "SEASONAL_ROSTER_POLICY_DRAFT_SAVED is missing")
    assert_true(enSeen.SEASONAL_ROSTER_POLICY_DRAFT_REASON == true, "SEASONAL_ROSTER_POLICY_DRAFT_REASON is missing")
    assert_true(enSeen.SEASONAL_ROSTER_DRAFT_SAVED == true, "SEASONAL_ROSTER_DRAFT_SAVED is missing")
    assert_true(enSeen.SEASONAL_ROSTER_DRAFT_REASON == true, "SEASONAL_ROSTER_DRAFT_REASON is missing")
  end)
end)
