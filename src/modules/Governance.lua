--[[
Module: Dibs.Governance
Layer: Governance bootstrap
Purpose: Store explicit GM-only governance records before operational policy or
distributed-ledger behavior exists.
Responsibilities: POLICY_UNINITIALIZED state, GM adoption, parent/hash checks,
idempotency, and auditable conflicts.
Non-responsibilities: Operational policy, distributed award commits, ledger
sequencing, and RCLootCouncil integration.
Dependencies: Dibs.Identity current-roster authority boundary and Dibs.GetDB.
SavedVariables: db.governance (additive; schema 1).
]]

local Dibs = _G.Dibs
Dibs.Governance = Dibs.Governance or {}
local Governance = Dibs.Governance

local SCHEMA = 1
local GENESIS_HASH = "GENESIS"
local AUTHORITY_SCHEMA = 1
local MAX_AUTHORITY_AUDIT, MAX_PROPOSALS, MAX_ORPHANS, MAX_RELAY_ATTEMPT_COUNT = 100, 100, 100, 5
local awardProposalGenerations = {}

local function bumpAwardProposalGeneration(proposal)
  local memberKey = type(proposal) == "table" and proposal.playerSnapshot and proposal.playerSnapshot.memberKey
  if type(memberKey) == "string" then
    awardProposalGenerations[memberKey] = (awardProposalGenerations[memberKey] or 0) + 1
  end
end

function Governance.GetAwardProposalGeneration(memberKey)
  return awardProposalGenerations[memberKey] or 0
end

local function rejectSandbox()
  if Dibs.DeveloperSandbox and Dibs.DeveloperSandbox.IsActive and Dibs.DeveloperSandbox.IsActive() then
    return true, "MIXED_PROVIDER_REJECTED"
  end
  return false
end

local function copy(value)
  return Dibs.DeepCopy and Dibs.DeepCopy(value) or value
end

local function sortedKeys(value)
  local keys = {}
  for key in pairs(value or {}) do table.insert(keys, key) end
  table.sort(keys, function(a, b) return type(a) .. ":" .. tostring(a) < type(b) .. ":" .. tostring(b) end)
  return keys
end

local function canonicalText(value, seen)
  local valueType = type(value)
  if valueType ~= "table" then return valueType .. ":" .. tostring(value) end
  seen = seen or {}
  if seen[value] then return "table:<cycle>" end
  seen[value] = true
  local parts = {}
  for _, key in ipairs(sortedKeys(value)) do
    table.insert(parts, canonicalText(key, seen) .. "=" .. canonicalText(value[key], seen))
  end
  seen[value] = nil
  return "table:{" .. table.concat(parts, ",") .. "}"
end

local function contentHash(record)
  local canonical = {
    schema = record.schema,
    recordClass = record.recordClass,
    guildKey = record.guildKey,
    governanceRevision = record.governanceRevision,
    parentRevision = record.parentRevision,
    parentHash = record.parentHash,
    authorNameRealm = record.authorNameRealm,
    authorMemberKey = record.authorMemberKey,
    authorSnapshot = record.authorSnapshot,
    timestamp = record.timestamp,
    audit = record.audit,
    content = record.content,
  }
  local text, total = canonicalText(canonical), 0
  for index = 1, #text do total = (total * 131 + text:byte(index)) % 2147483647 end
  return string.format("G%08x", total)
end

local function authorityHash(kind, value)
  local text, total = canonicalText({ kind = kind, value = value }), 0
  for index = 1, #text do total = (total * 131 + text:byte(index)) % 2147483647 end
  return string.format("A5-%08x", total)
end

local function proposalContent(proposal)
  return {
    schema = proposal.schema, recordClass = proposal.recordClass, proposalId = proposal.proposalId,
    status = proposal.status, guildKey = proposal.guildKey, playerSnapshot = proposal.playerSnapshot,
    type = proposal.type, itemID = proposal.itemID, itemLink = proposal.itemLink, awardRef = proposal.awardRef,
    evidenceId = proposal.evidenceId, source = proposal.source, context = proposal.context,
    amount = proposal.amount, seasonId = proposal.seasonId, rankIndex = proposal.rankIndex, rankName = proposal.rankName,
    actorSnapshot = proposal.actorSnapshot, createdAt = proposal.createdAt, authorityState = proposal.authorityState,
    reconciliation = proposal.reconciliation,
  }
end

local function proposalHashContent(proposal)
  local content = proposalContent(proposal)
  if proposal.reconciliation then content.status = nil end
  return content
end

local function trim(value)
  if type(value) ~= "string" then return nil end
  value = value:match("^%s*(.-)%s*$")
  return value ~= "" and value or nil
end

local function boundedInsert(list, value, maximum)
  table.insert(list, value)
  while #list > maximum do table.remove(list, 1) end
end

local function persistedProposalCount(authority)
  local count = 0
  for _ in pairs(authority.proposals or {}) do count = count + 1 end
  for _ in pairs(authority.disputeOperationProposals or {}) do count = count + 1 end
  return count
end

local function normalizeDisputeOperationIntent(intent)
  if type(intent) ~= "table" or type(intent.signedEntries) ~= "table"
    or type(intent.requestRevision) ~= "number" or intent.requestRevision ~= intent.requestRevision
    or intent.requestRevision == math.huge or intent.requestRevision == -math.huge
    or intent.requestRevision ~= math.floor(intent.requestRevision) or intent.requestRevision < 1
    or type(intent.actor) ~= "table" or type(intent.actor.memberKey) ~= "string"
    or intent.actor.memberKey == "" then
    return nil, "INVALID_OPERATION"
  end
  local normalized = copy(intent)
  normalized.operationId, normalized.payloadHash, normalized.timestamp = nil, nil, nil
  normalized.actor = { memberKey = intent.actor.memberKey }
  local count, maximum = 0, 0
  for index, entry in pairs(normalized.signedEntries) do
    if type(index) ~= "number" or index ~= index or index == math.huge or index == -math.huge
      or index ~= math.floor(index) or index < 1 or type(entry) ~= "table" then
      return nil, "INVALID_OPERATION"
    end
    count = count + 1
    if index > maximum then maximum = index end
    entry.operationId, entry.transactionId, entry.entryIndex = nil, nil, nil
  end
  if count ~= maximum then return nil, "INVALID_OPERATION" end
  return normalized
end

local function disputeOperationProposalContent(proposal)
  return {
    schema = proposal.schema,
    recordClass = proposal.recordClass,
    proposalId = proposal.proposalId,
    intentHash = proposal.intentHash,
    intentContent = proposal.intentContent,
    operation = proposal.operation,
    ledgerEpoch = proposal.ledgerEpoch,
    coordinator = proposal.coordinator,
    createdAt = proposal.createdAt,
  }
end

local function sameDisputeOperationProposal(first, second)
  return type(first) == "table" and type(second) == "table"
    and canonicalText(disputeOperationProposalContent(first))
      == canonicalText(disputeOperationProposalContent(second))
end

local function disputeProposalIdCollision(authority, proposalId)
  return authority.proposals[proposalId] ~= nil
    or authority.disputeOperationProposals[proposalId] ~= nil
end

local function disputeOperationIdentityCollision(authority, operation)
  for _, proposal in pairs(authority.disputeOperationProposals) do
    local existing = type(proposal) == "table" and proposal.operation
    if type(existing) == "table" then
      if existing.operationId == operation.operationId then return "OPERATION_ID_CONFLICT" end
      for _, entry in ipairs(operation.signedEntries or {}) do
        for _, storedEntry in ipairs(existing.signedEntries or {}) do
          if entry.transactionId == storedEntry.transactionId then return "TRANSACTION_ID_CONFLICT" end
        end
      end
    end
  end
  return nil
end

local function defaultState()
  return {
    schema = SCHEMA,
    status = "POLICY_UNINITIALIZED",
    revision = 0,
    hash = GENESIS_HASH,
    records = {},
    auditLog = {},
    conflicts = {},
    aliases = { schema = 1, records = {} },
    approvedLedgers = { ["guild-primary"] = { id = "guild-primary", name = "Primary", approvedAt = 0, approvedBy = "SYSTEM", status = "APPROVED" } },
    future = { coordinator = nil, ledgerEpoch = nil, protocolState = "LEGACY_LOCAL", baseline = nil },
    authority = { schema = AUTHORITY_SCHEMA, state = "LEGACY_LOCAL", proposals = {}, orphanedEvidence = {}, auditLog = {} },
  }
end

local function legacyAuthority()
  return { schema = AUTHORITY_SCHEMA, state = "LEGACY_LOCAL", proposals = {}, orphanedEvidence = {}, auditLog = {} }
end

local function authorityState(state)
  local authority = state.authority
  if type(authority) ~= "table" then authority = legacyAuthority(); state.authority = authority end
  if authority.schema ~= AUTHORITY_SCHEMA then authority = legacyAuthority(); state.authority = authority end
  if authority.state ~= "LEGACY_LOCAL" and authority.state ~= "ACTIVE" and authority.state ~= "HANDOFF_CLOSING"
    and authority.state ~= "COORDINATOR_UNAVAILABLE" and authority.state ~= "RECOVERY_PENDING" then
    authority = legacyAuthority(); state.authority = authority
  end
  if type(authority.proposals) ~= "table" then authority.proposals = {} end
  if type(authority.disputeOperationProposals) ~= "table" then authority.disputeOperationProposals = {} end
  if type(authority.orphanedEvidence) ~= "table" then authority.orphanedEvidence = {} end
  if type(authority.auditLog) ~= "table" then authority.auditLog = {} end
  return authority
end

