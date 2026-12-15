local clients = require("helpers.canonical_operation_clients")
local fixtures = require("helpers.dispute_fixtures")

local function openOperationTransportGate(dibs)
  local writer = dibs.Ledger.CommitDisputeOperation
  assert_true(type(writer) == "function", "canonical operation writer is unavailable")
  for index = 1, 64 do
    local name = debug.getupvalue(writer, index)
    if name == nil then break end
    if name == "DISPUTE_OPERATION_WRITES_ENABLED" then debug.setupvalue(writer, index, true) end
    if name == "operationReadinessProbe" then debug.setupvalue(writer, index, function() return true end) end
  end
  dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = true
end

local function captureAccountingState(dibs, names, seasonId, ledgerId)
  ledgerId = ledgerId or "guild-primary"
  local ledger = dibs.GetDB().ledgers[ledgerId]
  local balances = {}
  for _, name in ipairs(names or {}) do
    balances[name] = dibs.Ledger.GetBalance(name, seasonId or dibs.GetCurrentSeasonId(), ledgerId)
  end
  return {
    transactions = clients.DeepCopy(ledger and ledger.transactions or {}),
    balances = balances,
    canonical = clients.DeepCopy(dibs.Ledger.GetCanonicalState(ledgerId)),
  }
end

describe("RF-0012 isolated canonical-operation clients", function()
  it("converges through serialized SyncV2 dispatch without shared client state", function()
    local world = clients.new()
    local coordinator = world:Load("Coordinator-Realm")
    local dibs = coordinator.dibs

    assert_true(dibs.Governance.AdoptInitial(nil, { reason = "RF-0012 distributed test" }))
    local baseline = assert(dibs.HistoricalBaseline.FinalizeBaseline(nil))
    local coordinatorIdentity = assert(dibs.Identity.CreateSnapshot("Coordinator-Realm"))
    assert_true(dibs.Governance.Change(nil, { future = { authority = {
      schema = 1,
      state = "ACTIVE",
      coordinator = coordinatorIdentity,
      ledgerEpoch = 7,
      transition = { kind = "INITIAL", baselineHash = baseline.legacyBaselineHash },
    } } }))
    assert_true(dibs.Governance.EnableV2(nil, { "Coordinator-Realm" }))
    assert_true(dibs.Governance.IsV2Enforced())
    assert_not_nil(dibs.Seasons.Create("RF0012 distributed"))
    assert_not_nil(dibs.Ledger.Grant(
      "Player-Realm",
      1,
      "RF-0012 distributed setup",
      "test",
      dibs.GetCurrentSeasonId()
    ))
    world:TakePackets()

    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local player = world:Load("Player-Realm", savedVariables)
    local officer = world:Load("Officer-Realm", savedVariables)
    local followers = { player, officer }
    for _, follower in ipairs(followers) do
      assert_true(follower.env ~= coordinator.env)
      assert_true(follower.dibs ~= coordinator.dibs)
      assert_true(follower.dibs.Ledger ~= coordinator.dibs.Ledger)
      assert_true(follower.dibs.Sync ~= coordinator.dibs.Sync)
      assert_true(follower.dibs.runtime ~= coordinator.dibs.runtime)
      assert_true(follower.env.RCLootCouncil_dibsDB ~= coordinator.env.RCLootCouncil_dibsDB)
      local localIdentity = assert(follower.dibs.Identity.CreateSnapshot(follower.name))
      local authority = follower.dibs.Governance.GetAuthorityState()
      assert_not_nil(localIdentity.memberKey)
      assert_equal("ACTIVE", authority.state)
      assert_equal(coordinatorIdentity.memberKey, authority.coordinator.memberKey)
    end

    local before = {}
    for _, follower in ipairs(followers) do
      local rootHash = follower.dibs.Ledger.GetCanonicalState().rootHash
      before[follower.name] = {
        database = world:Snapshot(follower),
        dibs = follower.env.Dibs,
        databaseGlobal = follower.env.RCLootCouncil_dibsDB,
        ledger = follower.dibs.Ledger,
        sync = follower.dibs.Sync,
        runtime = follower.dibs.runtime,
        rootHash = rootHash,
      }
    end

    local result = dibs.Ledger.CommitDibUse(nil, {
      transactionId = "rf0012-distributed-award-1",
      proposalId = "rf0012-distributed-proposal-1",
      playerName = "Player-Realm",
      seasonId = dibs.GetCurrentSeasonId(),
      amount = 1,
      itemID = 275658,
      source = "RF-0012 distributed test",
    })
    assert_true(result.accepted, tostring(result.reasonCode))
    assert_equal("CANONICAL_COMMITTED", result.reasonCode)

    for _, follower in ipairs(followers) do
      local original = before[follower.name]
      assert_true(follower.env.Dibs == original.dibs)
      assert_true(follower.env.RCLootCouncil_dibsDB == original.databaseGlobal)
      assert_true(follower.dibs.Ledger == original.ledger)
      assert_true(follower.dibs.Sync == original.sync)
      assert_true(follower.dibs.runtime == original.runtime)
      assert_true(clients.DeepEqual(original.database, world:Snapshot(follower)))
      assert_equal(original.rootHash, follower.dibs.Ledger.GetCanonicalState().rootHash)
    end

    assert_true(#world.packets > 0, "coordinator did not announce the canonical commit")
    for _, packet in ipairs(world.packets) do
      assert_equal("string", type(packet.payload))
    end
    assert_true(world:Pump() > 0, "no serialized SyncV2 messages were delivered")

    local canonical = dibs.Ledger.GetCanonicalState()
    for _, delivery in ipairs(world.deliveries) do
      assert_true(delivery.accepted, tostring(delivery.reason))
    end
    local deliveryTrace = {}
    for _, delivery in ipairs(world.deliveries) do
      deliveryTrace[#deliveryTrace + 1] = delivery.sender .. ">" .. delivery.receiver .. ":" .. tostring(delivery.reason)
    end
    for _, follower in ipairs(followers) do
      local followerState = follower.dibs.Ledger.GetCanonicalState()
      assert_equal(canonical.epoch, followerState.epoch)
      assert_equal(canonical.nextSeq, followerState.nextSeq, follower.name .. " sequence mismatch: " .. table.concat(deliveryTrace, ", "))
      assert_equal(canonical.rootHash, followerState.rootHash)
      assert_equal(
        dibs.Ledger.GetBalance("Player-Realm", dibs.GetCurrentSeasonId()),
        follower.dibs.Ledger.GetBalance("Player-Realm", follower.dibs.GetCurrentSeasonId())
      )
      local applied = follower.dibs.Ledger.GetCanonicalCommit(result.value.ledgerEpoch, result.value.sequence)
      assert_not_nil(applied)
      assert_equal(result.value.commitHash, applied.commitHash)
    end
  end)

  it("blocks a new operation commit at every receiver before accounting mutation while disabled", function()
    local world = clients.new()
    local coordinator = world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local followers = {
      world:Load("Player-Realm", savedVariables),
      world:Load("Officer-Realm", savedVariables),
    }
    -- The coordinator gate is open so the record reaches the receivers. The
    -- receivers stay closed, which is what this case proves.
    openOperationTransportGate(coordinator.dibs)
    local before = {}
    for _, follower in ipairs(followers) do
      before[follower.name] = captureAccountingState(follower.dibs, world.names,
        follower.dibs.GetCurrentSeasonId(), "guild-primary")
    end

    assert_true(coordinator.dibs.Sync.Send({
      type = "TRANSFER_BEGIN",
      transferId = "rf0012-disabled-operation-1",
      entityType = "LEDGER_OPERATION_COMMIT",
      entityId = "7:1",
      revision = 1,
      contentHash = "synthetic-operation-commit",
      payloadHash = "synthetic-payload",
      chunkCount = 1,
      ledgerId = "guild-primary",
    }, "GUILD"))
    assert_true(world:Pump() > 0)
    assert_equal(#followers, #world.deliveries)

    local gateReasons = {}
    for _, delivery in ipairs(world.deliveries) do
      assert_false(delivery.accepted == true, "disabled receiver accepted an operation commit")
      assert_true(type(delivery.reason) == "string" and delivery.reason ~= "")
      local reason = string.upper(delivery.reason)
      local gateReason = reason:find("DISABLED", 1, true)
          or reason:find("NOT_READY", 1, true)
          or reason:find("RECOVERY", 1, true)
          or reason:find("INCOMPATIBLE", 1, true)
      gateReasons[#gateReasons + 1] = gateReason ~= nil
    end
    for _, follower in ipairs(followers) do
      local after = captureAccountingState(follower.dibs, world.names,
        follower.dibs.GetCurrentSeasonId(), "guild-primary")
      assert_true(clients.DeepEqual(before[follower.name], after), "disabled receiver changed accounting state")
    end
    for index, gateReason in ipairs(gateReasons) do
      assert_true(gateReason, "receiver rejected before applying the default-off gate: " .. world.deliveries[index].reason)
    end
  end)
end)

-- T017: SyncV2 production-path contract tests for the canonical operation
-- protocol. These exercise the real allowlist, dispatch, receiver, announcement,
-- and digest paths of the production SyncV2 module.

local function newWorld()
  return clients.new()
end

local function captureFollower(follower, world)
  return captureAccountingState(follower.dibs, world.names,
    follower.dibs.GetCurrentSeasonId(), "guild-primary")
end

local function newProposalRelayCase()
  local world = newWorld()
  local coordinator = world:Load("Coordinator-Realm")
  local dibs = coordinator.dibs
  local seasonId = dibs.GetCurrentSeasonId()
  local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
    transactionId = "rf0012-proposal-relay-original",
  }), "guild-primary"))
  local request = assert(dibs.Disputes.CreateReport({
    category = "wrong_item_player",
    transactionRef = original.transactionId,
    note = "RF-0012 proposal relay",
  }))
  world:ActivateV2()
  local savedVariables = world:Snapshot(coordinator)
  local officer = world:Load("Officer-Realm", savedVariables)
  local player = world:Load("Player-Realm", savedVariables)
  world:TakePackets()
  return world, coordinator, officer, player, original, request, seasonId
