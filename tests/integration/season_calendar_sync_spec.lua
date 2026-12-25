local loader = require("helpers.load_addon")
local GM, PLAYER, OFFICER = "Coordinator-Realm", "Player-Realm", "Officer-Realm"
local ENTITY = "SEASON_CALENDAR_OPERATION"

-- Load the shipped serializer read-only, without replacing the harness LibStub.
local function realSerializer()
  local library = {}
  local environment = setmetatable({ LibStub = { NewLibrary = function() return library end } }, { __index = _G })
  local path = "src/libs/AceSerializer-3.0/AceSerializer-3.0.lua"
  local chunk
  if setfenv then
    chunk = assert(loadfile(path))
    setfenv(chunk, environment)
  else
    chunk = assert(loadfile(path, "t", environment))
  end
  chunk()
  return library
end
local serializer = realSerializer()
local function encode(value) return serializer:Serialize(value) end

local function loadClient(player, saved)
  local dibs = select(2, loader.load({ withAce3 = true, savedVariables = saved, wow = {
    playerName = player, guildLeader = player == GM,
    guildMembers = { GM, PLAYER, OFFICER }, guildRankIndices = { [1] = 0, [2] = 3, [3] = 1 },
  } }))
  assert(loadfile("src/modules/RaidCalendar.lua"))()
  assert(loadfile("src/modules/SeasonCalendar.lua"))()
  dibs.Ace3.Serialize = encode
  dibs.Ace3.Deserialize = function(raw)
    local ok, value = serializer:Deserialize(raw)
    return ok and value or nil
  end
  dibs.calendarSent = {}
  dibs.Ace3.SendComm = function(prefix, envelope, channel, target)
    dibs.calendarSent[#dibs.calendarSent + 1] = {
      prefix = prefix, raw = encode(envelope), channel = channel, target = target,
    }
    return true
  end
  return dibs
end

local function prepare(player)
  local dibs = loadClient(GM)
  assert_true(dibs.Governance.AdoptInitial(nil, { reason = "calendar transport test",
    officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
    policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
  assert_true(dibs.OperationalPolicy.AdoptInitial(nil,
    { allowPublicPreDibs = true, preDibModes = {} }, "calendar transport test"))
  assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = true }, nil, "enable roster"))
  -- D3: received-operation validation now reaches season scoping, so the
  -- replicated season must exist as it would after a real roster sync.
  local db = dibs.GetDB()
  db.seasonalRoster = db.seasonalRoster or {}
  db.seasonalRoster.seasons = db.seasonalRoster.seasons or {}
  db.seasonalRoster.seasons["season-1"] = { currentRevision = 1,
    revisions = { ["1"] = { lifecycleState = "ACTIVE" } } }
  return loadClient(player or PLAYER, dibs.DeepCopy(_G.RCLootCouncil_dibsDB))
end

local function payload(dibs, id, revision, name)
  return { schema = 1, operation = {
    guildKey = dibs.GetGuildKey(), seasonId = "season-1", operationId = id or "calendar-op",
    entityType = "GROUP", entityId = "group-1", expectedRevision = revision or 0,
    data = { name = name or "Synthetic group" },
  } }
end

local function envelope(dibs, message, sender, mutate)
  local result = assert(dibs.Sync.BuildEnvelope(message))
  result.senderNameRealm, result.senderMemberKey = sender, sender:lower()
  if mutate then mutate(result) end
  return result
end

local function deliver(dibs, message, sender, mutate, channel)
  local raw = encode(envelope(dibs, message, sender or GM, mutate))
  return dibs.Sync.OnAddonMessage("DIBS", raw, channel or "GUILD", sender or GM)
end

local function start(dibs, body, id, sender, mutate, chunks)
  local raw = encode(body)
  local ok, reason = deliver(dibs, { type = "TRANSFER_BEGIN", transferId = id,
    entityType = ENTITY, entityId = body.operation.operationId,
    revision = body.operation.expectedRevision + 1,
    contentHash = dibs.Sync.CalculateContentHash(body),
    payloadHash = dibs.Sync.CalculateContentHash(raw), chunkCount = chunks or 1,
  }, sender, mutate)
  return ok, reason, raw