local function ensureState(dbOverride)
  local db = type(dbOverride) == "table" and dbOverride or Dibs.GetDB()
  if type(db.governance) ~= "table" then db.governance = defaultState() end
  local state = db.governance
  if state.schema ~= SCHEMA then state.schema = SCHEMA end
  if state.status ~= "POLICY_UNINITIALIZED" and state.status ~= "GOVERNANCE_ADOPTED" then state.status = "POLICY_UNINITIALIZED" end
  if type(state.revision) ~= "number" or state.revision < 0 then state.revision = 0 end
  if type(state.hash) ~= "string" or state.hash == "" then state.hash = GENESIS_HASH end
  if type(state.records) ~= "table" then state.records = {} end
  if type(state.auditLog) ~= "table" then state.auditLog = {} end
  if type(state.conflicts) ~= "table" then state.conflicts = {} end
  if type(state.aliases) ~= "table" then state.aliases = { schema = 1, records = {} } end
  if type(state.aliases.records) ~= "table" then state.aliases.records = {} end
  if type(state.approvedLedgers) ~= "table" then state.approvedLedgers = { ["guild-primary"] = { id = "guild-primary", name = "Primary", approvedAt = 0, approvedBy = "SYSTEM", status = "APPROVED" } } end
  if not state.approvedLedgers["guild-primary"] then state.approvedLedgers["guild-primary"] = { id = "guild-primary", name = "Primary", approvedAt = 0, approvedBy = "SYSTEM", status = "APPROVED" } end
  if type(state.future) ~= "table" then state.future = defaultState().future end
  authorityState(state)
  return state
end

-- Compact status readers often run while rendering Officer pages. Reuse the
-- resolved guild state when it already satisfies the same invariants as
-- ensureState; malformed or not-yet-resolved state still follows the normal
-- initialization path.
local function readResolvedState()
  local guildKey = Dibs.GetGuildKey and Dibs.GetGuildKey() or nil
  local db = Dibs.db
  local state = type(db) == "table" and db.governance or nil
  local authority = type(state) == "table" and state.authority or nil
  local validStatus = type(state) == "table"
    and (state.status == "POLICY_UNINITIALIZED" or state.status == "GOVERNANCE_ADOPTED")
  local validAuthority = type(authority) == "table" and authority.schema == AUTHORITY_SCHEMA
    and (authority.state == "LEGACY_LOCAL" or authority.state == "ACTIVE"
      or authority.state == "HANDOFF_CLOSING" or authority.state == "COORDINATOR_UNAVAILABLE"
      or authority.state == "RECOVERY_PENDING")
    and type(authority.proposals) == "table" and type(authority.disputeOperationProposals) == "table"
    and type(authority.orphanedEvidence) == "table"
    and type(authority.auditLog) == "table"
  if guildKey and Dibs.currentGuildKey == guildKey and type(state) == "table"
    and state.schema == SCHEMA and validStatus and type(state.revision) == "number" and state.revision >= 0
    and type(state.hash) == "string" and type(state.records) == "table"
    and type(state.auditLog) == "table" and type(state.conflicts) == "table"
    and type(state.aliases) == "table" and type(state.aliases.records) == "table"
    and type(state.approvedLedgers) == "table" and type(state.approvedLedgers["guild-primary"]) == "table"
    and type(state.future) == "table" and validAuthority then
    return state
  end
  return ensureState()
end

local function isInteger(value)
  return type(value) == "number" and value == math.floor(value)
end

local function snapshot(value)
  if not Dibs.Identity or type(Dibs.Identity.CreateSnapshot) ~= "function" then return nil, "IDENTITY_UNAVAILABLE" end
  local result, reason = Dibs.Identity.CreateSnapshot(value)
  if not result then return nil, reason end
  return { memberKey = result.memberKey, displayName = result.displayName, guidWitness = result.guidWitness }
end

local function closureProjection(closure)
  return { schema = closure.schema, guildKey = closure.guildKey, previousEpoch = closure.previousEpoch,
    coordinator = closure.coordinator, finalSeq = closure.finalSeq, rootHash = closure.rootHash, closedAt = closure.closedAt }
end

local function validClosure(closure)
  if type(closure) ~= "table" or closure.schema ~= AUTHORITY_SCHEMA or closure.guildKey ~= Dibs.GetGuildKey()
    or not isInteger(closure.previousEpoch) or closure.previousEpoch < 1 or not isInteger(closure.finalSeq) or closure.finalSeq < 0
    or type(closure.coordinator) ~= "table" or type(closure.coordinator.memberKey) ~= "string"
    or not trim(closure.rootHash) or type(closure.closedAt) ~= "number" then return nil, "INVALID_PREDECESSOR_CLOSURE" end
  if closure.closureHash ~= authorityHash("CLOSURE", closureProjection(closure)) then return nil, "CLOSURE_HASH_MISMATCH" end
  return true
end

local function approvedBaseline(hash)
  local baseline = Dibs.HistoricalBaseline and Dibs.HistoricalBaseline.GetBaseline and Dibs.HistoricalBaseline.GetBaseline()
  return baseline and baseline.legacyBaselineHash == hash
end

local function authorityContent(value, current)
  if value == nil then return nil end
  if type(value) ~= "table" or value.schema ~= AUTHORITY_SCHEMA or value.state ~= "ACTIVE" then return nil, "INVALID_AUTHORITY_STATE" end
  if not isInteger(value.ledgerEpoch) or value.ledgerEpoch < 1 or type(value.coordinator) ~= "table"
    or type(value.coordinator.memberKey) ~= "string" or type(value.coordinator.displayName) ~= "string"
    or type(value.transition) ~= "table" or type(value.transition.kind) ~= "string" then return nil, "INVALID_AUTHORITY_STATE" end
  local coordinator, coordinatorReason = snapshot(value.coordinator.displayName)
  if not coordinator or coordinator.memberKey ~= value.coordinator.memberKey then return nil, coordinatorReason or "INVALID_COORDINATOR_IDENTITY" end
  local requestedProtocol = value.protocolState or "CUTOVER_PREPARED"
  if requestedProtocol ~= "CUTOVER_PREPARED" and requestedProtocol ~= "V2_ENFORCED" then return nil, "INVALID_PROTOCOL_STATE" end
  local normalized = { schema = AUTHORITY_SCHEMA, state = "ACTIVE", coordinator = coordinator, ledgerEpoch = value.ledgerEpoch,
    transition = copy(value.transition), protocolState = requestedProtocol }
  local kind, prior = normalized.transition.kind, current or legacyAuthority()
  if Dibs.Sync and Dibs.Sync.IsSyncBehind and Dibs.Sync.IsSyncBehind() then
    -- Receiving this next governance record must be able to resolve its own
    -- detail request. Every unrelated gap still prevents an authority change.
    local reasons = Dibs.Sync.GetSyncBehindReasons and Dibs.Sync.GetSyncBehindReasons() or {}
    if #reasons == 0 then return nil, "SYNC_BEHIND" end
    for _, entry in ipairs(reasons) do
      local code = type(entry) == "table" and entry.code or entry
      if code ~= "GOVERNANCE_PARENT_MISSING" and code ~= "AUTHORITY_DETAIL_MISSING" then return nil, "SYNC_BEHIND" end
    end
  end
  if kind == "INITIAL" then
    if prior.state ~= "LEGACY_LOCAL" or not trim(normalized.transition.baselineHash) or not approvedBaseline(normalized.transition.baselineHash) then return nil, "AUTHORITY_BASELINE_REQUIRED" end
  elseif kind == "NORMAL_HANDOFF" then
    local closure, reason = normalized.transition.parentClosure, nil
    if prior.state ~= "HANDOFF_CLOSING" then return nil, "HANDOFF_CLOSURE_REQUIRED" end
    if not closure then return nil, "HANDOFF_CLOSURE_REQUIRED" end
    local valid; valid, reason = validClosure(closure); if not valid then return nil, reason end
    if not prior.predecessorClosure or closure.closureHash ~= prior.predecessorClosure.closureHash then return nil, "CLOSURE_CONFLICT" end
    if closure.previousEpoch ~= prior.ledgerEpoch or closure.coordinator.memberKey ~= prior.coordinator.memberKey
      or normalized.ledgerEpoch ~= prior.ledgerEpoch + 1 or normalized.transition.parentClosureHash ~= closure.closureHash then return nil, "HANDOFF_PARENT_MISMATCH" end
    local canonical = Dibs.Ledger and Dibs.Ledger.GetCanonicalState and Dibs.Ledger.GetCanonicalState("guild-primary")
    if not canonical or tonumber(canonical.epoch) ~= closure.previousEpoch
      or (tonumber(canonical.nextSeq) or 1) - 1 ~= closure.finalSeq or canonical.rootHash ~= closure.rootHash then
      return nil, "SYNC_BEHIND"
    end
    if requestedProtocol == "V2_ENFORCED" and prior.protocolState ~= "V2_ENFORCED" then return nil, "PROTOCOL_CUTOVER_REQUIRED" end
  elseif kind == "FORCED_RECOVERY" then
    if prior.state ~= "RECOVERY_PENDING" or normalized.ledgerEpoch ~= (prior.ledgerEpoch or 0) + 1 then return nil, "RECOVERY_PENDING_REQUIRED" end
    if not trim(normalized.transition.baselineHash) or not approvedBaseline(normalized.transition.baselineHash)
      or type(normalized.transition.recoveryAudit) ~= "table" or not trim(normalized.transition.recoveryAudit.reason) then return nil, "AUTHORITY_BASELINE_REQUIRED" end
  else
    return nil, "INVALID_AUTHORITY_TRANSITION"
  end
  normalized.transitionHash = authorityHash("TRANSITION", normalized)
  if value.transitionHash and value.transitionHash ~= normalized.transitionHash then return nil, "TRANSITION_HASH_MISMATCH" end
  return normalized
end

