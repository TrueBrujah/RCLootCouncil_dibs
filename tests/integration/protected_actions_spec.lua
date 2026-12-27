local loader = require("helpers.load_addon")
local clients = require("helpers.canonical_operation_clients")
local fixtures = require("helpers.dispute_fixtures")
local canonicalWriter = require("helpers.canonical_writer")

local function protectedProposalCase(options)
  options = options or {}
  local world = clients.new()
  local client = world:Load(world.names[1])
  local dibs = client.dibs
  local ledgerId = options.ledgerId or "guild-primary"

  if options.createSecondaryLedger then
    local secondary = assert(dibs.MultiLedger.ProposeLedger(client.name, "T047 secondary ledger"))
    assert_true(secondary.ok, tostring(secondary.reasonCode))
    assert_true(dibs.MultiLedger.ApproveLedger(client.name, secondary.ledgerId).ok)
    ledgerId = secondary.ledgerId
  end

  local seasonId = dibs.GetCurrentSeasonId()
  if options.createSecondaryLedger then
    local grant, grantReason = dibs.Ledger.Grant(
      client.name, 1, "T047 secondary original balance", "test", seasonId, nil, ledgerId)
    assert_not_nil(grant, tostring(grantReason))
  end
  local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(client.name, seasonId, {
    transactionId = "protected-operation-" .. ledgerId .. "-original",
  }), ledgerId))
  local request = assert(dibs.Disputes.CreateReport({
    category = "wrong_item_player",
    transaction = original,
    transactionRef = original.transactionId,
    note = "T047 protected acceptance regression",
  }))
  world:ActivateV2()
  canonicalWriter.enable(dibs)
  local guildKey = dibs.GetGuildKey()
  local evidenceId = request.evidence[1].evidenceId or false
  local intent = {
    schemaVersion = 1,
    guildKey = guildKey,
    ledgerId = ledgerId,
    operationType = "DISPUTE_TARGET_TRANSFER",
    requestId = request.requestId,
    requestRevision = request.revision,
    evidenceId = evidenceId,
    originalTransactionId = original.transactionId,
    actor = assert(dibs.Identity.CreateSnapshot(options.proposerName or client.name)),
    reason = "T047 protected acceptance regression",
    timestamp = 1700000000,
    signedEntries = {},
  }
  for index, name in ipairs({ client.name, world.names[2] }) do
    intent.signedEntries[index] = {
      guildKey = guildKey,
      ledgerId = ledgerId,
      memberKey = assert(dibs.Identity.CreateSnapshot(name)).memberKey,
      seasonId = seasonId,
      actionType = "DIB_ADMIN_ADJUSTMENT",
      quantityDelta = index == 1 and 1 or -1,
      evidenceId = evidenceId,
      originalTransactionId = original.transactionId,
      requestId = request.requestId,
      requestRevision = request.revision,
    }
  end
  local proposal = assert(dibs.Governance.CreateDisputeOperationProposal(intent))
  return {
    world = world,
    client = client,
    dibs = dibs,
    ledgerId = ledgerId,
    original = original,
    request = request,
    intent = intent,
    proposal = proposal,
  }
end

local function accountingState(world, dibs, ledgerIds)
  local db = dibs.GetDB()
  local state = { ledgers = {}, operationStates = clients.DeepCopy(db.disputes.operationStates or {}) }
  for _, ledgerId in ipairs(ledgerIds or { "guild-primary" }) do
    local ledger = db.ledgers[ledgerId] or (ledgerId == "guild-primary" and db.ledger)
    state.ledgers[ledgerId] = {
      transactions = clients.DeepCopy(ledger.transactions or {}),
      playerStates = clients.DeepCopy(ledger.playerStates or {}),
      canonical = clients.DeepCopy(ledger.canonical),
      balances = {},
    }
    for _, name in ipairs(world.names) do
      state.ledgers[ledgerId].balances[name] = dibs.Ledger.GetBalance(
        name, dibs.GetCurrentSeasonId(), ledgerId)
    end
  end
  return state
end