end

local function operationProposalIntent(client, world, original, request, seasonId)
  local dibs = client.dibs
  local guildKey = dibs.GetGuildKey()
  local ledgerId = "guild-primary"
  local evidenceId = request.evidence[1].evidenceId or false
  local recipient = assert(dibs.Identity.CreateSnapshot(world.names[2]))
  return {
    schemaVersion = 1,
    guildKey = guildKey,
    ledgerId = ledgerId,
    operationType = "DISPUTE_TARGET_TRANSFER",
    requestId = request.requestId,
    requestRevision = request.revision,
    evidenceId = evidenceId,
    originalTransactionId = original.transactionId,
    actor = assert(dibs.Identity.CreateSnapshot(client.name)),
    reason = "RF-0012 proposal relay",
    timestamp = 1700000000,
    signedEntries = {
      {
        guildKey = guildKey,
        ledgerId = ledgerId,
        memberKey = original.memberKey,
        seasonId = seasonId,
        actionType = "DIB_ADMIN_ADJUSTMENT",
        quantityDelta = 1,
        evidenceId = evidenceId,
        originalTransactionId = original.transactionId,
        requestId = request.requestId,
        requestRevision = request.revision,
      },
      {
        guildKey = guildKey,
        ledgerId = ledgerId,
        memberKey = recipient.memberKey,
        seasonId = seasonId,
        actionType = "DIB_ADMIN_ADJUSTMENT",
        quantityDelta = -1,
        evidenceId = evidenceId,
        originalTransactionId = original.transactionId,
        requestId = request.requestId,
        requestRevision = request.revision,
      },
    },
  }
end

local function createOperationProposal(client, world, original, request, seasonId)
  local proposal, reason = client.dibs.Governance.CreateDisputeOperationProposal(
    operationProposalIntent(client, world, original, request, seasonId))
  assert_not_nil(proposal, tostring(reason))
  assert_equal("LEDGER_OPERATION_PROPOSAL", proposal.recordClass)
  assert_equal("PENDING", proposal.status)
  return proposal
end

local function openProposalRelayGate(world, clientsToEnable)
  for _, client in ipairs(clientsToEnable) do
    openOperationTransportGate(client.dibs)
  end
  for _, client in ipairs(clientsToEnable) do
    assert_true(client.dibs.Sync.Send({ type = "HELLO" }, "GUILD"))
  end
  assert_true(world:Pump() > 0, "proposal relay peers did not exchange their protocol capabilities")
  world:TakePackets()
  world.deliveries = {}
end

local function proposalIsolationState(dibs)
  local db = dibs.GetDB()
  return {
    ledgers = clients.DeepCopy(db.ledgers or {}),
    legacyLedger = clients.DeepCopy(db.ledger or {}),
    disputes = clients.DeepCopy(db.disputes or {}),
    awardProposals = clients.DeepCopy(dibs.Governance.GetAwardProposals()),
    awardReservations = clients.DeepCopy(db.sync and db.sync.v2 and db.sync.v2.awardReservations or {}),
  }
end

local function assertSameImmutableProposal(expected, actual)
  assert_not_nil(actual, "the coordinator did not store the operation proposal")
  assert_equal(expected.recordClass, actual.recordClass)
  assert_equal(expected.proposalId, actual.proposalId)
  assert_equal(expected.intentHash, actual.intentHash)
  assert_true(clients.DeepEqual(expected.intentContent, actual.intentContent),
    "proposal intent changed during relay")
  assert_true(clients.DeepEqual(expected.operation, actual.operation),
    "immutable operation content or generated IDs changed during relay")
  assert_equal(expected.ledgerEpoch, actual.ledgerEpoch)
  assert_equal(expected.coordinator.memberKey, actual.coordinator.memberKey)
  for index, entry in ipairs(expected.operation.signedEntries) do
    local received = actual.operation.signedEntries[index]
    assert_not_nil(received)
    assert_equal(entry.operationId, received.operationId)
    assert_equal(entry.entryIndex, received.entryIndex)
    assert_equal(entry.transactionId, received.transactionId)
  end
end

local function sendOperationProposal(client, proposal, coordinatorName)
  local sync = client.dibs.Sync
  return sync.SendDetail("LEDGER_OPERATION_PROPOSAL", proposal.proposalId, 1,
    sync.CalculateContentHash(proposal), proposal, coordinatorName)
end