local function governanceContent(proposal, currentAuthority)
  proposal = proposal or {}
  if type(proposal) ~= "table" then return nil, "INVALID_GOVERNANCE_CONTENT" end
  if proposal.coordinator ~= nil or proposal.ledgerEpoch ~= nil or proposal.baseline ~= nil or proposal.protocolState == "V2_ENFORCED" then return nil, "FUTURE_GOVERNANCE_INACTIVE" end
  local futureInput = proposal.future or {}
  if type(futureInput) ~= "table" then return nil, "INVALID_FUTURE_GOVERNANCE" end
  if futureInput.cutover ~= nil then
    local cutover = futureInput.cutover
    if type(cutover) ~= "table" or cutover.schema ~= AUTHORITY_SCHEMA or cutover.state ~= "V2_ENFORCED" then return nil, "INVALID_CUTOVER" end
    local current = currentAuthority or legacyAuthority()
    local baselineHash = current.transition and current.transition.baselineHash
    if current.state ~= "ACTIVE" or not baselineHash or not approvedBaseline(baselineHash) then return nil, "AUTHORITY_BASELINE_REQUIRED" end
    if Dibs.Sync and Dibs.Sync.IsSyncBehind and Dibs.Sync.IsSyncBehind() then return nil, "SYNC_BEHIND" end
    local writers = cutover.writers or { current.coordinator and current.coordinator.displayName }
    local coordinatorListed = false
    for _, writer in ipairs(writers or {}) do
      local writerSnapshot = snapshot(writer)
      if writerSnapshot and current.coordinator and writerSnapshot.memberKey == current.coordinator.memberKey then coordinatorListed = true end
    end
    if not coordinatorListed then return nil, "WRITER_COMPATIBILITY_REQUIRED" end
    if Dibs.Sync and Dibs.Sync.CanEnforceV2 then
      local compatible, compatibleReason = Dibs.Sync.CanEnforceV2(writers)
      if not compatible then return nil, compatibleReason or "WRITER_COMPATIBILITY_REQUIRED" end
    end
    local authority = copy(current)
    authority.proposals, authority.disputeOperationProposals, authority.orphanedEvidence, authority.auditLog = nil, nil, nil, nil
    authority.protocolState = "V2_ENFORCED"
    return {
      officerAuthorityRule = copy(proposal.officerAuthorityRule or { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 }),
      policyWriterRule = copy(proposal.policyWriterRule or { kind = "GOVERNANCE_ONLY" }),
      future = { coordinator = copy(authority.coordinator), ledgerEpoch = authority.ledgerEpoch, protocolState = "V2_ENFORCED",
        baseline = baselineHash, authority = authority, cutover = { schema = AUTHORITY_SCHEMA, state = "V2_ENFORCED", baselineHash = baselineHash, writers = copy(writers) } },
    }
  end
  if (futureInput.coordinator ~= nil or futureInput.ledgerEpoch ~= nil or futureInput.baseline ~= nil) and futureInput.authority == nil then return nil, "FUTURE_GOVERNANCE_INACTIVE" end
  if futureInput.protocolState == "V2_ENFORCED" and futureInput.authority == nil then return nil, "PROTOCOL_CUTOVER_NOT_AVAILABLE" end
  local authority, authorityReason = authorityContent(futureInput.authority, currentAuthority)
  if futureInput.authority ~= nil and not authority then return nil, authorityReason end
  local future = authority and { coordinator = copy(authority.coordinator), ledgerEpoch = authority.ledgerEpoch,
    protocolState = authority.protocolState, baseline = authority.transition.baselineHash, authority = authority }
    or { coordinator = nil, ledgerEpoch = nil, protocolState = "LEGACY_LOCAL", baseline = nil }
  local officerRule = proposal.officerAuthorityRule or { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 }
  local writerRule = proposal.policyWriterRule or { kind = "GOVERNANCE_ONLY" }
  if type(officerRule) ~= "table" or type(writerRule) ~= "table" then return nil, "INVALID_GOVERNANCE_RULE" end
  return {
    officerAuthorityRule = copy(officerRule),
    policyWriterRule = copy(writerRule),
    future = future,
  }
end

local function currentGMSnapshot(actor)
  if not Dibs.Identity or type(Dibs.Identity.CreateSnapshot) ~= "function" then return nil, "IDENTITY_UNAVAILABLE" end
  local snapshot, reason = Dibs.Identity.CreateSnapshot(actor)
  if not snapshot then return nil, reason end
  local isGM, gmReason = Dibs.Identity.IsCurrentGuildMaster(snapshot)
  if not isGM then return nil, gmReason end
  return snapshot
end

local function createRecord(actor, proposal, revision, parentRevision, parentHash, currentAuthority)
  local snapshot, authorityReason = currentGMSnapshot(actor)
  if not snapshot then return nil, authorityReason end
  local content, contentReason = governanceContent(proposal, currentAuthority)
  if not content then return nil, contentReason end
  local timestamp = Dibs.GetTimestamp and Dibs.GetTimestamp() or time()
  local record = {
    schema = SCHEMA,
    recordClass = "GOVERNANCE",
    guildKey = Dibs.GetGuildKey(),
    governanceRevision = revision,
    parentRevision = parentRevision,
    parentHash = parentHash,
    authorNameRealm = snapshot.displayName,
    authorMemberKey = snapshot.memberKey,
    authorSnapshot = copy(snapshot),
    timestamp = timestamp,
    audit = { action = revision == 1 and "INITIAL_ADOPTION" or "GOVERNANCE_CHANGE", reason = proposal and proposal.reason or nil },
    content = content,
  }
  record.contentHash = contentHash(record)
  return record
end

local function validateRecordShape(record, currentAuthority)
  if type(record) ~= "table" or record.schema ~= SCHEMA or record.recordClass ~= "GOVERNANCE" then return false, "INVALID_GOVERNANCE_RECORD" end
  if record.guildKey ~= Dibs.GetGuildKey() then return false, "GUILD_SCOPE_MISMATCH" end
  if not isInteger(record.governanceRevision) or record.governanceRevision < 1 then return false, "INVALID_GOVERNANCE_REVISION" end
  if not isInteger(record.parentRevision) or type(record.parentHash) ~= "string" or type(record.authorNameRealm) ~= "string" or type(record.authorMemberKey) ~= "string" then return false, "INVALID_GOVERNANCE_PARENT" end
  if type(record.authorSnapshot) ~= "table" or record.authorSnapshot.memberKey ~= record.authorMemberKey then return false, "INVALID_AUTHOR_SNAPSHOT" end
  if type(record.timestamp) ~= "number" or type(record.audit) ~= "table" or type(record.content) ~= "table" then return false, "INVALID_GOVERNANCE_METADATA" end
  local content, reason = governanceContent(record.content, currentAuthority)
  if not content then return false, reason end
  if canonicalText(content) ~= canonicalText(record.content) then return false, "UNSUPPORTED_GOVERNANCE_FIELD" end
  if record.contentHash ~= contentHash(record) then return false, "GOVERNANCE_HASH_MISMATCH" end
  return true
end

function Governance.CalculateContentHash(record)
  return contentHash(record or {})
end

function Governance.GetState()
  return copy(ensureState())
end

-- Compact module-management status. The Officer page needs the current
-- governance identity/hash only; avoid copying the complete audit and
-- authority histories just to decide whether its controls are editable.
function Governance.GetModuleManagementSummary(dbOverride)
  local state = ensureState(dbOverride)
  local record = state.records[tostring(state.revision)]
  local author = type(record) == "table" and record.authorSnapshot or nil
  return {
    status = state.status,
    revision = tonumber(state.revision) or 0,
    hash = state.hash,
    contentHash = type(record) == "table" and record.contentHash or nil,
    authorNameRealm = type(record) == "table" and record.authorNameRealm or nil,
    authorMemberKey = type(record) == "table" and record.authorMemberKey or nil,
    authorDisplayName = type(author) == "table" and author.displayName or nil,
  }
end

-- Read only the revision for snapshot identity without cloning governance,
-- proposal, and audit histories.
function Governance.GetRevisionSummary()
  local state = readResolvedState()
  return { revision = tonumber(state.revision) or 0 }
end

-- Compact read model for the synchronization page. Callers that display only
-- adoption and pending counts should not copy and sort the complete governance
-- and proposal history on every refresh.
function Governance.GetSynchronizationSummary()
  local state = readResolvedState()
  local authority = authorityState(state)
  local pendingAwardProposals = 0
  for _, proposal in pairs(authority.proposals) do
    if type(proposal) == "table" and proposal.status == "PENDING_RECONCILIATION" then
      pendingAwardProposals = pendingAwardProposals + 1
    end
  end
  return { status = state.status, pendingAwardProposals = pendingAwardProposals }
end

-- Compact installation read model. Installation only displays scalar governance
-- and coordinator fields, so avoid deep-copying the complete audit/proposal state.
function Governance.GetInstallationSummary(dbOverride)
  local state = type(dbOverride) == "table" and ensureState(dbOverride) or readResolvedState()
  local authority = authorityState(state)
  local future = state.future or {}
  local coordinator = authority.coordinator
  return {
    status = state.status,
    authorityState = authority.state,
    coordinatorDisplayName = type(coordinator) == "table" and coordinator.displayName or nil,
    coordinatorMemberKey = type(coordinator) == "table" and coordinator.memberKey or nil,
    ledgerEpoch = authority.ledgerEpoch,
    protocolActive = future.protocolState == "V2_ENFORCED",
    protocolState = future.protocolState,
  }
end

function Governance.GetCurrentRecord()
  local state = ensureState()
  return state.records[tostring(state.revision)] and copy(state.records[tostring(state.revision)]) or nil
end

function Governance.CanAdoptInitial(actor)
  local record, reason = Governance.CreateInitialRecord(actor, { reason = "GOVERNANCE_BOOTSTRAP_CHECK" })
  return record ~= nil, reason
end

function Governance.CreateInitialRecord(actor, proposal)
  local blocked, reason = rejectSandbox(); if blocked then return nil, reason end
  local state = ensureState()
  if state.status ~= "POLICY_UNINITIALIZED" or state.revision ~= 0 then return nil, "GOVERNANCE_ALREADY_ADOPTED" end
  return createRecord(actor, proposal, 1, 0, GENESIS_HASH, authorityState(state))
end

function Governance.CreateChangeRecord(actor, proposal)
  local blocked, reason = rejectSandbox(); if blocked then return nil, reason end
  local state = ensureState()
  if state.status ~= "GOVERNANCE_ADOPTED" then return nil, "POLICY_UNINITIALIZED" end
  return createRecord(actor, proposal, state.revision + 1, state.revision, state.hash, authorityState(state))
end

