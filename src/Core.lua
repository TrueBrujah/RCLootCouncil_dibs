--[[
Module: Dibs.Core
Layer: Composition root and application services
Purpose: Create the guild-scoped runtime, expose stable APIs, and connect WoW events.
Responsibilities: SavedVariables migration, slash commands, permissions-aware orchestration, and startup.
Non-responsibilities: Ledger rules, loot ownership, and UI layout belong to their modules.
Dependencies: WoW API; optional Ace3 and RCLootCouncil integrations.
Blizzard events: ADDON_LOADED, PLAYER_LOGIN, GROUP_ROSTER_UPDATE, PLAYER_ENTERING_WORLD, ZONE_CHANGED_NEW_AREA, PLAYER_REGEN_ENABLED, CHAT_MSG_ADDON.
Internal events/messages: Routes CHAT_MSG_ADDON to Dibs.Sync; invalidates readiness on roster/zone/combat changes.
SavedVariables: RCLootCouncil_dibsDB, guild-scoped schema version 8.
RCLootCouncil: Initializes capability-aware integration when the optional addon is present.
Combat safety: Defers protected UI work until PLAYER_REGEN_ENABLED.
Invariants: DIBS-RULE-001, DIBS-RULE-002, DIBS-RULE-003, DIBS-RULE-004, DIBS-RULE-009.
Related docs: docs/developer/architecture.md, docs/developer/saved-variables.md.
]]

local addonName, RCLootCouncil_dibs = ...

RCLootCouncil_dibs = RCLootCouncil_dibs or {}
_G.RCLootCouncil_dibs = RCLootCouncil_dibs

Dibs = _G.Dibs or RCLootCouncil_dibs
_G.Dibs = Dibs

-- Keep the shared namespace explicit for editors and for Core's early guards.
-- Permissions.lua fills this table with the authoritative implementation once
-- the ordered module list reaches it; initializing it here is intentionally
-- side-effect free and preserves an existing table during reloads.
Dibs.Permissions = Dibs.Permissions or {}
Dibs.Identity = Dibs.Identity or {}
Dibs.Governance = Dibs.Governance or {}
Dibs.OperationalPolicy = Dibs.OperationalPolicy or {}
Dibs.HistoricalBaseline = Dibs.HistoricalBaseline or {}
Dibs.Installation = Dibs.Installation or {}
Dibs.Wizard = Dibs.Wizard or {}
Dibs.ProtectedActions = Dibs.ProtectedActions or {}
Dibs.PreDibs = Dibs.PreDibs or {}
Dibs.GreatVault = Dibs.GreatVault or {}
Dibs.Seasons = Dibs.Seasons or {}
Dibs.RankRules = Dibs.RankRules or {}
Dibs.Ledger = Dibs.Ledger or {}
Dibs.LootPipeline = Dibs.LootPipeline or {}
Dibs.Sync = Dibs.Sync or {}
Dibs.RaidRelay = Dibs.RaidRelay or {}
Dibs.RaidPrompts = Dibs.RaidPrompts or {}
Dibs.Readiness = Dibs.Readiness or {}
Dibs.DryRun = Dibs.DryRun or {}
Dibs.CharacterEligibility = Dibs.CharacterEligibility or {}
Dibs.Eligibility = Dibs.CharacterEligibility
Dibs.Disputes = Dibs.Disputes or {}
Dibs.Ace3 = Dibs.Ace3 or {}
Dibs.AceGUI = Dibs.AceGUI or {}
Dibs.DeveloperUI = Dibs.DeveloperUI or {}
Dibs.DeveloperMode = Dibs.DeveloperMode or {}
Dibs.DeveloperSandboxStore = Dibs.DeveloperSandboxStore or {}
Dibs.DeveloperSandbox = Dibs.DeveloperSandbox or {}
Dibs.DeveloperSandboxScenarios = Dibs.DeveloperSandboxScenarios or {}
Dibs.EncounterJournal = Dibs.EncounterJournal or {}
Dibs.RCLootCouncil = Dibs.RCLootCouncil or {}
Dibs.RCOptions = Dibs.RCOptions or {}
Dibs.PlayerUI = Dibs.PlayerUI or {}
Dibs.OfficerUI = Dibs.OfficerUI or {}
Dibs.SetupAssistant = Dibs.SetupAssistant or {}
Dibs.HealthUI = Dibs.HealthUI or {}
Dibs.Notifications = Dibs.Notifications or {}
Dibs.LogsUI = Dibs.LogsUI or {}
Dibs.DebugLogs = Dibs.DebugLogs or {}
Dibs.Reconciliation = Dibs.Reconciliation or {}
Dibs.Backup = Dibs.Backup or {}
Dibs.ImportExport = Dibs.ImportExport or {}
Dibs.Profiles = Dibs.Profiles or {}
Dibs.DebugLogs.entries = Dibs.DebugLogs.entries or {}
Dibs.DebugLogs.maxEntries = Dibs.DebugLogs.maxEntries or 300

Dibs.ADDON_NAME = addonName or "RCLootCouncil_dibs"
Dibs.MODULE_NAME = "RCLootCouncil_dibs"
Dibs.VERSION = "0.9.1-dev.2"
-- RF-0012 dispute corrections stay closed in release builds until the
-- canonical multi-entry operation path has passed its Retail validation.
Dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = false
local getAddonMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or _G.GetAddOnMetadata
if type(getAddonMetadata) == "function" then
  local ok, buildId = pcall(getAddonMetadata, Dibs.ADDON_NAME, "X-Dibs-Build")
  if ok and type(buildId) == "string" and buildId ~= "" and buildId ~= "source" then
    Dibs.BUILD_ID = buildId
  end
end
Dibs.ICON_TEXTURE = "Interface\\AddOns\\RCLootCouncil_dibs\\media\\RCLootCouncil_Dibs_Logo"
Dibs.PROTOCOL_VERSION = 1
Dibs.DEFAULT_DIBS_PER_RANK = 1
Dibs.SAVED_VARIABLE_NAME = "RCLootCouncil_dibsDB"

_G.RCLootCouncil_dibsLocalDB = _G.RCLootCouncil_dibsLocalDB or {}
local deepcopy
local function copyLocalValue(value, seen)
  if type(value) ~= "table" then return value end
  seen = seen or {}
  if seen[value] then return seen[value] end
  local result = {}
  seen[value] = result
  for key, item in pairs(value) do result[copyLocalValue(key, seen)] = copyLocalValue(item, seen) end
  return result
end

function Dibs.GetLocalDB()
  _G.RCLootCouncil_dibsLocalDB = _G.RCLootCouncil_dibsLocalDB or {}
  local localDB = _G.RCLootCouncil_dibsLocalDB
  local legacy = Dibs.db and Dibs.db.settings
  local settings = localDB.settings
  if type(settings) ~= "table" then settings = {}; localDB.settings = settings end
  if type(legacy) == "table" then
    for _, key in ipairs({ "language", "debugLevels", "developerModeEnabled", "ejKnownSubCategories", "ejBlockedSubCategories", "minimapButtonShown" }) do
      if settings[key] == nil and legacy[key] ~= nil then settings[key] = copyLocalValue(legacy[key]) end
      legacy[key] = nil
    end
  end
  if settings.language == nil then settings.language = "AUTO" end
  if type(settings.debugLevels) ~= "table" then settings.debugLevels = { all = 1 } end
  if settings.developerModeEnabled == nil then settings.developerModeEnabled = false end
  if settings.minimapButtonShown == nil then settings.minimapButtonShown = true end
  return localDB
end

function Dibs.GetLocalSettings()
  return Dibs.GetLocalDB().settings
end

if Dibs ~= RCLootCouncil_dibs then
  RCLootCouncil_dibs = Dibs
  _G.RCLootCouncil_dibs = Dibs
end

deepcopy = function(value, seen)
  if type(value) ~= "table" then
    return value
  end

  seen = seen or {}
  if seen[value] then
    return seen[value]
  end

  local copy = {}
  seen[value] = copy
  for key, item in pairs(value) do
    copy[deepcopy(key, seen)] = deepcopy(item, seen)
  end
  return copy
end

-- Shared by backup, import/export and profile modules.  The copy is deliberately
-- data-only: functions, userdata and frames are never copied into SavedVariables.
Dibs.DeepCopy = Dibs.DeepCopy or deepcopy

local function mergeDefaults(target, defaults)
  if type(target) ~= "table" then
    target = {}
  end

  for key, value in pairs(defaults) do
    if type(value) == "table" and type(target[key]) == "table" then
      mergeDefaults(target[key], value)
    elseif target[key] == nil then
      target[key] = deepcopy(value)
    end
  end

  return target
end

local function normalizeGuildKey(realm, name)
  local value = string.lower(tostring(realm or "unknown-realm") .. ":" .. tostring(name or "unknown"))
  return (value:gsub("%s+", ""))
end

-- Isolates all Dibs data by guild so alts in different guilds never share seasons/ledger/requests.
---@return string guildKey Stable normalized guild identity used for persistence and sync.
function Dibs.GetGuildKey()
  local realm = type(GetRealmName) == "function" and GetRealmName() or "unknown-realm"
  if type(IsInGuild) == "function" and IsInGuild() and type(GetGuildInfo) == "function" then
    local guildName, _, _, guildRealm = GetGuildInfo("player")
    if guildName and guildName ~= "" then
      return normalizeGuildKey(guildRealm and guildRealm ~= "" and guildRealm or realm, guildName)
    end
  end
  return Dibs.GetCharacterScopeKey(Dibs.GetPlayerName and Dibs.GetPlayerName() or "unknown")
end

---@param playerName string Character name used for an unguilded ownership scope.
---@return string scopeKey
function Dibs.GetCharacterScopeKey(playerName)
  local realm = type(GetRealmName) == "function" and GetRealmName() or "unknown-realm"
  return normalizeGuildKey(realm, "no-guild:" .. tostring(playerName or "unknown"))
end

local defaultDB = {
  version = 8,
  currentSeasonId = nil,
  seasons = {},
  rankRules = {},
  ledger = {
    transactions = {},
    playerStates = {},
    awardTransactions = {},
    evidenceTransactions = {},
    canonical = { schema = 1, epoch = nil, nextSeq = 1, rootHash = nil, commits = {}, transactionIndex = {}, positions = {} },
  },
  permissions = {
    adminEvents = {},
    activeStandaloneAdmins = {},
  },
  preDibs = {
    requests = {},
    modePolicies = {},
    acquisitions = {},
    vaultConflicts = {},
  },
  disputes = {
    version = 3,
    requests = {},
    order = {},
    corrections = {},
    operationStates = {},
  },
  reconciliation = {
    version = 1,
    sessions = {},
    aliases = {},
    aliasHistory = {},
    decisions = {},
    evidence = {},
    evidenceIndex = {},
  },
  characterEligibility = {
    version = 1,
    policies = {},
    acquisitions = {},
    acquisitionIndex = {},
    relationships = {},
    relationshipOrder = {},
    mainChanges = {},
    mainChangeOrder = {},
    exceptions = {},
    decisions = {},
  },
  governance = {
    schema = 1,
    status = "POLICY_UNINITIALIZED",
    revision = 0,
    hash = "GENESIS",
    records = {},
    auditLog = {},
    conflicts = {},
    aliases = { schema = 1, records = {} },
    future = { coordinator = nil, ledgerEpoch = nil, protocolState = "LEGACY_LOCAL", baseline = nil },
    authority = { schema = 1, state = "LEGACY_LOCAL", proposals = {}, orphanedEvidence = {}, auditLog = {} },
  },
  operationalPolicy = {
    schema = 1, status = "POLICY_UNINITIALIZED", policyRevision = 0, hash = "GENESIS",
    records = {}, auditLog = {}, conflicts = {}, values = { modules = {
      preDibs = true, requests = true, rclootcouncil = true, announcements = true,
      lootEligibility = true, historicalReconciliation = true,
    } },
  },
    seasonalRoster = {
      schema = 2,
    nextId = 1,
    seasons = {},
      seasonAliases = { schema = 1, records = {} },
    auditLog = {},
    auditOperationIndex = {},
    operations = {},
  },
  legacyBaseline = {
    schema = 1,
    status = "LEGACY_PREPARED",
    evidence = {},
    sources = {},
    findings = {},
    decisions = {},
    activeDecisionByEvidence = {},
    baseline = nil,
    recoveries = {},
    auditLog = {},
  },
  backups = {},
  backupRetention = 5,
  auditLog = {},
  sync = {
    seenTransactions = {},
    peerStates = {},
    v2 = { schema = 1, protocolState = "LEGACY_LOCAL", requestIndex = {}, tombstones = {}, replay = {}, peers = {} },
  },
  settings = {
    defaultAllocation = 1,
    officerMaxRankIndex = 1,
    officerRankIndices = {},
    installationMode = "AUTO",
    allowPublicPreDibs = true,
    preDibAnnouncementChannel = "GUILD",
    preDibOfficerAnnouncementChannel = "OFFICER",
    preDibAnnouncementTemplate = "[Dibs] %player requested %item (%difficulty) - %date %time",
    raidReminderTemplate = "[Dibs] Review your eligible Pre-Dibs before the encounter. [%date %time]",
    defaultSyncInterval = 5,
    raidEntryDibPromptsEnabled = false,
    raidReminderMessage = "[Dibs] Review your eligible Pre-Dibs before the encounter.",
    dibButtonTemplate = {
      text = "Dib",
      whisperKey = "dib",
      color = { 0.15, 0.85, 1, 1 },
      requireNotes = false,
    },
    dibRCEnabledTypes = {},
  },
}

local FLAT_ROOT_MARKERS = { "seasons", "preDibs", "ledger", "permissions", "settings" }
local ROOT_SCHEMA_VERSION = 6
local GUILD_SCHEMA_VERSION = 8
local RECOVERY_METADATA_VERSION = 1
local MAX_STARTUP_BACKUPS = 3
local MAX_QUARANTINE_RECORDS = 25

Dibs.Persistence = Dibs.Persistence or {}

local function isFlatLegacyRoot(persisted)
  if type(persisted.guilds) == "table" then return false end
  for _, key in ipairs(FLAT_ROOT_MARKERS) do
    if type(persisted[key]) == "table" then return true end
  end
  return false
end

local function isWholeNumber(value)
  return type(value) == "number" and value >= 0 and value < math.huge and value == math.floor(value)
end

local function sortedKeys(value)
  local keys = {}
  for key in pairs(value or {}) do table.insert(keys, key) end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end

local function newRoot()
  return {
    schemaVersion = ROOT_SCHEMA_VERSION,
    guilds = {},
    persistenceRecovery = {
      version = RECOVERY_METADATA_VERSION,
      backups = {},
      quarantine = {},
      nextBackupId = 1,
    },
  }
end

local function ensureRecoveryMetadata(root, changes)
  local existing = root.persistenceRecovery
  if type(existing) ~= "table" then
    root.persistenceRecovery = {
      version = RECOVERY_METADATA_VERSION,
      backups = {},
      quarantine = {},
      nextBackupId = 1,
    }
    changes.changed = true
    if existing ~= nil then
      changes.recovery = true
      changes.needsBackup = true
      table.insert(root.persistenceRecovery.quarantine, {
        scope = "root.persistenceRecovery",
        reason = "EXPECTED_TABLE",
        original = deepcopy(existing),
      })
    end
  end

  local metadata = root.persistenceRecovery
  if type(metadata.quarantine) ~= "table" then
    local invalid = metadata.quarantine
    metadata.quarantine = {}
    changes.changed, changes.recovery, changes.needsBackup = true, true, true
    if invalid ~= nil then table.insert(metadata.quarantine, { scope = "root.persistenceRecovery.quarantine", reason = "EXPECTED_TABLE", original = deepcopy(invalid) }) end
  end
  if not isWholeNumber(metadata.version) or metadata.version ~= RECOVERY_METADATA_VERSION then
    local invalid = metadata.version
    metadata.version = RECOVERY_METADATA_VERSION
    changes.changed = true
    if invalid ~= nil then
      changes.recovery = true
      changes.needsBackup = true
      table.insert(metadata.quarantine, {
        scope = "root.persistenceRecovery.version",
        reason = "UNSUPPORTED_METADATA_VERSION",
        original = invalid,
      })
    end
  end
  if type(metadata.backups) ~= "table" then
    local invalid = metadata.backups
    metadata.backups = {}
    changes.changed, changes.recovery, changes.needsBackup = true, true, true
    if invalid ~= nil then table.insert(metadata.quarantine, { scope = "root.persistenceRecovery.backups", reason = "EXPECTED_TABLE", original = deepcopy(invalid) }) end
  end
  if not isWholeNumber(metadata.nextBackupId) or metadata.nextBackupId < 1 then
    metadata.nextBackupId = #metadata.backups + 1
    changes.changed = true
  end
  return metadata
end

local function quarantine(root, changes, scope, reason, original)
  local metadata = ensureRecoveryMetadata(root, changes)
  table.insert(metadata.quarantine, {
    scope = scope,
    reason = reason,
    original = deepcopy(original),
  })
  while #metadata.quarantine > MAX_QUARANTINE_RECORDS do table.remove(metadata.quarantine, 1) end
  changes.changed, changes.recovery, changes.needsBackup = true, true, true
