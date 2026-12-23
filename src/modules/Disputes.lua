--[[
Module: Dibs.Disputes
Layer: Application / audit workflow
Purpose: Track player reports, evidence, replies, review, and corrections.
Responsibilities: Permission-filtered dispute lifecycle and append-only correction links.
Non-responsibilities: It does not edit historical transactions in place.
Dependencies: Ledger, Permissions, Dibs.GetDB.
Blizzard events: None directly.  Internal events/messages: None emitted.
SavedVariables: db.disputes.requests, order, and corrections.
RCLootCouncil: Evidence may reference RC history and award identifiers.
Combat safety: Data-only; officer UI actions still use ProtectedActions.
Invariants: DIBS-RULE-007 and DIBS-RULE-008.
Related docs: docs/officer/auditing.md, docs/developer/data-model.md.
]]

---@diagnostic disable: return-type-mismatch, redundant-return-value

local Dibs = _G.Dibs
Dibs.Disputes = Dibs.Disputes or {}

local Disputes = Dibs.Disputes

local MAX_NOTE_LENGTH = 240
local MAX_REPLY_LENGTH = 240
local MAX_REASON_LENGTH = 360
local MAX_REQUESTS = 500
local MAX_TIMELINE = 120

Disputes.MAX_NOTE_LENGTH = MAX_NOTE_LENGTH
Disputes.MAX_REPLY_LENGTH = MAX_REPLY_LENGTH
Disputes.MAX_REASON_LENGTH = MAX_REASON_LENGTH

Disputes.CATEGORIES = {
  wrong_debit = "Wrong debit",
  missing_debit = "Missing debit",
  duplicate = "Duplicate",
  wrong_item_player = "Wrong item or player",
  eligibility = "Eligibility decision",
  integration = "Integration problem",
  other = "Other",
}

Disputes.STATUSES = {
  OPEN = "Open",
  UNDER_REVIEW = "Under review",
  NEED_INFORMATION = "Need information",
  RESOLVED = "Resolved",
  REJECTED = "Rejected",
  CLOSED = "Closed",
  ARCHIVED = "Archived",
}

Disputes.ACTIONS = {
  CORRECT_BALANCE = "correct_balance",
  CORRECT_TARGET = "correct_target",
  NO_CORRECTION = "no_correction",
  ASK_INFORMATION = "ask_information",
  DUPLICATE = "duplicate",
  REJECT = "reject",
  REOPEN = "reopen",
  REFUND = "refund",
  REVOKE = "revoke",
  HISTORICAL_IMPORT = "historical_import",
  ADJUSTMENT = "adjustment",
}

local ACTIVE_STATUSES = {
  [Disputes.STATUSES.OPEN] = true,
  [Disputes.STATUSES.UNDER_REVIEW] = true,
  [Disputes.STATUSES.NEED_INFORMATION] = true,
}

local SOURCE_VALUES = {
  dibs = true,
  rclootcouncil = true,
  readiness = true,
  reconciliation = true,
  unknown = true,
}

local function text(key, fallback)
  return (Dibs.L and Dibs.L[key]) or fallback
end

local function trim(value)
  return tostring(value or ""):match("^%s*(.-)%s*$")
end

local function bounded(value, maximum)
  local result = trim(value)
  if #result > maximum then result = result:sub(1, maximum) end
  return result
end

local function copy(value, depth)
  if type(value) ~= "table" then return value end
  depth = (depth or 0) + 1
  if depth > 8 then return nil end
  local result = {}
  for key, item in pairs(value) do
    result[key] = copy(item, depth)
  end
  return result
end

local function now()
  return type(time) == "function" and tonumber(time()) or 0
end

local function identity(value)
  -- A missing field must remain missing.  Permissions.CanonicalPlayerId(nil)
  -- intentionally resolves to the local GUID, which is useful for actor
  -- checks but would incorrectly turn an omitted winner into a local winner
  -- while normalizing evidence.
  if value == nil then return nil end
  if Dibs.Permissions and type(Dibs.Permissions.CanonicalPlayerId) == "function" then
    local ok, result = pcall(Dibs.Permissions.CanonicalPlayerId, value)
    if ok and result then return string.lower(tostring(result)) end
  end
  local valueText = trim(value)
  return valueText ~= "" and string.lower(valueText) or nil
end