function Governance.ApplyRecord(record, sender)
  local blocked, reason = rejectSandbox(); if blocked then return false, reason end
  local state = ensureState()
  local valid, validationReason = validateRecordShape(record, authorityState(state))
  if not valid then return false, validationReason end
  local senderSnapshot, authorityReason = currentGMSnapshot(sender)
  if not senderSnapshot then return false, authorityReason end
  if senderSnapshot.memberKey ~= record.authorMemberKey then return false, "AUTHOR_SENDER_MISMATCH" end

  if record.governanceRevision == state.revision then
    if record.contentHash == state.hash then return true, "IDEMPOTENT_REPLAY", copy(state.records[tostring(state.revision)]) end
    table.insert(state.conflicts, {
      revision = record.governanceRevision,
      existingHash = state.hash,
      conflictingHash = record.contentHash,
      receivedFrom = senderSnapshot.memberKey,
      receivedAt = Dibs.GetTimestamp and Dibs.GetTimestamp() or time(),
    })
    return false, "GOVERNANCE_CONFLICT"
  end

  if record.governanceRevision ~= state.revision + 1
    or record.parentRevision ~= state.revision
    or record.parentHash ~= state.hash
  then
    return false, "GOVERNANCE_PARENT_MISMATCH"
  end
  if state.status == "POLICY_UNINITIALIZED" and (record.governanceRevision ~= 1 or record.parentRevision ~= 0 or record.parentHash ~= GENESIS_HASH) then
    return false, "GOVERNANCE_PARENT_MISMATCH"
  end

  state.status = "GOVERNANCE_ADOPTED"
  state.revision = record.governanceRevision
  state.hash = record.contentHash
  state.records[tostring(record.governanceRevision)] = copy(record)
  state.future = copy(record.content.future)
  if state.future.protocolState == "V2_ENFORCED" and Dibs.Sync and Dibs.Sync.SetProtocolState then
    Dibs.Sync.SetProtocolState("V2_ENFORCED", true)
  end
  if record.content.future.authority then
    local nextAuthority = copy(record.content.future.authority)
    local previous = authorityState(state)
    nextAuthority.proposals, nextAuthority.disputeOperationProposals = previous.proposals, previous.disputeOperationProposals
    nextAuthority.orphanedEvidence, nextAuthority.auditLog = previous.orphanedEvidence, previous.auditLog
    state.authority = nextAuthority
    boundedInsert(state.authority.auditLog, { action = nextAuthority.transition.kind, transitionHash = nextAuthority.transitionHash,
      governanceRevision = record.governanceRevision, author = copy(record.authorSnapshot), timestamp = record.timestamp }, MAX_AUTHORITY_AUDIT)
  end
  table.insert(state.auditLog, {
    action = record.audit.action,
    revision = record.governanceRevision,
    hash = record.contentHash,
    author = copy(record.authorSnapshot),
    timestamp = record.timestamp,
  })
  return true, "ADOPTED", copy(record)
end

---@doc.id sync.coordinator
---@doc.category governance
---@doc.since 0.6.5
---@doc.audience officer,gm,developer
---@doc.scope guild
---@doc.audit false
---@doc.help-key UI_HELP_COORDINATOR
---@doc.label-key DOC_SYNC_COORDINATOR_LABEL
function Governance.GetAuthorityState(dbOverride)
  return copy(authorityState(ensureState(dbOverride)))
end

-- Hot-path consumers such as ledger digesting need only these scalar fields.
-- Avoid cloning the full authority record, which can contain growing audit and
-- proposal histories, just to inspect the active epoch and handoff root.
function Governance.GetAuthorityDigestState()
  local state = readResolvedState()
  local authority = authorityState(state)
  local transition = authority.transition
  local parentClosure = type(transition) == "table" and transition.parentClosure or nil
  return {
    protocolState = state.future and state.future.protocolState,
    state = authority.state,
    ledgerEpoch = authority.ledgerEpoch,
    transitionKind = type(transition) == "table" and transition.kind or nil,
    transitionRootHash = type(transition) == "table" and transition.baselineHash or nil,
    parentClosureRootHash = type(parentClosure) == "table" and parentClosure.rootHash or nil,
  }
end

function Governance.IsV2Enforced()
  local state = readResolvedState()
  return state.future and state.future.protocolState == "V2_ENFORCED"
end

function Governance.EnableV2(actor, writers)
  return Governance.Change(actor, { reason = "B06_V2_ENFORCED", future = { cutover = { schema = AUTHORITY_SCHEMA, state = "V2_ENFORCED", writers = copy(writers) } } })
end

-- Extracted from ActivateV2 so the installation orchestrator (Dibs.Installation)
-- can bootstrap authority without duplicating this validation.
function Governance.EstablishInitialAuthority(actor, baselineHash)
  local current, currentReason = currentGMSnapshot(actor)
  if not current then return false, currentReason or "CURRENT_GUILD_MASTER_REQUIRED" end
  if type(baselineHash) ~= "string" or baselineHash == "" then return false, "BASELINE_REQUIRED" end
  return Governance.Change(actor, {
    reason = "B06_V2_PREPARE",
    future = { authority = {
      schema = AUTHORITY_SCHEMA, state = "ACTIVE", coordinator = { memberKey = current.memberKey, displayName = current.displayName },
      ledgerEpoch = 1, protocolState = "CUTOVER_PREPARED",
      transition = { kind = "INITIAL", baselineHash = baselineHash },
    } },
  })
end

-- options.acknowledgeIncompleteEvidence must be explicitly supplied by a caller
-- that has shown the GM the actual incomplete/unresolved evidence (P0 fix:
-- this used to hardcode `true` and could silently freeze a known-partial
-- legacy baseline without GM review). It never bypasses per-evidence decision
-- requirements enforced by HistoricalBaseline.FinalizeBaseline/RecordDecision.
function Governance.ActivateV2(actor, options)
  options = type(options) == "table" and options or {}
  local baseline = Dibs.HistoricalBaseline and Dibs.HistoricalBaseline.GetBaseline and Dibs.HistoricalBaseline.GetBaseline()
  if not baseline then
    if not (Dibs.HistoricalBaseline and Dibs.HistoricalBaseline.FinalizeBaseline) then return false, "BASELINE_REQUIRED" end
    local approved, approvalReason = Dibs.HistoricalBaseline.FinalizeBaseline(actor, { acknowledgeIncompleteEvidence = options.acknowledgeIncompleteEvidence == true })
    if not approved then return false, approvalReason or "BASELINE_REQUIRED" end
    baseline = approved
  end
  local authority = Governance.GetAuthorityState()
  if authority.state == "LEGACY_LOCAL" then
    local prepared, prepareReason = Governance.EstablishInitialAuthority(actor, baseline.legacyBaselineHash)
    if not prepared then return false, prepareReason end
    authority = Governance.GetAuthorityState()
  end
  if authority.state ~= "ACTIVE" then return false, "AUTHORITY_ACTIVE_REQUIRED" end
  if Governance.IsV2Enforced() then return true, "V2_ALREADY_ENFORCED" end
  local selectedWriters = type(options.writers) == "table" and options.writers or { authority.coordinator and authority.coordinator.displayName }
  local enabled, enableReason = Governance.EnableV2(actor, selectedWriters)
  if not enabled then return false, enableReason end
  return true, "V2_ENFORCED"
end

function Governance.GetDibUseGate()
  local authority = authorityState(ensureState())
  if authority.state == "COORDINATOR_UNAVAILABLE" or authority.state == "RECOVERY_PENDING" or authority.state == "HANDOFF_CLOSING" then
    return false, authority.state
  end
  return true, authority.state
end

