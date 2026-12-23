--[[
Module: Dibs.RCLootCouncil
Layer: Optional external integration
Purpose: Project Dibs semantics into RCLootCouncil while preserving authority boundaries.
Responsibilities: Capability probes, response normalization, item families, award evidence, and history reconciliation.
Non-responsibilities: It does not replace RC voting or transfer loot between raids.
Dependencies: Optional RCLootCouncil API, Ledger, PreDibs, CharacterEligibility, Permissions.
Blizzard events: None directly; registers RCMLAwardSuccess when available.
Internal events/messages: RCMLAwardSuccess callback and Dibs audit records.
SavedVariables: db.settings RC projections and db.reconciliation.
RCLootCouncil: Optional; states are absent, operational, degraded, or unsupported.
Combat safety: Live finalization requires verified local RC Master Looter plus Dibs authority.
Invariants: DIBS-RULE-002, DIBS-RULE-003, DIBS-RULE-004, DIBS-RULE-009, DIBS-RULE-012.
Related docs: docs/developer/rclc-integration.md.
]]

---@diagnostic disable: return-type-mismatch, redundant-return-value

local Dibs = _G.Dibs
-- Change log 0.5.1-dev (2026-09-10): repair the modeless data control center
-- workflows and keep guild-scoped backup/profile reads permission filtered.
Dibs.RCLootCouncil = Dibs.RCLootCouncil or {}

-- Change log 0.4.0-dev (2026-09-10): add backup/import/profile data tools and
-- keep operational searches, history,
-- reports, and statistics in modeless control-center windows; preserve item
-- context for explicit Adventure Guide navigation from reconciliation rows.
-- Change log 0.3.13-dev (2026-09-09): use MSA dropdowns for lightweight
-- Officer choices, normalize compact history item tokens, cache bounded
-- history indexes, and page reconciliation rows to keep previews responsive.
-- Change log 0.3.12-dev (2026-09-09): use the RCLootCouncil history bucket
-- (the awarded player) as the winner; preserve the original loot owner as
-- separate evidence so traded awards cannot be attributed to the looter.
-- Change log 0.3.5 (2026-09-09): keep personal Catalyst items outside
-- the Dibs policy, resolve the broader RCLC Catalyst Items group by metadata,
-- and classify class set tokens as TOKEN_SET.
-- Change log 0.3.4-dev (2026-09-07): add the addon logo to metadata and
-- AceGUI windows while keeping the original source image in docs/assets.
-- Change log 0.3.3-dev (2026-09-07): treat wildcard AceDB defaults as
-- inherited values instead of repeatedly deleting a phantom legacy DIB key.
-- Change log 0.3.2-dev (2026-09-07): keep native Retail Settings category
-- ownership intact so RCLootCouncil Master Looter tabs remain selectable.
-- Also keep the eagerly-created Dibs windows hidden until explicitly opened,
-- preventing their dialog frame from intercepting Settings clicks.
-- Change log 0.3.1-dev (2026-09-07): reuse injected loot buttons after RC
-- rebuilds its entry list and avoid repeated frame creation during updates.
-- Change log 0.3.0-dev (2026-09-07): correct voting-column callback arguments, release
-- UI references after refresh, and keep slash/status output visible.
-- Change log 0.2.7-dev (2026-09-07): stabilize the options refresh path,
-- resolve candidate identities for the Dibs voting column, and bound malformed
-- response counts before iterating saved configuration.

local function text(key, fallback) return (Dibs.L and Dibs.L[key]) or fallback end

local function getRCAddon()
  if type(LibStub) == "function" or type(LibStub) == "table" then
    local okStub, aceAddon = pcall(LibStub, "AceAddon-3.0", true)
    if okStub and aceAddon and type(aceAddon.GetAddon) == "function" then
      for _, addonName in ipairs({ "RCLootCouncil", "RCLootCouncil2" }) do
        local okAddon, addon = pcall(aceAddon.GetAddon, aceAddon, addonName, true)
        if okAddon and type(addon) == "table" then
          return addon
        end
      end
    end
  end
  -- Some packaged builds do not expose AceAddon through LibStub, while the
  -- global addon object is still available. Keep that supported fallback.
  return type(_G.RCLootCouncil) == "table" and _G.RCLootCouncil
    or (type(_G.RCLootCouncil2) == "table" and _G.RCLootCouncil2 or nil)
end

local function isLoaded()
  if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then
    local ok, first, second = pcall(C_AddOns.IsAddOnLoaded, "RCLootCouncil")
    if ok and (second == true or first == true) then return true end
  end
  return type(_G.RCLootCouncil) == "table" or type(getRCAddon()) == "table"
end

local function getRC()
  return getRCAddon() or _G.RCLootCouncil
end

  local cosmeticResponseCodeGenerator = function(_, db, _, _, itemClassID, itemSubClassID)
    local itemClasses = Enum and Enum.ItemClass
    local armorSubclasses = Enum and Enum.ItemArmorSubclass
    local armorClass = itemClasses and itemClasses.Armor or 4
    local cosmeticSubclass = armorSubclasses and armorSubclasses.Cosmetic or 5
    if type(db) == "table" and type(db.enabledButtons) == "table"
      and db.enabledButtons.COSMETIC == true
      and itemClassID == armorClass and itemSubClassID == cosmeticSubclass then
      return "COSMETIC"
    end
  end

  local function installCosmeticResponseCodeGenerator(rc)
    local buttonValues = type(rc) == "table" and rc.OPT_MORE_BUTTONS_VALUES or nil
    local generators = type(rc) == "table" and rc.RESPONSE_CODE_GENERATORS or nil
    if type(buttonValues) ~= "table" or type(generators) ~= "table" then
      return false, "RCLC_COSMETIC_TYPE_UNSUPPORTED"
    end

    buttonValues.COSMETIC = buttonValues.COSMETIC or _G.ITEM_SUBCLASS_COSMETIC or "Cosmetic Items"
    for _, generator in ipairs(generators) do
      if generator == cosmeticResponseCodeGenerator then return true, "READY" end
    end
    table.insert(generators, 1, cosmeticResponseCodeGenerator)
    return true, "READY"
  end

  function Dibs.RCLootCouncil.GetCosmeticResponseCodeSupport()
    local rc = getRC()
    if type(rc) ~= "table" then return false, "RC_INSTANCE_UNAVAILABLE" end
    return installCosmeticResponseCodeGenerator(rc)
  end

