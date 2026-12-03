--[[
Module: Dibs.ImportExport
Layer: Persistence boundary
Purpose: Encode, validate, preview, and apply portable Dibs packages.
Responsibilities: Versioned envelopes, checksums, bounded decoding, and audit records.
Non-responsibilities: It never silently applies imported data.
Dependencies: Dibs.GetDB, serializer/JSON test adapter, Permissions.
Blizzard events: None directly.  Internal events/messages: None emitted.
SavedVariables: Reads/writes guild DB and auditLog through explicit Apply calls.
RCLootCouncil: Imports may contain RC evidence but remain preview-first.
Combat safety: Data-only; officer UI must not apply while protected UI is locked.
Invariants: DIBS-RULE-008 and bounded package limits.
Related docs: docs/developer/saved-variables.md, docs/officer/auditing.md.
]]

---@diagnostic disable: return-type-mismatch, redundant-return-value, assign-type-mismatch, undefined-field

local Dibs = _G.Dibs
Dibs.ImportExport = Dibs.ImportExport or {}

-- Portable, deterministic data format.  It intentionally resembles Lua tables
-- but is parsed by the small reader below; imported text is never passed to
-- loadstring/load or executed in any way.
local M = Dibs.ImportExport
M.PACKAGE_PREFIX = "DIBS-PKG-1|"
M.PACKAGE_VERSION = 1
M.SCHEMA_VERSION = 1
M.MAX_PACKAGE_SIZE = 250000
M.MAX_BACKUP_SIZE = 32 * 1024 * 1024
M.MAX_DEPTH = 24
M.MAX_NODES = 50000
M.MAX_BACKUP_NODES = 500000
M.MAX_PENDING_PREVIEWS = 16
M.PREVIEW_TTL_SECONDS = 30 * 60