end

local function finish(dibs, body, id, sender, mutate)
  return deliver(dibs, { type = "TRANSFER_END", transferId = id, entityType = ENTITY,
    entityId = body.operation.operationId, revision = body.operation.expectedRevision + 1,
    contentHash = dibs.Sync.CalculateContentHash(body),
  }, sender, mutate)
end

local function transfer(dibs, body, id, sender, mutateEnd)
  local ok, reason, raw = start(dibs, body, id, sender)
  if not ok then return ok, reason end
  assert_true(deliver(dibs, { type = "TRANSFER_CHUNK", transferId = id, chunkIndex = 1, chunk = raw }, sender))
  return finish(dibs, body, id, sender, mutateEnd)
end

local function assertBlocked(dibs, body, id, expected, sender)
  local ok, reason = transfer(dibs, body, id, sender)
  assert_false(ok)
  assert_equal(expected, reason)
end

local function assertApplied(dibs, body, id, sender)
  local ok, reason = transfer(dibs, body, id, sender)
  assert_true(ok, tostring(reason))
  assert_equal("CALENDAR_OPERATION_APPLIED", reason)
end

describe("Season calendar bounded non-authoritative transport", function()
  it("advertises versioned transport only when the domain preflight exists", function()
    local dibs = prepare()
    local protocol = dibs.Sync.BuildEnvelope({ type = "HELLO" }).protocol
    assert_true(protocol.capabilities.calendarTransport)
    assert_equal(1, protocol.calendarProtocolVersion)
    assert_equal(1, protocol.calendarSchemaVersion)
    assert_nil(protocol.capabilities.calendarCommit)
    dibs.SeasonCalendar = nil
    assert_false(dibs.Sync.BuildEnvelope({ type = "HELLO" }).protocol.capabilities.calendarTransport)
  end)

  it("serializes the production send path and applies its received operation with the sender as actor", function()
    local dibs, senderSeen = prepare(OFFICER)
    local body = payload(dibs)
    local before = encode({ ledger = dibs.GetDB().ledger, seasons = dibs.GetDB().seasons,
      roster = dibs.GetDB().seasonalRoster, policy = dibs.GetDB().operationalPolicy })
    local applyRemote = dibs.SeasonCalendar.ApplyRemoteOperation
    dibs.SeasonCalendar.ApplyRemoteOperation = function(operation, sender)
      senderSeen = sender
      return applyRemote(operation, sender)
    end
    dibs.SeasonCalendar.ApplyLocalOperation = function() error("remote local-write bypass") end
    assert_true(deliver(dibs, { type = "HELLO" }, GM))
    local ok, reason = dibs.Sync.SendDetail(ENTITY, body.operation.operationId, 1,
      dibs.Sync.CalculateContentHash(body), body, GM)
    assert_true(ok, tostring(reason))
    assert_true(#dibs.calendarSent >= 3)
    for index, frame in ipairs(dibs.calendarSent) do
      assert_equal("GUILD", frame.channel)
      assert_nil(frame.target)
      local message = assert(dibs.Ace3.Deserialize(frame.raw))
      message.senderNameRealm, message.senderMemberKey = GM, GM:lower()
      local accepted, why = dibs.Sync.OnAddonMessage(frame.prefix, encode(message), frame.channel, GM)
      if index == #dibs.calendarSent then
        assert_true(accepted)
        assert_equal("CALENDAR_OPERATION_APPLIED", why)
      else
        assert_true(accepted, tostring(why))
      end
    end
    assert_equal(GM, senderSeen)
    local calendar = dibs.GetDB().seasonCalendar
    assert_not_nil(calendar)
    local group = calendar.seasons["season-1"].groups["group-1"]
    assert_not_nil(group)
    assert_equal("Synthetic group", group.data.name)
    assert_equal(GM:lower(), calendar.operations[body.operation.operationId].actor)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
    assert_true(dibs.Sync.GetSeasonCalendarTransportStatus().remoteApplyAvailable)
    assert_equal(before, encode({ ledger = dibs.GetDB().ledger, seasons = dibs.GetDB().seasons,
      roster = dibs.GetDB().seasonalRoster, policy = dibs.GetDB().operationalPolicy }))
  end)

  it("requires a known compatible target without a legacy whisper fallback", function()
    local dibs = prepare(OFFICER)
    local body = payload(dibs)
    local function send(target)
      return dibs.Sync.SendDetail(ENTITY, body.operation.operationId, 1,
        dibs.Sync.CalculateContentHash(body), body, target)
    end
    local ok, reason = send(GM)
    assert_false(ok)
    assert_equal("CALENDAR_PEER_UNSUPPORTED", reason)
    assert_true(deliver(dibs, { type = "HELLO" }, GM,
      function(message) message.protocol.calendarSchemaVersion = 2 end))
    ok, reason = send(GM)
    assert_false(ok)
    assert_equal("CALENDAR_PEER_UNSUPPORTED", reason)
    assert_true(deliver(dibs, { type = "HELLO" }, GM,
      function(message) message.protocol.capabilities.guildDetail = false end))
    ok, reason = send(GM)
    assert_false(ok)
    assert_equal("GUILD_DETAIL_WHISPER_FALLBACK_DISABLED", reason)
    ok, reason = send(nil)
    assert_true(ok, tostring(reason))
    assert_true(#dibs.calendarSent >= 3)
  end)

  it("uses domain validation before sending and never transports live loot in a calendar body", function()
    local dibs = prepare()
    assert_true(deliver(dibs, { type = "HELLO" }, GM))
    local body = payload(dibs)
    body.operation.actor = GM
    local ok, reason = dibs.Sync.SendDetail(ENTITY, body.operation.operationId, 1,
      dibs.Sync.CalculateContentHash(body), body, GM)
    assert_false(ok)
    assert_equal("INVALID_OPERATION", reason)
    body.operation.actor = nil
    body.operation.data.votes = { synthetic = true }
    ok, reason = dibs.Sync.SendDetail(ENTITY, body.operation.operationId, 1,
      dibs.Sync.CalculateContentHash(body), body, GM)
    assert_false(ok)
    assert_equal("FORBIDDEN_LIVE_LOOT_DATA", reason)
    assertBlocked(dibs, body, "live-body", "FORBIDDEN_LIVE_LOOT_DATA")
    body.operation.data.votes = nil
    ok, reason = dibs.Sync.SendDetail(ENTITY, body.operation.operationId, 1,
      dibs.Sync.CalculateContentHash(body), body, GM)
    assert_false(ok)
    assert_equal("GUILD_ADMIN_REQUIRED", reason)
    assert_equal(0, #dibs.calendarSent)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
  end)

  it("revalidates operation replays and never turns a bare end replay into acceptance", function()
    local dibs = prepare()
    local body = payload(dibs)
    assertApplied(dibs, body, "first")
    local appliedCount = 0
    for _ in pairs(dibs.GetDB().seasonCalendar.operations) do appliedCount = appliedCount + 1 end
    assert_equal(1, appliedCount)
    local endMessage = envelope(dibs, { type = "TRANSFER_END", transferId = "first",
      entityType = ENTITY }, GM)
    for _ = 1, 2 do
      assert_false(dibs.Sync.OnAddonMessage("DIBS", encode(endMessage), "GUILD", GM))
    end
    local ok, reason = transfer(dibs, body, "second")
    assert_true(ok, tostring(reason))
    assert_equal("IDEMPOTENT_MESSAGE_REPLAY", reason)
    appliedCount = 0
    for _ in pairs(dibs.GetDB().seasonCalendar.operations) do appliedCount = appliedCount + 1 end
    assert_equal(1, appliedCount)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
    local saved = dibs.DeepCopy(_G.RCLootCouncil_dibsDB)
    dibs = loadClient(PLAYER, saved)
    local replayed, replayReason = transfer(dibs, body, "after-reload")
    assert_true(replayed, tostring(replayReason))
    assert_equal("IDEMPOTENT_MESSAGE_REPLAY", replayReason)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
  end)

  it("revalidates a buffered operation at completion instead of trusting buffered state", function()
    local dibs = prepare()
    local body = payload(dibs)
    local ok, _, raw = start(dibs, body, "state-invalidated")
    assert_true(ok)
    assert_true(deliver(dibs, {
      type = "TRANSFER_CHUNK", transferId = "state-invalidated", chunkIndex = 1, chunk = raw,
    }, GM))

    dibs.GetDB().seasonalRoster.seasons["season-1"] = nil

    local accepted, reason = finish(dibs, body, "state-invalidated")
    assert_false(accepted)
    assert_equal("SEASON_NOT_FOUND", reason)
    assert_nil(dibs.GetDB().seasonCalendar)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
  end)

  it("defers a buffered operation while authority is unverifiable and applies it once the roster settles", function()
    local dibs = prepare()
    local body = payload(dibs)
    local refresh = dibs.Identity.RefreshRoster
    dibs.Identity.RefreshRoster = function() return false, "ROSTER_UNAVAILABLE" end
    local ok, reason = transfer(dibs, body, "deferred")
    assert_false(ok)
    assert_equal("AUTHORITY_UNAVAILABLE", reason)
    assert_equal(1, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
    assert_nil(dibs.GetDB().seasonCalendar)
    dibs.Identity.RefreshRoster = refresh
    assert_true(deliver(dibs, { type = "HELLO" }, OFFICER))
    local second = payload(dibs, "unrelated-op", 0, "Other")
    second.operation.entityId = "group-unrelated"
    assertApplied(dibs, second, "trigger-sweep")
    local calendar = dibs.GetDB().seasonCalendar
    assert_not_nil(calendar.operations[body.operation.operationId])
    assert_not_nil(calendar.operations["unrelated-op"])
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
  end)

  it("retains divergent operation IDs and same-revision branches without replacing data", function()
    local dibs = prepare()
    assertApplied(dibs, payload(dibs, "same-id", 0, "One"), "one")
    assertBlocked(dibs, payload(dibs, "same-id", 0, "Two"), "two", "OPERATION_CONFLICT")
    assertBlocked(dibs, payload(dibs, "another-id", 0, "Three"), "three", "REVISION_CONFLICT")
    assertBlocked(dibs, payload(dibs, "future-id", 7, "Future"), "future", "REVISION_CONFLICT")
    local state = dibs.Sync.GetSeasonCalendarTransportStatus()
    assert_equal(3, #state.pending)
    assert_equal("CONFLICT", state.pending[1].status)
    assert_equal("CONFLICT", state.pending[2].status)
    assert_equal("PENDING", state.pending[3].status)
    assert_equal("Two", state.pending[1].payload.operation.data.name)
    assert_equal(8, state.pending[3].revision)
    assert_equal(7, state.pending[3].payload.operation.expectedRevision)
    local group = dibs.GetDB().seasonCalendar.seasons["season-1"].groups["group-1"]
    assert_not_nil(group)
    assert_equal("One", group.data.name)
    assert_equal(1, group.revision)
    assert_equal(dibs.GetDB().ledger and encode(dibs.GetDB().ledger), encode(dibs.GetDB().ledger))
    state.pending[1].payload.operation.data.name = "caller mutation"
    assert_equal("Two", dibs.Sync.GetSeasonCalendarTransportStatus().pending[1].payload.operation.data.name)
  end)

  it("rejects the actual low-rank transport sender and claimed author fields", function()
    local dibs, senderSeen = prepare()
    local applyRemote = dibs.SeasonCalendar.ApplyRemoteOperation
    dibs.SeasonCalendar.ApplyRemoteOperation = function(operation, sender)
      senderSeen = sender
      return applyRemote(operation, sender)
    end
    assertBlocked(dibs, payload(dibs), "player", "GUILD_ADMIN_REQUIRED", PLAYER)
    assert_equal(PLAYER, senderSeen)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
    local claimed = payload(dibs, "forged")
    claimed.operation.authorNameRealm = GM
    assertBlocked(dibs, claimed, "forged", "INVALID_OPERATION", GM)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
    local ok, reason = start(dibs, payload(dibs), "identity", PLAYER,
      function(message) message.senderNameRealm, message.senderMemberKey = GM, GM:lower() end)
    assert_false(ok)
    assert_equal("SENDER_MISMATCH", reason)
  end)

  it("prevents a low-rank guild sender from exhausting pending diagnostics or hiding administrative conflicts", function()
    local dibs = prepare()
    assert_true(dibs.Identity.RefreshRoster())
    assert_equal("player", dibs.Permissions.GetGuildRole(PLAYER))
    local limit = dibs.Sync.GetSeasonCalendarTransportStatus().capacity
    for index = 1, limit + 1 do
      assertBlocked(dibs, payload(dibs, "low-rank" .. index, 7), "low-rank" .. index,
        "GUILD_ADMIN_REQUIRED", PLAYER)
    end
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
    assertBlocked(dibs, payload(dibs, "gm-candidate", 7, "One"), "gm-candidate", "REVISION_CONFLICT", GM)
    assertBlocked(dibs, payload(dibs, "officer-candidate", 7, "Two"), "officer-candidate", "REVISION_CONFLICT", OFFICER)
    local before = encode(dibs.Sync.GetSeasonCalendarTransportStatus())
    assertBlocked(dibs, payload(dibs, "gm-candidate", 7, "Spoofed branch"), "low-rank-conflict",
      "GUILD_ADMIN_REQUIRED", PLAYER)
    local state = dibs.Sync.GetSeasonCalendarTransportStatus()
    assert_equal(before, encode(state))
    assert_equal(limit, state.capacity)
    assert_equal(2, #state.pending)
    assert_equal("CONFLICT", state.pending[1].status)
    assert_equal("CONFLICT", state.pending[2].status)
    assert_equal(GM, state.pending[1].sender)
    assert_equal(OFFICER, state.pending[2].sender)
    assert_nil(dibs.GetDB().seasonCalendar)
  end)

  it("rejects foreign guilds, non-roster senders and non-guild transport", function()
    local dibs = prepare()
    local ok, reason = start(dibs, payload(dibs), "foreign", GM,
      function(message) message.guildKey = "another-guild" end)
    assert_false(ok)
    assert_equal("GUILD_SCOPE_MISMATCH", reason)
    ok = start(dibs, payload(dibs), "outsider", "Unknown-Realm")
    assert_false(ok)
    local body = payload(dibs)
    local message = { type = "TRANSFER_BEGIN", entityType = ENTITY, transferId = "whisper" }
    ok, reason = deliver(dibs, message, GM, nil, "WHISPER")
    assert_false(ok)
    assert_equal("INVALID_TRANSPORT_CHANNEL", reason)
    body.operation.guildKey = "another-guild"
    assertBlocked(dibs, body, "foreign-body", "ENTITY_IDENTITY_MISMATCH")
  end)

  it("requires calendar capability and versions at both transfer boundaries", function()
    local dibs = prepare()
    for index, mutate in ipairs({
      function(message) message.protocol.capabilities.calendarTransport = nil end,
      function(message) message.protocol.calendarProtocolVersion = 2 end,
      function(message) message.protocol.calendarSchemaVersion = 2 end,
    }) do
      local ok, reason = start(dibs, payload(dibs), "unsupported" .. index, GM, mutate)
      assert_false(ok)
      assert_equal("CALENDAR_PEER_UNSUPPORTED", reason)
    end
    assertApplied(dibs, payload(dibs), "valid")
    local ok, reason = transfer(dibs, payload(dibs, "downgrade"), "downgrade", GM,
      function(message) message.protocol.capabilities.calendarTransport = nil end)
    assert_false(ok)
    assert_equal("CALENDAR_PEER_UNSUPPORTED", reason)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
  end)

  it("applies a received guild event through the same merge chain and rejects guild/raid hybrids", function()
    local dibs = prepare()
    -- FR-081: guild events are ordinary privileged entities for transport —
    -- the same validation, CAS and merge machinery applies unchanged.
    local body = payload(dibs, "guild-event-op", 0)
    body.operation.entityType = "EVENT"
    body.operation.entityId = "ge1"
    body.operation.data = { kind = "GUILD", title = "Social night", date = "2026-03-05",
      time = "20:30", timeBasis = "server", duration = 120 }
    assertApplied(dibs, body, "guild-event")
    local season = dibs.GetDB().seasonCalendar.seasons["season-1"]
    assert_equal("GUILD", season.events.ge1.data.kind)
    assert_equal("Social night", season.events.ge1.data.title)
    -- A hybrid shape fails validation remotely exactly as locally.
    local hybrid = payload(dibs, "hybrid-op", 0)
    hybrid.operation.entityType = "EVENT"
    hybrid.operation.entityId = "ge2"
    hybrid.operation.data = { kind = "GUILD", title = "Hybrid", groupId = "g1",
      date = "2026-03-05", time = "20:30", timeBasis = "server", duration = 120 }
    assertBlocked(dibs, hybrid, "hybrid", "INVALID_DATA", GM)
    assert_nil(season.events.ge2)
  end)

  it("rejects future payload schemas, inconsistent revisions and corrupt content", function()
    local dibs = prepare()
    local body = payload(dibs)
    body.schema = 2
    assertBlocked(dibs, body, "schema", "CALENDAR_SCHEMA_UNSUPPORTED")
    body = payload(dibs)
    local ok, _, raw = start(dibs, body, "revision", GM,
      function(message) message.revision = 2 end)
    assert_true(ok)
    assert_true(deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "revision", chunkIndex = 1, chunk = raw }, GM))
    local accepted, reason = deliver(dibs, { type = "TRANSFER_END", entityType = ENTITY,
      transferId = "revision" }, GM)
    assert_false(accepted)
    assert_equal("ENTITY_IDENTITY_MISMATCH", reason)
    ok, _, raw = start(dibs, body, "content", GM,
      function(message) message.contentHash = "forged" end)
    assert_true(ok)
    assert_true(deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "content", chunkIndex = 1, chunk = raw }, GM))
    accepted, reason = deliver(dibs, { type = "TRANSFER_END", entityType = ENTITY,
      transferId = "content" }, GM)
    assert_false(accepted)
    assert_equal("CONTENT_HASH_MISMATCH", reason)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
  end)

  it("retains missing chunks, refuses conflicting chunks and bounds aggregate bytes", function()
    local dibs = prepare()
    local body = payload(dibs)
    assert_true(start(dibs, body, "partial", GM, nil, 2))
    assert_true(deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "partial", chunkIndex = 2, chunk = "tail" }, GM))
    local ok, reason = finish(dibs, body, "partial")
    assert_false(ok)
    assert_equal("MISSING_TRANSFER_CHUNK", reason)
    ok, reason = deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "partial", chunkIndex = 2, chunk = "different" }, GM)
    assert_false(ok)
    assert_equal("CONFLICTING_CHUNK", reason)
    assert_nil(dibs.runtime.v2Transfers.partial)
    assert_true(start(dibs, body, "large", GM, nil, 2))
    assert_true(deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "large", chunkIndex = 1, chunk = string.rep("x", 8192) }, GM))
    ok, reason = deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "large", chunkIndex = 2, chunk = "x" }, GM)
    assert_false(ok)
    assert_equal("PAYLOAD_TOO_LARGE", reason)
    assert_nil(dibs.runtime.v2Transfers.large)
  end)

  it("preserves transfer ownership, duplicate begins and the eight-transfer quota", function()
    local dibs = prepare()
    local body = payload(dibs)
    assert_true(start(dibs, body, "owned"))
    local ok, reason = start(dibs, body, "owned")
    assert_true(ok)
    assert_equal("IDEMPOTENT_TRANSFER_BEGIN", reason)
    ok, reason = start(dibs, body, "owned", OFFICER)
    assert_false(ok)
    assert_equal("TRANSFER_ID_CONFLICT", reason)
    ok, reason = deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "owned", chunkIndex = 1, chunk = "stolen" }, OFFICER)
    assert_false(ok)
    assert_equal("INVALID_TRANSFER_CHUNK", reason)
    for index = 2, 8 do assert_true(start(dibs, body, "slot" .. index)) end
    ok, reason = start(dibs, body, "overflow")
    assert_false(ok)
    assert_equal("TRANSFER_CAPACITY", reason)
    ok, reason = start(dibs, body, "chunks", GM, nil, 17)
    assert_false(ok)
    assert_equal("INVALID_TRANSFER_BEGIN", reason)
  end)

  it("bounds unaccepted candidates without evicting earlier conflicts or operations", function()
    local dibs = prepare()
    local limit = dibs.Sync.GetSeasonCalendarTransportStatus().capacity
    for index = 1, limit do
      assertBlocked(dibs, payload(dibs, "operation" .. index, 7), "pending" .. index, "REVISION_CONFLICT")
    end
    assertBlocked(dibs, payload(dibs, "overflow", 7), "overflow", "CALENDAR_PENDING_CAPACITY")
    local state = dibs.Sync.GetSeasonCalendarTransportStatus()
    assert_equal(limit, #state.pending)
    assert_equal("operation1", state.pending[1].payload.operation.operationId)
    assert_nil(dibs.GetDB().seasonCalendar)
  end)

  it("rechecks feature and isolated contexts at receipt rather than accepting a buffered operation", function()
    local dibs = prepare()
    local body = payload(dibs)
    local ok, _, raw = start(dibs, body, "disabled")
    assert_true(ok)
    assert_true(deliver(dibs, { type = "TRANSFER_CHUNK", transferId = "disabled", chunkIndex = 1, chunk = raw }, GM))
    dibs.FeatureRegistry.RequireEnabled = function() return false end
    local accepted, reason = finish(dibs, body, "disabled")
    assert_false(accepted)
    assert_equal("MODULE_DISABLED", reason)
    dibs.FeatureRegistry.RequireEnabled = function() return true end
    dibs.DeveloperSandbox.IsActive = function() return true end
    ok, reason = start(dibs, body, "sandbox")
    assert_false(ok)
    assert_equal("SANDBOX_ACTIVE", reason)
    dibs.DeveloperSandbox.IsActive = function() return false end
    dibs.IndependentRaid.IsSessionActive = function() return true end
    ok, reason = start(dibs, body, "independent")
    assert_false(ok)
    assert_equal("INDEPENDENT_RAID_ACTIVE", reason)
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
  end)

  it("requests missing operations advertised in a digest and serves them to fetching peers", function()
    local dibs = prepare()
    assert_true(deliver(dibs, { type = "HELLO" }, GM))
    local missing = payload(dibs, "catch-up-op")
    local digest = { type = "DIGEST", entityType = ENTITY, entityId = "operations",
      revision = 1, index = { "catch-up-op" } }
    digest.contentHash = dibs.Sync.CalculateContentHash(digest.index)
    local ok, reason = deliver(dibs, digest, GM)
    assert_true(ok, tostring(reason))
    assert_equal("SEASON_CALENDAR_DETAIL_REQUESTED", reason)
    local fetch
    for _, frame in ipairs(dibs.calendarSent) do
      local message = assert(dibs.Ace3.Deserialize(frame.raw))
      if message.type == "DETAIL_FETCH" then fetch = message end
    end
    assert_not_nil(fetch)
    assert_equal(1, #fetch.requests)
    assert_equal(ENTITY, fetch.requests[1].entityType)
    assert_equal("catch-up-op", fetch.requests[1].entityId)

    -- The holding peer serves the fetch on the guild channel; the requester
    -- then applies the delivered operation through the normal transfer path.
    local holder = prepare(GM)
    assertApplied(holder, missing, "seed")
    assert_not_nil(holder.GetDB().seasonCalendar.operations["catch-up-op"])
    holder.calendarSent = {}
    local fetchEnvelope = envelope(holder, fetch, PLAYER)
    holder.Sync.OnAddonMessage("DIBS", encode(fetchEnvelope), "GUILD", PLAYER)
    local served = {}
    for _, frame in ipairs(holder.calendarSent) do
      served[#served + 1] = assert(holder.Ace3.Deserialize(frame.raw))
    end
    assert_true(#served >= 3)
    assert_equal("TRANSFER_BEGIN", served[1].type)
    assert_equal(ENTITY, served[1].entityType)
    assert_equal("catch-up-op", served[1].entityId)
  end)

  it("stays current when the digest matches the local operation index and rejects corrupt digests", function()
    local dibs = prepare()
    assert_true(deliver(dibs, { type = "HELLO" }, GM))
    local body = payload(dibs, "held-op")
    assertApplied(dibs, body, "held")
    dibs.calendarSent = {}
    local digest = { type = "DIGEST", entityType = ENTITY, entityId = "operations",
      revision = 1, index = { "held-op" } }
    digest.contentHash = dibs.Sync.CalculateContentHash(digest.index)
    local ok, reason = deliver(dibs, digest, GM)
    assert_true(ok, tostring(reason))
    assert_equal("SEASON_CALENDAR_CURRENT", reason)
    for _, frame in ipairs(dibs.calendarSent) do
      local message = assert(dibs.Ace3.Deserialize(frame.raw))
      assert_not_equal("DETAIL_FETCH", message.type)
    end
    local corrupt = { type = "DIGEST", entityType = ENTITY, entityId = "operations",
      revision = 1, index = { "held-op" }, contentHash = "forged" }
    local rejected, rejectReason = deliver(dibs, corrupt, GM)
    assert_false(rejected)
    assert_equal("INVALID_CALENDAR_DIGEST", rejectReason)
    local incapable = { type = "DIGEST", entityType = ENTITY, entityId = "operations",
      revision = 1, index = { "other" } }
    incapable.contentHash = dibs.Sync.CalculateContentHash(incapable.index)
    rejected, rejectReason = deliver(dibs, incapable, GM,
      function(message) message.protocol.capabilities.calendarTransport = nil end)
    assert_false(rejected)
    assert_equal("INVALID_CALENDAR_DIGEST", rejectReason)
  end)

  it("builds a sorted digest of the local operation index only when operations exist", function()
    local dibs = prepare()
    assert_nil(dibs.Sync.BuildSeasonCalendarDigest())
    assertApplied(dibs, payload(dibs, "op-b"), "b")
    local second = payload(dibs, "op-a")
    second.operation.entityId = "group-second"
    assertApplied(dibs, second, "a")
    local digest = dibs.Sync.BuildSeasonCalendarDigest()
    assert_not_nil(digest)
    assert_equal("DIGEST", digest.type)
    assert_equal(2, digest.revision)
    assert_equal("op-a", digest.index[1])
    assert_equal("op-b", digest.index[2])
    assert_equal(dibs.Sync.CalculateContentHash(digest.index), digest.contentHash)
  end)

  it("does not persist pending operations when persistence becomes read-only", function()
    local dibs = prepare()
    local body = payload(dibs)
    dibs.GetPersistenceStatus = function() return { readOnly = true } end
    assertBlocked(dibs, body, "read-only", "PERSISTENCE_READ_ONLY")
    assert_equal(0, #dibs.Sync.GetSeasonCalendarTransportStatus().pending)
    assert_nil(dibs.GetDB().seasonCalendar)
  end)
end)