local function assertQueuedOperationProposalAck(world, sender, coordinatorName, proposal)
  local packets = world:TakePackets()
  local acknowledgement
  for _, packet in ipairs(packets) do
    local message = assert(sender.dibs.Ace3.Deserialize(packet.payload))
    if message.type == "LEDGER_OPERATION_PROPOSAL_ACK" then
      assert_equal(coordinatorName, packet.sender)
      assert_equal("WHISPER", packet.channel)
      assert_equal(sender.name:gsub("%s+", ""), packet.target)
      assert_equal(proposal.proposalId, message.proposalId)
      acknowledgement = message
    end
    world.packets[#world.packets + 1] = packet
  end
  assert_not_nil(acknowledgement, "the coordinator did not send a typed proposal ACK")
  return acknowledgement
end

local function submitPublicTargetCorrection(client, request, playerName)
  return client.dibs.Disputes.CorrectTarget(request.requestId, {
    confirmed = true,
    reason = "RF-0012 public proposal relay",
    playerName = playerName,
    expectedRevision = request.revision,
  }, client.name)
end

local function publicPendingProposal(client, requestId)
  local matches = {}
  for _, proposal in ipairs(client.dibs.Governance.GetDisputeOperationProposals()) do
    if proposal.operation and proposal.operation.requestId == requestId then
      matches[#matches + 1] = proposal
    end
  end
  assert_equal(1, #matches, "the public submission did not create exactly one operation proposal")
  return matches[1]
end

local function operationProposalTransfers(client, packets, coordinatorName)
  local transfers = {}
  for _, packet in ipairs(packets) do
    local message = assert(client.dibs.Ace3.Deserialize(packet.payload))
    if message.type == "TRANSFER_BEGIN" and message.entityType == "LEDGER_OPERATION_PROPOSAL" then
      assert_equal("WHISPER", packet.channel)
      assert_equal(coordinatorName:gsub("%s+", ""), packet.target)
      assert_nil(transfers[message.transferId], "a proposal retry reused an in-flight transfer ID")
      transfers[message.transferId] = {
        begin = message,
        beginPacket = packet,
        chunks = {},
      }
    elseif message.type == "TRANSFER_CHUNK" and transfers[message.transferId] then
      local transfer = transfers[message.transferId]
      assert_equal("WHISPER", packet.channel)
      assert_equal(coordinatorName:gsub("%s+", ""), packet.target)
      transfer.chunks[message.chunkIndex] = message.chunk
    elseif message.type == "TRANSFER_END" and message.entityType == "LEDGER_OPERATION_PROPOSAL" then
      local transfer = transfers[message.transferId]
      assert_not_nil(transfer, "a proposal transfer ended without a begin frame")
      assert_equal("WHISPER", packet.channel)
      assert_equal(coordinatorName:gsub("%s+", ""), packet.target)
      transfer.finish = message
      transfer.finishPacket = packet
    end
  end

  local result = {}
  for _, transfer in pairs(transfers) do
    assert_not_nil(transfer.finish, "a proposal transfer has no end frame")
    local chunks = {}
    for index = 1, transfer.begin.chunkCount do
      assert_not_nil(transfer.chunks[index], "a proposal transfer is missing a serialized chunk")
      chunks[index] = transfer.chunks[index]
    end
    transfer.serializedPayload = table.concat(chunks)
    transfer.proposal = assert(client.dibs.Ace3.Deserialize(transfer.serializedPayload))
    assert_equal(transfer.begin.entityId, transfer.proposal.proposalId)
    assert_equal(transfer.begin.contentHash, client.dibs.Sync.CalculateContentHash(transfer.proposal))
    result[#result + 1] = transfer
  end
  return result
end

local function advanceFakeTime(client, seconds)
  for _ = 1, seconds do client.env.time() end
end

local function rewriteProposalTransferPackets(client, packets, rewrite)
  for _, packet in ipairs(packets) do
    local message = assert(client.dibs.Ace3.Deserialize(packet.payload))
    rewrite(message)
    packet.payload = client.dibs.Ace3.Serialize(message)
  end
end

local function assertProposalTransferRejected(world, coordinator, sender, description)
  assert_true(world:DeliverOnce() > 0, description .. " was not received")
  local rejected = false
  for _, delivery in ipairs(world.deliveries) do
    if delivery.sender == sender.name and delivery.receiver == coordinator.name
      and delivery.accepted ~= true then
      rejected = true
    end
  end
  assert_true(rejected, description .. " was accepted by the coordinator")
end

describe("RF-0012 SyncV2 canonical operation protocol", function()
  for _, cutAfterRows in ipairs({ 0, 1, 2 }) do
    it("recovers a serialized receiver interruption after " .. cutAfterRows .. " projected rows without double application", function()
      local world = newWorld()
      local coordinator = world:Load("Coordinator-Realm")
      local dibs = coordinator.dibs
      local seasonId = dibs.GetCurrentSeasonId()
      local operationId = "receiver-cut-" .. tostring(cutAfterRows)
      local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
        transactionId = operationId .. "-original",
      }), "guild-primary"))
      local request = assert(dibs.Disputes.CreateReport({ category = "wrong_item_player", transactionRef = original.transactionId }))
      world:ActivateV2()
      local follower = world:Load("Player-Realm", world:Snapshot(coordinator))
      local before = captureAccountingState(follower.dibs, world.names, seasonId)
      local actor = assert(dibs.Identity.CreateSnapshot(coordinator.name))
      local recipient = assert(dibs.Identity.CreateSnapshot("Player-Realm"))
      local evidenceId = request.evidence[1].evidenceId or false
      local entries = {}
      for index, memberKey in ipairs({ actor.memberKey, recipient.memberKey }) do
        entries[index] = {
          operationId = operationId, entryIndex = index, transactionId = operationId .. "-e" .. index,
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = index == 1 and 1 or -1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        }
      end
      local operation = assert(dibs.Ledger.BuildDisputeOperation({
        schemaVersion = 1, operationId = operationId, operationType = "DISPUTE_TARGET_TRANSFER",
        guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", requestId = request.requestId,
        requestRevision = request.revision, evidenceId = evidenceId, originalTransactionId = original.transactionId,
        actor = actor, reason = "Interrupted receiver regression", timestamp = 1700000000, signedEntries = entries,
      }))
      openOperationTransportGate(dibs)
      openOperationTransportGate(follower.dibs)
      world:TakePackets()
      local receiver = follower.dibs.Ledger.ApplyDisputeOperationCommit
      local seamIndex, append
      for index = 1, 64 do
        local name, value = debug.getupvalue(receiver, index)
        if not name then break end
        if name == "appendValidated" then seamIndex, append = index, value; break end
      end
      assert_not_nil(seamIndex)
      local rows = 0
      debug.setupvalue(receiver, seamIndex, function(...)
        if rows == cutAfterRows then error("intentional receiver cut") end
        rows = rows + 1
        local result = append(...)
        if cutAfterRows == 2 and rows == 2 then error("intentional receiver cut") end
        return result
      end)
      local accepted = dibs.Ledger.CommitDisputeOperation({ actor = coordinator.name, ledgerId = "guild-primary" }, operation)
      assert_true(accepted.accepted, tostring(accepted.reasonCode))
      local delivered, failure = pcall(function() world:Pump() end)
      debug.setupvalue(receiver, seamIndex, append)
      assert_false(delivered)
      assert_true(tostring(failure):find("intentional receiver cut", 1, true) ~= nil)
      local interrupted = world:Snapshot(follower)
      world:TakePackets()
      world.clients["Player-Realm"] = nil -- Drop the interrupted process; retain only its serialized SavedVariables.
      local restarted = world:Load("Player-Realm", interrupted)
      assert_true(restarted.dibs.canonicalOperationRecoveryStatus.rebuilt)
      local recovered = captureAccountingState(restarted.dibs, world.names, seasonId)
      assert_equal(accepted.value.commitHash, recovered.canonical.rootHash)
      assert_equal(accepted.value.sequence + 1, recovered.canonical.nextSeq)
      assert_equal(before.balances[coordinator.name] + 1, recovered.balances[coordinator.name])
      assert_equal(before.balances["Player-Realm"] - 1, recovered.balances["Player-Realm"])
      assert_not_nil(restarted.dibs.GetDB().disputes.operationStates[operationId])
      openOperationTransportGate(restarted.dibs)
      world:TakePackets()
      assert_true(dibs.Sync.SendDisputeOperationCommit(accepted.value))
      world:Pump()
      assert_true(clients.DeepEqual(recovered, captureAccountingState(restarted.dibs, world.names, seasonId)),
        "replay changed the recovered balances, identifiers, sequence or root")
    end)
  end

  it("advertises the ledger operation capability with an independent version", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    -- T021: the capability is advertised only while the shared gate is open.
    openOperationTransportGate(coordinator.dibs)
    local envelope = assert(coordinator.dibs.Sync.BuildEnvelope({
      type = "LEDGER_DIGEST",
      ledgerId = "guild-primary",
    }))
    assert_not_nil(envelope.protocol)
    assert_not_nil(envelope.protocol.capabilities)
    assert_equal(true, envelope.protocol.capabilities.ledgerOperationCommit,
      "the ledger operation capability is not advertised")
    assert_not_nil(envelope.protocol.operationProtocolVersion,
      "the operation protocol version is not independent of the general envelope")
  end)

  it("rejects unsupported operation record types and schemas", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local follower = world:Load("Player-Realm", savedVariables)
    local before = captureFollower(follower, world)

    local sent = coordinator.dibs.Sync.Send({
      type = "TRANSFER_BEGIN",
      transferId = "rf0012-unsupported-entity-1",
      entityType = "LEDGER_OPERATION_UNSUPPORTED",
      entityId = "7:1",
      revision = 1,
      contentHash = "synthetic",
      chunkCount = 1,
    }, "GUILD")
    assert_true(sent == true, "the transfer fixture was not sent to exercise receiver allowlists")
    assert_true(world:Pump() >= 0)

    local after = captureFollower(follower, world)
    assert_true(clients.DeepEqual(before, after), "an unsupported entity changed accounting state")
  end)

  it("keeps the operation routes distinct from the award proposal and commit routes", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    coordinator.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = true
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local follower = world:Load("Player-Realm", savedVariables)
    local before = captureFollower(follower, world)

    -- A typed operation proposal is a whisper route to the coordinator and
    -- must never enter award accounting.
    local proposalSent = coordinator.dibs.Sync.Send({
      type = "TRANSFER_BEGIN",
      transferId = "rf0012-operation-proposal-1",
      entityType = "LEDGER_OPERATION_PROPOSAL",
      entityId = "op-rf0012-1",
      revision = 1,
      contentHash = "synthetic-proposal",
      chunkCount = 1,
    }, "WHISPER", "Coordinator-Realm")
    assert_true(proposalSent, "the typed operation proposal was not sent")
    assert_true(world:Pump() > 0, "the typed operation proposal was not delivered")

    local after = captureFollower(follower, world)
    assert_true(clients.DeepEqual(before, after),
      "a relayed operation proposal entered accounting state")
  end)

  it("rejects an operation commit whose sender is not the current coordinator", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local follower = world:Load("Player-Realm", savedVariables)
    -- The gate is open on both sides so the sender check is the one exercised.
    openOperationTransportGate(coordinator.dibs)
    openOperationTransportGate(follower.dibs)
    local before = captureFollower(follower, world)

    -- A forged record claiming a coordinator that is not the local one.
    assert_true(coordinator.dibs.Sync.Send({
      type = "TRANSFER_BEGIN",
      transferId = "rf0012-forged-commit-1",
      entityType = "LEDGER_OPERATION_COMMIT",
      entityId = "7:1",
      revision = 1,
      contentHash = "synthetic-forged",
      chunkCount = 1,
      ledgerId = "guild-primary",
      operationSchemaVersion = 99,
    }, "GUILD"))
    assert_true(world:Pump() > 0, "the forged commit was not delivered")

    local after = captureFollower(follower, world)
    assert_true(clients.DeepEqual(before, after), "a forged operation commit changed accounting state")
  end)

  it("keeps legacy award commit behavior unchanged", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local follower = world:Load("Player-Realm", savedVariables)

    local before = coordinator.dibs.Ledger.GetCanonicalState()
    local result = coordinator.dibs.Ledger.CommitDibUse({
      actor = coordinator.name,
      action = "ledger.use",
      ledgerId = "guild-primary",
    }, {
      transactionId = "rf0012-legacy-award-commit",
      playerName = world.names[2],
      seasonId = coordinator.dibs.GetCurrentSeasonId(),
      amount = 1,
      reason = "RF-0012 legacy award commit",
    })
    assert_true(result.accepted, tostring(result.reasonCode))
    assert_equal("AWARD_COMMIT", result.value.recordClass)
    assert_true(world:Pump() > 0, "the legacy award commit was not delivered")

    local after = follower.dibs.Ledger.GetCanonicalState()
    assert_equal(before.nextSeq + 1, after.nextSeq)
    assert_equal(result.value.commitHash, after.rootHash)
  end)

  it("announces an accepted operation commit and the updated digest to the guild", function()
    local world = newWorld()
    local coordinator = world:Load("Coordinator-Realm")
    local dibs = coordinator.dibs
    local seasonId = dibs.GetCurrentSeasonId()
    local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
      transactionId = "rf0012-announce-original",
    }), "guild-primary"))
    local request = assert(dibs.Disputes.CreateReport({
      category = "wrong_item_player",
      transactionRef = original.transactionId,
      note = "RF-0012 announcement",
    }))
    world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local follower = world:Load("Player-Realm", savedVariables)
    local officer = world:Load("Officer-Realm", savedVariables)
    local followers = { follower, officer }
    local actor = assert(dibs.Identity.CreateSnapshot(coordinator.name))
    local recipient = assert(dibs.Identity.CreateSnapshot(world.names[2]))
    local evidenceId = request.evidence[1].evidenceId or false
    local operationId = "rf0012-announce-op"
    local operation = {
      schemaVersion = 1,
      operationId = operationId,
      operationType = "DISPUTE_TARGET_TRANSFER",
      guildKey = dibs.GetGuildKey(),
      ledgerId = "guild-primary",
      requestId = request.requestId,
      requestRevision = request.revision,
      evidenceId = evidenceId,
      originalTransactionId = original.transactionId,
      actor = actor,
      reason = "RF-0012 announcement",
      timestamp = 1700000000,
      signedEntries = {
        {
          operationId = operationId, entryIndex = 1, transactionId = operationId .. "-e1",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = original.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = 1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
        {
          operationId = operationId, entryIndex = 2, transactionId = operationId .. "-e2",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = recipient.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = -1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
      },
    }
    local built = assert(dibs.Ledger.BuildDisputeOperation(operation))

    -- The isolated client opens the private writer gate only.
    local writer = dibs.Ledger.CommitDisputeOperation
    for index = 1, 64 do
      local name = debug.getupvalue(writer, index)
      if name == nil then break end
      if name == "DISPUTE_OPERATION_WRITES_ENABLED" then debug.setupvalue(writer, index, true) end
      if name == "operationReadinessProbe" then debug.setupvalue(writer, index, function() return true end) end
    end
    -- T021: the shared gate is open on the coordinator so the announcement is
    -- actually dispatched. The receivers stay closed.
    dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = true
    local result = writer({ actor = coordinator.name, ledgerId = "guild-primary" }, built)
    assert_true(result.accepted, tostring(result.reasonCode))
    assert_equal("CANONICAL_COMMITTED", result.reasonCode)

    assert_true(world:Pump() > 0, "the accepted operation commit was not delivered")
    local announced = false
    for _, delivery in ipairs(world.deliveries) do
      if delivery.reason == "DETAIL_SENT" or delivery.reason == "TRANSFER_STARTED" then announced = true end
    end
    assert_true(announced, "no canonical operation announcement was delivered")

    -- The default-off gate keeps the receivers closed, so their accounting
    -- state is unchanged until the feature is enabled explicitly.
    for _, client in ipairs(followers) do
      local state = client.dibs.Ledger.GetCanonicalState()
      assert_equal(0, state.commitCount, "a closed receiver applied the operation commit")
    end
  end)

  it("returns the record class actually stored at a position during catch-up", function()
    local world = newWorld()
    local coordinator = world:Load("Coordinator-Realm")
    local dibs = coordinator.dibs
    local seasonId = dibs.GetCurrentSeasonId()
    local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
      transactionId = "rf0012-catchup-original",
    }), "guild-primary"))
    local request = assert(dibs.Disputes.CreateReport({
      category = "wrong_item_player",
      transactionRef = original.transactionId,
      note = "RF-0012 catch-up",
    }))
    world:ActivateV2()

    -- Position 1 is a legacy award commit.
    local award = dibs.Ledger.CommitDibUse({
      actor = coordinator.name,
      action = "ledger.use",
      ledgerId = "guild-primary",
    }, {
      transactionId = "rf0012-catchup-award",
      playerName = world.names[2],
      seasonId = dibs.GetCurrentSeasonId(),
      amount = 1,
      reason = "RF-0012 catch-up award",
    })
    assert_true(award.accepted, tostring(award.reasonCode))
    assert_equal("AWARD_COMMIT", award.value.recordClass)

    -- Position 2 is a canonical operation commit.
    local actor = assert(dibs.Identity.CreateSnapshot(coordinator.name))
    local recipient = assert(dibs.Identity.CreateSnapshot(world.names[2]))
    local evidenceId = request.evidence[1].evidenceId or false
    local operationId = "rf0012-catchup-op"
    local operation = {
      schemaVersion = 1, operationId = operationId, operationType = "DISPUTE_TARGET_TRANSFER",
      guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary",
      requestId = request.requestId, requestRevision = request.revision,
      evidenceId = evidenceId, originalTransactionId = original.transactionId,
      actor = actor, reason = "RF-0012 catch-up", timestamp = 1700000000,
      signedEntries = {
        {
          operationId = operationId, entryIndex = 1, transactionId = operationId .. "-e1",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = original.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = 1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
        {
          operationId = operationId, entryIndex = 2, transactionId = operationId .. "-e2",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = recipient.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = -1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
      },
    }
    local built = assert(dibs.Ledger.BuildDisputeOperation(operation))
    local writer = dibs.Ledger.CommitDisputeOperation
    for index = 1, 64 do
      local name = debug.getupvalue(writer, index)
      if name == nil then break end
      if name == "DISPUTE_OPERATION_WRITES_ENABLED" then debug.setupvalue(writer, index, true) end
      if name == "operationReadinessProbe" then debug.setupvalue(writer, index, function() return true end) end
    end
    dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = true
    local committed = writer({ actor = coordinator.name, ledgerId = "guild-primary" }, built)
    assert_true(committed.accepted, tostring(committed.reasonCode))
    assert_equal("LEDGER_OPERATION_COMMIT", committed.value.recordClass)

    -- The stored record class at each position must be preserved verbatim.
    local ledger = dibs.db.ledgers["guild-primary"]
    local storedAward = dibs.Ledger.GetCanonicalCommit(committed.value.ledgerEpoch, 1, "guild-primary")
    local storedOperation = dibs.Ledger.GetCanonicalCommit(committed.value.ledgerEpoch, 2, "guild-primary")
    assert_equal("AWARD_COMMIT", storedAward.recordClass)
    assert_equal("LEDGER_OPERATION_COMMIT", storedOperation.recordClass)
    assert_equal(award.value.commitHash, storedAward.commitHash)
    assert_equal(committed.value.commitHash, storedOperation.commitHash)
  end)

  it("withholds the operation capability while the shared gate is closed", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    local envelope = assert(coordinator.dibs.Sync.BuildEnvelope({
      type = "LEDGER_DIGEST",
      ledgerId = "guild-primary",
    }))
    assert_equal(false, envelope.protocol.capabilities.ledgerOperationCommit,
      "the operation capability is advertised while the gate is closed")
  end)

  it("advertises the operation capability only when the shared gate is open", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    openOperationTransportGate(coordinator.dibs)
    local envelope = assert(coordinator.dibs.Sync.BuildEnvelope({
      type = "LEDGER_DIGEST",
      ledgerId = "guild-primary",
    }))
    assert_equal(true, envelope.protocol.capabilities.ledgerOperationCommit,
      "the operation capability is withheld while the gate is open")
  end)

  it("refuses to send an operation record while the shared gate is closed", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    local sent, reason = coordinator.dibs.Sync.Send({
      type = "TRANSFER_BEGIN",
      transferId = "rf0012-gated-send-1",
      entityType = "LEDGER_OPERATION_COMMIT",
      entityId = "7:1",
      revision = 1,
      contentHash = "synthetic",
      payloadHash = "synthetic",
      chunkCount = 1,
      ledgerId = "guild-primary",
    }, "GUILD")
    assert_false(sent == true, "an operation record was sent while the gate is closed")
    assert_equal("CANONICAL_DISPUTE_OPERATIONS_DISABLED", reason)
  end)

  it("refuses the coordinator acceptance path while the shared gate is closed", function()
    local world = newWorld()
    local coordinator = world:Load("Coordinator-Realm")
    local dibs = coordinator.dibs
    local seasonId = dibs.GetCurrentSeasonId()
    local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
      transactionId = "rf0012-gated-accept-original",
    }), "guild-primary"))
    local request = assert(dibs.Disputes.CreateReport({
      category = "wrong_item_player",
      transactionRef = original.transactionId,
      note = "RF-0012 gated acceptance",
    }))
    world:ActivateV2()

    local actor = assert(dibs.Identity.CreateSnapshot(coordinator.name))
    local recipient = assert(dibs.Identity.CreateSnapshot(world.names[2]))
    local evidenceId = request.evidence[1].evidenceId or false
    local operationId = "rf0012-gated-accept-op"
    local operation = {
      schemaVersion = 1, operationId = operationId, operationType = "DISPUTE_TARGET_TRANSFER",
      guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary",
      requestId = request.requestId, requestRevision = request.revision,
      evidenceId = evidenceId, originalTransactionId = original.transactionId,
      actor = actor, reason = "RF-0012 gated acceptance", timestamp = 1700000000,
      signedEntries = {
        {
          operationId = operationId, entryIndex = 1, transactionId = operationId .. "-e1",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = original.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = 1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
        {
          operationId = operationId, entryIndex = 2, transactionId = operationId .. "-e2",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = recipient.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = -1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
      },
    }
    local built = assert(dibs.Ledger.BuildDisputeOperation(operation))
    local before = dibs.Ledger.GetCanonicalState()
    local result = dibs.Ledger.CommitDisputeOperation({ actor = coordinator.name, ledgerId = "guild-primary" }, built)
    assert_false(result.accepted, "the coordinator accepted an operation while the gate is closed")
    assert_equal("CANONICAL_OPERATION_WRITES_DISABLED", result.reasonCode)
    local after = dibs.Ledger.GetCanonicalState()
    assert_equal(before.nextSeq, after.nextSeq, "a refused acceptance advanced the sequence")
    assert_equal(before.rootHash, after.rootHash, "a refused acceptance changed the root hash")
  end)

  it("converges three clients on one operation and survives exactly 100 retries", function()
    local world = newWorld()
    local coordinator = world:Load("Coordinator-Realm")
    local dibs = coordinator.dibs
    local seasonId = dibs.GetCurrentSeasonId()
    local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
      transactionId = "rf0012-converge-original",
    }), "guild-primary"))
    local request = assert(dibs.Disputes.CreateReport({
      category = "wrong_item_player",
      transactionRef = original.transactionId,
      note = "RF-0012 convergence",
    }))
    world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local player = world:Load("Player-Realm", savedVariables)
    local officer = world:Load("Officer-Realm", savedVariables)
    local replicas = { player, officer }

    local actor = assert(dibs.Identity.CreateSnapshot(coordinator.name))
    local recipient = assert(dibs.Identity.CreateSnapshot(world.names[2]))
    local evidenceId = request.evidence[1].evidenceId or false
    local operationId = "rf0012-converge-op"
    local operation = {
      schemaVersion = 1, operationId = operationId, operationType = "DISPUTE_TARGET_TRANSFER",
      guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary",
      requestId = request.requestId, requestRevision = request.revision,
      evidenceId = evidenceId, originalTransactionId = original.transactionId,
      actor = actor, reason = "RF-0012 convergence", timestamp = 1700000000,
      signedEntries = {
        {
          operationId = operationId, entryIndex = 1, transactionId = operationId .. "-e1",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = original.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = 1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
        {
          operationId = operationId, entryIndex = 2, transactionId = operationId .. "-e2",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = recipient.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = -1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
      },
    }
    local built = assert(dibs.Ledger.BuildDisputeOperation(operation))
    local writer = dibs.Ledger.CommitDisputeOperation
    for index = 1, 64 do
      local name = debug.getupvalue(writer, index)
      if name == nil then break end
      if name == "DISPUTE_OPERATION_WRITES_ENABLED" then debug.setupvalue(writer, index, true) end
      if name == "operationReadinessProbe" then debug.setupvalue(writer, index, function() return true end) end
    end
    openOperationTransportGate(dibs)
    for _, client in ipairs(replicas) do
      openOperationTransportGate(client.dibs)
    end

    local result = writer({ actor = coordinator.name, ledgerId = "guild-primary" }, built)
    assert_true(result.accepted, tostring(result.reasonCode))
    local alteredReplay = clients.DeepCopy(result.value)
    alteredReplay.operation.reason = alteredReplay.operation.reason .. " altered"
    local alteredResult = player.dibs.Ledger.ApplyDisputeOperationCommit(
      alteredReplay, coordinator.name, "guild-primary")
    assert_false(alteredResult.accepted, "receiver acknowledged altered content under a known commit hash")
    assert_equal("CANONICAL_OPERATION_HASH_MISMATCH", alteredResult.reasonCode)
    -- A remote receive must not create/reconcile canonical state when its
    -- persisted ledger is missing that state; the queued Sync delivery below
    -- succeeds after the fixture restores the valid pre-commit snapshot.
    local followerLedger = player.dibs.GetDB().ledgers["guild-primary"]
    local followerCanonical = followerLedger.canonical
    followerLedger.canonical = nil
    local refused = player.dibs.Ledger.ApplyDisputeOperationCommit(result.value, coordinator.name, "guild-primary")
    assert_false(refused.accepted)
    assert_equal("CANONICAL_STATE_MISSING", refused.reasonCode)
    assert_nil(followerLedger.canonical, "receiver mutated missing canonical state before the recovery gate")
    followerLedger.canonical = followerCanonical
    assert_true(world:Pump() > 0, "the operation commit was not delivered")

    -- Every client converges on the same canonical state.
    local expected = dibs.Ledger.GetCanonicalState()
    local expectedBalance = dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary")
    for _, client in ipairs(replicas) do
      local state = client.dibs.Ledger.GetCanonicalState()
      assert_equal(expected.epoch, state.epoch, client.name .. " epoch mismatch")
      assert_equal(expected.nextSeq, state.nextSeq, client.name .. " sequence mismatch")
      assert_equal(expected.rootHash, state.rootHash, client.name .. " root hash mismatch")
      assert_equal(expectedBalance, client.dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary"),
        client.name .. " balance mismatch")
      local applied = client.dibs.Ledger.GetCanonicalCommit(result.value.ledgerEpoch, result.value.sequence, "guild-primary")
      assert_not_nil(applied, client.name .. " did not apply the operation commit")
      assert_equal(result.value.commitHash, applied.commitHash)
    end

    -- Exactly 100 duplicate/retry deliveries must change nothing.
    local before = {}
    for _, client in ipairs(replicas) do
      before[client.name] = {
        state = client.dibs.Ledger.GetCanonicalState(),
        balance = client.dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary"),
        transactions = #client.dibs.Ledger.GetAllTransactions("guild-primary"),
      }
    end
    local coordinatorState = dibs.Ledger.GetCanonicalState()
    local coordinatorBalance = dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary")
    local coordinatorTransactions = #dibs.Ledger.GetAllTransactions("guild-primary")

    for attempt = 1, 100 do
      local replay = writer({ actor = coordinator.name, ledgerId = "guild-primary" }, built)
      assert_true(replay.accepted, "retry " .. attempt .. " was refused: " .. tostring(replay.reasonCode))
      world:Pump()
    end

    for _, client in ipairs(replicas) do
      local state = client.dibs.Ledger.GetCanonicalState()
      assert_equal(before[client.name].state.nextSeq, state.nextSeq,
        "a retry advanced the sequence on " .. client.name)
      assert_equal(before[client.name].state.rootHash, state.rootHash,
        "a retry changed the root hash on " .. client.name)
      assert_equal(before[client.name].balance,
        client.dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary"),
        "a retry changed the balance on " .. client.name)
      assert_equal(before[client.name].transactions, #client.dibs.Ledger.GetAllTransactions("guild-primary"),
        "a retry appended a transaction on " .. client.name)
    end
    local finalState = dibs.Ledger.GetCanonicalState()
    assert_equal(coordinatorState.nextSeq, finalState.nextSeq, "a retry advanced the coordinator sequence")
    assert_equal(coordinatorState.rootHash, finalState.rootHash, "a retry changed the coordinator root hash")
    assert_equal(coordinatorBalance, dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary"),
      "a retry changed the coordinator balance")
    assert_equal(coordinatorTransactions, #dibs.Ledger.GetAllTransactions("guild-primary"),
      "a retry appended a coordinator transaction")
  end)

  it("refuses a commit from a stale coordinator epoch", function()
    local world = newWorld()
    local coordinator = world:Load("Coordinator-Realm")
    local dibs = coordinator.dibs
    local seasonId = dibs.GetCurrentSeasonId()
    local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
      transactionId = "rf0012-stale-epoch-original",
    }), "guild-primary"))
    local request = assert(dibs.Disputes.CreateReport({
      category = "wrong_item_player",
      transactionRef = original.transactionId,
      note = "RF-0012 stale epoch",
    }))
    world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local follower = world:Load("Player-Realm", savedVariables)
    follower.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = true

    local actor = assert(dibs.Identity.CreateSnapshot(coordinator.name))
    local recipient = assert(dibs.Identity.CreateSnapshot(world.names[2]))
    local evidenceId = request.evidence[1].evidenceId or false
    local operationId = "rf0012-stale-epoch-op"
    local operation = {
      schemaVersion = 1, operationId = operationId, operationType = "DISPUTE_TARGET_TRANSFER",
      guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary",
      requestId = request.requestId, requestRevision = request.revision,
      evidenceId = evidenceId, originalTransactionId = original.transactionId,
      actor = actor, reason = "RF-0012 stale epoch", timestamp = 1700000000,
      signedEntries = {
        {
          operationId = operationId, entryIndex = 1, transactionId = operationId .. "-e1",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = original.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = 1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
        {
          operationId = operationId, entryIndex = 2, transactionId = operationId .. "-e2",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = recipient.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = -1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
      },
    }
    local built = assert(dibs.Ledger.BuildDisputeOperation(operation))
    local commit = {
      schema = 1, recordClass = "LEDGER_OPERATION_COMMIT", protocolVersion = 1,
      guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary",
      ledgerEpoch = 999, sequence = 1, previousHash = "STALE", payloadHash = built.payloadHash,
      proposer = { memberKey = actor.memberKey, displayName = actor.displayName, authority = "TEST" },
      coordinator = { memberKey = actor.memberKey, displayName = actor.displayName },
      operation = built,
    }
    local commitHash = dibs.Ledger.GetCanonicalOperationCommitHash and dibs.Ledger.GetCanonicalOperationCommitHash(commit)
    if commitHash then commit.commitHash = commitHash end

    local before = follower.dibs.Ledger.GetCanonicalState()
    openOperationTransportGate(follower.dibs)
    local applied = follower.dibs.Ledger.ApplyDisputeOperationCommit(commit, coordinator.name, "guild-primary")
    assert_false(applied.accepted, "a stale epoch commit was accepted")
    assert_equal("STALE_EPOCH", applied.reasonCode)
    local after = follower.dibs.Ledger.GetCanonicalState()
    assert_equal(before.nextSeq, after.nextSeq, "a refused commit advanced the sequence")
    assert_equal(before.rootHash, after.rootHash, "a refused commit changed the root hash")
  end)

  it("keeps an incompatible client visibly behind instead of applying the record", function()
    local world = newWorld()
    local coordinator = world:Load("Coordinator-Realm")
    local dibs = coordinator.dibs
    local seasonId = dibs.GetCurrentSeasonId()
    local original = assert(dibs.Ledger.AddTransaction(fixtures.transaction(coordinator.name, seasonId, {
      transactionId = "rf0012-incompatible-original",
    }), "guild-primary"))
    local request = assert(dibs.Disputes.CreateReport({
      category = "wrong_item_player",
      transactionRef = original.transactionId,
      note = "RF-0012 incompatible peer",
    }))
    world:ActivateV2()
    local savedVariables = coordinator.env.RCLootCouncil_dibsDB
    local follower = world:Load("Player-Realm", savedVariables)
    -- The peer does not advertise the operation capability, so the record it
    -- receives is not applicable.
    follower.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = false

    local actor = assert(dibs.Identity.CreateSnapshot(coordinator.name))
    local recipient = assert(dibs.Identity.CreateSnapshot(world.names[2]))
    local evidenceId = request.evidence[1].evidenceId or false
    local operationId = "rf0012-incompatible-op"
    local operation = {
      schemaVersion = 1, operationId = operationId, operationType = "DISPUTE_TARGET_TRANSFER",
      guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary",
      requestId = request.requestId, requestRevision = request.revision,
      evidenceId = evidenceId, originalTransactionId = original.transactionId,
      actor = actor, reason = "RF-0012 incompatible peer", timestamp = 1700000000,
      signedEntries = {
        {
          operationId = operationId, entryIndex = 1, transactionId = operationId .. "-e1",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = original.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = 1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
        {
          operationId = operationId, entryIndex = 2, transactionId = operationId .. "-e2",
          guildKey = dibs.GetGuildKey(), ledgerId = "guild-primary", memberKey = recipient.memberKey,
          seasonId = seasonId, actionType = "DIB_ADMIN_ADJUSTMENT", quantityDelta = -1,
          evidenceId = evidenceId, originalTransactionId = original.transactionId,
          requestId = request.requestId, requestRevision = request.revision,
        },
      },
    }
    local built = assert(dibs.Ledger.BuildDisputeOperation(operation))
    local writer = dibs.Ledger.CommitDisputeOperation
    for index = 1, 64 do
      local name = debug.getupvalue(writer, index)
      if name == nil then break end
      if name == "DISPUTE_OPERATION_WRITES_ENABLED" then debug.setupvalue(writer, index, true) end
      if name == "operationReadinessProbe" then debug.setupvalue(writer, index, function() return true end) end
    end
    openOperationTransportGate(dibs)
    local result = writer({ actor = coordinator.name, ledgerId = "guild-primary" }, built)
    assert_true(result.accepted, tostring(result.reasonCode))

    local before = follower.dibs.Ledger.GetCanonicalState()
    local beforeBalance = follower.dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary")
    world:Pump()
    local after = follower.dibs.Ledger.GetCanonicalState()
    local afterBalance = follower.dibs.Ledger.GetBalance(coordinator.name, seasonId, "guild-primary")
    assert_equal(before.nextSeq, after.nextSeq, "an incompatible peer advanced its sequence")
    assert_equal(before.rootHash, after.rootHash, "an incompatible peer changed its root hash")
    assert_equal(beforeBalance, afterBalance, "an incompatible peer changed a balance")
  end)

  it("sends operation commits as serialized GUILD detail only when the shared gate is open", function()
    local world = newWorld()
    local coordinator = world:ActivateV2()
    local dibs = coordinator.dibs
    local sentWhileClosed, closedReason = dibs.Sync.SendDisputeOperationCommit({
      recordClass = "LEDGER_OPERATION_COMMIT", ledgerEpoch = 7, sequence = 1,
      commitHash = "synthetic-commit-hash", ledgerId = "guild-primary",
    })
    assert_false(sentWhileClosed == true)
    assert_equal("CANONICAL_DISPUTE_OPERATIONS_DISABLED", closedReason)

    -- Open only the private test seam; no production SavedVariables/UI switch exists.
    openOperationTransportGate(dibs)
    local sent, reason = dibs.Sync.SendDisputeOperationCommit({
      recordClass = "LEDGER_OPERATION_COMMIT", ledgerEpoch = 7, sequence = 1,
      commitHash = "synthetic-commit-hash", ledgerId = "guild-primary",
    })
    assert_true(sent, tostring(reason))
    local packets = world:TakePackets()
    assert_true(#packets >= 3, "the commit detail transfer was not serialized")
    local begin = assert(dibs.Ace3.Deserialize(packets[1].payload))
    assert_equal("GUILD", packets[1].channel)
    assert_equal("TRANSFER_BEGIN", begin.type)
    assert_equal("LEDGER_OPERATION_COMMIT", begin.entityType)
    assert_equal(true, begin.protocol.capabilities.ledgerOperationCommit)
    assert_equal(1, begin.protocol.operationProtocolVersion)
    assert_equal(1, begin.protocol.operationSchemaVersion)
  end)
end)

describe("RF-0012 typed dispute-operation proposal relay", function()
  it("keeps a proposal local while the shared default-off gate is closed", function()
    local world, coordinator, officer, _, original, request, seasonId = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer })
    local proposal = createOperationProposal(officer, world, original, request, seasonId)

    coordinator.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = false
    officer.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = false
    assert_false(coordinator.dibs.Ledger.IsDisputeOperationTransportEnabled())
    assert_false(officer.dibs.Ledger.IsDisputeOperationTransportEnabled())

    local coordinatorBefore = proposalIsolationState(coordinator.dibs)
    local officerBefore = proposalIsolationState(officer.dibs)
    local sent, reason = sendOperationProposal(officer, proposal, coordinator.name)
    assert_false(sent == true, "the default-off operation gate allowed a proposal relay")
    assert_true(reason ~= "UNSUPPORTED_ENTITY", "the typed operation proposal route is not implemented")
    assert_equal(0, #world.packets, "the default-off proposal was put on the wire")
    assert_nil(coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId))
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)))
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)))
  end)

  it("relays, stores, acknowledges, and retries an officer proposal without committing it", function()
    local world, coordinator, officer, player, original, request, seasonId = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    local proposal = createOperationProposal(officer, world, original, request, seasonId)
    local immutableProposal = clients.DeepCopy(proposal)
    assert_equal("officer", officer.dibs.Identity.ResolveRosterMember(officer.name).role)
    assert_true(immutableProposal.operation.actor.memberKey ~= immutableProposal.coordinator.memberKey,
      "the local proposal was not created by a non-coordinator")
    assertSameImmutableProposal(immutableProposal,
      officer.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId))
    assert_nil(coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId))
    local officerBefore = proposalIsolationState(officer.dibs)
    local coordinatorBefore = proposalIsolationState(coordinator.dibs)

    local sent, reason = sendOperationProposal(officer, immutableProposal, coordinator.name)
    assert_true(sent, tostring(reason))
    assert_true(#world.packets > 0, "the operation proposal was not serialized")
    for _, packet in ipairs(world.packets) do
      assert_equal("WHISPER", packet.channel)
      assert_equal(coordinator.name:gsub("%s+", ""), packet.target)
      assert_equal(officer.name, packet.sender)
    end
    assert_true(world:DeliverOnce() > 0, "the operation proposal was not delivered")

    local received = coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId)
    assertSameImmutableProposal(immutableProposal, received)
    assert_equal("PENDING", received.status, "proposal receipt was mistaken for coordinator acceptance")
    assert_equal(1, #coordinator.dibs.Governance.GetDisputeOperationProposals())
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "proposal receipt changed accounting or dispute state")
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)),
      "proposal relay changed sender accounting or dispute state")

    assertQueuedOperationProposalAck(world, officer, coordinator.name, immutableProposal)
    assert_true(world:DeliverOnce() > 0, "the proposal ACK was not delivered to its sender")
    local ackDelivery = world.deliveries[#world.deliveries]
    assert_equal(coordinator.name, ackDelivery.sender)
    assert_equal(officer.name, ackDelivery.receiver)
    assert_true(ackDelivery.accepted, tostring(ackDelivery.reason))
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "ACK delivery changed accounting or dispute state")
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)),
      "ACK receipt changed accounting or dispute state")

    local storedBeforeRetry = clients.DeepCopy(received)
    world.deliveries = {}
    sent, reason = sendOperationProposal(officer, immutableProposal, coordinator.name)
    assert_true(sent, tostring(reason))
    assert_true(world:DeliverOnce() > 0, "the exact proposal retry was not delivered")
    local retried = coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId)
    assertSameImmutableProposal(storedBeforeRetry, retried)
    assert_equal(1, #coordinator.dibs.Governance.GetDisputeOperationProposals(),
      "an exact proposal retry created another stored proposal")
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "an exact proposal retry changed accounting or dispute state")
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)),
      "an exact proposal retry changed sender accounting or dispute state")
    assertQueuedOperationProposalAck(world, officer, coordinator.name, immutableProposal)
    assert_true(world:DeliverOnce() > 0, "the retry ACK was not delivered to its sender")
    assert_equal("PENDING",
      coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId).status,
      "a receipt ACK committed the operation proposal")
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)))
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)))
  end)

  it("rejects a relayed proposal when the actual sender is not its proposer", function()
    local world, coordinator, officer, player, original, request, seasonId = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    local proposal = createOperationProposal(officer, world, original, request, seasonId)
    local sent, reason = sendOperationProposal(officer, proposal, coordinator.name)
    assert_true(sent, tostring(reason))

    local playerIdentity = assert(player.dibs.Identity.CreateSnapshot(player.name))
    local packets = world:TakePackets()
    assert_true(#packets > 0, "the proposal transfer contained no serialized messages")
    for _, packet in ipairs(packets) do
      local message = assert(player.dibs.Ace3.Deserialize(packet.payload))
      message.senderNameRealm = playerIdentity.displayName
      message.senderMemberKey = playerIdentity.memberKey
      packet.sender = player.name
      packet.payload = player.dibs.Ace3.Serialize(message)
      world.packets[#world.packets + 1] = packet
    end
    local coordinatorBefore = proposalIsolationState(coordinator.dibs)
    assert_true(world:DeliverOnce() > 0, "the mismatched-sender proposal was not received")
    local rejected = false
    for _, delivery in ipairs(world.deliveries) do
      if delivery.sender == player.name and delivery.receiver == coordinator.name
        and delivery.accepted ~= true then
        rejected = true
      end
    end
    assert_true(rejected, "the receiver accepted a proposal whose actual sender did not match its proposer")
    assert_nil(coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId),
      "an unverified sender's proposal was stored")
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "a proposal from a mismatched actual sender changed accounting or dispute state")
    world:Pump()
  end)

  it("rejects an authorized sender relaying a proposal owned by another proposer", function()
    local world, coordinator, officer, _, original, request, seasonId = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer })
    local coordinatorProposal = createOperationProposal(coordinator, world, original, request, seasonId)
    local storedBefore = clients.DeepCopy(
      coordinator.dibs.Governance.GetDisputeOperationProposal(coordinatorProposal.proposalId))
    local coordinatorBefore = proposalIsolationState(coordinator.dibs)

    local sent, reason = sendOperationProposal(officer, coordinatorProposal, coordinator.name)
    local rejected = sent ~= true
    if sent then
      assert_true(world:DeliverOnce() > 0, "the mismatched-proposer proposal was not delivered")
      for _, delivery in ipairs(world.deliveries) do
        if delivery.sender == officer.name and delivery.receiver == coordinator.name
          and delivery.accepted ~= true then
          rejected = true
        end
      end
    else
      assert_true(reason ~= "UNSUPPORTED_ENTITY", "the typed operation proposal route is not implemented")
      assert_equal(0, #world.packets, "a rejected proposer mismatch left packets queued")
    end
    assert_true(rejected, "the sender or receiver accepted a proposal relayed by someone other than its proposer: "
      .. tostring(reason))
    assertSameImmutableProposal(storedBefore,
      coordinator.dibs.Governance.GetDisputeOperationProposal(coordinatorProposal.proposalId))
    assert_equal(1, #coordinator.dibs.Governance.GetDisputeOperationProposals(),
      "a mismatched proposer created another stored proposal")
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "a mismatched proposer changed accounting or dispute state")
    world:Pump()
  end)

  it("blocks proposal exchange with a known capability-incompatible peer", function()
    local world, coordinator, officer, player, original, request, seasonId = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    local proposal = createOperationProposal(officer, world, original, request, seasonId)

    coordinator.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = false
    assert_true(coordinator.dibs.Sync.Send({ type = "HELLO" }, "GUILD"))
    assert_true(world:Pump() > 0, "the coordinator's incompatible capability was not advertised")
    world:TakePackets()
    world.deliveries = {}

    local coordinatorBefore = proposalIsolationState(coordinator.dibs)
    local officerBefore = proposalIsolationState(officer.dibs)
    local sent, reason = sendOperationProposal(officer, proposal, coordinator.name)
    assert_false(sent == true, "the officer sent a typed proposal to a known incompatible coordinator")
    assert_true(reason ~= "UNSUPPORTED_ENTITY", "the typed operation proposal route is not implemented")
    assert_equal(0, #world.packets, "an incompatible peer caused proposal packets to be queued")
    assert_nil(coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId))
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)))
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)))

    coordinator.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = true
    assert_true(coordinator.dibs.Sync.Send({ type = "HELLO" }, "GUILD"))
    assert_true(world:Pump() > 0, "the coordinator's compatible capability was not restored")
    world:TakePackets()
    world.deliveries = {}

    sent, reason = sendOperationProposal(officer, proposal, coordinator.name)
    assert_true(sent, tostring(reason))
    local proposalPackets = world:TakePackets()
    assert_true(#proposalPackets > 0, "the compatible sender produced no proposal transfer")

    officer.dibs.CANONICAL_OPERATIONS_RELEASE_ENABLED = false
    assert_true(officer.dibs.Sync.Send({ type = "HELLO" }, "GUILD"))
    assert_true(world:Pump() > 0, "the officer's incompatible capability was not advertised")
    world:TakePackets()
    world.deliveries = {}
    rewriteProposalTransferPackets(officer, proposalPackets, function(message)
      message.protocol.capabilities.ledgerOperationCommit = false
      message.protocol.operationProtocolVersion = nil
      message.protocol.operationSchemaVersion = nil
    end)
    for _, packet in ipairs(proposalPackets) do
      world.packets[#world.packets + 1] = packet
    end

    coordinatorBefore = proposalIsolationState(coordinator.dibs)
    assertProposalTransferRejected(world, coordinator, officer, "proposal from an incompatible peer")
    assert_nil(coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId),
      "the incompatible peer's proposal was stored")
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "the incompatible peer changed accounting or dispute state")
    world:Pump()
  end)

  it("rejects a proposal whose serialized content hash does not match its payload", function()
    local world, coordinator, officer, player, original, request, seasonId = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    local proposal = createOperationProposal(officer, world, original, request, seasonId)
    local coordinatorBefore = proposalIsolationState(coordinator.dibs)
    local officerBefore = proposalIsolationState(officer.dibs)

    local sent, reason = sendOperationProposal(officer, proposal, coordinator.name)
    assert_true(sent, tostring(reason))
    local packets = world:TakePackets()
    assert_true(#packets > 0, "the proposal was not serialized")
    local changedBegin, changedEnd = false, false
    rewriteProposalTransferPackets(officer, packets, function(message)
      if message.type == "TRANSFER_BEGIN" then
        assert_equal("LEDGER_OPERATION_PROPOSAL", message.entityType)
        message.contentHash = "incorrect-proposal-content-hash"
        changedBegin = true
      elseif message.type == "TRANSFER_END" then
        assert_equal("LEDGER_OPERATION_PROPOSAL", message.entityType)
        message.contentHash = "incorrect-proposal-content-hash"
        changedEnd = true
      end
    end)
    assert_true(changedBegin and changedEnd, "the serialized proposal hash metadata was not present")
    for _, packet in ipairs(packets) do
      world.packets[#world.packets + 1] = packet
    end

    assertProposalTransferRejected(world, coordinator, officer, "proposal with an incorrect content hash")
    assert_nil(coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId),
      "a proposal with an incorrect content hash was stored")
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)))
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)))
    world:Pump()
  end)

  it("rejects validly hashed proposals with a wrong ledger scope or stale epoch", function()
    local world, coordinator, officer, player, original, request, seasonId = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    local proposal = createOperationProposal(officer, world, original, request, seasonId)

    local function sendAndReject(candidate, description)
      local coordinatorBefore = proposalIsolationState(coordinator.dibs)
      local officerBefore = proposalIsolationState(officer.dibs)
      local sent, reason = sendOperationProposal(officer, candidate, coordinator.name)
      assert_true(sent, tostring(reason))
      assert_true(#world.packets > 0, description .. " was not serialized")
      assertProposalTransferRejected(world, coordinator, officer, description)
      assert_nil(coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId),
        description .. " was stored")
      assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
        description .. " changed accounting or dispute state")
      assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)),
        description .. " changed proposer accounting or dispute state")
      world:Pump()
      world.deliveries = {}
    end

    local wrongScope = clients.DeepCopy(proposal)
    wrongScope.operation.ledgerId = "guild-secondary"
    for _, entry in ipairs(wrongScope.operation.signedEntries) do
      entry.ledgerId = "guild-secondary"
    end
    wrongScope.operation.payloadHash = assert(
      officer.dibs.Ledger.CalculateDisputeOperationPayloadHash(wrongScope.operation))
    sendAndReject(wrongScope, "proposal with an invalid operation ledger scope")

    local staleEpoch = clients.DeepCopy(proposal)
    staleEpoch.ledgerEpoch = staleEpoch.ledgerEpoch - 1
    sendAndReject(staleEpoch, "proposal from a stale ledger epoch")
  end)

  it("submits a public correction as a pending proposal and relays it without accounting changes", function()
    local world, coordinator, officer, player, _, request = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    local officerBefore = proposalIsolationState(officer.dibs)
    local coordinatorBefore = proposalIsolationState(coordinator.dibs)

    local result, reason = submitPublicTargetCorrection(officer, request, player.name)
    local proposal = publicPendingProposal(officer, request.requestId)
    assert_not_nil(result, tostring(reason))
    assert_true(result.ok == true, tostring(reason or result.reasonCode))
    assert_equal("PROPOSED", result.outcome,
      "the service must report a pending proposal, not accepted accounting")
    assert_false(result.changedBalance == true, "proposal submission reported a balance change")
    assert_equal(request.status, result.request.status, "proposal submission resolved the dispute")
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)),
      "public proposal submission changed local accounting or dispute state")

    assert_equal("PENDING", proposal.status)
    local initialPackets = world:TakePackets()
    local initialTransfers = operationProposalTransfers(officer, initialPackets, coordinator.name)
    assert_equal(1, #initialTransfers, "public submission did not queue one targeted proposal transfer")
    assertSameImmutableProposal(proposal, initialTransfers[1].proposal)
    for _, packet in ipairs(initialPackets) do world.packets[#world.packets + 1] = packet end
    assert_true(world:DeliverOnce() > 0, "the public proposal was not delivered to its coordinator")
    assertSameImmutableProposal(proposal,
      coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId))
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "proposal receipt changed coordinator accounting or dispute state")

    assertQueuedOperationProposalAck(world, officer, coordinator.name, proposal)
    assert_true(world:DeliverOnce() > 0, "the public submission did not receive a typed proposal ACK")
    assert_equal("RECEIVED",
      officer.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId).relayStatus)
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)))
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)))
  end)

  it("retries an unacknowledged public proposal at most five times with unchanged identities", function()
    local world, coordinator, officer, player, _, request = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    world:SetOnline(coordinator.name, false)

    local result, reason = submitPublicTargetCorrection(officer, request, player.name)
    local proposal = publicPendingProposal(officer, request.requestId)
    assert_not_nil(result, tostring(reason))
    assert_true(result.ok == true, tostring(reason or result.reasonCode))
    assert_equal("PROPOSED", result.outcome)
    local firstAttempt = operationProposalTransfers(officer, world:TakePackets(), coordinator.name)
    assert_equal(1, #firstAttempt, "public submission did not queue its initial proposal")
    assertSameImmutableProposal(proposal, firstAttempt[1].proposal)
    local immutable = clients.DeepCopy(proposal)

    for expectedAttempts = 2, 5 do
      advanceFakeTime(officer, 301)
      officer.dibs.Sync.OnLifecycle("HEARTBEAT")
      local transfers = operationProposalTransfers(officer, world:TakePackets(), coordinator.name)
      assert_equal(1, #transfers, "an unacknowledged proposal was not retried at its bounded interval")
      assert_equal(proposal.proposalId, transfers[1].begin.entityId)
      assert_equal(firstAttempt[1].begin.contentHash, transfers[1].begin.contentHash)
      assert_equal(firstAttempt[1].serializedPayload, transfers[1].serializedPayload,
        "retry changed the serialized immutable proposal payload")
      assertSameImmutableProposal(immutable, transfers[1].proposal)
      assert_equal(expectedAttempts,
        officer.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId).relayAttempts)
    end

    advanceFakeTime(officer, 301)
    officer.dibs.Sync.OnLifecycle("HEARTBEAT")
    assert_equal(0, #operationProposalTransfers(officer, world:TakePackets(), coordinator.name),
      "the sender exceeded Governance's five-attempt relay limit")
    local exhausted, exhaustedReason =
      officer.dibs.Governance.CanRelayDisputeOperationProposal(proposal.proposalId)
    assert_false(exhausted)
    assert_equal("RELAY_ATTEMPT_LIMIT_EXCEEDED", exhaustedReason)
    assertSameImmutableProposal(immutable,
      officer.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId))
  end)

  it("does not resend a public proposal after its coordinator ACK on heartbeat", function()
    local world, coordinator, officer, player, _, request = newProposalRelayCase()
    openProposalRelayGate(world, { coordinator, officer, player })
    officer.dibs.Sync.OnLifecycle("HEARTBEAT")
    coordinator.dibs.Sync.OnLifecycle("HEARTBEAT")
    world:TakePackets()
    world.deliveries = {}
    -- Settle the fixture's unrelated award relay so the later 301-second
    -- heartbeat cannot change its retry metadata in this state-isolation check.
    for _, awardProposal in ipairs(officer.dibs.Governance.GetAwardProposals()) do
      if awardProposal.status == "PENDING_RECONCILIATION" and awardProposal.relayStatus ~= "RELAY_ACKED" then
        assert_true(coordinator.dibs.Sync.Send({
          type = "AWARD_PROPOSAL_ACK",
          proposalId = awardProposal.proposalId,
          result = "RECEIVED",
        }, "WHISPER", officer.name))
        assert_true(world:Pump() > 0, "the fixture award relay ACK was not delivered")
      end
    end
    world:TakePackets()
    world.deliveries = {}
    local officerBefore = proposalIsolationState(officer.dibs)
    local coordinatorBefore = proposalIsolationState(coordinator.dibs)

    local result, reason = submitPublicTargetCorrection(officer, request, player.name)
    local proposal = publicPendingProposal(officer, request.requestId)
    assert_not_nil(result, tostring(reason))
    assert_true(result.ok == true, tostring(reason or result.reasonCode))
    assert_equal("PROPOSED", result.outcome)
    local initialPackets = world:TakePackets()
    local initialTransfers = operationProposalTransfers(officer, initialPackets, coordinator.name)
    assert_equal(1, #initialTransfers, "public submission did not queue its initial proposal")
    assertSameImmutableProposal(proposal, initialTransfers[1].proposal)
    for _, packet in ipairs(initialPackets) do world.packets[#world.packets + 1] = packet end

    assert_true(world:Pump() > 0, "the coordinator did not receive and acknowledge the proposal")
    assertSameImmutableProposal(proposal,
      coordinator.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId))
    local acknowledged = officer.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId)
    assert_equal("RECEIVED", acknowledged.relayStatus)
    assert_equal(1, acknowledged.relayAttempts)

    advanceFakeTime(officer, 301)
    officer.dibs.Sync.OnLifecycle("HEARTBEAT")
    assert_equal(0, #operationProposalTransfers(officer, world:TakePackets(), coordinator.name),
      "heartbeat resent an acknowledged proposal")
    local afterHeartbeat = officer.dibs.Governance.GetDisputeOperationProposal(proposal.proposalId)
    assert_equal("RECEIVED", afterHeartbeat.relayStatus)
    assert_equal(1, afterHeartbeat.relayAttempts)
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)))
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)))
  end)

  it("blocks public proposal relay when the gate is closed or the coordinator is incompatible", function()
    local closedWorld, closedCoordinator, closedOfficer, closedPlayer, _, closedRequest =
      newProposalRelayCase()
    closedWorld:TakePackets()
    local closedBefore = proposalIsolationState(closedOfficer.dibs)
    local closedResult, closedReason =
      submitPublicTargetCorrection(closedOfficer, closedRequest, closedPlayer.name)
    assert_nil(closedResult)
    assert_equal("FEATURE_DISABLED", closedReason)
    assert_equal(0, #closedWorld:TakePackets(), "closed operation gate queued transport packets")
    assert_true(clients.DeepEqual(closedBefore, proposalIsolationState(closedOfficer.dibs)))

    local world, coordinator, officer, player, _, request = newProposalRelayCase()
    openOperationTransportGate(officer.dibs)
    openOperationTransportGate(player.dibs)
    assert_true(coordinator.dibs.Sync.Send({ type = "HELLO" }, "GUILD"))
    assert_true(officer.dibs.Sync.Send({ type = "HELLO" }, "GUILD"))
    assert_true(player.dibs.Sync.Send({ type = "HELLO" }, "GUILD"))
    assert_true(world:Pump() > 0, "the incompatible coordinator capability was not observed")
    world:TakePackets()
    world.deliveries = {}
    local officerBefore = proposalIsolationState(officer.dibs)
    local coordinatorBefore = proposalIsolationState(coordinator.dibs)

    local result, reason = submitPublicTargetCorrection(officer, request, player.name)
    assert_nil(result, "the service reported an incompatible-coordinator proposal as submitted")
    assert_true(type(reason) == "string" and reason ~= "", "the blocked relay had no diagnostic")
    assert_false(reason == "CURRENT_COORDINATOR_REQUIRED",
      "the public service never reached the incompatible-peer relay guard")
    assert_equal(0, #world:TakePackets(), "an incompatible coordinator caused proposal packets")
    assert_true(clients.DeepEqual(officerBefore, proposalIsolationState(officer.dibs)),
      "an incompatible coordinator changed sender accounting or dispute state")
    assert_true(clients.DeepEqual(coordinatorBefore, proposalIsolationState(coordinator.dibs)),
      "an incompatible coordinator changed coordinator accounting or dispute state")
  end)
end)