-- Only disposable preview records are eligible for expiry or capacity eviction.
-- Historical snapshots, audit records and accounting state are never pruned here.
function M.PrunePendingPreviews(db, key, now)
  if key ~= "pendingImports" and key ~= "pendingRestores" then return nil end
  local pending = db[key]
  if type(pending) ~= "table" then db[key] = {}; return db[key] end
  now = now or time()
  local ordered = {}
  for id, record in pairs(pending) do
    local preview = type(record) == "table" and record.preview
    local createdAt = type(preview) == "table" and preview.createdAt
    if type(id) ~= "string" or type(createdAt) ~= "number" or createdAt ~= createdAt
      or createdAt < 0 or createdAt > now or now - createdAt >= M.PREVIEW_TTL_SECONDS then
      pending[id] = nil
    else
      ordered[#ordered + 1] = { id = id, createdAt = createdAt }
    end
  end
  table.sort(ordered, function(a, b)
    if a.createdAt ~= b.createdAt then return a.createdAt < b.createdAt end
    return a.id < b.id
  end)
  for index = 1, #ordered - M.MAX_PENDING_PREVIEWS do pending[ordered[index].id] = nil end
  return pending
end

local function trim(v) return tostring(v or ""):match("^%s*(.-)%s*$") end

local function clone(v)
  if Dibs.DeepCopy then return Dibs.DeepCopy(v) end
  if type(v) ~= "table" then return v end
  local out = {}; for k, x in pairs(v) do out[k] = clone(x) end; return out
end

local function keySort(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta < tb end
  return tostring(a) < tostring(b)
end

local function encodeValue(value, depth, seen)
  depth = depth or 0
  if depth > M.MAX_DEPTH then return nil, "MAX_DEPTH" end
  local kind = type(value)
  if kind == "nil" then return "nil" end
  if kind == "boolean" then return value and "true" or "false" end
  if kind == "number" then
    if value ~= value or value == math.huge or value == -math.huge then return nil, "INVALID_NUMBER" end
    return tostring(value)
  end
  if kind == "string" then return string.format("%q", value) end
  if kind ~= "table" then return nil, "UNSAFE_VALUE_" .. string.upper(kind) end
  seen = seen or {}
  if seen[value] then return nil, "CYCLIC_DATA" end
  seen[value] = true
  local keys = {}
  for k in pairs(value) do
    local kt = type(k)
    if kt ~= "string" and kt ~= "number" then seen[value] = nil; return nil, "INVALID_KEY" end
    table.insert(keys, k)
  end
  table.sort(keys, keySort)
  local parts = {}
  for _, k in ipairs(keys) do
    local ek, er = encodeValue(k, depth + 1, seen)
    if not ek then seen[value] = nil; return nil, er end
    local ev, er2 = encodeValue(value[k], depth + 1, seen)
    if not ev then seen[value] = nil; return nil, er2 end
    table.insert(parts, "[" .. ek .. "]=" .. ev)
  end
  seen[value] = nil
  return "{" .. table.concat(parts, ",") .. "}"
end

local function checksum(text)
  local hash = 2166136261
  for i = 1, #text do
    hash = (hash + string.byte(text, i) * 16777619) % 4294967296
    hash = (hash * 16777619) % 4294967296
  end
  local digits = "0123456789abcdef"; local out = {}
  for shift = 7, 0, -1 do
    local divisor = 16 ^ shift
    local digit = math.floor(hash / divisor) % 16
    out[#out + 1] = digits:sub(digit + 1, digit + 1)
  end
  return table.concat(out)
end
M.Checksum = checksum

---@param text string
---@return table|nil value
---@return string|nil reasonCode
local function parser(text, maxNodes)
  local position, nodes = 1, 0
  local function skip()
    while position <= #text and text:sub(position, position):match("%s") do position = position + 1 end
  end
  local parse
  local function parseString()
    position = position + 1
    local out = {}
    while position <= #text do
      local c = text:sub(position, position); position = position + 1
      if c == '"' then return table.concat(out) end
      if c == "\\" then
        if position > #text then return nil, "UNTERMINATED_STRING" end
        local e = text:sub(position, position); position = position + 1
        local map = { n = "\n", r = "\r", t = "\t", b = "\b", f = "\f", ["\\"] = "\\", ['"'] = '"' }
        if map[e] then table.insert(out, map[e])
        elseif e:match("%d") then
          local digits = e .. text:sub(position, position + 2)
          if not digits:match("^%d%d%d$") then return nil, "INVALID_ESCAPE" end
          position = position + 2; table.insert(out, string.char(tonumber(digits)))
        else return nil, "INVALID_ESCAPE" end
      else table.insert(out, c) end
    end
    return nil, "UNTERMINATED_STRING"
  end
  local function parseNumber()
    local start = position
    while position <= #text and text:sub(position, position):match("[%d%+%-%e%E%.]") do position = position + 1 end
    local raw = text:sub(start, position - 1); local n = tonumber(raw)
    if not n or n ~= n or n == math.huge or n == -math.huge then return nil, "INVALID_NUMBER" end
    return n
  end
  parse = function(depth)
    if depth > M.MAX_DEPTH then return nil, "MAX_DEPTH" end
    nodes = nodes + 1; if nodes > (maxNodes or M.MAX_NODES) then return nil, "MAX_NODES" end
    skip(); local c = text:sub(position, position)
    if c == '"' then return parseString() end
    if c == "{" then
      position = position + 1; local out = {}; skip()
      while position <= #text and text:sub(position, position) ~= "}" do
        skip(); if text:sub(position, position) ~= "[" then return nil, "EXPECTED_KEY" end
        position = position + 1; local k, ke = parse(depth + 1); if k == nil and ke then return nil, ke end
        skip(); if text:sub(position, position) ~= "]" then return nil, "EXPECTED_KEY_END" end
        position = position + 1; skip(); if text:sub(position, position) ~= "=" then return nil, "EXPECTED_ASSIGN" end
        position = position + 1; local v, ve = parse(depth + 1); if v == nil and ve then return nil, ve end
        if type(k) ~= "string" and type(k) ~= "number" then return nil, "INVALID_KEY" end
        out[k] = v; skip(); local sep = text:sub(position, position)
        if sep == "," then position = position + 1; skip() elseif sep ~= "}" then return nil, "EXPECTED_SEPARATOR" end
      end
      if text:sub(position, position) ~= "}" then return nil, "UNTERMINATED_TABLE" end
      position = position + 1; return out
    end
    if text:sub(position, position + 3) == "true" then position = position + 4; return true end
    if text:sub(position, position + 4) == "false" then position = position + 5; return false end
    if text:sub(position, position + 2) == "nil" then position = position + 3; return nil end
    if c:match("[%d%+%-%.]") then return parseNumber() end
    return nil, "UNEXPECTED_TOKEN"
  end
  local value, err = parse(0); skip()
  if err then return nil, err end
  if position <= #text then return nil, "TRAILING_DATA" end
  return value
end

local function containsUnsafe(value, depth)
  depth = (depth or 0) + 1
  if depth > M.MAX_DEPTH then return true, "MAX_DEPTH" end
  local kind = type(value)
  if kind == "function" or kind == "userdata" or kind == "thread" then return true, "UNSAFE_VALUE" end
  if kind == "string" then
    if value:find("/run", 1, true) or value:find("loadstring", 1, true) or value:find("RunScript", 1, true) then
      return true, "UNSAFE_CONTENT"
    end
  elseif kind == "table" then
    for k, v in pairs(value) do
      local bad, reason = containsUnsafe(k, depth); if bad then return true, reason end
      bad, reason = containsUnsafe(v, depth); if bad then return true, reason end
    end
  end
  return false
end

local PRESENTATION_KEYS = { "uiScale", "windowWidth", "windowHeight", "defaultTab", "pageSize", "showTooltips", "theme" }
local POLICY_KEYS = { "defaultAllocation", "officerMaxRankIndex", "officerRankIndices", "installationMode", "allowPublicPreDibs", "dibAllowedTypes", "preDibAnnouncementChannel", "preDibOfficerAnnouncementChannel", "raidReminderMessage" }
local function pick(source, keys)
  local out = {}; for _, key in ipairs(keys) do if source[key] ~= nil then out[key] = clone(source[key]) end end; return out
end
local function context()
  local realm = type(GetRealmName) == "function" and GetRealmName() or "unknown-realm"
  local character = Dibs.GetPlayerName and Dibs.GetPlayerName() or "UnknownPlayer"
  return tostring(realm), tostring(character)
end
local function characterKey()
  local realm, character = context(); return (character .. "-" .. realm):gsub("%s+", "")
end
local function roleAllowed(scope, actor)
  if scope == "local" then return true end
  return Dibs.Permissions and Dibs.Permissions.Can and Dibs.Permissions.Can("settings.modify", actor) == true
end

function M.GetPayload(scope)
  scope = scope or "local"; local db = Dibs.GetDB(); local realm, character = context()
  if scope == "local" then return { presentation = pick(db.settings or {}, PRESENTATION_KEYS), profile = clone(db.profiles and db.profiles["local"] and db.profiles["local"][characterKey()] or {}) }, realm, character end
  if scope == "guild" then return { settings = pick(db.settings or {}, POLICY_KEYS), rankRules = clone(db.rankRules or {}), seasons = clone(db.seasons or {}), profiles = clone(db.profiles and db.profiles.guild or {}) }, realm, character end
  if scope == "full" then
    local payload = {}
    for key, value in pairs(db) do
      if key ~= "backups" and key ~= "pendingImports" and key ~= "pendingRestores" and key ~= "auditLog" then
        payload[key] = clone(value)
      end
    end
    return payload, realm, character
  end
  return nil, nil, nil, "INVALID_SCOPE"
end

function M.FormatSize(value)
  local size = tonumber(value) or 0
  if size >= 1024 * 1024 then return string.format("%.2f MB", size / (1024 * 1024)) end
  if size >= 1024 then return string.format("%.1f KB", size / 1024) end
  return tostring(math.floor(size)) .. " B"
end

function M.GetSizeDiagnostics()
  local db = Dibs.GetDB()
  local diagnostics = {
    databaseBytes = 0,
    fullPayloadBytes = 0,
    fullPackageBytes = 0,
    backupLimitBytes = M.MAX_BACKUP_SIZE,
    portableLimitBytes = M.MAX_PACKAGE_SIZE,
    largestSections = {},
  }
  local databaseText, databaseReason = encodeValue(db)
  if databaseText then diagnostics.databaseBytes = #databaseText else diagnostics.databaseReason = databaseReason end
  local payload, realm, character, payloadReason = M.GetPayload("full")
  if not payload then diagnostics.payloadReason = payloadReason; return diagnostics end
  local payloadText, payloadEncodeReason = encodeValue(payload)
  if payloadText then diagnostics.fullPayloadBytes = #payloadText else diagnostics.payloadReason = payloadEncodeReason end
  for key, value in pairs(payload) do
    local sectionText = encodeValue(value)
    if sectionText then table.insert(diagnostics.largestSections, { name = tostring(key), bytes = #sectionText }) end
  end
  table.sort(diagnostics.largestSections, function(a, b) return a.bytes > b.bytes end)
  local package = {
    packageVersion = M.PACKAGE_VERSION, scope = "full", sourceGuild = Dibs.currentGuildKey,
    sourceCharacter = character, addonVersion = Dibs.VERSION, schemaVersion = M.SCHEMA_VERSION,
    createdAt = time(), sensitivity = "sensitive", payload = payload,
    recoveryClass = "LEGACY_DIAGNOSTIC_ONLY",
  }
  local body = encodeValue(package)
  if body then
    package.checksum = checksum(body)
    body = encodeValue(package)
    if body then diagnostics.fullPackageBytes = #body + #M.PACKAGE_PREFIX end
  end
  return diagnostics
end

---@param scope "local"|"guild"|"full"|nil Export scope; defaults to local.
---@param options table|nil Actor, profile, redaction, and reason options.
---@return string|nil encoded Versioned package text.
---@return table|string|nil package Package metadata or reason code.
-- Side effects: Records an export audit event; does not mutate ledger data.
function M.Export(scope, options)
  options = options or {}; scope = scope or "local"; local actor = options.actor
  if not roleAllowed(scope, actor) then return nil, "GUILD_ADMIN_REQUIRED" end
  local payload, realm, character, reason = M.GetPayload(scope); if not payload then return nil, reason end
  local sensitivity = scope == "full" and "sensitive" or (scope == "guild" and "policy" or "local")
  if options.redacted then sensitivity = "redacted"; if scope ~= "local" then payload = { settings = pick((payload.settings or {}), { "defaultAllocation", "officerMaxRankIndex", "allowPublicPreDibs" }) } end end
  local package = { packageVersion = M.PACKAGE_VERSION, scope = scope, sourceGuild = Dibs.currentGuildKey, sourceCharacter = character, sourceProfile = options.profileName, addonVersion = Dibs.VERSION, schemaVersion = M.SCHEMA_VERSION, createdAt = time(), sensitivity = sensitivity, payload = payload,
    -- B05a recovery is an explicit, complete LEGACY_RECOVERY_PACKAGE. Full
    -- ImportExport packages remain compatibility/diagnostic imports only.
    recoveryClass = scope == "full" and "LEGACY_DIAGNOSTIC_ONLY" or nil }
  local body, err = encodeValue(package); if not body then return nil, err end
  local sizeLimit = (options.allowOversize == true or options.compressed == true) and M.MAX_BACKUP_SIZE or M.MAX_PACKAGE_SIZE
  if #body > sizeLimit then return nil, "PACKAGE_TOO_LARGE" end
  package.checksum = checksum(body); body, err = encodeValue(package); if not body then return nil, err end
  if #body > sizeLimit then return nil, "PACKAGE_TOO_LARGE" end
  local text, transportInfo = M.PACKAGE_PREFIX .. body, nil
  if options.compressed == true then
    if not Dibs.BackupTransport then return nil, "COMPRESSION_UNAVAILABLE" end
    local reason
    text, transportInfo = Dibs.BackupTransport.Wrap(text)
    if not text then reason = transportInfo; return nil, reason end
  end
  M.RecordAudit("export", scope, true, options.reason, actor)
  return text, package, transportInfo
end

---@param text string Encoded package text.
---@return table|nil package Validated package envelope.
---@return string|nil reasonCode
function M.Decode(text, options)
  options = options or {}
  if type(text) ~= "string" then return nil, "INVALID_PACKAGE_SIZE" end
  text = trim(text)
  local compressed = text:sub(1, 10) == "DIBS-COMP-"
  if compressed then
    if not Dibs.BackupTransport then return nil, "COMPRESSION_UNAVAILABLE" end
    local raw, reason = Dibs.BackupTransport.Unwrap(text)
    if not raw then return nil, reason end
    text = raw
  end
  local maxSize = (options.allowOversize == true or compressed) and M.MAX_BACKUP_SIZE or M.MAX_PACKAGE_SIZE
  text = trim(text); if #text == 0 or #text > maxSize + #M.PACKAGE_PREFIX + 200 then return nil, "INVALID_PACKAGE_SIZE" end
  if text:sub(1, #M.PACKAGE_PREFIX) ~= M.PACKAGE_PREFIX then return nil, "INVALID_PACKAGE_PREFIX" end
  local package, err = parser(text:sub(#M.PACKAGE_PREFIX + 1), (options.allowOversize == true or compressed) and M.MAX_BACKUP_NODES or M.MAX_NODES); if not package then return nil, err end
  if type(package) ~= "table" or tonumber(package.packageVersion) ~= M.PACKAGE_VERSION then return nil, "UNSUPPORTED_PACKAGE_VERSION" end
  if tonumber(package.schemaVersion) ~= M.SCHEMA_VERSION then return nil, "UNSUPPORTED_SCHEMA" end
  if type(package.payload) ~= "table" or type(package.scope) ~= "string" or type(package.checksum) ~= "string" then return nil, "MISSING_REQUIRED_FIELD" end
  if package.scope == "local" and (type(package.sourceCharacter) ~= "string" or package.sourceCharacter == "") then return nil, "MISSING_CHARACTER_CONTEXT" end
  if (package.scope == "guild" or package.scope == "full") and (type(package.sourceGuild) ~= "string" or package.sourceGuild == "") then return nil, "MISSING_GUILD_CONTEXT" end
  local copy = clone(package); copy.checksum = nil; local body = encodeValue(copy); if not body or checksum(body) ~= string.lower(package.checksum) then return nil, "CHECKSUM_MISMATCH" end
  if options.allowUnsafe ~= true then
    local bad, why = containsUnsafe(package.payload); if bad then return nil, why end
  end
  if package.scope ~= "local" and package.scope ~= "guild" and package.scope ~= "full" then return nil, "INVALID_SCOPE" end
  return package
end

local function count(value)
  if type(value) ~= "table" then return 0 end; local n = 0; for _ in pairs(value) do n = n + 1 end; return n
end

local function describeMapDiff(changes, additions, source, target, prefix)
  if type(source) ~= "table" then return end
  target = type(target) == "table" and target or {}
  for key, value in pairs(source) do
    local label = (prefix and prefix ~= "" and (prefix .. ".") or "") .. tostring(key)
    if target[key] == nil then
      additions[#additions + 1] = label
    elseif tostring(target[key]) ~= tostring(value) then
      changes[#changes + 1] = label
    end
  end
end

local function sameCanonicalValue(first, second, seen)
  if type(first) ~= type(second) then return false end
  if type(first) ~= "table" then return first == second end
  seen = seen or {}
  if seen[first] == second then return true end
  seen[first] = second
  for key, value in pairs(first) do
    if not sameCanonicalValue(value, second[key], seen) then return false end
  end
  for key in pairs(second) do if first[key] == nil then return false end end
  return true
end

local function validateCalendarImport(payload, db)
  if payload.seasonCalendar ~= nil then return nil, "CALENDAR_IMPORT_UNAVAILABLE" end
  if db.seasonCalendar == nil or payload.seasonalRoster == nil then return true end
  if type(db.seasonalRoster) ~= "table" or type(payload.seasonalRoster) ~= "table" then
    return nil, "CALENDAR_IMPORT_ROSTER_CONFLICT"
  end
  local current, incoming = encodeValue(db.seasonalRoster), encodeValue(payload.seasonalRoster)
  if not current or not incoming or current ~= incoming then return nil, "CALENDAR_IMPORT_ROSTER_CONFLICT" end
  return true
end

-- Import packages are diagnostic/compatibility inputs, never a second writer
-- for the canonical ledger chain. An operation may be present only when the
-- exact immutable commit is already in local history; unseen commits require
-- the normal coordinator-validated Sync or a full Backup restore.
local function canonicalImportStatus(incomingLedger, localLedgers)
  if type(incomingLedger) ~= "table" then return true, 0 end
  local incomingCanonical = type(incomingLedger.canonical) == "table" and incomingLedger.canonical or {}
  local incomingCommits = type(incomingCanonical.commits) == "table" and incomingCanonical.commits or {}
  local localByOperation, localByPosition = {}, {}
  for ledgerId, ledger in pairs(type(localLedgers) == "table" and localLedgers or {}) do
    local canonical = type(ledger) == "table" and type(ledger.canonical) == "table" and ledger.canonical or {}
    for position, commit in pairs(type(canonical.commits) == "table" and canonical.commits or {}) do
      if type(commit) == "table" and commit.recordClass == "LEDGER_OPERATION_COMMIT" then
        local operation = type(commit.operation) == "table" and commit.operation or {}
        local operationId = operation.operationId
        if type(operationId) == "string" and operationId ~= "" then
          localByOperation[operationId] = { commit = commit, ledgerId = ledgerId }
        end
        localByPosition[tostring(ledgerId) .. "\0" .. tostring(position)] = commit
      end
    end
  end

  local duplicates = 0
  for position, commit in pairs(incomingCommits) do
    if type(commit) == "table" and commit.recordClass == "LEDGER_OPERATION_COMMIT" then
      local operation = type(commit.operation) == "table" and commit.operation or nil
      if not operation or type(operation.operationId) ~= "string" or operation.operationId == "" then
        return nil, "INVALID_OPERATION_COMMIT"
      end
      local ledgerId = operation.ledgerId or commit.ledgerId or incomingLedger.id or "guild-primary"
      if Dibs.Ledger and Dibs.Ledger.CalculateDisputeOperationPayloadHash then
        local expectedHash = Dibs.Ledger.CalculateDisputeOperationPayloadHash(operation)
        if type(expectedHash) ~= "string" or expectedHash ~= operation.payloadHash or expectedHash ~= commit.payloadHash then
          return nil, "PAYLOAD_HASH_MISMATCH"
        end
      end
      local existing = localByOperation[operation.operationId]
      if existing then
        if existing.ledgerId ~= ledgerId or existing.commit.commitHash ~= commit.commitHash
          or not sameCanonicalValue(existing.commit, commit) then
          return nil, "OPERATION_ID_CONFLICT"
        end
        duplicates = duplicates + 1
      else
        local samePosition = localByPosition[tostring(ledgerId) .. "\0" .. tostring(position)]
        if samePosition and samePosition.commitHash ~= commit.commitHash then return nil, "CANONICAL_POSITION_CONFLICT" end
        return nil, "CANONICAL_LEDGER_IMPORT_UNAVAILABLE"
      end
    end
  end
  return true, duplicates
end

local function canonicalTransactionRowsStatus(incomingLedger, localLedger)
  if type(incomingLedger) ~= "table" then return true end
  local commits = type(incomingLedger.canonical) == "table" and incomingLedger.canonical.commits or {}
  local includedOperations = {}
  for _, commit in pairs(type(commits) == "table" and commits or {}) do
    local operation = type(commit) == "table" and commit.recordClass == "LEDGER_OPERATION_COMMIT"
      and type(commit.operation) == "table" and commit.operation or nil
    if operation and type(operation.operationId) == "string" then includedOperations[operation.operationId] = true end
  end
  local incomingRows = type(incomingLedger.transactions) == "table" and incomingLedger.transactions or {}
  local existingRows = type(localLedger) == "table" and type(localLedger.transactions) == "table" and localLedger.transactions or {}
  for transactionId, transaction in pairs(incomingRows) do
    if type(transaction) == "table" and transaction.operationId then
      if not includedOperations[transaction.operationId] and existingRows[transactionId] == nil then
        return nil, "CANONICAL_LEDGER_IMPORT_UNAVAILABLE"
      end
    end
  end
  return true
end

---@param text string|table Encoded package or decoded envelope.
---@param targetScope "local"|"guild"|"full"|nil Target scope.
---@param strategy "merge"|"replace"|"append"|nil Apply strategy.
---@param actor string Officer actor for guild/full scopes.
---@return table|nil preview Preview with changes/conflicts and pending ID.
---@return string|nil reasonCode
function M.Preview(text, targetScope, strategy, actor)
  local package, reason
  if type(text) == "table" then package = text else package, reason = M.Decode(text) end
  if not package then return nil, reason end
  targetScope = targetScope or package.scope; strategy = strategy or (package.scope == "full" and "append" or "merge")
  if targetScope ~= package.scope then return nil, "SCOPE_MISMATCH" end
  if strategy ~= "merge" and strategy ~= "replace" and strategy ~= "append" then return nil, "INVALID_STRATEGY" end
  if package.scope ~= "full" and strategy == "append" then return nil, "INVALID_STRATEGY" end
  if not roleAllowed(targetScope, actor) then return nil, "GUILD_ADMIN_REQUIRED" end
  if package.scope == "full" and package.sourceGuild ~= Dibs.currentGuildKey then return nil, "CROSS_GUILD_FULL_BLOCKED" end
  local db = Dibs.GetDB()
  if package.scope == "full" and type(package.payload) == "table" then
    local compatible, calendarReason = validateCalendarImport(package.payload, db)
    if not compatible then return nil, calendarReason end
  end
  local current = targetScope == "local" and (db.settings or {}) or db
  local preview = { previewId = Dibs.NewId("preview"), packageId = package.checksum, targetScope = targetScope, strategy = strategy, additions = 0, changes = {}, omissions = {}, conflicts = {}, migrations = {}, sensitiveFields = package.sensitivity == "sensitive" and { "player identities", "ledger history" } or {}, expectedLedgerImpact = { additions = package.scope == "full" and count(package.payload.ledger and package.payload.ledger.transactions or {}) or 0, duplicates = 0 }, createdAt = time(), actor = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId and Dibs.Permissions.CanonicalPlayerId(actor) or Dibs.GetPlayerName(), decision = "pending" }
  if package.scope == "full" then
    preview.recoveryClass = "LEGACY_DIAGNOSTIC_ONLY"
    preview.omissions[#preview.omissions + 1] = "not an authoritative B05a recovery package"
  end
  local newFields = {}
  if targetScope == "local" then
    local presentation = type(package.payload.presentation) == "table" and package.payload.presentation or {}
    for key in pairs(presentation) do
      if pick(presentation, PRESENTATION_KEYS)[key] == nil then
        preview.omissions[#preview.omissions + 1] = "presentation." .. tostring(key) .. " (outside local scope)"
      end
    end
    describeMapDiff(preview.changes, newFields, pick(presentation, PRESENTATION_KEYS), current, "presentation")
    describeMapDiff(preview.changes, newFields, package.payload.profile, db.profiles and db.profiles["local"] and db.profiles["local"][characterKey()], "profile")
  elseif targetScope == "guild" then
    local settings = type(package.payload.settings) == "table" and package.payload.settings or {}
    for key in pairs(settings) do
      if pick(settings, POLICY_KEYS)[key] == nil then
        preview.omissions[#preview.omissions + 1] = "settings." .. tostring(key) .. " (outside guild scope)"
      end
    end
    describeMapDiff(preview.changes, newFields, pick(settings, POLICY_KEYS), db.settings, "settings")
    describeMapDiff(preview.changes, newFields, package.payload.rankRules, db.rankRules, "rankRules")
    describeMapDiff(preview.changes, newFields, package.payload.seasons, db.seasons, "seasons")
    describeMapDiff(preview.changes, newFields, package.payload.profiles, db.profiles and db.profiles.guild, "profiles")
  else
    local incoming = package.payload.ledger and package.payload.ledger.transactions or {}
    local existing = db.ledger and db.ledger.transactions or {}
    for id in pairs(incoming) do
      if existing[id] then preview.expectedLedgerImpact.duplicates = preview.expectedLedgerImpact.duplicates + 1 end
    end
    for key in pairs(package.payload) do
      if key ~= "ledger" then preview.changes[#preview.changes + 1] = tostring(key) end
    end
    local incomingLedger = package.payload.ledger
    local canonicalOk, canonicalResult = canonicalImportStatus(incomingLedger, db.ledgers)
    if not canonicalOk then return nil, canonicalResult end
    local rowsOk, rowsReason = canonicalTransactionRowsStatus(incomingLedger, db.ledger)
    if not rowsOk then return nil, rowsReason end
    preview.expectedLedgerImpact.canonicalDuplicates = canonicalResult
  end
  preview.additions = #newFields + (preview.expectedLedgerImpact.additions or 0)
  if package.sensitivity == "redacted" then preview.omissions[#preview.omissions + 1] = "sensitive fields (redacted by exporter)" end
  if type(db.pendingImports) ~= "table" then db.pendingImports = {} end
  db.pendingImports[preview.previewId] = { preview = preview, package = package }
  M.PrunePendingPreviews(db, "pendingImports", preview.createdAt)
  M.RecordAudit("import_preview", package.scope, true, nil, actor); return preview
end

local function mergeInto(target, source, replace, keys)
  if replace then for _, key in ipairs(keys) do target[key] = nil end end
  for key, value in pairs(pick(source or {}, keys)) do target[key] = value end
end

local function vaultIdentity(record)
  if type(record) ~= "table" then return nil end
  return record.acquisitionId or record.acquisitionKey
end

local function sameVaultIdentity(first, second)
  if type(first) ~= "table" or type(second) ~= "table" then return false end
  return (first.acquisitionId and second.acquisitionId and first.acquisitionId == second.acquisitionId)
    or (first.acquisitionKey and second.acquisitionKey and first.acquisitionKey == second.acquisitionKey)
end

local function vaultIdentityMatches(current, incoming)
  for _, field in ipairs({ "guildKey", "playerName", "characterId", "itemID", "resetId", "source" }) do
    if tostring(current[field] or "") ~= tostring(incoming[field] or "") then return false end
  end
  return true
end

local function planVaultMerge(existing, incoming, guildKey)
  local additions, seen = {}, {}
  if type(incoming) ~= "table" then return additions end
  for _, record in ipairs(incoming) do
    if type(record) ~= "table" then return nil, "INVALID_VAULT_RECORD" end
    local identity = vaultIdentity(record)
    if not identity or identity == "" then return nil, "INVALID_VAULT_IDENTITY" end
    if type(record.guildKey) ~= "string" or record.guildKey == "" or record.guildKey ~= guildKey then
      return nil, "GUILD_SCOPE_MISMATCH"
    end
    if not seen[identity] then
      seen[identity] = true
      local current
      for _, candidate in ipairs(existing or {}) do
        if sameVaultIdentity(candidate, record) then current = candidate break end
      end
      if not current then
        for _, candidate in ipairs(additions) do
          if sameVaultIdentity(candidate, record) then current = candidate break end
        end
      end
      if current then
        if not vaultIdentityMatches(current, record) then return nil, "VAULT_CONFLICT_REVIEW_REQUIRED" end
      else
        table.insert(additions, clone(record))
      end
    end
  end
  return additions
end

---@param previewId string Preview identifier.
---@param confirm boolean Explicit confirmation.
---@param reason string|nil Apply reason.
---@param actor string Officer actor for guild/full scopes.
---@return table|nil result Applied/cancelled preview.
---@return string|nil reasonCode
-- Side effects: Applies only a previously validated preview and records audit/safety snapshot data.
function M.Apply(previewId, confirm, reason, actor)
  local db = Dibs.GetDB(); local pending = M.PrunePendingPreviews(db, "pendingImports")[previewId]; if not pending then return nil, "PREVIEW_NOT_FOUND" end
  if confirm ~= true then
    pending.preview.decision = "cancelled"
    db.pendingImports[previewId] = nil
    M.RecordAudit("import_cancel", pending.preview.targetScope, true, reason, actor)
    return pending.preview
  end
  local package, preview = pending.package, pending.preview
  if not roleAllowed(preview.targetScope, actor) then return nil, "GUILD_ADMIN_REQUIRED" end
  local payload = package and package.payload
  if type(payload) ~= "table" then return nil, "INVALID_PAYLOAD" end
  if package.scope == "full" then
    local compatible, calendarReason = validateCalendarImport(payload, db)
    if not compatible then return nil, calendarReason end
  end
  local mapFields = package.scope == "local" and { "presentation", "profile" }
    or package.scope == "guild" and { "settings", "rankRules", "seasons", "profiles" }
    or { "ledger", "preDibs", "seasons", "settings", "rankRules", "profiles" }
  for _, field in ipairs(mapFields) do
    if payload[field] ~= nil and type(payload[field]) ~= "table" then
      return nil, "INVALID_" .. string.upper(field)
    end
  end
  if package.scope == "full" then
    if payload.ledger ~= nil and type(payload.ledger) ~= "table" then return nil, "INVALID_LEDGER" end
    local ledger = payload.ledger or {}
    for _, field in ipairs({ "transactions", "awardTransactions", "evidenceTransactions", "playerStates" }) do
      if ledger[field] ~= nil and type(ledger[field]) ~= "table" then
        return nil, "INVALID_LEDGER_" .. string.upper(field)
      end
    end
    if payload.preDibs and payload.preDibs.acquisitions ~= nil and type(payload.preDibs.acquisitions) ~= "table" then
      return nil, "INVALID_ACQUISITIONS"
    end
  end
  if package.scope == "full" then
    if package.sourceGuild ~= Dibs.currentGuildKey then return nil, "CROSS_GUILD_FULL_BLOCKED" end
    local canonicalOk, canonicalReason = canonicalImportStatus(payload.ledger, db.ledgers)
    if not canonicalOk then return nil, canonicalReason end
    local rowsOk, rowsReason = canonicalTransactionRowsStatus(payload.ledger, db.ledger)
    if not rowsOk then return nil, rowsReason end
    if db.preDibs ~= nil and type(db.preDibs) ~= "table" then return nil, "INVALID_TARGET_PREDIBS" end
    local vaultAdds, vaultReason = planVaultMerge((db.preDibs or {}).acquisitions, (payload.preDibs or {}).acquisitions, Dibs.currentGuildKey)
    if not vaultAdds then return nil, vaultReason end
    local ledger = payload.ledger or {}
    local activeLedgerId = db.activeLedgerId or "guild-primary"
    if db.ledgers ~= nil and type(db.ledgers) ~= "table" then return nil, "INVALID_TARGET_LEDGERS" end
    local stagedLedgers = clone(db.ledgers or {})
    local targetLedger = clone(stagedLedgers[activeLedgerId] or db.ledger or {})
    if type(targetLedger) ~= "table" then return nil, "INVALID_TARGET_LEDGER" end
    for _, field in ipairs({ "transactions", "awardTransactions", "evidenceTransactions", "playerStates" }) do
      if targetLedger[field] ~= nil and type(targetLedger[field]) ~= "table" then return nil, "INVALID_TARGET_LEDGER" end
    end
    targetLedger.transactions = targetLedger.transactions or {}
    targetLedger.awardTransactions = targetLedger.awardTransactions or {}
    targetLedger.evidenceTransactions = targetLedger.evidenceTransactions or {}
    targetLedger.playerStates = targetLedger.playerStates or {}
    local staged = {}
    for id, tx in pairs(ledger.transactions or {}) do
      if type(tx) ~= "table" or tostring(tx.transactionId or id) ~= tostring(id) then return nil, "INVALID_TRANSACTION_ID" end
      if Dibs.Ledger and Dibs.Ledger.ValidateTransaction then
        local seasonKnown = (db.seasons and db.seasons[tx.seasonId]) or (package.payload.seasons and package.payload.seasons[tx.seasonId])
        if not seasonKnown then return nil, "SEASON_NOT_FOUND" end
        local ok, why = Dibs.Ledger.ValidateTransaction(tx)
        if not ok and why ~= "SEASON_NOT_FOUND" then return nil, why end
      end
      local existing = targetLedger.transactions[id]
      if existing and (existing.playerName ~= tx.playerName or tonumber(existing.amount) ~= tonumber(tx.amount)) then return nil, "TRANSACTION_CONFLICT" end
      -- B03 local-canonical transactions are never imported as a second durable
      -- write path. Existing identical IDs remain idempotent; a future baseline
      -- reconciliation batch owns any cross-client canonical ledger adoption.
      if not existing and (tx.classification == "LOCAL_CANONICAL" or tx.operationId ~= nil) then
        return nil, "CANONICAL_LEDGER_IMPORT_UNAVAILABLE"
      end
      if not existing then staged[id] = tx end
    end
    for ref, id in pairs(ledger.awardTransactions or {}) do
      if targetLedger.awardTransactions[ref] and targetLedger.awardTransactions[ref] ~= id then return nil, "AWARD_REFERENCE_CONFLICT" end
    end
    for id, tx in pairs(staged) do targetLedger.transactions[id] = clone(tx) end
    for id, tx in pairs(staged) do
      local seasonStates = targetLedger.playerStates[tx.seasonId]
      if seasonStates ~= nil and type(seasonStates) ~= "table" then return nil, "INVALID_TARGET_PLAYER_STATES" end
      seasonStates = seasonStates or {}
      targetLedger.playerStates[tx.seasonId] = seasonStates
      local playerKey = string.lower(tostring(tx.playerName or tx.playerGuid or ""))
      local state = seasonStates[playerKey]
      if not state then state = { allocation = 0, balance = 0, transactions = {} }; targetLedger.playerStates[tx.seasonId][playerKey] = state end
      if type(state) ~= "table" or (state.transactions ~= nil and type(state.transactions) ~= "table") then return nil, "INVALID_TARGET_PLAYER_STATE" end
      state.transactions = state.transactions or {}
      local found = false
      for _, existingId in ipairs(state.transactions or {}) do if existingId == id then found = true; break end end
      if not found then table.insert(state.transactions, id) end
    end
    for k, v in pairs(ledger.awardTransactions or {}) do targetLedger.awardTransactions[k] = targetLedger.awardTransactions[k] or v end
    for k, v in pairs(ledger.evidenceTransactions or {}) do targetLedger.evidenceTransactions[k] = targetLedger.evidenceTransactions[k] or v end
    local stagedFields = {}
    for key, value in pairs(payload) do
      if key ~= "ledger" and key ~= "ledgers" and key ~= "activeLedgerId" and key ~= "preDibs"
        and key ~= "ledgerDeletionTombstones" and key ~= "backups" and key ~= "backupRetention"
        and key ~= "pendingImports" and key ~= "pendingRestores" and key ~= "auditLog" then
        stagedFields[key] = clone(value)
      end
    end
    if type(db.governance) == "table" then
      local governance = stagedFields.governance or clone(db.governance)
      for _, field in ipairs({ "ledgerDeletionRequests", "ledgerDeletionRecords" }) do
        if type(db.governance[field]) == "table" then
          governance[field] = governance[field] or {}
          for ledgerId, record in pairs(db.governance[field]) do
            governance[field][ledgerId] = clone(record)
          end
        end
      end
      governance.auditLog = governance.auditLog or {}
      for _, event in ipairs(db.governance.auditLog or {}) do
        if event.action == "LEDGER_DELETED" or event.action == "LEDGER_DELETION_AUTHORIZED" then
          local found = false
          for _, existing in ipairs(governance.auditLog) do
            if existing.action == event.action and existing.ledgerId == event.ledgerId then found = true; break end
          end
          if not found then table.insert(governance.auditLog, clone(event)) end
        end
      end
      stagedFields.governance = governance
    end
    local stagedPreDibs
    if payload.preDibs then
      if db.preDibs ~= nil and type(db.preDibs) ~= "table" then return nil, "INVALID_TARGET_PREDIBS" end
      stagedPreDibs = clone(db.preDibs or {})
      for key, value in pairs(payload.preDibs) do
        if key ~= "acquisitions" then stagedPreDibs[key] = clone(value) end
      end
      if stagedPreDibs.acquisitions ~= nil and type(stagedPreDibs.acquisitions) ~= "table" then return nil, "INVALID_TARGET_ACQUISITIONS" end
      stagedPreDibs.acquisitions = stagedPreDibs.acquisitions or {}
      for _, record in ipairs(vaultAdds) do table.insert(stagedPreDibs.acquisitions, clone(record)) end
    end
    local safety = Dibs.Backup and Dibs.Backup.Create and Dibs.Backup.Create("full", "before-import:" .. tostring(package.checksum), actor)
    if not safety then return nil, "SAFETY_SNAPSHOT_FAILED" end
    preview.safetySnapshotId = safety.snapshotId
    stagedLedgers[activeLedgerId] = targetLedger
    db.ledgers, db.activeLedgerId, db.ledger = stagedLedgers, activeLedgerId, targetLedger
    for key, value in pairs(stagedFields) do db[key] = value end
    if stagedPreDibs then db.preDibs = stagedPreDibs end
    if next(staged) and Dibs.Ledger and Dibs.Ledger.MarkTransactionsChanged then
      pcall(Dibs.Ledger.MarkTransactionsChanged, targetLedger.id or activeLedgerId)
    end
    if #vaultAdds > 0 and Dibs.PreDibs and Dibs.PreDibs.MarkAcquisitionsChanged then
      pcall(Dibs.PreDibs.MarkAcquisitionsChanged)
    end
  elseif preview.targetScope == "local" then
    local stagedSettings = clone(db.settings or {})
    mergeInto(stagedSettings, payload.presentation or {}, preview.strategy == "replace", PRESENTATION_KEYS)
    db.settings = stagedSettings
  else
    local stagedSettings = clone(db.settings or {})
    mergeInto(stagedSettings, payload.settings or {}, preview.strategy == "replace", POLICY_KEYS)
    local stagedRankRules = payload.rankRules and clone(payload.rankRules)
    local stagedSeasons = payload.seasons and clone(payload.seasons)
    local stagedProfiles
    if payload.profiles then
      if db.profiles ~= nil and type(db.profiles) ~= "table" then return nil, "INVALID_TARGET_PROFILES" end
      stagedProfiles = clone(db.profiles or {})
      stagedProfiles.guild = clone(payload.profiles)
    end
    local safety = Dibs.Backup and Dibs.Backup.Create and Dibs.Backup.Create("guild", "before-config-import:" .. tostring(package.checksum), actor)
    if not safety then return nil, "SAFETY_SNAPSHOT_FAILED" end
    preview.safetySnapshotId = safety.snapshotId
    db.settings = stagedSettings
    if stagedRankRules then db.rankRules = stagedRankRules end
    if stagedSeasons then db.seasons = stagedSeasons end
    if stagedProfiles then db.profiles = stagedProfiles end
  end
  preview.decision = "confirmed"; preview.reason = reason; db.pendingImports[previewId] = nil; M.RecordAudit("import_apply", package.scope, true, reason, actor); return preview
end

function M.RecordAudit(action, scope, ok, reason, actor)
  local db = Dibs.GetDB(); db.auditLog = db.auditLog or {}; table.insert(db.auditLog, { auditId = Dibs.NewId("audit"), action = action, scope = scope, actor = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId and Dibs.Permissions.CanonicalPlayerId(actor) or Dibs.GetPlayerName(), createdAt = time(), outcome = ok and "success" or "rejected", reason = reason })
end

-- Stable aliases used by UI integrations and future migration tooling.
M.Encode = function(package)
  local body, reason = encodeValue(package); if not body then return nil, reason end
  return M.PACKAGE_PREFIX .. body
end
M.Validate = M.Decode
M.PreviewImport = M.Preview
M.ApplyImport = M.Apply

return M