end

local function recoverySnapshot(source)
  if type(source) ~= "table" then return deepcopy(source) end
  local snapshot = {}
  for key, value in pairs(source) do
    -- Recovery snapshots do not recursively retain earlier recovery snapshots.
    if key ~= "persistenceRecovery" then snapshot[deepcopy(key)] = deepcopy(value) end
  end
  return snapshot
end

local function addStartupBackup(root, source, reason)
  local metadata = root.persistenceRecovery
  local backup = {
    backupId = "startup-" .. tostring(metadata.nextBackupId),
    reason = reason,
    sourceSchemaVersion = type(source) == "table" and source.schemaVersion or nil,
    snapshot = recoverySnapshot(source),
  }
  metadata.nextBackupId = metadata.nextBackupId + 1
  table.insert(metadata.backups, backup)
  while #metadata.backups > MAX_STARTUP_BACKUPS do table.remove(metadata.backups, 1) end
  return backup
end

local function ensureTable(owner, key, template, root, changes, scope)
  if owner[key] == nil then
    owner[key] = deepcopy(template)
    changes.changed = true
  elseif type(owner[key]) ~= "table" then
    quarantine(root, changes, scope, "EXPECTED_TABLE", owner[key])
    owner[key] = deepcopy(template)
  end
  return owner[key]
end

local function sanitizeRecordMap(container, root, changes, scope)
  for _, key in ipairs(sortedKeys(container)) do
    if type(container[key]) ~= "table" then
      quarantine(root, changes, scope .. "[" .. tostring(key) .. "]", "EXPECTED_RECORD_TABLE", container[key])
      container[key] = nil
    end
  end
end

local function sanitizeNestedRecordMap(container, root, changes, scope)
  for _, key in ipairs(sortedKeys(container)) do
    if type(container[key]) ~= "table" then
      quarantine(root, changes, scope .. "[" .. tostring(key) .. "]", "EXPECTED_TABLE", container[key])
      container[key] = nil
    else
      sanitizeRecordMap(container[key], root, changes, scope .. "[" .. tostring(key) .. "]")
    end
  end
end