local function normalizeButtonLabel(value)
  return string.upper(tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalizeTypeKey(value)
  local valueText = tostring(value or "default")
  if valueText == "" then
    valueText = "default"
  end
  return valueText
end

local canonicalPolicyKey

local function isCatalystButtonSetType(value)
  local key = tostring(value or ""):match("^%s*(.-)%s*$") or ""
  key = string.upper(key)
  key = key:gsub("[%s%-]", "_")
  return key == "CATALYST_ITEMS" or key == "CATALYSTITEMS"
end

local function isPersonalNonDibType(value)
  local key = tostring(value or ""):match("^%s*(.-)%s*$") or ""
  key = string.upper(key)
  key = key:gsub("[%s%-]", "_")
  return key == "CATALYST" or key == "CATALYSTS"
end

local function isCosmeticNonDibType(value)
  local key = tostring(value or ""):match("^%s*(.-)%s*$") or ""
  key = string.upper(key)
  key = key:gsub("[%s%-]", "_")
  return key == "COSMETIC" or key == "COSMETIC_ITEMS" or key == "COSMETICITEMS"
end

local function isPersonalOrCosmeticNonDibType(value)
  return isPersonalNonDibType(value) or isCosmeticNonDibType(value)
end

local function isNonDibPolicyType(value)
  return isPersonalOrCosmeticNonDibType(value) or isCatalystButtonSetType(value)
end

local function getDibTypeSettings()
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  db.settings = db.settings or {}
  db.settings.dibAllowedTypes = db.settings.dibAllowedTypes or {}
  return db.settings.dibAllowedTypes
end

local typeAllowanceCache, typeAllowanceCacheOrder = {}, {}
local TYPE_ALLOWANCE_CACHE_TTL = 300
local MAX_TYPE_ALLOWANCE_ENTRIES = 256
local MAX_ITEM_SEMANTIC_FAMILIES = 256
local ITEM_SEMANTIC_FAMILY_CACHE_TTL = 300
local itemSemanticFamiliesCache, itemSemanticFamiliesCacheOrder = {}, {}
local typePolicyRevision = 1

local function copyStringList(values)
  local result = {}
  for index, value in ipairs(values or {}) do result[index] = value end
  return result
end

local function rememberTypeAllowance(key, entry)
  if typeAllowanceCache[key] == nil then
    if #typeAllowanceCacheOrder >= MAX_TYPE_ALLOWANCE_ENTRIES then
      local oldest = table.remove(typeAllowanceCacheOrder, 1)
      typeAllowanceCache[oldest] = nil
    end
    typeAllowanceCacheOrder[#typeAllowanceCacheOrder + 1] = key
  end
  typeAllowanceCache[key] = entry
end

-- Item data surfaces whose late appearance (RCLootCouncil token table, tooltip
-- or mount APIs) can change how the same item classifies. Cached verdicts are
-- only reused while every observed surface is identical.
local function itemDataSurfaceFingerprint()
  local itemApi = type(_G.C_Item) == "table" and _G.C_Item or nil
  local tooltipApi = type(_G.C_TooltipInfo) == "table" and _G.C_TooltipInfo or nil
  local mountJournalApi = type(_G.C_MountJournal) == "table" and _G.C_MountJournal or nil
  return {
    itemApi = itemApi,
    getItemInfoInstant = itemApi and itemApi.GetItemInfoInstant,
    tooltipApi = tooltipApi,
    getHyperlink = tooltipApi and tooltipApi.GetHyperlink,
    getItemByID = tooltipApi and tooltipApi.GetItemByID,
    mountJournalApi = mountJournalApi,
    getMountFromItem = mountJournalApi and mountJournalApi.GetMountFromItem,
    tokenTable = type(_G.RCTokenTable) == "table" and _G.RCTokenTable or nil,
    enumTable = _G.Enum,
  }
end

local function itemDataSurfaceMatches(entry, surfaces)
  return entry.itemApi == surfaces.itemApi
    and entry.getItemInfoInstant == surfaces.getItemInfoInstant
    and entry.tooltipApi == surfaces.tooltipApi
    and entry.getHyperlink == surfaces.getHyperlink
    and entry.getItemByID == surfaces.getItemByID
    and entry.mountJournalApi == surfaces.mountJournalApi
    and entry.getMountFromItem == surfaces.getMountFromItem
    and entry.tokenTable == surfaces.tokenTable
    and entry.enumTable == surfaces.enumTable
end

local function rememberItemSemanticFamilies(key, entry)
  if itemSemanticFamiliesCache[key] == nil then
    if #itemSemanticFamiliesCacheOrder >= MAX_ITEM_SEMANTIC_FAMILIES then
      local oldest = table.remove(itemSemanticFamiliesCacheOrder, 1)
      itemSemanticFamiliesCache[oldest] = nil
    end
    itemSemanticFamiliesCacheOrder[#itemSemanticFamiliesCacheOrder + 1] = key
  end
  itemSemanticFamiliesCache[key] = entry
end

local function getDibButtonSettings()
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  db.settings = db.settings or {}
  db.settings.dibButtonTemplate = db.settings.dibButtonTemplate or {}
  local template = db.settings.dibButtonTemplate.default or db.settings.dibButtonTemplate
  if type(template) ~= "table" then template = {} end
  template.text = tostring(template.text or "Dib")
  template.whisperKey = tostring(template.whisperKey or "dib")
  template.color = type(template.color) == "table" and template.color or { 0.15, 0.85, 1, 1 }
  template.requireNotes = template.requireNotes == true
  return template
end

function Dibs.RCLootCouncil.GetDibButtonTemplate(responseType)
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  db.settings = db.settings or {}
  db.settings.dibButtonTemplate = db.settings.dibButtonTemplate or {}
  local template = responseType and db.settings.dibButtonTemplate[canonicalPolicyKey(responseType)] or nil
  if type(template) ~= "table" then template = getDibButtonSettings() end
  return {
    text = template.text,
    whisperKey = template.whisperKey,
    color = { template.color[1], template.color[2], template.color[3], template.color[4] or 1 },
    requireNotes = template.requireNotes,
  }
end

function Dibs.RCLootCouncil.SetDibButtonTemplate(responseType, values)
  if type(responseType) == "table" then values, responseType = responseType, nil end
  if type(values) ~= "table" then return nil, "INVALID_TEMPLATE" end
  if type(Dibs.Permissions) ~= "table" or type(Dibs.Permissions.Can) ~= "function"
    or not Dibs.Permissions.Can("settings.modify") then
    return nil, "GUILD_ADMIN_REQUIRED"
  end
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  db.settings = db.settings or {}
  db.settings.dibButtonTemplate = db.settings.dibButtonTemplate or {}
  local key = canonicalPolicyKey(responseType or "default")
  local template = db.settings.dibButtonTemplate[key]
  if type(template) ~= "table" then
    local fallback = getDibButtonSettings()
    template = {
      text = fallback.text, whisperKey = fallback.whisperKey,
      color = { fallback.color[1], fallback.color[2], fallback.color[3], fallback.color[4] },
      requireNotes = fallback.requireNotes,
    }
    db.settings.dibButtonTemplate[key] = template
  end
  local text = tostring(values.text or template.text):match("^%s*(.-)%s*$")
  local whisperKey = tostring(values.whisperKey or template.whisperKey):match("^%s*(.-)%s*$")
  if text == "" or whisperKey == "" then return nil, "INVALID_TEMPLATE" end
  template.text, template.whisperKey = text, whisperKey
  if type(values.color) == "table" then template.color = values.color end
  if values.requireNotes ~= nil then template.requireNotes = values.requireNotes == true end
  return true
end

local function getDibRCEnabledSettings()
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  db.settings = db.settings or {}
  db.settings.dibRCEnabledTypes = db.settings.dibRCEnabledTypes or {}
  return db.settings.dibRCEnabledTypes
end

local function lootRuleTypeKey(responseType)
  if Dibs.RCOptions and type(Dibs.RCOptions.GetCanonicalLootTypeKey) == "function" then
    local ok, key = pcall(Dibs.RCOptions.GetCanonicalLootTypeKey, responseType)
    if ok and key ~= nil then return key end
  end
  return canonicalPolicyKey(responseType)
end

function Dibs.RCLootCouncil.IsRCButtonEnabledForType(responseType)
  local key = lootRuleTypeKey(responseType)
  if Dibs.LootRules and Dibs.LootRules.GetEffectiveValue then
    local value = Dibs.LootRules.GetEffectiveValue(key, "rclootcouncil")
    if type(value) == "boolean" then return value end
    return false
  end
  local values = getDibRCEnabledSettings()
  return values[key] ~= false
end

function Dibs.RCLootCouncil.SetRCButtonEnabledForType(responseType, enabled, actor)
  if type(Dibs.Permissions) ~= "table" or type(Dibs.Permissions.Can) ~= "function"
    or not Dibs.Permissions.Can("settings.modify", actor) then
    return nil, "GUILD_ADMIN_REQUIRED"
  end
  local key = lootRuleTypeKey(responseType)
  if Dibs.LootRules and Dibs.LootRules.SetDraftValue then
    local changed, changeReason = Dibs.LootRules.SetDraftValue(key, "rclootcouncil", enabled == true)
    if not changed then return nil, changeReason end
    typePolicyRevision = typePolicyRevision + 1
    typeAllowanceCache = {}
    return true
  end
  local values = getDibRCEnabledSettings()
  values[key] = enabled == true
  typePolicyRevision = typePolicyRevision + 1
  typeAllowanceCache = {}
  return true
end

local function nowSeconds()
  if type(GetTime) == "function" then
    return tonumber(GetTime()) or 0
  end
  return tonumber(time and time() or 0) or 0
end

function Dibs.RCLootCouncil.IsDibEnabledForType(responseType)
  -- Personal Catalyst and Cosmetic items can never be Dibs responses.
  if isPersonalOrCosmeticNonDibType(responseType) then
    return false
  end
  local key = lootRuleTypeKey(responseType)
  if Dibs.LootRules and Dibs.LootRules.GetEffectiveValue then
    local value = Dibs.LootRules.GetEffectiveValue(key, "adventureGuide")
    return type(value) == "boolean" and value or false
  end
  local rules = getDibTypeSettings()
  local value = rules[key]
  if value == nil then
    if key == "COSMETIC" then return false end
    return true
  end
  return value == true
end

function Dibs.RCLootCouncil.SetDibEnabledForType(responseType, enabled, actor)
  if type(Dibs.Permissions) ~= "table" or type(Dibs.Permissions.Can) ~= "function"
    or not Dibs.Permissions.Can("settings.modify", actor) then
    return nil, "GUILD_ADMIN_REQUIRED"
  end
  if isNonDibPolicyType(responseType) then
    return nil, "PERSONAL_ITEM_TYPE"
  end
  local key = lootRuleTypeKey(responseType)
  if Dibs.LootRules and type(Dibs.LootRules.SetDraftValue) == "function" then
    local changed, reason = Dibs.LootRules.SetDraftValue(key, "adventureGuide", enabled == true)
    if not changed then return nil, reason end
  else
    getDibTypeSettings()[key] = enabled == true
  end
  typePolicyRevision = typePolicyRevision + 1
  typeAllowanceCache = {}
  return true
end

function Dibs.RCLootCouncil.GetTypePolicyRevision()
  return typePolicyRevision
end

local function addTypeCandidate(target, seen, value)
  if value == nil then return end
  local valueText = tostring(value)
  if valueText == "" then return end
  if seen[valueText] then return end
  seen[valueText] = true
  table.insert(target, valueText)
end

local function normalizeKey(value)
  return string.lower(tostring(value or ""))
end

canonicalPolicyKey = function(value)
  local key = string.upper(tostring(value or ""))
  key = key:gsub("[%s%-]", "_")
  if key == "" or key == "DEFAULT" then
    return "default"
  end
  if key == "MOUNT" or key == "MOUNTS" then
    return "MOUNTS"
  end
  if key == "PET" or key == "PETS" then
    return "PETS"
  end
  if key == "RECIPE" or key == "RECIPES" then
    return "RECIPE"
  end
  if key == "DECOR" or key == "DECORS" then
    return "DECOR"
  end
  if key == "TOKEN" or key == "TOKENS" then
    return "TOKEN"
  end
  if key == "TOKEN_SET" or key == "TOKEN_SETS" or key == "TOKENSET" then
    return "TOKEN_SET"
  end
  if key == "CATALYST" or key == "CATALYSTS" then
    return "CATALYST"
  end
  if key == "OTHER" or key == "OTHERS" then
    return "OTHER"
  end
  if key == "ARMOR_TOKEN" or key == "ARMORTOKEN" then
    return "TOKEN_SET"
  end
  if key == "RECIPE_PATTERN" or key == "RECIPEPATTERN" then
    return "RECIPE"
  end
  if key == "RARE" or key == "SPECIAL" or key == "RARE_ITEMS" or key == "RAREITEMS" or key == "SPECIAL_EFFECTS" or key == "SPECIAL_EFFECTS_ITEMS" or key == "SPECIALEFFECTSITEMS" then
    return "OTHER"
  end
  return key
end

local function hasConfiguredTypePolicy(rules)
  for key, value in pairs(rules or {}) do
    if key ~= nil and value ~= nil then
      return true
    end
  end
  return false
end

local function readRuleValueCaseInsensitive(rules, key)
  if type(rules) ~= "table" then return nil end
  local canonicalNeedle = canonicalPolicyKey(key)
  if rules[key] ~= nil then return rules[key] end
  if rules[canonicalNeedle] ~= nil then return rules[canonicalNeedle] end

  local needle = normalizeKey(canonicalNeedle)
  for existingKey, value in pairs(rules) do
    if normalizeKey(canonicalPolicyKey(existingKey)) == needle then
      return value
    end
  end
  return nil
end

local function getActiveTypePolicyRules()
  local lootRules = Dibs.LootRules
  if type(lootRules) == "table" and type(lootRules.GetAuthoritySnapshot) == "function" then
    local ok, authority, status = pcall(lootRules.GetAuthoritySnapshot)
    if not ok then return {}, true end
    if type(authority) == "table" and type(authority.types) == "table" then
      local rules = {}
      for typeKey, rule in pairs(authority.types) do
        if type(typeKey) == "string" and type(rule) == "table"
          and type(rule.adventureGuide) == "boolean" then
          rules[typeKey] = rule.adventureGuide
        end
      end
      return rules, true
    end
    if status ~= "GUILD_LOOT_RULES_NOT_CONFIGURED" then return {}, true end
  end

  local rules = getDibTypeSettings()
  return rules, hasConfiguredTypePolicy(rules)
end

local function itemEnumValue(groupName, valueName, fallback)
  local group = type(_G.Enum) == "table" and _G.Enum[groupName]
  return type(group) == "table" and tonumber(group[valueName]) or fallback
end

local function collectItemTypeCandidates(itemID, responseType)
  local values = {}
  local seen = {}

  local function addFromTooltip(id)
    if not tonumber(id) or type(C_TooltipInfo) ~= "table" then return end
    local info = nil
    if type(C_TooltipInfo.GetHyperlink) == "function" then
      local ok, value = pcall(C_TooltipInfo.GetHyperlink, string.format("item:%d", tonumber(id)))
      if ok and type(value) == "table" then
        info = value
      end
    end
    if info == nil and type(C_TooltipInfo.GetItemByID) == "function" then
      local ok, value = pcall(C_TooltipInfo.GetItemByID, tonumber(id))
      if ok and type(value) == "table" then
        info = value
      end
    end
    local lines = info and info.lines
    if type(lines) ~= "table" then return end
    for _, line in ipairs(lines) do
      local left = string.lower(tostring(line and (line.leftText or line.text or "") or ""))
      if left ~= "" then
        if left:find("housing decor", 1, true)
          or left:find("decor", 1, true)
          or left:find("furnishing", 1, true)
          or left:find("decoration", 1, true)
        then
          addTypeCandidate(values, seen, "DECOR")
        end
        if left:find("cosmetic", 1, true) then
          addTypeCandidate(values, seen, "COSMETIC")
        end
        if left:find("pattern:", 1, true)
          or left:find("recipe:", 1, true)
          or left:find("plans:", 1, true)
          or left:find("formula:", 1, true)
          or left:find("schematic:", 1, true)
        then
          addTypeCandidate(values, seen, "RECIPE")
        end
        if left:find("soulbound set item appropriate for your class", 1, true)
          or left:find("create a soulbound set", 1, true)
          or left:find("armor token", 1, true)
          or left:find("classes:", 1, true)
        then
          addTypeCandidate(values, seen, "TOKEN_SET")
        end
        if left:find("summon and dismiss this companion", 1, true)
          or left:find("teach.*companion")
          or left:find("mount", 1, true)
        then
          addTypeCandidate(values, seen, "MOUNTS")
        end
        if left:find("battle pet", 1, true)
          or left:find("pet", 1, true)
        then
          addTypeCandidate(values, seen, "PETS")
        end
      end
    end
  end

  addTypeCandidate(values, seen, responseType)
  if type(responseType) == "string" then
    addTypeCandidate(values, seen, string.upper(responseType))
    addTypeCandidate(values, seen, string.lower(responseType))
  end

  local targetItem = tonumber(itemID)
  local hasInstantItemMetadata = false
  if targetItem and type(C_Item) == "table" and type(C_Item.GetItemInfoInstant) == "function" then
    local _, itemClassName, itemSubClassName, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(targetItem)
    hasInstantItemMetadata = tonumber(classID) ~= nil
    addTypeCandidate(values, seen, equipLoc)
    addTypeCandidate(values, seen, itemClassName)
    addTypeCandidate(values, seen, itemSubClassName)
    addTypeCandidate(values, seen, classID and ("CLASS_" .. tostring(classID)) or nil)
    addTypeCandidate(values, seen, subClassID and ("SUBCLASS_" .. tostring(subClassID)) or nil)

    if tonumber(classID) == 9 then
      addTypeCandidate(values, seen, "RECIPE")
      addTypeCandidate(values, seen, "Recipe")
      addTypeCandidate(values, seen, "recipe")
      addTypeCandidate(values, seen, "RECETTE")
      addTypeCandidate(values, seen, "Recette")
      addTypeCandidate(values, seen, "recette")
    end

    local isKnownTierSetToken = targetItem and type(_G.RCTokenTable) == "table"
      and _G.RCTokenTable[targetItem] ~= nil
    if tonumber(classID) == itemEnumValue("ItemClass", "Miscellaneous", 15) and not isKnownTierSetToken then
      if tonumber(subClassID) == itemEnumValue("ItemMiscellaneousSubclass", "CompanionPet", 2) then
        addTypeCandidate(values, seen, "PETS")
      elseif tonumber(subClassID) == itemEnumValue("ItemMiscellaneousSubclass", "Mount", 5) then
        addTypeCandidate(values, seen, "MOUNTS")
      end
    end

    if tonumber(classID) == itemEnumValue("ItemClass", "Battlepet", 17) then
      addTypeCandidate(values, seen, "PET")
      addTypeCandidate(values, seen, "PETS")
      addTypeCandidate(values, seen, "Pet")
      addTypeCandidate(values, seen, "Pets")
      addTypeCandidate(values, seen, "pet")
      addTypeCandidate(values, seen, "pets")
      addTypeCandidate(values, seen, "FAMILIER")
      addTypeCandidate(values, seen, "FAMILIERS")
      addTypeCandidate(values, seen, "familier")
      addTypeCandidate(values, seen, "familiers")
    end

    if tonumber(classID) == itemEnumValue("ItemClass", "Armor", 4)
      and tonumber(subClassID) == itemEnumValue("ItemArmorSubclass", "Cosmetic", 5)
    then
      addTypeCandidate(values, seen, "COSMETIC")
    end
    if tonumber(classID) == itemEnumValue("ItemClass", "Housing", 20)
      and tonumber(subClassID) == itemEnumValue("ItemHousingSubclass", "Decor", 0)
    then
      addTypeCandidate(values, seen, "DECOR")
    end

    local classLower = string.lower(tostring(itemClassName or ""))
    local subclassLower = string.lower(tostring(itemSubClassName or ""))
    -- Retail exposes Curios as Context Tokens. Use the stable numeric item
    -- class/subclass pair as well as localized names so French and other
    -- clients classify the item identically.
    if (tonumber(classID) == 5 and tonumber(subClassID) == 2)
      or classLower:find("context token", 1, true)
      or subclassLower:find("context token", 1, true)
    then
      addTypeCandidate(values, seen, "TOKEN")
    end

    -- RCLootCouncil's token table is the authoritative class-token list when
    -- it is available. This covers tier tokens whose localized tooltip text
    -- is not available yet or differs between clients.
    if targetItem and type(_G.RCTokenTable) == "table" and _G.RCTokenTable[targetItem] then
      addTypeCandidate(values, seen, "TOKEN_SET")
    end
    if classLower:find("decor", 1, true)
      or subclassLower:find("decor", 1, true)
      or classLower:find("housing", 1, true)
      or subclassLower:find("housing", 1, true)
    then
      addTypeCandidate(values, seen, "DECOR")
      addTypeCandidate(values, seen, "Decor")
      addTypeCandidate(values, seen, "decor")
    end
    if classLower:find("cosmetic", 1, true) or subclassLower:find("cosmetic", 1, true) then
      addTypeCandidate(values, seen, "COSMETIC")
    end
    if classLower:find("mount", 1, true) or subclassLower:find("mount", 1, true) then
      addTypeCandidate(values, seen, "MOUNTS")
    end
    if classLower:find("pet", 1, true) or subclassLower:find("pet", 1, true) then
      addTypeCandidate(values, seen, "PETS")
    end

    -- Equipment-slot groups are compatibility routing hints, not separate
    -- Dibs families. Give ordinary weapons, armor and other unclassified
    -- tradeable loot the configurable OTHER family so the Standard loot
    -- preset actually covers normal gear while a slot-specific rule can still
    -- override it when a guild needs one.
    local hasSemanticFamily = false
    for _, candidate in ipairs(values) do
      local canonical = canonicalPolicyKey(candidate)
      if canonical == "TOKEN" or canonical == "TOKEN_SET"
        or canonical == "MOUNTS" or canonical == "PETS"
        or canonical == "RECIPE" or canonical == "DECOR"
        or canonical == "OTHER" or canonical == "COSMETIC"
      then
        hasSemanticFamily = true
        break
      end
    end
    if not hasSemanticFamily then
      addTypeCandidate(values, seen, "OTHER")
    end
  end

  if targetItem and type(C_MountJournal) == "table" and type(C_MountJournal.GetMountFromItem) == "function" then
    local ok, mountID = pcall(C_MountJournal.GetMountFromItem, targetItem)
    if ok and tonumber(mountID) and tonumber(mountID) > 0 then
      addTypeCandidate(values, seen, "MOUNT")
      addTypeCandidate(values, seen, "MOUNTS")
      addTypeCandidate(values, seen, "Mount")
      addTypeCandidate(values, seen, "Mounts")
      addTypeCandidate(values, seen, "mount")
      addTypeCandidate(values, seen, "mounts")
    end
  end

  addFromTooltip(targetItem)

  addTypeCandidate(values, seen, "default")
  return values, hasInstantItemMetadata
end

local PRIORITY_CATEGORY_KEYS = {
  MOUNTS = true,
  PETS = true,
  DECOR = true,
  TOKEN = true,
  TOKEN_SET = true,
  RECIPE = true,
  OTHER = true,
}

local PRIORITY_CATEGORY_ORDER = {
  "TOKEN",
  "TOKEN_SET",
  "MOUNTS",
  "PETS",
  "RECIPE",
  "DECOR",
  "OTHER",
}

-- Public semantic mapping for other Dibs services. Equipment slots remain
-- compatibility hints; protected-loot policy consumes only these families.
function Dibs.RCLootCouncil.GetItemSemanticFamilies(itemID, responseType)
  local surfaces = itemDataSurfaceFingerprint()
  local cacheKey = tostring(itemID or "0") .. "|" .. tostring(responseType or "default")
  local now = nowSeconds()
  local cached = itemSemanticFamiliesCache[cacheKey]
  if cached and (now - (cached.at or 0)) <= ITEM_SEMANTIC_FAMILY_CACHE_TTL
    and itemDataSurfaceMatches(cached, surfaces)
  then
    return copyStringList(cached.families)
  end

  local candidates, hasInstantItemMetadata = collectItemTypeCandidates(itemID, responseType)
  local result, seen = {}, {}
  for _, candidate in ipairs(candidates) do
    local key = canonicalPolicyKey(candidate)
    if key == "CATALYST" or key == "CATALYST_ITEMS" then key = "CATALYST" end
    if key == "COSMETIC" or key == "COSMETIC_ITEMS" then key = "COSMETIC" end
    if key == "TOKEN" or key == "TOKEN_SET" or key == "MOUNTS" or key == "PETS"
      or key == "RECIPE" or key == "DECOR" or key == "OTHER" or key == "CATALYST"
      or key == "COSMETIC"
    then
      if not seen[key] then seen[key] = true; table.insert(result, key) end
    end
  end
  if #result > 0 and hasInstantItemMetadata == true then
    surfaces.at = now
    surfaces.families = result
    rememberItemSemanticFamilies(cacheKey, surfaces)
    return copyStringList(result)
  end
  return result
end

function Dibs.RCLootCouncil.GetItemSemanticFamily(itemID, responseType)
  local families = Dibs.RCLootCouncil.GetItemSemanticFamilies(itemID, responseType)
  for _, key in ipairs({ "CATALYST", "COSMETIC", "TOKEN", "TOKEN_SET", "MOUNTS", "PETS", "RECIPE", "DECOR", "OTHER" }) do
    for _, family in ipairs(families) do
      if family == key then return family end
    end
  end
  return nil
end

local function resolvePriorityCategoryRule(rules, candidates)
  local present = {}
  for _, candidate in ipairs(candidates or {}) do
    local canonical = canonicalPolicyKey(candidate)
    if PRIORITY_CATEGORY_KEYS[canonical] then
      present[canonical] = true
    end
  end
  for _, category in ipairs(PRIORITY_CATEGORY_ORDER) do
    if present[category] then
      local value = readRuleValueCaseInsensitive(rules, category)
      if value ~= nil then
        return value == true, true
      end
    end
  end
  return nil, false
end

---@param itemID integer Item identifier.
---@param responseType string|nil RCLootCouncil response label.
---@param options table|nil Context such as difficulty and semantic family.
---@return boolean allowed
---@return string|nil reasonCode
function Dibs.RCLootCouncil.IsItemDibTypeAllowed(itemID, responseType, options)
  options = type(options) == "table" and options or {}
  local strictWhitelist = options.strictWhitelist == true
  local cacheKey = tostring(itemID or "0") .. "|" .. tostring(responseType or "default") .. "|" .. tostring(strictWhitelist) .. "|" .. tostring(typePolicyRevision)
  local now = nowSeconds()
  local surfaces = itemDataSurfaceFingerprint()
  local cached = typeAllowanceCache[cacheKey]
  -- Strict projection is consumed by searchable UI surfaces. Re-evaluate it
  -- every time so a Loot Rules change or a refreshed module state cannot leave
  -- stale candidates visible.
  if not strictWhitelist and cached and (now - (cached.at or 0)) <= TYPE_ALLOWANCE_CACHE_TTL
    and itemDataSurfaceMatches(cached, surfaces) then
    return cached.value == true
  end

  local candidates, hasInstantItemMetadata = collectItemTypeCandidates(itemID, responseType)
  -- Verdicts derived from unresolved item metadata come from an incomplete
  -- candidate list; persisting them would freeze a wrong classification for the
  -- full TTL. Strict-mode verdicts are never read back, so storing them would
  -- only consume bounded cache capacity.
  local function verdict(value)
    if not strictWhitelist and hasInstantItemMetadata == true then
      surfaces.at = now
      surfaces.value = value == true
      rememberTypeAllowance(cacheKey, surfaces)
    end
    return value
  end

  for _, candidate in ipairs(candidates) do
    if isCosmeticNonDibType(candidate) then
      return verdict(false)
    end
  end
  local hasProgressionToken = false
  for _, candidate in ipairs(candidates) do
    local canonical = canonicalPolicyKey(candidate)
    if canonical == "TOKEN" or canonical == "TOKEN_SET" then
      hasProgressionToken = true
      break
    end
  end
  for _, candidate in ipairs(candidates) do
    -- Some RCLootCouncil releases use the label `CATALYST` for the broader
    -- button group. Keep that path available only when stable item metadata
    -- already classified the item as a Curio or Tier Set token; a personal
    -- Catalyst item never receives either progression candidate.
    if isPersonalNonDibType(candidate) and not hasProgressionToken then
      return verdict(false)
    end
    -- RCLootCouncil's Catalyst Items button set is broader than the personal
    -- Catalyst resource: Context-token Curios and class Tier Set tokens may be
    -- assigned to that set. Let their semantic candidates win, but fail closed
    -- when the item has no recognised progression token family.
    if isCatalystButtonSetType(candidate) and not hasProgressionToken then
      return verdict(false)
    end
  end
  local rules, policyConfigured = getActiveTypePolicyRules()

  local priorityDecision, hasPriorityRule = resolvePriorityCategoryRule(rules, candidates)
  if hasPriorityRule then
    return verdict(priorityDecision == true)
  end

  if strictWhitelist and not policyConfigured then
    return verdict(true)
  end

  local explicitTrue = false
  local explicitFalse = false

  for _, key in ipairs(candidates) do
    if strictWhitelist and normalizeKey(key) == "default" then
      -- In strict mode, unknown items should not be allowed by default fallback.
    else
      local value = readRuleValueCaseInsensitive(rules, key)
      if value ~= nil then
        if value == true then
          explicitTrue = true
        else
          explicitFalse = true
        end
      end
    end
  end

  if explicitTrue then
    return verdict(true)
  end
  if explicitFalse then
    return verdict(false)
  end

  if strictWhitelist then
    return verdict(false)
  end

  local hasExplicitRule = false
  for _, key in ipairs(candidates) do
    if readRuleValueCaseInsensitive(rules, key) ~= nil then
      hasExplicitRule = true
      if readRuleValueCaseInsensitive(rules, key) == true then
        return verdict(true)
      end
    end
  end

  if hasExplicitRule then
    return verdict(false)
  end

  for _, key in ipairs(candidates) do
    if Dibs.RCLootCouncil.IsDibEnabledForType(key) then
      return verdict(true)
    end
  end

  local fallback = Dibs.RCLootCouncil.IsDibEnabledForType("default")
  return verdict(fallback)
end

local FORCED_DIB_BUTTON_INDEX = 1
local FORCED_DIB_TEXT = "Dib"
local FORCED_DIB_WHISPER_KEY = "dib"
local FORCED_DIB_COLOR = { 0.15, 0.85, 1, 1 }
local FORCED_DIB_SORT = 1
local FORCED_DIB_MAX_BUTTONS = 10

local function getRCMLModule(rc)
  if type(rc) ~= "table" or type(rc.GetModule) ~= "function" then return nil end
  local ok, ml = pcall(rc.GetModule, rc, "RCLootCouncilML", true)
  if ok and type(ml) == "table" then
    return ml
  end
  return nil
end

local function collectRCDBs(rc)
  local list = {}
  local seen = {}

  local function add(candidate)
    if type(candidate) ~= "table" then return end
    if seen[candidate] then return end
    seen[candidate] = true
    table.insert(list, candidate)
  end

  local function addContainer(candidate)
    if type(candidate) ~= "table" then return end
    if type(candidate.profile) == "table" then
      add(candidate.profile)
    end
    -- Older forks expose the active profile directly on `db` or `profile`.
    if candidate.buttons ~= nil or candidate.responses ~= nil or candidate.enabledButtons ~= nil then
      add(candidate)
    end
  end

  local ml = getRCMLModule(rc)
  if ml then
    addContainer(ml.db)
    addContainer(ml.profile)
    for _, methodName in ipairs({ "Getdb", "GetDB" }) do
      if type(ml[methodName]) == "function" then
        local ok, db = pcall(ml[methodName], ml)
        if ok then addContainer(db) end
      end
    end
  end

  if type(rc) == "table" then
    for _, methodName in ipairs({ "Getdb", "GetDB" }) do
      if type(rc[methodName]) == "function" then
        local ok, db = pcall(rc[methodName], rc)
        if ok then addContainer(db) end
      end
    end
    addContainer(rc.db)
    addContainer(rc.profile)
  end

  if type(rc) == "table" and type(rc.mldb) == "table" then
    addContainer(rc.mldb)
  end

  return list
end

local function collectRCOptionTables(rc)
  local list = {}
  local seen = {}
  local function add(candidate)
    if type(candidate) ~= "table" then return end
    if seen[candidate] then return end
    seen[candidate] = true
    table.insert(list, candidate)
  end

  if type(rc) == "table" and type(rc.options) == "table" then
    add(rc.options)
  end
  local ml = getRCMLModule(rc)
  if ml and type(ml.options) == "table" then
    add(ml.options)
  end
  return list
end

local function sameColor(color, expected)
  expected = expected or FORCED_DIB_COLOR
  return type(color) == "table"
    and tonumber(color[1]) == expected[1]
    and tonumber(color[2]) == expected[2]
    and tonumber(color[3]) == expected[3]
    and tonumber(color[4]) == (expected[4] or 1)
end

local function isDibLabel(value)
  local label = normalizeButtonLabel(value)
  -- Accept the canonical response with harmless display punctuation (for
  -- example "[DIB]") while rejecting descriptive or mixed responses that
  -- could be mistaken for an explicit DIB decision.
  label = label:gsub("^[%p%s]+", ""):gsub("[%p%s]+$", "")
  return label == "DIB" or label == "DIBS"
end

local function responseFieldValues(value)
  if type(value) ~= "table" then return { value } end
  local values = {}
  for _, key in ipairs({ "text", "responseText", "response", "name", "label", "value" }) do
    if value[key] ~= nil then table.insert(values, value[key]) end
  end
  return values
end

local function normalizeDibResponse(value, rc, responseType)
  local candidate = value
  if (type(candidate) == "number" or (type(candidate) == "string" and candidate:match("^%s*%d+%s*$")))
    and type(rc) == "table" and type(rc.GetResponse) == "function" then
    local ok, response = pcall(rc.GetResponse, rc, responseType or "default", tonumber(candidate))
    if ok then candidate = response end
  end

  local found = nil
  local values = responseFieldValues(candidate)
  for _, item in ipairs(values) do
    if isDibLabel(item) then
      if found and found ~= "DIB" then return nil, "AMBIGUOUS_RESPONSE" end
      found = "DIB"
    elseif type(item) == "string" and normalizeButtonLabel(item) ~= "" then
      if found then return nil, "AMBIGUOUS_RESPONSE" end
      found = false
    end
  end
  if found == "DIB" then return "DIB" end
  if found == false then return nil, "NON_DIB_RESPONSE" end
  return nil, "EMPTY_RESPONSE"
end

---@param value string|nil Raw RC response label.
---@param responseType string|nil Fallback response type.
---@return string|nil normalized Canonical Dibs response or nil.
function Dibs.RCLootCouncil.NormalizeDibResponse(value, responseType)
  return normalizeDibResponse(value, getRC(), responseType)
end

function Dibs.RCLootCouncil.IsDibResponse(value)
  local normalized = normalizeDibResponse(value, nil)
  return normalized == "DIB"
end

local function removeArrayIndex(list, index)
  if type(list) ~= "table" or type(index) ~= "number" then return end
  for i = index, #list - 1 do
    list[i] = list[i + 1]
  end
  list[#list] = nil
end

local function insertAtFront(list, value)
  if type(list) ~= "table" then return end
  for i = #list, 1, -1 do
    list[i + 1] = list[i]
  end
  list[1] = value
end

local function trimArrayToCount(list, count)
  if type(list) ~= "table" then return end
  while #list > count do
    list[#list] = nil
  end
end

local function findDibButtonIndex(buttons, activeCount)
  if type(buttons) ~= "table" then return nil end
  local count = tonumber(activeCount) or math.max(#buttons, tonumber(buttons.numButtons) or 0)
  for index = 1, count do
    local button = buttons[index]
    if type(button) == "table" and (button.dibsLocked == true or isDibLabel(button.text)) then
      return index
    end
  end
  return nil
end

local function findDibResponseIndex(responses, activeCount)
  if type(responses) ~= "table" then return nil end
  local count = tonumber(activeCount) or math.max(#responses, tonumber(responses.numButtons) or 0)
  for index = 1, count do
    local response = responses[index]
    if type(response) == "table" and isDibLabel(response.text) then
      return index
    end
  end
  return nil
end

local function ensureForcedDibForSet(buttons, responses, maxButtons, responseType)
  local template = Dibs.RCLootCouncil.GetDibButtonTemplate and Dibs.RCLootCouncil.GetDibButtonTemplate(responseType) or {
    text = FORCED_DIB_TEXT, whisperKey = FORCED_DIB_WHISPER_KEY, color = FORCED_DIB_COLOR, requireNotes = false,
  }
  if type(buttons) ~= "table" or type(responses) ~= "table" then return false end
  local changed = false
  -- RCLootCouncil keeps default entries for all maxButtons slots even when
  -- only the first few are active. Use numButtons as the active count so those
  -- inactive defaults do not falsely report a full configuration.
  maxButtons = math.max(1, math.min(FORCED_DIB_MAX_BUTTONS, math.floor(tonumber(maxButtons) or FORCED_DIB_MAX_BUTTONS)))
  local configuredCount = tonumber(buttons.numButtons)
  if configuredCount == nil then
    configuredCount = math.max(#buttons, #responses)
  end
  configuredCount = math.max(0, math.min(maxButtons, math.floor(configuredCount)))
  -- SavedVariables are user-editable and may contain a stale or corrupted
  -- button count. Bound it before iterating so malformed data cannot make the
  -- adapter spend unbounded time allocating response entries.
  if tonumber(buttons.numButtons) ~= configuredCount then
    buttons.numButtons = configuredCount
    changed = true
  end

  -- A newly enabled additional set can have only its `enabledButtons` marker.
  -- Populate the active prefix before the DIB insertion so RCLootCouncil's
  -- dynamic options builder can safely read every parallel entry.
  for index = 1, configuredCount do
    if type(buttons[index]) ~= "table" then
      buttons[index] = { text = "Button " .. tostring(index), whisperKey = tostring(index) }
      changed = true
    end
    if type(responses[index]) ~= "table" then
      responses[index] = {
        text = buttons[index].text or ("Button " .. tostring(index)),
        color = { 0.7, 0.7, 0.7, 1 },
        sort = index,
      }
      changed = true
    end
  end

  -- Buttons and responses are parallel arrays. Move the pair together so an
  -- existing response can never be associated with the wrong button.
  local existingIndex = findDibButtonIndex(buttons, configuredCount)
    or findDibResponseIndex(responses, configuredCount)
  if existingIndex and existingIndex ~= FORCED_DIB_BUTTON_INDEX then
    local existingButton = buttons[existingIndex]
    local existingResponse = responses[existingIndex]
    removeArrayIndex(buttons, existingIndex)
    removeArrayIndex(responses, existingIndex)
    if existingButton ~= nil then insertAtFront(buttons, existingButton) end
    if existingResponse ~= nil then insertAtFront(responses, existingResponse) end
    changed = true
  elseif not existingIndex then
    -- Never overwrite a user response just to make room for DIB. RCLootCouncil
    -- exposes maxButtons (normally 10); when that limit is full, the runtime
    -- button remains the safe fallback and the user's configured responses are
    -- left untouched.
    if configuredCount >= maxButtons then return false, "DIB_BUTTON_CAPACITY" end
    buttons.numButtons = configuredCount + 1
    configuredCount = configuredCount + 1
    insertAtFront(buttons, {})
    insertAtFront(responses, {})
    -- Keep the inactive default tail bounded by RCLootCouncil's own limit;
    -- all active entries are before this boundary and remain intact.
    trimArrayToCount(buttons, maxButtons)
    trimArrayToCount(responses, maxButtons)
    changed = true
  end

  local button = buttons[FORCED_DIB_BUTTON_INDEX]
  if type(button) ~= "table" then
    button = {}
    insertAtFront(buttons, button)
    changed = true
  end
  if button.text ~= template.text then
    button.text = template.text
    changed = true
  end
  if button.whisperKey ~= template.whisperKey then
    button.whisperKey = template.whisperKey
    changed = true
  end
  if button.requireNotes ~= template.requireNotes then
    button.requireNotes = template.requireNotes
    changed = true
  end
  if button.dibsLocked ~= true then
    button.dibsLocked = true
    changed = true
  end

  local response = responses[FORCED_DIB_BUTTON_INDEX]
  if type(response) ~= "table" then
    response = {}
    insertAtFront(responses, response)
    changed = true
  end
  if response.text ~= template.text then
    response.text = template.text
    changed = true
  end
  local templateColor = template.color or FORCED_DIB_COLOR
  if not sameColor(response.color, templateColor) then
    response.color = { templateColor[1], templateColor[2], templateColor[3], templateColor[4] or 1 }
    changed = true
  end
  if tonumber(response.sort) ~= FORCED_DIB_SORT then
    response.sort = FORCED_DIB_SORT
    changed = true
  end

  -- RCLootCouncil reads the indexed response array. A keyed `responses.DIB`
  -- entry is not part of its schema and makes the additional-button discovery
  -- code treat DIB as a loot slot, so remove the legacy projection if present.
  -- AceDB wildcard defaults can make `responses.DIB` look present through a
  -- metatable even when no raw legacy entry exists.  Use rawget so the
  -- cleanup is idempotent; otherwise every watcher pass would report a
  -- change, notify AceConfig, and reset the Settings scroll position.
  if rawget(responses, "DIB") ~= nil then
    responses.DIB = nil
    changed = true
  end

  local buttonCount = tonumber(buttons.numButtons) or 0
  if buttonCount < configuredCount then
    buttons.numButtons = configuredCount
    changed = true
  elseif buttonCount < FORCED_DIB_BUTTON_INDEX then
    buttons.numButtons = FORCED_DIB_BUTTON_INDEX
    changed = true
  end

  -- RCLootCouncil treats response sort as the stable array order. Keep the
  -- surviving active responses ordered after moving/inserting DIB.
  for index = 1, configuredCount do
    if type(responses[index]) == "table" and tonumber(responses[index].sort) ~= index then
      responses[index].sort = index
      changed = true
    end
  end

  return changed, nil
end

local removeDibFromSet

local function ensureForcedDibConfigForDB(db)
  if type(db) ~= "table" then return false end

  db.buttons = db.buttons or {}
  db.responses = db.responses or {}
  db.buttons.default = db.buttons.default or {}
  db.responses.default = db.responses.default or {}

  local changed = false
  local maxButtons = math.max(1, math.min(FORCED_DIB_MAX_BUTTONS, math.floor(tonumber(db.maxButtons) or FORCED_DIB_MAX_BUTTONS)))

  if Dibs.RCLootCouncil.IsRCButtonEnabledForType("default") then
    if ensureForcedDibForSet(db.buttons.default, db.responses.default, maxButtons, "default") then
      changed = true
    end
  elseif removeDibFromSet(db.buttons.default, db.responses.default) then
    changed = true
  end

  -- Additional button sets are enabled through `enabledButtons` and may be
  -- created lazily by RCLootCouncil's options page. Walk the union of all
  -- three registries so a newly enabled slot receives a complete pair of
  -- arrays even when one side has not been initialized yet.
  local typeKeys = {}
  local function collectTypeKeys(source, onlyEnabled)
    if type(source) ~= "table" then return end
    for typeKey, value in pairs(source) do
      if type(typeKey) == "string"
        and typeKey ~= "default"
        and typeKey ~= "*"
        and typeKey ~= "**"
        and (not onlyEnabled or value == true)
      then
        typeKeys[typeKey] = true
      end
    end
  end
  collectTypeKeys(db.enabledButtons, true)
  collectTypeKeys(db.buttons, false)
  collectTypeKeys(db.responses, false)

  for typeKey in pairs(typeKeys) do
    local typeButtons = db.buttons[typeKey]
    local typeResponses = db.responses[typeKey]
    local dibsEnabled = Dibs.RCLootCouncil.IsDibEnabledForType(typeKey) == true
    local rcButtonEnabled = Dibs.RCLootCouncil.IsRCButtonEnabledForType(typeKey)
    if isPersonalOrCosmeticNonDibType(typeKey) or not dibsEnabled or not rcButtonEnabled then
      -- Do not create or retain an adapter-owned DIB response in a personal
      -- or permanently prohibited category, or where policy disables Dibs.
      if removeDibFromSet(typeButtons, typeResponses) then
        changed = true
      end
    else
      if type(typeButtons) ~= "table" then
        typeButtons = {}
        db.buttons[typeKey] = typeButtons
      end
      if type(typeResponses) ~= "table" then
        typeResponses = {}
        db.responses[typeKey] = typeResponses
      end
      if tonumber(typeButtons.numButtons) == nil then
        local existingEntries = math.max(#typeButtons, #typeResponses)
        local defaultCount = tonumber(db.buttons.default.numButtons) or 1
        -- A newly enabled set should have the same final active count as the
        -- default set. Reserve one slot for the DIB that is added below.
        typeButtons.numButtons = existingEntries > 0
          and existingEntries
          or math.max(0, defaultCount - 1)
        changed = true
      end
      if ensureForcedDibForSet(typeButtons, typeResponses, maxButtons, typeKey) then
        changed = true
      end
    end
  end

  return changed
end

local function alwaysDisabled()
  return true
end

local FORCED_DIB_OPTION_KEYS = {
  "button1", "picker1", "text1", "requireNotes1", "move_up1", "move_down1",
}

local function forceDisableOption(option)
  if type(option) ~= "table" then return false end
  -- The options lock is checked by the lifecycle watcher.  Do not allocate a
  -- new closure on every pass: that retained one closure per option and made
  -- the addon grow continuously while the game was running.
  if option.__dibsForcedDisabled == true and option.disabled == alwaysDisabled then
    return false
  end
  option.disabled = alwaysDisabled
  option.__dibsForcedDisabled = true
  return true
end

local function lockButtonOptionArgs(args, index)
  if type(args) ~= "table" then return false end
  local changed = false
  local keys = index == FORCED_DIB_BUTTON_INDEX and FORCED_DIB_OPTION_KEYS or {
    "button" .. tostring(index),
    "picker" .. tostring(index),
    "text" .. tostring(index),
    "requireNotes" .. tostring(index),
    "move_up" .. tostring(index),
    "move_down" .. tostring(index),
  }
  for _, key in ipairs(keys) do
    if forceDisableOption(args[key]) then
      changed = true
    end
  end
  return changed
end

local function lockForcedDibOptionsForTable(options)
  if type(options) ~= "table" or type(options.args) ~= "table" then return false end
  local changed = false
  local mlSettings = options.args.mlSettings
  local buttonsTab = mlSettings and mlSettings.args and mlSettings.args.buttonsTab
  local buttonsArgs = buttonsTab and buttonsTab.args

  local buttonOptions = buttonsArgs and buttonsArgs.buttonOptions
  if buttonOptions and type(buttonOptions.args) == "table" then
    if lockButtonOptionArgs(buttonOptions.args, FORCED_DIB_BUTTON_INDEX) then
      changed = true
    end
  end

  if type(buttonsArgs) == "table" then
    for groupKey, groupOption in pairs(buttonsArgs) do
      if type(groupKey) == "string"
        and groupKey ~= "buttonOptions"
        and groupKey ~= "moreButtons"
        and groupKey ~= "timeoutOptions"
        and groupKey ~= "responseFromChat"
        and groupKey ~= "reset"
        and groupKey ~= "optionsDesc"
        and not isPersonalOrCosmeticNonDibType(groupKey)
        and type(groupOption) == "table"
        and type(groupOption.args) == "table"
      then
        if lockButtonOptionArgs(groupOption.args, FORCED_DIB_BUTTON_INDEX) then
          changed = true
        end
      end
    end
  end

  local responseFromChat = buttonsArgs and buttonsArgs.responseFromChat
  if responseFromChat and type(responseFromChat.args) == "table" then
    if forceDisableOption(responseFromChat.args["whisperKey" .. tostring(FORCED_DIB_BUTTON_INDEX)]) then
      changed = true
    end
  end

  return changed
end

local function ensureForcedDibOptionsLock(rc)
  local changed = false
  for _, options in ipairs(collectRCOptionTables(rc)) do
    if lockForcedDibOptionsForTable(options) then
      changed = true
    end
  end
  return changed
end

local ensureForcedDibConfig
local deferForcedDibRefresh

local function notifyForcedDibConfigChanged(rc)
  local changedKeys = { buttons = true, responses = true }
  local ml = getRCMLModule(rc)
  -- Prefer the core method: it broadcasts the change to the ML module after
  -- it is enabled. Calling ML:ConfigTableChanged directly during startup can
  -- run UpdateMLdb before its runtime state exists.
  local owner = type(rc.ConfigTableChanged) == "function" and rc or ml
  if type(owner) == "table" and type(owner.ConfigTableChanged) == "function" then
    pcall(owner.ConfigTableChanged, owner, changedKeys)
    return true
  end
  return false
end

local function canNotifyForcedDibConfigChanged(rc)
  if type(rc) == "table" and type(rc.ConfigTableChanged) == "function" then return true end
  local ml = getRCMLModule(rc)
  return type(ml) == "table" and type(ml.ConfigTableChanged) == "function"
end

function Dibs.RCLootCouncil.ApplyButtonTemplate(buttonSetKey, template, responseType, includeDib)
  if type(buttonSetKey) ~= "string" or buttonSetKey == "" or type(template) ~= "table"
    or type(template.buttons) ~= "table" then
    return false, "INVALID_BUTTON_TEMPLATE"
  end
  local requestedCount = tonumber(template.count) or #template.buttons
  requestedCount = math.max(1, math.min(FORCED_DIB_MAX_BUTTONS, math.floor(requestedCount)))
  if #template.buttons < requestedCount then return false, "INCOMPLETE_BUTTON_TEMPLATE" end
  local normalizedButtons = {}
  for index = 1, requestedCount do
    local source = template.buttons[index]
    if type(source) ~= "table" then return false, "INVALID_BUTTON_TEMPLATE" end
    local label = tostring(source.text or ""):match("^%s*(.-)%s*$")
    local responseText = tostring(source.response or ""):match("^%s*(.-)%s*$")
    if label == "" or responseText == "" then return false, "INVALID_BUTTON_TEMPLATE" end
    local color = type(source.color) == "table" and source.color or { 1, 1, 1, 1 }
    normalizedButtons[index] = {
      text = label,
      response = responseText,
      whisperKey = tostring(source.whisperKey or label):lower(),
      requireNotes = source.requireNotes == true,
      color = {
        tonumber(color[1]) or 1, tonumber(color[2]) or 1,
        tonumber(color[3]) or 1, tonumber(color[4]) or 1,
      },
    }
  end

  local rc = getRC()
  if type(rc) ~= "table" then return false, "RC_INSTANCE_UNAVAILABLE" end
  if not canNotifyForcedDibConfigChanged(rc) then return false, "RC_BUTTON_CONFIG_UNSUPPORTED" end
  if isCosmeticNonDibType(buttonSetKey) or isCosmeticNonDibType(responseType) then
    includeDib = false
  end
  local profiles = collectRCDBs(rc)
  if #profiles == 0 then return false, "RC_BUTTON_CONFIG_UNSUPPORTED" end

  local dibCount = includeDib == true and 1 or 0
  for _, profile in ipairs(profiles) do
    if type(profile.buttons) ~= "table" or type(profile.responses) ~= "table"
      or (profile.enabledButtons ~= nil and type(profile.enabledButtons) ~= "table") then
      return false, "RC_BUTTON_CONFIG_UNSUPPORTED"
    end
    local maxButtons = math.max(1, math.min(FORCED_DIB_MAX_BUTTONS,
      math.floor(tonumber(profile.maxButtons) or FORCED_DIB_MAX_BUTTONS)))
    if math.min(requestedCount, maxButtons - dibCount) < 1 then return false, "RC_BUTTON_CAPACITY" end
  end

  local changed = false
  local updatedProfiles = 0
  local appliedCount = 0
  for _, profile in ipairs(profiles) do
    do
      local maxButtons = math.max(1, math.min(FORCED_DIB_MAX_BUTTONS,
        math.floor(tonumber(profile.maxButtons) or FORCED_DIB_MAX_BUTTONS)))
      local buttonCount = math.min(requestedCount, maxButtons - dibCount)

      local buttons = profile.buttons[buttonSetKey]
      local responses = profile.responses[buttonSetKey]
      if type(buttons) ~= "table" then buttons = {}; profile.buttons[buttonSetKey] = buttons end
      if type(responses) ~= "table" then responses = {}; profile.responses[buttonSetKey] = responses end
      if buttonSetKey ~= "default" then
        profile.enabledButtons = profile.enabledButtons or {}
        profile.enabledButtons[buttonSetKey] = true
      end

      local outputIndex = 1
      if dibCount == 1 then
        local dib = Dibs.RCLootCouncil.GetDibButtonTemplate(responseType)
        buttons[outputIndex] = {
          text = dib.text, whisperKey = dib.whisperKey, requireNotes = dib.requireNotes, dibsLocked = true,
        }
        responses[outputIndex] = {
          text = dib.text,
          color = { dib.color[1], dib.color[2], dib.color[3], dib.color[4] or 1 },
          sort = outputIndex,
        }
        outputIndex = outputIndex + 1
      end

      for index = 1, buttonCount do
        local source = normalizedButtons[index]
        local targetIndex = outputIndex
        buttons[targetIndex] = {
          text = source.text,
          whisperKey = source.whisperKey,
          requireNotes = source.requireNotes == true,
        }
        responses[targetIndex] = {
          text = source.response,
          color = { source.color[1], source.color[2], source.color[3], source.color[4] },
          sort = targetIndex,
        }
        outputIndex = outputIndex + 1
      end

      local activeCount = buttonCount + dibCount
      trimArrayToCount(buttons, activeCount)
      trimArrayToCount(responses, activeCount)
      buttons.numButtons = activeCount
      responses.numButtons = activeCount
      updatedProfiles = updatedProfiles + 1
      appliedCount = math.max(appliedCount, buttonCount)
      changed = true
    end
  end

  if updatedProfiles == 0 then return false, "RC_BUTTON_CONFIG_UNSUPPORTED" end
  notifyForcedDibConfigChanged(rc)
  return true, {
    changed = changed,
    updatedProfiles = updatedProfiles,
    buttonCount = appliedCount,
    dibIncluded = includeDib == true,
    truncated = appliedCount < requestedCount,
  }
end

function Dibs.RCLootCouncil.ApplyButtonTemplatePlan(plan)
  if type(plan) ~= "table" or #plan == 0 then return false, "INVALID_BUTTON_TEMPLATE_PLAN" end
  local rc = getRC()
  if type(rc) ~= "table" then return false, "RC_INSTANCE_UNAVAILABLE" end
  local profiles = collectRCDBs(rc)
  if #profiles == 0 then return false, "RC_BUTTON_CONFIG_UNSUPPORTED" end

  local seen = {}
  for _, entry in ipairs(plan) do
    if type(entry) ~= "table" or type(entry.buttonSetKey) ~= "string" or entry.buttonSetKey == ""
      or type(entry.template) ~= "table" or type(entry.template.buttons) ~= "table" then
      return false, "INVALID_BUTTON_TEMPLATE_PLAN"
    end
    if seen[entry.buttonSetKey] then return false, "DUPLICATE_BUTTON_TEMPLATE_TARGET" end
    seen[entry.buttonSetKey] = true
    local count = math.floor(tonumber(entry.template.count) or #entry.template.buttons)
    count = math.max(1, math.min(FORCED_DIB_MAX_BUTTONS, count))
    if #entry.template.buttons < count then return false, "INCOMPLETE_BUTTON_TEMPLATE" end
    for index = 1, count do
      local button = entry.template.buttons[index]
      if type(button) ~= "table"
        or tostring(button.text or ""):match("^%s*(.-)%s*$") == ""
        or tostring(button.response or ""):match("^%s*(.-)%s*$") == "" then
        return false, "INVALID_BUTTON_TEMPLATE"
      end
    end
    for _, profile in ipairs(profiles) do
      if type(profile.buttons) ~= "table" or type(profile.responses) ~= "table"
        or (profile.enabledButtons ~= nil and type(profile.enabledButtons) ~= "table") then
        return false, "RC_BUTTON_CONFIG_UNSUPPORTED"
      end
      local maxButtons = math.max(1, math.min(FORCED_DIB_MAX_BUTTONS,
        math.floor(tonumber(profile.maxButtons) or FORCED_DIB_MAX_BUTTONS)))
      local includeDib = entry.includeDib == true
        and not isCosmeticNonDibType(entry.buttonSetKey)
        and not isCosmeticNonDibType(entry.responseType)
      local dibCount = includeDib and 1 or 0
      if math.min(count, maxButtons - dibCount) < 1 then return false, "RC_BUTTON_CAPACITY" end
    end
  end

  local result = { changed = false, updatedProfiles = 0, buttonCount = 0, appliedSets = #plan, truncatedSets = 0 }
  for _, entry in ipairs(plan) do
    local applied, details = Dibs.RCLootCouncil.ApplyButtonTemplate(
      entry.buttonSetKey, entry.template, entry.responseType, entry.includeDib)
    if not applied then return false, details end
    result.changed = result.changed or details.changed
    result.updatedProfiles = math.max(result.updatedProfiles, details.updatedProfiles)
    result.buttonCount = math.max(result.buttonCount, details.buttonCount)
    if details.truncated then result.truncatedSets = result.truncatedSets + 1 end
  end
  return true, result
end

local function startForcedConfigWatcher()
  if Dibs.RCLootCouncil.configWatcherActive or Dibs.RCLootCouncil.configWatcherStopped then return end
  if not C_Timer or type(C_Timer.After) ~= "function" then return end

  Dibs.RCLootCouncil.configWatcherActive = true
  local attempts = 0
  local maxAttempts = 40
  local function tick()
    if not Dibs.RCLootCouncil.configWatcherActive then
      return
    end
    attempts = attempts + 1
    local rc = getRC()
    if type(rc) == "table" then
      local changed = ensureForcedDibConfig(rc, true)
      if changed then notifyForcedDibConfigChanged(rc) end
      ensureForcedDibOptionsLock(rc)
    end
    if attempts >= maxAttempts then
      Dibs.RCLootCouncil.configWatcherActive = false
      Dibs.RCLootCouncil.configWatcherStopped = true
      return
    end
    C_Timer.After(0.75, tick)
  end
  C_Timer.After(0.75, tick)
end

ensureForcedDibConfig = function(rc, suppressNotify)
  if type(rc) ~= "table" then return false end
  local changed = false
  for _, db in ipairs(collectRCDBs(rc)) do
    if ensureForcedDibConfigForDB(db) then
      changed = true
    end
  end

  if changed then
    -- Keep this bit separate from the RC message.  RCLootCouncil may rebuild
    -- its AceConfig table after the message has fired, so the deferred pass
    -- can request exactly one registry refresh without doing it every tick.
    Dibs.RCLootCouncil.forcedDibOptionsRefreshPending = true
  end

  if changed and not suppressNotify then
    -- ConfigTableChanged expects a table of changed keys. Passing a string
    -- works in neither the core nor ML module (both iterate it with pairs),
    -- which previously made the projection fail silently in the live addon.
    notifyForcedDibConfigChanged(rc)
  end

  return changed
end

local function getProjectionSetStatus(buttons, responses)
  if type(buttons) ~= "table" or type(responses) ~= "table" then
    return nil
  end
  local activeCount = tonumber(buttons.numButtons) or math.max(#buttons, #responses)
  activeCount = math.max(0, math.min(FORCED_DIB_MAX_BUTTONS, math.floor(activeCount)))
  return {
    activeButtons = activeCount,
    buttonDibIndex = findDibButtonIndex(buttons, activeCount),
    responseDibIndex = findDibResponseIndex(responses, activeCount),
    buttonOneText = type(buttons[1]) == "table" and buttons[1].text or nil,
    responseOneText = type(responses[1]) == "table" and responses[1].text or nil,
  }
end

local function getProjectionStatus(rc)
  local status = {
    addonFound = type(rc) == "table",
    profileCount = 0,
    default = nil,
    additional = {},
  }
  if not status.addonFound then return status end

  local function addAdditionalKeys(target, source)
    if type(source) ~= "table" then return end
    for key, value in pairs(source) do
      if type(key) == "string" and key ~= "default" and key ~= "*" and key ~= "**" then
        target[key] = value
      end
    end
  end

  for _, db in ipairs(collectRCDBs(rc)) do
    status.profileCount = status.profileCount + 1
    if not status.default then
      status.default = getProjectionSetStatus(db.buttons and db.buttons.default, db.responses and db.responses.default)
    end
    local keys = {}
    addAdditionalKeys(keys, db.enabledButtons)
    addAdditionalKeys(keys, db.buttons)
    addAdditionalKeys(keys, db.responses)
    for key in pairs(keys) do
      local entry = getProjectionSetStatus(db.buttons and db.buttons[key], db.responses and db.responses[key])
      if not entry and db.enabledButtons and db.enabledButtons[key] == true then
        entry = { activeButtons = 0 }
      end
      if entry then
        entry.enabled = db.enabledButtons and db.enabledButtons[key] == true or false
        status.additional[key] = entry
      end
    end
  end
  return status
end

function Dibs.RCLootCouncil.GetConfigProjectionStatus()
  return getProjectionStatus(getRC())
end

function Dibs.RCLootCouncil.RefreshConfigProjection()
  local rc = getRC()
  if type(rc) ~= "table" then
    return false, "RC_INSTANCE_UNAVAILABLE"
  end
  local changed = ensureForcedDibConfig(rc, false)
  ensureForcedDibOptionsLock(rc)
  deferForcedDibRefresh(rc, true)
  return true, changed == true
end

deferForcedDibRefresh = function(rc, notifyConfig)
  if Dibs.RCLootCouncil.forcedDibRefreshPending then return end
  Dibs.RCLootCouncil.forcedDibRefreshPending = true
  local function refresh()
    Dibs.RCLootCouncil.forcedDibRefreshPending = nil
    local changed = ensureForcedDibConfig(rc, true)
    if changed and notifyConfig ~= false then
      notifyForcedDibConfigChanged(rc)
    end
    ensureForcedDibOptionsLock(rc)
    local pendingOptionsRefresh = Dibs.RCLootCouncil.forcedDibOptionsRefreshPending == true
    Dibs.RCLootCouncil.forcedDibOptionsRefreshPending = nil
    if notifyConfig == false or not pendingOptionsRefresh
      or (type(LibStub) ~= "function" and type(LibStub) ~= "table") then return end
    local okRegistry, registry = pcall(LibStub, "AceConfigRegistry-3.0", true)
    if okRegistry and type(registry) == "table" and type(registry.NotifyChange) == "function" then
      -- A late-loaded RC may have already built its options table before the
      -- profile became available. Ask AceConfig to rebuild those dynamic
      -- button fields after the safe deferred mutation.
      pcall(registry.NotifyChange, registry, "RCLootCouncil")
    end
  end
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(0, refresh)
  else
    refresh()
  end
end

local function hookForcedDibLifecycle(owner, methodName, rc)
  if type(owner) ~= "table" or type(hooksecurefunc) ~= "function" then return false end
  if type(owner[methodName]) ~= "function" then return false end
  local marker = "__dibsForcedDibHooked_" .. tostring(methodName)
  if owner[marker] then return true end

  local ok = pcall(hooksecurefunc, owner, methodName, function()
    -- RCLootCouncil rebuilds its AceDB profile and ML database from these
    -- lifecycle methods. Reapply after the original method has completed so
    -- the projection survives profile changes, /reload, and late module load.
    deferForcedDibRefresh(rc, true)
  end)
  if not ok then return false end
  owner[marker] = true
  return true
end

local function hookConfigChanged(owner, rc)
  if type(owner) ~= "table" or type(hooksecurefunc) ~= "function" then return false end
  if owner.__dibsConfigHooked then return true end
  if type(owner.ConfigTableChanged) ~= "function" then return false end

  hooksecurefunc(owner, "ConfigTableChanged", function() deferForcedDibRefresh(rc) end)
  owner.__dibsConfigHooked = true
  return true
end

local function installForcedDibConfigHook()
  local rc = getRC()
  if type(rc) ~= "table" then return false end

  -- Loot-frame Update can run once per visible item.  Once the current RC
  -- profile has been found and lifecycle hooks are installed, do not schedule
  -- another deferred projection pass from every update.
  if Dibs.RCLootCouncil.forcedConfigHookOwner == rc
    and Dibs.RCLootCouncil.forcedConfigHookReady == true
  then
    return true
  end

  local ml = getRCMLModule(rc)
  local configReady = #collectRCDBs(rc) > 0
  local lifecycleHooked = false
  local profileRefreshHooked = false
  for _, methodName in ipairs({ "OnInitialize", "OnEnable", "UpdateDB", "OptionsTable" }) do
    local rcMethodHooked = hookForcedDibLifecycle(rc, methodName, rc)
    local mlMethodHooked = hookForcedDibLifecycle(ml, methodName, rc)
    lifecycleHooked = rcMethodHooked or mlMethodHooked or lifecycleHooked
    if methodName == "UpdateDB" then
      profileRefreshHooked = rcMethodHooked or mlMethodHooked or profileRefreshHooked
    end
  end

  ensureForcedDibConfig(rc, false)
  ensureForcedDibOptionsLock(rc)
  deferForcedDibRefresh(rc, true)
  local rcHooked = hookConfigChanged(rc, rc)
  local mlHooked = hookConfigChanged(ml, rc)
  local ready = configReady or lifecycleHooked or rcHooked or mlHooked
  if configReady and profileRefreshHooked then
    -- UpdateDB runs when RCLootCouncil switches or resets its profile. Once
    -- the current database and this lifecycle hook are ready, polling both
    -- trees 40 times during startup only repeats work already covered here.
    Dibs.RCLootCouncil.configWatcherActive = false
    Dibs.RCLootCouncil.configWatcherStopped = true
  else
    -- Keep bounded polling only for older forks without a ready DB plus
    -- lifecycle callbacks.
    startForcedConfigWatcher()
  end
  if ready then
    Dibs.RCLootCouncil.forcedConfigHookOwner = rc
    Dibs.RCLootCouncil.forcedConfigHookReady = true
  end
  return ready
end

local function parseItemID(itemLink)
  if not itemLink then return nil end
  return tonumber(tostring(itemLink):match("item:(%d+)"))
end

-- Pure award validation shared by the live callback and local dry-run.  This
-- function deliberately reads the current policy only; it never consumes a
-- Dib, writes history, sends an RCLootCouncil response, or invokes a protected
-- action.
---@param payload table Award context from RC or a dry run.
---@return table result Validation result with `ok` and optional reason/context fields.
function Dibs.RCLootCouncil.ValidateAwardInput(payload)
  payload = type(payload) == "table" and payload or {}
  if Dibs.OperationalPolicy and Dibs.OperationalPolicy.IsModuleEnabled
    and Dibs.OperationalPolicy.IsModuleEnabled("rclootcouncil") ~= true then
    return { ok = false, reasonCode = "MODULE_DISABLED_RCLOOTCOUNCIL" }
  end
  local itemID = tonumber(payload.itemID) or parseItemID(payload.itemLink or payload.item)
  if not itemID then return { ok = false, reasonCode = "AWARD_INVALID_ITEM" } end
  if payload.winner == nil or tostring(payload.winner) == "" then
    return { ok = false, reasonCode = "AWARD_INVALID_WINNER" }
  end
  local status = string.lower(tostring(payload.status or ""))
  if status == "test" or status == "test_mode" then
    return { ok = false, reasonCode = "AWARD_TEST_MODE", itemID = itemID }
  end
  local normalized, responseReason = normalizeDibResponse(payload.response or payload.responseText, getRC(), payload.responseType)
  if normalized ~= "DIB" then
    return { ok = false, reasonCode = responseReason or "NON_DIB_RESPONSE", itemID = itemID }
  end
  if not Dibs.RCLootCouncil.IsItemDibTypeAllowed(itemID, payload.responseType) then
    return { ok = false, reasonCode = "AWARD_PERSONAL_ITEM", itemID = itemID, response = normalized }
  end
  if payload.requireIdentity == true then
    local identity = payload.awardRef or payload.sessionIdentity or payload.sessionId
    if identity == nil or tostring(identity) == "" then
      return { ok = false, reasonCode = "AWARD_IDENTITY_UNAVAILABLE", itemID = itemID, response = normalized }
    end
  end
  return {
    ok = true,
    itemID = itemID,
    winner = tostring(payload.winner),
    response = normalized,
    responseType = payload.responseType,
    status = status,
  }
end

local function formatCount(value)
  local number = tonumber(value) or 0
  if number == math.floor(number) then
    return tostring(number)
  end
  return string.format("%.1f", number)
end

local function inCombatLockdown()
  return type(InCombatLockdown) == "function" and InCombatLockdown() == true
end

local projection = Dibs.RCLootCouncil.uiProjection or { pending = {} }
Dibs.RCLootCouncil.uiProjection = projection
function Dibs.RCLootCouncil.QueueUIRefresh(surface)
  projection.pending[surface] = true
  return false, "COMBAT_DEFERRED"
end
function Dibs.RCLootCouncil.GetUIProjectionStatus()
  local pending = {}; for surface in pairs(projection.pending) do pending[#pending + 1] = surface end
  table.sort(pending); return { pending = pending, locked = inCombatLockdown() }
end

local function setButtonEnabled(button, enabled)
  if type(button) ~= "table" then return end
  if type(button.Enable) == "function" and type(button.Disable) == "function" then
    if enabled then
      button:Enable()
    else
      button:Disable()
    end
  end
  if type(button.SetAlpha) == "function" then
    button:SetAlpha(enabled and 1 or 0.45)
  end
end

local function getButtonEnabled(button)
  if type(button) ~= "table" or type(button.IsEnabled) ~= "function" then
    return nil
  end
  local ok, enabled = pcall(button.IsEnabled, button)
  if not ok then return nil end
  return enabled == true
end

local nativeDibButtonStates = setmetatable({}, { __mode = "k" })

local function isNativeDibResponseButton(button)
  if type(button) ~= "table" then return false end
  local label
  if type(button.GetText) == "function" then
    local ok, value = pcall(button.GetText, button)
    if ok then label = value end
  end
  if label == nil then label = button.text end
  return isDibLabel(label)
end

local function applyDibEligibilityToNativeButton(button, canUseDib)
  local originalState = nativeDibButtonStates[button]
  if originalState == nil then
    local enabled = getButtonEnabled(button)
    if enabled == nil then return end
    local alpha
    if type(button.GetAlpha) == "function" then
      local ok, value = pcall(button.GetAlpha, button)
      if ok then alpha = tonumber(value) end
    end
    originalState = { enabled = enabled, alpha = alpha }
    nativeDibButtonStates[button] = originalState
  end
  if canUseDib == true then
    setButtonEnabled(button, originalState.enabled)
    if originalState.alpha and type(button.SetAlpha) == "function" then
      button:SetAlpha(originalState.alpha)
    end
  else
    setButtonEnabled(button, false)
  end
end

local function applyVoteLockToEntry(entry, locked)
  -- RCLC owns ordinary vote buttons; applyDibsButtonState only gates its DIB response.
  return entry, locked
end

local function installDibsTooltip(button, entry)
  if not button or type(button.SetScript) ~= "function" then return end
  if button.__dibsTooltipInstalled then return end
  local function show(self)
    local itemID = parseItemID(entry and entry.item and entry.item.link)
    local responseType = entry and entry.item and (entry.item.typeCode or entry.item.equipLoc) or "default"
    local playerName = Dibs.GetPlayerName and Dibs.GetPlayerName() or nil
    local status = Dibs.RCLootCouncil.GetStatusForCandidate(playerName, itemID, responseType) or {}
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Dibs", 1, 0.84, 0)
    GameTooltip:AddDoubleLine("Available balance", tostring(status.availableBalance or status.balance or 0), 1, 1, 1, 1, 1, 1)
    if (tonumber(status.pendingDibReservations) or 0) > 0 then
      local pendingText = Dibs.L and Dibs.L.RC_DIBS_PENDING_COMMIT or "Awaiting coordinator commit: %s Dibs"
      GameTooltip:AddLine(string.format(pendingText, formatCount(status.pendingDibReservations)), 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Status", tostring(status.status or "none"), 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Can use Dib", status.canUseDib and "Yes" or "No", 1, 1, 1, status.canUseDib and 0.2 or 1, status.canUseDib and 1 or 0.2, 0.2)
    GameTooltip:Show()
  end
  local function hide() GameTooltip:Hide() end
  if type(button.HookScript) == "function" then
    button:HookScript("OnEnter", show)
    button:HookScript("OnLeave", hide)
  else
    return
  end
  button.__dibsTooltipInstalled = true
end

local function getLootFrameModule(rc)
  if type(rc) ~= "table" then return nil end
  if type(rc.GetActiveModule) == "function" then
    local ok, module = pcall(rc.GetActiveModule, rc, "lootframe")
    if ok and type(module) == "table" then return module end
  end
  if type(rc.GetModule) == "function" then
    local ok, module = pcall(rc.GetModule, rc, "RCLootFrame", true)
    if ok and type(module) == "table" then return module end
  end
  if type(rc.modules) == "table" and type(rc.modules.RCLootFrame) == "table" then
    return rc.modules.RCLootFrame
  end
  return nil
end

local function getVotingFrameModule(rc)
  if type(rc) ~= "table" then return nil end
  local function isVotingFrameModule(module)
    return type(module) == "table"
  end
  if type(rc.GetActiveModule) == "function" then
    local ok, module = pcall(rc.GetActiveModule, rc, "votingframe")
    if ok and isVotingFrameModule(module) then return module end
  end
  if type(rc.GetModule) == "function" then
    local ok, module = pcall(rc.GetModule, rc, "RCVotingFrame", true)
    if ok and isVotingFrameModule(module) then return module end
  end
  if type(rc.modules) == "table" and type(rc.modules.RCVotingFrame) == "table" then
    if isVotingFrameModule(rc.modules.RCVotingFrame) then return rc.modules.RCVotingFrame end
  end
  if type(rc.modules) == "table" then
    for _, key in ipairs({ "RCLootCouncilVotingFrame", "VotingFrame", "votingframe" }) do
      if isVotingFrameModule(rc.modules[key]) then return rc.modules[key] end
    end
  end
  return nil
end

local function getHistoryModule(rc)
  if type(rc) ~= "table" then return nil end
  if type(rc.GetActiveModule) == "function" then
    local ok, module = pcall(rc.GetActiveModule, rc, "history")
    if ok and type(module) == "table" then return module end
  end
  if type(rc.GetModule) == "function" then
    local ok, module = pcall(rc.GetModule, rc, "RCLootHistory", true)
    if ok and type(module) == "table" then return module end
  end
  if type(rc.modules) == "table" and type(rc.modules.RCLootHistory) == "table" then
    return rc.modules.RCLootHistory
  end
  return nil
end

local function buildFallbackItemLink(itemID, itemName)
  local id = tonumber(itemID) or 0
  local label = tostring(itemName or ("Item " .. tostring(id)))
  return string.format("|cffffffff|Hitem:%d::::::::::::|h[%s]|h|r", id, label)
end

-- Kept as an explicit compatibility no-op so older callers cannot write
-- synthetic Dibs rows into RCLootCouncil-owned history.
function Dibs.RCLootCouncil.LogPreDibRequest(request, sourceLabel)
  return false, "RC_HISTORY_WRITE_DISABLED"
end

local getCandidateStatus

local MAX_LOOT_FRAME_PREDIB_INDEXES = 8
local lootFramePreDibIndexes = {}

local function activePreDibLedgerId()
  return Dibs.MultiLedger and Dibs.MultiLedger.GetActiveLedgerId
    and Dibs.MultiLedger.GetActiveLedgerId() or "guild-primary"
end

local function rosterCacheGeneration()
  if not (Dibs.Identity and Dibs.Identity.GetRosterState) then return 0 end
  local state = Dibs.Identity.GetRosterState()
  return type(state) == "table" and tonumber(state.generation) or 0
end

local function cachedLootFramePreDibIndex(requests, revision, seasonId, ledgerId, rosterGeneration)
  for _, entry in ipairs(lootFramePreDibIndexes) do
    if entry.requests == requests and entry.revision == revision and entry.seasonId == seasonId
      and entry.ledgerId == ledgerId and entry.rosterGeneration == rosterGeneration
    then
      return entry.index
    end
  end
  return nil
end

local function rememberLootFramePreDibIndex(entry)
  for index, existing in ipairs(lootFramePreDibIndexes) do
    if existing.ledgerId == entry.ledgerId and existing.seasonId == entry.seasonId then
      table.remove(lootFramePreDibIndexes, index)
      break
    end
  end
  if #lootFramePreDibIndexes >= MAX_LOOT_FRAME_PREDIB_INDEXES then
    table.remove(lootFramePreDibIndexes, 1)
  end
  lootFramePreDibIndexes[#lootFramePreDibIndexes + 1] = entry
end

local function buildLootFramePreDibIndex(seasonId)
  local index = {}
  if not Dibs.PreDibs or not Dibs.PreDibs.GetHistory then return index end
  local requests = Dibs.PreDibs and Dibs.PreDibs.GetHistory and Dibs.PreDibs.GetHistory()
  if type(requests) ~= "table" then return index end

  local ledgerId = activePreDibLedgerId()
  local revision = Dibs.PreDibs.GetHistoryRevisionFast
    and Dibs.PreDibs.GetHistoryRevisionFast(ledgerId) or nil
  local rosterGeneration = rosterCacheGeneration()
  if revision ~= nil then
    local cached = cachedLootFramePreDibIndex(requests, revision, seasonId, ledgerId, rosterGeneration)
    if cached then return cached end
  end

  for _, request in ipairs(requests) do
    local itemID = type(request) == "table" and tonumber(request.itemID) or nil
    local playerName = type(request) == "table" and request.playerName or nil
    if itemID and itemID > 0 and request.status == "confirmed" then
      local itemRequests = index[itemID]
      if not itemRequests then
        itemRequests = { requests = {}, names = {}, coloredNames = {}, seen = {} }
        index[itemID] = itemRequests
      end
      table.insert(itemRequests.requests, request)
      if seasonId and request.seasonId == seasonId and playerName and playerName ~= "" then
        local playerId = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId
          and Dibs.Permissions.CanonicalPlayerId(playerName)
        local nameKey = playerId or string.lower(tostring(playerName))
        if not itemRequests.seen[nameKey] then
          itemRequests.seen[nameKey] = true
          local displayName = tostring(playerName)
          table.insert(itemRequests.names, displayName)
          local classFileName = request.classFileName
          if not classFileName and Dibs.Identity and Dibs.Identity.ResolveRosterMember then
            local ok, member = pcall(Dibs.Identity.ResolveRosterMember, playerName)
            if ok and type(member) == "table" and member.status == "RESOLVED" then
              classFileName = member.classFileName
            end
          end
          local classColor = _G.RAID_CLASS_COLORS and classFileName and _G.RAID_CLASS_COLORS[classFileName]
          local colorCode = classColor and classColor.colorStr or "ffffffff"
          table.insert(itemRequests.coloredNames, "|c" .. colorCode .. displayName .. "|r")
        end
      end
    end
  end
  if revision ~= nil then
    rememberLootFramePreDibIndex({
      requests = requests, revision = revision, seasonId = seasonId,
      ledgerId = ledgerId, rosterGeneration = rosterGeneration, index = index,
    })
  end
  return index
end

local function samePreDibPlayer(first, second)
  local canonicalize = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId
  local firstId = canonicalize and canonicalize(first)
  local secondId = canonicalize and canonicalize(second)
  if firstId and secondId then return firstId == secondId end
  return string.lower(tostring(first or "")) == string.lower(tostring(second or ""))
end

local function applyPreDibLabels(lootFrame, entries, preDibIndex)
  local container = lootFrame.frame and lootFrame.frame.content
  if type(entries) ~= "table" or #entries == 0 or not container then return end

  local totalHeight = 0
  local previousEntry
  for index, entry in ipairs(entries) do
    local row = type(entry) == "table" and entry.frame or nil
    if row and type(row.GetHeight) == "function" and type(row.SetHeight) == "function" then
      local baseHeight = entry.__dibsBaseHeight
      if not baseHeight then
        baseHeight = tonumber(row:GetHeight()) or 0
        entry.__dibsBaseHeight = baseHeight
      end

      local itemID = parseItemID(entry.item and entry.item.link)
      local itemRequests = itemID and preDibIndex[itemID]
      local names = itemRequests and itemRequests.names or nil
      local labelHeight = 0
      if names and #names > 0 and type(row.CreateFontString) == "function" then
        local label = entry.__dibsPreDibLabel
        if not label then
          label = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
          entry.__dibsPreDibLabel = label
        end
        if label then
          local rowWidth = type(row.GetWidth) == "function" and tonumber(row:GetWidth()) or tonumber(entry.width)
          label:SetWidth(math.max(1, (rowWidth or 180) - 56))
          label:SetWordWrap(true)
          label:SetText("|cffffd100|||||| |rPre-Dib: " .. table.concat(itemRequests.coloredNames or names, ", "))
          label:SetTextColor(1, 1, 1)
          labelHeight = type(label.GetStringHeight) == "function" and tonumber(label:GetStringHeight()) or 16
          if not labelHeight or labelHeight < 1 then labelHeight = 16 end
          label:SetHeight(labelHeight)
          if type(label.ClearAllPoints) == "function" then label:ClearAllPoints() end
          label:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 12, 4)
          label:Show()
        end
      elseif entry.__dibsPreDibLabel then
        entry.__dibsPreDibLabel:Hide()
      end

      local rowHeight = baseHeight + (labelHeight > 0 and labelHeight + 8 or 0)
      row:SetHeight(rowHeight)
      totalHeight = totalHeight + rowHeight
      if type(row.ClearAllPoints) == "function" then row:ClearAllPoints() end
      if index == 1 then
        row:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
      elseif previousEntry and previousEntry.frame then
        row:SetPoint("TOPLEFT", previousEntry.frame, "BOTTOMLEFT", 0, 0)
      end
      previousEntry = entry
    end
  end

  if type(lootFrame.frame.SetHeight) == "function" then
    lootFrame.frame:SetHeight(totalHeight)
  end
end

local function applyDibsButtonState(lootFrame)
  if inCombatLockdown() then return Dibs.RCLootCouncil.QueueUIRefresh("loot") end
  if type(lootFrame) ~= "table" then return end
  installForcedDibConfigHook()
  local manager = lootFrame.EntryManager
  local entries = manager and manager.entries
  if type(entries) ~= "table" then return end
  local refreshStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()

  local playerName = Dibs.GetPlayerName and Dibs.GetPlayerName() or nil
  local seasonId = Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId() or nil
  local preDibIndex = next(entries) ~= nil and buildLootFramePreDibIndex(seasonId) or {}
  local balanceProjection
  if next(entries) ~= nil and Dibs.Ledger and type(Dibs.Ledger.GetCanonicalPlayerDibsState) == "function" then
    local ok, projection = pcall(Dibs.Ledger.GetCanonicalPlayerDibsState, seasonId, playerName)
    if ok and type(projection) == "table" and projection.available == true then
      balanceProjection = projection
    end
  end
  for _, entry in pairs(entries) do
    if type(entry) == "table" and type(entry.buttons) == "table" then
      local itemID = parseItemID(entry.item and entry.item.link)
      local responseType = entry.item and (entry.item.typeCode or entry.item.equipLoc) or "default"
      for _, responseButton in ipairs(entry.buttons) do
        if isNativeDibResponseButton(responseButton) then
          local status = getCandidateStatus(playerName, itemID, responseType, {
            seasonId = seasonId,
            confirmedPreDibsByItem = preDibIndex,
          }, balanceProjection)
          applyDibEligibilityToNativeButton(responseButton, status.canUseDib)
          installDibsTooltip(responseButton, entry)
        elseif nativeDibButtonStates[responseButton] ~= nil then
          -- RCLC recycles entry buttons; a former Dib slot must not stay disabled.
          applyDibEligibilityToNativeButton(responseButton, true)
          nativeDibButtonStates[responseButton] = nil
        end
      end
    end
  end
  applyPreDibLabels(lootFrame, entries, preDibIndex)
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("RCLootCouncil", "loot-frame-refresh", refreshStartedAt)
  end
end

local function installLootFrameHook(skipRefresh)
  if inCombatLockdown() then return Dibs.RCLootCouncil.QueueUIRefresh("loot") end
  if type(hooksecurefunc) ~= "function" then return false end
  local rc = getRC()
  local lootFrame = getLootFrameModule(rc)
  if type(lootFrame) ~= "table" then return false end
  if lootFrame.__dibsButtonHooked then
    if skipRefresh ~= true then applyDibsButtonState(lootFrame) end
    return true
  end
  if type(lootFrame.Update) ~= "function" then return false end

  hooksecurefunc(lootFrame, "Update", function(self)
    applyDibsButtonState(self)
  end)
  if type(lootFrame.OnRoll) == "function" and not lootFrame.__dibsOnRollGuarded then
    -- A disabled button is only a visual cue; refuse an ineligible Dib response
    -- before RCLootCouncil sends it so the candidate cannot bypass the gate.
    local originalOnRoll = lootFrame.OnRoll
    lootFrame.OnRoll = function(self, entry, button, ...)
      local responseButton = type(entry) == "table" and type(entry.buttons) == "table"
        and type(button) == "number" and entry.buttons[button] or nil
      if responseButton and isNativeDibResponseButton(responseButton) then
        local itemID = parseItemID(entry.item and entry.item.link)
        local responseType = entry.item and (entry.item.typeCode or entry.item.equipLoc) or "default"
        local playerName = Dibs.GetPlayerName and Dibs.GetPlayerName() or nil
        local status = Dibs.RCLootCouncil.GetStatusForCandidate(playerName, itemID, responseType) or {}
        if status.canUseDib ~= true then
          applyDibEligibilityToNativeButton(responseButton, false)
          if Dibs.Message then
            Dibs.Message(Dibs.L and Dibs.L.RC_DIB_RESPONSE_BLOCKED
              or "Dib unavailable for this item: no available Dib and no confirmed Pre-Dib. Choose another response.")
          end
          return
        end
      end
      return originalOnRoll(self, entry, button, ...)
    end
    lootFrame.__dibsOnRollGuarded = true
  end
  lootFrame.__dibsButtonHooked = true
  applyDibsButtonState(lootFrame)
  return true
end

local function cleanCandidateIdentity(value)
  if value == nil then return nil end
  local valueText = tostring(value)
  if valueText == "" then return nil end

  -- RCLootCouncil normally stores a plain name, but some versions expose a
  -- class-coloured or player-hyperlink value in the scrolling table.  Ledger
  -- keys must use the actual player identity, never the display markup.
  local linkedName = valueText:match("|Hplayer:([^:|]+)")
  if linkedName and linkedName ~= "" then
    return linkedName
  end
  valueText = valueText:gsub("|c%x%x%x%x%x%x%x%x", "")
    :gsub("|r", "")
    :gsub("|T.-|t", "")
    :gsub("|H.-|h", "")
    :gsub("|h", "")
    :gsub("^%s+", "")
    :gsub("%s+$", "")
  valueText = valueText:gsub("^%[(.-)%]$", "%1")
  return valueText ~= "" and valueText or nil
end

local CANDIDATE_IDENTITY_KEYS = {
  "name", "playerName", "player", "playerGuid", "guid", "playerKey", "key", "id",
}

local function getCandidateIdentity(rowData)
  if type(rowData) == "string" then
    return cleanCandidateIdentity(rowData)
  end
  if type(rowData) ~= "table" then return nil end

  -- `name` is the official RCLootCouncil row key.  The other fields keep the
  -- integration compatible with forks that expose the GUID under a different
  -- field while building the same scrolling table.
  for _, key in ipairs(CANDIDATE_IDENTITY_KEYS) do
    local identity = cleanCandidateIdentity(rowData[key])
    if identity then return identity end
  end
  return nil
end

local function getRemainingDibsText(playerName)
  if not playerName or not Dibs.Ledger then
    return "-", 0, nil, nil
  end
  local seasonId = Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId() or nil
  local projection = Dibs.Ledger.GetPlayerDibsProjection or function(name, season)
    return Dibs.Ledger.GetCanonicalPlayerDibsState(season, name)
  end
  local ok, state = pcall(projection, playerName, seasonId)
  if not ok or type(state) ~= "table" then
    return "-", 0, nil, nil
  end
  local availableBalance = tonumber(state.availableBalance) or tonumber(state.balance)
  local left = state.available == true and availableBalance and formatCount(availableBalance) or "-"
  local right = tonumber(state.rankMaximum) and formatCount(state.rankMaximum) or "-"
  local text = left == "-" and right == "-" and "-" or left .. "/" .. right
  return text, availableBalance or 0, state.canonicalName, state
end

local function setDibsColumnCell(rowFrame, cellFrame, data, cols, row, realrow, column, fShow, tableArg)
  if not fShow or not data or not data[realrow] or not cellFrame or not cellFrame.text then return end
  local textValue, sortValue = Dibs.RCLootCouncil.GetDibsColumnValue(data[realrow])
  cellFrame.text:SetText(textValue)
  cellFrame.text:SetTextColor(1, 1, 1, 1)
  if type(cellFrame.SetScript) == "function" and GameTooltip
    and type(GameTooltip.SetOwner) == "function" and type(GameTooltip.SetText) == "function" then
    cellFrame:SetScript("OnEnter", function(self)
      local rowData = data and data[realrow]
      if not rowData then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(Dibs.RCLootCouncil.GetDibsColumnTooltip(rowData))
      GameTooltip:Show()
    end)
    cellFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  if data[realrow].cols and data[realrow].cols[column] then
    data[realrow].cols[column].value = sortValue
  end
end

-- Read-only adapter used by the voting-frame cell and diagnostics/tests.  It
-- deliberately accepts the complete row so the display keeps working when a
-- RCLootCouncil fork adds a GUID or hyperlink beside the official `name` key.
function Dibs.RCLootCouncil.GetDibsColumnValue(rowData)
  local candidateName = getCandidateIdentity(rowData)
  local textValue, sortValue, canonicalName = getRemainingDibsText(candidateName)
  return textValue, sortValue, canonicalName or candidateName
end

function Dibs.RCLootCouncil.GetDibsColumnTooltip(rowData)
  local candidateName = getCandidateIdentity(rowData)
  local _, _, canonicalName, state = getRemainingDibsText(candidateName)
  if type(state) ~= "table" then return "Dibs\nUnavailable" end
  local season = Dibs.Seasons and Dibs.Seasons.GetById and Dibs.Seasons.GetById(state.seasonId)
  local balance = tonumber(state.availableBalance or state.balance) and formatCount(state.availableBalance or state.balance) or "-"
  local canonicalBalance = tonumber(state.canonicalBalance) and formatCount(state.canonicalBalance) or balance
  local maximum = tonumber(state.rankMaximum) and formatCount(state.rankMaximum) or "-"
  local pendingDibReservations = tonumber(state.pendingDibReservations) or 0
  local pendingLine = pendingDibReservations > 0 and ("\n" .. string.format(
    Dibs.L and Dibs.L.RC_DIBS_PENDING_COMMIT or "Awaiting coordinator commit: %s Dibs",
    formatCount(pendingDibReservations))) or ""
  return "Dibs\nAvailable balance: " .. balance .. "\nCommitted balance: " .. canonicalBalance .. pendingLine .. "\nRank maximum: " .. maximum
    .. "\nSeason: " .. tostring(season and season.name or state.seasonId or "Unavailable")
    .. "\nPlayer: " .. tostring(canonicalName or "Unavailable")
end

local function getVotingSessionInfo(votingFrame)
  if type(votingFrame) ~= "table" then return nil, nil end
  local session
  if type(votingFrame.GetCurrentSession) == "function" then
    local ok, value = pcall(votingFrame.GetCurrentSession, votingFrame)
    if ok then
      session = tonumber(value)
    end
  end
  if not session then return nil, nil end

  local lootTable
  if type(votingFrame.GetLootTable) == "function" then
    local ok, tableData = pcall(votingFrame.GetLootTable, votingFrame)
    if ok and type(tableData) == "table" then
      lootTable = tableData
    end
  end

  local current = lootTable and lootTable[session] or nil
  return session, current
end

local function responseIsDib(rc, typeCode, responseValue)
  if responseValue == nil then return false end
  if type(responseValue) == "string" and isDibLabel(responseValue) then return true end
  if type(rc) ~= "table" or type(rc.GetResponse) ~= "function" then return false end
  local ok, response = pcall(rc.GetResponse, rc, typeCode or "default", responseValue)
  return ok and type(response) == "table" and isDibLabel(response.text)
end

local function getFirstNormalResponse(rc, typeCode)
  if type(rc) ~= "table" or type(rc.GetNumButtons) ~= "function" or type(rc.GetResponse) ~= "function" then
    return nil
  end
  local okNum, numButtons = pcall(rc.GetNumButtons, rc, typeCode)
  if not okNum then return nil end
  for i = 1, tonumber(numButtons) or 0 do
    local okResponse, response = pcall(rc.GetResponse, rc, typeCode, i)
    if okResponse and type(response) == "table" and not isDibLabel(response.text) then
      return i
    end
  end
  return nil
end

local function convertCandidateToNormal(votingFrame, candidateName)
  local rc = getRC()
  if type(rc) ~= "table" or rc.isMasterLooter ~= true then return end
  local session, current = getVotingSessionInfo(votingFrame)
  if not session or not current or not candidateName then return end
  local typeCode = current.typeCode or current.equipLoc or "default"
  local replacement = getFirstNormalResponse(rc, typeCode)
  if not replacement then return end

  if type(rc) == "table" and type(rc.Send) == "function" then
    pcall(rc.Send, rc, "group", "change_response", session, candidateName, replacement)
  end
  if type(votingFrame.OnChangeResponseReceived) == "function" then
    pcall(votingFrame.OnChangeResponseReceived, votingFrame, session, candidateName, replacement)
  elseif type(votingFrame.SetCandidateData) == "function" then
    pcall(votingFrame.SetCandidateData, votingFrame, session, candidateName, "response", replacement)
    if type(votingFrame.Update) == "function" then
      pcall(votingFrame.Update, votingFrame, true)
    end
  end
end

local function setDibConvertCell(rowFrame, cellFrame, data, cols, row, realrow, column, fShow, tableArg)
  if inCombatLockdown() then Dibs.RCLootCouncil.QueueUIRefresh("voting"); return end
  if not fShow or not data or not data[realrow] or type(cellFrame) ~= "table" then return end
  local rc = getRC()
  local votingFrame = getVotingFrameModule(rc)
  if type(votingFrame) ~= "table" then return end
  local session, current = getVotingSessionInfo(votingFrame)
  if not session or not current then return end

  local candidateName = getCandidateIdentity(data[realrow])
  if not candidateName then return end
  local responseValue = type(votingFrame.GetCandidateData) == "function" and votingFrame:GetCandidateData(session, candidateName, "response") or nil
  local typeCode = current.typeCode or current.equipLoc or "default"
  local canConvert = responseIsDib(rc, typeCode, responseValue)
  local normalResponse = getFirstNormalResponse(rc, typeCode)

  local button = cellFrame.convertBtn
  if not button then
    button = CreateFrame("Button", nil, cellFrame, "UIPanelButtonTemplate")
    button:SetPoint("TOPLEFT", cellFrame, "TOPLEFT", 0, 0)
    button:SetPoint("BOTTOMRIGHT", cellFrame, "BOTTOMRIGHT", 0, 0)
    cellFrame.convertBtn = button
  end

  button:SetText("Normal")
  button.__dibsVotingFrame = votingFrame
  button.__dibsCandidateName = candidateName
  if not button.__dibsConvertHandlerInstalled then
    button:SetScript("OnClick", function(self)
      convertCandidateToNormal(self.__dibsVotingFrame, self.__dibsCandidateName)
    end)
    button.__dibsConvertHandlerInstalled = true
  end

  if canConvert then
    button:Show()
    if type(button.Enable) == "function" and type(button.Disable) == "function" then
      if normalResponse and rc and rc.isMasterLooter == true then
        button:Enable()
      else
        button:Disable()
      end
    end
  else
    button:Hide()
  end

  if data[realrow].cols and data[realrow].cols[column] then
    data[realrow].cols[column].value = canConvert and 1 or 0
  end
end

local function getVotingColumnIndex(votingFrame, name)
  if type(votingFrame) ~= "table" or type(votingFrame.GetColumnIndex) ~= "function" then return nil end
  local ok, index = pcall(votingFrame.GetColumnIndex, votingFrame, name)
  return ok and tonumber(index) or nil
end

local function ensureVotingColumn(votingFrame, spec, target)
  if type(votingFrame.AddColumn) ~= "function" or type(votingFrame.GetColumnIndex) ~= "function" then
    return false, "RC_COLUMN_API_UNSUPPORTED"
  end
  if getVotingColumnIndex(votingFrame, spec.colName) then return true end
  local ok = pcall(votingFrame.AddColumn, votingFrame, spec, target, "after")
  if not ok then return false, "RC_COLUMN_ADD_FAILED" end
  if getVotingColumnIndex(votingFrame, spec.colName) then return true end
  return false, "RC_COLUMN_ADD_FAILED"
end

local function installVotingFrameColumn()
  local rc = getRC()
  local votingFrame = getVotingFrameModule(rc)
  if type(votingFrame) ~= "table" then return false end
  local spec = {
    colName = "dibsRemaining",
    name = "Dibs",
    width = 75,
    align = "CENTER",
    sortnext = "response",
    DoCellUpdate = setDibsColumnCell,
  }
  local added, reason = ensureVotingColumn(votingFrame, spec, "response")
  votingFrame.__dibsRemainingColumnInstalled = added
  votingFrame.__dibsColumnApiError = reason
  return added
end

local function installDibConvertColumn()
  local rc = getRC()
  local votingFrame = getVotingFrameModule(rc)
  if type(votingFrame) ~= "table" then return false end
  local spec = {
    colName = "dibsConvert",
    name = "Convert",
    width = 66,
    align = "CENTER",
    sortnext = "response",
    DoCellUpdate = setDibConvertCell,
  }
  local added, reason = ensureVotingColumn(votingFrame, spec, "dibsRemaining")
  votingFrame.__dibsConvertColumnInstalled = added
  if reason then votingFrame.__dibsColumnApiError = reason end
  return added
end

local function installVotingFrameColumns()
  if inCombatLockdown() then return Dibs.RCLootCouncil.QueueUIRefresh("voting") end
  local statusCol = installVotingFrameColumn()
  local convertCol = installDibConvertColumn()
  local votingFrame = getVotingFrameModule(getRC())
  if type(votingFrame) == "table" and type(hooksecurefunc) == "function" then
    local function scheduleInstall()
      local function apply()
        installVotingFrameColumn()
        installDibConvertColumn()
      end
      if C_Timer and type(C_Timer.After) == "function" then C_Timer.After(0, apply) else apply() end
    end
    for _, lifecycle in ipairs({
      { method = "OnInitialize", marker = "__dibsOnInitializeHooked" },
      { method = "OnEnable", marker = "__dibsOnEnableHooked" },
    }) do
      if not votingFrame[lifecycle.marker] and type(votingFrame[lifecycle.method]) == "function" then
        local ok = pcall(hooksecurefunc, votingFrame, lifecycle.method, scheduleInstall)
        if ok then votingFrame[lifecycle.marker] = true end
      end
    end
  end
  return statusCol and convertCol
end

function Dibs.RCLootCouncil.FlushUIProjection()
  if inCombatLockdown() then return false, "COMBAT_LOCKDOWN" end
  local pending = projection.pending
  projection.pending = {}
  if pending.loot then installLootFrameHook() end
  if pending.voting then installVotingFrameColumns() end
  return true
end

function Dibs.RCLootCouncil.OnCombatEnded()
  return Dibs.RCLootCouncil.FlushUIProjection()
end

function Dibs.RCLootCouncil.GetVotingIntegrationStatus()
  local rc = getRC()
  local voting = getVotingFrameModule(rc)
  local addColumn = type(voting) == "table" and type(voting.AddColumn) == "function"
  local getColumnIndex = type(voting) == "table" and type(voting.GetColumnIndex) == "function"
  local apiSupported = addColumn and getColumnIndex
  local dibsIndex = apiSupported and getVotingColumnIndex(voting, "dibsRemaining") or nil
  local convertIndex = apiSupported and getVotingColumnIndex(voting, "dibsConvert") or nil
  local status = not voting and "unavailable"
    or not apiSupported and "unsupported"
    or dibsIndex and convertIndex and "ready"
    or "pending"
  return {
    moduleFound = type(voting) == "table",
    status = status,
    reasonCode = status == "unsupported" and "RC_COLUMN_API_UNSUPPORTED" or nil,
    requiredVersion = "3.23.3",
    publicColumnApi = apiSupported,
    addColumn = addColumn,
    getColumnIndex = getColumnIndex,
    dibsColumnInstalled = dibsIndex ~= nil,
    convertColumnInstalled = convertIndex ~= nil,
    dibsColumnIndex = dibsIndex,
    convertColumnIndex = convertIndex,
  }
end

local function ensureRuntimeHooks(maxAttempts)
  local attempts = 0
  local limit = tonumber(maxAttempts) or 120

  local function tick()
    attempts = attempts + 1
    local configReady = installForcedDibConfigHook()
    local lootReady = installLootFrameHook(true)
    local votingReady = installVotingFrameColumns()
    if (configReady and lootReady and votingReady) or attempts >= limit then
      Dibs.RCLootCouncil.runtimeHooksReady = configReady and lootReady and votingReady
      Dibs.RCLootCouncil.runtimeHookRetryActive = false
      return
    end
    if C_Timer and type(C_Timer.After) == "function" then
      C_Timer.After(1, tick)
    else
      Dibs.RCLootCouncil.runtimeHookRetryActive = false
    end
  end

  if Dibs.RCLootCouncil.runtimeHookRetryActive then return end
  Dibs.RCLootCouncil.runtimeHookRetryActive = true
  tick()
end

local function playerIdentity(value)
  if type(value) == "table" then
    if type(value.GetGUID) == "function" then
      local ok, guid = pcall(value.GetGUID, value)
      if ok and guid then return tostring(guid) end
    end
    if type(value.GetName) == "function" then
      local ok, name = pcall(value.GetName, value)
      if ok then value = name end
    else
      value = value.guid or value.name
    end
  end
  if value == nil then return nil end
  return Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId(value) or nil
end

local function playerNameIdentity(value)
  if type(value) == "table" then
    if type(value.GetName) == "function" then
      local ok, name = pcall(value.GetName, value)
      if ok then value = name end
    else value = value.name or value.playerName end
    if value == nil then return nil end
  end
  if value == nil and Dibs.GetPlayerName then value = Dibs.GetPlayerName() end
  if not value then return nil end
  local valueText = tostring(value)
  if not valueText:find("-", 1, true) and type(GetRealmName) == "function" then
    local realm = tostring(GetRealmName() or ""):gsub("[%s%-]", "")
    if realm ~= "" then valueText = valueText .. "-" .. realm end
  end
  return string.lower(valueText)
end

local function stableSessionIdentity(rc)
  if type(rc) ~= "table" then return nil end
  for _, key in ipairs({ "currentSessionId", "lootSessionId", "sessionID" }) do
    local value = rc[key]
    if (type(value) == "string" or type(value) == "number") and tostring(value) ~= "" then
      return tostring(value)
    end
  end
  return nil
end

local function hasAwardIdentitySurface(rc, profile)
  if profile and profile.identitySource == "history" then
    local ml = getRCMLModule(rc)
    -- RCLC creates lootTable when the ML module is enabled; validate its row
    -- and history ID when an award arrives, not during addon initialization.
    return type(ml) == "table"
  end
  return stableSessionIdentity(rc) ~= nil
end

local function hasHistoryIdentitySurface(rc)
  if type(rc) ~= "table" or type(rc.GetHistoryDB) ~= "function" then return false end
  local ok, historyDB = pcall(rc.GetHistoryDB, rc)
  return ok and type(historyDB) == "table"
end

local REASON_DIAGNOSTIC_KEYS = {
  RC_ABSENT = "RC_REASON_ABSENT",
  RC_DISABLED = "RC_REASON_DISABLED",
  RC_INSTANCE_UNAVAILABLE = "RC_REASON_INSTANCE_UNAVAILABLE",
  RC_ENABLED_STATE_UNVERIFIABLE = "RC_REASON_ENABLED_STATE_UNVERIFIABLE",
  RC_MASTER_LOOTER_UNVERIFIABLE = "RC_REASON_MASTER_LOOTER_UNVERIFIABLE",
  RC_AWARD_CALLBACK_UNAVAILABLE = "RC_REASON_AWARD_CALLBACK_UNAVAILABLE",
  RC_AWARD_IDENTITY_UNAVAILABLE = "RC_REASON_AWARD_IDENTITY_UNAVAILABLE",
  RC_RESPONSE_UNSUPPORTED = "RC_REASON_RESPONSE_UNSUPPORTED",
  RC_VERSION_UNKNOWN = "RC_REASON_VERSION_UNKNOWN",
  RC_VERSION_UNSUPPORTED = "RC_REASON_VERSION_UNSUPPORTED",
  RC_AWARD_PROFILE_UNSUPPORTED = "RC_REASON_AWARD_PROFILE_UNSUPPORTED",
  RC_AWARD_CALLBACK_UNSUPPORTED = "RC_REASON_AWARD_CALLBACK_UNSUPPORTED",
  AWARD_EVIDENCE_CONFLICT = "AWARD_EVIDENCE_CONFLICT",
  AWARD_EVIDENCE_UNSUPPORTED = "AWARD_EVIDENCE_UNSUPPORTED",
  RC_OPERATIONAL = "RC_REASON_OPERATIONAL",
  AWARD_INVALID = "AWARD_INVALID",
  NON_DIB_RESPONSE = "AWARD_NON_DIB_RESPONSE",
  AMBIGUOUS_RESPONSE = "AWARD_AMBIGUOUS_RESPONSE",
  EMPTY_RESPONSE = "AWARD_EMPTY_RESPONSE",
  AWARD_TEST_MODE = "AWARD_TEST_MODE",
  AWARD_INVALID_ITEM = "AWARD_INVALID_ITEM",
  AWARD_PERSONAL_ITEM = "AWARD_PERSONAL_ITEM",
  STANDALONE_MODE = "AWARD_STANDALONE_MODE",
  AWARD_IDENTITY_UNAVAILABLE = "AWARD_IDENTITY_UNAVAILABLE",
  AWARD_IDENTITY_AMBIGUOUS = "AWARD_IDENTITY_AMBIGUOUS",
  READINESS_BLOCKED = "READINESS_BLOCKED",
  HISTORY_IDENTITY_REQUIRED = "HISTORY_IDENTITY_REQUIRED",
  HISTORY_GUIDED_CONFIRM_REQUIRED = "HISTORY_GUIDED_CONFIRM_REQUIRED",
  HISTORY_MANUAL_ACK_REQUIRED = "HISTORY_MANUAL_ACK_REQUIRED",
  HISTORY_REASON_REQUIRED = "HISTORY_REASON_REQUIRED",
  HISTORY_NO_HISTORY = "HISTORY_NO_HISTORY",
  HISTORY_NO_ALIASES = "HISTORY_NO_ALIASES",
  HISTORY_INVALID_DATE_RANGE = "HISTORY_INVALID_DATE_RANGE",
  HISTORY_ALREADY_ACCOUNTED = "HISTORY_ALREADY_ACCOUNTED",
  HISTORY_NON_FINAL = "HISTORY_NON_FINAL",
  HISTORY_UNSUPPORTED = "HISTORY_UNSUPPORTED",
  HISTORY_RESPONSE_IDENTITY_AMBIGUOUS = "HISTORY_RESPONSE_IDENTITY_AMBIGUOUS",
  HISTORY_REJECTED_BY_OFFICER = "HISTORY_REJECTED_BY_OFFICER",
  HISTORY_FINAL_STATUS_UNKNOWN = "HISTORY_FINAL_STATUS_UNKNOWN",
  HISTORY_FINAL_STATUS_INFERRED = "HISTORY_FINAL_STATUS_INFERRED",
  HISTORY_LEGACY_DISPLAY_ONLY = "HISTORY_LEGACY_DISPLAY_ONLY",
}

local REASON_DIAGNOSTIC_FALLBACKS = {
  RC_ABSENT = "RCLootCouncil is absent; Dibs is running in Standalone mode.",
  RC_DISABLED = "RCLootCouncil is disabled; Dibs is running in Standalone mode.",
  RC_INSTANCE_UNAVAILABLE = "RCLootCouncil was detected but its addon instance is unavailable.",
  RC_ENABLED_STATE_UNVERIFIABLE = "RCLootCouncil enabled state could not be verified.",
  RC_MASTER_LOOTER_UNVERIFIABLE = "The current RCLootCouncil Master Looter could not be verified.",
  RC_AWARD_CALLBACK_UNAVAILABLE = "RCLootCouncil does not expose the required award callback.",
  RC_AWARD_IDENTITY_UNAVAILABLE = "RCLootCouncil did not expose a stable award identity.",
  RC_RESPONSE_UNSUPPORTED = "RCLootCouncil response mapping is unsupported.",
  RC_VERSION_UNKNOWN = "RCLootCouncil did not expose a version supported by the award adapter.",
  RC_VERSION_UNSUPPORTED = "This RCLootCouncil version is not approved for automatic award evidence.",
  RC_AWARD_PROFILE_UNSUPPORTED = "RCLootCouncil award evidence is disabled for this adapter profile.",
  RC_AWARD_CALLBACK_UNSUPPORTED = "This RCLootCouncil award callback is not part of the supported adapter contract.",
  AWARD_EVIDENCE_CONFLICT = "The same RCLootCouncil award identity carried different evidence; manual review is required.",
  AWARD_EVIDENCE_UNSUPPORTED = "RCLootCouncil award evidence is not available for automatic Dib consumption.",
  RC_OPERATIONAL = "RCLootCouncil integration is operational.",
  AWARD_INVALID = "The finalized award payload is incomplete.",
  NON_DIB_RESPONSE = "The award response was not an explicit DIB.",
  AMBIGUOUS_RESPONSE = "The award response contained conflicting values.",
  EMPTY_RESPONSE = "The award response was empty.",
  AWARD_TEST_MODE = "Test awards cannot consume production Dibs.",
  AWARD_INVALID_ITEM = "The award item identity is missing or malformed.",
  AWARD_PERSONAL_ITEM = "Personal Catalyst items cannot consume Dibs.",
  STANDALONE_MODE = "Automatic award accounting is disabled in Standalone mode.",
  AWARD_IDENTITY_UNAVAILABLE = "The finalized award identity could not be verified.",
  AWARD_IDENTITY_AMBIGUOUS = "More than one history entry matched this award; no Dib was consumed.",
  READINESS_BLOCKED = "Raid readiness blocked automatic Dibs consumption until the live award can be verified.",
  HISTORY_IDENTITY_REQUIRED = "A stable history identity is required.",
  HISTORY_GUIDED_CONFIRM_REQUIRED = "Guided confirmation requires a final award and an explicit response alias.",
  HISTORY_MANUAL_ACK_REQUIRED = "Manual confirmation requires explicit acknowledgement.",
  HISTORY_REASON_REQUIRED = "A reason is required for manual historical confirmation.",
  HISTORY_NO_HISTORY = "RCLootCouncil history is unavailable in this session.",
  HISTORY_NO_ALIASES = "Add at least one exact response alias before searching.",
  HISTORY_INVALID_DATE_RANGE = "The history date range is invalid.",
  HISTORY_ALREADY_ACCOUNTED = "This historical award is already accounted for.",
  HISTORY_NON_FINAL = "This history row is not a finalized award.",
  HISTORY_UNSUPPORTED = "This history row is missing a required identity.",
  HISTORY_RESPONSE_IDENTITY_AMBIGUOUS = "The response label maps to more than one RCLootCouncil response identity.",
  HISTORY_REJECTED_BY_OFFICER = "Rejected by an Officer during reconciliation.",
  HISTORY_FINAL_STATUS_UNKNOWN = "The finalization status is unavailable; manual review is required.",
  HISTORY_FINAL_STATUS_INFERRED = "Finalization was inferred from the recorded RCLootCouncil history entry; confirmation is still required.",
  HISTORY_LEGACY_DISPLAY_ONLY = "This legacy synthetic Dibs row is display-only and cannot consume a Dib.",
}

local function reasonDiagnostic(reasonCode)
  local key = REASON_DIAGNOSTIC_KEYS[reasonCode]
  return text(key, REASON_DIAGNOSTIC_FALLBACKS[reasonCode] or tostring(reasonCode or "Integration action ignored."))
end

-- B09 began with a fixture-only profile. This exact-release pilot candidate
-- remains unapproved for production until its live Retail checklist passes.
local AWARD_ADAPTER_PROFILES = {
  DIBS_RCLC_AWARD_TEST_V1 = {
    id = "DIBS_RCLC_AWARD_TEST_V1",
    rcVersion = "DIBS_TEST_RCLC_AWARD_V1",
    callback = "RCMLAwardSuccess",
    evidenceSchemaVersion = 1,
    finalStatuses = { awarded = "FINAL_AWARD" },
  },
  DIBS_RCLC_RETAIL_3_23_3 = {
    id = "DIBS_RCLC_RETAIL_3_23_3",
    rcVersion = "3.23.3",
    metadataVersion = "3.23.3",
    callback = "RCMLAwardSuccess",
    evidenceSchemaVersion = 1,
    finalStatuses = { normal = "FINAL_AWARD" },
    identitySource = "history",
  },
}

local function detectedRCVersion(rc)
  local value = type(rc) == "table" and (rc.version or rc.VERSION or rc.revision) or nil
  if value == nil then
    local getMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or _G.GetAddOnMetadata
    if type(getMetadata) == "function" then
      local ok, metadataVersion = pcall(getMetadata, "RCLootCouncil", "Version")
      if ok then value = metadataVersion end
    end
  end
  value = value == nil and nil or tostring(value)
  return value ~= "" and value or nil
end

local function detectAwardAdapterProfile(rc)
  local version = detectedRCVersion(rc)
  if not version then return nil, "RC_VERSION_UNKNOWN", version end
  local profile = AWARD_ADAPTER_PROFILES[tostring(rc and rc.dibsAdapterProfile or "")]
  if not profile then
    for _, candidate in pairs(AWARD_ADAPTER_PROFILES) do
      if candidate.metadataVersion == version then
        profile = candidate
        break
      end
    end
  end
  if not profile then return nil, "RC_VERSION_UNSUPPORTED", version end
  if version ~= profile.rcVersion then return nil, "RC_VERSION_UNSUPPORTED", version end
  if type(rc.RegisterMessage) ~= "function" then return nil, "RC_AWARD_CALLBACK_UNAVAILABLE", version end
  if not hasAwardIdentitySurface(rc, profile) then return nil, "RC_AWARD_IDENTITY_UNAVAILABLE", version end
  return profile, nil, version
end

local function adapterEvidenceState()
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  db.rclootcouncilAdapter = db.rclootcouncilAdapter or { schema = 1, evidence = {} }
  db.rclootcouncilAdapter.evidence = db.rclootcouncilAdapter.evidence or {}
  return db.rclootcouncilAdapter
end

local function evidenceFingerprint(evidence)
  return table.concat({ tostring(evidence.adapterProfile), tostring(evidence.rcVersion),
    tostring(evidence.callback), tostring(evidence.semanticStatus), tostring(evidence.recipient),
    tostring(evidence.itemID), tostring(evidence.itemLink), tostring(evidence.response),
    tostring(evidence.awardRef) }, "|")
end

local function capabilitySnapshot()
  local snapshot = {
    state = "absent",
    checkedAt = nowSeconds(),
    addonLoaded = false,
    capabilities = {},
    reasonCode = nil,
    observedVersion = nil,
    compatibility = {
      supportedRelease = "RCLootCouncil Retail 3.x-shaped capability surface",
      historyReadOnly = true,
      liveSessionSync = false,
    },
  }

  if not isLoaded() then
    snapshot.reasonCode = "RC_ABSENT"
    return snapshot
  end
  snapshot.addonLoaded = true

  local rc = getRC()
  if type(rc) ~= "table" then
    snapshot.state = "degraded"
    snapshot.reasonCode = "RC_INSTANCE_UNAVAILABLE"
    return snapshot
  end
  snapshot.observedVersion = detectedRCVersion(rc)
  if rc.enabled == false then
    snapshot.reasonCode = "RC_DISABLED"
    return snapshot
  end
  if rc.enabled ~= true then
    snapshot.state = "degraded"
    snapshot.reasonCode = "RC_ENABLED_STATE_UNVERIFIABLE"
    return snapshot
  end

  snapshot.capabilities.discovery = true
  snapshot.capabilities.enabledState = true
  local profile, profileReason = detectAwardAdapterProfile(rc)
  snapshot.adapter = {
    identity = profile and profile.id or "unsupported",
    version = snapshot.observedVersion,
    state = profile and "AVAILABLE" or "UNSUPPORTED",
    reasonCode = profileReason,
    evidenceSchemaVersion = profile and profile.evidenceSchemaVersion or nil,
  }
  snapshot.capabilities.masterLooter = playerIdentity(rc.masterLooter) ~= nil
  snapshot.capabilities.awardCallback = type(rc.RegisterMessage) == "function"
    and Dibs.RCLootCouncil.callbackOwner == rc
  snapshot.capabilities.awardIdentity = hasAwardIdentitySurface(rc, profile)
  snapshot.capabilities.responseValidation = type(Dibs.RCLootCouncil.IsDibResponse) == "function"
  snapshot.capabilities.awardEvidence = profile ~= nil and snapshot.capabilities.awardCallback
  snapshot.capabilities.uiProjection = true

  if not snapshot.capabilities.masterLooter then
    snapshot.state = "degraded"
    snapshot.reasonCode = "RC_MASTER_LOOTER_UNVERIFIABLE"
  elseif not snapshot.capabilities.awardCallback and profile ~= nil then
    snapshot.state = "degraded"
    snapshot.reasonCode = "RC_AWARD_CALLBACK_UNAVAILABLE"
  elseif not snapshot.capabilities.awardIdentity then
    snapshot.state = "degraded"
    snapshot.reasonCode = "RC_AWARD_IDENTITY_UNAVAILABLE"
  elseif not snapshot.capabilities.responseValidation then
    snapshot.state = "unsupported"
    snapshot.reasonCode = "RC_RESPONSE_UNSUPPORTED"
  else
    snapshot.state = "operational"
    -- An unsupported award-evidence profile does not disable B08's optional
    -- UI projection or standalone Dibs. Its automation sub-capability remains
    -- explicitly unavailable in `snapshot.adapter`.
    snapshot.reasonCode = "RC_OPERATIONAL"
  end
  return snapshot
end

---@return table capabilities Capability probe with authority and callback flags.
function Dibs.RCLootCouncil.GetCapabilities()
  return capabilitySnapshot()
end

function Dibs.RCLootCouncil.GetAwardAdapterStatus()
  local snapshot = capabilitySnapshot()
  return {
    identity = snapshot.adapter and snapshot.adapter.identity or "unsupported",
    state = snapshot.adapter and snapshot.adapter.state or "UNAVAILABLE",
    reasonCode = snapshot.adapter and snapshot.adapter.reasonCode,
    detectedVersion = snapshot.observedVersion,
    awardEvidence = snapshot.capabilities and snapshot.capabilities.awardEvidence == true,
  }
end

function Dibs.RCLootCouncil.GetAvailability()
  return capabilitySnapshot().state
end

function Dibs.RCLootCouncil.IsAvailable()
  return Dibs.RCLootCouncil.GetAvailability() == "operational"
end

function Dibs.RCLootCouncil.GetMasterLooter()
  local rc = getRC()
  return rc and (rc.masterLooter or rc.masterLooterName) or nil
end

function Dibs.RCLootCouncil.IsMasterLooter(actor)
  local master = Dibs.RCLootCouncil.GetMasterLooter()
  local actorId = playerIdentity(actor or (Dibs.GetPlayerName and Dibs.GetPlayerName() or nil))
  local masterId = playerIdentity(master)
  return actorId ~= nil and masterId ~= nil and actorId == masterId
end

---@param actionId string Authoritative action identifier.
---@param actor string|nil Actor identity.
---@return table decision RC capability/authority decision.
function Dibs.RCLootCouncil.EvaluateAuthority(actionId, actor)
  local before = Dibs.RCLootCouncil.GetAvailability()
  local actorId = actor == nil and Dibs.Permissions.CanonicalPlayerId(nil) or playerIdentity(actor)
  if before ~= "operational" or not actorId then
    return { allowed = false, authority = "rclootcouncil", availability = before, actionId = actionId, actorId = actorId, reasonCode = actorId and "RC_AUTHORITY_UNVERIFIABLE" or "INVALID_ACTOR", diagnostic = text("AUTHORITY_RC_UNVERIFIABLE", "RCLootCouncil authority could not be verified.") }
  end
  local rc = getRC()
  local masterId = rc and playerIdentity(rc.masterLooter)
  local localId = Dibs.Permissions.CanonicalPlayerId(nil)
  local localNameId = Dibs.Permissions.CanonicalPlayerId(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
  local actorIsLocal = (localId and string.lower(tostring(actorId)) == string.lower(tostring(localId)))
    or (localNameId and string.lower(tostring(actorId)) == string.lower(tostring(localNameId)))
  if not actorIsLocal then
    return { allowed = false, authority = "rclootcouncil", availability = before, actionId = actionId, actorId = actorId, reasonCode = "RC_ACTOR_NOT_LOCAL", diagnostic = text("AUTHORITY_RC_NOT_LOCAL", "Only the local RCLootCouncil Master Looter may finalize this action.") }
  end
  local after = Dibs.RCLootCouncil.GetAvailability()
  local currentRC = getRC()
  local currentMasterId = currentRC and playerIdentity(currentRC.masterLooter)
  if after ~= before or not masterId or currentMasterId ~= masterId then
    return { allowed = false, authority = "rclootcouncil", availability = "degraded", actionId = actionId, actorId = actorId, reasonCode = "RC_STATE_CHANGED", diagnostic = text("AUTHORITY_RC_STATE_CHANGED", "RCLootCouncil authority changed during evaluation.") }
  end
  local actorName = playerNameIdentity(actor)
  local masterName = playerNameIdentity(rc.masterLooter)
  local allowed = actorId == masterId or (actorName ~= nil and masterName ~= nil and actorName == masterName)
  return { allowed = allowed, authority = "rclootcouncil", availability = before, actionId = actionId, actorId = actorId, reasonCode = allowed and "RC_AUTHORIZED" or "RC_NOT_MASTER_LOOTER", diagnostic = allowed and text("AUTHORITY_RC_AUTHORIZED", "Authorized by RCLootCouncil.") or text("AUTHORITY_RC_NOT_MASTER_LOOTER", "Only the current RCLootCouncil Master Looter may perform this action.") }
end

function Dibs.RCLootCouncil.CanUseDibResponse(playerName, itemID)
  local status = Dibs.RCLootCouncil.GetStatusForCandidate(playerName, itemID)
  return status.canUseDib == true
end

getCandidateStatus = function(playerName, itemID, responseType, options, balanceProjection)
  options = type(options) == "table" and options or {}
  local name = playerName or Dibs.GetPlayerName()
  local targetItem = tonumber(itemID)
  local seasonId = options.seasonId or (Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId())
  local snapshotMatches = type(balanceProjection) == "table" and balanceProjection.available == true
    and balanceProjection.seasonId == seasonId
    and string.lower(tostring(balanceProjection.canonicalName or "")) == string.lower(tostring(name or ""))
    and tonumber(balanceProjection.canonicalBalance or balanceProjection.balance) ~= nil
    and tonumber(balanceProjection.pendingDibReservations) ~= nil
  local canonicalBalance, pendingDibReservations
  if snapshotMatches then
    canonicalBalance = tonumber(balanceProjection.canonicalBalance or balanceProjection.balance)
    pendingDibReservations = tonumber(balanceProjection.pendingDibReservations)
  else
    canonicalBalance = Dibs.Ledger and Dibs.Ledger.GetBalance(name, seasonId) or 0
    pendingDibReservations = Dibs.Ledger and Dibs.Ledger.GetPendingDibReservations
      and Dibs.Ledger.GetPendingDibReservations(name, seasonId) or 0
  end
  local availableBalance = math.max(0, (tonumber(canonicalBalance) or 0) - (tonumber(pendingDibReservations) or 0))
  local typeKey = normalizeTypeKey(responseType)
  -- Resolve the semantic item family as well as the RCLC response type. This
  -- prevents a personal Catalyst item from falling through an equip-slot or
  -- default policy and receiving a Dibs action.
  local typeEnabled = Dibs.RCLootCouncil.IsItemDibTypeAllowed(targetItem, typeKey)
  local semanticFamily = Dibs.RCLootCouncil.GetItemSemanticFamily
    and Dibs.RCLootCouncil.GetItemSemanticFamily(targetItem, typeKey) or nil
  local eligibilityDecision
  if (semanticFamily == "TOKEN" or semanticFamily == "TOKEN_SET" or semanticFamily == "CATALYST")
    and Dibs.CharacterEligibility and Dibs.CharacterEligibility.Evaluate then
    eligibilityDecision = Dibs.CharacterEligibility.Evaluate({
      itemID = targetItem, responseType = typeKey, family = semanticFamily,
      difficulty = options.difficulty, slot = options.slot, tokenGroup = options.tokenGroup,
      classID = options.classID, upgradeTrack = options.upgradeTrack, isMainSpec = options.isMainSpec,
    }, name, options.seasonId)
  end
  local publicPreDibsEnabled = Dibs.PreDibs and Dibs.PreDibs.IsPublicEnabled and Dibs.PreDibs.IsPublicEnabled() == true
  local preDib, hasPriority
  local indexedPreDibs = options.confirmedPreDibsByItem and options.confirmedPreDibsByItem[targetItem]
  if type(options.confirmedPreDibsByItem) == "table" then
    if type(indexedPreDibs) == "table" then
      for _, request in ipairs(indexedPreDibs.requests) do
        hasPriority = true
        if not preDib and request.seasonId == seasonId and samePreDibPlayer(request.playerName, name) then
          preDib = request
        end
      end
    end
  elseif targetItem and Dibs.PreDibs and type(Dibs.PreDibs.GetCandidateRequestSummary) == "function" then
    preDib, hasPriority = Dibs.PreDibs.GetCandidateRequestSummary(name, targetItem, seasonId)
  elseif targetItem and Dibs.PreDibs then
    preDib = Dibs.PreDibs.GetConfirmedRequestForPlayer(name, targetItem)
    hasPriority = false
    for _, request in ipairs(Dibs.PreDibs.GetRequestsForItem(targetItem)) do
      if request.status == "confirmed" then hasPriority = true break end
    end
  end
  hasPriority = hasPriority == true
  local lockedOutByPreDib = hasPriority and preDib == nil
  local protectedLootAllowed = not eligibilityDecision
    or eligibilityDecision.outcome == "allow" or eligibilityDecision.outcome == "warn"
  -- Public Pre-Dibs only controls whether players may submit reservations.
  -- A confirmed reservation by another player locks the item; otherwise a
  -- normal Dib remains available to every candidate with balance.
  local eligible = false
  if typeEnabled and protectedLootAllowed and not lockedOutByPreDib then
    eligible = ((tonumber(availableBalance) or 0) > 0 or preDib ~= nil)
  end
  local state = "none"
  if not typeEnabled then
    state = "type-disabled"
  elseif lockedOutByPreDib then
    state = "pre-dib-locked"
  elseif pendingDibReservations > 0 and (tonumber(availableBalance) or 0) <= 0 then
    state = "dib-pending-commit"
  elseif preDib then
    state = "pre-dib"
  elseif eligible then
    state = "dib-available"
  elseif (tonumber(availableBalance) or 0) > 0 then
    state = "ineligible"
  elseif typeEnabled and protectedLootAllowed then
    state = "no-dibs-available"
  end
  if eligibilityDecision and not protectedLootAllowed then
    state = "eligibility-" .. tostring(eligibilityDecision.outcome or "review")
  end
  return {
    playerName = name,
    itemID = targetItem,
    responseType = typeKey,
    dibTypeEnabled = typeEnabled,
    balance = tonumber(canonicalBalance) or 0,
    availableBalance = tonumber(availableBalance) or 0,
    canonicalBalance = tonumber(canonicalBalance) or 0,
    pendingDibReservations = tonumber(pendingDibReservations) or 0,
    hasDibs = (tonumber(canonicalBalance) or 0) > 0,
    hasAvailableDibs = (tonumber(availableBalance) or 0) > 0,
    hasPreDib = preDib ~= nil,
    hasAnyConfirmedPreDib = hasPriority,
    publicPreDibsEnabled = publicPreDibsEnabled,
    lockedOutByPreDib = lockedOutByPreDib,
    canUseDib = eligible,
    status = state,
    preDibRequest = preDib,
    semanticFamily = semanticFamily,
    eligibility = eligibilityDecision,
  }
end

function Dibs.RCLootCouncil.GetStatusForCandidate(playerName, itemID, responseType, options)
  return getCandidateStatus(playerName, itemID, responseType, options, nil)
end

function Dibs.RCLootCouncil.ValidateResponse(playerName, itemID, response)
  if response ~= "DIB" then return true end
  return Dibs.RCLootCouncil.CanUseDibResponse(playerName, itemID)
end

local function getAwardIdentity(rc, session, winner, itemID, itemLink, profile, historyId)
  if profile and profile.identitySource == "history" then
    local ml = getRCMLModule(rc)
    local entry = ml and ml.lootTable and ml.lootTable[tonumber(session)]
    local history = entry and entry.history
    local historyItemID = history and tonumber(tostring(history.lootWon or ""):match("item:(%d+)"))
    local historyResponse = history and normalizeDibResponse(history.response, rc)
    if historyId and history and tostring(history.id) == tostring(historyId)
      and historyItemID == tonumber(itemID) and historyResponse == "DIB"
    then
      return "history:" .. tostring(historyId)
    end
    return nil, "AWARD_IDENTITY_UNAVAILABLE"
  end
  -- The fixture profile avoids RC's mutable loot table and history. Its stable
  -- session identity and callback session form a deterministic evidence key.
  local sessionKey = stableSessionIdentity(rc)
  local winnerId = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId
    and Dibs.Permissions.CanonicalPlayerId(winner) or playerNameIdentity(winner)
  if sessionKey and winnerId and tostring(winner):find("-", 1, true) and tonumber(itemID)
    and (type(session) == "string" or type(session) == "number") and tostring(session) ~= ""
  then
    return "session:" .. sessionKey .. ":" .. tostring(session or "unknown") .. ":"
      .. tostring(winnerId) .. ":" .. tostring(tonumber(itemID))
  end
  return nil, "AWARD_IDENTITY_UNAVAILABLE"
end

local function ignoredAward(reasonCode)
  local diagnostic = reasonDiagnostic(reasonCode)
  if Dibs.DebugLogs and type(Dibs.DebugLogs.Add) == "function" then
    Dibs.DebugLogs.Add("RCLootCouncil", 3, tostring(reasonCode or "INTEGRATION_IGNORED"))
  end
  return { ok = false, ignored = true, outcome = "ignored", reasonCode = reasonCode, diagnostic = diagnostic }
end

local function getAwardResponseType(rc, session)
  local sources = { rc, getRCMLModule(rc) }
  for _, source in ipairs(sources) do
    local lootTable = source and source.lootTable
    local entry = type(lootTable) == "table" and lootTable[tonumber(session)] or nil
    local item = entry and entry.item
    if type(item) == "table" then
      return item.typeCode or item.equipLoc or item.responseType
    end
  end
  return nil
end

removeDibFromSet = function(buttons, responses)
  if type(buttons) ~= "table" and type(responses) ~= "table" then return false end
  local activeCount = tonumber(buttons and buttons.numButtons)
    or tonumber(responses and responses.numButtons)
    or math.max(#(buttons or {}), #(responses or {}))
  local buttonIndex = findDibButtonIndex(buttons, activeCount)
  local responseIndex = findDibResponseIndex(responses, activeCount)
  if not buttonIndex and not responseIndex then return false end
  if buttonIndex then removeArrayIndex(buttons, buttonIndex) end
  if responseIndex then removeArrayIndex(responses, responseIndex) end
  if type(buttons) == "table" then buttons.numButtons = math.max(0, activeCount - 1) end
  if type(responses) == "table" then responses.numButtons = math.max(0, activeCount - 1) end
  return true
end

local function normalizeAwardEvidence(callback, session, winner, status, itemLink, responseText, historyId)
  local rc = getRC()
  local profile, profileReason, rcVersion = detectAwardAdapterProfile(rc)
  if not profile then return nil, profileReason or "AWARD_EVIDENCE_UNSUPPORTED" end
  if callback ~= profile.callback then return nil, "RC_AWARD_CALLBACK_UNSUPPORTED" end
  if not winner or not itemLink then return nil, "AWARD_INVALID" end
  local normalizedResponse, responseReason = normalizeDibResponse(responseText, rc)
  if not normalizedResponse then return nil, responseReason or "NON_DIB_RESPONSE" end
  local statusKey = string.lower(tostring(status or ""))
  local semanticStatus = profile.finalStatuses[statusKey]
  if semanticStatus ~= "FINAL_AWARD" then return nil, "AWARD_STATUS_UNSUPPORTED" end
  local itemID = tonumber(tostring(itemLink):match("item:(%d+)"))
  if not itemID then return nil, "AWARD_INVALID_ITEM" end
  local responseType = getAwardResponseType(rc, session)
  local sharedValidation = Dibs.RCLootCouncil.ValidateAwardInput({
    itemID = itemID,
    itemLink = itemLink,
    winner = winner,
    response = normalizedResponse,
    responseType = responseType,
    status = status,
  })
  if not sharedValidation.ok then return nil, sharedValidation.reasonCode or "AWARD_INVALID" end
  local ref, identityReason = getAwardIdentity(rc, session, winner, itemID, itemLink, profile, historyId)
  if not ref then return nil, identityReason or "AWARD_IDENTITY_UNAVAILABLE" end
  local recipient = playerNameIdentity(winner)
  if not recipient or not tostring(winner):find("-", 1, true) then return nil, "AWARD_IDENTITY_UNAVAILABLE" end
  local evidence = {
    evidenceSchemaVersion = profile.evidenceSchemaVersion,
    adapterProfile = profile.id, rcVersion = rcVersion, callback = callback,
    semanticStatus = semanticStatus, rawStatus = statusKey, recipient = recipient,
    playerName = tostring(winner), itemID = itemID, itemLink = tostring(itemLink),
    response = normalizedResponse, responseType = responseType, awardRef = ref,
    evidenceId = "rclc:" .. ref, sessionId = stableSessionIdentity(rc),
    provenance = "RCLootCouncil callback / " .. profile.id,
  }
  return evidence
end

local function normalizeIndependentAwardEvidence(callback, session, winner, status, itemLink, responseText, historyId)
  local rc = getRC()
  local profile, profileReason, rcVersion = detectAwardAdapterProfile(rc)
  if not profile then return nil, profileReason or "AWARD_EVIDENCE_UNSUPPORTED" end
  if callback ~= profile.callback then return nil, "RC_AWARD_CALLBACK_UNSUPPORTED" end
  if not winner or not itemLink then return nil, "AWARD_INVALID" end
  local statusKey = string.lower(tostring(status or ""))
  if profile.finalStatuses[statusKey] ~= "FINAL_AWARD" then return nil, "AWARD_STATUS_UNSUPPORTED" end
  local itemID = tonumber(tostring(itemLink):match("item:(%d+)"))
  if not itemID then return nil, "AWARD_INVALID_ITEM" end
  local response, responseReason = normalizeDibResponse(responseText, rc)
  local isDib = response == "DIB"
  local responseTextNormalized = tostring(responseText or ""):match("^%s*(.-)%s*$")
  if responseTextNormalized == "" then return nil, "AWARD_RESPONSE_UNAVAILABLE" end
  local responseType = getAwardResponseType(rc, session)
  local ref
  if isDib then
    local evidence, reason = normalizeAwardEvidence(callback, session, winner, status, itemLink, responseText, historyId)
    if not evidence then return nil, reason end
    return evidence, true
  elseif responseReason == "AMBIGUOUS_RESPONSE" then
    return nil, responseReason
  elseif profile.identitySource == "history" then
    local ml = getRCMLModule(rc)
    local entry = ml and ml.lootTable and ml.lootTable[tonumber(session)]
    local history = entry and entry.history
    local historyItemID = history and tonumber(tostring(history.lootWon or ""):match("item:(%d+)"))
    local historyResponse = tostring(history and history.response or ""):match("^%s*(.-)%s*$")
    if not historyId or not history or tostring(history.id) ~= tostring(historyId)
      or historyItemID ~= itemID or string.lower(historyResponse or "") ~= string.lower(responseTextNormalized) then
      return nil, "AWARD_IDENTITY_UNAVAILABLE"
    end
    ref = "history:" .. tostring(historyId)
  else
    local identityReason
    ref, identityReason = getAwardIdentity(rc, session, winner, itemID, itemLink, profile, historyId)
    if not ref then return nil, identityReason or "AWARD_IDENTITY_UNAVAILABLE" end
  end
  local recipient = playerNameIdentity(winner)
  if not recipient or not tostring(winner):find("-", 1, true) then return nil, "AWARD_IDENTITY_UNAVAILABLE" end
  return {
    evidenceSchemaVersion = profile.evidenceSchemaVersion,
    adapterProfile = profile.id, rcVersion = rcVersion, callback = callback,
    semanticStatus = "FINAL_AWARD", recipient = recipient, playerName = tostring(winner),
    itemID = itemID, itemLink = tostring(itemLink), response = response or responseTextNormalized,
    responseType = responseType, awardRef = ref, evidenceId = "rclc:" .. ref,
  }, false
end

-- Narrow award-adapter entry point. It admits only a documented callback from
-- an exact profile, persists no RC table, and can reach accounting solely via
-- the protected command boundary.
function Dibs.RCLootCouncil.HandleAwardCallback(callback, session, winner, status, itemLink, responseText, historyId)
  if Dibs.IndependentRaid and Dibs.IndependentRaid.IsSessionActive and Dibs.IndependentRaid.IsSessionActive() then
    local evidence, isDibOrReason = normalizeIndependentAwardEvidence(
      callback, session, winner, status, itemLink, responseText, historyId)
    if not evidence then return ignoredAward(isDibOrReason) end
    return Dibs.IndependentRaid.RecordAward(evidence.playerName, evidence.itemID, evidence.itemLink,
      isDibOrReason, evidence)
  end
  if not Dibs.ProtectedActions then return ignoredAward("AWARD_INVALID") end
  local mode = Dibs.Permissions and Dibs.Permissions.GetInstallationMode and Dibs.Permissions.GetInstallationMode() or "AUTO"
  if mode == "STANDALONE" then return ignoredAward("STANDALONE_MODE") end
  local evidence, reasonCode = normalizeAwardEvidence(callback, session, winner, status, itemLink, responseText, historyId)
  if not evidence then return ignoredAward(reasonCode) end
  local state = adapterEvidenceState()
  local fingerprint = evidenceFingerprint(evidence)
  local existing = state.evidence[evidence.evidenceId]
  if existing then
    if existing.fingerprint ~= fingerprint then return ignoredAward("AWARD_EVIDENCE_CONFLICT") end
    return { ok = true, duplicate = true, outcome = "duplicate", reasonCode = "IDEMPOTENT_EVIDENCE", evidenceId = evidence.evidenceId }
  end
  -- Persist a Dibs-owned, normalized receipt before the protected path so a
  -- duplicate or late callback cannot silently create a second consumption.
  state.evidence[evidence.evidenceId] = {
    fingerprint = fingerprint, receivedAt = time(), adapterProfile = evidence.adapterProfile,
    rcVersion = evidence.rcVersion, callback = evidence.callback, semanticStatus = evidence.semanticStatus,
    recipient = evidence.recipient, itemID = evidence.itemID, awardRef = evidence.awardRef,
  }
  local actor = Dibs.GetPlayerName and Dibs.GetPlayerName() or nil
  local result = Dibs.ProtectedActions.FinalizeAward(actor, {
    awardRef = evidence.awardRef, evidenceId = evidence.evidenceId, playerName = evidence.playerName,
    itemID = evidence.itemID, itemLink = evidence.itemLink, sourceStatus = "FINAL_AWARD",
    finalized = true, source = "rclootcouncil", response = evidence.response,
    responseType = evidence.responseType, responseValidated = true, evidenceValidated = true,
    evidenceSchemaVersion = evidence.evidenceSchemaVersion, adapterProfile = evidence.adapterProfile,
    semanticStatus = evidence.semanticStatus, provenance = evidence.provenance,
  })
  state.evidence[evidence.evidenceId].outcome = result and result.outcome or "PENDING_RECONCILIATION"
  state.evidence[evidence.evidenceId].reasonCode = result and result.reasonCode or "PROTECTED_ACTION_UNAVAILABLE"
  if result and result.ok == false and Dibs.DebugLogs and type(Dibs.DebugLogs.Add) == "function" then
    Dibs.DebugLogs.Add("RCLootCouncil", 2, tostring(result.reasonCode or "AWARD_REJECTED"))
  end
  return result
end

function Dibs.RCLootCouncil.OnAwardSuccess(_, session, winner, status, itemLink, responseText)
  local rc = getRC()
  local profile = detectAwardAdapterProfile(rc)
  if profile and profile.identitySource == "history"
    and profile.finalStatuses[string.lower(tostring(status or ""))] == "FINAL_AWARD"
  then
    local ml = getRCMLModule(rc)
    local sessionIndex = tonumber(session)
    local entry = ml and ml.lootTable and sessionIndex and ml.lootTable[sessionIndex]
    if type(entry) ~= "table" or (entry.history and entry.history.id) then
      return ignoredAward("AWARD_IDENTITY_UNAVAILABLE")
    end
    if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
      return ignoredAward("AWARD_IDENTITY_UNAVAILABLE")
    end
    local itemID = tonumber(tostring(itemLink or ""):match("item:(%d+)"))
    C_Timer.After(0, function()
      local history = entry.history
      local historyItemID = history and tonumber(tostring(history.lootWon or ""):match("item:(%d+)"))
      local historyResponse = history and normalizeDibResponse(history.response, rc) or nil
      local eventResponse = normalizeDibResponse(responseText, rc)
      if not history or not history.id or not itemID or historyItemID ~= itemID
        or not historyResponse or historyResponse ~= eventResponse
      then
        ignoredAward("AWARD_IDENTITY_UNAVAILABLE")
        return
      end
      Dibs.RCLootCouncil.HandleAwardCallback("RCMLAwardSuccess", session, winner,
        status, itemLink, responseText, history.id)
    end)
    return { ok = true, pending = true, outcome = "AWARD_EVIDENCE_PENDING", reasonCode = "AWARD_HISTORY_PENDING" }
  end
  return Dibs.RCLootCouncil.HandleAwardCallback("RCMLAwardSuccess", session, winner, status, itemLink, responseText)
end

function Dibs.RCLootCouncil.Initialize()
  local rc = getRC()
  if type(rc) ~= "table" then return false end
  installCosmeticResponseCodeGenerator(rc)
  local profile = detectAwardAdapterProfile(rc)
  if profile and type(rc.RegisterMessage) == "function" and Dibs.RCLootCouncil.callbackOwner ~= rc then
    local ok, result = pcall(rc.RegisterMessage, rc, "RCMLAwardSuccess", Dibs.RCLootCouncil.OnAwardSuccess)
    if ok and result ~= false then
      Dibs.RCLootCouncil.callbackOwner = rc
    else
      Dibs.RCLootCouncil.callbackOwner = nil
    end
  end
  if Dibs.RCLootCouncil.initialized then
    -- Re-run only idempotent probes when RC modules or frames become
    -- available after Dibs.  No Dibs state is recreated or migrated here.
    installForcedDibConfigHook()
    installLootFrameHook()
    installVotingFrameColumns()
    ensureRuntimeHooks(120)
    return true
  end
  installForcedDibConfigHook()
  installLootFrameHook()
  installVotingFrameColumns()
  ensureRuntimeHooks(120)
  Dibs.RCLootCouncil.initialized = true
  return true
end

function Dibs.RCLootCouncil.TryUseRCModule()
  return Dibs.RCLootCouncil.Initialize()
end

function Dibs.RCLootCouncil.GetLocalStatus()
  local capabilities = capabilitySnapshot()
  return {
    availability = capabilities.state,
    status = capabilities.state,
    reasonCode = capabilities.reasonCode,
    capabilities = capabilities.capabilities,
    compatibility = capabilities.compatibility,
    diagnostic = reasonDiagnostic(capabilities.reasonCode),
    observedVersion = capabilities.observedVersion,
    adapter = capabilities.adapter,
    automaticConsumption = capabilities.capabilities.awardEvidence == true,
    protocolVersion = Dibs.PROTOCOL_VERSION,
    initialized = Dibs.RCLootCouncil.initialized == true,
  }
end

-- Build a read-only evidence link for a dispute.  This adapter deliberately
-- copies only stable award metadata supplied by the caller; it never exposes
-- live candidates/votes and never mutates RCLootCouncil history.
function Dibs.RCLootCouncil.GetAwardEvidence(context)
  context = type(context) == "table" and context or {}
  local status = Dibs.RCLootCouncil.GetLocalStatus()
  return {
    source = "rclootcouncil",
    provenance = "read-only RCLootCouncil projection",
    verified = false,
    automaticEligible = false,
    awardRef = context.awardRef,
    historyRef = context.historyRef,
    transactionRef = context.transactionRef,
    itemID = tonumber(context.itemID or context.itemId),
    itemLink = context.itemLink,
    itemName = context.itemName,
    playerName = context.winner or context.playerName,
    response = context.response or context.responseText,
    status = context.status or context.sourceStatus,
    seasonId = context.seasonId,
    timestamp = context.timestamp or context.createdAt,
    confidence = (context.awardRef or context.historyRef) and "high" or "medium",
    unavailableFields = status.availability == "operational" and {} or { "live_integration" },
    integrationStatus = status.availability,
    integrationReason = status.reasonCode,
  }
end

Dibs.RCLootCouncil.BuildAwardEvidence = Dibs.RCLootCouncil.GetAwardEvidence

-- Historical reconciliation -------------------------------------------------
-- This surface is deliberately read-only until an Officer explicitly confirms
-- an individual candidate through ProtectedActions.history.confirm.
local HISTORY_FINAL_STATES = {
  awarded = true, success = true, complete = true, finalized = true,
  normal = true, indirect = true, manually_added = true,
}

local function trimHistoryText(value)
  local textValue = tostring(value or ""):match("^%s*(.-)%s*$") or ""
  return textValue
end

function Dibs.RCLootCouncil.NormalizeResponseAlias(value)
  return string.upper(trimHistoryText(value))
end

local function splitAliases(value)
  local result, seen = {}, {}
  local function add(alias)
    local normalized = Dibs.RCLootCouncil.NormalizeResponseAlias(alias)
    if normalized ~= "" and not seen[normalized] then
      seen[normalized] = true
      table.insert(result, normalized)
    end
  end
  if type(value) == "table" then
    for _, alias in ipairs(value) do add(alias) end
  else
    for alias in tostring(value or ""):gmatch("[^,;\n]+") do add(alias) end
  end
  table.sort(result)
  return result
end

function Dibs.RCLootCouncil.NormalizeResponseAliases(value)
  return splitAliases(value)
end

local function reconciliationState()
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  db.reconciliation = db.reconciliation or {
    version = 1, sessions = {}, aliases = {}, aliasHistory = {}, decisions = {}, evidence = {}, evidenceIndex = {},
  }
  local state = db.reconciliation
  state.sessions = state.sessions or {}
  state.aliases = state.aliases or {}
  state.aliasHistory = state.aliasHistory or {}
  state.decisions = state.decisions or {}
  state.evidence = state.evidence or {}
  state.evidenceIndex = state.evidenceIndex or {}
  return state
end

function Dibs.RCLootCouncil.GetReconciliationAliases(seasonId)
  local state = reconciliationState()
  local aliases = state.aliases[tostring(seasonId or "")] or {}
  local result = {}
  for _, alias in ipairs(aliases) do result[#result + 1] = alias end
  return result
end

function Dibs.RCLootCouncil.SetReconciliationAliases(seasonId, aliases, actor)
  if not seasonId or not Dibs.Seasons or not Dibs.Seasons.GetById or not Dibs.Seasons.GetById(seasonId) then
    return nil, "SEASON_NOT_FOUND"
  end
  if not Dibs.Permissions or not Dibs.Permissions.Can or not Dibs.Permissions.Can("history.confirm", actor) then
    return nil, "GUILD_ADMIN_REQUIRED"
  end
  local normalized = splitAliases(aliases)
  if #normalized == 0 then return nil, "HISTORY_NO_ALIASES" end
  local state = reconciliationState()
  state.aliases[tostring(seasonId)] = normalized
  state.aliasHistory[#state.aliasHistory + 1] = {
    seasonId = tostring(seasonId), aliases = normalized,
    actorId = Dibs.Permissions.CanonicalPlayerId and Dibs.Permissions.CanonicalPlayerId(actor) or tostring(actor or ""),
    createdAt = time(),
  }
  return normalized
end

-- RCLootCouncil history can contain both rich WoW hyperlinks and compact
-- `item:ID...` tokens. Native history resolves the latter while rendering;
-- normalize them once for Dibs so the Officer table never exposes raw Hitem
-- strings and repeated searches do not ask the item API again.
local historyItemLinkCache = {}

local function isRichHistoryItemLink(value)
  return type(value) == "string" and value:find("|Hitem:", 1, true) ~= nil
end

local function historyItemInfo(row, itemID, rawLink)
  local link = type(rawLink) == "string" and rawLink or nil
  local name = row.itemName or row.itemDisplayName
  if isRichHistoryItemLink(link) then
    name = name or link:match("|h%[([^%]]+)%]|h")
    return link, name
  end
  -- Compact `item:ID...` values are identifiers, not renderable links. Keep
  -- the name for the fallback below but never pass the raw token to the UI.
  link = nil

  local id = tonumber(itemID)
  if id and historyItemLinkCache[id] then
    local cached = historyItemLinkCache[id]
    return cached.link, name or cached.name
  end

  -- GetItemInfo is normally immediate for an item already present in the
  -- RCLootCouncil history. Use it only for compact links and cache the result;
  -- this keeps a large reconciliation search from repeatedly triggering item
  -- lookups while still producing the same rich link as native history.
  if not name and id then
    local getter = type(_G.C_Item) == "table" and _G.C_Item.GetItemInfo or _G.GetItemInfo
    if type(getter) == "function" then
      local ok, resolvedName, resolvedLink = pcall(getter, id)
      if ok then
        name = resolvedName or name
        link = resolvedLink or link
      end
    end
  end

  local bracketName = type(rawLink) == "string" and rawLink:match("%[([^%]]+)%]") or nil
  if not name and bracketName and not bracketName:match("^H?item:") then
    name = bracketName
  end
  if id and not link then
    link = buildFallbackItemLink(id, name)
  end
  if id then
    historyItemLinkCache[id] = { link = link, name = name }
  end
  return link, name
end

local function historyItemId(row)
  return tonumber(row.itemID or row.itemId or row.itemIDValue) or parseItemID(row.lootWon or row.itemLink or row.item or row.link)
end

local function historyWinner(row, playerKey)
  -- RCLootCouncil stores each history entry under the awarded player's name,
  -- while `owner` is the original loot owner.  They are often different (for
  -- example, a tradeable item can be looted by the ML and awarded to another
  -- raider).  Treating `owner` as the winner makes every reconciliation row
  -- point at the looter instead of the person who actually won the item.
  return row.winner or row.winnerName or row.playerName or row.player or row.recipient or row.awardedTo or playerKey
end

local function historyStatus(row)
  return row.finalStatus or row.sourceStatus or row.awardStatus or row.status or (row.isAwarded and "awarded" or nil)
end

local function historyDifficulty(row)
  local value = row.difficultyName or row.difficultyText or row.difficulty or row.difficultyID
  if type(value) == "table" then value = value.name or value.text or value.label or value.id end
  if value == nil then return nil end
  local id = tonumber(value)
  if id and type(_G.GetDifficultyInfo) == "function" then
    local ok, name = pcall(_G.GetDifficultyInfo, id)
    if ok and name and trimHistoryText(name) ~= "" then return tostring(name) end
  end
  return value
end

local function historyVoteCount(row)
  local value = row.votes or row.voteCount or row.numVotes
  if type(value) == "table" then
    local count = #value
    if count == 0 then for _ in pairs(value) do count = count + 1 end end
    return count
  end
  return tonumber(value) or value
end

local function historyTimestamp(row)
  for _, key in ipairs({ "originalAwardTime", "timestamp", "createdAt", "timeStamp", "dateValue" }) do
    local value = tonumber(row[key])
    -- Zero is a common placeholder in imported/legacy rows, not a real
    -- award time. Keep it unavailable so the UI can show a useful label.
    if value and value > 0 then return value end
  end
  return nil
end

local function formatHistoryTimestamp(value, format)
  local numeric = tonumber(value)
  if not numeric or numeric <= 0 or type(_G.date) ~= "function" then return nil end
  local ok, formatted = pcall(_G.date, format or "%Y-%m-%d %H:%M:%S", numeric)
  if ok and formatted and trimHistoryText(formatted) ~= "" then return tostring(formatted) end
  return nil
end

local function historyTimestampText(row)
  local rawDate, rawTime = row.date or row.dateText or row.awardDate, row.clock or row.timeText or row.awardTime or row.time
  if rawDate == nil and rawTime == nil then
    rawDate = row.originalAwardTime or row.timestamp or row.createdAt or row.timeStamp or row.dateValue
  end
  local dateText, timeText = trimHistoryText(rawDate), trimHistoryText(rawTime)
  if dateText == "" then dateText = nil end
  if timeText == "" then timeText = nil end
  local numericDate, numericTime = tonumber(rawDate), tonumber(rawTime)
  if numericDate and numericDate > 100000000 then
    local formattedDate = formatHistoryTimestamp(numericDate)
    if formattedDate then
      if not timeText or timeText == "0" or tonumber(timeText) == 0 then return formattedDate end
      dateText = formattedDate:match("^(%S+)") or formattedDate
    end
  end
  if numericTime and numericTime > 100000000 then
    local formatted = formatHistoryTimestamp(numericTime)
    if formatted then
      timeText = formatted:match("%s(.+)$") or formatted
      if not dateText then return formatted end
    end
  end
  if dateText == "0" or tonumber(dateText) == 0 then dateText = nil end
  if timeText == "0" or tonumber(timeText) == 0 then timeText = nil end
  if timeText and timeText:match("^%d%d%d%d[%-/]") then return timeText end
  if dateText and timeText then return trimHistoryText(dateText) .. " " .. trimHistoryText(timeText) end
  if dateText then return trimHistoryText(dateText) end
  if timeText then return timeText end
  return nil
end

local function historyResponse(row)
  local value = row.responseText or row.responseName or row.response or row.responseType or row.responseID
  if type(value) == "table" then value = value.name or value.text or value.label or value.id end
  return value
end

local function historyRowsFromDB(historyDB)
  local rows = {}
  local function add(playerKey, index, row)
    if type(row) ~= "table" then return end
    local legacySynthetic = row.dibsOrigin == "RCLootCouncil_dibs"
    local historyRef = row.id and "history:" .. tostring(row.id) or nil
    local rawItemLink = row.lootWon or row.itemLink or row.item or row.link
    local responseText = historyResponse(row)
    local winner = historyWinner(row, playerKey)
    local itemID = historyItemId(row)
    local sourceStatus = historyStatus(row)
    local rowKey = historyRef or ("row:" .. tostring(playerKey or "unknown") .. ":" .. tostring(index))
    rows[#rows + 1] = {
      candidateId = rowKey,
      historyRef = historyRef,
      awardRef = historyRef,
      evidenceId = "reconciliation:" .. rowKey,
      historySource = legacySynthetic and "Dibs legacy synthetic history" or (row.source or "RCLootCouncil"),
      recordedSource = row.source,
      legacySynthetic = legacySynthetic,
      historyEvent = row.event or row.eventName or row.sourceEvent,
      playerName = winner,
      winner = winner,
      originalOwner = row.owner or row.originalOwner or row.lootOwner,
      itemID = itemID,
      -- Resolve compact item tokens only after the result limit and date
      -- filters have been applied. This keeps the first preview responsive on
      -- a long history while preserving the original read-only row data.
      itemLink = rawItemLink,
      itemName = row.itemName or row.itemDisplayName or row.name,
      instanceID = tonumber(row.instanceID or row.raidId or row.instanceId),
      encounterID = tonumber(row.encounterID or row.bossID or row.encounterId),
      responseText = responseText,
      response = responseText,
      awardReason = row.awardReason or row.awardReasonText or row.reason,
      responseIdentity = row.responseID or row.responseId or row.responseIdentity,
      sourceStatus = sourceStatus,
      finalStatus = sourceStatus,
      difficulty = row.difficulty or row.difficultyID,
      difficultyText = historyDifficulty(row),
      instanceName = row.instance or row.instanceName or row.zone or row.zoneName,
      encounterName = row.boss or row.bossName or row.encounter or row.encounterName,
      voteCount = historyVoteCount(row),
      itemReplaced1 = row.itemReplaced1,
      itemReplaced2 = row.itemReplaced2,
      finalized = row.finalized == true or HISTORY_FINAL_STATES[string.lower(tostring(sourceStatus or ""))] == true,
      originalAwardTime = historyTimestamp(row),
      originalAwardTimeText = historyTimestampText(row),
      sessionIdentity = row.sessionID or row.sessionId or row.session,
      rawIndex = index,
    }
  end
  if type(historyDB) ~= "table" then return rows end
  local isArray = #historyDB > 0
  if isArray then
    for index, row in ipairs(historyDB) do
      -- An array has no winner key to fall back to.  Keep the winner unknown
      -- unless the record carries an explicit awarded-player field; `owner`
      -- is the original looter and must never be promoted to winner.
      add(nil, index, row)
    end
  else
    for playerKey, entries in pairs(historyDB) do
      if type(entries) == "table" then
        if entries.id or entries.itemID or entries.lootWon then
          add(playerKey, 1, entries)
        else
          for index, row in ipairs(entries) do add(playerKey, index, row) end
        end
      end
    end
  end
  table.sort(rows, function(a, b) return tostring(a.candidateId) < tostring(b.candidateId) end)
  return rows
end

local HISTORY_ROWS_CACHE_LIMIT = 2500
local historyRowsCache = { db = nil, signature = nil, rows = nil }

local function historyRowMarker(row)
  if type(row) ~= "table" then return "" end
  return tostring(row.id or row.itemID or row.itemId or row.timestamp or row.date or row.lootWon or "")
end

local function historyFieldMatches(record, fields, value)
  local needle = string.lower(trimHistoryText(value))
  if needle == "" then return true end
  for _, field in ipairs(fields) do
    local candidate = record[field]
    if candidate ~= nil and string.find(string.lower(trimHistoryText(candidate)), needle, 1, true) then
      return true
    end
  end
  return false
end

local function historyRowMatchesCriteria(row, criteria)
  local queryFields = {
    "itemName", "itemLink", "itemID", "playerName", "recordedSource",
    "sourceStatus", "finalStatus", "instanceName", "encounterName",
  }
  if not historyFieldMatches(row, queryFields, criteria.query) then return false end
  if not historyFieldMatches(row, { "itemName", "itemLink", "itemID" }, criteria.item) then return false end
  if not historyFieldMatches(row, { "playerName" }, criteria.playerName) then return false end
  if not historyFieldMatches(row, { "instanceName" }, criteria.raid) then return false end
  if not historyFieldMatches(row, { "encounterName" }, criteria.boss) then return false end
  if not historyFieldMatches(row, { "sourceStatus", "finalStatus" }, criteria.status) then return false end
  if not historyFieldMatches(row, { "recordedSource" }, criteria.source) then return false end
  return true
end

-- RCLootCouncil keeps one long-lived history table and appends to its player
-- buckets. A small structural signature lets repeated previews reuse the
-- indexed rows without retaining more than a bounded amount of data.
local function historyDBSignature(historyDB)
  if type(historyDB) ~= "table" then return "" end
  local buckets, entries = 0, 0
  local firstMarker, lastMarker = "", ""
  if #historyDB > 0 then
    entries = #historyDB
    firstMarker = historyRowMarker(historyDB[1])
    lastMarker = historyRowMarker(historyDB[#historyDB])
  else
    for key, bucket in pairs(historyDB) do
      buckets = buckets + 1
      if type(bucket) == "table" then
        if bucket.id or bucket.itemID or bucket.itemId or bucket.lootWon then
          entries = entries + 1
          firstMarker = firstMarker == "" and (tostring(key) .. ":" .. historyRowMarker(bucket)) or firstMarker
          lastMarker = tostring(key) .. ":" .. historyRowMarker(bucket)
        else
          entries = entries + #bucket
          if #bucket > 0 then
            firstMarker = firstMarker == "" and (tostring(key) .. ":" .. historyRowMarker(bucket[1])) or firstMarker
            lastMarker = tostring(key) .. ":" .. historyRowMarker(bucket[#bucket])
          end
        end
      end
    end
  end
  return tostring(buckets) .. ":" .. tostring(entries) .. ":" .. firstMarker .. ":" .. lastMarker
end

local function copyHistoryRow(row)
  local copy = {}
  for key, value in pairs(row or {}) do copy[key] = value end
  return copy
end

---@param options table|nil Filter and pagination options.
---@return table[] rows Permission-filtered RC history candidates with precise timestamps.
---@doc.id rclootcouncil.history.reconciliation
---@doc.category ledger
---@doc.since 0.6.5
---@doc.audience officer,gm,developer
---@doc.scope guild-season
---@doc.audit false
---@doc.help-key UI_HELP_RC_HISTORY
---@doc.label-key DOC_RC_HISTORY_RECONCILIATION_LABEL
function Dibs.RCLootCouncil.GetHistoryRows(options)
  options = type(options) == "table" and options or {}
  if Dibs.Permissions and Dibs.Permissions.Can and not Dibs.Permissions.Can("history.confirm", options.actor) then
    return nil, "GUILD_ADMIN_REQUIRED"
  end
  local rc = getRC()
  if type(rc) ~= "table" or type(rc.GetHistoryDB) ~= "function" then return nil, "HISTORY_UNAVAILABLE" end
  local ok, historyDB = pcall(rc.GetHistoryDB, rc)
  if not ok or type(historyDB) ~= "table" then return nil, "HISTORY_UNAVAILABLE" end
  local signature = historyDBSignature(historyDB)
  local rows
  if historyRowsCache.db == historyDB and historyRowsCache.signature == signature and historyRowsCache.rows then
    rows = historyRowsCache.rows
  else
    rows = historyRowsFromDB(historyDB)
    if #rows <= HISTORY_ROWS_CACHE_LIMIT then
      historyRowsCache = { db = historyDB, signature = signature, rows = rows }
    else
      historyRowsCache = { db = historyDB, signature = signature, rows = nil }
    end
  end
  local maxRows = math.floor(tonumber(options.limit) or 200)
  if maxRows < 1 then maxRows = 1 end
  if maxRows > 500 then maxRows = 500 end
  local aliasSet
  if options.responseAliases ~= nil then
    aliasSet = {}
    for _, alias in ipairs(splitAliases(options.responseAliases)) do aliasSet[alias] = true end
  end
  local filtered = {}
  local matchingRows = {}
  local hiddenNonDib = 0
  local scanned = 0
  local fromTime, toTime = tonumber(options.fromTime), tonumber(options.toTime)
  for _, sourceRow in ipairs(rows) do
    local stamp = sourceRow.originalAwardTime
    local hasTimeBound = fromTime ~= nil or toTime ~= nil
    local matchesTime = not hasTimeBound or (stamp ~= nil
      and (not fromTime or stamp >= fromTime) and (not toTime or stamp <= toTime))
    if matchesTime and historyRowMatchesCriteria(sourceRow, options) then
      scanned = scanned + 1
      local normalizedResponse = Dibs.RCLootCouncil.NormalizeResponseAlias(sourceRow.responseText)
      if aliasSet and not aliasSet[normalizedResponse] then
        hiddenNonDib = hiddenNonDib + 1
      else
        matchingRows[#matchingRows + 1] = copyHistoryRow(sourceRow)
      end
    end
  end
  table.sort(matchingRows, function(first, second)
    local firstTime, secondTime = tonumber(first.originalAwardTime) or 0, tonumber(second.originalAwardTime) or 0
    if firstTime ~= secondTime then return firstTime > secondTime end
    return tostring(first.candidateId) < tostring(second.candidateId)
  end)
  for index = 1, math.min(maxRows, #matchingRows) do
    local row = matchingRows[index]
    row.itemLink, row.itemName = historyItemInfo(row, row.itemID, row.itemLink)
    filtered[#filtered + 1] = row
  end
  -- Keep the historical second return value reserved for an error reason for
  -- callers that already consume this adapter. Search metadata is additive in
  -- the third return value.
  return filtered, nil, { scanned = scanned, hiddenNonDib = hiddenNonDib }
end

local function classifyHistoryRow(row, aliases, seasonId, identityMap, inferFinalStatus)
  local normalizedResponse = Dibs.RCLootCouncil.NormalizeResponseAlias(row.responseText)
  local aliasUsed
  for _, alias in ipairs(aliases or {}) do
    if normalizedResponse == alias then aliasUsed = alias break end
  end
  local classification, reasonCode = "eligible", nil
  if row.legacySynthetic == true then classification, reasonCode = "legacy", "HISTORY_LEGACY_DISPLAY_ONLY"
  elseif normalizedResponse == "" then classification, reasonCode = "rejected", "NON_DIB_RESPONSE"
  elseif not aliasUsed then classification, reasonCode = "rejected", "NON_DIB_RESPONSE"
  elseif (function()
    local state = string.lower(tostring(row.sourceStatus or ""))
    return state == "test" or state == "test_mode" or state == "pending" or state == "rejected" or state == "open" or state == "in_progress"
  end)() then classification, reasonCode = "rejected", "HISTORY_NON_FINAL"
  elseif not row.itemID or not row.playerName then classification, reasonCode = "unsupported", "HISTORY_UNSUPPORTED"
  elseif not row.awardRef then classification, reasonCode = "ambiguous", "HISTORY_IDENTITY_REQUIRED"
  elseif not row.finalized and not HISTORY_FINAL_STATES[string.lower(tostring(row.sourceStatus or ""))] then
    -- Older RC history records often have a stable id/date but no separate
    -- final-status field. Treat that as a reviewable inferred final state so
    -- the Officer can transfer it with an annotation, while keeping the
    -- inference visible in the row reason and audit evidence.
    if inferFinalStatus and (row.historyRef or row.originalAwardTime or row.originalAwardTimeText) then
      row.finalStatusInferred = true
      classification, reasonCode = "eligible", "HISTORY_FINAL_STATUS_INFERRED"
    else
      classification, reasonCode = "ambiguous", "HISTORY_FINAL_STATUS_UNKNOWN"
    end
  end
  if classification == "eligible" and aliasUsed and identityMap and identityMap[aliasUsed] and identityMap[aliasUsed].ambiguous then
    classification, reasonCode = "ambiguous", "HISTORY_RESPONSE_IDENTITY_AMBIGUOUS"
  end
  local existing = Dibs.Ledger and Dibs.Ledger.GetTransactionForEvidence and Dibs.Ledger.GetTransactionForEvidence(row.evidenceId)
  existing = existing or (Dibs.Ledger and Dibs.Ledger.GetTransactionForAward and Dibs.Ledger.GetTransactionForAward(row.awardRef))
  if existing then classification, reasonCode = "already_accounted", "HISTORY_ALREADY_ACCOUNTED" end
  row.targetSeasonId = seasonId
  row.normalizedResponse = normalizedResponse
  row.aliasUsed = aliasUsed
  row.classification = classification
  row.reasonCode = reasonCode
  return row
end

---@param options table|nil History filter/options.
---@param actor string|nil Officer actor identity.
---@return DibsReconciliationSession|nil session
---@return string|nil reasonCode
-- Side effects: Persists a preview session; it does not consume Dibs.
function Dibs.RCLootCouncil.CreateReconciliationSession(options, actor)
  options = type(options) == "table" and options or {}
  if Dibs.OperationalPolicy and Dibs.OperationalPolicy.IsModuleEnabled then
    local enabled = Dibs.OperationalPolicy.IsModuleEnabled("historicalReconciliation")
    if enabled ~= true then return nil, "MODULE_DISABLED_HISTORICAL_RECONCILIATION" end
  end
  local seasonId = options.seasonId or (Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId())
  if not seasonId or not Dibs.Seasons or not Dibs.Seasons.GetById or not Dibs.Seasons.GetById(seasonId) then return nil, "HISTORY_NO_SEASON" end
  if not Dibs.Permissions or not Dibs.Permissions.Can or not Dibs.Permissions.Can("history.confirm", actor) then return nil, "GUILD_ADMIN_REQUIRED" end
  local aliases = splitAliases(options.aliases or options.responseAliases)
  if #aliases == 0 then return nil, "HISTORY_NO_ALIASES" end
  local fromTime, toTime = options.fromTime and tonumber(options.fromTime), options.toTime and tonumber(options.toTime)
  if (options.fromTime and not fromTime) or (options.toTime and not toTime) or (fromTime and toTime and fromTime > toTime) then
    return nil, "HISTORY_INVALID_DATE_RANGE"
  end
  local scanOptions = {}
  for key, value in pairs(options) do scanOptions[key] = value end
  scanOptions.actor = actor
  -- Apply the exact alias filter before the bounded result limit. This keeps
  -- unrelated Need/Transmog/Disenchant rows out of the reconciliation list
  -- and ensures the requested limit applies to actual DIB candidates.
  scanOptions.responseAliases = aliases
  local rows, reason, metadata = Dibs.RCLootCouncil.GetHistoryRows(scanOptions)
  if not rows then return nil, reason or "HISTORY_UNAVAILABLE" end
  local candidates = {}
  local inferFinalStatus = options.inferFinalStatus ~= false
  local counts = {
    scanned = #rows,
    sourceScanned = tonumber(metadata and metadata.scanned) or #rows,
    hiddenNonDib = tonumber(metadata and metadata.hiddenNonDib) or 0,
    eligible = 0, already_accounted = 0, ambiguous = 0, rejected = 0, unsupported = 0, legacy = 0,
  }
  local identityMap = {}
  for _, row in ipairs(rows) do
    local response = Dibs.RCLootCouncil.NormalizeResponseAlias(row.responseText)
    if response ~= "" and row.responseIdentity ~= nil then
      local entry = identityMap[response] or { values = {} }
      entry.values[tostring(row.responseIdentity)] = true
      identityMap[response] = entry
    end
  end
  for _, entry in pairs(identityMap) do
    local count = 0
    for _ in pairs(entry.values) do count = count + 1 end
    entry.ambiguous = count > 1
  end
  for _, row in ipairs(rows) do
    local candidate = classifyHistoryRow(row, aliases, seasonId, identityMap, inferFinalStatus)
    candidates[#candidates + 1] = candidate
    counts[candidate.classification] = (counts[candidate.classification] or 0) + 1
  end
  -- Keep a compact cross-check for duplicate item records. A single item can
  -- legitimately appear in Normal and Heroic history with different winners;
  -- showing those variants lets an Officer apply a rule without merging rows.
  local itemGroups = {}
  for _, candidate in ipairs(candidates) do
    local key = candidate.itemID and ("id:" .. tostring(candidate.itemID))
      or candidate.itemLink and ("link:" .. tostring(candidate.itemLink))
      or ("candidate:" .. tostring(candidate.candidateId))
    itemGroups[key] = itemGroups[key] or {}
    itemGroups[key][#itemGroups[key] + 1] = candidate
  end
  for _, group in pairs(itemGroups) do
    if #group > 1 then
      local winners, difficulties = {}, {}
      local winnerSeen, difficultySeen = {}, {}
      for _, candidate in ipairs(group) do
        local winner = trimHistoryText(candidate.playerName)
        if winner ~= "" and not winnerSeen[winner] then winnerSeen[winner] = true; winners[#winners + 1] = winner end
        local difficulty = trimHistoryText(candidate.difficultyText or candidate.difficulty)
        if difficulty ~= "" and not difficultySeen[difficulty] then difficultySeen[difficulty] = true; difficulties[#difficulties + 1] = difficulty end
      end
      table.sort(winners)
      table.sort(difficulties)
      for _, candidate in ipairs(group) do
        candidate.relatedHistoryCount = #group - 1
        candidate.relatedWinners = table.concat(winners, ", ")
        candidate.relatedDifficulties = table.concat(difficulties, ", ")
      end
    end
  end
  local session = {
    sessionId = Dibs.NewId and Dibs.NewId("reconciliation") or ("reconciliation-" .. tostring(time())),
    targetSeasonId = seasonId,
    aliases = aliases,
    mode = tostring(options.mode or "guided"):lower() == "manual" and "manual" or "guided",
    createdAt = time(),
    actorId = Dibs.Permissions.CanonicalPlayerId and Dibs.Permissions.CanonicalPlayerId(actor) or tostring(actor or ""),
    previewOnly = true,
    counts = counts,
    candidates = candidates,
    source = "RCLootCouncil history",
    rules = {
      exactResponseAlias = true,
      inferFinalStatusFromHistory = inferFinalStatus,
      requireAnnotation = true,
    },
    fromTime = fromTime, toTime = toTime,
  }
  reconciliationState().sessions[session.sessionId] = session
  return session
end

function Dibs.RCLootCouncil.GetReconciliationSession(sessionId, actor)
  local session = reconciliationState().sessions[tostring(sessionId or "")]
  if not session then return nil, "HISTORY_SESSION_NOT_FOUND" end
  if Dibs.Permissions and Dibs.Permissions.Can and not Dibs.Permissions.Can("history.confirm", actor) then return nil, "GUILD_ADMIN_REQUIRED" end
  return session
end

function Dibs.RCLootCouncil.ListReconciliationSessions(actor)
  if Dibs.Permissions and Dibs.Permissions.Can and not Dibs.Permissions.Can("history.confirm", actor) then
    return {}, "GUILD_ADMIN_REQUIRED"
  end
  local sessions = {}
  for _, session in pairs(reconciliationState().sessions or {}) do sessions[#sessions + 1] = session end
  table.sort(sessions, function(a, b) return (tonumber(a.createdAt) or 0) > (tonumber(b.createdAt) or 0) end)
  return sessions
end

---@param sessionId string Reconciliation session ID.
---@param candidateId string Candidate ID.
---@param options table Confirmation annotation and optional evidence fields.
---@param actor string Officer identity.
---@return DibsTransaction|nil transaction
---@return string|nil reasonCode
-- Side effects: Requires an annotation and explicit confirmation before historical debit.
function Dibs.RCLootCouncil.ConfirmReconciliationCandidate(sessionId, candidateId, options, actor)
  local session, reason = Dibs.RCLootCouncil.GetReconciliationSession(sessionId, actor)
  if not session then return nil, reason end
  local candidate
  for _, row in ipairs(session.candidates or {}) do if tostring(row.candidateId) == tostring(candidateId) then candidate = row break end end
  if not candidate then return nil, "HISTORY_CANDIDATE_NOT_FOUND" end
  if candidate.legacySynthetic == true then return nil, "HISTORY_LEGACY_DISPLAY_ONLY" end
  options = type(options) == "table" and options or {}
  local payload = {}
  for key, value in pairs(candidate) do payload[key] = value end
  for key, value in pairs(options) do payload[key] = value end
  payload.reconciliationSessionId = session.sessionId
  payload.candidateId = candidate.candidateId
  payload.seasonId = session.targetSeasonId
  payload.mode = options.mode or session.mode
  payload.responseValidated = candidate.aliasUsed ~= nil and candidate.normalizedResponse == candidate.aliasUsed
  payload.source = "rclootcouncil_history"
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute and Dibs.ProtectedActions.Execute("history.confirm", actor, payload)
  if not result then return nil, "PROTECTED_ACTION_UNAVAILABLE" end
  local state = reconciliationState()
  local decision = {
    decisionId = Dibs.NewId and Dibs.NewId("reconciliation-decision") or tostring(time()),
    sessionId = session.sessionId, candidateId = candidate.candidateId,
    outcome = result.outcome or (result.ok and "awarded" or "rejected"),
    reasonCode = result.reasonCode, actorId = result.decision and result.decision.actorId,
    createdAt = time(), evidenceId = candidate.evidenceId,
  }
  state.decisions[decision.decisionId] = decision
  if result.ok and result.value then
    candidate.classification = "already_accounted"
    candidate.reasonCode = "HISTORY_ALREADY_ACCOUNTED"
    candidate.transactionId = result.value.transactionId
    candidate.confirmedAt = time()
    if not state.evidence[candidate.evidenceId] then state.evidence[candidate.evidenceId] = {
      evidenceId = candidate.evidenceId, immutable = true,
      source = candidate.historySource or "unknown", historyRef = candidate.historyRef or "unknown",
      sourceEvent = candidate.historyEvent or "RCMLAwardSuccess", accountingAction = "FinalizeAward",
      sessionId = candidate.sessionIdentity or "unknown", itemID = candidate.itemID or "unknown",
      itemLink = candidate.itemLink or "unknown", playerName = candidate.playerName or "unknown",
      originalOwner = candidate.originalOwner or "unknown",
      responseText = candidate.responseText or "unknown", awardReason = candidate.awardReason or "unknown",
      responseIdentity = candidate.responseIdentity or "unknown",
      finalStatus = candidate.sourceStatus or "unknown", finalStatusInferred = candidate.finalStatusInferred == true,
      difficulty = candidate.difficultyText or candidate.difficulty or "unknown",
      instanceName = candidate.instanceName or "unknown", encounterName = candidate.encounterName or "unknown",
      voteCount = candidate.voteCount or "unknown", itemReplaced1 = candidate.itemReplaced1 or "unknown", itemReplaced2 = candidate.itemReplaced2 or "unknown",
      aliasUsed = candidate.aliasUsed or "unknown",
      targetSeasonId = session.targetSeasonId or "unknown", originalAwardTime = candidate.originalAwardTime or candidate.originalAwardTimeText or "unknown",
      importedAt = time(), importedBy = decision.actorId, reason = options.reason,
      transactionId = result.value.transactionId,
    } end
    state.evidenceIndex[candidate.evidenceId] = decision.decisionId
  end
  return result, decision
end

function Dibs.RCLootCouncil.RejectReconciliationCandidate(sessionId, candidateId, reason, actor)
  local session, sessionReason = Dibs.RCLootCouncil.GetReconciliationSession(sessionId, actor)
  if not session then return nil, sessionReason end
  local result = Dibs.ProtectedActions.Execute("history.reject", actor, {
    reconciliationSessionId = sessionId, candidateId = candidateId, reason = reason,
  })
  if result and result.ok then
    local state = reconciliationState()
    for _, candidate in ipairs(session.candidates or {}) do
      if tostring(candidate.candidateId) == tostring(candidateId) then
        candidate.classification = "rejected"
        candidate.reasonCode = "HISTORY_REJECTED_BY_OFFICER"
        candidate.rejectedAt = time()
        break
      end
    end
    local decisionId = Dibs.NewId and Dibs.NewId("reconciliation-decision") or tostring(time())
    state.decisions[decisionId] = { decisionId = decisionId, sessionId = sessionId, candidateId = candidateId, outcome = "rejected", reason = reason, createdAt = time(), actorId = result.decision and result.decision.actorId }
  end
  return result
end

-- Descriptive aliases keep the public adapter easy to discover for integrations
-- and allow future UI clients to use the same controlled workflow.
Dibs.RCLootCouncil.StartHistoryReconciliation = Dibs.RCLootCouncil.CreateReconciliationSession
Dibs.RCLootCouncil.GetHistoryReconciliationPreview = Dibs.RCLootCouncil.GetReconciliationSession
Dibs.RCLootCouncil.ConfirmHistoryCandidate = Dibs.RCLootCouncil.ConfirmReconciliationCandidate