local function localIdentity()
  local name = identity(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
  if name then return name end
  local guid = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId
    and Dibs.Permissions.CanonicalPlayerId(nil)
  return identity(guid)
end

local function isLocalIdentity(value)
  local candidate = identity(value)
  if not candidate then return false end
  local nameId = identity(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
  local guid = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId
    and Dibs.Permissions.CanonicalPlayerId(nil)
  local guidId = identity(guid)
  return candidate == nameId or candidate == guidId
end

local function isLocalActor(actor)
  if actor == nil then return true end
  return isLocalIdentity(actor)
end

local function samePlayer(first, second)
  local firstId, secondId = identity(first), identity(second)
  if firstId and secondId and firstId == secondId then return true end
  return first ~= nil and second ~= nil and isLocalIdentity(first) and isLocalIdentity(second)
end

local function isOfficer(actor)
  if not isLocalActor(actor) then return false end
  if Dibs.Permissions and type(Dibs.Permissions.GetGuildRole) == "function" then
    local ok, role = pcall(Dibs.Permissions.GetGuildRole, actor)
    if ok then return role == "gm" or role == "officer" end
  end
  return false
end

local function currentScope()
  return tostring(Dibs.currentGuildKey or (Dibs.GetGuildKey and Dibs.GetGuildKey()) or "unknown-scope")
end

local function beginDisputesUITiming(trackHeap)
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Begin then return Dibs.UIRenderStats.Begin(trackHeap) end
end

local function recordDisputesUITiming(name, startedAt)
  if startedAt and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Requests data", name, startedAt)
  end
end

local function ensureState(dbOverride)
  local db = dbOverride or (Dibs.GetDB and Dibs.GetDB() or (_G.DibsDB or {}))
  db.disputes = db.disputes or {}
  db.disputes.version = math.max(tonumber(db.disputes.version) or 1, 2)
  db.disputes.requests = db.disputes.requests or {}
  db.disputes.order = db.disputes.order or {}
  db.disputes.corrections = db.disputes.corrections or {}
  db.disputes.operationStates = db.disputes.operationStates or {}
  return db.disputes
end

-- Rebuild the mutable dispute-operation view from the verified canonical
-- journal. The journal remains authoritative; request revisions determine
-- whether an accepted operation may still be linked to its current dossier.
function Disputes.ReconstructOperationStates(targetLedgerId)
  local ledgerModule = Dibs.Ledger
  if not ledgerModule or type(ledgerModule.ClassifyCanonicalRecovery) ~= "function"
    or type(ledgerModule.RebuildLedgerProjections) ~= "function" then
    return { rebuilt = false, reasonCode = "CANONICAL_RECOVERY_UNAVAILABLE" }
  end
  local ledgerId = targetLedgerId or ledgerModule.GetActiveLedgerId()
  local db = Dibs.GetDB and Dibs.GetDB() or (_G.DibsDB or {})
  local ledger = db.ledgers and db.ledgers[ledgerId]
  if not ledger and ledgerId == "guild-primary" then ledger = db.ledger end
  local recovery = ledgerModule.ClassifyCanonicalRecovery(ledgerId)
  if type(recovery) == "table" and (recovery.classification == "VALID"
    or recovery.classification == "INCOMPLETE_PROJECTION" or recovery.classification == "INDEX_MISMATCH") then
    -- Detect foreign ownership before RebuildLedgerProjections can repair even
    -- one row. A conflict refusal must not leave a partial repair behind.
    local existing = db.disputes and db.disputes.operationStates or {}
    for _, commit in pairs(ledger and ledger.canonical and ledger.canonical.commits or {}) do
      local operation = type(commit) == "table" and commit.operation
      if type(operation) == "table" then
        local prior = existing[operation.operationId]
        if prior ~= nil and (type(prior) ~= "table" or prior.ledgerId ~= ledgerId) then
          return { rebuilt = false, reasonCode = "OPERATION_ID_CONFLICT", operationId = operation.operationId }
        end
      end
    end
  end
  if recovery.classification == "INCOMPLETE_PROJECTION" or recovery.classification == "INDEX_MISMATCH" then
    local rebuilt = ledgerModule.RebuildLedgerProjections(ledgerId)
    if not rebuilt or rebuilt.rebuilt ~= true then
      return { rebuilt = false, reasonCode = rebuilt and rebuilt.reasonCode or "CANONICAL_REBUILD_FAILED" }
    end
    recovery = ledgerModule.ClassifyCanonicalRecovery(ledgerId)
  end
  if type(recovery) ~= "table" or recovery.classification ~= "VALID" then
    return { rebuilt = false, reasonCode = recovery and recovery.reasonCode or "CANONICAL_HISTORY_UNRECOVERABLE" }
  end
  if type(ledger) ~= "table" or type(ledger.canonical) ~= "table" then
    return { rebuilt = false, reasonCode = "CANONICAL_STATE_MISSING" }
  end
  local staged, byOperationId = {}, {}
  local requestState = db.disputes and db.disputes.requests or {}
  for sequence = 1, (tonumber(ledger.canonical.nextSeq) or 1) - 1 do
    local commit = ledger.canonical.commits[tostring(ledger.canonical.epoch) .. ":" .. tostring(sequence)]
    if type(commit) ~= "table" then
      return { rebuilt = false, reasonCode = "CANONICAL_SEQUENCE_GAP", sequence = sequence }
    end
    if commit.recordClass == "LEDGER_OPERATION_COMMIT" then
      local operation = commit.operation
      if type(operation) ~= "table" or type(operation.operationId) ~= "string"
        or type(operation.requestId) ~= "string" or not tonumber(operation.requestRevision) then
        return { rebuilt = false, reasonCode = "INVALID_OPERATION_COMMIT", sequence = sequence }
      end
      local known = byOperationId[operation.operationId]
      if known and known.payloadHash ~= operation.payloadHash then
        return { rebuilt = false, reasonCode = "OPERATION_ID_CONFLICT", operationId = operation.operationId }
      end
      local request = requestState[operation.requestId]
      local transactionIds = {}
      for _, entry in ipairs(operation.signedEntries or {}) do transactionIds[#transactionIds + 1] = entry.transactionId end
      -- A successful resolution increments the dossier revision after the
      -- operation is accepted. Preserve the revision that authorized the
      -- operation separately so recovery can distinguish that expected
      -- transition from a later edit/reopen of the dossier.
      local linked = type(request) == "table" and tonumber(request.correctionRevision) == tonumber(operation.requestRevision)
      local state = {
        operationId = operation.operationId,
        requestId = operation.requestId,
        requestRevision = operation.requestRevision,
        operationType = operation.operationType,
        ledgerId = ledgerId,
        ledgerEpoch = commit.ledgerEpoch,
        sequence = commit.sequence,
        commitHash = commit.commitHash,
        payloadHash = operation.payloadHash,
        entryTransactionIds = transactionIds,
        status = linked and "ACCEPTED" or "UNLINKED",
        linked = linked == true,
        reasonCode = linked and nil or (request and "OPERATION_REVISION_MISMATCH" or "REQUEST_NOT_FOUND"),
      }
      byOperationId[operation.operationId] = state
      staged[operation.operationId] = state
    end
  end
  -- This is a guild-wide projection. Rebuilding one ledger must preserve the
  -- accepted evidence belonging to every other ledger, including unknown legacy
  -- state that cannot safely be assigned to this recovery scope.
  for operationId, state in pairs(db.disputes and db.disputes.operationStates or {}) do
    if type(state) ~= "table" or state.ledgerId ~= ledgerId then
      if staged[operationId] ~= nil then
        return { rebuilt = false, reasonCode = "OPERATION_ID_CONFLICT", operationId = operationId }
      end
      staged[operationId] = state
    end
  end
  local disputes = ensureState(db)
  disputes.operationStates = staged
  return { rebuilt = true, reasonCode = "OPERATION_STATES_REBUILT", states = copy(staged) }
end

local function normalizeCategory(category)
  local value = string.lower(trim(category)):gsub("[%s%-]+", "_")
  local aliases = {
    wrongdebit = "wrong_debit",
    missingdebit = "missing_debit",
    duplicate = "duplicate",
    wrong_item = "wrong_item_player",
    wrong_player = "wrong_item_player",
    eligibility_decision = "eligibility",
    integration_problem = "integration",
  }
  value = aliases[value] or value
  return Disputes.CATEGORIES[value] and value or "other"
end

local function normalizeStatus(status)
  local value = string.lower(trim(status)):gsub("[%s%-]+", "_")
  local aliases = {
    open = Disputes.STATUSES.OPEN,
    under_review = Disputes.STATUSES.UNDER_REVIEW,
    need_information = Disputes.STATUSES.NEED_INFORMATION,
    waiting_for_information = Disputes.STATUSES.NEED_INFORMATION,
    resolved = Disputes.STATUSES.RESOLVED,
    rejected = Disputes.STATUSES.REJECTED,
    closed = Disputes.STATUSES.CLOSED,
    archived = Disputes.STATUSES.ARCHIVED,
  }
  return aliases[value]
end

local function normalizeSource(source)
  local value = string.lower(trim(source)):gsub("[%s%-]+", "_")
  if value == "rcloot_council" then value = "rclootcouncil" end
  return SOURCE_VALUES[value] and value or "unknown"
end

local function addUnavailable(fields, key, value)
  if value == nil or value == "" then table.insert(fields, key) end
end

local function findTransaction(reference)
  if not reference or reference == "" then return nil end
  if Dibs.Ledger and type(Dibs.Ledger.GetTransactionForAward) == "function" then
    local ok, transaction = pcall(Dibs.Ledger.GetTransactionForAward, reference)
    if ok and transaction then return transaction end
  end
  if Dibs.Ledger and type(Dibs.Ledger.GetAllTransactions) == "function" then
    for _, transaction in ipairs(Dibs.Ledger.GetAllTransactions()) do
      if tostring(transaction.transactionId or "") == tostring(reference) then return transaction end
    end
  end
  return nil
end

local function transactionForPayload(payload)
  if type(payload.transaction) == "table" then return payload.transaction end
  local reference = payload.transactionRef or payload.transactionId
  return findTransaction(reference)
end

local function ownerName(payload)
  local value = payload.playerName or payload.player or (Dibs.GetPlayerName and Dibs.GetPlayerName() or "UnknownPlayer")
  if type(value) == "table" then value = value.name or value.playerName or value.guid end
  return tostring(value or "UnknownPlayer")
end

local function categoryLabel(category)
  local keys = {
    wrong_debit = "DISPUTE_CATEGORY_WRONG_DEBIT",
    missing_debit = "DISPUTE_CATEGORY_MISSING_DEBIT",
    duplicate = "DISPUTE_CATEGORY_DUPLICATE",
    wrong_item_player = "DISPUTE_CATEGORY_WRONG_ITEM_PLAYER",
    eligibility = "DISPUTE_CATEGORY_ELIGIBILITY",
    integration = "DISPUTE_CATEGORY_INTEGRATION",
    other = "DISPUTE_CATEGORY_OTHER",
  }
  return text(keys[category], Disputes.CATEGORIES[category] or "Other")
end

local function statusLabel(status)
  local keys = {
    [Disputes.STATUSES.OPEN] = "DISPUTE_STATUS_OPEN",
    [Disputes.STATUSES.UNDER_REVIEW] = "DISPUTE_STATUS_UNDER_REVIEW",
    [Disputes.STATUSES.NEED_INFORMATION] = "DISPUTE_STATUS_NEED_INFORMATION",
    [Disputes.STATUSES.RESOLVED] = "DISPUTE_STATUS_RESOLVED",
    [Disputes.STATUSES.REJECTED] = "DISPUTE_STATUS_REJECTED",
    [Disputes.STATUSES.CLOSED] = "REQUEST_CLOSED",
    [Disputes.STATUSES.ARCHIVED] = "REQUEST_ARCHIVED",
  }
  return text(keys[status], status or "Open")
end

local function field(raw, first, second)
  if type(raw) ~= "table" then return nil end
  return raw[first] or (second and raw[second])
end

local function normalizeOneEvidence(raw, fallbackSource, ownerId)
  raw = type(raw) == "table" and raw or {}
  local source = normalizeSource(raw.source or fallbackSource)
  local transactionRef = raw.transactionRef or raw.transactionId
  local awardRef = raw.awardRef
  local historyRef = raw.historyRef
  local winner = raw.winner or raw.playerName or raw.player
  local winnerId = identity(winner)
  if winnerId and ownerId and not samePlayer(winner, ownerId) then return nil, "PLAYER_SCOPE_REQUIRED" end
  local itemID = tonumber(raw.itemID or raw.itemId)
  local item = raw.itemLink or raw.itemName or raw.item
  local season = raw.season or raw.seasonId
  local unavailable = {}
  addUnavailable(unavailable, "source", source == "unknown" and nil or source)
  addUnavailable(unavailable, "item", itemID or item)
  addUnavailable(unavailable, "winner", winner)
  addUnavailable(unavailable, "season", season)
  addUnavailable(unavailable, "status", raw.status or raw.sourceStatus)
  if not transactionRef and not awardRef and not historyRef then
    table.insert(unavailable, "reference")
  end
  local confidence = raw.confidence
  if confidence ~= "high" and confidence ~= "medium" and confidence ~= "low" then
    confidence = (transactionRef or awardRef or historyRef) and "high" or ((itemID or item) and "medium" or "unavailable")
  end
  return {
    evidenceId = raw.evidenceId or (Dibs.NewId and Dibs.NewId("evidence") or ("evidence-" .. tostring(now()))),
    source = source,
    transactionRef = transactionRef and tostring(transactionRef) or nil,
    awardRef = awardRef and tostring(awardRef) or nil,
    historyRef = historyRef and tostring(historyRef) or nil,
    itemID = itemID,
    item = item and bounded(item, 180) or nil,
    winner = winner and bounded(winner, 80) or nil,
    response = raw.response and bounded(raw.response, 80) or nil,
    status = raw.status and bounded(raw.status, 40) or (raw.sourceStatus and bounded(raw.sourceStatus, 40) or nil),
    season = season and bounded(season, 100) or nil,
    timestamp = tonumber(raw.timestamp or raw.createdAt or raw.time),
    balanceImpact = tonumber(raw.balanceImpact or raw.amount),
    confidence = confidence,
    integrationStatus = raw.integrationStatus,
    integrationReason = raw.integrationReason,
    unavailableFields = unavailable,
  }
end

function Disputes.NormalizeEvidence(payload, owner)
  payload = type(payload) == "table" and payload or {}
  local ownerId = identity(owner or ownerName(payload))
  local list = {}
  local rawList = payload.evidence or payload.attachedEvidence
  if type(rawList) == "table" and #rawList > 0 then
    if #rawList > 8 then return nil, "EVIDENCE_CAPACITY" end
    for _, raw in ipairs(rawList) do table.insert(list, raw) end
  elseif type(rawList) == "table" then
    table.insert(list, rawList)
  end

  local transaction = transactionForPayload(payload)
  if transaction then
    local txOwner = identity(transaction.playerName or transaction.playerKey or transaction.playerId)
    if txOwner and ownerId and not samePlayer(txOwner, ownerId) then return nil, "PLAYER_SCOPE_REQUIRED" end
    table.insert(list, {
      source = "dibs",
      transactionRef = transaction.transactionId,
      awardRef = transaction.awardRef,
      itemID = transaction.itemID,
      itemLink = transaction.itemLink,
      itemName = transaction.itemName,
      playerName = transaction.playerName,
      response = transaction.response or transaction.responseType,
      status = transaction.sourceStatus or transaction.status,
      seasonId = transaction.seasonId,
      timestamp = transaction.createdAt or transaction.timestamp,
      amount = transaction.amount or transaction.quantityDelta,
    })
  end

  if (payload.rclootcouncil or payload.source == "rclootcouncil")
    and Dibs.RCLootCouncil and type(Dibs.RCLootCouncil.GetAwardEvidence) == "function"
  then
    local ok, adapterEvidence = pcall(Dibs.RCLootCouncil.GetAwardEvidence, payload.rclootcouncil or payload)
    if ok and type(adapterEvidence) == "table" then table.insert(list, adapterEvidence) end
  end

  local explicit = {
    source = payload.source,
    transactionRef = payload.transactionRef or payload.transactionId,
    awardRef = payload.awardRef,
    historyRef = payload.historyRef,
    itemID = payload.itemID,
    itemLink = payload.itemLink,
    itemName = payload.itemName,
    playerName = payload.winner or payload.playerName,
    response = payload.response or payload.responseText,
    status = payload.status or payload.sourceStatus,
    seasonId = payload.seasonId,
    timestamp = payload.timestamp or payload.createdAt,
    balanceImpact = payload.balanceImpact or payload.amount,
  }
  local hasExplicit = explicit.transactionRef or explicit.awardRef or explicit.historyRef or explicit.itemID
    or explicit.itemLink or explicit.response or explicit.status
  -- A resolved transaction already supplies the canonical evidence record.
  -- Do not append a second, partial record for the same reference; this also
  -- avoids treating the payload's omitted winner as a conflicting owner.
  if hasExplicit and not transaction then table.insert(list, explicit) end

  local normalized = {}
  if #list > 8 then return nil, "EVIDENCE_CAPACITY" end
  for _, raw in ipairs(list) do
    local value, reason = normalizeOneEvidence(raw, payload.source, ownerId)
    if not value then return nil, reason end
    table.insert(normalized, value)
  end
  if #normalized == 0 then
    local value = normalizeOneEvidence({ source = "unknown" }, "unknown", ownerId)
    table.insert(normalized, value)
  end
  return normalized
end

local function primaryEvidence(request)
  return request and request.evidence and request.evidence[1] or nil
end

local function evidenceKey(evidence, payload)
  evidence = evidence or {}
  return table.concat({
    tostring(evidence.transactionRef or ""),
    tostring(evidence.awardRef or ""),
    tostring(evidence.historyRef or ""),
    tostring(evidence.itemID or payload.itemID or ""),
    tostring(evidence.timestamp or payload.timestamp or ""),
  }, "|")
end

local function duplicateKey(ownerId, category, evidence, payload)
  local key = evidenceKey(evidence, payload)
  if key == "||||" then key = "context:" .. bounded(payload.note or payload.context or "", 80) end
  return table.concat({ tostring(ownerId or "unknown"), tostring(category), key }, "|")
end

local function audit(request, action, actor, previousStatus, newStatus, reason, extra)
  local event = {
    eventId = Dibs.NewId and Dibs.NewId("review-event") or ("review-event-" .. tostring(now())),
    requestId = request.requestId,
    scope = currentScope(),
    actorId = identity(actor) or localIdentity() or "unknown",
    actorName = bounded(type(actor) == "table" and (actor.name or actor.playerName) or actor or (Dibs.GetPlayerName and Dibs.GetPlayerName() or "unknown"), 80),
    actorRole = (actor == nil and "local" or (isOfficer(actor) and "officer" or "player")),
    timestamp = now(),
    action = action,
    previousStatus = previousStatus,
    newStatus = newStatus,
    reason = reason and bounded(reason, MAX_REASON_LENGTH) or nil,
  }
  for key, value in pairs(extra or {}) do event[key] = copy(value) end
  request.timeline = request.timeline or {}
  table.insert(request.timeline, event)
  request.lastUpdatedAt = event.timestamp
  request.revision = (tonumber(request.revision) or 0) + 1
  if Dibs.RequestDelivery and Dibs.RequestDelivery.OnChanged then
    Dibs.RequestDelivery.OnChanged(request, action)
  end
  return event
end

local function findActiveByKey(state, key)
  for _, requestId in ipairs(state.order or {}) do
    local request = state.requests[requestId]
    if request and request.guildScope == currentScope() and request.duplicateKey == key and ACTIVE_STATUSES[request.status] then return request end
  end
  return nil
end

local function insertRequest(state, request)
  state.requests[request.requestId] = request
  table.insert(state.order, 1, request.requestId)
end

local function hasAuditCapacity(request)
  return #(request.timeline or {}) < MAX_TIMELINE
end

local function requestOwner(request)
  return request and request.player and (request.player.id or request.player.guid or request.player.name) or nil
end

local function canReadRequest(requestId, actor)
  if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
    local enabled, reason = Dibs.OperationalPolicy.RequireModuleEnabled("requests")
    if not enabled then return nil, reason end
  end
  local request = ensureState().requests[requestId]
  if not request then return nil, "REQUEST_NOT_FOUND" end
  if request.guildScope ~= currentScope() then return nil, "REQUEST_NOT_FOUND" end
  -- An explicit owner identity asks for the player-safe view even when that
  -- character also happens to be a guild officer.  A nil actor is reserved
  -- for the local officer context and retains the private officer view.
  if actor ~= nil and isLocalActor(actor) and isLocalIdentity(requestOwner(request)) then
    return request, false
  end
  if isOfficer(actor) then return request, true end
  if isLocalActor(actor) and isLocalIdentity(requestOwner(request)) then return request, false end
  return nil, "REQUEST_NOT_FOUND"
end

-- A historical description is never evidence of canonical acceptance. Inspect
-- existing maps directly: ensureState would create projections during a read.
function Disputes.BuildLegacyCorrectionReport(ledgerId, actor)
  if not isOfficer(actor) then return nil, "OFFICER_REQUIRED" end
  local db = Dibs.GetDB()
  local ledger = type(db.ledgers) == "table" and db.ledgers[ledgerId]
  if type(ledger) ~= "table" then return nil, "UNKNOWN_LEDGER" end
  local report = { readOnly = true, ledgerId = ledgerId, entries = {},
    summary = { complete = 0, partial = 0, ambiguous = 0, localOnly = 0, unverifiable = 0 } }
  local counts = {}
  for _, storedLedger in pairs(db.ledgers) do
    for id in pairs(type(storedLedger) == "table" and storedLedger.transactions or {}) do
      counts[id] = (counts[id] or 0) + 1
    end
  end
  local summaryKeys = { COMPLETE = "complete", PARTIAL = "partial", AMBIGUOUS = "ambiguous",
    LOCAL_ONLY = "localOnly", UNVERIFIABLE = "unverifiable" }
  for id, transaction in pairs(ledger.transactions or {}) do
    local marker = type(transaction) == "table" and string.lower(tostring(transaction.source or "")
      .. " " .. tostring(transaction.reason or "")) or ""
    if type(transaction) == "table" and (transaction.correctionKey or transaction.originalTransactionId
      or transaction.reviewRequestId or transaction.type == "DIB_REFUNDED" or transaction.type == "DIB_REVOKED"
      or transaction.type == "DIB_ADMIN_ADJUSTMENT" or marker:find("correction", 1, true)) then
      local canonical = ledger.canonical or {}
      local indexed = (canonical.transactionIndex or {})[id]
      -- Operation projections belong to their accepted record, not to legacy
      -- correction heuristics. Award debits remain inspectable local history.
      if not transaction.operationId then
        local originalId = transaction.originalTransactionId
        local original = originalId and (ledger.transactions or {})[originalId]
        local classification, reason = "LOCAL_ONLY", "NO_CORRECTION_LINK"
        if (counts[id] or 0) > 1 or originalId and (counts[originalId] or 0) > 1 then
          classification, reason = "AMBIGUOUS", "MULTIPLE_LEDGER_MATCHES"
        elseif originalId == id or original and (type(original) ~= "table"
          or original.seasonId ~= transaction.seasonId) then
          classification, reason = "UNVERIFIABLE", "INVALID_ORIGINAL_REFERENCE"
        elseif originalId and not original then
          classification, reason = "PARTIAL", "ORIGINAL_TRANSACTION_MISSING"
        elseif original and not transaction.reviewRequestId then
          classification, reason = "PARTIAL", "REQUEST_REFERENCE_MISSING"
        elseif original then
          classification, reason = "COMPLETE", "LOCAL_REFERENCES_PRESENT"
        elseif transaction.correctionKey then
          classification, reason = "UNVERIFIABLE", "CORRECTION_KEY_IS_NOT_PROOF"
        end
        report.entries[id] = {
          transactionId = id, ledgerId = ledgerId, seasonId = transaction.seasonId,
          requestId = transaction.reviewRequestId, evidenceId = transaction.evidenceId,
          originalTransactionId = originalId, correctionKey = transaction.correctionKey,
          classification = classification, reasonCode = reason,
          rollbackCandidate = type(transaction.correctionKey) == "string"
            and transaction.correctionKey:sub(-9) == ":rollback" or false,
          canonicalReference = copy(indexed),
        }
        local key = summaryKeys[classification]
        report.summary[key] = report.summary[key] + 1
      end
    end
  end
  return report
end

function Disputes.GetCategories()
  local result = {}
  for key in pairs(Disputes.CATEGORIES) do result[key] = categoryLabel(key) end
  return result
end

function Disputes.GetStatuses()
  return copy(Disputes.STATUSES)
end

function Disputes.StatusLabel(status)
  return statusLabel(status)
end

function Disputes.GetActionLabels()
  return {
    correct_balance = text("DISPUTE_ACTION_CORRECT", "Correct balance"),
    correct_target = text("DISPUTE_ACTION_CORRECT_TARGET", "Correct item or player"),
    no_correction = text("DISPUTE_ACTION_NO_CORRECTION", "No correction"),
    ask_information = text("DISPUTE_ACTION_ASK_INFORMATION", "Ask for information"),
    duplicate = text("DISPUTE_ACTION_DUPLICATE", "Mark duplicate"),
    reject = text("DISPUTE_ACTION_REJECT", "Reject"),
    reopen = text("DISPUTE_ACTION_REOPEN", "Reopen"),
    refund = text("DISPUTE_ACTION_REFUND", "Refund Dib"),
    revoke = text("DISPUTE_ACTION_REVOKE", "Revoke Dib"),
    historical_import = text("DISPUTE_ACTION_IMPORT", "Historical import"),
    adjustment = text("DISPUTE_ACTION_ADJUSTMENT", "Administrative adjustment"),
  }
end

---@param payload DibsDisputeRequest|table Report category, target, reason, and evidence.
---@param actor string Player or officer actor identity.
---@return DibsDisputeRequest|nil request
---@return string|nil reasonCode
---@return boolean|nil duplicate Whether an active duplicate was found.
-- Side effects: Persists a bounded dispute request and normalized evidence.
function Disputes.CreateReport(payload, actor)
  payload = type(payload) == "table" and payload or {}
  if Dibs.DeveloperMode and Dibs.DeveloperMode.IsEnabled and Dibs.DeveloperMode.IsEnabled() then return nil, "REQUEST_CONTEXT_ISOLATED" end
  if Dibs.OperationalPolicy and Dibs.OperationalPolicy.IsModuleEnabled then
    local enabled = Dibs.OperationalPolicy.IsModuleEnabled("requests")
    if enabled ~= true then return nil, "MODULE_DISABLED_REQUESTS" end
  end
  actor = actor or payload.actor
  local player = ownerName(payload)
  local ownerId = identity(player)
  -- Reports are always submitted for the local character.  CanonicalPlayerId
  -- prefers GUIDs for nil actors while names are used for explicit payloads,
  -- so compare through the identity matcher instead of comparing those forms
  -- directly.
  if not ownerId or not isLocalActor(actor) or not isLocalIdentity(player) then
    return nil, "PLAYER_SCOPE_REQUIRED"
  end
  local transaction = transactionForPayload(payload)
  if transaction then
    local txOwner = identity(transaction.playerName or transaction.playerKey or transaction.playerId)
    if txOwner and not samePlayer(txOwner, ownerId) then return nil, "PLAYER_SCOPE_REQUIRED" end
  end
  local evidence, evidenceReason = Disputes.NormalizeEvidence(payload, player)
  if not evidence then return nil, evidenceReason end
  local category = normalizeCategory(payload.category)
  local state = ensureState()
  local key = duplicateKey(ownerId, category, primaryEvidence({ evidence = evidence }), payload)
  local existing = findActiveByKey(state, key)
  if existing then
    if existing.deliveryAuthority and Dibs.RequestDelivery and not Dibs.RequestDelivery.CanMutate(existing) then
      return existing, "DUPLICATE_ACTIVE", true
    end
    if not hasAuditCapacity(existing) then return nil, "REQUEST_AUDIT_CAPACITY" end
    existing.duplicateSubmissionCount = (tonumber(existing.duplicateSubmissionCount) or 0) + 1
    audit(existing, "duplicate_submission", player, existing.status, existing.status, "Linked to existing active request.", { linkedRequestId = existing.requestId })
    return existing, "DUPLICATE_ACTIVE", true
  end
  if #state.order >= MAX_REQUESTS then return nil, "REQUEST_CAPACITY" end
  if Dibs.RequestDelivery and Dibs.RequestDelivery.CanQueue then
    local allowed, queueReason = Dibs.RequestDelivery.CanQueue()
    if not allowed then return nil, queueReason end
  end

  local createdAt = now()
  local request = {
    requestId = Dibs.NewId and Dibs.NewId("review") or ("review-" .. tostring(createdAt)),
    guildScope = currentScope(),
    player = { id = ownerId, name = bounded(player, 80) },
    category = category,
    categoryLabel = categoryLabel(category),
    seasonId = payload.seasonId or (evidence[1] and evidence[1].season) or nil,
    note = bounded(payload.note, MAX_NOTE_LENGTH),
    attachedContext = {
      source = payload.source and normalizeSource(payload.source) or nil,
      itemID = tonumber(payload.itemID),
      item = bounded(payload.itemLink or payload.itemName or payload.item, 180),
      seasonId = payload.seasonId and bounded(payload.seasonId, 100) or nil,
      timestamp = tonumber(payload.timestamp or payload.createdAt) or createdAt,
    },
    evidence = evidence,
    status = Disputes.STATUSES.OPEN,
    duplicateKey = key,
    createdAt = createdAt,
    lastUpdatedAt = createdAt,
    replies = {},
    timeline = {},
    resolution = nil,
    version = 1,
  }
  insertRequest(state, request)
  audit(request, "created", player, nil, request.status, request.note ~= "" and request.note or "Player report created.", {
    category = request.category,
    evidenceIds = (function()
      local ids = {}
      for _, item in ipairs(evidence) do table.insert(ids, item.evidenceId) end
      return ids
    end)(),
  })
  if Dibs.RequestDelivery then Dibs.RequestDelivery.QueueSubmission(request) end
  return request
end

Disputes.SubmitReport = Disputes.CreateReport
Disputes.CreatePlayerReport = Disputes.CreateReport

function Disputes.GetRequest(requestId, actor)
  local request, officer = canReadRequest(requestId, actor)
  if not request then return nil, officer end
  return officer and Disputes.BuildOfficerView(request) or Disputes.BuildSafeView(request)
end

function Disputes.ListForPlayer(actor, options)
  options = type(options) == "table" and options or {}
  local db = Dibs.GetDB and Dibs.GetDB() or (_G.DibsDB or {})
  local startedAt = beginDisputesUITiming()
  if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
    local enabled, reason = Dibs.OperationalPolicy.RequireModuleEnabled("requests", db)
    recordDisputesUITiming("player-list-policy", startedAt)
    if not enabled then return {}, reason end
  end
  startedAt = beginDisputesUITiming()
  if not isLocalActor(actor) then
    recordDisputesUITiming("player-list-actor-check", startedAt)
    return {}, "PLAYER_SCOPE_REQUIRED"
  end
  recordDisputesUITiming("player-list-actor-check", startedAt)
  startedAt = beginDisputesUITiming()
  local localNameId = identity(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
  local localGuid = Dibs.Permissions and Dibs.Permissions.CanonicalPlayerId
    and Dibs.Permissions.CanonicalPlayerId(nil)
  local localGuidId = identity(localGuid)
  local scope = currentScope()
  local query = string.lower(trim(options.query))
  local status = options.status and normalizeStatus(options.status) or nil
  recordDisputesUITiming("player-list-filter-context", startedAt)
  startedAt = beginDisputesUITiming()
  local state = ensureState(db)
  recordDisputesUITiming("player-list-state", startedAt)
  startedAt = beginDisputesUITiming()
  local result = {}
  for _, requestId in ipairs(state.order or {}) do
    local request = state.requests[requestId]
    if request and request.guildScope == scope then
      local ownerId = identity(requestOwner(request))
      if ownerId and (ownerId == localNameId or ownerId == localGuidId) then
        local statusOk = not status or status == request.status
        local queryOk = true
        if query ~= "" then
          local haystack = string.lower((request.categoryLabel or "") .. " " .. (request.note or "") .. " " .. request.status)
          queryOk = string.find(haystack, query, 1, true) ~= nil
        end
        if statusOk and queryOk then
        table.insert(result, Disputes.BuildSafeView(request))
        end
      end
    end
  end
  recordDisputesUITiming("player-list-scan-and-views", startedAt)
  return result
end

---@param actor string Officer actor identity.
---@param options table|nil Filter/pagination options.
---@return table[] requests Permission-filtered officer queue.
---@return string|nil reasonCode
---@doc.id officer.review.requests
---@doc.category ledger
---@doc.since 0.6.5
---@doc.audience officer,gm
---@doc.scope guild
---@doc.audit false
---@doc.help-key UI_HELP_REVIEW_REQUESTS
---@doc.label-key DOC_REVIEW_REQUESTS_LABEL
function Disputes.ListForOfficer(actor, options)
  local startedAt = beginDisputesUITiming(false)
  options = type(options) == "table" and options or {}
  local requestedPageSize = tonumber(options.pageSize)
  local paginated = requestedPageSize and requestedPageSize > 0
  local pageSize = paginated and math.max(1, math.min(100, math.floor(requestedPageSize))) or nil
  local requestedPage = paginated and math.max(1, math.floor(tonumber(options.page) or 1)) or nil
  if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
    local policyStartedAt = beginDisputesUITiming(false)
    local enabled, reason = Dibs.OperationalPolicy.RequireModuleEnabled("requests", options.db)
    recordDisputesUITiming("officer-list-module-policy", policyStartedAt)
    if not enabled then
      recordDisputesUITiming("officer-list-preflight", startedAt)
      return {}, reason
    end
  end
  local authorizationStartedAt = beginDisputesUITiming(false)
  local authorized = isOfficer(actor)
  recordDisputesUITiming("officer-list-authorization", authorizationStartedAt)
  if not authorized then
    recordDisputesUITiming("officer-list-preflight", startedAt)
    return {}, "GUILD_ADMIN_REQUIRED"
  end
  local stateStartedAt = beginDisputesUITiming(false)
  local state = ensureState(options.db)
  recordDisputesUITiming("officer-list-state", stateStartedAt)
  recordDisputesUITiming("officer-list-preflight", startedAt)
  local result = {}
  local tail = paginated and {} or nil
  local totalCount = 0
  local firstIndex = paginated and ((requestedPage - 1) * pageSize + 1) or nil
  local lastIndex = paginated and (firstIndex + pageSize - 1) or nil
  local status = options.status and normalizeStatus(options.status) or nil
  local query = string.lower(trim(options.query))
  startedAt = beginDisputesUITiming(false)
  for _, requestId in ipairs(state.order or {}) do
    local request = state.requests[requestId]
    local filterOk = request and (
      not options.filter
      or options.filter == "all"
      or (options.filter == "due" and ACTIVE_STATUSES[request.status] and tonumber(request.followUpAt) and request.followUpAt <= now())
      or (options.filter == "assigned" and samePlayer(request.assignedTo, Dibs.GetPlayerName and Dibs.GetPlayerName()))
      or (options.filter == "waiting" and request.status == Disputes.STATUSES.NEED_INFORMATION)
      or (options.filter == "resolved" and (request.status == Disputes.STATUSES.RESOLVED or request.status == Disputes.STATUSES.REJECTED or request.status == Disputes.STATUSES.CLOSED))
      or (options.filter == "archived" and request.status == Disputes.STATUSES.ARCHIVED))
    if request and filterOk and request.guildScope == currentScope() and (not status or request.status == status) then
      local matchesQuery = true
      if query ~= "" then
        local evidence = primaryEvidence(request)
        local haystack = string.lower(table.concat({ request.player and request.player.name or "", request.categoryLabel or "", request.status or "", request.note or "", evidence and evidence.item or "" }, " "))
        for _, item in ipairs(request.evidence or {}) do
          haystack = haystack .. " " .. string.lower(table.concat({ tostring(item.item or ""), tostring(item.transactionRef or ""), tostring(item.awardRef or ""), tostring(item.historyRef or "") }, " "))
        end
        for _, reply in ipairs(request.replies or {}) do haystack = haystack .. " " .. string.lower(tostring(reply.boundedText or "")) end
        for _, event in ipairs(request.timeline or {}) do haystack = haystack .. " " .. string.lower(tostring(event.reason or "")) end
        matchesQuery = string.find(haystack, query, 1, true) ~= nil
      end
      if matchesQuery then
        totalCount = totalCount + 1
        if not paginated or (totalCount >= firstIndex and totalCount <= lastIndex) then
          result[#result + 1] = request
        end
        if paginated then tail[((totalCount - 1) % pageSize) + 1] = request end
      end
    end
  end
  recordDisputesUITiming("officer-list-filter-scan", startedAt)
  if not paginated then
    startedAt = beginDisputesUITiming(false)
    for index, request in ipairs(result) do result[index] = Disputes.BuildOfficerView(request) end
    recordDisputesUITiming("officer-list-view-projection", startedAt)
    return result
  end

  local totalPages = math.max(1, math.ceil(totalCount / pageSize))
  local actualPage = math.min(requestedPage, totalPages)
  if actualPage ~= requestedPage then
    result = {}
    local startIndex = math.max(1, ((actualPage - 1) * pageSize) + 1)
    for index = startIndex, totalCount do
      local request = tail[((index - 1) % pageSize) + 1]
      if request then result[#result + 1] = request end
    end
  end
  startedAt = beginDisputesUITiming(false)
  for index, request in ipairs(result) do result[index] = Disputes.BuildOfficerView(request) end
  recordDisputesUITiming("officer-list-view-projection", startedAt)
  return result, nil, totalCount, actualPage
end

function Disputes.ListRequests(actor, options)
  if type(actor) == "table" and options == nil and (actor.actor or actor.status or actor.query or actor.scope) then
    options = actor
    actor = options.actor
  end
  if isOfficer(actor) then return Disputes.ListForOfficer(actor, options) end
  return Disputes.ListForPlayer(actor, options)
end

Disputes.GetPlayerRequests = Disputes.ListForPlayer
Disputes.GetReviewQueue = Disputes.ListForOfficer

---@param requestId string Dispute ID.
---@param replyText string Reply or requested information.
---@param actor string Actor identity.
---@return table|nil reply Stored reply record.
---@return string|nil reasonCode
function Disputes.AddReply(requestId, replyText, actor)
  if Dibs.DeveloperMode and Dibs.DeveloperMode.IsEnabled and Dibs.DeveloperMode.IsEnabled() then return nil, "REQUEST_CONTEXT_ISOLATED" end
  local request, officer = canReadRequest(requestId, actor)
  if not request then return nil, officer end
  if officer then return nil, "PLAYER_REPLY_REQUIRED" end
  if request.status ~= Disputes.STATUSES.NEED_INFORMATION then return nil, "REPLY_NOT_REQUESTED" end
  local value = bounded(replyText, MAX_REPLY_LENGTH)
  if value == "" then return nil, "REPLY_REQUIRED" end
  if not hasAuditCapacity(request) then return nil, "REQUEST_AUDIT_CAPACITY" end
  if request.deliveryAuthority and Dibs.RequestDelivery then
    return Dibs.RequestDelivery.QueueReply(request, value)
  end
  local reply = {
    replyId = Dibs.NewId and Dibs.NewId("reply") or ("reply-" .. tostring(now())),
    requestId = requestId,
    author = "player",
    authorId = localIdentity(),
    boundedText = value,
    createdAt = now(),
  }
  table.insert(request.replies, reply)
  local previous = request.status
  request.status = Disputes.STATUSES.OPEN
  request.question = nil
  audit(request, "player_reply", actor, previous, request.status, "Player replied to the information request.", { replyId = reply.replyId })
  return copy(reply)
end

Disputes.Reply = Disputes.AddReply

local function requireOfficer(requestId, actor)
  if Dibs.DeveloperMode and Dibs.DeveloperMode.IsEnabled and Dibs.DeveloperMode.IsEnabled() then return nil, "REQUEST_CONTEXT_ISOLATED" end
  if Dibs.OperationalPolicy and Dibs.OperationalPolicy.RequireModuleEnabled then
    local enabled, reason = Dibs.OperationalPolicy.RequireModuleEnabled("requests")
    if not enabled then return nil, reason end
  end
  if not isOfficer(actor) then return nil, "GUILD_ADMIN_REQUIRED" end
  local request = ensureState().requests[requestId]
  if not request then return nil, "REQUEST_NOT_FOUND" end
  if request.guildScope ~= currentScope() then return nil, "REQUEST_NOT_FOUND" end
  if not hasAuditCapacity(request) then return nil, "REQUEST_AUDIT_CAPACITY" end
  if request.deliveryAuthority then
    if not Dibs.RequestDelivery then return nil, "CURRENT_COORDINATOR_REQUIRED" end
    local allowed, mutationReason = Dibs.RequestDelivery.CanMutate(request)
    if not allowed then return nil, mutationReason or "CURRENT_COORDINATOR_REQUIRED" end
  end
  return request
end

local function requireReason(options)
  local reason = bounded(options and (options.reason or options.explanation), MAX_REASON_LENGTH)
  return reason ~= "" and reason or nil
end

local function canonicalRequestPlayerName(request)
  local playerName = request and request.player and request.player.name or nil
  if Dibs.Identity and type(Dibs.Identity.ResolveRosterMember) == "function" and playerName then
    local ok, resolved = pcall(Dibs.Identity.ResolveRosterMember, playerName)
    if ok and type(resolved) == "table" and resolved.status == "RESOLVED" then
      return resolved.displayName or playerName
    end
  end
  return playerName
end

local function finishWithoutCorrection(request, action, actor, newStatus, reason, extra)
  local previous = request.status
  request.status = newStatus
  request.resolution = {
    action = action,
    actorId = identity(actor) or localIdentity(),
    createdAt = now(),
    reason = reason,
    changedBalance = false,
  }
  audit(request, action, actor, previous, newStatus, reason, extra)
  return { ok = true, request = copy(request), changedBalance = false }
end

local function correctionDetails(request, action, options)
  options = options or {}
  local evidence = primaryEvidence(request) or {}
  local original = evidence.transactionRef and findTransaction(evidence.transactionRef) or nil
  local amount = tonumber(options.amount or options.delta)
  local ledgerAction = action
  if action == Disputes.ACTIONS.CORRECT_BALANCE then
    if amount == nil then
      if request.category == "missing_debit" then amount = 1; ledgerAction = "ledger.use"
      elseif request.category == "wrong_debit" then amount = 1; ledgerAction = "ledger.refund"
      else return nil, "AMOUNT_REQUIRED" end
    elseif request.category == "missing_debit" and amount ~= 0 then
      ledgerAction = "ledger.use"
    elseif request.category == "wrong_debit" and amount ~= 0 then
      ledgerAction = "ledger.refund"
    else
      ledgerAction = amount < 0 and "ledger.use" or "ledger.refund"
    end
  elseif action == Disputes.ACTIONS.REFUND then
    amount = math.abs(amount or 1); ledgerAction = "ledger.refund"
  elseif action == Disputes.ACTIONS.REVOKE then
    amount = -math.abs(amount or 1); ledgerAction = "ledger.adjust"
  elseif action == Disputes.ACTIONS.ADJUSTMENT then
    if amount == nil or amount == 0 then return nil, "AMOUNT_REQUIRED" end
    ledgerAction = "ledger.adjust"
  elseif action == Disputes.ACTIONS.HISTORICAL_IMPORT then
    if amount == nil or amount == 0 then return nil, "AMOUNT_REQUIRED" end
    ledgerAction = "ledger.adjust"
  else
    return nil, "ACTION_NOT_CORRECTION"
  end
  if ledgerAction == "ledger.use" then amount = math.abs(amount) end
  if ledgerAction == "ledger.refund" then amount = math.abs(amount) end
  -- A wrong-debit correction must reverse a real ledger transaction. Without
  -- this check, a stale or fabricated transaction reference could create a
  -- refund and increase the balance without an auditable debit to reverse.
  if request.category == "wrong_debit" and ledgerAction == "ledger.refund" and not original then
    return nil, "ORIGINAL_TRANSACTION_REQUIRED"
  end
  return {
    amount = amount,
    ledgerAction = ledgerAction,
    evidence = evidence,
    original = original,
  }
end

local function parseItemID(value)
  return tonumber(tostring(value or ""):match("item:(%d+)"))
end

-- Target corrections are deliberately separate from balance corrections.  The
-- original evidence and ledger rows remain immutable; the request records the
-- corrected item/player and, when a linked ledger entry exists, appends a
-- balanced transfer between the old and new player.
local function targetCorrectionDetails(request, options)
  options = options or {}
  local evidence = primaryEvidence(request) or {}
  local original = evidence.transactionRef and findTransaction(evidence.transactionRef) or nil
  local targetPlayer = bounded(options.playerName or options.correctPlayer or options.targetPlayer, 80)
  local targetItem = bounded(options.itemLink or options.itemName or options.item, 180)
  local targetItemID = tonumber(options.itemID or options.itemId or options.correctItemID or options.targetItemID)
  local linkedItemID = parseItemID(targetItem)
  if not targetItemID and tonumber(targetItem) then targetItemID = tonumber(targetItem) end
  if not targetItemID and linkedItemID then targetItemID = linkedItemID end
  if targetItemID and linkedItemID and targetItemID ~= linkedItemID then return nil, "CORRECTION_ITEM_MISMATCH" end
  if targetPlayer == "" then targetPlayer = nil end
  if targetItem == "" then targetItem = nil end
  if not targetPlayer and not targetItemID and not targetItem then return nil, "CORRECTION_TARGET_REQUIRED" end

  local oldPlayer = original and original.playerName or evidence.winner or (request.player and request.player.name)
  local playerChanged = targetPlayer and not samePlayer(targetPlayer, oldPlayer) or false
  local itemChanged = (targetItemID and tonumber(targetItemID) ~= tonumber(evidence.itemID))
    or (targetItem and tostring(targetItem) ~= tostring(evidence.item or ""))
  if not playerChanged and not itemChanged then return nil, "CORRECTION_NO_CHANGE" end

  local amount = original and tonumber(original.amount or original.quantityDelta) or nil
  if amount == 0 then amount = nil end
  return {
    evidence = evidence,
    original = original,
    oldPlayer = oldPlayer,
    targetPlayer = targetPlayer,
    targetItem = targetItem,
    targetItemID = targetItemID,
    playerChanged = playerChanged,
    itemChanged = itemChanged == true,
    transferAmount = playerChanged and amount or nil,
  }
end

local function operationLedgerForTransaction(transaction)
  local transactionId = transaction and transaction.transactionId
  if type(transactionId) ~= "string" or transactionId == "" then return nil end
  local db = Dibs.GetDB and Dibs.GetDB() or {}
  local found
  for ledgerId, ledger in pairs(db.ledgers or {}) do
    if ledger.transactions and ledger.transactions[transactionId] then
      if found and found ~= ledgerId then return nil end
      found = ledgerId
    end
  end
  if not found and db.ledger and db.ledger.transactions and db.ledger.transactions[transactionId] then
    found = "guild-primary"
  end
  return found
end

local function proposedCorrectionResult(request, proposal)
  return {
    ok = true,
    outcome = "PROPOSED",
    proposalId = proposal.proposalId,
    request = copy(request),
    changedBalance = false,
  }
end

local function submitCanonicalDisputeOperation(request, actor, reason, operationType, original, evidenceId, entries)
  if Dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED ~= true or not Dibs.Ledger
    or type(Dibs.Ledger.CommitDisputeOperation) ~= "function"
    or type(Dibs.Ledger.BuildDisputeOperation) ~= "function"
    or not Dibs.Governance or type(Dibs.Governance.CreateDisputeOperationProposal) ~= "function"
    or not Dibs.ProtectedActions or type(Dibs.ProtectedActions.Execute) ~= "function" then
    return nil, "CANONICAL_OPERATION_WRITES_DISABLED"
  end
  local actorSnapshot, actorReason = Dibs.Identity and Dibs.Identity.CreateSnapshot and Dibs.Identity.CreateSnapshot(actor)
  if not actorSnapshot then return nil, actorReason or "PROPOSER_NOT_AUTHORIZED" end
  local ledgerId = original and operationLedgerForTransaction(original) or nil
  if original and not ledgerId then return nil, "LEDGER_NOT_FOUND" end
  if not original then
    ledgerId = request.ledgerId or "guild-primary"
    if not (Dibs.Governance and Dibs.Governance.IsLedgerApproved and Dibs.Governance.IsLedgerApproved(ledgerId)) then
      return nil, "LEDGER_NOT_APPROVED"
    end
  end
  local operation = {
    schemaVersion = 1, operationType = operationType, guildKey = Dibs.GetGuildKey(), ledgerId = ledgerId,
    requestId = request.requestId, requestRevision = tonumber(request.revision),
    evidenceId = evidenceId or false, originalTransactionId = original and original.transactionId or false,
    actor = actorSnapshot, reason = reason, timestamp = now(), signedEntries = entries or {},
  }
  -- Probe the writer's read-only runtime gates before allocating or persisting
  -- any proposal IDs. The scope-only payload is intentionally invalid: the current
  -- writer may reject it at schema validation (UNSUPPORTED_OPERATION_VERSION)
  -- before it reaches the general INVALID_OPERATION validation result.
  local probe = Dibs.Ledger.CommitDisputeOperation({ actor = actor, ledgerId = ledgerId }, { ledgerId = ledgerId })
  if type(probe) ~= "table" or (probe.reasonCode ~= "INVALID_OPERATION"
    and probe.reasonCode ~= "UNSUPPORTED_OPERATION_VERSION") then
    return nil, type(probe) == "table" and probe.reasonCode or "OPERATION_READINESS_UNKNOWN"
  end
  local authority = Dibs.Governance.GetAuthorityState and Dibs.Governance.GetAuthorityState()
  local coordinator = authority and authority.state == "ACTIVE" and authority.coordinator
  local localCoordinator = type(coordinator) == "table"
    and coordinator.memberKey == actorSnapshot.memberKey
  if not localCoordinator then
    if not Dibs.Sync or type(Dibs.Sync.CanRelayDisputeOperationProposal) ~= "function"
      or type(Dibs.Sync.RelayDisputeOperationProposal) ~= "function" then
      return nil, "SYNC_UNAVAILABLE"
    end
    local relayReady, relayReason = Dibs.Sync.CanRelayDisputeOperationProposal()
    if relayReady ~= true then return nil, relayReason or "PROPOSAL_RELAY_UNAVAILABLE" end
  end
  local proposal, proposalReason = Dibs.Governance.CreateDisputeOperationProposal(operation)
  if not proposal then return nil, proposalReason or "OPERATION_PROPOSAL_REJECTED" end
  if proposal.status ~= "PENDING" then
    return nil, proposal.resolutionReason or proposal.status or proposalReason or "OPERATION_PROPOSAL_NOT_PENDING"
  end
  if not localCoordinator then
    if (tonumber(proposal.relayAttempts) or 0) == 0 then
      local sent, relayReason = Dibs.Sync.RelayDisputeOperationProposal(proposal)
      if sent ~= true then return nil, relayReason or "PROPOSAL_RELAY_UNAVAILABLE" end
    end
    return proposedCorrectionResult(request, proposal), nil, proposal
  end
  local result = Dibs.ProtectedActions.Execute("ledger.operation", actor, { proposalId = proposal.proposalId })
  local value = result and result.value
  if not result or result.ok ~= true or (type(value) == "table" and value.accepted == false) then
    if Dibs.Ledger.ClassifyCanonicalRecovery then
      local recovery = Dibs.Ledger.ClassifyCanonicalRecovery(ledgerId)
      if recovery and recovery.classification ~= "VALID" then return nil, "PROJECTION_INCOMPLETE" end
    end
    return nil, (value and value.reasonCode) or (result and (result.reasonCode or result.code or result.diagnostic))
      or "CANONICAL_OPERATION_REJECTED"
  end
  return value, nil, proposal
end

local function operationEntry(operationId, index, transactionId, memberName, seasonId, actionType, delta,
  guildKey, ledgerId, request, evidenceId, originalTransactionId)
  local member = Dibs.Identity and Dibs.Identity.CreateSnapshot and Dibs.Identity.CreateSnapshot(memberName)
  if not member then return nil end
  return {
    operationId = operationId, entryIndex = index, transactionId = transactionId,
    guildKey = guildKey, ledgerId = ledgerId, memberKey = member.memberKey, seasonId = seasonId,
    actionType = actionType, quantityDelta = delta, evidenceId = evidenceId or false,
    originalTransactionId = originalTransactionId or false, requestId = request.requestId,
    requestRevision = request.revision,
  }
end

local function applyTargetCorrection(request, action, actor, options)
  options = type(options) == "table" and options or {}
  if options.confirmed ~= true and options.confirmation ~= true then return nil, "CONFIRMATION_REQUIRED" end
  local reason = requireReason(options)
  if not reason then return nil, "REASON_REQUIRED" end
  if not Dibs.Ledger or type(Dibs.Ledger.IsDisputeOperationTransportEnabled) ~= "function"
    or not Dibs.Ledger.IsDisputeOperationTransportEnabled() then return nil, "FEATURE_DISABLED" end
  local details, detailReason = targetCorrectionDetails(request, options)
  if not details then return nil, detailReason end
  if Dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED ~= true
    or not Dibs.Ledger
    or type(Dibs.Ledger.CommitDisputeOperation) ~= "function" then
    return nil, "FEATURE_DISABLED"
  end

  local key = table.concat({
    request.requestId,
    tostring(request.revision),
    tostring(details.evidence.evidenceId or "unknown"),
    action,
    tostring(details.original and details.original.transactionId or "none"),
    tostring(details.targetPlayer or ""),
    tostring(details.targetItemID or ""),
    tostring(details.targetItem or ""),
  }, "|")
  local state = ensureState()
  local existing = state.corrections[key]
  if existing then
    return {
      ok = true,
      idempotentReplay = true,
      request = copy(request),
      transactions = copy(type(existing) == "table" and existing.transactions or nil),
      changedBalance = type(existing) == "table" and existing.changedBalance == true or false,
    }
  end

  local transactionIds, operationType, entries = {}, "DISPUTE_ATTRIBUTION_RESOLUTION", {}
  local balanceTransfer = details.playerChanged and details.transferAmount and details.oldPlayer and details.targetPlayer
  if balanceTransfer then
    if not details.original or not details.original.seasonId then return nil, "ORIGINAL_TRANSACTION_REQUIRED" end
    local ledgerId = operationLedgerForTransaction(details.original)
    if not ledgerId then return nil, "LEDGER_NOT_FOUND" end
    local originalId = details.original.transactionId
    local evidenceId = details.evidence.evidenceId or false
    local first = operationEntry(nil, nil, nil, details.oldPlayer, details.original.seasonId,
      "DIB_ADMIN_ADJUSTMENT", -details.transferAmount, Dibs.GetGuildKey(), ledgerId, request, evidenceId, originalId)
    local second = operationEntry(nil, nil, nil, details.targetPlayer, details.original.seasonId,
      "DIB_ADMIN_ADJUSTMENT", details.transferAmount, Dibs.GetGuildKey(), ledgerId, request, evidenceId, originalId)
    if not first or not second then return nil, "TARGET_TRANSFER_IDENTITY_REQUIRED" end
    entries, operationType = { first, second }, "DISPUTE_TARGET_TRANSFER"
  end
  local commit, operationReason = submitCanonicalDisputeOperation(request, actor, reason, operationType,
    balanceTransfer and details.original or nil, details.evidence.evidenceId, entries)
  if not commit then return nil, operationReason end
  if commit.outcome == "PROPOSED" then return commit end
  local committedOperation = commit.operation
  for _, entry in ipairs(committedOperation and committedOperation.signedEntries or {}) do
    transactionIds[#transactionIds + 1] = entry.transactionId
  end

  local evidence = details.evidence
  if details.itemChanged then
    evidence.originalItemID = evidence.originalItemID or evidence.itemID
    evidence.originalItem = evidence.originalItem or evidence.item
    if details.targetItemID then evidence.itemID = details.targetItemID end
    if details.targetItem then evidence.item = details.targetItem end
  end
  if details.playerChanged then
    evidence.originalWinner = evidence.originalWinner or evidence.winner
    evidence.winner = details.targetPlayer
  end
  request.targetCorrection = {
    correctedPlayer = details.playerChanged and details.targetPlayer or nil,
    correctedItemID = details.itemChanged and details.targetItemID or nil,
    correctedItem = details.itemChanged and details.targetItem or nil,
    originalPlayer = details.playerChanged and details.oldPlayer or nil,
    originalItemID = details.itemChanged and (evidence.originalItemID or evidence.itemID) or nil,
    originalItem = details.itemChanged and (evidence.originalItem or evidence.item) or nil,
    transactionIds = copy(transactionIds),
  }
  local previous = request.status
  request.status = Disputes.STATUSES.RESOLVED
  request.correctionRevision = tonumber(request.revision)
  if #transactionIds > 0 then request.correctionTransactionId = transactionIds[1] end
  request.resolution = {
    action = action,
    actorId = identity(actor) or localIdentity(),
    createdAt = now(),
    reason = reason,
    changedBalance = #transactionIds > 0,
    transactionIds = copy(transactionIds),
    targetCorrection = copy(request.targetCorrection),
  }
  state.corrections[key] = {
    transactions = copy(transactionIds),
    changedBalance = #transactionIds > 0,
  }
  audit(request, action, actor, previous, request.status, reason, {
    correctedPlayer = request.targetCorrection.correctedPlayer,
    correctedItemID = request.targetCorrection.correctedItemID,
    correctedItem = request.targetCorrection.correctedItem,
    originalPlayer = request.targetCorrection.originalPlayer,
    originalItemID = request.targetCorrection.originalItemID,
    transferTransactions = copy(transactionIds),
  })
  return {
    ok = true,
    request = copy(request),
    transactions = copy(transactionIds),
    changedBalance = #transactionIds > 0,
  }
end

local function applyCorrection(request, action, actor, options)
  options = type(options) == "table" and options or {}
  if options.confirmed ~= true and options.confirmation ~= true then return nil, "CONFIRMATION_REQUIRED" end
  local reason = requireReason(options)
  if not reason then return nil, "REASON_REQUIRED" end
  if not Dibs.Ledger or type(Dibs.Ledger.IsDisputeOperationTransportEnabled) ~= "function"
    or not Dibs.Ledger.IsDisputeOperationTransportEnabled() then return nil, "FEATURE_DISABLED" end
  local details, detailReason = correctionDetails(request, action, options)
  if not details then return nil, detailReason end
  local evidence = details.evidence
  local key = table.concat({
    request.requestId, tostring(request.revision), tostring(evidence.evidenceId or "unknown"),
    action, tostring(details.original and details.original.transactionId or "none"), tostring(details.amount),
  }, "|")
  local state = ensureState()
  local existingId = state.corrections[key]
  if existingId then
    local existing = Dibs.Ledger and Dibs.Ledger.GetTransactions and Dibs.Ledger.GetTransactions(request.seasonId, canonicalRequestPlayerName(request)) or {}
    for _, transaction in ipairs(existing) do
      if transaction.transactionId == existingId then
        return { ok = true, idempotentReplay = true, request = copy(request), transaction = copy(transaction), changedBalance = true }
      end
    end
  end
  if not details.original or not details.original.seasonId then return nil, "ORIGINAL_TRANSACTION_REQUIRED" end
  local member = Dibs.Identity and Dibs.Identity.CreateSnapshot and Dibs.Identity.CreateSnapshot(canonicalRequestPlayerName(request))
  if not member then return nil, "PROPOSER_NOT_AUTHORIZED" end
  local ledgerId = operationLedgerForTransaction(details.original)
  if not ledgerId then return nil, "LEDGER_NOT_FOUND" end
  local actionType, delta
  if details.ledgerAction == "ledger.use" then actionType, delta = "DIB_USED", -math.abs(details.amount)
  elseif details.ledgerAction == "ledger.refund" then actionType, delta = "DIB_REFUNDED", math.abs(details.amount)
  elseif details.ledgerAction == "ledger.adjust" then actionType, delta = "DIB_ADMIN_ADJUSTMENT", details.amount end
  if not actionType or not delta or delta == 0 then return nil, "INVALID_OPERATION" end
  local entry = {
    guildKey = Dibs.GetGuildKey(), ledgerId = ledgerId, memberKey = member.memberKey,
    seasonId = details.original.seasonId, actionType = actionType, quantityDelta = delta,
    evidenceId = evidence.evidenceId or false, originalTransactionId = details.original.transactionId,
    requestId = request.requestId, requestRevision = request.revision,
  }
  local commit, operationReason = submitCanonicalDisputeOperation(request, actor, reason,
    "DISPUTE_BALANCE_CORRECTION", details.original, evidence.evidenceId, { entry })
  if not commit then return nil, operationReason end
  if commit.outcome == "PROPOSED" then return commit end
  local transactionId = commit.operation and commit.operation.signedEntries[1]
    and commit.operation.signedEntries[1].transactionId
  local ledger = Dibs.GetDB().ledgers and Dibs.GetDB().ledgers[ledgerId]
  local transaction = ledger and ledger.transactions and ledger.transactions[transactionId]
  if not transaction then return nil, "PROJECTION_INCOMPLETE" end
  state.corrections[key] = transactionId
  local previous = request.status
  request.status = Disputes.STATUSES.RESOLVED
  request.correctionRevision = tonumber(request.revision)
  request.correctionTransactionId = transactionId
  request.resolution = {
    action = action,
    actorId = identity(actor) or localIdentity(),
    createdAt = now(),
    reason = reason,
    changedBalance = true,
    transactionId = transactionId,
  }
  audit(request, action, actor, previous, request.status, reason, {
    affectedTransaction = transactionId,
    originalTransaction = details.original.transactionId,
    correctionKey = key,
  })
  return { ok = true, request = copy(request), transaction = copy(transaction), changedBalance = true }
end

---@param requestId string Dispute ID.
---@param action string Resolution action.
---@param options table|nil Correction/annotation fields.
---@param actor string Officer actor identity.
---@return table|nil result Resolution result containing the updated dispute.
---@return string|nil reasonCode
-- Side effects: Appends an auditable correction when requested; never edits old transactions.
function Disputes.Resolve(requestId, action, options, actor)
  options = type(options) == "table" and options or {}
  actor = actor or options.actor
  local request, reason = requireOfficer(requestId, actor)
  if not request then return nil, reason end
  if options.expectedRevision and tonumber(options.expectedRevision) ~= (tonumber(request.revision) or 0) then
    return nil, "REQUEST_REVISION_CONFLICT"
  end
  action = string.lower(trim(action)):gsub("[%s%-]+", "_")
  if action == "close" or action == "archive" then
    local explanation = requireReason(options)
    if not explanation then return nil, "REASON_REQUIRED" end
    local allowed = action == "close" and (request.status == Disputes.STATUSES.RESOLVED or request.status == Disputes.STATUSES.REJECTED)
      or action == "archive" and request.status == Disputes.STATUSES.CLOSED
    if not allowed then return nil, "INVALID_REQUEST_TRANSITION" end
    local previous = request.status
    request.status = action == "close" and Disputes.STATUSES.CLOSED or Disputes.STATUSES.ARCHIVED
    audit(request, action, actor, previous, request.status, explanation)
    return { ok = true, request = copy(request), changedBalance = false }
  end
  if request.correctionTransactionId and action == Disputes.ACTIONS.REOPEN then return nil, "REQUEST_ALREADY_RESOLVED" end
  if request.status == Disputes.STATUSES.CLOSED or request.status == Disputes.STATUSES.ARCHIVED then
    if action ~= Disputes.ACTIONS.REOPEN then return nil, "REQUEST_ALREADY_RESOLVED" end
  end
  if request.status == Disputes.STATUSES.RESOLVED or request.status == Disputes.STATUSES.REJECTED then
    if request.correctionTransactionId then
      return nil, "REQUEST_ALREADY_RESOLVED"
    end
    if action ~= Disputes.ACTIONS.REOPEN then return nil, "REQUEST_ALREADY_RESOLVED" end
  end
  if action == Disputes.ACTIONS.CORRECT_BALANCE or action == Disputes.ACTIONS.REFUND
    or action == Disputes.ACTIONS.REVOKE or action == Disputes.ACTIONS.ADJUSTMENT
    or action == Disputes.ACTIONS.HISTORICAL_IMPORT
  then
    return applyCorrection(request, action, actor, options)
  end
  if action == Disputes.ACTIONS.CORRECT_TARGET then
    return applyTargetCorrection(request, action, actor, options)
  end
  if action == Disputes.ACTIONS.NO_CORRECTION then
    local explanation = requireReason(options)
    if not explanation then return nil, "REASON_REQUIRED" end
    local result = finishWithoutCorrection(request, action, actor, Disputes.STATUSES.RESOLVED, explanation)
    result.outcome = "ATTRIBUTION_ONLY"
    return result
  end
  if action == "under_review" then
    local explanation = requireReason(options) or "Officer started review."
    local previous = request.status
    request.status = Disputes.STATUSES.UNDER_REVIEW
    audit(request, action, actor, previous, request.status, explanation)
    return { ok = true, request = copy(request), changedBalance = false }
  end
  if action == Disputes.ACTIONS.ASK_INFORMATION then
    local question = requireReason({ reason = options.question or options.reason })
    if not question then return nil, "QUESTION_REQUIRED" end
    local previous = request.status
    request.status = Disputes.STATUSES.NEED_INFORMATION
    request.question = question
    request.resolution = nil
    audit(request, action, actor, previous, request.status, question)
    return { ok = true, request = copy(request), changedBalance = false }
  end
  if action == Disputes.ACTIONS.DUPLICATE then
    local linked = options.duplicateOf or options.linkedRequestId or options.transactionId
    local explanation = requireReason(options) or "Linked to an existing request or transaction."
    return finishWithoutCorrection(request, action, actor, Disputes.STATUSES.RESOLVED, explanation, { linkedRequestId = linked })
  end
  if action == Disputes.ACTIONS.REJECT then
    local explanation = requireReason(options)
    if not explanation then return nil, "REASON_REQUIRED" end
    return finishWithoutCorrection(request, action, actor, Disputes.STATUSES.REJECTED, explanation)
  end
  if action == Disputes.ACTIONS.REOPEN then
    local explanation = requireReason(options) or "Request reopened for additional review."
    local previous = request.status
    request.status = Disputes.STATUSES.OPEN
    request.resolution = nil
    request.correctionTransactionId = nil
    audit(request, action, actor, previous, request.status, explanation)
    return { ok = true, request = copy(request), changedBalance = false }
  end
  return nil, "UNKNOWN_RESOLUTION_ACTION"
end

function Disputes.BeginReview(requestId, actor)
  return Disputes.Resolve(requestId, "under_review", { reason = "Officer started review." }, actor)
end

function Disputes.AskForInformation(requestId, question, actor)
  return Disputes.Resolve(requestId, Disputes.ACTIONS.ASK_INFORMATION, { question = question }, actor)
end

function Disputes.NoCorrection(requestId, reason, actor)
  return Disputes.Resolve(requestId, Disputes.ACTIONS.NO_CORRECTION, { reason = reason }, actor)
end

function Disputes.CorrectBalance(requestId, options, actor)
  return Disputes.Resolve(requestId, Disputes.ACTIONS.CORRECT_BALANCE, options, actor)
end

function Disputes.CorrectTarget(requestId, options, actor)
  return Disputes.Resolve(requestId, Disputes.ACTIONS.CORRECT_TARGET, options, actor)
end

function Disputes.Reopen(requestId, reason, actor)
  return Disputes.Resolve(requestId, Disputes.ACTIONS.REOPEN, { reason = reason }, actor)
end

function Disputes.UpdateFollowUp(requestId, options, actor)
  options = type(options) == "table" and options or {}
  local request, reason = requireOfficer(requestId, actor)
  if not request then return nil, reason end
  if not ACTIVE_STATUSES[request.status] then return nil, "REQUEST_ALREADY_RESOLVED" end
  if options.expectedRevision and tonumber(options.expectedRevision) ~= (tonumber(request.revision) or 0) then return nil, "REQUEST_REVISION_CONFLICT" end
  local assignee
  if options.assignedTo ~= nil and options.assignedTo ~= "" then
    assignee = Dibs.Identity and Dibs.Identity.ResolveRosterMember(options.assignedTo)
    if not assignee or assignee.status ~= "RESOLVED" or (assignee.role ~= "gm" and assignee.role ~= "officer") then
      return nil, "VERIFIED_OFFICER_REQUIRED"
    end
  end
  local due = options.followUpAt ~= nil and tonumber(options.followUpAt) or nil
  if options.followUpAt ~= nil and (not due or due ~= due or due < 0 or due == math.huge or due ~= math.floor(due)) then return nil, "INVALID_FOLLOWUP" end
  if options.assignedTo ~= nil then request.assignedTo = assignee and assignee.displayName or nil end
  if options.followUpAt ~= nil then request.followUpAt = due > 0 and due or nil end
  audit(request, "follow_up", actor, request.status, request.status, requireReason(options), {
    assignedTo = request.assignedTo, followUpAt = request.followUpAt,
  })
  return { ok = true, request = copy(request), changedBalance = false }
end

function Disputes.AddOfficerReply(requestId, replyText, actor, expectedRevision)
  local request, reason = requireOfficer(requestId, actor)
  if not request then return nil, reason end
  if expectedRevision and tonumber(expectedRevision) ~= (tonumber(request.revision) or 0) then return nil, "REQUEST_REVISION_CONFLICT" end
  if not ACTIVE_STATUSES[request.status] then return nil, "REQUEST_ALREADY_RESOLVED" end
  local value = bounded(replyText, MAX_REPLY_LENGTH)
  if value == "" then return nil, "REPLY_REQUIRED" end
  local reply = { replyId = Dibs.NewId("reply"), requestId = requestId, author = "officer",
    authorId = localIdentity(), boundedText = value, createdAt = now() }
  table.insert(request.replies, reply)
  audit(request, "officer_reply", actor, request.status, request.status, nil, { replyId = reply.replyId })
  return copy(reply)
end

function Disputes.ReceiveSubmission(payload, sender, authority)
  if type(payload) ~= "table" or type(payload.requestId) ~= "string" or #payload.requestId > 128
    or not samePlayer(payload.playerName, sender) then return nil, "PLAYER_SCOPE_REQUIRED" end
  local state = ensureState()
  local existing = state.requests[payload.requestId]
  if existing then
    if existing.guildScope ~= currentScope() then return nil, "REQUEST_NOT_FOUND" end
    if not samePlayer(requestOwner(existing), sender) then return nil, "PLAYER_SCOPE_REQUIRED" end
    if not existing.deliveryAuthority then return nil, "REQUEST_LOCAL_DOSSIER_CHANGED" end
    if existing.deliveryAuthority.memberKey ~= authority.memberKey or existing.deliveryAuthority.epoch ~= authority.epoch then return nil, "REQUEST_AUTHORITY_CHANGED" end
    return existing, "IDEMPOTENT_REPLAY"
  end
  if #state.order >= MAX_REQUESTS then return nil, "REQUEST_CAPACITY" end
  local evidence, reason = Disputes.NormalizeEvidence({ evidence = payload.evidence }, sender)
  if not evidence then return nil, reason end
  local category = normalizeCategory(payload.category)
  local key = duplicateKey(identity(sender), category, evidence[1], payload)
  local duplicate = findActiveByKey(state, key)
  if duplicate then return nil, "DUPLICATE_ACTIVE" end
  local request = {
    requestId = payload.requestId, guildScope = currentScope(), player = { id = identity(sender), name = bounded(sender, 80) },
    category = category, categoryLabel = categoryLabel(category), note = bounded(payload.note, MAX_NOTE_LENGTH),
    evidence = evidence, attachedContext = {}, status = Disputes.STATUSES.OPEN, duplicateKey = key,
    createdAt = now(), lastUpdatedAt = now(), replies = {}, timeline = {}, version = 1,
    deliveryAuthority = copy(authority),
  }
  insertRequest(state, request)
  audit(request, "created", sender, nil, request.status, request.note)
  return request
end

function Disputes.ReceiveReply(requestId, value, replyId, sender, expectedRevision)
  local request = ensureState().requests[requestId]
  if not request or request.guildScope ~= currentScope() or not samePlayer(requestOwner(request), sender) then return nil, "PLAYER_SCOPE_REQUIRED" end
  for _, reply in ipairs(request.replies or {}) do if reply.replyId == replyId then return reply, "IDEMPOTENT_REPLAY" end end
  if tonumber(expectedRevision) ~= (tonumber(request.revision) or 0) then return nil, "REQUEST_REVISION_CONFLICT" end
  if request.status ~= Disputes.STATUSES.NEED_INFORMATION then return nil, "REPLY_NOT_REQUESTED" end
  if not hasAuditCapacity(request) then return nil, "REQUEST_AUDIT_CAPACITY" end
  value = bounded(value, MAX_REPLY_LENGTH)
  if value == "" then return nil, "REPLY_REQUIRED" end
  local reply = { replyId = replyId, author = "player", authorId = identity(sender), boundedText = value, createdAt = now() }
  table.insert(request.replies, reply)
  local previous = request.status
  request.status, request.question = Disputes.STATUSES.OPEN, nil
  audit(request, "player_reply", sender, previous, request.status, nil, { replyId = replyId })
  return copy(reply)
end

function Disputes.BuildSafeView(request)
  request = request or {}
  local context = request.attachedContext or {}
  local evidence = {}
  for _, item in ipairs(request.evidence or {}) do
    table.insert(evidence, {
      evidenceId = item.evidenceId,
      source = item.source,
      itemID = item.itemID,
      item = item.item,
      winner = item.winner and (isLocalIdentity(item.winner) and item.winner or nil) or nil,
      response = item.response,
      status = item.status,
      season = item.season,
      timestamp = item.timestamp,
      confidence = item.confidence,
      unavailableFields = copy(item.unavailableFields),
    })
  end
  local replies = {}
  for _, reply in ipairs(request.replies or {}) do
    table.insert(replies, { replyId = reply.replyId, author = reply.author, boundedText = reply.boundedText, createdAt = reply.createdAt })
  end
  local resolution = request.resolution and {
    action = request.resolution.action,
    reason = request.resolution.reason,
    changedBalance = request.resolution.changedBalance == true,
    createdAt = request.resolution.createdAt,
    targetCorrection = request.resolution.targetCorrection and {
      correctedItemID = request.resolution.targetCorrection.correctedItemID,
      correctedItem = request.resolution.targetCorrection.correctedItem,
      correctedPlayer = isLocalIdentity(request.resolution.targetCorrection.correctedPlayer)
        and request.resolution.targetCorrection.correctedPlayer or nil,
    } or nil,
  } or nil
  return {
    requestId = request.requestId,
    category = request.category,
    categoryLabel = request.categoryLabel,
    status = request.status,
    createdAt = request.createdAt,
    lastUpdatedAt = request.lastUpdatedAt,
    revision = request.revision,
    followUpAt = request.followUpAt,
    delivery = Dibs.RequestDelivery and Dibs.RequestDelivery.GetStatus(request.requestId) or nil,
    note = request.note,
    attachedContext = { source = context.source, itemID = context.itemID, item = context.item,
      seasonId = context.seasonId, timestamp = context.timestamp },
    evidence = evidence,
    question = request.question,
    replies = replies,
    resolution = resolution,
  }
end

function Disputes.BuildOfficerView(request)
  request = request or {}
  local result = copy(request)
  result.officerOnly = true
  result.guildScope = request.guildScope
  result.delivery = Dibs.RequestDelivery and Dibs.RequestDelivery.GetStatus(request.requestId) or nil
  return result
end

---@doc.id officer.audit.timeline
---@doc.category ledger
---@doc.since 0.6.5
---@doc.audience player,officer,gm
---@doc.scope guild
---@doc.audit false
---@doc.help-key UI_HELP_AUDIT_HISTORY
---@doc.label-key DOC_AUDIT_TIMELINE_LABEL
function Disputes.GetTimeline(requestId, actor)
  local request, officer = canReadRequest(requestId, actor)
  if not request then return {}, officer end
  local timeline = {}
  for _, event in ipairs(request.timeline or {}) do
    if officer then
      table.insert(timeline, copy(event))
    else
      table.insert(timeline, {
        eventId = event.eventId,
        action = event.action,
        timestamp = event.timestamp,
        previousStatus = event.previousStatus,
        newStatus = event.newStatus,
        reason = (event.action == "created" or event.action == "player_reply" or event.action == "ask_information") and event.reason or nil,
      })
    end
  end
  return timeline
end

function Disputes.BuildReport(requestId, scope, actor)
  local request, officer = canReadRequest(requestId, actor)
  if not request then return nil, officer end
  scope = scope == "officer" and "officer" or "safe"
  if scope == "officer" and not officer then return nil, "GUILD_ADMIN_REQUIRED" end
  local view = scope == "officer" and Disputes.BuildOfficerView(request) or Disputes.BuildSafeView(request)
  local evidence = view.evidence and view.evidence[1] or {}
  local lines = {
    "Dibs review request " .. tostring(view.requestId),
    "Status: " .. tostring(view.status),
    "Category: " .. tostring(view.categoryLabel or view.category),
    "Created: " .. tostring(view.createdAt),
    "Player: " .. (scope == "officer" and tostring(view.player and view.player.name or "unknown") or "you"),
    "Item: " .. tostring(evidence.item or evidence.itemID or "unavailable"),
    "Source: " .. tostring(evidence.source or "unknown"),
    "Evidence confidence: " .. tostring(evidence.confidence or "unavailable"),
    "Resolution: " .. tostring(view.resolution and view.resolution.reason or "pending"),
  }
  if view.resolution and view.resolution.targetCorrection then
    local target = view.resolution.targetCorrection
    table.insert(lines, "Corrected item: " .. tostring(target.correctedItem or target.correctedItemID or "unchanged"))
    table.insert(lines, "Corrected player: " .. tostring(target.correctedPlayer or "unchanged"))
  end
  if scope == "officer" then
    table.insert(lines, "Timeline events: " .. tostring(#(view.timeline or {})))
  end
  return table.concat(lines, "\n")
end

function Disputes.GetCounts(actor)
  local list, reason = Disputes.ListRequests(actor, {})
  if reason and #list == 0 then return {}, reason end
  local counts = {}
  for _, request in ipairs(list) do counts[request.status] = (counts[request.status] or 0) + 1 end
  return counts
end

function Disputes.IsOfficer(actor)
  return isOfficer(actor)
end