local function validateGuildSubtrees(db, root, changes, guildKey)
  local scope = "guilds[" .. tostring(guildKey) .. "]"
  ensureTable(db, "seasons", {}, root, changes, scope .. ".seasons")
  sanitizeRecordMap(db.seasons, root, changes, scope .. ".seasons")
  ensureTable(db, "rankRules", {}, root, changes, scope .. ".rankRules")
  sanitizeRecordMap(db.rankRules, root, changes, scope .. ".rankRules")

  -- This subtree is additive and independently versioned. Preserve unknown
  -- future schemas byte-for-byte at the table level; the domain service will
  -- fail closed rather than downgrading data written by a newer build.
  local seasonalRoster = ensureTable(db, "seasonalRoster", defaultDB.seasonalRoster, root, changes, scope .. ".seasonalRoster")
  if seasonalRoster.schema == 1 then
    if not isWholeNumber(seasonalRoster.nextId) or seasonalRoster.nextId < 1 then
      seasonalRoster.nextId = 1
      changes.changed = true
    end
    ensureTable(seasonalRoster, "seasons", {}, root, changes, scope .. ".seasonalRoster.seasons")
    local aliases = ensureTable(seasonalRoster, "seasonAliases", { schema = 1, records = {} }, root, changes,
      scope .. ".seasonalRoster.seasonAliases")
    ensureTable(aliases, "records", {}, root, changes, scope .. ".seasonalRoster.seasonAliases.records")
    -- Preserve the old roster key and record its previous Dibs-season link as
    -- an explicit migration alias. Do not guess or rewrite either identity.
    for rosterSeasonId, season in pairs(seasonalRoster.seasons) do
      if type(rosterSeasonId) == "string" and type(season) == "table" and not aliases.records[rosterSeasonId] then
        local legacyIds, seen = {}, {}
        for _, revision in pairs(season.revisions or {}) do
          local legacyId = type(revision) == "table" and revision.identitySeasonId
          if type(legacyId) == "string" and legacyId ~= "" and legacyId ~= rosterSeasonId and not seen[legacyId] then
            legacyIds[#legacyIds + 1] = legacyId
            seen[legacyId] = true
          end
        end
        table.sort(legacyIds)
        aliases.records[rosterSeasonId] = { canonicalSeasonId = rosterSeasonId,
          legacyDibsSeasonIds = legacyIds, migration = "SCHEMA_1_IDENTITY_LINK" }
        changes.changed = true
      end
    end
    ensureTable(seasonalRoster, "auditLog", {}, root, changes, scope .. ".seasonalRoster.auditLog")
    ensureTable(seasonalRoster, "auditOperationIndex", {}, root, changes, scope .. ".seasonalRoster.auditOperationIndex")
    ensureTable(seasonalRoster, "operations", {}, root, changes, scope .. ".seasonalRoster.operations")
    seasonalRoster.schema = 2
    changes.changed, changes.migration = true, true
  elseif seasonalRoster.schema == 2 then
    ensureTable(seasonalRoster, "seasons", {}, root, changes, scope .. ".seasonalRoster.seasons")
    local aliases = ensureTable(seasonalRoster, "seasonAliases", { schema = 1, records = {} }, root, changes,
      scope .. ".seasonalRoster.seasonAliases")
    ensureTable(aliases, "records", {}, root, changes, scope .. ".seasonalRoster.seasonAliases.records")
    ensureTable(seasonalRoster, "auditLog", {}, root, changes, scope .. ".seasonalRoster.auditLog")
    ensureTable(seasonalRoster, "auditOperationIndex", {}, root, changes, scope .. ".seasonalRoster.auditOperationIndex")
    ensureTable(seasonalRoster, "operations", {}, root, changes, scope .. ".seasonalRoster.operations")
  end

  local ledger = ensureTable(db, "ledger", defaultDB.ledger, root, changes, scope .. ".ledger")
  ensureTable(ledger, "transactions", {}, root, changes, scope .. ".ledger.transactions")
  ensureTable(ledger, "playerStates", {}, root, changes, scope .. ".ledger.playerStates")
  ensureTable(ledger, "awardTransactions", {}, root, changes, scope .. ".ledger.awardTransactions")
  ensureTable(ledger, "evidenceTransactions", {}, root, changes, scope .. ".ledger.evidenceTransactions")
  local canonicalLedger = ensureTable(ledger, "canonical", defaultDB.ledger.canonical, root, changes, scope .. ".ledger.canonical")
  ensureTable(canonicalLedger, "commits", {}, root, changes, scope .. ".ledger.canonical.commits")
  ensureTable(canonicalLedger, "transactionIndex", {}, root, changes, scope .. ".ledger.canonical.transactionIndex")
  ensureTable(canonicalLedger, "positions", {}, root, changes, scope .. ".ledger.canonical.positions")
  if canonicalLedger.schema ~= 1 or (canonicalLedger.epoch ~= nil and not isWholeNumber(canonicalLedger.epoch))
    or not isWholeNumber(canonicalLedger.nextSeq) or canonicalLedger.nextSeq < 1
    or (canonicalLedger.rootHash ~= nil and type(canonicalLedger.rootHash) ~= "string") then
    quarantine(root, changes, scope .. ".ledger.canonical", "UNSUPPORTED_CANONICAL_LEDGER", canonicalLedger)
    ledger.canonical = deepcopy(defaultDB.ledger.canonical)
  end
  sanitizeRecordMap(ledger.transactions, root, changes, scope .. ".ledger.transactions")
  sanitizeNestedRecordMap(ledger.playerStates, root, changes, scope .. ".ledger.playerStates")

  local permissions = ensureTable(db, "permissions", defaultDB.permissions, root, changes, scope .. ".permissions")
  ensureTable(permissions, "adminEvents", {}, root, changes, scope .. ".permissions.adminEvents")
  ensureTable(permissions, "activeStandaloneAdmins", {}, root, changes, scope .. ".permissions.activeStandaloneAdmins")

  local preDibs = ensureTable(db, "preDibs", defaultDB.preDibs, root, changes, scope .. ".preDibs")
  ensureTable(preDibs, "requests", {}, root, changes, scope .. ".preDibs.requests")
  ensureTable(preDibs, "modePolicies", {}, root, changes, scope .. ".preDibs.modePolicies")
  ensureTable(preDibs, "acquisitions", {}, root, changes, scope .. ".preDibs.acquisitions")
  ensureTable(preDibs, "vaultConflicts", {}, root, changes, scope .. ".preDibs.vaultConflicts")
  sanitizeRecordMap(preDibs.requests, root, changes, scope .. ".preDibs.requests")
  sanitizeRecordMap(preDibs.modePolicies, root, changes, scope .. ".preDibs.modePolicies")
  sanitizeRecordMap(preDibs.acquisitions, root, changes, scope .. ".preDibs.acquisitions")

  local disputes = ensureTable(db, "disputes", defaultDB.disputes, root, changes, scope .. ".disputes")
  ensureTable(disputes, "requests", {}, root, changes, scope .. ".disputes.requests")
  ensureTable(disputes, "order", {}, root, changes, scope .. ".disputes.order")
  ensureTable(disputes, "corrections", {}, root, changes, scope .. ".disputes.corrections")
  ensureTable(disputes, "operationStates", {}, root, changes, scope .. ".disputes.operationStates")
  disputes.version = math.max(tonumber(disputes.version) or 1, 3)

  local reconciliation = ensureTable(db, "reconciliation", defaultDB.reconciliation, root, changes, scope .. ".reconciliation")
  for _, key in ipairs({ "sessions", "aliases", "aliasHistory", "decisions", "evidence", "evidenceIndex" }) do
    ensureTable(reconciliation, key, {}, root, changes, scope .. ".reconciliation." .. key)
  end

  local eligibility = ensureTable(db, "characterEligibility", defaultDB.characterEligibility, root, changes, scope .. ".characterEligibility")
  for _, key in ipairs({ "policies", "acquisitions", "acquisitionIndex", "relationships", "relationshipOrder", "mainChanges", "mainChangeOrder", "exceptions", "decisions" }) do
    ensureTable(eligibility, key, {}, root, changes, scope .. ".characterEligibility." .. key)
  end

  local governance = ensureTable(db, "governance", defaultDB.governance, root, changes, scope .. ".governance")
  ensureTable(governance, "records", {}, root, changes, scope .. ".governance.records")
  ensureTable(governance, "auditLog", {}, root, changes, scope .. ".governance.auditLog")
  ensureTable(governance, "conflicts", {}, root, changes, scope .. ".governance.conflicts")
  local aliases = ensureTable(governance, "aliases", { schema = 1, records = {} }, root, changes, scope .. ".governance.aliases")
  ensureTable(aliases, "records", {}, root, changes, scope .. ".governance.aliases.records")
  local future = ensureTable(governance, "future", defaultDB.governance.future, root, changes, scope .. ".governance.future")
  if governance.schema ~= 1 then
    quarantine(root, changes, scope .. ".governance.schema", "UNSUPPORTED_GOVERNANCE_SCHEMA", governance.schema)
    governance.schema = 1
  end
  if governance.status ~= "POLICY_UNINITIALIZED" and governance.status ~= "GOVERNANCE_ADOPTED" then
    quarantine(root, changes, scope .. ".governance.status", "INVALID_GOVERNANCE_STATUS", governance.status)
    governance.status = "POLICY_UNINITIALIZED"
  end
  if not isWholeNumber(governance.revision) then
    quarantine(root, changes, scope .. ".governance.revision", "EXPECTED_NONNEGATIVE_INTEGER", governance.revision)
    governance.revision = 0
  end
  if type(governance.hash) ~= "string" or governance.hash == "" then
    quarantine(root, changes, scope .. ".governance.hash", "EXPECTED_NONEMPTY_HASH", governance.hash)
    governance.hash = "GENESIS"
  end
  local authority = ensureTable(governance, "authority", defaultDB.governance.authority, root, changes, scope .. ".governance.authority")
  ensureTable(authority, "proposals", {}, root, changes, scope .. ".governance.authority.proposals")
  ensureTable(authority, "orphanedEvidence", {}, root, changes, scope .. ".governance.authority.orphanedEvidence")
  ensureTable(authority, "auditLog", {}, root, changes, scope .. ".governance.authority.auditLog")
  local validAuthorityState = authority.state == "LEGACY_LOCAL" or authority.state == "ACTIVE" or authority.state == "HANDOFF_CLOSING"
    or authority.state == "COORDINATOR_UNAVAILABLE" or authority.state == "RECOVERY_PENDING"
  if authority.schema ~= 1 or not validAuthorityState then
    quarantine(root, changes, scope .. ".governance.authority", "UNSUPPORTED_AUTHORITY_STATE", authority)
    governance.authority = deepcopy(defaultDB.governance.authority)
  end
  local activeFuture = type(future.authority) == "table" and future.authority.state == "ACTIVE"
  if (future.coordinator ~= nil or future.ledgerEpoch ~= nil or future.baseline ~= nil or future.protocolState ~= "LEGACY_LOCAL") and not activeFuture then
    quarantine(root, changes, scope .. ".governance.future", "INVALID_FUTURE_GOVERNANCE", future)
    governance.future = deepcopy(defaultDB.governance.future)
  end

  local operationalPolicy = ensureTable(db, "operationalPolicy", defaultDB.operationalPolicy, root, changes, scope .. ".operationalPolicy")
  ensureTable(operationalPolicy, "records", {}, root, changes, scope .. ".operationalPolicy.records")
  ensureTable(operationalPolicy, "auditLog", {}, root, changes, scope .. ".operationalPolicy.auditLog")
  ensureTable(operationalPolicy, "conflicts", {}, root, changes, scope .. ".operationalPolicy.conflicts")
  if operationalPolicy.schema ~= 1 then
    quarantine(root, changes, scope .. ".operationalPolicy.schema", "UNSUPPORTED_OPERATIONAL_POLICY_SCHEMA", operationalPolicy.schema)
    db.operationalPolicy = deepcopy(defaultDB.operationalPolicy)
  elseif operationalPolicy.status ~= "POLICY_UNINITIALIZED" and operationalPolicy.status ~= "POLICY_ADOPTED" then
    quarantine(root, changes, scope .. ".operationalPolicy.status", "INVALID_OPERATIONAL_POLICY_STATUS", operationalPolicy.status)
    operationalPolicy.status = "POLICY_UNINITIALIZED"
  elseif not isWholeNumber(operationalPolicy.policyRevision) then
    quarantine(root, changes, scope .. ".operationalPolicy.policyRevision", "EXPECTED_NONNEGATIVE_INTEGER", operationalPolicy.policyRevision)
    operationalPolicy.policyRevision = 0
  elseif type(operationalPolicy.hash) ~= "string" or operationalPolicy.hash == "" then
    quarantine(root, changes, scope .. ".operationalPolicy.hash", "EXPECTED_NONEMPTY_HASH", operationalPolicy.hash)
    operationalPolicy.hash = "GENESIS"
  end

  local legacyBaseline = ensureTable(db, "legacyBaseline", defaultDB.legacyBaseline, root, changes, scope .. ".legacyBaseline")
  for _, key in ipairs({ "evidence", "sources", "findings", "decisions", "activeDecisionByEvidence", "recoveries", "auditLog" }) do
    ensureTable(legacyBaseline, key, {}, root, changes, scope .. ".legacyBaseline." .. key)
  end
  if legacyBaseline.schema ~= 1 then
    quarantine(root, changes, scope .. ".legacyBaseline.schema", "UNSUPPORTED_LEGACY_BASELINE_SCHEMA", legacyBaseline.schema)
    db.legacyBaseline = deepcopy(defaultDB.legacyBaseline)
  elseif legacyBaseline.status ~= "LEGACY_PREPARED" and legacyBaseline.status ~= "BASELINE_APPROVED" then
    quarantine(root, changes, scope .. ".legacyBaseline.status", "INVALID_LEGACY_BASELINE_STATUS", legacyBaseline.status)
    legacyBaseline.status = "LEGACY_PREPARED"
  elseif legacyBaseline.baseline ~= nil and type(legacyBaseline.baseline) ~= "table" then
    quarantine(root, changes, scope .. ".legacyBaseline.baseline", "EXPECTED_OPTIONAL_TABLE", legacyBaseline.baseline)
    legacyBaseline.baseline = nil
  end

  ensureTable(db, "backups", {}, root, changes, scope .. ".backups")
  ensureTable(db, "auditLog", {}, root, changes, scope .. ".auditLog")
  local sync = ensureTable(db, "sync", defaultDB.sync, root, changes, scope .. ".sync")
  ensureTable(sync, "seenTransactions", {}, root, changes, scope .. ".sync.seenTransactions")
  ensureTable(sync, "peerStates", {}, root, changes, scope .. ".sync.peerStates")
  local syncV2 = ensureTable(sync, "v2", defaultDB.sync.v2, root, changes, scope .. ".sync.v2")
  ensureTable(syncV2, "requestIndex", {}, root, changes, scope .. ".sync.v2.requestIndex")
  ensureTable(syncV2, "tombstones", {}, root, changes, scope .. ".sync.v2.tombstones")
  ensureTable(syncV2, "replay", {}, root, changes, scope .. ".sync.v2.replay")
  ensureTable(syncV2, "peers", {}, root, changes, scope .. ".sync.v2.peers")
  if syncV2.policyTarget ~= nil then ensureTable(syncV2, "policyTarget", {}, root, changes, scope .. ".sync.v2.policyTarget") end
  if syncV2.schema ~= 1 then
    quarantine(root, changes, scope .. ".sync.v2.schema", "UNSUPPORTED_SYNC_V2_SCHEMA", syncV2.schema)
    sync.v2 = deepcopy(defaultDB.sync.v2)
  elseif syncV2.protocolState ~= "LEGACY_LOCAL" and syncV2.protocolState ~= "CUTOVER_PREPARED" and syncV2.protocolState ~= "V2_ENFORCED" then
    quarantine(root, changes, scope .. ".sync.v2.protocolState", "INVALID_PROTOCOL_STATE", syncV2.protocolState)
    syncV2.protocolState = "LEGACY_LOCAL"
  end
  local settings = ensureTable(db, "settings", defaultDB.settings, root, changes, scope .. ".settings")
  for key, value in pairs(defaultDB.settings) do
    if type(value) == "table" then ensureTable(settings, key, value, root, changes, scope .. ".settings." .. key) end
  end

  if db.profiles ~= nil then
    local profiles = ensureTable(db, "profiles", {}, root, changes, scope .. ".profiles")
    for _, key in ipairs({ "local", "guild", "active" }) do
      if profiles[key] ~= nil then ensureTable(profiles, key, {}, root, changes, scope .. ".profiles." .. key) end
    end
  end
  for _, key in ipairs({ "pendingRestores", "pendingImports" }) do
    if db[key] ~= nil then ensureTable(db, key, {}, root, changes, scope .. "." .. key) end
  end
  if db.currentSeasonId ~= nil and type(db.currentSeasonId) ~= "string" then
    quarantine(root, changes, scope .. ".currentSeasonId", "EXPECTED_OPTIONAL_STRING", db.currentSeasonId)
    db.currentSeasonId = nil
  end
  if db.backupRetention ~= nil and (type(db.backupRetention) ~= "number" or db.backupRetention < 1 or db.backupRetention > 25 or db.backupRetention ~= math.floor(db.backupRetention)) then
    quarantine(root, changes, scope .. ".backupRetention", "OUT_OF_RANGE", db.backupRetention)
    db.backupRetention = defaultDB.backupRetention
  end
end

local function migrateGuild(db)
  if db.version < 2 then
    db.permissions = db.permissions or { adminEvents = {}, activeStandaloneAdmins = {} }
    db.permissions.adminEvents = db.permissions.adminEvents or {}
    db.permissions.activeStandaloneAdmins = db.permissions.activeStandaloneAdmins or {}
    db.ledger = db.ledger or { transactions = {}, playerStates = {}, awardTransactions = {}, evidenceTransactions = {} }
    db.ledger.awardTransactions = db.ledger.awardTransactions or {}
    db.ledger.evidenceTransactions = db.ledger.evidenceTransactions or {}
    db.version = 2
  end
  if db.version < 3 then
    db.preDibs = db.preDibs or { requests = {}, modePolicies = {} }
    db.preDibs.requests = db.preDibs.requests or {}
    db.preDibs.modePolicies = db.preDibs.modePolicies or {}
    for _, request in ipairs(db.preDibs.requests) do
      request.revision = math.max(1, tonumber(request.revision) or 1)
      request.modeAtCreation = request.modeAtCreation or "WILD_OPEN"
      request.delivery = request.delivery or { state = "PENDING" }
    end
    db.version = 3
  end
  if db.version < 4 then
    db.preDibs = db.preDibs or { requests = {}, modePolicies = {}, acquisitions = {} }
    db.preDibs.requests = db.preDibs.requests or {}
    db.preDibs.acquisitions = db.preDibs.acquisitions or {}
    for _, request in ipairs(db.preDibs.requests) do request.difficulty = request.difficulty or "UNKNOWN" end
    db.version = 4
  end
  if db.version < 5 then
    db.preDibs = db.preDibs or { requests = {}, modePolicies = {}, acquisitions = {} }
    db.preDibs.requests = db.preDibs.requests or {}
    for _, request in ipairs(db.preDibs.requests) do
      if request.difficulty == nil or request.difficulty == "" or request.difficulty == "UNKNOWN" then request.difficulty = "Normal" end
    end
    db.version = 5
  end
  if db.version < 6 then
    db.disputes = db.disputes or { version = 1, requests = {}, order = {}, corrections = {} }
    db.disputes.version = tonumber(db.disputes.version) or 1
    db.disputes.requests = db.disputes.requests or {}
    db.disputes.order = db.disputes.order or {}
    db.disputes.corrections = db.disputes.corrections or {}
    db.version = 6
  end
  if db.version < 7 then
    db.preDibs = db.preDibs or { requests = {}, modePolicies = {}, acquisitions = {} }
    db.preDibs.acquisitions = db.preDibs.acquisitions or {}
    for index, record in ipairs(db.preDibs.acquisitions) do
      if type(record) == "table" then
        record.acquisitionId = record.acquisitionId or ("vault-legacy-" .. tostring(index))
        record.guildKey = record.guildKey or (Dibs.GetCharacterScopeKey and Dibs.GetCharacterScopeKey(record.playerName) or Dibs.currentGuildKey)
        record.source = record.source == "VAULT" and "VAULT_LEGACY" or (record.source or "VAULT_LEGACY")
        record.verificationState = record.verificationState or "LEGACY_RECORDED"
        record.evidenceState = record.evidenceState or "MISSING"
        record.claimedAt = record.claimedAt or record.acquiredAt or record.createdAt or time()
        record.createdAt = record.createdAt or record.acquiredAt or record.claimedAt
        record.revision = tonumber(record.revision) or 1
        record.syncState = record.syncState or "LOCAL"
        record.acquisitionKey = record.acquisitionKey or table.concat({
          tostring(record.guildKey or ""), tostring(record.playerName or ""),
          tostring(record.characterId or ""), tostring(record.seasonId or ""),
          tostring(record.resetId or "no-reset"), tostring(record.itemID or ""),
          tostring(record.difficulty or "UNKNOWN"), tostring(record.source or "VAULT_LEGACY"),
        }, "|")
        record.migration = record.migration or { sourceSchemaVersion = 6, migratedAt = time() }
      end
    end
    db.version = 7
  end
  if db.version < 8 then
    db.disputes = db.disputes or { version = 2, requests = {}, order = {}, corrections = {} }
    db.disputes.requests = db.disputes.requests or {}
    db.disputes.order = db.disputes.order or {}
    db.disputes.corrections = db.disputes.corrections or {}
    db.disputes.operationStates = db.disputes.operationStates or {}
    db.disputes.version = math.max(tonumber(db.disputes.version) or 2, 3)
    db.version = 8
  end
end

Dibs.Persistence.MigrateGuild = Dibs.Persistence.MigrateGuild or migrateGuild

local function persistenceStatus(state, diagnostic, readOnly)
  return { state = state, diagnostic = diagnostic, readOnly = readOnly == true }
end

function Dibs.GetPersistenceStatus()
  return deepcopy(Dibs.persistenceStatus or persistenceStatus("VALID", nil, false))
end

local function setReadOnlyRecovery(source, state, diagnostic)
  Dibs._persistenceRuntimeDB = Dibs._persistenceRuntimeDB or deepcopy(defaultDB)
  Dibs.db = Dibs._persistenceRuntimeDB
  Dibs.persistenceStatus = persistenceStatus(state, diagnostic, true)
  Dibs._persistenceSource = source
end

local function isReadyRoot(root, guildKey)
  if type(root) ~= "table" then return false, "root-type" end
  if root.schemaVersion ~= ROOT_SCHEMA_VERSION then return false, "root-schema" end
  if type(root.guilds) ~= "table" then return false, "guild-map-type" end
  if type(root.persistenceRecovery) ~= "table" then return false, "recovery-metadata-type" end
  local db = root.guilds[guildKey]
  if type(db) ~= "table" then return false, "guild-entry-type" end
  if db.version ~= GUILD_SCHEMA_VERSION then return false, "guild-schema" end
  for _, key in ipairs({ "seasons", "rankRules", "ledger", "permissions", "preDibs", "disputes", "reconciliation", "characterEligibility", "governance", "seasonalRoster", "backups", "auditLog", "sync", "settings" }) do
    if type(db[key]) ~= "table" then return false, "guild-subtree-" .. key end
  end
  local seasonalRoster = db.seasonalRoster
  if seasonalRoster.schema == 2 and (not isWholeNumber(seasonalRoster.nextId) or seasonalRoster.nextId < 1
    or type(seasonalRoster.seasons) ~= "table" or type(seasonalRoster.auditLog) ~= "table"
    or type(seasonalRoster.seasonAliases) ~= "table" or type(seasonalRoster.seasonAliases.records) ~= "table"
    or type(seasonalRoster.auditOperationIndex) ~= "table" or type(seasonalRoster.operations) ~= "table") then
    return false, "guild-subtree-seasonalRoster-shape"
  end
  return true
end

local function adoptPreservedBackups(root, db, guildKey, changes)
  local preserved = type(root.preservedBackups) == "table" and root.preservedBackups[guildKey]
  if type(preserved) ~= "table" then return end
  root.preservedBackups[guildKey] = nil
  if next(root.preservedBackups) == nil then root.preservedBackups = nil end
  changes.changed = true
  if type(db.backups) ~= "table" then db.backups = {} end
  local known = {}
  for _, snapshot in ipairs(db.backups) do
    if type(snapshot) == "table" and snapshot.snapshotId then known[snapshot.snapshotId] = true end
  end
  for _, snapshot in ipairs(type(preserved.backups) == "table" and preserved.backups or {}) do
    if type(snapshot) == "table" and snapshot.snapshotId and not known[snapshot.snapshotId] then
      db.backups[#db.backups + 1] = deepcopy(snapshot)
      known[snapshot.snapshotId] = true
    end
  end
  if isWholeNumber(preserved.backupRetention) and preserved.backupRetention >= 1 then
    db.backupRetention = preserved.backupRetention
  end
  table.sort(db.backups, function(a, b) return (tonumber(a.createdAt) or 0) > (tonumber(b.createdAt) or 0) end)
end

local function ensureDB()
  local dbName = Dibs.SAVED_VARIABLE_NAME or "RCLootCouncil_dibsDB"
  local renderStats = Dibs.UIRenderStats
  local guildKeyStartedAt = renderStats and renderStats.Begin and renderStats.Begin(false)
  local guildKey = Dibs.GetGuildKey()
  if renderStats and renderStats.Record then
    renderStats.Record("Core data", "get-db-guild-key", guildKeyStartedAt)
  end
  Dibs.currentGuildKey = guildKey
  local source = _G[dbName]
  if source == nil and type(_G.DibsDB) == "table" then source = _G.DibsDB end

  local readyCheckStartedAt = renderStats and renderStats.Begin and renderStats.Begin(false)
  local sourceMatches = Dibs._persistenceSource == source
  local rootReady, rootFailureReason = false, "source-identity"
  if sourceMatches then rootReady, rootFailureReason = isReadyRoot(source, guildKey) end
  if renderStats and renderStats.Record then
    renderStats.Record("Core data", "get-db-ready-root-check", readyCheckStartedAt)
    if rootReady then
      renderStats.Record("Core data", "get-db-fast-path-hit", readyCheckStartedAt)
    else
      renderStats.Record("Core data", "get-db-fast-path-miss", readyCheckStartedAt)
      renderStats.Record("Core data", "get-db-fast-path-miss-" .. tostring(rootFailureReason or "unknown"), readyCheckStartedAt)
    end
  end
  if rootReady then
    Dibs.db = source.guilds[guildKey]
    Dibs.persistenceStatus = Dibs.persistenceStatus or persistenceStatus("VALID", nil, false)
    _G.DibsDB = Dibs.db
    return
  end

  if type(source) == "table" and isWholeNumber(source.schemaVersion) and source.schemaVersion > ROOT_SCHEMA_VERSION then
    setReadOnlyRecovery(source, "FUTURE_UNSUPPORTED", "SavedVariables schema " .. tostring(source.schemaVersion) .. " is newer than supported schema " .. tostring(ROOT_SCHEMA_VERSION) .. "; update RCLootCouncil_dibs before modifying data.")
    return
  end

  -- Detect an unsupported guild schema before cloning the full SavedVariables
  -- root. Keep the same read-only fallback as the staged validation below.
  local sourceGuild = type(source) == "table" and type(source.guilds) == "table"
    and source.guilds[guildKey] or nil
  if sourceMatches and rootFailureReason == "guild-schema" and type(sourceGuild) == "table"
    and isWholeNumber(sourceGuild.version) and sourceGuild.version > GUILD_SCHEMA_VERSION then
    if renderStats and renderStats.Record then
      renderStats.Record("Core data", "get-db-future-guild-schema", readyCheckStartedAt)
    end
    setReadOnlyRecovery(source, "FUTURE_UNSUPPORTED", "Guild database version " .. tostring(sourceGuild.version) .. " is newer than supported version " .. tostring(GUILD_SCHEMA_VERSION) .. "; update RCLootCouncil_dibs before modifying data.")
    return
  end

  local changes = { changed = false, migration = false, recovery = false, needsBackup = false }
  local staged
  local sourceCopyStartedAt = renderStats and renderStats.Begin and renderStats.Begin(false)
  if source == nil then
    staged = newRoot()
    changes.changed = true
  elseif type(source) ~= "table" then
    staged = newRoot()
    quarantine(staged, changes, "root", "EXPECTED_TABLE", source)
  else
    staged = deepcopy(source)
  end
  if renderStats and renderStats.Record then
    renderStats.Record("Core data", "get-db-root-copy", sourceCopyStartedAt)
  end

  if isFlatLegacyRoot(staged) then
    local legacy = staged
    staged = newRoot()
    if guildKey:find(":no-guild:", 1, true) and type(legacy.preDibs) == "table" and type(legacy.preDibs.acquisitions) == "table" then
      local activeLegacy = deepcopy(legacy)
      activeLegacy.preDibs = deepcopy(legacy.preDibs)
      activeLegacy.preDibs.acquisitions = {}
      staged.guilds[guildKey] = activeLegacy
      for _, acquisition in ipairs(legacy.preDibs.acquisitions) do
        if type(acquisition) == "table" then
          local ownerScope = acquisition.guildKey
          if not ownerScope or ownerScope == "" then
            ownerScope = Dibs.GetCharacterScopeKey(acquisition.playerName)
          end
          staged.guilds[ownerScope] = staged.guilds[ownerScope] or { version = 1, preDibs = { requests = {}, modePolicies = {}, acquisitions = {} } }
          local ownerPreDibs = staged.guilds[ownerScope].preDibs
          ownerPreDibs.acquisitions = ownerPreDibs.acquisitions or {}
          table.insert(ownerPreDibs.acquisitions, deepcopy(acquisition))
        end
      end
    else
      staged.guilds[guildKey] = legacy
    end
    changes.changed, changes.migration, changes.needsBackup = true, true, true
  elseif not isWholeNumber(staged.schemaVersion) then
    if staged.schemaVersion ~= nil then quarantine(staged, changes, "root.schemaVersion", "EXPECTED_SUPPORTED_INTEGER", staged.schemaVersion) end
    staged.schemaVersion = ROOT_SCHEMA_VERSION
    changes.changed, changes.migration, changes.needsBackup = true, true, true
  elseif staged.schemaVersion < ROOT_SCHEMA_VERSION then
    staged.schemaVersion = ROOT_SCHEMA_VERSION
    changes.changed, changes.migration, changes.needsBackup = true, true, true
  end

  ensureRecoveryMetadata(staged, changes)
  if type(staged.guilds) ~= "table" then
    quarantine(staged, changes, "root.guilds", "EXPECTED_TABLE", staged.guilds)
    staged.guilds = {}
  end
  for _, key in ipairs(sortedKeys(staged.guilds)) do
    if type(staged.guilds[key]) ~= "table" then
      quarantine(staged, changes, "root.guilds[" .. tostring(key) .. "]", "EXPECTED_GUILD_TABLE", staged.guilds[key])
      staged.guilds[key] = nil
    end
  end

  local existingGuild = staged.guilds[guildKey]
  local isNewGuild = existingGuild == nil
  if existingGuild == nil then
    staged.guilds[guildKey] = {}
    changes.changed = true
  end
  local db = staged.guilds[guildKey]
  if type(db) ~= "table" then
    quarantine(staged, changes, "root.guilds[" .. tostring(guildKey) .. "]", "EXPECTED_GUILD_TABLE", db)
    db = {}
    staged.guilds[guildKey] = db
  end

  if not isNewGuild then
    if isWholeNumber(db.version) and db.version > GUILD_SCHEMA_VERSION then
      setReadOnlyRecovery(source, "FUTURE_UNSUPPORTED", "Guild database version " .. tostring(db.version) .. " is newer than supported version " .. tostring(GUILD_SCHEMA_VERSION) .. "; update RCLootCouncil_dibs before modifying data.")
      return
    elseif db.version == nil then
      db.version = 1
      changes.changed, changes.recovery, changes.migration, changes.needsBackup = true, true, true, true
    elseif not isWholeNumber(db.version) or db.version < 1 then
      quarantine(staged, changes, "guilds[" .. tostring(guildKey) .. "].version", "EXPECTED_SUPPORTED_INTEGER", db.version)
      db.version = 1
      changes.migration = true
    elseif db.version < GUILD_SCHEMA_VERSION then
      changes.migration, changes.needsBackup = true, true
    end
  end

  local subtreeValidationStartedAt = renderStats and renderStats.Begin and renderStats.Begin(false)
  validateGuildSubtrees(db, staged, changes, guildKey)
  if renderStats and renderStats.Record then
    renderStats.Record("Core data", "get-db-subtree-validation", subtreeValidationStartedAt)
  end
  if changes.migration then
    local ok, migrationError = pcall(Dibs.Persistence.MigrateGuild, db)
    if not ok then
      setReadOnlyRecovery(source, "RECOVERABLE_INVALID", "SavedVariables migration failed without committing changes: " .. tostring(migrationError))
      return
    end
  end
  local defaultsStartedAt = renderStats and renderStats.Begin and renderStats.Begin(false)
  mergeDefaults(db, defaultDB)
  if renderStats and renderStats.Record then
    renderStats.Record("Core data", "get-db-merge-defaults", defaultsStartedAt)
  end
  adoptPreservedBackups(staged, db, guildKey, changes)

  if changes.needsBackup and source ~= nil then addStartupBackup(staged, source, changes.recovery and "recovery" or "migration") end
  if changes.migration or changes.recovery then
    staged.persistenceRecovery.lastMigration = {
      sourceSchemaVersion = type(source) == "table" and source.schemaVersion or nil,
      targetSchemaVersion = ROOT_SCHEMA_VERSION,
      guildKey = guildKey,
      result = changes.recovery and "RECOVERABLE_INVALID" or "MIGRATABLE",
    }
  end

  _G[dbName] = staged
  Dibs.db = staged.guilds[guildKey]
  Dibs._persistenceRuntimeDB = nil
  Dibs._persistenceSource = staged
  Dibs.persistenceStatus = persistenceStatus(changes.recovery and "RECOVERABLE_INVALID" or (changes.migration and "MIGRATABLE" or "VALID"), nil, false)
  _G.DibsDB = Dibs.db
end

---@return DibsGuildDB db Active guild-scoped database after migration/defaulting.
function Dibs.GetDB()
  local renderStats = Dibs.UIRenderStats
  local ensureStartedAt = renderStats and renderStats.Begin and renderStats.Begin(false)
  ensureDB()
  if renderStats and renderStats.Record then
    renderStats.Record("Core data", "get-db-ensure", ensureStartedAt)
  end

  if Dibs.DeveloperSandboxStore and Dibs.DeveloperSandboxStore.Initialize then
    local sandboxStartedAt = renderStats and renderStats.Begin and renderStats.Begin(false)
    Dibs.DeveloperSandboxStore.Initialize()
    if renderStats and renderStats.Record then
      renderStats.Record("Core data", "get-db-sandbox-store", sandboxStartedAt)
    end
  end
  return Dibs.db
end

Dibs.CoreAPI = Dibs.CoreAPI or {}

local function coreActorIsLocal(actor)
  if actor == nil then return true end
  if not Dibs.Permissions or type(Dibs.Permissions.CanonicalPlayerId) ~= "function" then return false end
  local actorId = Dibs.Permissions.CanonicalPlayerId(actor)
  local localId = Dibs.Permissions.CanonicalPlayerId(nil)
  local localName = Dibs.GetPlayerName and Dibs.GetPlayerName() or nil
  local localNameId = Dibs.Permissions.CanonicalPlayerId(localName)
  return actorId ~= nil and (
    (localId ~= nil and string.lower(tostring(actorId)) == string.lower(tostring(localId)))
      or (localNameId ~= nil and string.lower(tostring(actorId)) == string.lower(tostring(localNameId)))
  )
end

local function coreActorCanViewAll(actor)
  if not Dibs.Permissions or type(Dibs.Permissions.GetGuildRole) ~= "function" then return false end
  if not coreActorIsLocal(actor) then return false end
  local role = Dibs.Permissions.GetGuildRole(actor)
  return role == "gm" or role == "officer"
end

local function coreActorMatchesPlayer(actor, player)
  if not Dibs.Permissions or type(Dibs.Permissions.CanonicalPlayerId) ~= "function" then return false end
  if actor == nil then actor = Dibs.GetPlayerName and Dibs.GetPlayerName() or nil end
  local actorId = Dibs.Permissions.CanonicalPlayerId(actor)
  local playerId = Dibs.Permissions.CanonicalPlayerId(player)
  return actorId ~= nil and playerId ~= nil and string.lower(tostring(actorId)) == string.lower(tostring(playerId))
end

---@param request table|nil Request containing `name` and optional actor identity.
---@return DibsSeason|nil season Created season, or nil when authority/validation fails.
-- Side effects: Persists a season through ProtectedActions.
function Dibs.CoreAPI.createSeason(request)
  local payload = request or {}
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
    and Dibs.ProtectedActions.Execute("season.create", payload.actor or payload.actorIdentity, payload)
  return result and result.ok and result.value or nil
end

---@param request table|nil Request containing `seasonId` and optional actor identity.
---@return table|nil result Active season ID, or nil when the action is denied.
-- Side effects: Updates `db.currentSeasonId`.
function Dibs.CoreAPI.setActiveSeason(request)
  local payload = request or {}
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
    and Dibs.ProtectedActions.Execute("season.set", payload.actor or payload.actorIdentity, payload)
  return result and result.ok and { activeSeasonId = result.value } or nil
end

---@param request table|nil Optional officer actor context.
---@return table result `{seasons=...}` or an empty officer-scoped result.
function Dibs.CoreAPI.listSeasons(request)
  if not coreActorCanViewAll(request and (request.actor or request.actorIdentity) or nil) then
    return { seasons = {}, reasonCode = "OFFICER_SCOPE_REQUIRED" }
  end
  local seasons = Dibs.Seasons and Dibs.Seasons.ListSeasons and Dibs.Seasons.ListSeasons() or {}
  return { seasons = seasons }
end

function Dibs.CoreAPI.setRankAllocation(request)
  local payload = request or {}
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
    and Dibs.ProtectedActions.Execute("rank.set", payload.actor or payload.actorIdentity, payload)
  local rule = result and result.ok and result.value
  local reasonCode = result and result.reasonCode
  return rule and {
    seasonId = payload.seasonId,
    rankIndex = rule.rankIndex,
    allocation = rule.allocation,
    rankName = rule.rankName,
    enabled = rule.enabled ~= false,
  } or { reasonCode = reasonCode }
end

function Dibs.CoreAPI.getRankAllocation(request)
  local payload = request or {}
  if not coreActorCanViewAll(payload.actor or payload.actorIdentity) then
    return nil, "OFFICER_SCOPE_REQUIRED"
  end
  local rule = Dibs.RankRules and Dibs.RankRules.GetRankAllocation and Dibs.RankRules.GetRankAllocation(payload.seasonId, payload.rankIndex) or nil
  return rule and {
    allocation = rule.allocation,
    rankName = rule.rankName,
    enabled = rule.enabled ~= false,
  } or nil
end

function Dibs.CoreAPI.getEligibilityPolicy(request)
  local payload = request or {}
  return Dibs.CharacterEligibility and Dibs.CharacterEligibility.GetPolicy
    and Dibs.CharacterEligibility.GetPolicy(payload.seasonId, payload.family) or nil
end

function Dibs.CoreAPI.setEligibilityPolicy(request)
  local payload = request or {}
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
    and Dibs.ProtectedActions.Execute("eligibility.policy.set", payload.actor or payload.actorIdentity, payload)
  return result and result.ok and result.value or { reasonCode = result and result.reasonCode or "AUTHORITY_UNAVAILABLE" }
end

function Dibs.CoreAPI.evaluateEligibility(request)
  local payload = request or {}
  if not Dibs.CharacterEligibility or not Dibs.CharacterEligibility.Evaluate then
    return { outcome = "review", reasonCode = "ELIGIBILITY_UNAVAILABLE" }
  end
  return Dibs.CharacterEligibility.Evaluate(payload.itemContext or payload, payload.playerName, payload.seasonId)
end

function Dibs.CoreAPI.declareCharacterRelationship(request)
  local payload = request or {}
  return Dibs.CharacterEligibility and Dibs.CharacterEligibility.DeclareRelationship
    and Dibs.CharacterEligibility.DeclareRelationship(payload, payload.actor or payload.actorIdentity) or nil
end

function Dibs.CoreAPI.reviewCharacterRelationship(request)
  local payload = request or {}
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
    and Dibs.ProtectedActions.Execute("eligibility.relationship.review", payload.actor or payload.actorIdentity, payload)
  return result and result.ok and result.value or { reasonCode = result and result.reasonCode or "AUTHORITY_UNAVAILABLE" }
end

function Dibs.CoreAPI.requestMainChange(request)
  local payload = request or {}
  return Dibs.CharacterEligibility and Dibs.CharacterEligibility.RequestMainChange
    and Dibs.CharacterEligibility.RequestMainChange(payload, payload.actor or payload.actorIdentity) or nil
end

function Dibs.CoreAPI.approveMainChange(request)
  local payload = request or {}
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
    and Dibs.ProtectedActions.Execute("eligibility.main.review", payload.actor or payload.actorIdentity, payload)
  return result and result.ok and result.value or { reasonCode = result and result.reasonCode or "AUTHORITY_UNAVAILABLE" }
end

function Dibs.CoreAPI.createProbationException(request)
  local payload = request or {}
  local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
    and Dibs.ProtectedActions.Execute("eligibility.exception.create", payload.actor or payload.actorIdentity, payload)
  return result and result.ok and result.value or { reasonCode = result and result.reasonCode or "AUTHORITY_UNAVAILABLE" }
end

---@param request table Transaction fields plus actor/actorIdentity.
---@return table result Append result with `accepted`, `value`, and optional `reasonCode`.
-- Side effects: Appends exactly one immutable ledger transaction or records an idempotent replay.
function Dibs.CoreAPI.appendTransaction(request)
  local payload = request or {}
  if not Dibs.Ledger or not Dibs.Ledger.AppendTransaction then
    return { accepted = false, reasonCode = "LEDGER_UNAVAILABLE" }
  end
  local actionByType = {
    DIB_GRANTED = "ledger.grant",
    DIB_USED = "ledger.use",
    DIB_REFUNDED = "ledger.refund",
    DIB_REVOKED = "ledger.adjust",
    DIB_ADMIN_ADJUSTMENT = "ledger.adjust",
    SEASON_ALLOCATION = "ledger.adjust",
  }
  local actionId = actionByType[payload.actionType or payload.type] or "ledger.adjust"
  local actor = payload.actor or payload.actorIdentity
  local decision = Dibs.Permissions and Dibs.Permissions.Evaluate and Dibs.Permissions.Evaluate(actionId, actor)
  if not decision or decision.allowed ~= true then
    return { accepted = false, idempotentReplay = false, reasonCode = decision and decision.reasonCode or "AUTHORITY_UNAVAILABLE" }
  end
  local transaction = {}
  for key, value in pairs(payload) do
    if key ~= "actor" and key ~= "actorIdentity" then transaction[key] = value end
  end
  transaction.actorId = transaction.actorId or decision.actorId
  return Dibs.Ledger.AppendTransaction(transaction, { action = actionId, actor = actor })
end

---@param request table|nil Player/season query and actor identity.
---@return table result Permission-filtered transaction list.
function Dibs.CoreAPI.getTransactions(request)
  local payload = request or {}
  local actor = payload.actor or payload.actorIdentity
  local requestedPlayer = payload.playerGuid or payload.playerName
  if not coreActorCanViewAll(actor) then
    requestedPlayer = requestedPlayer or (Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
    if not coreActorMatchesPlayer(actor, requestedPlayer) then
      return { transactions = {}, reasonCode = "PLAYER_SCOPE_REQUIRED" }
    end
  end
  local transactions = Dibs.Ledger and Dibs.Ledger.GetTransactions and Dibs.Ledger.GetTransactions(payload.seasonId, requestedPlayer) or {}
  return { transactions = transactions }
end

function Dibs.CoreAPI.getPlayerSeasonState(request)
  local payload = request or {}
  local actor = payload.actor or payload.actorIdentity
  local requestedPlayer = payload.playerGuid or payload.playerName
  if not coreActorCanViewAll(actor) then
    requestedPlayer = requestedPlayer or (Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
    if not coreActorMatchesPlayer(actor, requestedPlayer) then
      return nil, "PLAYER_SCOPE_REQUIRED"
    end
  end
  return Dibs.Ledger and Dibs.Ledger.GetPlayerSeasonState and Dibs.Ledger.GetPlayerSeasonState(payload.seasonId, requestedPlayer)
end

---@param request table Action ID and actor identity to evaluate.
---@return table decision Authorization/readiness decision with stable reason code.
function Dibs.CoreAPI.canExecuteAuthoritativeAction(request)
  local payload = request or {}
  local decision = Dibs.Permissions and Dibs.Permissions.Evaluate and Dibs.Permissions.Evaluate(payload.actionId, payload.actor)
  if not decision then
    return { allowed = false, authoritySource = "none", reasonCode = "AUTHORITY_UNAVAILABLE" }
  end
  return {
    allowed = decision.allowed == true,
    authoritySource = decision.authority,
    reasonCode = decision.reasonCode,
  }
end

---@param prefix string|nil Identifier prefix.
---@return string id Opaque unique identifier containing a timestamp/counter.
function Dibs.NewId(prefix)
  local timestamp = tostring(time() or 0)
  local randomPart = tostring(math.random(100000, 999999))
  return (prefix or "dibs") .. "-" .. timestamp .. "-" .. randomPart
end

---@return string|nil seasonId Active season identifier, if configured.
function Dibs.GetCurrentSeasonId(dbOverride)
  local db = type(dbOverride) == "table" and dbOverride or nil
  if not db then
    ensureDB()
    db = Dibs.db
  end
  if db.currentSeasonId and db.currentSeasonId ~= "" then
    local selected = type(db.seasons) == "table" and db.seasons[db.currentSeasonId] or nil
    if selected and selected.isActive == true and not selected.isArchived and not selected.isDraft then
      return db.currentSeasonId
    end
    if Dibs.Seasons and Dibs.Seasons.GetCurrent then
      local season = Dibs.Seasons.GetCurrent(db)
      return season and season.id or nil
    end
    return nil
  end

  -- Preserve the legacy default-season initialization path, which may mutate
  -- the active SavedVariables database when no current season has been set.
  if dbOverride then ensureDB(); db = Dibs.db end
  if Dibs.Seasons and Dibs.Seasons.GetOrCreateDefault then
    local season = Dibs.Seasons.GetOrCreateDefault()
    if season then
      Dibs.Seasons.SetCurrent(season.id)
    end
  end

  return db and db.currentSeasonId
end

---@return string playerName Canonical local player name/GUID representation.
function Dibs.GetPlayerName()
  local name, realm
  if type(UnitFullName) == "function" then
    name, realm = UnitFullName("player")
  end
  name = name or (type(UnitName) == "function" and UnitName("player"))
  if not name then return "UnknownPlayer" end
  -- UnitFullName("player") always reports an empty realm for the local unit (you are
  -- trivially "same realm" as yourself); fall back to GetRealmName() in that case too.
  if not realm or realm == "" then
    realm = type(GetRealmName) == "function" and GetRealmName() or nil
  end
  if realm and realm ~= "" and not tostring(name):find("-", 1, true) then
    return tostring(name) .. "-" .. tostring(realm)
  end
  return tostring(name)
end

---@return integer timestamp Current Unix timestamp.
function Dibs.GetTimestamp()
  return time()
end

function Dibs.Message(text, options)
  local value = tostring(text or "")
  local module, level = value:match("^%[([^%]]+)%]%s*"), nil
  if module then
    local suffix = module:match("[Dd]ebug")
    level = suffix and 4 or 1
  else
    module, level = "core", 1
  end
  if Dibs.DebugLogs and Dibs.DebugLogs.Add then Dibs.DebugLogs.Add(module, level, value) end
  -- User-facing command/status messages must remain visible even when an
  -- officer sets a diagnostic module to level 0.  Only explicit diagnostic
  -- messages use the debug-level filter.
  local isDiagnostic = value:match("^%[([^%]]*[Dd]ebug[^%]]*)%]") ~= nil
    or value:match("^EJDBG") ~= nil
  if isDiagnostic and Dibs.DebugEnabled and not Dibs.DebugEnabled(module, level) then return end
  if type(options) == "table" and options.chat == false then return end
  if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
    DEFAULT_CHAT_FRAME:AddMessage("|cff8b5cf6Dibs|r " .. value)
  end
end

function Dibs.DebugEnabled(module, level)
  local settings = Dibs.GetLocalSettings and Dibs.GetLocalSettings() or {}
  local levels = settings.debugLevels or { all = 1 }
  local threshold = tonumber(levels[module])
  if threshold == nil then threshold = tonumber(levels.all) or 1 end
  return (tonumber(threshold) or 0) >= (tonumber(level) or 1)
end

function Dibs.SetDebugLevel(module, level, actor)
  if not Dibs.Permissions or type(Dibs.Permissions.Can) ~= "function"
    or not Dibs.Permissions.Can("settings.modify", actor) then
    return nil, "GUILD_ADMIN_REQUIRED"
  end
  module = string.lower(tostring(module or "all"))
  level = math.max(0, math.min(5, tonumber(level) or 0))
  local settings = Dibs.GetLocalSettings and Dibs.GetLocalSettings() or {}
  settings.debugLevels = settings.debugLevels or {}
  settings.debugLevels[module] = level
  return level, nil
end

function Dibs.GetDebugLevels()
  return (Dibs.GetLocalSettings and Dibs.GetLocalSettings().debugLevels) or { all = 1 }
end

function Dibs.BuildDebugReport()
  local levels = Dibs.GetDebugLevels()
  local size = Dibs.ImportExport and Dibs.ImportExport.GetSizeDiagnostics and Dibs.ImportExport.GetSizeDiagnostics() or {}
  local formatSize = Dibs.ImportExport and Dibs.ImportExport.FormatSize or tostring
  local largestSections = {}
  for index = 1, math.min(5, #(size.largestSections or {})) do
    local section = size.largestSections[index]
    largestSections[#largestSections + 1] = tostring(section.name) .. "=" .. formatSize(section.bytes)
  end
  local clubId, streamId = nil, nil
  if Dibs.PreDibs and Dibs.PreDibs.GetRaidDibsChannel then
    clubId, streamId = Dibs.PreDibs.GetRaidDibsChannel()
  end
  local rc = Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetLocalStatus and Dibs.RCLootCouncil.GetLocalStatus() or nil
  local vote = Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetVotingIntegrationStatus and Dibs.RCLootCouncil.GetVotingIntegrationStatus() or {}
  local projection = Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetConfigProjectionStatus and Dibs.RCLootCouncil.GetConfigProjectionStatus() or {}
  local projectionDefault = projection.default or {}
  local syncStatus = Dibs.Sync and Dibs.Sync.GetSynchronizationStatus and Dibs.Sync.GetSynchronizationStatus() or {}
  local mismatch = syncStatus.lastProtocolMismatch
  local addonMismatch = syncStatus.lastAddonVersionMismatch
  local additionalCount = 0
  for _ in pairs(projection.additional or {}) do additionalCount = additionalCount + 1 end
  local lines = {
    "Dibs debug report",
    "Version: " .. tostring(Dibs.VERSION),
    "Database size: serializedDB=" .. formatSize(size.databaseBytes) .. " fullPayload=" .. formatSize(size.fullPayloadBytes) .. " fullPackage=" .. formatSize(size.fullPackageBytes) .. " backupLimit=" .. formatSize(size.backupLimitBytes) .. " portableLimit=" .. formatSize(size.portableLimitBytes),
    "Largest full sections: " .. (#largestSections > 0 and table.concat(largestSections, ", ") or "unavailable"),
    "Framework: " .. Dibs.GetFrameworkStatus(),
    "RCLootCouncil: " .. tostring(rc and (rc.diagnostic or rc.status or "available") or "absent") .. " reason=" .. tostring(rc and rc.reasonCode or "RC_ABSENT"),
    "Capabilities: " .. tostring(Dibs.Capabilities and Dibs.Capabilities.FormatDiagnostics and Dibs.Capabilities.FormatDiagnostics() or "unavailable"),
    "RCLootCouncil capabilities: " .. tostring(rc and rc.capabilities and (rc.capabilities.masterLooter and "masterLooter " or "") .. (rc.capabilities.awardCallback and "awardCallback " or "") .. (rc.capabilities.awardIdentity and "awardIdentity" or "none") or "none"),
    "Config projection: addon=" .. tostring(projection.addonFound == true) .. " profiles=" .. tostring(projection.profileCount or 0) .. " defaultButtons=" .. tostring(projectionDefault.activeButtons or "none") .. " dibButton=" .. tostring(projectionDefault.buttonDibIndex or "none") .. " dibResponse=" .. tostring(projectionDefault.responseDibIndex or "none") .. " additionalSets=" .. tostring(additionalCount),
    "Voting columns: status=" .. tostring(vote.status or "unavailable") .. " publicColumnApi=" .. tostring(vote.publicColumnApi) .. " requiredRCLootCouncil=" .. tostring(vote.requiredVersion or "unknown") .. " Dibs=" .. tostring(vote.dibsColumnIndex or "none") .. " Convert=" .. tostring(vote.convertColumnIndex or "none"),
    "Season: " .. tostring(Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId() or "none"),
    "Synchronization: governance=" .. tostring(syncStatus.governanceAdopted == true) .. " policy=" .. tostring(syncStatus.operationalPolicyAdopted == true) .. " seasonCatalogRevision=" .. tostring(syncStatus.seasonCatalogRevision or 0) .. " pendingAwards=" .. tostring(syncStatus.pendingAwardProposals or 0),
    "Protocol mismatch: " .. (mismatch and ("sender=" .. tostring(mismatch.sender) .. " local=" .. tostring(mismatch.localMajor) .. " remote=" .. tostring(mismatch.remoteMajor)) or "none"),
    "Addon version mismatch: " .. (addonMismatch and ("sender=" .. tostring(addonMismatch.sender) .. " local=" .. tostring(addonMismatch.localVersion) .. " remote=" .. tostring(addonMismatch.remoteVersion) .. " reason=" .. tostring(addonMismatch.reasonCode)) or "none"),
    "Raid Dibs: " .. (clubId and ("available clubId=" .. tostring(clubId) .. " streamId=" .. tostring(streamId)) or "unavailable"),
    "Debug levels: all=" .. tostring(levels.all or 1) .. " announce=" .. tostring(levels.announce or "inherit") .. " sync=" .. tostring(levels.sync or "inherit") .. " ui=" .. tostring(levels.ui or "inherit") .. " encounter_journal=" .. tostring(levels.encounter_journal or "inherit"),
  }
  if Dibs.PreDibs and Dibs.PreDibs.GetVaultDiagnostics then
    local vault = Dibs.PreDibs.GetVaultDiagnostics()
    lines[#lines + 1] = "Great Vault: records=" .. tostring(vault.total) .. " legacy=" .. tostring(vault.legacy)
      .. " review=" .. tostring(vault.reviewRequired) .. " conflicts=" .. tostring(vault.conflicts)
      .. " synced=" .. tostring(vault.synced)
  end
  local moduleDiagnostics = Dibs.OperationalPolicy and Dibs.OperationalPolicy.GetModuleManagementDiagnostics
    and Dibs.OperationalPolicy.GetModuleManagementDiagnostics(nil)
  if moduleDiagnostics then
    lines[#lines + 1] = "Module management: governanceInitialized=" .. tostring(moduleDiagnostics.governanceInitialized)
      .. " governanceActive=" .. tostring(moduleDiagnostics.governanceActive)
      .. " governanceRevision=" .. tostring(moduleDiagnostics.governanceRevision)
      .. " canonicalPlayer=" .. tostring(moduleDiagnostics.canonicalPlayer or "unavailable")
      .. " governanceGM=" .. tostring(moduleDiagnostics.governanceGM or "unavailable")
      .. " gmIdentityMatch=" .. tostring(moduleDiagnostics.gmIdentityMatch)
      .. " operationalPolicyReady=" .. tostring(moduleDiagnostics.operationalPolicyReady)
      .. " canManageModules=" .. tostring(moduleDiagnostics.canManageModules)
      .. " blockingReason=" .. tostring(moduleDiagnostics.blockingReason or "none")
  end
  return table.concat(lines, "\n")
end

function Dibs.GetFrameworkStatus()
  local ace3 = Dibs.Ace3
  local libraries = ace3 and ace3.libs or {}
  local function enabled(name)
    return libraries and libraries[name] and "yes" or "no"
  end
  return "Ace3: GUI=" .. enabled("gui") ..
    " | Config=" .. enabled("config") ..
    " | Comm=" .. enabled("comm") ..
    " | Event=" .. enabled("event") ..
    " | Timer=" .. enabled("timer")
end

-- Opt-in, session-only UI render timing. This stays idle unless explicitly
-- enabled with `/dibs perf on`; it never copies addon data or writes SavedVariables.
-- Leave room for counters from Player and Officer routes in the same session.
-- A single profiling session can visit many pages with nested measurements.
-- Keep the session bounded, but leave enough room that later routes are not
-- silently omitted after a few large pages have been opened.
local UI_RENDER_STATS_MAX_PAGES = 512
local uiRenderStats = { enabled = false, pages = {}, pageCount = 0, droppedPageCount = 0 }
Dibs.UIRenderStats = Dibs.UIRenderStats or {}
function Dibs.UIRenderStats.SetEnabled(enabled)
  uiRenderStats.enabled = enabled == true
  return uiRenderStats.enabled
end
function Dibs.UIRenderStats.IsEnabled()
  return uiRenderStats.enabled == true
end
local function getLuaHeapKB()
  local collect = _G.collectgarbage
  if type(collect) ~= "function" then return nil end
  local ok, value = pcall(collect, "count")
  return ok and type(value) == "number" and value or nil
end
function Dibs.UIRenderStats.Begin(trackHeap)
  if not uiRenderStats.enabled then return nil end
  local timer = _G.debugprofilestop
  if type(timer) ~= "function" then return nil end
  local heapKB
  if trackHeap ~= false then heapKB = getLuaHeapKB() end
  return { startedAt = timer(), heapKB = heapKB }
end
function Dibs.UIRenderStats.Record(kind, page, startedAt)
  if not uiRenderStats.enabled then return false end
  local startTime = type(startedAt) == "table" and startedAt.startedAt or startedAt
  if type(startTime) ~= "number" then return false end
  local timer = _G.debugprofilestop
  if type(timer) ~= "function" then return false end
  local elapsed = math.max(0, timer() - startTime)
  local heapDeltaKB
  if type(startedAt) == "table" and type(startedAt.heapKB) == "number" then
    local endHeapKB = getLuaHeapKB()
    if type(endHeapKB) == "number" then heapDeltaKB = endHeapKB - startedAt.heapKB end
  end
  local key = tostring(kind or "UI") .. ":" .. tostring(page or "unknown")
  local entry = uiRenderStats.pages[key]
  if not entry then
    if uiRenderStats.pageCount >= UI_RENDER_STATS_MAX_PAGES then
      uiRenderStats.droppedPageCount = uiRenderStats.droppedPageCount + 1
      return false
    end
    entry = {
      kind = tostring(kind or "UI"), page = tostring(page or "unknown"),
      count = 0, totalMs = 0, maxMs = 0,
    }
    uiRenderStats.pages[key] = entry
    uiRenderStats.pageCount = uiRenderStats.pageCount + 1
  end
  entry.count = entry.count + 1
  entry.totalMs = entry.totalMs + elapsed
  entry.lastMs = elapsed
  if elapsed > entry.maxMs then entry.maxMs = elapsed end
  if type(heapDeltaKB) == "number" then
    entry.heapSampleCount = (entry.heapSampleCount or 0) + 1
    entry.heapDeltaTotalKB = (entry.heapDeltaTotalKB or 0) + heapDeltaKB
    entry.heapDeltaLastKB = heapDeltaKB
    if entry.heapDeltaMaxKB == nil or heapDeltaKB > entry.heapDeltaMaxKB then
      entry.heapDeltaMaxKB = heapDeltaKB
    end
  end
  return true
end
function Dibs.UIRenderStats.GetReport()
  local entries = {}
  for _, entry in pairs(uiRenderStats.pages) do
    entries[#entries + 1] = {
      kind = entry.kind, page = entry.page, count = entry.count,
      lastMs = entry.lastMs or 0, maxMs = entry.maxMs, totalMs = entry.totalMs,
      averageMs = entry.count > 0 and entry.totalMs / entry.count or 0,
      heapSampleCount = entry.heapSampleCount or 0,
      heapDeltaLastKB = entry.heapDeltaLastKB,
      heapDeltaMaxKB = entry.heapDeltaMaxKB,
      heapDeltaTotalKB = entry.heapDeltaTotalKB or 0,
      heapDeltaAverageKB = (entry.heapSampleCount or 0) > 0
        and entry.heapDeltaTotalKB / entry.heapSampleCount or 0,
    }
  end
  table.sort(entries, function(a, b)
    if a.maxMs == b.maxMs then return a.kind .. a.page < b.kind .. b.page end
    return a.maxMs > b.maxMs
  end)
  return {
    enabled = uiRenderStats.enabled == true,
    pages = entries,
    droppedPageCount = uiRenderStats.droppedPageCount,
    maxPages = UI_RENDER_STATS_MAX_PAGES,
  }
end
function Dibs.UIRenderStats.Reset()
  uiRenderStats.pages, uiRenderStats.pageCount, uiRenderStats.droppedPageCount = {}, 0, 0
end
function Dibs.UIRenderStats.FormatReport(filter)
  local report = Dibs.UIRenderStats.GetReport()
  local needle = type(filter) == "string" and string.lower(filter) or ""
  local pages = {}
  for _, row in ipairs(report.pages) do
    local label = string.lower(row.kind .. " " .. row.page)
    if needle == "" or label:find(needle, 1, true) then pages[#pages + 1] = row end
  end
  if #pages == 0 then
    if needle ~= "" and #report.pages > 0 then
      return "No UI render timings match '" .. tostring(filter) .. "'."
    end
    return report.enabled and "UI render timing is on; no pages recorded yet."
      or "No UI render timings recorded. Use /dibs perf on, then open or refresh pages."
  end
  local lines = {
    "Dibs UI render time (ms; current session):",
    "Lua heap ΔKB is global net change during each sample; GC noise applies, not addon attribution or allocation volume.",
  }
  if report.droppedPageCount > 0 then
    lines[#lines + 1] = string.format(
      "Warning: %d new timing counters were omitted after the %d-counter session limit.",
      report.droppedPageCount, report.maxPages)
  end
  for index = 1, math.min(20, #pages) do
    local row = pages[index]
    local line = string.format("%s / %s: count=%d last=%.2f avg=%.2f max=%.2f total=%.2f",
      row.kind, row.page, row.count, row.lastMs, row.averageMs, row.maxMs, row.totalMs)
    if row.heapSampleCount > 0 then
      line = line .. string.format(" | Lua heap ΔKB last=%.2f avg=%.2f max=%.2f net=%.2f",
        row.heapDeltaLastKB, row.heapDeltaAverageKB, row.heapDeltaMaxKB, row.heapDeltaTotalKB)
    end
    lines[#lines + 1] = line
  end
  lines[#lines + 1] = "Timing uses debugprofilestop; it excludes later asynchronous work."
  return table.concat(lines, "\n")
end

function Dibs.ApplyDefaultRules()
  ensureDB()
  local season = Dibs.Seasons and Dibs.Seasons.GetOrCreateDefault()
  if not season then
    return
  end

  for rankIndex = 0, 5 do
    local rules = Dibs.RankRules and Dibs.RankRules.GetRulesForSeason(season.id) or {}
    local existing = rules[tostring(rankIndex)]
    if existing == nil then
      Dibs.RankRules.SetAllocation(season.id, rankIndex, "Rank " .. tostring(rankIndex), 1)
    end
  end

  local playerState = Dibs.Ledger and Dibs.Ledger.GetPlayerState(Dibs.GetPlayerName(), season.id)
  if playerState and (tonumber(playerState.allocation) or 0) == 0 then
    Dibs.Ledger.RegisterSeasonAllocation(Dibs.GetPlayerName(), season.id, 1, "Initial season allocation")
  end
end

local FACTORY_RESET_WINDOW_SECONDS = 60
local FACTORY_RESET_SAVED_VARIABLES = {
  "RCLootCouncil_dibsDB",
  "RCLootCouncil_dibsSandboxDB",
  "RCLootCouncil_dibsLocalDB",
  "DibsDB",
}

local function clearFactoryResetSavedVariables()
  for _, name in ipairs(FACTORY_RESET_SAVED_VARIABLES) do _G[name] = nil end
end

-- Officer recovery snapshots (db.backups) outlive a factory reset so the guild can
-- be restored afterwards; ensureDB moves them back into each guild on next load.
local function collectFactoryResetBackups()
  local root = _G[Dibs.SAVED_VARIABLE_NAME or "RCLootCouncil_dibsDB"]
  if type(root) ~= "table" or type(root.guilds) ~= "table" then return nil end
  local preserved = type(root.preservedBackups) == "table" and deepcopy(root.preservedBackups) or {}
  for guildKey, db in pairs(root.guilds) do
    if type(db) == "table" and type(db.backups) == "table" and #db.backups > 0 then
      preserved[guildKey] = { backups = deepcopy(db.backups), backupRetention = db.backupRetention }
    end
  end
  return next(preserved) and preserved or nil
end

local function writeFactoryResetRoot(preserved)
  clearFactoryResetSavedVariables()
  if preserved then
    local root = newRoot()
    root.preservedBackups = deepcopy(preserved)
    _G[Dibs.SAVED_VARIABLE_NAME or "RCLootCouncil_dibsDB"] = root
  end
end

-- Hidden local-only reset: wipes this client's Dibs SavedVariables as if the
-- addon had never been installed. It never sends sync traffic and does not
-- touch other guild members or RCLootCouncil data.
function Dibs.FactoryReset(token)
  local labels = Dibs.L or {}
  local now = type(time) == "function" and time() or 0
  if string.upper(tostring(token or "")) ~= "CONFIRM" then
    Dibs.factoryResetArmedAt = now
    Dibs.Message(labels.FACTORY_RESET_WARNING
      or "WARNING: this erases ALL local Dibs data on this client (ledgers, history, Pre-Dibs, settings, window layout, sandbox) as if the addon was never installed. Only Officer backups are kept so they can be restored afterwards. Other guild members are not affected; guild sync may restore shared ledgers later.")
    Dibs.Message(string.format(labels.FACTORY_RESET_CONFIRM_HINT
      or "Type /dibs factoryreset CONFIRM within %d seconds to proceed.", FACTORY_RESET_WINDOW_SECONDS))
    return false, "CONFIRMATION_REQUIRED"
  end
  local armedAt = Dibs.factoryResetArmedAt
  Dibs.factoryResetArmedAt = nil
  if not armedAt or now - armedAt > FACTORY_RESET_WINDOW_SECONDS then
    Dibs.Message(labels.FACTORY_RESET_EXPIRED or "Factory reset not armed or expired. Type /dibs factoryreset first.")
    return false, "NOT_ARMED"
  end
  if type(InCombatLockdown) == "function" and InCombatLockdown() then
    Dibs.Message(labels.FACTORY_RESET_COMBAT or "Factory reset is unavailable in combat.")
    return false, "IN_COMBAT"
  end
  if type(ReloadUI) ~= "function" then
    Dibs.Message(labels.FACTORY_RESET_UNAVAILABLE or "Factory reset is unavailable: the UI cannot be reloaded.")
    return false, "RELOAD_UNAVAILABLE"
  end
  local preserved = collectFactoryResetBackups()
  writeFactoryResetRoot(preserved)
  Dibs.db = nil
  Dibs._persistenceSource = nil
  -- Rewrite again at logout so no late writer recreates data before the save.
  if type(CreateFrame) == "function" then
    local guard = CreateFrame("Frame")
    if guard and guard.RegisterEvent and guard.SetScript then
      guard:RegisterEvent("PLAYER_LOGOUT")
      guard:SetScript("OnEvent", function() writeFactoryResetRoot(preserved) end)
    end
  end
  Dibs.Message(labels.FACTORY_RESET_DONE or "All local Dibs data erased. Reloading the UI...")
  ReloadUI()
  return true
end

function Dibs.HandleSlashCommand(msg)
  local command = (msg or ""):match("^%s*(.-)%s*$")
  local action = command:match("^(%S+)") or ""
  local rest = command:match("^%S+%s+(.+)$") or ""
  local args = {}
  for token in string.gmatch(command, "%S+") do
    table.insert(args, token)
  end

  if string.lower(action) == "factoryreset" then
    Dibs.FactoryReset(args[2])
    return
  end

  if string.lower(action) == "build" then
    Dibs.Message("Dibs " .. tostring(Dibs.VERSION or "unknown") .. " | Build " .. tostring(Dibs.BUILD_ID or "not stamped; use scripts/deploy.ps1"))
    return
  end

  if action == "debug" then
    local module = string.lower(args[2] or "all")
    if module == "logs" then
      if Dibs.DebugLogs and Dibs.DebugLogs.Open then Dibs.DebugLogs.Open() end
      return
    end
    if module == "report" then
      Dibs.Message(Dibs.BuildDebugReport(), { chat = false })
      return
    end
    if module == "rc" or module == "projection" then
      if Dibs.RCLootCouncil and Dibs.RCLootCouncil.RefreshConfigProjection then
        local ok, changedOrReason = Dibs.RCLootCouncil.RefreshConfigProjection()
        if ok then
          Dibs.Message("RCLootCouncil DIB projection refreshed (changed=" .. tostring(changedOrReason == true) .. "). Run /dibs debug report for the detected profile.", { chat = false })
        else
          Dibs.Message("RCLootCouncil DIB projection unavailable: " .. tostring(changedOrReason), { chat = false })
        end
      end
      return
    end
    local level = tonumber(args[3])
    if level == nil or level < 0 or level > 5 then
      Dibs.Message("Usage: /dibs debug <module|all> 0-5")
      return
    end
    local applied, reason = Dibs.SetDebugLevel(module, level)
    if applied == nil then
      Dibs.Message("Only the guild master or an officer may change Dibs settings (" .. tostring(reason) .. ").")
    else
      Dibs.Message("Debug level " .. module .. " = " .. tostring(applied))
    end
    return
  end

  if string.lower(action) == "perf" then
    local mode = string.lower(args[2] or "report")
    if mode == "on" then
      if type(_G.debugprofilestop) ~= "function" then
        Dibs.Message("UI render timing is unavailable: WoW did not expose debugprofilestop().")
        return
      end
      Dibs.UIRenderStats.SetEnabled(true)
      Dibs.Message("UI render timing enabled for this session. Open or refresh the pages, then use /dibs perf report.")
    elseif mode == "off" then
      Dibs.UIRenderStats.SetEnabled(false)
      Dibs.Message("UI render timing disabled. Use /dibs perf report to view the measurements collected so far.")
    elseif mode == "reset" or mode == "clear" then
      Dibs.UIRenderStats.Reset()
      Dibs.Message("UI render timings cleared.")
    elseif mode == "window" or mode == "ui" or mode == "open" then
      local shell = Dibs.PerfUI and Dibs.PerfUI.Open and Dibs.PerfUI.Open()
      if not shell then Dibs.Message("Performance report window is unavailable.") end
    elseif mode == "report" then
      for line in Dibs.UIRenderStats.FormatReport(args[3]):gmatch("[^\n]+") do Dibs.Message(line) end
    else
      Dibs.Message("Usage: /dibs perf window|on|off|report [filter]|reset")
    end
    return
  end

  if action == "overview" then
    Dibs.Message(Dibs.OfficerUI and Dibs.OfficerUI.BuildStatusText and Dibs.OfficerUI.BuildStatusText() or "Dibs overview unavailable.")
    return
  end

  if action == "sync" then
    local mode, target = string.lower(args[2] or ""), args[3]
    if (mode ~= "probe" and mode ~= "report" and mode ~= "repair") or not target then
      Dibs.Message("Usage: /dibs sync probe|report <player> | /dibs sync repair <player|guild>")
      return
    end
    if mode == "probe" then
      local sent, reason = false, "SYNC_UNAVAILABLE"
      if Dibs.Sync and Dibs.Sync.ProbePeer then sent, reason = Dibs.Sync.ProbePeer(target) end
      Dibs.Message(sent and ("Sync probe sent to " .. tostring(target) .. ".") or ("Sync probe failed: " .. tostring(reason)))
    elseif mode == "repair" then
      local sent, reason = false, "SYNC_UNAVAILABLE"
      local guildRepair = string.lower(target) == "guild"
      if guildRepair then
        if Dibs.Sync and Dibs.Sync.RepairGuild then sent, reason = Dibs.Sync.RepairGuild() end
      elseif Dibs.Sync and Dibs.Sync.RepairPeer then sent, reason = Dibs.Sync.RepairPeer(target) end
      local strings = Dibs.L or {}
      local message = guildRepair and (strings.SYNC_GUILD_REPAIR_SENT or "Guild recovery requested; completion is not yet verified.")
        or string.format(strings.SYNC_PEER_REPAIR_SENT or "Recovery requested for %s; completion is not yet verified.", target)
      Dibs.Message(sent and message or ((strings.SYNC_PEER_ACTION_FAILED or "Peer action failed: ") .. tostring(reason)))
    else
      local probe = Dibs.Sync and Dibs.Sync.GetPeerSyncProbe and Dibs.Sync.GetPeerSyncProbe(target)
      local report = Dibs.Sync and Dibs.Sync.FormatSyncProbeReport and Dibs.Sync.FormatSyncProbeReport(probe) or "Synchronization probe unavailable."
      Dibs.Message(report)
    end
    return
  end

  if action == "readiness" or action == "ready" or action == "preflight" then
    if Dibs.Readiness and type(Dibs.Readiness.OpenReport) == "function" then
      local shell, report, reason = Dibs.Readiness.OpenReport("detailed")
      if not shell and report then
        Dibs.Message(report)
      elseif not shell then
        Dibs.Message("Readiness unavailable: " .. tostring(reason))
      end
    elseif Dibs.Readiness and type(Dibs.Readiness.Run) == "function" then
      local result, reason = Dibs.Readiness.Run()
      Dibs.Message(result and Dibs.Readiness.FormatSummary(result, true) or ("Readiness unavailable: " .. tostring(reason)))
    else
      Dibs.Message("Raid readiness is unavailable.")
    end
    return
  end

  if action == "dryrun" or action == "dry-run" then
    if Dibs.DryRun and type(Dibs.DryRun.RunFromSlash) == "function" then
      local result, reason = Dibs.DryRun.RunFromSlash(rest)
      if result then
        Dibs.Message(Dibs.DryRun.Format(result), { chat = false })
      elseif reason == "USAGE" then
        Dibs.Message("Usage: /dibs dryrun <itemID/link> <winner> <response> <finalized|test|pending> [session]", { chat = false })
      else
        Dibs.Message("Dry-run unavailable: " .. tostring(reason), { chat = false })
      end
    else
      Dibs.Message("Dibs dry-run is unavailable.", { chat = false })
    end
    return
  end

  if action == "" or action == "help" then
    local help = Dibs.L or {}
    Dibs.Message(help.SLASH_HELP_TITLE or "Dibs commands - prefix each command with /dibs:")
    Dibs.Message(help.SLASH_HELP_PLAYER or "Player: ui | balance | requests | pre <itemID> | vault <item link | [Item Name] | itemID> <LFR | Normal | Heroic | Mythic> | minimap show|hide|scale|reset")
    Dibs.Message(help.SLASH_HELP_OFFICER or "Officer: officer | options | review | reconcile | data")
    Dibs.Message(help.SLASH_HELP_GUILD or "Guild setup: season create|list|set <id> | rank list|set <index> <amount> [name] | ledger list|set <id>")
    Dibs.Message(help.SLASH_HELP_RAID or "Raid: raid [status|sync|start|stop|ledger <id>] | remind <message>")
    Dibs.Message(help.SLASH_HELP_STATUS or "Checks: status | readiness | dryrun <item> <winner> <response> <status> [session] | sync probe|report <player> | sync repair <player|guild>")
    Dibs.Message(help.SLASH_HELP_ADMIN or "Administration (GM/Officer): grant/use <player> <amount> | admin list|add|remove <Name-Realm> | mode <AUTO|STANDALONE|RCLootCouncil> | predibmode <mode>")
    Dibs.Message(help.SLASH_HELP_DATA or "Data: data | backup | profiles | import | export")
    Dibs.Message(help.SLASH_HELP_DEBUG or "Diagnostics: debug <module|all> 0-5 | debug report|rc|logs | perf window|on|off|report|reset | ejdebug | ejsub ... | announce debug on|off|scan | rcopts")
    Dibs.Message(help.SLASH_HELP_DEVELOPER or "Developer Mode only: dev on|off|status | testitem <itemID>")
    return
  end

  if action == "status" then
    Dibs.Message(Dibs.GetFrameworkStatus())
    return
  end

  if action == "announce" then
    local mode = args[2] or "scan"
    if mode == "debug" then
      local enabled = string.lower(args[3] or "off") == "on"
      local applied, reason = Dibs.PreDibs.SetAnnouncementDebug(enabled)
      if applied == nil then
        Dibs.Message("Only the guild master or an officer may change Dibs settings (" .. tostring(reason) .. ").")
      else
        Dibs.Message("Announcement debug " .. (applied and "ON" or "OFF") .. ".")
      end
    elseif mode == "scan" then
      if Dibs.PreDibs and Dibs.PreDibs.DebugRaidDibs then
        Dibs.PreDibs.DebugRaidDibs()
      else
        Dibs.Message("Announcement debug is unavailable.")
      end
    else
      Dibs.Message("Usage: /dibs announce debug on|off|scan")
    end
    return
  end

  if action == "ejdebug" then
    if Dibs.EncounterJournal and Dibs.EncounterJournal.DumpVisibleLootDebug then
      Dibs.EncounterJournal.DumpVisibleLootDebug()
    else
      Dibs.Message("Encounter Journal debug is unavailable.")
    end
    return
  end

  if action == "ejsub" then
    if Dibs.EncounterJournal and Dibs.EncounterJournal.HandleSubCategorySlash then
      Dibs.EncounterJournal.HandleSubCategorySlash(rest)
    else
      Dibs.Message("Encounter Journal sub-category controls are unavailable.")
    end
    return
  end

  if action == "dev" then
    if Dibs.DeveloperMode and Dibs.DeveloperMode.HandleDevSlash then
      Dibs.DeveloperMode.HandleDevSlash(args)
    else
      Dibs.Message("Developer mode module unavailable.")
    end
    return
  end

  if action == "testitem" then
    if Dibs.DeveloperMode and Dibs.DeveloperMode.HandleTestItemSlash then
      Dibs.DeveloperMode.HandleTestItemSlash(rest)
    else
      Dibs.Message("Developer mode module unavailable.")
    end
    return
  end

  if action == "balance" then
    local season = Dibs.Seasons and Dibs.Seasons.GetCurrent() or nil
    local balance = Dibs.Ledger and Dibs.Ledger.GetBalance(Dibs.GetPlayerName(), season and season.id) or 0
    Dibs.Message("Current balance: " .. tostring(balance))
    return
  end

  if action == "options" then
    if Dibs.RCOptions and Dibs.RCOptions.Open then Dibs.RCOptions.Open() end
    return
  end

  if action == "ui" then
    if Dibs.PlayerUI and Dibs.PlayerUI.Show then
      Dibs.PlayerUI.Show()
    end
    return
  end

  if action == "minimap" then
    local option = string.lower(args[2] or "")
    local labels = Dibs.L or {}
    if option == "scale" or option == "reset" then
      if not (Dibs.MinimapButton and Dibs.MinimapButton.SetScale and Dibs.MinimapButton.ResetLayout) then
        Dibs.Message(labels.MINIMAP_UNAVAILABLE or "Minimap icon setting is unavailable.")
        return
      end
      if option == "reset" then
        local ok, reason = Dibs.MinimapButton.ResetLayout()
        if not ok then
          Dibs.Message((labels.MINIMAP_SET_FAILED or "Unable to update the minimap icon: %s"):format(tostring(reason or "unknown error")))
          return
        end
        Dibs.Message(labels.MINIMAP_RESET_DONE or "Minimap icon position and size reset.")
        return
      end
      local percentText = tostring(args[3] or ""):gsub("%%$", "")
      local percent = tonumber(percentText)
      local ok = percent and Dibs.MinimapButton.SetScale(percent / 100)
      if not ok then
        Dibs.Message(labels.MINIMAP_SCALE_USAGE or "Usage: /dibs minimap scale <50-200>")
        return
      end
      Dibs.Message((labels.MINIMAP_SCALE_DONE or "Minimap icon size set to %d%%."):format(math.floor(percent + 0.5)))
      return
    end
    if option ~= "show" and option ~= "hide" then
      Dibs.Message(labels.MINIMAP_SLASH_USAGE or "Usage: /dibs minimap show|hide|scale <50-200>|reset")
      return
    end
    if not (Dibs.MinimapButton and Dibs.MinimapButton.SetVisible) then
      Dibs.Message(labels.MINIMAP_UNAVAILABLE or "Minimap icon setting is unavailable.")
      return
    end
    local visible = option == "show"
    local ok, reason = Dibs.MinimapButton.SetVisible(visible)
    if not ok then
      Dibs.Message((labels.MINIMAP_SET_FAILED or "Unable to update the minimap icon: %s"):format(tostring(reason or "unknown error")))
      return
    end
    Dibs.Message(visible
      and (labels.MINIMAP_SHOWN or "Minimap icon shown.")
      or (labels.MINIMAP_HIDDEN or "Minimap icon hidden."))
    return
  end

  if action == "officer" then
    if Dibs.OfficerUI and Dibs.OfficerUI.Show then
      Dibs.OfficerUI.Show()
    end
    return
  end

  if action == "data" or action == "backup" or action == "profiles" or action == "import" or action == "export" then
    local tab = action == "profiles" and "profiles" or ((action == "import" or action == "export") and "transfer" or "backups")
    if Dibs.DataUI and Dibs.DataUI.Open then Dibs.DataUI.Open(tab) else Dibs.Message("Data window is unavailable until AceGUI is loaded.") end
    return
  end

  if action == "requests" or action == "report" then
    local enabled, message = true, nil
    if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
      enabled, _, message = Dibs.OperationalPolicy.RequireModuleEnabled("requests")
    end
    if not enabled then Dibs.Message(message or "Requests is disabled by the Guild Master."); return end
    local frame = Dibs.PlayerUI and Dibs.PlayerUI.CreateWindow and Dibs.PlayerUI.CreateWindow()
    if frame and frame.SelectTab then frame.SelectTab("requests") end
    if frame then frame:Show(); frame:Raise() end
    return
  end

  if action == "review" or action == "disputes" then
    local enabled, message = true, nil
    if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
      enabled, _, message = Dibs.OperationalPolicy.RequireModuleEnabled("requests")
    end
    if not enabled then Dibs.Message(message or "Requests is disabled by the Guild Master."); return end
    if Dibs.OfficerUI and Dibs.OfficerUI.Toggle then
      local opened = Dibs.OfficerUI.Toggle(true)
      local frame = opened and _G.DibsOfficerFrame or nil
      if frame and frame.SelectTab then frame.SelectTab("disputes") end
    end
    return
  end

  if action == "reconcile" or action == "history" then
    local enabled, message = true, nil
    if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
      enabled, _, message = Dibs.OperationalPolicy.RequireModuleEnabled("historicalReconciliation")
    end
    if action == "reconcile" and not enabled then Dibs.Message(message or "Historical Reconciliation is disabled by the Guild Master."); return end
    if Dibs.OfficerUI and Dibs.OfficerUI.Toggle then
      local opened = Dibs.OfficerUI.Toggle(true)
      local frame = opened and _G.DibsOfficerFrame or nil
      if frame and frame.SelectTab then frame.SelectTab("reconciliation") end
    end
    return
  end

  if action == "grant" then
    if not Dibs.Permissions or not Dibs.Permissions.CanManageDibs() then
      Dibs.Message("You do not have permission to grant Dibs.")
      return
    end

    local playerName = args[2]
    local amount = tonumber(args[3]) or 1
    local result = Dibs.ProtectedActions.Execute("ledger.grant", nil, { playerName = playerName, amount = amount, reason = "Officer grant", source = "slash" })
    Dibs.Message(result.ok and ("Granted " .. tostring(amount) .. " Dibs to " .. tostring(playerName)) or result.diagnostic)
    return
  end

  if action == "use" then
    if not Dibs.Permissions or not Dibs.Permissions.CanManageDibs() then
      Dibs.Message("You do not have permission to consume Dibs.")
      return
    end

    local playerName = args[2]
    local amount = tonumber(args[3]) or 1
    local result = Dibs.ProtectedActions.Execute("ledger.use", nil, { playerName = playerName, amount = amount, reason = "Officer consumption", source = "slash" })
    Dibs.Message(result.ok and ("Consumed " .. tostring(amount) .. " Dibs from " .. tostring(playerName)) or result.diagnostic)
    return
  end

  if action == "pre" then
    local enabled, message = true, nil
    if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
      enabled, _, message = Dibs.OperationalPolicy.RequireModuleEnabled("preDibs")
    end
    if not enabled then Dibs.Message(message or "Pre-Dibs is disabled by the Guild Master."); return end
    local itemID = tonumber(args[2]) or 0
    local itemName = table.concat(args, " ", 3)
    local payloadName = itemName ~= "" and itemName or "Item " .. tostring(itemID)
    local request, reason
    if Dibs.PreDibs and Dibs.PreDibs.CreatePublic then
      request, reason = Dibs.PreDibs.CreatePublic(Dibs.GetPlayerName(), itemID, payloadName, Dibs.GetCurrentSeasonId(), "slash")
    else
      reason = "PREDIB_UNAVAILABLE"
    end

    if request then
      Dibs.Message("Pre-Dib created for item " .. tostring(itemID) .. " (status: " .. tostring(request.status) .. ")")
    else
      Dibs.Message(reason == "PUBLIC_PRE_DIBS_DISABLED" and "Public pre-dibs are disabled." or "A valid item ID is required.")
    end
    return
  end

  if action == "vault" then
    local strings = Dibs.L or {}
    local usage = strings.VAULT_COMMAND_USAGE
      or "Usage: /dibs vault <item link | [Item Name] | itemID> <LFR | Normal | Heroic | Mythic>"
    local function difficultyOf(text)
      local value = Dibs.PreDibs and Dibs.PreDibs.NormalizeDifficulty and Dibs.PreDibs.NormalizeDifficulty(text)
      return value ~= "UNKNOWN" and value or nil
    end
    local input = rest:match("^%s*(.-)%s*$") or ""
    local itemLink, trailing = input:match("^(|c%x+|Hitem:[^|]+|h%[.-%]|h|r)%s*(.*)$")
    if not itemLink then itemLink, trailing = input:match("^(|cn[%w_]+:|Hitem:[^|]+|h%[.-%]|h|r)%s*(.*)$") end
    if not itemLink then itemLink, trailing = input:match("^(|Hitem:[^|]+|h%[.-%]|h)%s*(.*)$") end
    local itemID, itemName, difficultyText
    local idText, idTrailing = input:match("^(%d+)$")
    if not idText then idText, idTrailing = input:match("^(%d+)%s+(.*)$") end
    if itemLink then
      itemID, itemName, difficultyText = tonumber(itemLink:match("item:(%d+)")), itemLink:match("|h%[(.-)%]|h"), trailing
    elseif idText then
      itemID, difficultyText = tonumber(idText), idTrailing
    else
      local bracketName, bracketTrailing = input:match("^%[(.-)%]%s*(.*)$")
      if bracketName then
        itemName, difficultyText = bracketName, bracketTrailing
      else
        -- Unbracketed names may contain spaces; only a recognized last word is a difficulty.
        local head, last = input:match("^(.-)%s+(%S+)$")
        if head and difficultyOf(last) then itemName, difficultyText = head, last else itemName = input end
      end
      itemName = itemName and itemName:match("^%s*(.-)%s*$") or ""
      if itemName ~= "" then
        local getInfo = (type(C_Item) == "table" and C_Item.GetItemInfo) or GetItemInfo
        local resolvedName, resolvedLink
        if type(getInfo) == "function" then
          local ok, nameValue, linkValue = pcall(getInfo, itemName)
          if ok then resolvedName, resolvedLink = nameValue, linkValue end
        end
        itemID = type(resolvedLink) == "string" and tonumber(resolvedLink:match("item:(%d+)")) or nil
        if itemID then itemName = resolvedName or itemName end
      end
    end
    local difficulty = difficultyOf(difficultyText)
    local detectedDifficulty = false
    if not difficulty and itemLink and not (difficultyText or ""):find("%S")
      and Dibs.GreatVault and Dibs.GreatVault.ResolveItemDifficulty then
      difficulty = Dibs.GreatVault.ResolveItemDifficulty(itemLink)
      detectedDifficulty = difficulty ~= nil
    end
    if not itemID then
      Dibs.Message(itemName and itemName ~= ""
        and string.format(strings.VAULT_COMMAND_ITEM_NOT_FOUND
          or "Item not found: %s. Shift-click the item link or use its item ID.", itemName)
        or (strings.VAULT_COMMAND_ITEM_REQUIRED or "An item link, [Item Name], or item ID is required."))
      Dibs.Message(usage)
      return
    end
    if not difficulty then
      Dibs.Message(strings.VAULT_COMMAND_DIFFICULTY_REQUIRED
        or "Difficulty required: LFR (Raid Finder), Normal, Heroic (Hero), or Mythic (Myth); it could not be detected from the item. Nothing was recorded.")
      Dibs.Message(usage)
      return
    end
    local record, reason
    if Dibs.PreDibs and Dibs.PreDibs.RecordVaultAcquisition then
      record, reason = Dibs.PreDibs.RecordVaultAcquisition(Dibs.GetPlayerName(), itemID, difficulty,
        (itemLink or itemName) and {
          itemLink = itemLink, itemName = itemName,
        } or nil)
    else
      reason = "ACQUISITIONS_UNAVAILABLE"
    end
    if record then
      local resultKey = "VAULT_RESULT_" .. tostring(record.outcome or "RECORDED_MANUAL")
      local resultText = strings[resultKey] or "Vault acquisition recorded."
      local label = record.itemLink or record.itemName or ("Item " .. tostring(record.itemID))
      Dibs.Message(resultText .. " " .. tostring(label) .. " (" .. tostring(record.difficulty) .. ").")
      if detectedDifficulty then
        Dibs.Message(string.format(strings.VAULT_COMMAND_DIFFICULTY_DETECTED
          or "Difficulty detected from the item (raid origin or dungeon upgrade track): %s.", tostring(record.difficulty)))
      end
    else
      Dibs.Message(reason == "INVALID_ITEM" and "A valid item ID is required." or "Unable to record Vault acquisition.")
      if reason == "INVALID_ITEM" then Dibs.Message(usage) end
    end
    return
  end

  if action == "predibmode" then
    local result = Dibs.ProtectedActions.Execute("predib.mode.set", nil, { seasonId = Dibs.GetCurrentSeasonId(), mode = args[2], source = "slash" })
    Dibs.Message(result.ok and ("Pre-Dib mode: " .. tostring(result.value.mode)) or (result.diagnostic or "Unable to change Pre-Dib mode."))
    return
  end

  if action == "mode" then
    local mode = args[2] or "AUTO"
    local result = Dibs.ProtectedActions.Execute("installation.mode.set", nil, { mode = mode, source = "slash" })
    Dibs.Message(result.ok and ("Installation mode: " .. tostring(result.value)) or (result.diagnostic or "Unable to change installation mode."))
    return
  end

  if action == "remind" then
    local ok, reason = Dibs.RaidRelay and Dibs.RaidRelay.SendReminder and Dibs.RaidRelay.SendReminder(rest) or false, "REMINDER_UNAVAILABLE"
    Dibs.Message(ok and "Dib reminder sent." or (reason or "Unable to send Dib reminder."))
    return
  end

  if action == "admin" then
    local mode, target = args[2] or "list", args[3]
    if mode == "list" then
      local result = Dibs.ProtectedActions.Execute("admin.list", nil, {})
      if not result.ok then Dibs.Message(result.diagnostic) return end
      local names = {}
      for _, admin in ipairs(result.value) do table.insert(names, tostring(admin.playerName)) end
      table.sort(names)
      Dibs.Message("Standalone Dibs administrators: " .. (#names > 0 and table.concat(names, ", ") or "none"))
      return
    end
    local actionId = mode == "add" and "admin.appoint" or (mode == "remove" and "admin.revoke" or nil)
    if not actionId or not target then Dibs.Message("Usage: /dibs admin list|add|remove <Name-Realm>") return end
    local result = Dibs.ProtectedActions.Execute(actionId, nil, { target = target, reason = "Slash command" })
    Dibs.Message(result.ok and ("Standalone administrator updated: " .. target) or result.diagnostic)
    return
  end

  if action == "season" then
    local mode = args[2] or "show"
    if mode == "create" then
      local name = table.concat(args, " ", 3)
       local result = Dibs.ProtectedActions.Execute("season.create", nil, { name = name ~= "" and name or nil })
       local season = result.value
      if season then
        Dibs.Message("Created season: " .. tostring(season.name) .. " (" .. tostring(season.id) .. ")")
      else
        Dibs.Message("Failed to create season.")
      end
      return
    end

    if mode == "set" then
      local seasonId = args[3]
       local result = Dibs.ProtectedActions.Execute("season.set", nil, { seasonId = seasonId })
       if result.ok then
        Dibs.Message("Current season set to: " .. tostring(seasonId))
      else
        Dibs.Message("Season not found: " .. tostring(seasonId))
      end
      return
    end

    if mode == "list" then
      local list = Dibs.Seasons and Dibs.Seasons.List() or {}
      local currentSeasonId = Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId() or nil
      local text = "Seasons: "
      for _, season in ipairs(list) do
        local marker = season.id == currentSeasonId and " [ACTIVE]" or ""
        text = text .. tostring(season.name) .. " (" .. tostring(season.id) .. ")" .. marker .. ", "
      end
      Dibs.Message(text)
      return
    end

    local season = Dibs.Seasons and Dibs.Seasons.GetCurrent()
    Dibs.Message("Current season: " .. tostring(season and season.name or "None") .. " (" .. tostring(season and season.id or "none") .. ")")
    return
  end

  if action == "rcopts" then
    if Dibs.RCOptions and Dibs.RCOptions.EnsureRegistered then
      local ok = Dibs.RCOptions.EnsureRegistered(10)
      Dibs.Message(ok and "RC options registration confirmed." or "RC options registration retry started.")
    else
      Dibs.Message("RC options integration module is unavailable.")
    end
    return
  end

  if action == "rank" then
    local mode = args[2] or "list"
    if mode == "set" then
      local rankIndex = tonumber(args[3]) or 0
      local allocation = tonumber(args[4]) or 1
      local rankName = table.concat(args, " ", 5)
       if Dibs.ProtectedActions then
         local result = Dibs.ProtectedActions.Execute("rank.set", nil, { seasonId = Dibs.GetCurrentSeasonId(), rankIndex = rankIndex, rankName = rankName ~= "" and rankName or "Rank " .. tostring(rankIndex), allocation = allocation })
         local rule = result.value
         if not result.ok then Dibs.Message(result.diagnostic) return end
        Dibs.Message("Rank " .. tostring(rankIndex) .. " set to " .. tostring(rule.allocation) .. " Dibs")
      end
      return
    end

    if mode == "list" then
      local season = Dibs.Seasons and Dibs.Seasons.GetCurrent() or nil
      local rules = Dibs.RankRules and Dibs.RankRules.GetRulesForSeason(season and season.id or Dibs.GetCurrentSeasonId()) or {}
      local text = "Rank rules: "
      local items = {}
      for _, rule in pairs(rules) do
        table.insert(items, "R" .. tostring(rule.rankIndex) .. "=" .. tostring(rule.allocation))
      end
      table.sort(items)
      text = text .. table.concat(items, ", ")
      Dibs.Message(text)
      return
    end
  end

  if action == "ledger" then
    local mode = args[2] or "list"
    if mode == "set" then
      local targetId = args[3]
      if not targetId or targetId == "" then
        Dibs.Message("Usage: /dibs ledger set <ledgerId|name>")
        return
      end
      local ok, reason = Dibs.MultiLedger and Dibs.MultiLedger.SetGuildActiveLedger and Dibs.MultiLedger.SetGuildActiveLedger(targetId)
      if ok then
        local current = Dibs.MultiLedger.GetActiveLedgerId()
        Dibs.Message("Guild active ledger set to: " .. tostring(current))
      else
        Dibs.Message("Failed to set the guild active ledger (GM/Officer only): " .. tostring(reason or "unknown error"))
      end
      return
    end

    if mode == "view" then
      local targetId = args[3]
      if not targetId or targetId == "" then
        Dibs.Message("Usage: /dibs ledger view <ledgerId|name>")
        return
      end
      local ok, reason = Dibs.MultiLedger and Dibs.MultiLedger.SetViewLedger and Dibs.MultiLedger.SetViewLedger(targetId)
      if ok then
        Dibs.Message("Viewing ledger (read-only): " .. tostring(reason))
        if _G.DibsPlayerFrame and _G.DibsPlayerFrame.Refresh then pcall(_G.DibsPlayerFrame.Refresh, _G.DibsPlayerFrame) end
      else
        Dibs.Message("Failed to view ledger: " .. tostring(reason or "unknown error"))
      end
      return
    end

    if mode == "list" or mode == "" then
      local ledgers = Dibs.MultiLedger and Dibs.MultiLedger.GetLedgers and Dibs.MultiLedger.GetLedgers() or {}
      local activeId = Dibs.MultiLedger and Dibs.MultiLedger.GetActiveLedgerId and Dibs.MultiLedger.GetActiveLedgerId() or "guild-primary"
      local text = "Ledgers: "
      for _, l in ipairs(ledgers) do
        local marker = l.id == activeId and " [ACTIVE]" or ""
        text = text .. tostring(l.name) .. " (" .. tostring(l.id) .. ", " .. tostring(l.status) .. ")" .. marker .. ", "
      end
      Dibs.Message(text)
      return
    end

    local status = Dibs.MultiLedger and Dibs.MultiLedger.GetGuildLedgerStatus and Dibs.MultiLedger.GetGuildLedgerStatus() or {}
    Dibs.Message("Current active ledger: " .. tostring(status.activeLedgerId or "guild-primary") .. " (" .. tostring(status.state or "NOT_IMPOSED") .. ")")
    return
  end

  if action == "raid" then
    local mode = args[2] or "status"
    if mode == "ledger" or mode == "set" then
      local target = args[3]
      if not target or target == "" then
        Dibs.Message("Usage: /dibs raid ledger <ledgerId|name>")
        return
      end
      local ok, reason = Dibs.MultiLedger and Dibs.MultiLedger.BroadcastRaidLedger and Dibs.MultiLedger.BroadcastRaidLedger(nil, target)
      if ok then
        local current = Dibs.MultiLedger.GetActiveLedgerId()
        Dibs.Message("Guild active ledger set to: " .. tostring(current))
      else
        Dibs.Message("Failed to set the guild active ledger (GM/Officer only): " .. tostring(reason or "unknown error"))
      end
      return
    end

    if mode == "sync" then
      local activeId = Dibs.MultiLedger and Dibs.MultiLedger.GetActiveLedgerId and Dibs.MultiLedger.GetActiveLedgerId()
      local ok, reason = Dibs.MultiLedger and Dibs.MultiLedger.BroadcastRaidLedger and Dibs.MultiLedger.BroadcastRaidLedger(nil, activeId)
      if ok then
        Dibs.Message("Raid active ledger broadcast: " .. tostring(activeId))
      else
        Dibs.Message("Failed to broadcast raid ledger: " .. tostring(reason or "unknown error"))
      end
      return
    end

    if mode == "start" then
      local points = tonumber(args[3]) or 1
      local name = args[4]
      local result = Dibs.IndependentRaid and Dibs.IndependentRaid.StartSession and Dibs.IndependentRaid.StartSession(name, points)
      if result and result.ok then
        Dibs.Message("Independent Raid session started: " .. tostring(result.sessionId) .. " (" .. tostring(points) .. " points)")
      else
        Dibs.Message("Failed to start Independent Raid: " .. tostring(result and result.reasonCode or "unknown error"))
      end
      return
    end

    if mode == "stop" or mode == "conclude" then
      local result = Dibs.IndependentRaid and Dibs.IndependentRaid.ConcludeSession and Dibs.IndependentRaid.ConcludeSession()
      if result and result.ok then
        Dibs.Message("Independent Raid session concluded.")
      else
        Dibs.Message("Failed to conclude Independent Raid: " .. tostring(result and result.reasonCode or "unknown error"))
      end
      return
    end

    local isIndependent = Dibs.IndependentRaid and Dibs.IndependentRaid.IsSessionActive and Dibs.IndependentRaid.IsSessionActive()
    local currentLedger = Dibs.MultiLedger and Dibs.MultiLedger.GetActiveLedgerId and Dibs.MultiLedger.GetActiveLedgerId() or "guild-primary"
    Dibs.Message(string.format("Raid status: %s | Active Guild Ledger: %s",
      isIndependent and "Independent Session ACTIVE" or "Guild Ledger Mode", tostring(currentLedger)))
    return
  end

  Dibs.Message("Unknown Dibs command. Use /dibs help.")
end

function Dibs.SetupSlashCommands()
  -- SlashCmdList is normally present while the TOC is loading, but a
  -- load-on-demand/early-login path can expose it a little later.  Creating
  -- the table and repeating this idempotently at Initialize makes the command
  -- available in both paths.
  _G.SlashCmdList = _G.SlashCmdList or {}
  _G.SlashCmdList["DIBS"] = function(msg)
    return Dibs.HandleSlashCommand(msg)
  end
  _G.SLASH_DIBS1 = "/dibs"
  _G.SLASH_DIBS2 = "/dib"
  _G.SLASH_DIBS3 = "/dids"

  -- Retail resolves chat input through a cached uppercase hash.  Importing
  -- the registries is the supported path, but keep the direct entries in sync
  -- as a fallback for clients that expose the hash before ChatFrameUtil does.
  local slashHash = _G.hash_SlashCmdList
  if type(slashHash) == "table" then
    pcall(function()
      slashHash["/DIBS"] = "DIBS"
      slashHash["/DIB"] = "DIBS"
      slashHash["/DIDS"] = "DIBS"
    end)
  end

  -- Retail's chat frame keeps a second hash registry for slash commands.  It
  -- is normally populated during Blizzard startup, but this addon can load
  -- after that point (or after a load-on-demand reload).  Re-importing is
  -- idempotent and makes all three aliases immediately executable.
  local chatUtil = _G.ChatFrameUtil
  if type(chatUtil) == "table" and type(chatUtil.ImportAllListsToHash) == "function" then
    pcall(chatUtil.ImportAllListsToHash)
  elseif type(_G.ChatFrame_ImportAllListsToHash) == "function" then
    pcall(_G.ChatFrame_ImportAllListsToHash)
  end
end

-- Keep /dibs available even when an optional integration initializes later.
Dibs.SetupSlashCommands()

function Dibs.RegisterOptionsPanel()
  local rcLoaded = false
  if type(C_AddOns) == "table" and type(C_AddOns.IsAddOnLoaded) == "function" then
    local first, second = C_AddOns.IsAddOnLoaded("RCLootCouncil")
    rcLoaded = (second == true or first == true)
  end
  if not rcLoaded then
    rcLoaded = type(_G.RCLootCouncil) == "table"
  end

  -- When RCLootCouncil is present, Dibs registers under its options tree via integrations/RCLootCouncilOptions.lua.
  if rcLoaded then
    return nil
  end

  if _G.DibsOptionsPanel then
    return _G.DibsOptionsPanel
  end

  local panel = CreateFrame("Frame", "DibsOptionsPanel", UIParent)
  panel.name = "Dibs"

  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16)
  title:SetText("Dibs")

  local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
  subtitle:SetWidth(520)
  subtitle:SetJustifyH("LEFT")
  subtitle:SetText("Use this panel to open Dibs windows quickly. Commands: /dibs ui, /dibs officer.")

  local openPlayerButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  openPlayerButton:SetSize(140, 24)
  openPlayerButton:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -16)
  openPlayerButton:SetText("Open Player UI")
  openPlayerButton:SetScript("OnClick", function()
    if Dibs.PlayerUI and Dibs.PlayerUI.Toggle then
      Dibs.PlayerUI.Toggle(true)
    end
  end)

  local openOfficerButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  openOfficerButton:SetSize(140, 24)
  openOfficerButton:SetPoint("LEFT", openPlayerButton, "RIGHT", 12, 0)
  openOfficerButton:SetText("Open Officer UI")
  openOfficerButton:SetScript("OnClick", function()
    if Dibs.OfficerUI and Dibs.OfficerUI.Toggle then
      Dibs.OfficerUI.Toggle(true)
    end
  end)

  if _G.Settings and type(_G.Settings.RegisterCanvasLayoutCategory) == "function"
    and type(_G.Settings.RegisterAddOnCategory) == "function" then
    local category = _G.Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    _G.Settings.RegisterAddOnCategory(category)
  end

  _G.DibsOptionsPanel = panel
  return panel
end

local function registerOptionalCapabilities()
  local capabilities = rawget(Dibs, "Capabilities")
  if not capabilities or not capabilities.Register then return end
  capabilities.Register("player_ui", { dependency = "Dibs UI", initialize = function()
    return Dibs.PlayerUI and Dibs.PlayerUI.CreateWindow and Dibs.PlayerUI.CreateWindow() or false
  end })
  capabilities.Register("officer_ui", { dependency = "Dibs UI", initialize = function()
    return Dibs.OfficerUI and Dibs.OfficerUI.CreateWindow and Dibs.OfficerUI.CreateWindow(nil, true) or false
  end })
  capabilities.Register("rclootcouncil", { dependency = "RCLootCouncil", retryEvents = { "RCLootCouncil_LOADED", "PLAYER_ENTERING_WORLD" }, initialize = function()
    local ok = Dibs.RCLootCouncil and Dibs.RCLootCouncil.Initialize and Dibs.RCLootCouncil.Initialize()
    if ok then return true end
    local status = Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetLocalStatus and Dibs.RCLootCouncil.GetLocalStatus() or {}
    return false, status.reasonCode or "RCLC_UNAVAILABLE"
  end })
  capabilities.Register("encounter_journal", { dependency = "Blizzard_EncounterJournal", retryEvents = { "Blizzard_EncounterJournal_LOADED" }, initialize = function()
    local ok = false
    local reason = "ENCOUNTER_JOURNAL_UNAVAILABLE"
    if Dibs.EncounterJournal and Dibs.EncounterJournal.AddActionIfAvailable then
      ok, reason = Dibs.EncounterJournal.AddActionIfAvailable(0)
    end
    return ok == true, reason or "ENCOUNTER_JOURNAL_UNAVAILABLE"
  end })
  capabilities.Register("options_panel", { dependency = "Retail Settings", initialize = function()
    Dibs.RegisterOptionsPanel(); return true
  end })
  capabilities.Register("rclootcouncil_options", { dependency = "RCLootCouncil options", retryEvents = { "RCLootCouncil_LOADED", "PLAYER_REGEN_ENABLED" }, initialize = function()
    local ok = Dibs.RCOptions and Dibs.RCOptions.EnsureRegistered and Dibs.RCOptions.EnsureRegistered(1)
    return ok == true, "RC_OPTIONS_UNAVAILABLE"
  end })
end

local function initializeOptionalCapabilities()
  local capabilities = rawget(Dibs, "Capabilities")
  if not capabilities or not capabilities.Initialize then return end
  for _, id in ipairs({ "player_ui", "officer_ui", "rclootcouncil", "encounter_journal", "options_panel", "rclootcouncil_options" }) do
    capabilities.Initialize(id, "STARTUP")
  end
end

function Dibs.Initialize()
  if Dibs.initialized then
    return true
  end

  ensureDB()

  -- Rebuild canonical correction projections before startup services can expose
  -- or act on them. The Disputes recovery routine first verifies the complete
  -- canonical history and only rebuilds the explicitly recoverable projection
  -- and index classifications; conflicting history is left untouched.
  local recoveryDB = Dibs.GetDB()
  local recoveryLedgerIds = { "guild-primary" }
  for ledgerId, ledger in pairs(recoveryDB.ledgers or {}) do
    if ledgerId ~= "guild-primary" and type(ledgerId) == "string" and type(ledger) == "table"
      and (ledger.status == "APPROVED" or ledger.status == "ARCHIVED") then
      recoveryLedgerIds[#recoveryLedgerIds + 1] = ledgerId
    end
  end
  table.sort(recoveryLedgerIds)
  Dibs.canonicalOperationRecoveryStatuses = {}
  for _, ledgerId in ipairs(recoveryLedgerIds) do
    local recovery
    if Dibs.Disputes and type(Dibs.Disputes.ReconstructOperationStates) == "function" then
      local recoveryOk, result = pcall(Dibs.Disputes.ReconstructOperationStates, ledgerId)
      recovery = recoveryOk and type(result) == "table" and result or {
        rebuilt = false, reasonCode = "CANONICAL_RECOVERY_FAILED",
      }
      if not recoveryOk and Dibs.Debug then Dibs.Debug("canonical dispute recovery failed", tostring(result)) end
    else
      recovery = { rebuilt = false, reasonCode = "CANONICAL_RECOVERY_UNAVAILABLE" }
    end
    recovery.ledgerId, recovery.guildKey = ledgerId, Dibs.GetGuildKey()
    Dibs.canonicalOperationRecoveryStatuses[ledgerId] = recovery
  end
  -- Preserve the primary diagnostic API; secondary ledgers have their own scope.
  Dibs.canonicalOperationRecoveryStatus = Dibs.canonicalOperationRecoveryStatuses["guild-primary"]

  if Dibs.Seasons and Dibs.Seasons.GetOrCreateDefault then
    Dibs.Seasons.GetOrCreateDefault()
  end

  if Dibs.RankRules then
    Dibs.ApplyDefaultRules()
  end

  if Dibs.Sync and Dibs.Sync.RegisterTransport then
    Dibs.Sync.RegisterTransport()
  end
  if Dibs.Sync and Dibs.Sync.OnLifecycle then Dibs.Sync.OnLifecycle("STARTUP") end

  if Dibs.MultiLedger and Dibs.MultiLedger.RegisterTransport then
    Dibs.MultiLedger.RegisterTransport()
  end

  Dibs.SetupSlashCommands()
  registerOptionalCapabilities()
  initializeOptionalCapabilities()
  Dibs.initialized = true
  Dibs.Message("Dibs initialized")
  return true
end

local eventFrame = CreateFrame("Frame")
local function onRuntimeEvent(event, ...)
  if event == "PLAYER_LOGIN" then
    Dibs.Initialize()
    if Dibs.RCLootCouncil and Dibs.RCLootCouncil.Initialize then Dibs.RCLootCouncil.Initialize() end
    -- Core initialization must never depend on the optional adapter.  A late
    -- RCLootCouncil load is rechecked after Dibs is ready, while Standalone
    -- mode still receives the normal database, UI, and slash-command setup.
    if Dibs.Capabilities and Dibs.Capabilities.Retry then Dibs.Capabilities.Retry("rclootcouncil", "PLAYER_LOGIN") end
    if Dibs.Readiness and Dibs.Readiness.Invalidate then Dibs.Readiness.Invalidate("PLAYER_LOGIN") end
    return
  end
  if event == "ADDON_LOADED" then
    local loadedAddon = ...
    -- RCLootCouncil can be enabled load-on-demand after Dibs. Re-run only the
    -- optional adapter when its addon becomes available; Standalone mode is
    -- unaffected.
    if loadedAddon == "RCLootCouncil" then
      if Dibs.RCLootCouncil and Dibs.RCLootCouncil.Initialize then Dibs.RCLootCouncil.Initialize() end
      if Dibs.Capabilities and Dibs.Capabilities.Retry then
        Dibs.Capabilities.Retry("rclootcouncil", "RCLootCouncil_LOADED")
        Dibs.Capabilities.Retry("rclootcouncil_options", "RCLootCouncil_LOADED")
      end
      if Dibs.Readiness and Dibs.Readiness.Invalidate then Dibs.Readiness.Invalidate("RCLootCouncil lifecycle") end
    end
    if loadedAddon == "Blizzard_EncounterJournal" then
      if Dibs.EncounterJournal and Dibs.EncounterJournal.InvalidateLootCatalog then
        Dibs.EncounterJournal.InvalidateLootCatalog()
      end
      if Dibs.Capabilities and Dibs.Capabilities.Retry then
        Dibs.Capabilities.Retry("encounter_journal", "Blizzard_EncounterJournal_LOADED")
      end
    end
    return
  end
  if event == "PLAYER_ENTERING_WORLD"
    and Dibs.Capabilities
    and Dibs.Capabilities.Retry
  then
    if Dibs.RCLootCouncil and Dibs.RCLootCouncil.Initialize then Dibs.RCLootCouncil.Initialize() end
    -- A reload can restore RCLootCouncil's AceDB after ADDON_LOADED. Retry at
    -- the first world entry so its profile and ML module are ready before the
    -- Master Looter options are opened.
    Dibs.Capabilities.Retry("rclootcouncil", "PLAYER_ENTERING_WORLD")
    if Dibs.Readiness and Dibs.Readiness.Invalidate then Dibs.Readiness.Invalidate("PLAYER_ENTERING_WORLD") end
  end
  if event == "CHAT_MSG_ADDON" and Dibs.Sync and Dibs.Sync.OnAddonMessage then return Dibs.Sync.OnAddonMessage(...) end
  if event == "CHAT_MSG_SYSTEM" and Dibs.Ace3 and Dibs.Ace3.OnWhisperSystemMessage then
    return Dibs.Ace3.OnWhisperSystemMessage(...)
  end
  if event == "GROUP_ROSTER_UPDATE" and Dibs.Sync and Dibs.Sync.OnRosterChanged then Dibs.Sync.OnRosterChanged() end
  if event == "GUILD_ROSTER_UPDATE" then
    if Dibs.Identity and Dibs.Identity.OnRosterChanged then Dibs.Identity.OnRosterChanged() end
    if Dibs.Sync and Dibs.Sync.OnRosterChanged then Dibs.Sync.OnRosterChanged() end
  end
  if Dibs.Readiness and Dibs.Readiness.Invalidate
    and (event == "GROUP_ROSTER_UPDATE" or event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_REGEN_ENABLED")
  then
    Dibs.Readiness.Invalidate(event)
  end
  if event == "PLAYER_REGEN_ENABLED" and Dibs.RCLootCouncil and Dibs.RCLootCouncil.OnCombatEnded then
    Dibs.RCLootCouncil.OnCombatEnded()
  end
  if Dibs.RaidPrompts and Dibs.RaidPrompts.OnEvent then Dibs.RaidPrompts.OnEvent(event) end
end

function Dibs.SetupRuntimeEvents()
  if Dibs.runtimeEventsRegistered then return true end
  local events = { "PLAYER_LOGIN", "ADDON_LOADED", "GROUP_ROSTER_UPDATE", "GUILD_ROSTER_UPDATE", "CHAT_MSG_SYSTEM", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED" }
  local usingFallback = false
  local function registerEvent(event)
    local ok, registered = false, false
    if Dibs.Ace3 and type(Dibs.Ace3.RegisterEvent) == "function" then
      ok, registered = pcall(Dibs.Ace3.RegisterEvent, event, onRuntimeEvent)
    end
    if not ok or registered ~= true then
      eventFrame:RegisterEvent(event)
      usingFallback = true
    end
  end
  for _, event in ipairs(events) do registerEvent(event) end
  if not (Dibs.Sync and Dibs.Sync.RegisterTransport and Dibs.Sync.RegisterTransport()) then
    registerEvent("CHAT_MSG_ADDON")
  end
  if usingFallback then
    eventFrame:SetScript("OnEvent", function(_, event, ...) return onRuntimeEvent(event, ...) end)
  end
  Dibs.runtimeEventsRegistered = true
  return true
end

ensureDB()