function Governance.BeginHandoff(actor, details)
  local blocked, reason = rejectSandbox(); if blocked then return nil, reason end
  local state, authority = ensureState(), authorityState(ensureState())
  if authority.state ~= "ACTIVE" then return nil, "AUTHORITY_ACTIVE_REQUIRED" end
  local actorSnapshot, snapshotReason = snapshot(actor)
  if not actorSnapshot then return nil, snapshotReason end
  if actorSnapshot.memberKey ~= authority.coordinator.memberKey then return nil, "CURRENT_COORDINATOR_REQUIRED" end
  details = details or {}
  local closure = { schema = AUTHORITY_SCHEMA, guildKey = Dibs.GetGuildKey(), previousEpoch = authority.ledgerEpoch,
    coordinator = copy(authority.coordinator), finalSeq = tonumber(details.finalSeq), rootHash = trim(details.rootHash),
    closedAt = tonumber(details.closedAt) or (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time() }
  if not isInteger(closure.finalSeq) or closure.finalSeq < 0 or not closure.rootHash then return nil, "INVALID_PREDECESSOR_CLOSURE" end
  closure.closureHash = authorityHash("CLOSURE", closureProjection(closure))
  authority.state, authority.predecessorClosure = "HANDOFF_CLOSING", closure
  boundedInsert(authority.auditLog, { action = "HANDOFF_CLOSING", actor = actorSnapshot, closureHash = closure.closureHash, timestamp = closure.closedAt }, MAX_AUTHORITY_AUDIT)
  state.authority = authority
  if Dibs.Sync and Dibs.Sync.SendAuthoritySignal then Dibs.Sync.SendAuthoritySignal() end
  return copy(closure), "HANDOFF_CLOSING"
end

function Governance.EnterRecoveryPending(actor, reason)
  local blocked, blockedReason = rejectSandbox(); if blocked then return nil, blockedReason end
  local authority = authorityState(ensureState())
  if authority.state ~= "ACTIVE" and authority.state ~= "HANDOFF_CLOSING" and authority.state ~= "COORDINATOR_UNAVAILABLE" then return nil, "AUTHORITY_ACTIVE_REQUIRED" end
  local gm, gmReason = currentGMSnapshot(actor); if not gm then return nil, gmReason end
  authority.state = "RECOVERY_PENDING"
  authority.recoveryAudit = { requestedBy = copy(gm), reason = trim(reason) or "predecessor closure unavailable", requestedAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time() }
  boundedInsert(authority.auditLog, { action = "RECOVERY_PENDING", actor = copy(gm), timestamp = authority.recoveryAudit.requestedAt }, MAX_AUTHORITY_AUDIT)
  return copy(authority), "RECOVERY_PENDING"
end

function Governance.MarkCoordinatorUnavailable(actor, reason)
  local blocked, blockedReason = rejectSandbox(); if blocked then return nil, blockedReason end
  local authority = authorityState(ensureState())
  if authority.state ~= "ACTIVE" then return nil, "AUTHORITY_ACTIVE_REQUIRED" end
  local gm, gmReason = currentGMSnapshot(actor); if not gm then return nil, gmReason end
  authority.state = "COORDINATOR_UNAVAILABLE"
  authority.unavailableAudit = { actor = copy(gm), reason = trim(reason) or "coordinator unavailable", timestamp = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time() }
  boundedInsert(authority.auditLog, { action = "COORDINATOR_UNAVAILABLE", actor = copy(gm), timestamp = authority.unavailableAudit.timestamp }, MAX_AUTHORITY_AUDIT)
  return copy(authority), "COORDINATOR_UNAVAILABLE"
end

function Governance.RecordAwardProposal(actor, details)
  local blocked, reason = rejectSandbox(); if blocked then return nil, reason end
  local authority = authorityState(ensureState()); details = details or {}
  local target, targetReason = snapshot(details.playerName or details.memberKey or details.playerKey)
  if not target then return nil, targetReason end
  local actorSnapshot, actorReason = snapshot(actor); if not actorSnapshot then return nil, actorReason end
  local proposalType = trim(details.type) or "AWARD"
  local projection = { guildKey = Dibs.GetGuildKey(), player = target.memberKey, type = proposalType, itemID = tonumber(details.itemID), itemLink = trim(details.itemLink),
    awardRef = trim(details.awardRef), evidenceId = trim(details.evidenceId), source = trim(details.source), context = trim(details.reason),
    amount = tonumber(details.amount), seasonId = trim(tostring(details.seasonId or "")) or nil,
    rankIndex = tonumber(details.rankIndex), rankName = trim(details.rankName), reconciliation = copy(details.reconciliation) }
  if projection.reconciliation and projection.reconciliation.operationKey then
    for _, candidate in pairs(authority.proposals) do
      if candidate.type == "SEASON_ALLOCATION" and candidate.reconciliation
        and candidate.reconciliation.operationKey == projection.reconciliation.operationKey then
        return copy(candidate), "IDEMPOTENT_PROPOSAL"
      end
    end
  end
  local proposalId = trim(details.proposalId) or ("AP5-" .. authorityHash("PROPOSAL", projection))
  local existing = authority.proposals[proposalId]
  if existing then
    if existing.contentHash == authorityHash("PROPOSAL", proposalHashContent(existing)) then return copy(existing), "IDEMPOTENT_PROPOSAL" end
    return nil, "PROPOSAL_ID_CONFLICT"
  end
  local guildLedgerReady, guildLedgerReason = true, nil
  if not trim(details.ledgerId) and Dibs.MultiLedger and Dibs.MultiLedger.RequireGuildActiveLedger then
    guildLedgerReady, guildLedgerReason = Dibs.MultiLedger.RequireGuildActiveLedger()
  end
  if not guildLedgerReady then return nil, guildLedgerReason end
  -- ledgerId scopes pending reservations; it stays outside the proposal hash so
  -- peers on earlier 0.8.x builds still validate relayed proposals.
  local proposalLedgerId = trim(details.ledgerId)
    or (Dibs.MultiLedger and Dibs.MultiLedger.GetActiveLedgerId and Dibs.MultiLedger.GetActiveLedgerId())
    or "guild-primary"
  local proposal = { schema = AUTHORITY_SCHEMA, recordClass = "AWARD_PROPOSAL", proposalId = proposalId, status = "PENDING_RECONCILIATION",
    guildKey = Dibs.GetGuildKey(), playerSnapshot = target, type = projection.type, itemID = projection.itemID, itemLink = projection.itemLink, awardRef = projection.awardRef,
    evidenceId = projection.evidenceId, source = projection.source, context = projection.context,
    amount = projection.amount, seasonId = projection.seasonId, rankIndex = projection.rankIndex, rankName = projection.rankName,
    actorSnapshot = actorSnapshot, reconciliation = projection.reconciliation, ledgerId = proposalLedgerId,
    createdAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time(), authorityState = authority.state }
  proposal.contentHash = authorityHash("PROPOSAL", proposalHashContent(proposal))
  if persistedProposalCount(authority) >= MAX_PROPOSALS then return nil, "PROPOSAL_LIMIT_EXCEEDED" end
  authority.proposals[proposalId] = proposal
  bumpAwardProposalGeneration(proposal)
  boundedInsert(authority.auditLog, { action = "AWARD_PROPOSAL", proposalId = proposalId, timestamp = proposal.createdAt }, MAX_AUTHORITY_AUDIT)
  if Dibs.Sync and Dibs.Sync.AnnounceAwardReservationDigest then Dibs.Sync.AnnounceAwardReservationDigest() end
  -- Relay to the current coordinator so a non-coordinator's award is not
  -- silently stranded (see specs/017-guild-sync-reliability). Best-effort:
  -- failure here leaves the proposal PENDING_RECONCILIATION locally and is
  -- retried by the caller/heartbeat, never blocks local recording.
  if authority.coordinator and authority.coordinator.memberKey ~= actorSnapshot.memberKey then
    proposal.relayStatus, proposal.relayAttempts, proposal.coordinatorMemberKey = "RELAY_PENDING", 0, authority.coordinator.memberKey
    if Dibs.Sync and Dibs.Sync.RelayAwardProposal then Dibs.Sync.RelayAwardProposal(copy(proposal)) end
  end
  return copy(proposal), "PENDING_RECONCILIATION"
end

function Governance.GetRelayPendingProposals()
  local values = {}
  for _, proposal in pairs(authorityState(ensureState()).proposals) do
    if proposal.status == "PENDING_RECONCILIATION" then
      values[#values + 1] = copy(proposal)
    end
  end
  table.sort(values, function(a, b) return a.proposalId < b.proposalId end)
  return values
end

function Governance.NoteProposalRelayAttempt(proposalId, coordinatorMemberKey)
  local authority = authorityState(ensureState())
  local proposal = authority.proposals[proposalId]
  if not proposal or proposal.status ~= "PENDING_RECONCILIATION" then return nil, "PROPOSAL_NOT_PENDING" end
  proposal.relayAttempts = math.min((tonumber(proposal.relayAttempts) or 0) + 1, MAX_RELAY_ATTEMPT_COUNT)
  proposal.relayAttemptAt = time()
  proposal.coordinatorMemberKey = coordinatorMemberKey or proposal.coordinatorMemberKey
  proposal.relayStatus = "RELAY_PENDING"
  return proposal.relayAttempts, proposal.relayStatus
end

function Governance.AckProposalRelay(proposalId)
  local authority = authorityState(ensureState())
  local proposal = authority.proposals[proposalId]
  if not proposal then return false, "PROPOSAL_NOT_FOUND" end
  proposal.relayStatus = "RELAY_ACKED"
  return true
end

function Governance.MarkAwardProposalCommitted(proposalId, commit)
  local proposal = authorityState(ensureState()).proposals[proposalId]
  if not proposal then return false, "PROPOSAL_NOT_FOUND" end
  proposal.status, proposal.relayStatus = "COMMITTED", "COMMITTED"
  bumpAwardProposalGeneration(proposal)
  proposal.commitHash = type(commit) == "table" and commit.commitHash or proposal.commitHash
  proposal.committedAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time()
  if Dibs.Sync and Dibs.Sync.ClearAwardReservation then Dibs.Sync.ClearAwardReservation(proposalId, commit, proposal) end
  return true
end

function Governance.ResolveAwardProposal(proposalId, status, reasonCode)
  if status ~= "STALE" and status ~= "REJECTED" then return false, "INVALID_PROPOSAL_TERMINAL_STATUS" end
  local proposal = authorityState(ensureState()).proposals[proposalId]
  if not proposal then return false, "PROPOSAL_NOT_FOUND" end
  if proposal.status == "COMMITTED" then return false, "PROPOSAL_ALREADY_COMMITTED" end
  if proposal.status == "STALE" or proposal.status == "REJECTED" then
    return proposal.status == status and proposal.resolutionReason == reasonCode, "PROPOSAL_ALREADY_RESOLVED"
  end
  proposal.status, proposal.resolutionReason = status, trim(reasonCode) or "PROPOSAL_REJECTED"
  bumpAwardProposalGeneration(proposal)
  proposal.resolvedAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time()
  boundedInsert(authorityState(ensureState()).auditLog, {
    action = "AWARD_PROPOSAL_" .. status, proposalId = proposalId,
    reasonCode = proposal.resolutionReason, timestamp = proposal.resolvedAt,
  }, MAX_AUTHORITY_AUDIT)
  if Dibs.Sync and Dibs.Sync.ClearAwardReservation then
    Dibs.Sync.ClearAwardReservation(proposalId, nil, proposal)
  end
  if Dibs.Sync and Dibs.Sync.AnnounceAwardReservationDigest then
    Dibs.Sync.AnnounceAwardReservationDigest()
  end
  return true, status
end

---@param proposal table Award proposal payload received from a non-coordinator officer over Sync.
---@param senderDisplayName string|nil Sender's display name, for audit only.
---@return boolean accepted Whether the coordinator accepted (or already held) the proposal.
---@return string reasonCode Outcome reason.
function Governance.ReceiveRelayedProposal(proposal, senderDisplayName)
  if type(proposal) ~= "table" or type(proposal.proposalId) ~= "string" or proposal.proposalId == "" then
    return false, "INVALID_PROPOSAL"
  end
  if proposal.schema ~= AUTHORITY_SCHEMA or proposal.recordClass ~= "AWARD_PROPOSAL" or proposal.status ~= "PENDING_RECONCILIATION"
    or proposal.guildKey ~= Dibs.GetGuildKey() or type(proposal.contentHash) ~= "string"
    or proposal.contentHash ~= authorityHash("PROPOSAL", proposalHashContent(proposal)) then
    return false, "PROPOSAL_HASH_MISMATCH"
  end
  if not Dibs.Identity or type(Dibs.Identity.ResolveRosterMember) ~= "function" then return false, "ROSTER_UNAVAILABLE" end
  local sender = Dibs.Identity.ResolveRosterMember(senderDisplayName)
  if sender.status ~= "RESOLVED" then return false, sender.status end
  if sender.role ~= "gm" and sender.role ~= "officer" then return false, "PROPOSAL_SENDER_AUTHORITY_REQUIRED" end
  if type(proposal.actorSnapshot) ~= "table" or sender.memberKey ~= proposal.actorSnapshot.memberKey then
    return false, "PROPOSAL_SENDER_MISMATCH"
  end
  local authority = authorityState(ensureState())
  local localSnapshot, localReason = snapshot(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
  if not localSnapshot then return false, localReason end
  if not authority.coordinator or authority.coordinator.memberKey ~= localSnapshot.memberKey then
    return false, "CURRENT_COORDINATOR_REQUIRED"
  end
  if authority.proposals[proposal.proposalId] then
    local existing = authority.proposals[proposal.proposalId]
    if existing.contentHash == proposal.contentHash then return true, "IDEMPOTENT_PROPOSAL" end
    return false, "PROPOSAL_ID_CONFLICT"
  end
  if persistedProposalCount(authority) >= MAX_PROPOSALS then return false, "PROPOSAL_LIMIT_EXCEEDED" end
  local stored = copy(proposal)
  stored.status, stored.relayStatus = "PENDING_RECONCILIATION", nil
  if type(stored.ledgerId) ~= "string" or stored.ledgerId == "" or #stored.ledgerId > 64 then stored.ledgerId = nil end
  stored.receivedFrom, stored.receivedAt = trim(senderDisplayName), (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time()
  authority.proposals[proposal.proposalId] = stored
  bumpAwardProposalGeneration(stored)
  boundedInsert(authority.auditLog, { action = "AWARD_PROPOSAL_RELAYED", proposalId = proposal.proposalId, timestamp = stored.receivedAt }, MAX_AUTHORITY_AUDIT)
  return true, "PROPOSAL_ACCEPTED"
end

function Governance.GetPendingCoordinatorProposals()
  local values = {}
  for _, proposal in pairs(authorityState(ensureState()).proposals) do
    if proposal.status == "PENDING_RECONCILIATION" then values[#values + 1] = copy(proposal) end
  end
  table.sort(values, function(a, b) return a.proposalId < b.proposalId end)
  return values
end

function Governance.GetAwardProposals()
  local values = {}; for _, proposal in pairs(authorityState(ensureState()).proposals) do values[#values + 1] = copy(proposal) end
  table.sort(values, function(a, b) return a.proposalId < b.proposalId end); return values
end

-- Store one complete immutable canonical dispute intent before it is handed to
-- the protected writer. Generated identities live here so a retry can never
-- allocate a different operation or transaction ID.
function Governance.CreateDisputeOperationProposal(intent)
  if type(intent) ~= "table" or type(intent.signedEntries) ~= "table" then return nil, "INVALID_OPERATION" end
  local blocked, sandboxReason = rejectSandbox(); if blocked then return nil, sandboxReason end
  local actor = intent.actor
  if type(actor) ~= "table" then return nil, "PROPOSER_NOT_AUTHORIZED" end
  local proposer, identityReason = snapshot(actor.displayName)
  if not proposer or proposer.memberKey ~= actor.memberKey then return nil, identityReason or "PROPOSER_NOT_AUTHORIZED" end
  local rosterMember = Dibs.Identity and Dibs.Identity.ResolveRosterMember and Dibs.Identity.ResolveRosterMember(proposer.displayName)
  if not rosterMember or rosterMember.status ~= "RESOLVED" or (rosterMember.role ~= "gm" and rosterMember.role ~= "officer") then
    return nil, "PROPOSER_NOT_AUTHORIZED"
  end
  local currentProposer = Dibs.Identity and Dibs.Identity.CreateSnapshot
    and Dibs.Identity.CreateSnapshot(Dibs.GetPlayerName and Dibs.GetPlayerName())
  local permission = Dibs.Permissions and Dibs.Permissions.Evaluate
    and Dibs.Permissions.Evaluate("ledger.operation", proposer.displayName)
  if not currentProposer or currentProposer.memberKey ~= proposer.memberKey
    or not permission or permission.allowed ~= true then
    return nil, "PROPOSER_NOT_AUTHORIZED"
  end
  if type(intent.requestId) ~= "string" or intent.requestId == "" then return nil, "INVALID_OPERATION" end
  local authority = authorityState(ensureState())
  local operationProposals = authority.disputeOperationProposals
  local intentContent, intentReason = normalizeDisputeOperationIntent(intent)
  if not intentContent then return nil, intentReason end
  local intentHash = authorityHash("DISPUTE_OPERATION_INTENT", intentContent)
  for _, existing in pairs(operationProposals) do
    local existingOperation = type(existing) == "table" and existing.operation
    if type(existingOperation) == "table" and existingOperation.requestId == intent.requestId
      and existingOperation.requestRevision == intent.requestRevision then
      local existingContent = normalizeDisputeOperationIntent(existing.intentContent)
      if existingContent and canonicalText(existingContent) == canonicalText(intentContent) then
        if existing.status ~= "PENDING" then
          if existing.status == "STALE" and existing.resolutionReason == "STALE_AUTHORITY" then
            return nil, "STALE_AUTHORITY"
          end
          return copy(existing), existing.status
        end
        if existing.ledgerEpoch ~= authority.ledgerEpoch or type(existing.coordinator) ~= "table"
          or type(authority.coordinator) ~= "table"
          or existing.coordinator.memberKey ~= authority.coordinator.memberKey then
          return nil, "STALE_AUTHORITY"
        end
        return copy(existing), "IDEMPOTENT_PROPOSAL"
      end
      if existing.status == "COMMITTED" then return nil, "DISPUTE_REVISION_ALREADY_CORRECTED" end
    end
  end
  if authority.state ~= "ACTIVE" or type(authority.coordinator) ~= "table"
    or not isInteger(authority.ledgerEpoch) or authority.ledgerEpoch < 1 then
    return nil, "COORDINATOR_UNAVAILABLE"
  end
  if persistedProposalCount(authority) >= MAX_PROPOSALS then return nil, "PROPOSAL_LIMIT_EXCEEDED" end
  if type(Dibs.Ledger) ~= "table" or type(Dibs.Ledger.BuildDisputeOperation) ~= "function" then
    return nil, "CANONICAL_OPERATION_UNAVAILABLE"
  end
  local operation = copy(intent)
  operation.schemaVersion = 1
  operation.guildKey = Dibs.GetGuildKey()
  operation.operationId = Dibs.NewId and Dibs.NewId("ledger-operation")
    or ("ledger-operation-" .. tostring(time()) .. "-" .. tostring(math.random(100000, 999999)))
  operation.actor = copy(proposer)
  for index, entry in ipairs(operation.signedEntries) do
    entry.operationId = operation.operationId
    entry.entryIndex = index
    entry.transactionId = Dibs.NewId and Dibs.NewId("ledger-operation-entry")
      or (operation.operationId .. "-entry-" .. tostring(index))
  end
  local built, buildReason = Dibs.Ledger.BuildDisputeOperation(operation)
  if not built then return nil, buildReason or "INVALID_OPERATION" end
  if type(Dibs.Ledger.CheckDisputeOperationReplay) ~= "function" then
    return nil, "CANONICAL_OPERATION_UNAVAILABLE"
  end
  local replay, replayReason = Dibs.Ledger.CheckDisputeOperationReplay(built)
  if type(replay) ~= "table" or replay.status ~= "NEW" then
    return nil, replay and replay.reasonCode or replayReason or "OPERATION_ID_CONFLICT"
  end
  local identityConflict = disputeOperationIdentityCollision(authority, built)
  if identityConflict then return nil, identityConflict end
  local proposalId = Dibs.NewId and Dibs.NewId("ledger-operation-proposal")
    or ("ledger-operation-proposal-" .. tostring(time()) .. "-" .. tostring(math.random(100000, 999999)))
  if disputeProposalIdCollision(authority, proposalId) then return nil, "PROPOSAL_ID_CONFLICT" end
  local proposal = {
    schema = 1, recordClass = "LEDGER_OPERATION_PROPOSAL", proposalId = proposalId,
    intentHash = intentHash, intentContent = intentContent, operation = copy(built),
    ledgerEpoch = authority.ledgerEpoch, coordinator = copy(authority.coordinator),
    status = "PENDING", relayAttempts = 0, createdAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time(),
  }
  operationProposals[proposalId] = proposal
  boundedInsert(authority.auditLog, { action = "DISPUTE_OPERATION_PROPOSED", proposalId = proposalId,
    operationId = built.operationId, timestamp = proposal.createdAt }, MAX_AUTHORITY_AUDIT)
  return copy(proposal), "PENDING"
end

function Governance.GetDisputeOperationProposal(proposalId)
  local proposal = authorityState(ensureState()).disputeOperationProposals[proposalId]
  return type(proposal) == "table" and copy(proposal) or nil
end

function Governance.GetDisputeOperationProposals()
  local values = {}
  for _, proposal in pairs(authorityState(ensureState()).disputeOperationProposals) do values[#values + 1] = copy(proposal) end
  table.sort(values, function(a, b) return a.proposalId < b.proposalId end)
  return values
end

function Governance.IsSameDisputeOperationProposal(first, second)
  return sameDisputeOperationProposal(first, second)
end

function Governance.CanRelayDisputeOperationProposal(proposalId)
  local proposal = authorityState(ensureState()).disputeOperationProposals[proposalId]
  if not proposal or proposal.status ~= "PENDING" then return false, "PROPOSAL_NOT_PENDING" end
  local attempts = proposal.relayAttempts
  if not isInteger(attempts) or attempts < 0 then return false, "RELAY_ATTEMPT_STATE_INVALID" end
  if attempts >= MAX_RELAY_ATTEMPT_COUNT then return false, "RELAY_ATTEMPT_LIMIT_EXCEEDED" end
  return true
end

function Governance.ReceiveDisputeOperationProposal(proposal, sender, senderMemberKey)
  if type(proposal) ~= "table" or proposal.schema ~= 1
    or proposal.recordClass ~= "LEDGER_OPERATION_PROPOSAL"
    or type(proposal.proposalId) ~= "string" or proposal.proposalId == ""
    or #proposal.proposalId > 160 or proposal.status ~= "PENDING"
    or type(proposal.intentHash) ~= "string" or type(proposal.intentContent) ~= "table"
    or type(proposal.operation) ~= "table" or type(proposal.coordinator) ~= "table"
    or type(proposal.coordinator.memberKey) ~= "string"
    or type(proposal.coordinator.displayName) ~= "string"
    or not isInteger(proposal.ledgerEpoch) or proposal.ledgerEpoch < 1
    or type(proposal.createdAt) ~= "number" or proposal.createdAt ~= proposal.createdAt
    or proposal.createdAt == math.huge or proposal.createdAt == -math.huge then
    return false, "INVALID_OPERATION_PROPOSAL"
  end
  local blocked, sandboxReason = rejectSandbox()
  if blocked then return false, sandboxReason end
  local ledger = Dibs.Ledger
  if not ledger or type(ledger.IsDisputeOperationTransportEnabled) ~= "function"
    or ledger.IsDisputeOperationTransportEnabled() ~= true then
    return false, "CANONICAL_DISPUTE_OPERATIONS_DISABLED"
  end

  local identity = Dibs.Identity
  local actualSender = identity and identity.ResolveRosterMember and identity.ResolveRosterMember(sender)
  local senderSnapshot = sender and snapshot(sender)
  local permissionRole = senderSnapshot and Dibs.Permissions and Dibs.Permissions.GetGuildRole
    and Dibs.Permissions.GetGuildRole(senderSnapshot.displayName)
  if not actualSender or actualSender.status ~= "RESOLVED"
    or (actualSender.role ~= "gm" and actualSender.role ~= "officer")
    or permissionRole ~= actualSender.role
    or not senderSnapshot or senderSnapshot.memberKey ~= actualSender.memberKey
    or (senderMemberKey ~= nil and senderMemberKey ~= actualSender.memberKey)
    or type(proposal.operation.actor) ~= "table"
    or proposal.operation.actor.memberKey ~= actualSender.memberKey
    or proposal.operation.actor.displayName ~= senderSnapshot.displayName then
    return false, "PROPOSER_NOT_AUTHORIZED"
  end

  local authority = authorityState(ensureState())
  local localMember = identity and identity.CreateSnapshot
    and identity.CreateSnapshot(Dibs.GetPlayerName and Dibs.GetPlayerName())
  local coordinator = authority.coordinator
  local verifiedCoordinator = type(coordinator) == "table" and identity and identity.ResolveRosterMember
    and identity.ResolveRosterMember(coordinator.displayName)
  if authority.state ~= "ACTIVE" or not localMember or not coordinator
    or coordinator.memberKey ~= localMember.memberKey
    or not verifiedCoordinator or verifiedCoordinator.status ~= "RESOLVED"
    or verifiedCoordinator.memberKey ~= coordinator.memberKey then
    return false, "CURRENT_COORDINATOR_REQUIRED"
  end
  if actualSender.memberKey == coordinator.memberKey
    or proposal.coordinator.memberKey ~= coordinator.memberKey
    or proposal.coordinator.displayName ~= coordinator.displayName
    or proposal.ledgerEpoch ~= authority.ledgerEpoch then
    return false, "STALE_AUTHORITY"
  end

  local operation = proposal.operation
  if operation.guildKey ~= (Dibs.GetGuildKey and Dibs.GetGuildKey())
    or type(operation.ledgerId) ~= "string" or operation.ledgerId == ""
    or not (Governance.IsLedgerApproved and Governance.IsLedgerApproved(operation.ledgerId)) then
    return false, "LEDGER_SCOPE_MISMATCH"
  end
  local normalizedOperation, operationReason = normalizeDisputeOperationIntent(operation)
  local normalizedIntent, intentReason = normalizeDisputeOperationIntent(proposal.intentContent)
  if not normalizedOperation or not normalizedIntent
    or canonicalText(normalizedOperation) ~= canonicalText(normalizedIntent)
    or proposal.intentHash ~= authorityHash("DISPUTE_OPERATION_INTENT", normalizedIntent) then
    return false, operationReason or intentReason or "OPERATION_INTENT_HASH_MISMATCH"
  end
  local operationProposals = authority.disputeOperationProposals
  local existing = operationProposals[proposal.proposalId]
  if existing then
    if sameDisputeOperationProposal(existing, proposal) then return true, "DUPLICATE" end
    return false, "PROPOSAL_ID_CONFLICT"
  end
  local valid, validationReason = false, "CANONICAL_OPERATION_UNAVAILABLE"
  if ledger.ValidateDisputeOperation then valid, validationReason = ledger.ValidateDisputeOperation(operation) end
  if valid ~= true then return false, validationReason or "INVALID_OPERATION" end
  local replay, replayReason = nil, "CANONICAL_OPERATION_UNAVAILABLE"
  if ledger.CheckDisputeOperationReplay then replay, replayReason = ledger.CheckDisputeOperationReplay(operation) end
  if type(replay) ~= "table" or replay.status ~= "NEW" then
    return false, replay and replay.reasonCode or replayReason or "OPERATION_ID_CONFLICT"
  end

  if disputeProposalIdCollision(authority, proposal.proposalId) then return false, "PROPOSAL_ID_CONFLICT" end
  local identityConflict = disputeOperationIdentityCollision(authority, operation)
  if identityConflict then return false, identityConflict end
  if persistedProposalCount(authority) >= MAX_PROPOSALS then return false, "PROPOSAL_LIMIT_EXCEEDED" end

  local stored = copy(proposal)
  stored.relayAttempts = 0
  stored.relayAttemptAt = nil
  stored.relayStatus = nil
  stored.relayContentHash = nil
  stored.relayAcknowledgedAt = nil
  operationProposals[proposal.proposalId] = stored
  return true, "RECEIVED"
end

function Governance.NoteDisputeOperationRelayAttempt(proposalId, contentHash)
  local proposal = authorityState(ensureState()).disputeOperationProposals[proposalId]
  local allowed, allowReason = Governance.CanRelayDisputeOperationProposal(proposalId)
  if not allowed then return nil, allowReason end
  if contentHash ~= nil and (type(contentHash) ~= "string" or contentHash == "") then
    return nil, "INVALID_PROPOSAL_CONTENT_HASH"
  end
  proposal.relayAttempts = proposal.relayAttempts + 1
  proposal.relayAttemptAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time()
  proposal.relayStatus = "SENT"
  if contentHash ~= nil then proposal.relayContentHash = contentHash end
  return proposal.relayAttempts
end

function Governance.RecordDisputeOperationProposalRelayAck(proposalId, result, contentHash)
  if result ~= "RECEIVED" and result ~= "DUPLICATE" and result ~= "REJECTED"
    and result ~= "STALE" and result ~= "INCOMPATIBLE" then
    return false, "INVALID_PROPOSAL_ACK_RESULT"
  end
  if type(contentHash) ~= "string" or contentHash == "" then return false, "INVALID_PROPOSAL_CONTENT_HASH" end
  local proposal = authorityState(ensureState()).disputeOperationProposals[proposalId]
  if not proposal or proposal.status ~= "PENDING" then return false, "PROPOSAL_NOT_PENDING" end
  if proposal.relayContentHash ~= contentHash then return false, "PROPOSAL_ACK_CONTENT_MISMATCH" end
  proposal.relayStatus = result
  proposal.relayAcknowledgedAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time()
  return true, "PROPOSAL_ACK_APPLIED"
end

function Governance.ResolveDisputeOperationProposal(proposalId, status, reasonCode, commit)
  if status ~= "COMMITTED" and status ~= "STALE" and status ~= "REJECTED" then return false, "INVALID_PROPOSAL_STATUS" end
  local proposal = authorityState(ensureState()).disputeOperationProposals[proposalId]
  if not proposal then return false, "PROPOSAL_NOT_FOUND" end
  if proposal.status ~= "PENDING" then
    return proposal.status == status and proposal.resolutionReason == reasonCode, "PROPOSAL_ALREADY_RESOLVED"
  end
  proposal.status, proposal.resolutionReason = status, trim(reasonCode)
  proposal.resolvedAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time()
  if status == "COMMITTED" and type(commit) == "table" then proposal.commitHash = commit.commitHash end
  boundedInsert(authorityState(ensureState()).auditLog, {
    action = "DISPUTE_OPERATION_" .. status, proposalId = proposalId,
    reasonCode = proposal.resolutionReason, timestamp = proposal.resolvedAt,
  }, MAX_AUTHORITY_AUDIT)
  return true, status
end

function Governance.GetOrphanedEvidence()
  local values = {}; for _, evidence in pairs(authorityState(ensureState()).orphanedEvidence) do values[#values + 1] = copy(evidence) end
  table.sort(values, function(a, b) return a.evidenceId < b.evidenceId end); return values
end

function Governance.ClassifyLateEvidence(event)
  local authority = authorityState(ensureState()); event = event or {}
  local identity = trim(event.evidenceId) or trim(event.eventId) or trim(event.transactionId)
  if not identity then return false, "EVIDENCE_ID_REQUIRED" end
  local baselineHash = authority.transition and authority.transition.baselineHash
  local baseline = Dibs.HistoricalBaseline and Dibs.HistoricalBaseline.GetBaseline and Dibs.HistoricalBaseline.GetBaseline()
    if authority.state == "ACTIVE" and authority.transition and authority.transition.kind == "FORCED_RECOVERY"
      and baseline and baseline.legacyBaselineHash == baselineHash then
    for _, evidenceId in ipairs(baseline.includedEvidenceIds or {}) do if evidenceId == identity then return true, "KNOWN_BASELINE_EVIDENCE" end end
    local existing = authority.orphanedEvidence[identity]; if existing then return false, "ORPHANED_EVIDENCE" end
    if (function() local n=0; for _ in pairs(authority.orphanedEvidence) do n=n+1 end; return n end)() >= MAX_ORPHANS then return false, "ORPHAN_LIMIT_EXCEEDED" end
    authority.orphanedEvidence[identity] = { schema = AUTHORITY_SCHEMA, evidenceId = identity, status = "ORPHANED_EVIDENCE", event = copy(event), receivedAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time() }
    return false, "ORPHANED_EVIDENCE"
  end
  if authority.predecessorClosure and tonumber(event.epoch) == authority.predecessorClosure.previousEpoch and tonumber(event.seq) > authority.predecessorClosure.finalSeq then
    return false, "EVENT_BEYOND_CLOSED_FINAL_SEQ"
  end
  return false, "LATE_EVIDENCE_UNVERIFIED"
end

function Governance.ApplyOrphanedEvidence(event, sender)
  local blocked, sandboxReason = rejectSandbox(); if blocked then return false, sandboxReason end
  local senderSnapshot, senderReason = snapshot(sender); if not senderSnapshot then return false, senderReason end
  local accepted, evidenceReason = Governance.ClassifyLateEvidence(event)
  if evidenceReason == "ORPHANED_EVIDENCE" then
    local identity = trim(event and event.evidenceId) or trim(event and event.eventId) or trim(event and event.transactionId)
    local stored = identity and authorityState(ensureState()).orphanedEvidence[identity]
    if stored then stored.receivedFrom = copy(senderSnapshot) end
  end
  return accepted, evidenceReason
end

function Governance.BuildAuthoritySignal()
  local authority = authorityState(ensureState())
  local signal = { schema = AUTHORITY_SCHEMA, guildKey = Dibs.GetGuildKey(), state = authority.state,
    coordinator = copy(authority.coordinator), ledgerEpoch = authority.ledgerEpoch,
    predecessorClosure = copy(authority.predecessorClosure), recoveryAudit = copy(authority.recoveryAudit),
    transitionHash = authority.transitionHash }
  signal.contentHash = authorityHash("SIGNAL", signal)
  return signal
end

function Governance.RecordLedgerApproval(actor, ledgerId, ledgerName)
  local state = ensureState()
  local gm, gmReason = currentGMSnapshot(actor)
  if not gm then return false, gmReason end
  state.approvedLedgers = state.approvedLedgers or {}
  local existing = state.approvedLedgers[ledgerId]
  if existing then
    if existing.status ~= "APPROVED" or existing.name ~= (ledgerName or ledgerId) then
      return false, "LEDGER_APPROVAL_CONFLICT"
    end
    return true, "IDEMPOTENT_REPLAY", copy(existing)
  end
  local approval = {
    id = ledgerId,
    name = ledgerName or ledgerId,
    approvedAt = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time(),
    approvedBy = gm.displayName,
    status = "APPROVED",
  }
  state.approvedLedgers[ledgerId] = {
    id = approval.id,
    name = approval.name,
    approvedAt = approval.approvedAt,
    approvedBy = approval.approvedBy,
    status = approval.status,
  }
  boundedInsert(state.auditLog, {
    action = "LEDGER_APPROVED",
    ledgerId = ledgerId,
    actor = gm.displayName,
    timestamp = approval.approvedAt,
  }, 100)
  return true, nil, copy(approval)
end

function Governance.ApplyLedgerApproval(sender, record)
  if type(record) ~= "table" or type(record.id) ~= "string" or record.id == ""
    or record.status ~= "APPROVED" or type(record.name) ~= "string"
    or type(record.approvedBy) ~= "string" or not isInteger(record.approvedAt) then
    return false, "INVALID_LEDGER_APPROVAL"
  end
  local snapshot, snapshotReason = Dibs.Identity and Dibs.Identity.CreateSnapshot
    and Dibs.Identity.CreateSnapshot(sender)
  if not snapshot then return false, snapshotReason or "IDENTITY_UNAVAILABLE" end
  local isGM, gmReason = Dibs.Identity.IsCurrentGuildMaster(snapshot)
  if not isGM then return false, gmReason or "GUILD_MASTER_REQUIRED" end
  local state = ensureState()
  state.approvedLedgers = state.approvedLedgers or {}
  state.approvedLedgers[record.id] = {
    id = record.id,
    name = record.name,
    approvedAt = record.approvedAt,
    approvedBy = snapshot.displayName,
    status = "APPROVED",
  }
  return true
end

function Governance.PrepareLedgerDeletion(actor, ledgerId, ledgerName)
  local state = ensureState()
  local gm, gmReason = currentGMSnapshot(actor)
  if not gm then return false, gmReason end
  state.ledgerDeletionRequests = state.ledgerDeletionRequests or {}
  local existing = state.ledgerDeletionRequests[ledgerId]
  if existing then return true, "IDEMPOTENT_REPLAY", copy(existing) end
  local request = {
    action = "LEDGER_DELETION_AUTHORIZED",
    ledgerId = ledgerId,
    ledgerName = ledgerName or ledgerId,
    actor = gm.displayName,
    timestamp = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time(),
  }
  state.ledgerDeletionRequests[ledgerId] = copy(request)
  boundedInsert(state.auditLog, copy(request), 100)
  return true, nil, copy(request)
end

function Governance.RecordLedgerDeletion(actor, ledgerId, ledgerName)
  local state = ensureState()
  local gm, gmReason = currentGMSnapshot(actor)
  if not gm then return false, gmReason end
  state.ledgerDeletionRecords = state.ledgerDeletionRecords or {}
  local existing = state.ledgerDeletionRecords[ledgerId]
  if existing then return true, "IDEMPOTENT_REPLAY", copy(existing) end
  local record = {
    action = "LEDGER_DELETED",
    ledgerId = ledgerId,
    ledgerName = ledgerName or ledgerId,
    actor = gm.displayName,
    timestamp = (Dibs.GetTimestamp and Dibs.GetTimestamp()) or time(),
  }
  state.ledgerDeletionRecords[ledgerId] = copy(record)
  boundedInsert(state.auditLog, {
    action = record.action,
    ledgerId = record.ledgerId,
    ledgerName = record.ledgerName,
    actor = record.actor,
    timestamp = record.timestamp,
  }, 100)
  return true, nil, copy(record)
end

function Governance.IsLedgerApproved(ledgerId)
  if not ledgerId or ledgerId == "guild-primary" then return true end
  local state = ensureState()
  return (state.approvedLedgers and state.approvedLedgers[ledgerId] ~= nil)
end

function Governance.GetApprovedLedgers()
  local state = ensureState()
  return copy(state.approvedLedgers or {})
end

function Governance.ApplyAuthoritySignal(signal, sender)
  local blocked, reason = rejectSandbox(); if blocked then return false, reason end
  if type(signal) ~= "table" or signal.schema ~= AUTHORITY_SCHEMA or signal.guildKey ~= Dibs.GetGuildKey()
    or type(signal.contentHash) ~= "string" then return false, "INVALID_AUTHORITY_SIGNAL" end
  local expected = copy(signal); expected.contentHash = nil
  if signal.contentHash ~= authorityHash("SIGNAL", expected) then return false, "AUTHORITY_SIGNAL_HASH_MISMATCH" end
  local senderSnapshot, senderReason = snapshot(sender); if not senderSnapshot then return false, senderReason end
  local authority = authorityState(ensureState())
  if authority.state ~= "LEGACY_LOCAL" and (tonumber(signal.ledgerEpoch) ~= tonumber(authority.ledgerEpoch)
    or not authority.coordinator or type(signal.coordinator) ~= "table" or signal.coordinator.memberKey ~= authority.coordinator.memberKey) then
    return false, "STALE_AUTHORITY_SIGNAL"
  end
  if signal.state == "HANDOFF_CLOSING" then
    local valid, reason = validClosure(signal.predecessorClosure); if not valid then return false, reason end
    if authority.state == "HANDOFF_CLOSING" and authority.predecessorClosure and authority.predecessorClosure.closureHash == signal.predecessorClosure.closureHash then
      return true, "IDEMPOTENT_CLOSURE"
    end
    if authority.state ~= "ACTIVE" or not authority.coordinator or senderSnapshot.memberKey ~= authority.coordinator.memberKey
      or signal.predecessorClosure.coordinator.memberKey ~= authority.coordinator.memberKey then return false, "CURRENT_COORDINATOR_REQUIRED" end
    if authority.predecessorClosure and authority.predecessorClosure.closureHash ~= signal.predecessorClosure.closureHash then return false, "CLOSURE_CONFLICT" end
    authority.state, authority.predecessorClosure = "HANDOFF_CLOSING", copy(signal.predecessorClosure)
    return true, "HANDOFF_CLOSING"
  end
  if signal.state == "COORDINATOR_UNAVAILABLE" or signal.state == "RECOVERY_PENDING" then
    local gm, gmReason = currentGMSnapshot(sender); if not gm then return false, gmReason end
    if authority.state ~= "ACTIVE" and authority.state ~= "HANDOFF_CLOSING" and authority.state ~= "COORDINATOR_UNAVAILABLE" then return false, "AUTHORITY_ACTIVE_REQUIRED" end
    authority.state = signal.state
    authority.recoveryAudit = copy(signal.recoveryAudit)
    return true, signal.state
  end
  return false, "UNSUPPORTED_AUTHORITY_SIGNAL"
end

function Governance.AdoptInitial(actor, proposal)
  local record, reason = Governance.CreateInitialRecord(actor, proposal)
  if not record then return false, reason end
  return Governance.ApplyRecord(record, actor)
end

function Governance.Change(actor, proposal)
  local record, reason = Governance.CreateChangeRecord(actor, proposal)
  if not record then return false, reason end
  return Governance.ApplyRecord(record, actor)
end

return Governance