describe("ProtectedActions routing", function()
  it("routes season and rank operations", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local season = dibs.ProtectedActions.Execute("season.create", nil, { name = "A" })
    assert_true(season.ok)
    local rank = dibs.ProtectedActions.Execute("rank.set", nil, { seasonId = season.value.id, rankIndex = 1, allocation = 3 })
    assert_true(rank.ok)
    assert_equal(3, rank.value.allocation)
  end)

  it("rechecks the stored proposer authority at canonical operation acceptance", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local accepted = 0
    local proposerRole = "member"
    local db = dibs.GetDB()
    db.disputes = db.disputes or { requests = {} }
    db.disputes.requests = db.disputes.requests or {}
    db.disputes.requests["request-1"] = {
      requestId = "request-1", revision = 1, status = dibs.Disputes.STATUSES.OPEN,
    }
    dibs.GetDB = function() return db end
    dibs.Ledger.IsDisputeOperationTransportEnabled = function() return true end
    dibs.Permissions.Evaluate = function(actionId)
      return { allowed = actionId == "ledger.operation", actionId = actionId }
    end
    dibs.Identity.ResolveRosterMember = function(name)
      return { status = "RESOLVED", displayName = name, memberKey = "proposer-key", role = proposerRole }
    end
    dibs.GetGuildKey = function() return "guild-key" end
    local coordinatorKey = dibs.Identity.CreateSnapshot(dibs.GetPlayerName()).memberKey
    dibs.Governance.GetAuthorityState = function()
      return { state = "ACTIVE", ledgerEpoch = 7, coordinator = { memberKey = coordinatorKey } }
    end
    dibs.Governance.GetDisputeOperationProposal = function()
      return {
        schema = 1, recordClass = "LEDGER_OPERATION_PROPOSAL",
        proposalId = "proposal-1", status = "PENDING",
        ledgerEpoch = 7, coordinator = { memberKey = coordinatorKey },
        operation = {
          guildKey = "guild-key", ledgerId = "guild-primary", requestId = "request-1",
          requestRevision = 1, operationId = "operation-1",
          actor = { displayName = "Officer", memberKey = "proposer-key" },
        },
      }
    end
    dibs.Governance.ResolveDisputeOperationProposal = function() return true end
    dibs.Ledger.ValidateDisputeOperation = function() return true end
    dibs.Ledger.CommitDisputeOperation = function() accepted = accepted + 1; return { accepted = true, value = {} } end

    local refused = dibs.ProtectedActions.Execute("ledger.operation", nil, { proposalId = "proposal-1" })
    assert_false(refused.ok)
    assert_equal("PROPOSER_NOT_AUTHORIZED", refused.reasonCode)
    assert_equal(0, accepted, "revoked proposer must not reach canonical commit")

    proposerRole = "officer"
    local allowed = dibs.ProtectedActions.Execute("ledger.operation", nil, { proposalId = "proposal-1" })
    assert_true(allowed.ok, tostring(allowed.reasonCode))
    assert_equal(1, accepted)
  end)

  it("refuses canonical acceptance after the dispute is no longer correctable", function()
    local world = clients.new()
    local client = world:Load("Coordinator-Realm")
    local dibs = client.dibs
    local seasonId = dibs.GetCurrentSeasonId()
    local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(client.name, seasonId, {
      transactionId = "protected-operation-terminal-original",
    }), "guild-primary"))
    local request = assert(dibs.Disputes.CreateReport({
      category = "wrong_item_player",
      transactionRef = original.transactionId,
      note = "Protected operation terminal-state regression",
    }))
    world:ActivateV2()
    canonicalWriter.enable(dibs)

    local evidenceId = request.evidence[1].evidenceId or false
    local guildKey = dibs.GetGuildKey()
    local proposal = assert(dibs.Governance.CreateDisputeOperationProposal({
      schemaVersion = 1,
      guildKey = guildKey,
      ledgerId = "guild-primary",
      operationType = "DISPUTE_BALANCE_CORRECTION",
      requestId = request.requestId,
      requestRevision = request.revision,
      evidenceId = evidenceId,
      originalTransactionId = original.transactionId,
      actor = assert(dibs.Identity.CreateSnapshot(client.name)),
      reason = "Protected operation terminal-state regression",
      timestamp = 1700000000,
      signedEntries = {
        {
          guildKey = guildKey,
          ledgerId = "guild-primary",
          memberKey = original.memberKey,
          seasonId = seasonId,
          actionType = "DIB_ADMIN_ADJUSTMENT",
          quantityDelta = 1,
          evidenceId = evidenceId,
          originalTransactionId = original.transactionId,
          requestId = request.requestId,
          requestRevision = request.revision,
        },
      },
    }))
    dibs.GetDB().disputes.requests[request.requestId].status = dibs.Disputes.STATUSES.REJECTED

    local before = clients.DeepCopy(dibs.GetDB())
    local result = dibs.ProtectedActions.Execute("ledger.operation", nil, { proposalId = proposal.proposalId })

    assert_false(result.ok)
    assert_equal("DISPUTE_NOT_CORRECTABLE", result.reasonCode)
    assert_true(clients.DeepEqual(before, dibs.GetDB()), "terminal dispute accepted an accounting mutation")
  end)

  it("revalidates proposer authority at acceptance with no accounting effect", function()
    local case = protectedProposalCase()
    local originalResolve = case.dibs.Identity.ResolveRosterMember
    case.dibs.Identity.ResolveRosterMember = function(name)
      local member = originalResolve(name)
      if member and member.memberKey == case.proposal.operation.actor.memberKey then
        return {
          status = member.status,
          displayName = member.displayName,
          memberKey = member.memberKey,
          role = "player",
        }
      end
      return member
    end
    local before = accountingState(case.world, case.dibs)

    local result = case.dibs.ProtectedActions.Execute(
      "ledger.operation", nil, { proposalId = case.proposal.proposalId })

    assert_false(result.ok)
    assert_equal("PROPOSER_NOT_AUTHORIZED", result.reasonCode)
    assert_true(clients.DeepEqual(before, accountingState(case.world, case.dibs)),
      "a revoked proposer caused an accounting effect")
  end)

  it("revalidates the current coordinator at acceptance with no accounting effect", function()
    local case = protectedProposalCase()
    local authority = case.dibs.GetDB().governance.authority
    authority.coordinator = assert(case.dibs.Identity.CreateSnapshot("Officer-Realm"))
    local before = accountingState(case.world, case.dibs)

    local result = case.dibs.ProtectedActions.Execute(
      "ledger.operation", nil, { proposalId = case.proposal.proposalId })

    assert_false(result.ok)
    assert_equal("STALE_AUTHORITY", result.reasonCode)
    assert_true(clients.DeepEqual(before, accountingState(case.world, case.dibs)),
      "a proposal from a previous coordinator caused an accounting effect")
  end)

  it("revalidates the original transaction and approved ledger at acceptance", function()
    local cases = {
      { mode = "missing-original", reasonCode = "ORIGINAL_TRANSACTION_MISSING" },
      { mode = "archived-ledger", reasonCode = "INVALID_OPERATION" },
    }
    for _, testCase in ipairs(cases) do
      local mode = testCase.mode
      local case = protectedProposalCase({ createSecondaryLedger = mode == "archived-ledger" })
      if mode == "missing-original" then
        case.dibs.GetDB().ledgers[case.ledgerId].transactions[case.original.transactionId] = nil
      else
        assert_true(case.dibs.MultiLedger.SetActiveLedger("guild-primary"))
        assert_true(case.dibs.MultiLedger.ArchiveLedger(case.client.name, case.ledgerId).ok)
      end
      local before = accountingState(case.world, case.dibs, { "guild-primary", case.ledgerId })

      local result = case.dibs.ProtectedActions.Execute(
        "ledger.operation", nil, { proposalId = case.proposal.proposalId })

      assert_false(result.ok, mode .. " proposal was accepted")
      assert_equal(testCase.reasonCode, result.reasonCode, mode .. " was rejected for an unrelated reason")
      assert_true(clients.DeepEqual(before,
        accountingState(case.world, case.dibs, { "guild-primary", case.ledgerId })),
        mode .. " rejection changed accounting state")
    end
  end)

  it("revalidates dispute revision at acceptance with no accounting effect", function()
    local case = protectedProposalCase()
    local reviewed = assert(case.dibs.Disputes.BeginReview(case.request.requestId, case.client.name))
    assert_true(reviewed.ok)
    local before = accountingState(case.world, case.dibs)

    local result = case.dibs.ProtectedActions.Execute(
      "ledger.operation", nil, { proposalId = case.proposal.proposalId })

    assert_false(result.ok)
    assert_equal("STALE_DISPUTE_REVISION", result.reasonCode)
    assert_true(clients.DeepEqual(before, accountingState(case.world, case.dibs)),
      "a stale dispute revision caused an accounting effect")
  end)

  it("refuses disabled canonical operations and unauthorized callers without accounting effects", function()
    local disabled = protectedProposalCase()
    disabled.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = false
    local before = accountingState(disabled.world, disabled.dibs)
    local disabledResult = disabled.dibs.ProtectedActions.Execute(
      "ledger.operation", nil, { proposalId = disabled.proposal.proposalId })
    assert_false(disabledResult.ok)
    assert_equal("FEATURE_DISABLED", disabledResult.reasonCode)
    assert_true(clients.DeepEqual(before, accountingState(disabled.world, disabled.dibs)),
      "disabled canonical operations changed accounting state")

    local unauthorized = protectedProposalCase()
    before = accountingState(unauthorized.world, unauthorized.dibs)
    local unauthorizedResult = unauthorized.dibs.ProtectedActions.Execute(
      "ledger.operation", unauthorized.world.names[2], { proposalId = unauthorized.proposal.proposalId })
    assert_false(unauthorizedResult.ok)
    assert_false(unauthorizedResult.decision.allowed)
    assert_true(clients.DeepEqual(before, accountingState(unauthorized.world, unauthorized.dibs)),
      "an unauthorized caller changed accounting state")
  end)
end)
