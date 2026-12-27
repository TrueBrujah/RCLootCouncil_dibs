-- The runner has no skip primitive. Keep write-dependent scenarios registered
-- only when the real module reports availability; otherwise report each as
-- BLOCKED rather than counting an unexecuted assertion as a passing test.
local writeDependentIt = require("helpers.calendar_write_test")

describe("Season calendar local operational subset", function()
  local old, db, calendar, player, members, enabled, readOnly, guildName, guildKey
  local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
  end
  local function operation(kind, id, revision, opId, data, seasonId)
    return { guildKey = "realm:guild", seasonId = seasonId or "season-1", entityType = kind,
      entityId = id, expectedRevision = revision, operationId = opId, data = data }
  end
  local function group(id, opId)
    return operation("GROUP", id, 0, opId, { name = id })
  end
  local function event(id, opId)
    return operation("EVENT", id, 0, opId, { groupId = "g1", instanceId = "i1",
      date = "2026-02-28", time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" })
  end
  local function apply(op)
    local result, reason = calendar.ApplyLocalOperation(op)
    assert_not_nil(result, reason)
    return result
  end
  local function reject(code, op)
    local result, reason = calendar.ApplyLocalOperation(op)
    assert_nil(result)
    assert_equal(code, reason)
  end
  local function setupReferences()
    apply(group("g1", "group-1"))
    apply(operation("INSTANCE", "i1", 0, "instance-1", { name = "Raid" }))
  end
  local function setupSeries()
    setupReferences()
    apply(operation("SERIES", "s1", 0, "series-1", {
      groupId = "g1", instanceId = "i1", startDate = "2026-03-01", weekday = 7,
      time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" }))
  end
  local function occurrence(original, opId, date)
    return operation("OCCURRENCE", "s1#" .. original, 0, opId, {
      seriesId = "s1", seriesRevision = 1, originalDate = original, cancelled = false,
      date = date, time = "21:00", timeBasis = "server", duration = 120, difficulty = "NORMAL" })
  end
  local function weeklyRule()
    return { groupId = "g1", instanceId = "i1", startDate = "2026-03-01", weekday = 7,
      time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" }
  end
  local function fixtureRecord(id, data, revision)
    return { guildKey = "realm:guild", seasonId = "season-1", id = id,
      revision = revision or 1, data = copy(data) }
  end
  local function fixtureReferences()
    db.seasonCalendar = { schema = 1, guildKey = "realm:guild", seasons = {
      ["season-1"] = { groups = { g1 = fixtureRecord("g1", { name = "g1" }) },
        instances = { i1 = fixtureRecord("i1", { name = "Raid" }) }, events = {} },
    }, operations = {}, audit = {}, operationCount = 0 }
  end
  local function fixtureSeries()
    fixtureReferences()
    db.seasonCalendar.seasons["season-1"].series = { s1 = fixtureRecord("s1", weeklyRule()) }
  end
  local function fixtureOccurrence(id, data)
    local season = db.seasonCalendar.seasons["season-1"]
    season.occurrences = season.occurrences or {}
    season.occurrences[id] = fixtureRecord(id, data)
  end

  before_each(function()
    old = { Dibs = _G.Dibs, IsInGuild = _G.IsInGuild, GetGuildInfo = _G.GetGuildInfo,
      GetRealmName = _G.GetRealmName, GetNumGuildMembers = _G.GetNumGuildMembers,
      GetGuildRosterInfo = _G.GetGuildRosterInfo, IsGuildLeader = _G.IsGuildLeader }
    player, enabled, readOnly, guildName, guildKey = "Gm-Realm", true, false, "Guild", "realm:guild"
    members = { { "Gm-Realm", 0 }, { "Officer-Realm", 2 }, { "Player-Realm", 3 } }
    db = { settings = { officerRankIndices = { ["2"] = true } },
      seasonalRoster = { seasons = {
        ["season-1"] = { currentRevision = 1, revisions = { ["1"] = {} }, enrollments = { p = { value = "untouched" } } },
        ["season-2"] = { currentRevision = 1, revisions = { ["1"] = {} } },
      } }, ledger = { sentinel = true }, policy = { sentinel = true } }
    _G.IsInGuild = function() return guildName ~= nil end
    _G.GetGuildInfo = function() return guildName end
    _G.GetRealmName = function() return "Realm" end
    _G.GetNumGuildMembers = function() return #members end
    _G.GetGuildRosterInfo = function(index)
      local member = members[index]
      return member[1], "Rank", member[2]
    end
    _G.IsGuildLeader = function() return player == "Gm-Realm" end
    _G.Dibs = {
      DeepCopy = copy, GetDB = function() return db end,
      GetPlayerName = function() return player end, GetGuildKey = function() return guildKey end,
      GetTimestamp = function() return 123 end,
      GetPersistenceStatus = function() return { readOnly = readOnly } end,
      SeasonalRoster = { CheckReady = function() return enabled, "MODULE_DISABLED" end,
        GetSeasonLifecycle = function() return { readOnly = false } end },
    }
    assert(loadfile("src/modules/Identity.lua"))()
    assert(loadfile("src/modules/Permissions.lua"))()
    assert(loadfile("src/modules/RaidCalendar.lua"))()
    assert(loadfile("src/modules/SeasonCalendar.lua"))()
    calendar = _G.Dibs.SeasonCalendar
  end)

  after_each(function()
    for key, value in pairs(old) do _G[key] = value end
    for _, key in ipairs({ "Dibs", "IsInGuild", "GetGuildInfo", "GetRealmName",
      "GetNumGuildMembers", "GetGuildRosterInfo", "IsGuildLeader" }) do
      if old[key] == nil then _G[key] = nil end
    end
  end)

  it("grants local writes only to roster-verified privileged actors", function()
    player = "Player-Realm"
    assert_true(_G.Dibs.Identity.RefreshRoster())
    local available = calendar.GetLocalWriteAvailability()
    assert_true(available)
    reject("GUILD_ADMIN_REQUIRED", group("g1", "op1"))
    assert_nil(db.seasonCalendar)
    player = "Gm-Realm"
    assert_true(_G.Dibs.Identity.RefreshRoster())
    apply(group("g1", "op1"))
    player = "Officer-Realm"
    assert_true(_G.Dibs.Identity.RefreshRoster())
    apply(group("g2", "op2"))
    assert_not_nil(db.seasonCalendar.seasons["season-1"].groups.g1)
    assert_not_nil(db.seasonCalendar.seasons["season-1"].groups.g2)
  end)

  it("keeps all calendar entity and recurrence-scope writes fail-closed without fresh authority", function()
    fixtureSeries()
    local season = db.seasonCalendar.seasons["season-1"]
    season.events.e1 = fixtureRecord("e1", { groupId = "g1", instanceId = "i1",
      date = "2026-03-01", time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" })
    fixtureOccurrence("s1#2026-03-01", {
      seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = false,
      date = "2026-04-10", time = "21:00", timeBasis = "server", duration = 120, difficulty = "NORMAL" })
    db.seasonalRoster.seasons["season-1"].enrollments.p = { enrollmentId = "p", seasonId = "season-1" }

    local successor = weeklyRule()
    successor.startDate = "2026-03-15"
    local occurrenceEdit = operation("OCCURRENCE", "s1#2026-03-01", 1, "occurrence-edit", {
      seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = true })
    local seriesEdit = operation("SERIES", "s1", 1, "series-edit", weeklyRule())
    seriesEdit.data.time = "22:15"
    local operations = {
      group("g2", "group-create"),
      operation("INSTANCE", "i2", 0, "instance-create", { name = "Other raid" }),
      operation("EVENT", "e2", 0, "event-create", { groupId = "g1", instanceId = "i1",
        date = "2026-03-01", time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" }),
      operation("SERIES", "s2", 0, "series-create", weeklyRule()),
      occurrenceEdit,
      seriesEdit,
      operation("SERIES_FUTURE", "s1", 1, "series-future-edit", {
        cutDate = "2026-03-15", successorId = "s2", successor = successor }),
      operation("EVENT_CANCEL", "e1", 1, "event-cancel", {}),
      operation("ASSIGNMENT", "a1", 0, "assignment-create", {
        groupId = "g1", enrollmentId = "p", active = true }),
    }
    local store, storeBefore = db.seasonCalendar, copy(db.seasonCalendar)
    local rosterBefore, ledgerBefore = copy(db.seasonalRoster), copy(db.ledger)
    local function same(a, b)
      if type(a) ~= type(b) then return false end
      if type(a) ~= "table" then return a == b end
      for key, value in pairs(a) do if not same(value, b[key]) then return false end end
      for key in pairs(b) do if a[key] == nil then return false end end
      return true
    end

    _G.GetNumGuildMembers = nil
    for _, op in ipairs(operations) do reject("AUTHORITY_UNAVAILABLE", op) end
    assert_true(db.seasonCalendar == store)
    assert_true(same(store, storeBefore))
    assert_true(same(db.seasonalRoster, rosterBefore))
    assert_true(same(db.ledger, ledgerBefore))
  end)

  it("denies writes even when roster, guild, persistence or feature availability is unknown", function()
    local op = group("g1", "op1")
    _G.GetNumGuildMembers = nil
    reject("AUTHORITY_UNAVAILABLE", op)
    _G.GetNumGuildMembers = function() return #members end
    enabled = false
    reject("MODULE_DISABLED", op)
    enabled, readOnly = true, true
    reject("PERSISTENCE_READ_ONLY", op)
    readOnly, guildName = false, nil
    reject("GUILD_UNAVAILABLE", op)
    assert_nil(db.seasonCalendar)
  end)

  it("commits privileged writes into an existing calendar and rejects demoted actors and divergent replays", function()
    local first = group("g1", "op1")
    db.seasonCalendar = { schema = 1, guildKey = guildKey, operationCount = 1,
      seasons = { ["season-1"] = { groups = { g1 = {
        guildKey = guildKey, seasonId = "season-1", id = "g1", revision = 1, data = { name = "g1" },
      } }, instances = {}, events = {} } },
      operations = { op1 = { actor = "gm-realm", operation = copy(first) } },
      audit = { { operationId = "op1", actor = "gm-realm", revision = 1 } } }
    -- An idempotent replay of the exact same operation neither mutates nor audits.
    assert_true(apply(first).idempotent)
    assert_equal(1, #db.seasonCalendar.audit)
    -- A divergent replay of the same operation id is a conflict, not a write.
    local divergent = copy(first)
    divergent.data.name = "Divergent"
    reject("OPERATION_CONFLICT", divergent)
    assert_equal("g1", db.seasonCalendar.seasons["season-1"].groups.g1.data.name)
    -- A currently privileged officer commits a new write.
    player = "Officer-Realm"
    assert_true(_G.Dibs.Identity.RefreshRoster())
    apply(group("g2", "op2"))
    assert_not_nil(db.seasonCalendar.seasons["season-1"].groups.g2)
    -- Once the live roster reflects the demotion, the former officer loses the privilege.
    members = { { "Gm-Realm", 0 }, { "Officer-Realm", 3 }, { "Player-Realm", 3 } }
    _G.Dibs.Identity.OnRosterChanged()
    reject("GUILD_ADMIN_REQUIRED", group("g3", "op3"))
    assert_nil(db.seasonCalendar.seasons["season-1"].groups.g3)
  end)

  it("projects isolated snapshots of an existing calendar while writes stay available", function()
    local function record(id, data)
      return { id = id, guildKey = guildKey, seasonId = "season-1", revision = 1, data = data }
    end
    db.seasonCalendar = { schema = 1, guildKey = guildKey, operationCount = 0, operations = {}, audit = {},
      seasons = { ["season-1"] = {
        groups = { g1 = record("g1", { name = "Group" }) },
        instances = { i1 = record("i1", { name = "Raid" }) },
        events = { e1 = record("e1", event("e1", "op").data) },
      } } }
    local choices = assert(calendar.GetChoices("season-1"))
    assert_equal("Group", choices.groups.g1)
    local rows = assert(calendar.ProjectMonth("season-1", 2026, 2))
    assert_equal(1, #rows)
    assert_equal("e1", rows[1].eventId)
    rows[1].date = "2026-03-01"
    assert_equal("2026-02-28", db.seasonCalendar.seasons["season-1"].events.e1.data.date)
    apply(event("e2", "op2"))
    assert_not_nil(db.seasonCalendar.seasons["season-1"].events.e2)
  end)

  it("validates remote operations from roster-verified privileged senders and rejects the rest", function()
    local op = group("g1", "op1")
    local result, reason = calendar.ValidateReceivedOperation(op, nil)
    assert_nil(result)
    assert_equal("AUTHORITY_UNAVAILABLE", reason)
    assert_true(_G.Dibs.Identity.RefreshRoster())
    assert_equal("gm", _G.Dibs.Permissions.GetGuildRole("Gm-Realm"))
    -- Privileged senders validate; validation itself applies nothing.
    for _, sender in ipairs({ "Gm-Realm", "Officer-Realm" }) do
      result, reason = calendar.ValidateReceivedOperation(op, sender)
      assert_not_nil(result, reason)
    end
    assert_nil(db.seasonCalendar)
    result, reason = calendar.ValidateReceivedOperation(op, "Player-Realm")
    assert_nil(result)
    assert_equal("GUILD_ADMIN_REQUIRED", reason)
    local malformed = copy(op)
    malformed.author = "Gm-Realm"
    result, reason = calendar.ValidateReceivedOperation(malformed, "Gm-Realm")
    assert_nil(result)
    assert_equal("INVALID_OPERATION", reason)
    local badEvent = event("e1", "e1-op")
    badEvent.data.date = "2026-02-29"
    result, reason = calendar.ValidateReceivedOperation(badEvent, "Gm-Realm")
    assert_nil(result)
    assert_equal("INVALID_DATA", reason)
    assert_nil(db.seasonCalendar)
  end)

  it("fails closed on unavailable or ambiguous remote sender eligibility without granting freshness", function()
    local op = group("g1", "op1")
    local result, reason = calendar.ValidateReceivedOperation(op, "Unknown-Realm")
    assert_nil(result)
    assert_equal("AUTHORITY_UNAVAILABLE", reason)
    members = { { "Gm-Realm", 3 }, { "Gm-Realm", 0 } }
    _G.Dibs.Identity.OnRosterChanged()
    result, reason = calendar.ValidateReceivedOperation(op, "Gm-Realm")
    assert_nil(result)
    assert_equal("AUTHORITY_UNAVAILABLE", reason)
    _G.GetNumGuildMembers = nil
    result, reason = calendar.ValidateReceivedOperation(op, "Officer-Realm")
    assert_nil(result)
    assert_equal("AUTHORITY_UNAVAILABLE", reason)
    assert_nil(db.seasonCalendar)
  end)

  writeDependentIt("retains revisions and audit history and rejects stale or divergent replay", function()
    local first = group("g1", "op1")
    apply(first)
    assert_true(apply(first).idempotent)
    local changed = copy(first)
    changed.data.name = "Divergent"
    reject("OPERATION_CONFLICT", changed)
    local second = operation("GROUP", "g1", 1, "op2", { name = "Renamed" })
    assert_equal(2, apply(second).revision)
    local stale = operation("GROUP", "g1", 1, "op3", { name = "Stale" })
    reject("REVISION_CONFLICT", stale)
    assert_equal(2, #db.seasonCalendar.audit)
    assert_equal("g1", db.seasonCalendar.audit[2].before.data.name)
    assert_equal(123, db.seasonCalendar.audit[2].timestamp)
    assert_equal("Renamed", db.seasonCalendar.seasons["season-1"].groups.g1.data.name)
    assert_equal("untouched", db.seasonalRoster.seasons["season-1"].enrollments.p.value)
    assert_true(db.ledger.sentinel)
    assert_true(db.policy.sentinel)
  end)

  writeDependentIt("preserves stored event versions and rejects missing or corrupted references before mutation", function()
    setupReferences()
    local original = event("e1", "event-1")
    apply(original)
    original.data.date = "2026-03-01"
    local edited = event("e1", "event-2")
    edited.expectedRevision, edited.data.date = 1, "2026-03-02"
    apply(edited)
    assert_equal("2026-02-28", db.seasonCalendar.audit[4].before.data.date)
    assert_equal("2026-03-02", db.seasonCalendar.audit[4].after.data.date)
    db.seasonCalendar.seasons["season-1"].groups.g1.seasonId = "season-2"
    local nextEdit = event("e1", "event-3")
    nextEdit.expectedRevision = 2
    reject("CALENDAR_SCHEMA_UNSUPPORTED", nextEdit)
    assert_equal(4, #db.seasonCalendar.audit)
    assert_equal(2, db.seasonCalendar.seasons["season-1"].events.e1.revision)
  end)

  writeDependentIt("fails closed for unavailable audit clock, sandbox and archived season", function()
    local op = group("g1", "op1")
    _G.Dibs.GetTimestamp = nil
    reject("TIME_UNAVAILABLE", op)
    _G.Dibs.GetTimestamp = function() return 123 end
    _G.Dibs.DeveloperSandbox = { IsActive = function() return true end }
    reject("SANDBOX_UNSUPPORTED", op)
    _G.Dibs.DeveloperSandbox.IsActive = function() return false end
    _G.Dibs.SeasonalRoster.GetSeasonLifecycle = function() return { readOnly = true } end
    reject("SEASON_READ_ONLY", op)
    assert_nil(db.seasonCalendar)
  end)

  writeDependentIt("rechecks persistence immediately before committing staged data", function()
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls >= 3 then readOnly = true end
      return getDB()
    end
    reject("PERSISTENCE_READ_ONLY", group("g1", "op1"))
    assert_nil(db.seasonCalendar)
  end)

  writeDependentIt("does not copy existing calendar history on each mutation", function()
    apply(group("g1", "op1"))
    local store, originalCopy = db.seasonCalendar, _G.Dibs.DeepCopy
    local audit, operations = store.audit, store.operations
    _G.Dibs.DeepCopy = function(value)
      assert_true(value ~= store and value ~= audit and value ~= operations)
      return originalCopy(value)
    end
    apply(operation("GROUP", "g1", 1, "op2", { name = "Renamed" }))
    assert_equal(audit, db.seasonCalendar.audit)
    assert_equal(operations, db.seasonCalendar.operations)
    assert_equal("g1", audit[2].before.data.name)
    assert_equal("Renamed", audit[2].after.data.name)
    assert_true(apply(group("g1", "op1")).idempotent)
    assert_equal(2, db.seasonCalendar.operationCount)
  end)

  writeDependentIt("preserves an existing store if persistence becomes read-only before commit", function()
    apply(group("g1", "op1"))
    local store, before = db.seasonCalendar, copy(db.seasonCalendar)
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls >= 3 then readOnly = true end
      return getDB()
    end
    reject("PERSISTENCE_READ_ONLY", operation("GROUP", "g1", 1, "op2", { name = "Renamed" }))
    assert_equal(store, db.seasonCalendar)
    assert_equal(before.operationCount, store.operationCount)
    assert_equal(before.seasons["season-1"].groups.g1.data.name, store.seasons["season-1"].groups.g1.data.name)
    assert_equal(#before.audit, #store.audit)
    assert_nil(store.operations.op2)
  end)

  writeDependentIt("validates punctual events, references and dates without prohibiting simultaneous events", function()
    reject("REFERENCE_NOT_FOUND", event("e1", "e1-op"))
    setupReferences()
    local bad = event("e1", "e1-op")
    bad.data.date = "2026-02-29"
    reject("INVALID_DATA", bad)
    bad.data.date, bad.data.time = "2026-02-28", "24:00"
    reject("INVALID_DATA", bad)
    bad.data.time, bad.data.duration = "20:30", 0
    reject("INVALID_DATA", bad)
    apply(event("e1", "e1-op"))
    apply(event("e2", "e2-op"))
    assert_equal("2026-02-28", db.seasonCalendar.seasons["season-1"].events.e2.data.date)
  end)

  it("returns isolated group and instance choices for the selected season", function()
    local missing, reason = calendar.GetChoices("season-1")
    assert_nil(missing)
    assert_equal("CALENDAR_NOT_INITIALIZED", reason)
    fixtureReferences()
    local choices = assert(calendar.GetChoices("season-1"))
    assert_equal("g1", choices.groups.g1)
    assert_equal("Raid", choices.instances.i1)
    choices.groups.g1 = "changed"
    assert_equal("g1", db.seasonCalendar.seasons["season-1"].groups.g1.data.name)
    local other, otherReason = calendar.GetChoices("season-2")
    assert_nil(other)
    assert_equal("CALENDAR_NOT_INITIALIZED", otherReason)
    db.seasonCalendar.seasons["season-1"].instances.i1.guildKey = "other:guild"
    local invalid, invalidReason = calendar.GetChoices("season-1")
    assert_nil(invalid)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", invalidReason)
  end)

  it("projects punctual events and weekly occurrences together without exposing mutable records", function()
    fixtureSeries()
    local punctual = event("e1", "event-1")
    punctual.data.date = "2026-03-08"
    db.seasonCalendar.seasons["season-1"].events.e1 = fixtureRecord("e1", punctual.data)
    local result = assert(calendar.ProjectMonth("season-1", 2026, 3))
    local foundEvent, foundSeries = false, false
    for _, item in ipairs(result) do
      if item.eventId == "e1" then
        foundEvent = true
        assert_equal(1, item.revision)
        assert_equal("2026-03-08", item.date)
        item.date = "tampered"
      elseif item.seriesId == "s1" and item.originalDate == "2026-03-08" then
        foundSeries = true
      end
    end
    assert_true(foundEvent and foundSeries)
    assert_equal("2026-03-08", db.seasonCalendar.seasons["season-1"].events.e1.data.date)
    db.seasonCalendar.seasons["season-1"].events.e1.data.date = "invalid"
    local invalid, reason = calendar.ProjectMonth("season-1", 2026, 3)
    assert_nil(invalid)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
  end)

  writeDependentIt("cancels punctual events with a revisioned tombstone and preserves audit history", function()
    setupReferences()
    apply(event("e1", "event-1"))
    local cancel = operation("EVENT_CANCEL", "e1", 1, "cancel-1", {})
    assert_equal(2, apply(cancel).revision)
    assert_true(apply(cancel).idempotent)
    local stored = db.seasonCalendar.seasons["season-1"].events.e1
    assert_true(stored.cancelled)
    assert_equal("2026-02-28", stored.data.date)
    assert_equal("2026-02-28", db.seasonCalendar.audit[4].before.data.date)
    assert_true(db.seasonCalendar.audit[4].after.cancelled)
    assert_equal(0, #assert(calendar.ProjectMonth("season-1", 2026, 2)))
    local edited = event("e1", "event-edit")
    edited.expectedRevision = 2
    reject("EVENT_CANCELLED", edited)
    cancel.operationId, cancel.expectedRevision = "cancel-2", 2
    reject("EVENT_CANCELLED", cancel)
    assert_equal(4, #db.seasonCalendar.audit)
    assert_true(db.ledger.sentinel)
  end)

  writeDependentIt("isolates seasons and refuses unknown schema or foreign guild without replacing data", function()
    setupReferences()
    local other = event("e1", "e1-op")
    other.seasonId = "season-2"
    reject("REFERENCE_NOT_FOUND", other)
    other.guildKey = "other:guild"
    reject("INVALID_OPERATION", other)
    local saved = db.seasonCalendar
    saved.schema = 999
    reject("CALENDAR_SCHEMA_UNSUPPORTED", group("g2", "op2"))
    assert_true(db.seasonCalendar == saved)
    assert_equal(999, saved.schema)
  end)

  it("fails closed for duplicate roster identities even when the last entry looks privileged", function()
    members = { { "Gm-Realm", 3 }, { "Gm-Realm", 0 } }
    _G.Dibs.Identity.OnRosterChanged()
    reject("AUTHORITY_UNAVAILABLE", group("g1", "op1"))
    assert_nil(db.seasonCalendar)
  end)

  it("projects 1000 simultaneous weekly series and mixed events without losing rows", function()
    fixtureReferences()
    local season = db.seasonCalendar.seasons["season-1"]
    season.series = {}
    for index = 1, 1000 do
      local id = "weekly-" .. index
      season.series[id] = fixtureRecord(id, weeklyRule())
    end
    local moved = operation("OCCURRENCE", "weekly-1#2026-03-01", 0, "move-weekly-1", {
      seriesId = "weekly-1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = false,
      date = "2026-04-10", time = "21:00", timeBasis = "server", duration = 120, difficulty = "NORMAL" })
    fixtureOccurrence(moved.entityId, moved.data)
    local punctual = event("single", "single-op")
    punctual.data.date = "2026-03-08"
    season.events.single = fixtureRecord("single", punctual.data)
    local seriesRows = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(5999, #seriesRows)
    local rows, reason = calendar.ProjectMonth("season-1", 2026, 3)
    assert_not_nil(rows, reason)
    assert_equal(6000, #rows)
    local onDay, punctualSeen = 0, false
    for _, row in ipairs(rows) do
      if row.date == "2026-03-08" then onDay = onDay + 1 end
      if row.eventId == "single" then punctualSeen = true end
    end
    assert_equal(1001, onDay)
    assert_true(punctualSeen)
    local april = assert(calendar.ProjectMonth("season-1", 2026, 4))
    local movedSeen = false
    for _, row in ipairs(april) do
      if row.seriesId == "weekly-1" and row.originalDate == "2026-03-01" then
        movedSeen = row.date == "2026-04-10"
      end
    end
    assert_true(movedSeen)
  end)

  local function bounded(date, page, size)
    return calendar.ProjectMonthPage("season-1", 2026, 3, 1, date, page, size or 10)
  end
  local function deepEqual(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do if not deepEqual(value, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
  end
  local function mixedMonthFixture()
    fixtureReferences()
    local season = db.seasonCalendar.seasons["season-1"]
    season.series = {}
    for _, id in ipairs({ "e1", "s01", "s02", "s03", "s04", "s05", "s06", "s07", "s08", "s09", "s10", "s11" }) do
      season.series[id] = fixtureRecord(id, weeklyRule())
    end
    fixtureOccurrence("s01#2026-03-01", { seriesId = "s01", seriesRevision = 1, originalDate = "2026-03-01",
      cancelled = false, date = "2026-03-08", time = "21:00", timeBasis = "server", duration = 120, difficulty = "NORMAL" })
    fixtureOccurrence("s02#2026-03-08", { seriesId = "s02", seriesRevision = 1, originalDate = "2026-03-08", cancelled = true })
    fixtureOccurrence("s03#2026-03-22", { seriesId = "s03", seriesRevision = 1, originalDate = "2026-03-22",
      cancelled = false, date = "2026-05-01", time = "21:00", timeBasis = "server", duration = 120, difficulty = "NORMAL" })
    for id, date in pairs({ e1 = "2026-03-08", b = "2026-03-08", zz = "2026-03-08", c = "2026-04-02", far = "2026-06-01" }) do
      local data = event(id, id).data
      data.date = date
      season.events[id] = fixtureRecord(id, data)
    end
    season.events.zz.cancelled = true
    return season
  end

  it("pages the bounded month projection exactly like the full projection, including moved and cancelled rows", function()
    mixedMonthFixture()
    local full = assert(calendar.ProjectMonth("season-1", 2026, 3, 1))
    local counts, previews = {}, {}
    for _, row in ipairs(full) do
      counts[row.date] = (counts[row.date] or 0) + 1
      local day = previews[row.date] or {}
      previews[row.date] = day
      if #day < 2 then day[#day + 1] = row end
    end
    assert_equal(14, counts["2026-03-08"])
    assert_equal(1, counts["2026-04-02"])
    assert_nil(counts["2026-03-03"])
    for _, cell in ipairs(_G.Dibs.RaidCalendar.GetMonthGrid(2026, 3, 1)) do
      local day = {}
      for _, row in ipairs(full) do if row.date == cell.date then day[#day + 1] = row end end
      for _, page in ipairs({ 1, 2, 3, 99, math.huge }) do
        local result, reason = bounded(cell.date, page)
        assert_not_nil(result, reason)
        local expectedPage = math.max(1, math.min(math.ceil(#day / 10), page))
        assert_equal(expectedPage, result.page)
        assert_equal(#full, result.total)
        assert_equal(#day, result.selectedTotal)
        assert_true(deepEqual(counts, result.counts))
        assert_true(deepEqual(previews, result.previews), cell.date .. " previews")
        local expected = {}
        for index = (expectedPage - 1) * 10 + 1, math.min(expectedPage * 10, #day) do
          expected[#expected + 1] = day[index]
        end
        assert_true(deepEqual(expected, result.rows), cell.date .. " page " .. tostring(page))
      end
    end
    local outside = assert(bounded("2026-05-01", 1))
    assert_equal(0, outside.selectedTotal)
    assert_equal(1, outside.page)
    assert_equal(0, #outside.rows)
    local first = assert(bounded("2026-03-08", 1))
    assert_equal("b", first.rows[1].eventId)
    assert_equal("e1", first.rows[2].eventId)
    assert_equal("e1", first.rows[3].seriesId)
    assert_equal("2026-03-01", first.rows[4].originalDate)
    assert_equal("2026-03-08", first.rows[5].originalDate)
    assert_equal("s01", first.rows[5].seriesId)
    assert_equal("b", first.previews["2026-03-08"][1].eventId)
    assert_equal("e1", first.previews["2026-03-08"][2].eventId)
    assert_equal("c", first.previews["2026-04-02"][1].eventId)
    assert_nil(first.previews["2026-03-03"])
    first.rows[1].date = "tampered"
    assert_equal("2026-03-08", db.seasonCalendar.seasons["season-1"].events.b.data.date)
    first.previews["2026-03-08"][1].date = "tampered"
    assert_equal("2026-03-08", db.seasonCalendar.seasons["season-1"].events.b.data.date)
    assert_equal("2026-03-08", assert(bounded("2026-03-08", 1)).previews["2026-03-08"][1].date)
    local one = assert(bounded("2026-03-08", 4, 3))
    assert_equal(4, one.page)
    assert_equal(3, #one.rows)
    assert_equal(0, #db.seasonCalendar.audit)
  end)

  it("orders previews by entity type and original date when identifiers collide", function()
    local season = mixedMonthFixture()
    season.events.b, season.events.e1 = nil, nil
    season.series.e1 = nil
    local result = assert(bounded("2026-03-08", 1))
    local day = result.previews["2026-03-08"]
    assert_equal(2, #day)
    assert_equal("s01", day[1].seriesId)
    assert_equal("2026-03-01", day[1].originalDate)
    assert_equal("s01", day[2].seriesId)
    assert_equal("2026-03-08", day[2].originalDate)
    local data = event("s01", "s01").data
    data.date = "2026-03-08"
    season.events.s01 = fixtureRecord("s01", data)
    day = assert(bounded("2026-03-08", 1)).previews["2026-03-08"]
    assert_equal("s01", day[1].eventId)
    assert_equal("s01", day[2].seriesId)
    assert_equal("2026-03-01", day[2].originalDate)
  end)

  it("fails the bounded month projection closed with the same reasons as the full projection", function()
    local season = mixedMonthFixture()
    local function both(code, seasonId, month)
      local full, fullReason = calendar.ProjectMonth(seasonId or "season-1", 2026, month or 3, 1)
      local page, pageReason = calendar.ProjectMonthPage(seasonId or "season-1", 2026, month or 3, 1, "2026-03-08", 1, 10)
      assert_nil(full); assert_nil(page)
      assert_equal(code, fullReason); assert_equal(code, pageReason)
    end
    both("CALENDAR_NOT_INITIALIZED", "season-2")
    both("SEASON_NOT_FOUND", "season-3")
    both("INVALID_INPUT", "bad id")
    both("invalid-month", nil, 13)
    season.series.s05.data.weekday = 8
    both("CALENDAR_SCHEMA_UNSUPPORTED")
    season.series.s05.data.weekday = 7
    season.occurrences["s01#2026-03-01"].data.seriesRevision = 2
    both("CALENDAR_SCHEMA_UNSUPPORTED")
    season.occurrences["s01#2026-03-01"].data.seriesRevision = 1
    season.events.far.data.date = "2026-02-30"
    both("CALENDAR_SCHEMA_UNSUPPORTED")
    season.events.far.data.date = "2026-06-01"
    season.events.zz.cancelled = "yes"
    both("CALENDAR_SCHEMA_UNSUPPORTED")
    season.events.zz.cancelled = true
    local events = season.events
    season.events = nil
    both("CALENDAR_SCHEMA_UNSUPPORTED")
    season.events = {}
    for index = 1, 10001 do
      local id = "bulk-" .. index
      season.events[id] = { guildKey = "realm:guild", seasonId = "season-1", id = id, revision = 1, data = events.far.data }
    end
    both("PROJECTION_LIMIT")
    season.events = events
    readOnly = true
    both("PERSISTENCE_READ_ONLY")
    readOnly = false
    for _, arguments in ipairs({ { "2026-02-30", 1, 10 }, { "2026-03-08", 0, 10 }, { "2026-03-08", 1.5, 10 },
      { "2026-03-08", "1", 10 }, { "2026-03-08", 0 / 0, 10 }, { "2026-03-08", 1, 0 }, { "2026-03-08", 1, 2.5 } }) do
      local result, reason = bounded(arguments[1], arguments[2], arguments[3])
      assert_nil(result)
      assert_equal("INVALID_INPUT", reason)
    end
    assert_not_nil(bounded("2026-03-08", 1))
    assert_equal(0, #db.seasonCalendar.audit)
  end)

  writeDependentIt("rejects new entities and splits at the existing collection capacity without partial writes", function()
    setupReferences()
    local store = db.seasonCalendar
    local season = store.seasons["season-1"]
    season.series = {}
    for index = 1, 9999 do
      local id = "seed-" .. index
      season.series[id] = { guildKey = "realm:guild", seasonId = "season-1",
        id = id, revision = 1, data = weeklyRule() }
    end
    apply(operation("SERIES", "last", 0, "last-op", weeklyRule()))
    local beforeCount, beforeAudit = store.operationCount, #store.audit
    local retained = season.series.last
    reject("CALENDAR_FULL", operation("SERIES", "overflow", 0, "overflow-op", weeklyRule()))
    local successor = weeklyRule()
    successor.startDate = "2026-03-15"
    reject("CALENDAR_FULL", operation("SERIES_FUTURE", "last", 1, "overflow-split", {
      cutDate = "2026-03-15", successorId = "new-series", successor = successor }))
    assert_true(db.seasonCalendar == store)
    assert_true(season.series.last == retained)
    assert_nil(season.series.overflow)
    assert_nil(season.series["new-series"])
    assert_nil(store.operations["overflow-op"])
    assert_nil(store.operations["overflow-split"])
    assert_equal(beforeCount, store.operationCount)
    assert_equal(beforeAudit, #store.audit)
    local updated = copy(retained.data)
    updated.time = "22:00"
    apply(operation("SERIES", "last", 1, "edit-at-capacity", updated))
    assert_equal("22:00", season.series.last.data.time)
  end)

  it("reads isolated, validated assignment snapshots without conferring write authority", function()
    fixtureReferences()
    local enrollments = db.seasonalRoster.seasons["season-1"].enrollments
    enrollments.p = { enrollmentId = "p", seasonId = "season-1" }
    enrollments.q = { enrollmentId = "q", seasonId = "season-1" }
    db.seasonCalendar.seasons["season-1"].assignments = {
      a2 = fixtureRecord("a2", { groupId = "g1", enrollmentId = "q", active = true }),
      a1 = fixtureRecord("a1", { groupId = "g1", enrollmentId = "p", active = false }),
    }
    player = "Player-Realm"
    local rows, reason = calendar.GetAssignments("season-1")
    assert_not_nil(rows, reason)
    assert_equal(2, #rows)
    assert_equal("a1", rows[1].id)
    assert_equal(1, rows[1].revision)
    assert_equal("realm:guild", rows[1].guildKey)
    assert_equal("season-1", rows[1].seasonId)
    rows[1].data.active, rows[1].revision = true, 200
    local saved = db.seasonCalendar.seasons["season-1"].assignments.a1
    assert_false(saved.data.active)
    assert_equal(1, saved.revision)
    local missing, why = calendar.GetAssignments("season-2")
    assert_nil(missing)
    assert_equal("CALENDAR_NOT_INITIALIZED", why)
    reject("GUILD_ADMIN_REQUIRED", group("unauthorized", "unauthorized-op"))
  end)

  it("rejects invalid assignment revision, data, scope and participant references", function()
    fixtureReferences()
    db.seasonalRoster.seasons["season-1"].enrollments.p = { enrollmentId = "p", seasonId = "season-1" }
    db.seasonCalendar.seasons["season-1"].assignments = {
      a1 = fixtureRecord("a1", { groupId = "g1", enrollmentId = "p", active = true }),
    }
    local saved = db.seasonCalendar.seasons["season-1"].assignments.a1
    local function invalid()
      local result, reason = calendar.GetAssignments("season-1")
      assert_nil(result)
      assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
    end
    saved.revision = 0
    invalid()
    saved.revision, saved.data.author = 1, "claimed"
    invalid()
    saved.data.author, saved.guildKey = nil, "other:guild"
    invalid()
    saved.guildKey = "realm:guild"
    local groupRecord = db.seasonCalendar.seasons["season-1"].groups.g1
    db.seasonCalendar.seasons["season-1"].groups.g1 = nil
    invalid()
    db.seasonCalendar.seasons["season-1"].groups.g1 = groupRecord
    groupRecord.data.name = ""
    invalid()
    groupRecord.data.name = "g1"
    db.seasonalRoster.seasons["season-1"].enrollments.p.seasonId = "season-2"
    invalid()
    assert_equal(0, #db.seasonCalendar.audit)
  end)

  writeDependentIt("reads current series and exception revisions as isolated copies", function()
    setupSeries()
    local before, reason = calendar.GetSeriesDetails("season-1", "s1", "2026-03-01")
    assert_not_nil(before, reason)
    assert_equal(1, before.series.revision)
    assert_nil(before.exception)
    apply(occurrence("2026-03-01", "move", "2026-04-10"))
    local changed = copy(db.seasonCalendar.seasons["season-1"].series.s1.data)
    changed.time = "22:15"
    apply(operation("SERIES", "s1", 1, "edit-all", changed))
    local details = assert(calendar.GetSeriesDetails("season-1", "s1", "2026-03-01"))
    assert_equal(2, details.series.revision)
    assert_equal("s1#2026-03-01", details.exception.id)
    assert_equal(1, details.exception.revision)
    assert_equal(1, details.exception.data.seriesRevision)
    details.series.data.time = "00:00"
    details.exception.data.date = "2026-03-03"
    assert_equal("22:15", db.seasonCalendar.seasons["season-1"].series.s1.data.time)
    assert_equal("2026-04-10", db.seasonCalendar.seasons["season-1"].occurrences["s1#2026-03-01"].data.date)
    local successor = copy(changed)
    successor.startDate = "2026-03-15"
    apply(operation("SERIES_FUTURE", "s1", 2, "split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor }))
    details = assert(calendar.GetSeriesDetails("season-1", "s1", "2026-03-01"))
    assert_equal(3, details.series.revision)
    assert_equal("2026-03-15", details.series.partitionEndExclusive)
    details = assert(calendar.GetSeriesDetails("season-1", "s2", "2026-03-15"))
    assert_equal("2026-03-15", details.series.partitionStart)
    assert_nil(details.exception)
  end)

  it("fails closed on unavailable, mismatched and malformed series details", function()
    fixtureSeries()
    local result, reason = calendar.GetSeriesDetails("season-1", "unknown", "2026-03-01")
    assert_nil(result)
    assert_equal("SERIES_NOT_FOUND", reason)
    result, reason = calendar.GetSeriesDetails("season-1", "s1", "2026-03-02")
    assert_nil(result)
    assert_equal("OCCURRENCE_NOT_FOUND", reason)
    local moved = occurrence("2026-03-01", "move", "2026-04-10")
    fixtureOccurrence(moved.entityId, moved.data)
    local exception = db.seasonCalendar.seasons["season-1"].occurrences["s1#2026-03-01"]
    exception.data.seriesRevision = 2
    result, reason = calendar.GetSeriesDetails("season-1", "s1", "2026-03-01")
    assert_nil(result)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
    exception.data.seriesRevision = 1
    exception.data.date = "2026-02-29"
    result, reason = calendar.GetSeriesDetails("season-1", "s1", "2026-03-01")
    assert_nil(result)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
    exception.data.date = "2026-04-10"
    local season = db.seasonCalendar.seasons["season-1"]
    season.series.s1.partitionStart = "2026-03-08"
    result, reason = calendar.GetSeriesDetails("season-1", "s1", "2026-03-01")
    assert_nil(result)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
    season.series.s1.partitionStart = nil
    season.instances.i1 = nil
    result, reason = calendar.GetSeriesDetails("season-1", "s1", "2026-03-01")
    assert_nil(result)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
    assert_equal(0, #db.seasonCalendar.audit)
  end)

  it("reads isolated revisions from saved series and occurrence fixtures", function()
    fixtureSeries()
    local season = db.seasonCalendar.seasons["season-1"]
    season.series.s1.revision = 2
    season.series.s1.data.time = "22:15"
    local moved = occurrence("2026-03-01", "move", "2026-04-10")
    fixtureOccurrence(moved.entityId, moved.data)
    local details = assert(calendar.GetSeriesDetails("season-1", "s1", "2026-03-01"))
    assert_equal(2, details.series.revision)
    assert_equal(1, details.exception.revision)
    assert_equal(1, details.exception.data.seriesRevision)
    details.series.data.time = "00:00"
    details.exception.data.date = "2026-03-03"
    assert_equal("22:15", season.series.s1.data.time)
    assert_equal("2026-04-10", season.occurrences[moved.entityId].data.date)
    local noException = assert(calendar.GetSeriesDetails("season-1", "s1", "2026-03-08"))
    assert_nil(noException.exception)
  end)

  it("projects saved moved and cancelled occurrences without writing", function()
    fixtureSeries()
    local moved = occurrence("2026-03-01", "move", "2026-04-10")
    fixtureOccurrence(moved.entityId, moved.data)
    fixtureOccurrence("s1#2026-03-08", {
      seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-08", cancelled = true })
    local march = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(4, #march)
    for _, row in ipairs(march) do
      assert_true(row.originalDate ~= "2026-03-01" and row.originalDate ~= "2026-03-08")
    end
    local april = assert(calendar.ProjectSeriesMonth("season-1", 2026, 4))
    local found = false
    for _, row in ipairs(april) do
      if row.originalDate == "2026-03-01" then
        found = row.date == "2026-04-10" and row.time == "21:00" and row.difficulty == "NORMAL"
      end
    end
    assert_true(found)
    assert_equal(0, #db.seasonCalendar.audit)
  end)

  it("projects a saved series through its inclusive end and rejects corrupted rules", function()
    fixtureSeries()
    local series = db.seasonCalendar.seasons["season-1"].series.s1
    series.data.endDate = "2026-03-08"
    local rows = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(2, #rows)
    assert_equal("2026-03-08", rows[2].date)
    series.data.weekday = 8
    local invalid, reason = calendar.ProjectSeriesMonth("season-1", 2026, 3)
    assert_nil(invalid)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
  end)

  writeDependentIt("creates unbounded weekly series and projects only the selected grid", function()
    local absent, absenceReason = calendar.ProjectSeriesMonth("season-1", 2026, 3)
    assert_nil(absent)
    assert_equal("CALENDAR_NOT_INITIALIZED", absenceReason)
    setupReferences()
    local series = operation("SERIES", "s1", 0, "series-1", {
      groupId = "g1", instanceId = "i1", startDate = "2026-02-01", weekday = 7,
      time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" })
    apply(series)
    assert_true(apply(series).idempotent)
    local occurrences = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(6, #occurrences)
    assert_equal("2026-03-01", occurrences[1].originalDate)
    assert_equal("s1", occurrences[1].seriesId)
    assert_equal("2026-04-05", occurrences[6].date)
    occurrences[1].date = "tampered"
    assert_equal("2026-03-01", calendar.ProjectSeriesMonth("season-1", 2026, 3)[1].date)
    local edited = copy(series)
    edited.operationId, edited.expectedRevision, edited.data.endDate = "series-edit", 1, "2026-03-08"
    apply(edited)
    assert_equal(2, #calendar.ProjectSeriesMonth("season-1", 2026, 3))
    db.seasonCalendar.seasons["season-1"].series.s1.exceptions = {}
    local projected, reason = calendar.ProjectSeriesMonth("season-1", 2026, 3)
    assert_nil(projected)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
  end)

  writeDependentIt("bounds and validates series dates and stops recurrence at the inclusive end", function()
    setupReferences()
    local series = operation("SERIES", "s1", 0, "series-1", {
      groupId = "g1", instanceId = "i1", startDate = "2026-03-01", endDate = "2026-03-08",
      weekday = 7, time = "20:30", timeBasis = "server", duration = 180, difficulty = "NORMAL" })
    local invalid = copy(series)
    invalid.data.endDate = "2026-02-28"
    reject("INVALID_DATA", invalid)
    invalid.data.endDate, invalid.data.weekday = "2026-03-08", 8
    reject("INVALID_DATA", invalid)
    apply(series)
    local result = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(2, #result)
    assert_equal("2026-03-08", result[2].date)
  end)

  writeDependentIt("moves one occurrence outside its original grid and projects it into the destination grid", function()
    setupSeries()
    local moved = occurrence("2026-03-01", "move-1", "2026-04-10")
    apply(moved)
    assert_true(apply(moved).idempotent)
    assert_equal(4, #db.seasonCalendar.audit)
    local march = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(5, #march)
    assert_equal("2026-03-08", march[1].originalDate)
    local april = assert(calendar.ProjectSeriesMonth("season-1", 2026, 4))
    local found = false
    for _, item in ipairs(april) do
      if item.originalDate == "2026-03-01" then
        found = true
        assert_equal("2026-04-10", item.date)
        assert_equal("21:00", item.time)
        assert_equal("NORMAL", item.difficulty)
      end
    end
    assert_true(found)
    assert_equal("2026-03-01", db.seasonCalendar.seasons["season-1"].occurrences["s1#2026-03-01"].data.originalDate)
    local divergent = copy(moved)
    divergent.data.date = "2026-04-11"
    reject("OPERATION_CONFLICT", divergent)
  end)

  writeDependentIt("cancels a single original date and retains its prior replacement in audit", function()
    setupSeries()
    local moved = occurrence("2026-03-08", "move-1", "2026-03-09")
    apply(moved)
    local cancelled = operation("OCCURRENCE", "s1#2026-03-08", 1, "cancel-1", {
      seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-08", cancelled = true })
    apply(cancelled)
    assert_true(apply(cancelled).idempotent)
    local march = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(5, #march)
    for _, item in ipairs(march) do assert_true(item.originalDate ~= "2026-03-08") end
    assert_equal("2026-03-09", db.seasonCalendar.audit[5].before.data.date)
    assert_true(db.seasonCalendar.audit[5].after.data.cancelled)
    assert_equal(5, #db.seasonCalendar.audit)
  end)

  writeDependentIt("rejects malformed, stale and non-occurrence references before storing an exception", function()
    setupSeries()
    local bad = occurrence("2026-03-01", "bad", "2026-03-02")
    bad.entityId = "other"
    reject("INVALID_OPERATION", bad)
    bad.entityId = "s1#2026-03-01"
    bad.data.seriesRevision = 2
    reject("SERIES_REVISION_CONFLICT", bad)
    bad.data.seriesRevision, bad.data.originalDate, bad.entityId = 1, "2026-03-02", "s1#2026-03-02"
    reject("OCCURRENCE_NOT_FOUND", bad)
    bad.data.originalDate, bad.entityId = "2026-02-22", "s1#2026-02-22"
    reject("OCCURRENCE_NOT_FOUND", bad)
    bad.data.originalDate, bad.entityId, bad.data.cancelled = "2026-03-01", "s1#2026-03-01", true
    reject("INVALID_DATA", bad)
    assert_nil(db.seasonCalendar.seasons["season-1"].occurrences)
    assert_equal(3, #db.seasonCalendar.audit)
  end)

  writeDependentIt("edits a whole series while preserving exceptions and their recorded revision", function()
    setupSeries()
    apply(occurrence("2026-03-01", "move", "2026-04-10"))
    local previous = db.seasonCalendar.seasons["season-1"].series.s1
    local edited = operation("SERIES", "s1", 1, "edit-all", copy(previous.data))
    edited.data.time = "22:15"
    apply(edited)
    assert_true(apply(edited).idempotent)
    local state = db.seasonCalendar.seasons["season-1"]
    assert_equal(2, state.series.s1.revision)
    assert_equal(1, state.occurrences["s1#2026-03-01"].data.seriesRevision)
    local audit = db.seasonCalendar.audit[5]
    assert_equal("20:30", audit.before.data.time)
    assert_equal("22:15", audit.after.data.time)
    assert_equal("s1#2026-03-01", audit.retainedExceptions[1].id)
    assert_equal(1, audit.retainedExceptions[1].revision)
    local march = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal("22:15", march[1].time)
    local april = assert(calendar.ProjectSeriesMonth("season-1", 2026, 4))
    local found = false
    for _, item in ipairs(april) do
      if item.originalDate == "2026-03-01" then found = item.date == "2026-04-10" and item.time == "21:00" end
    end
    assert_true(found)
    local stale = copy(edited)
    stale.operationId = "stale-edit"
    reject("REVISION_CONFLICT", stale)
    assert_equal(5, #db.seasonCalendar.audit)
  end)

  writeDependentIt("checks exception revision at first write and preserves replay after a later edit", function()
    setupSeries()
    apply(occurrence("2026-03-01", "move", "2026-04-10"))
    local edit = operation("SERIES", "s1", 1, "guarded-edit", copy(weeklyRule()))
    edit.data.time = "22:15"
    edit.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-01", expectedRevision = 1 }
    local store = db.seasonCalendar
    edit.exceptionGuard.expectedRevision = 0
    reject("EXCEPTION_REVISION_CONFLICT", edit)
    assert_equal(4, store.operationCount)
    assert_equal(1, store.seasons["season-1"].series.s1.revision)
    assert_nil(store.operations["guarded-edit"])
    edit.exceptionGuard.expectedRevision = 1
    local exceptions = store.seasons["season-1"].occurrences
    local saved = exceptions["s1#2026-03-01"]
    exceptions["s1#2026-03-01"] = nil
    reject("EXCEPTION_REVISION_CONFLICT", edit)
    exceptions["s1#2026-03-01"] = saved
    assert_equal(4, store.operationCount)
    assert_equal(4, #store.audit)
    apply(edit)
    assert_true(apply(edit).idempotent)
    local changedGuard = copy(edit)
    changedGuard.exceptionGuard.expectedRevision = 0
    reject("OPERATION_CONFLICT", changedGuard)
    local update = operation("OCCURRENCE", "s1#2026-03-01", 1, "move-again", {
      seriesId = "s1", seriesRevision = 2, originalDate = "2026-03-01", cancelled = true })
    apply(update)
    assert_true(apply(edit).idempotent)
    assert_equal(6, store.operationCount)
    assert_equal(6, #store.audit)
    assert_equal(2, store.seasons["season-1"].series.s1.revision)
  end)

  writeDependentIt("checks absence at the last commit step for a split", function()
    setupSeries()
    local successor = copy(weeklyRule())
    successor.startDate = "2026-03-15"
    local split = operation("SERIES_FUTURE", "s1", 1, "guarded-split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor })
    split.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-15", expectedRevision = 0 }
    local malformed = copy(split)
    malformed.exceptionGuard.originalDate = "2026-03-08"
    reject("INVALID_OPERATION", malformed)
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then
        apply(occurrence("2026-03-15", "intervening", "2026-03-16"))
      end
      return getDB()
    end
    reject("EXCEPTION_REVISION_CONFLICT", split)
    _G.Dibs.GetDB = getDB
    local store, season = db.seasonCalendar, db.seasonCalendar.seasons["season-1"]
    assert_equal(4, store.operationCount)
    assert_equal(4, #store.audit)
    assert_nil(store.operations["guarded-split"])
    assert_nil(season.series.s2)
    assert_equal(1, season.series.s1.revision)
    assert_nil(season.series.s1.data.endDate)
  end)

  writeDependentIt("keeps an absent-exception split replay idempotent after a successor exception", function()
    setupSeries()
    local successor = copy(weeklyRule())
    successor.startDate = "2026-03-15"
    local split = operation("SERIES_FUTURE", "s1", 1, "guarded-split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor })
    split.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-15", expectedRevision = 0 }
    apply(split)
    assert_true(apply(split).idempotent)
    local store = db.seasonCalendar
    apply(operation("OCCURRENCE", "s2#2026-03-15", 0, "successor-exception", {
      seriesId = "s2", originalDate = "2026-03-15", seriesRevision = 1, cancelled = true }))
    assert_true(apply(split).idempotent)
    assert_equal(5, store.operationCount)
    assert_equal(5, #store.audit)
  end)

  writeDependentIt("keeps an absent-exception series replay idempotent after a new exception", function()
    setupSeries()
    local edit = operation("SERIES", "s1", 1, "guarded-edit", copy(weeklyRule()))
    edit.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-01", expectedRevision = 0 }
    apply(edit)
    apply(operation("OCCURRENCE", "s1#2026-03-01", 0, "later-exception", {
      seriesId = "s1", originalDate = "2026-03-01", seriesRevision = 2, cancelled = true }))
    assert_true(apply(edit).idempotent)
    assert_equal(5, db.seasonCalendar.operationCount)
    assert_equal(5, #db.seasonCalendar.audit)
  end)

  writeDependentIt("rechecks a present exception and series revision after staging", function()
    setupSeries()
    apply(occurrence("2026-03-01", "move", "2026-04-10"))
    local edit = operation("SERIES", "s1", 1, "guarded-edit", copy(weeklyRule()))
    edit.data.time = "22:15"
    edit.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-01", expectedRevision = 1 }
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then
        apply(operation("OCCURRENCE", "s1#2026-03-01", 1, "changed", {
          seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = true }))
      end
      return getDB()
    end
    reject("EXCEPTION_REVISION_CONFLICT", edit)
    _G.Dibs.GetDB = getDB
    local store = db.seasonCalendar
    assert_equal(5, store.operationCount)
    assert_equal(5, #store.audit)
    assert_nil(store.operations["guarded-edit"])
    assert_equal(1, store.seasons["season-1"].series.s1.revision)
    edit.exceptionGuard.expectedRevision = 2
    calls = 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then
        apply(operation("SERIES", "s1", 1, "other-edit", copy(weeklyRule())))
      end
      return getDB()
    end
    reject("REVISION_CONFLICT", edit)
    _G.Dibs.GetDB = getDB
    assert_equal(6, store.operationCount)
    assert_equal(6, #store.audit)
    assert_nil(store.operations["guarded-edit"])
    assert_equal(2, store.seasons["season-1"].series.s1.revision)
  end)

  writeDependentIt("rechecks all retained exceptions after staging a series edit or split", function()
    setupSeries()
    local edit = operation("SERIES", "s1", 1, "guarded-edit", copy(weeklyRule()))
    edit.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-01", expectedRevision = 0 }
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then apply(occurrence("2026-03-08", "intervening", "2026-03-09")) end
      return getDB()
    end
    reject("EXCEPTION_SET_CHANGED", edit)
    _G.Dibs.GetDB = getDB
    local store, season = db.seasonCalendar, db.seasonCalendar.seasons["season-1"]
    assert_nil(store.operations["guarded-edit"])
    assert_equal(1, season.series.s1.revision)
    assert_equal(4, store.operationCount)
    assert_equal(4, #store.audit)

    local successor = copy(weeklyRule())
    successor.startDate = "2026-03-15"
    local split = operation("SERIES_FUTURE", "s1", 1, "guarded-split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor })
    split.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-15", expectedRevision = 0 }
    calls = 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then apply(occurrence("2026-03-22", "later", "2026-03-23")) end
      return getDB()
    end
    reject("EXCEPTION_CONFLICT", split)
    _G.Dibs.GetDB = getDB
    assert_nil(store.operations["guarded-split"])
    assert_nil(season.series.s2)
    assert_nil(season.series.s1.data.endDate)
    assert_equal(5, store.operationCount)
    assert_equal(5, #store.audit)
  end)

  writeDependentIt("rechecks occurrence and series revisions immediately before storing an exception", function()
    setupSeries()
    local pending = occurrence("2026-03-01", "pending", "2026-03-02")
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then
        local changed = copy(weeklyRule())
        changed.weekday = 6
        apply(operation("SERIES", "s1", 1, "intervening-series", changed))
      end
      return getDB()
    end
    reject("SERIES_REVISION_CONFLICT", pending)
    _G.Dibs.GetDB = getDB
    local store, season = db.seasonCalendar, db.seasonCalendar.seasons["season-1"]
    assert_nil(season.occurrences)
    assert_nil(store.operations.pending)
    assert_equal(4, store.operationCount)
    assert_equal(4, #store.audit)

    local another = operation("OCCURRENCE", "s1#2026-03-07", 0, "another", {
      seriesId = "s1", seriesRevision = 2, originalDate = "2026-03-07", cancelled = true })
    local same = copy(another)
    same.operationId = "intervening-occurrence"
    calls = 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then apply(same) end
      return getDB()
    end
    reject("REVISION_CONFLICT", another)
    _G.Dibs.GetDB = getDB
    assert_nil(store.operations.another)
    assert_equal(1, season.occurrences["s1#2026-03-07"].revision)
    assert_equal(5, store.operationCount)
    assert_equal(5, #store.audit)
  end)

  writeDependentIt("does not overwrite a different occurrence inserted after staging", function()
    setupSeries()
    local pending = occurrence("2026-03-01", "pending", "2026-03-02")
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls == 3 then apply(occurrence("2026-03-08", "other", "2026-03-09")) end
      return getDB()
    end
    apply(pending)
    _G.Dibs.GetDB = getDB
    local store, season = db.seasonCalendar, db.seasonCalendar.seasons["season-1"]
    assert_equal(1, season.occurrences["s1#2026-03-01"].revision)
    assert_equal(1, season.occurrences["s1#2026-03-08"].revision)
    assert_equal(5, store.operationCount)
    assert_equal(5, #store.audit)
  end)

  writeDependentIt("rejects malformed, misplaced and non-occurrence guards", function()
    setupSeries()
    local edit = operation("SERIES", "s1", 1, "guarded-edit", copy(weeklyRule()))
    edit.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-01", expectedRevision = 0 }
    edit.exceptionGuard.seriesId = "other"
    reject("INVALID_OPERATION", edit)
    edit.exceptionGuard.seriesId, edit.exceptionGuard.originalDate = "s1", "2026-03-02"
    reject("OCCURRENCE_NOT_FOUND", edit)
    edit.exceptionGuard.originalDate, edit.exceptionGuard.expectedRevision = "2026-03-01", -1
    reject("INVALID_OPERATION", edit)
    edit.exceptionGuard.expectedRevision, edit.exceptionGuard.author = 0, "claimed"
    reject("INVALID_OPERATION", edit)
    local unrelated = group("g2", "guarded-group")
    unrelated.exceptionGuard = { seriesId = "s1", originalDate = "2026-03-01", expectedRevision = 0 }
    reject("INVALID_OPERATION", unrelated)
    assert_equal(3, db.seasonCalendar.operationCount)
    assert_equal(3, #db.seasonCalendar.audit)
  end)

  writeDependentIt("refuses a whole-series edit that would orphan an existing exception", function()
    setupSeries()
    apply(occurrence("2026-03-01", "move", "2026-03-02"))
    local edited = operation("SERIES", "s1", 1, "edit-all",
      copy(db.seasonCalendar.seasons["season-1"].series.s1.data))
    edited.data.weekday = 6
    local previous = db.seasonCalendar
    reject("EXCEPTION_CONFLICT", edited)
    assert_true(db.seasonCalendar == previous)
    assert_equal(1, previous.seasons["season-1"].series.s1.revision)
    assert_equal("2026-03-02", previous.seasons["season-1"].occurrences["s1#2026-03-01"].data.date)
  end)

  writeDependentIt("refuses changing an exception's inherited group or instance", function()
    setupSeries()
    apply(group("g2", "group-2"))
    apply(operation("INSTANCE", "i2", 0, "instance-2", { name = "Other raid" }))
    apply(occurrence("2026-03-01", "move", "2026-03-02"))
    local original = db.seasonCalendar.seasons["season-1"].series.s1.data
    local changed = operation("SERIES", "s1", 1, "edit-all", copy(original))
    changed.data.groupId = "g2"
    reject("EXCEPTION_CONFLICT", changed)
    changed.data.groupId, changed.data.instanceId = "g1", "i2"
    reject("EXCEPTION_CONFLICT", changed)
    local projected = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    local found = false
    for _, item in ipairs(projected) do
      if item.originalDate == "2026-03-01" then
        found = item.groupId == "g1" and item.instanceId == "i1"
      end
    end
    assert_true(found)
  end)

  writeDependentIt("splits an endless series at an original occurrence while retaining earlier exceptions", function()
    setupSeries()
    apply(occurrence("2026-03-01", "move", "2026-04-10"))
    local successor = copy(db.seasonCalendar.seasons["season-1"].series.s1.data)
    successor.startDate, successor.time = "2026-03-15", "22:00"
    local split = operation("SERIES_FUTURE", "s1", 1, "split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor })
    apply(split)
    assert_true(apply(split).idempotent)
    local state = db.seasonCalendar.seasons["season-1"]
    assert_equal("2026-03-14", state.series.s1.data.endDate)
    assert_equal("2026-03-15", state.series.s2.data.startDate)
    assert_nil(state.series.s2.data.endDate)
    assert_equal(2, state.series.s1.revision)
    assert_equal(1, state.series.s2.revision)
    assert_equal("s1#2026-03-01", db.seasonCalendar.audit[5].retainedExceptions[1].id)
    assert_equal("s2", db.seasonCalendar.audit[5].successor.id)
    local march = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal("s1", march[1].seriesId)
    assert_equal("2026-03-08", march[1].date)
    assert_equal("s2", march[2].seriesId)
    assert_equal("2026-03-15", march[2].date)
    local april = assert(calendar.ProjectSeriesMonth("season-1", 2026, 4))
    local preserved = false
    for _, item in ipairs(april) do
      if item.seriesId == "s1" and item.originalDate == "2026-03-01" then
        preserved = item.date == "2026-04-10"
      end
    end
    assert_true(preserved)
    local stale = copy(split)
    stale.operationId = "stale-split"
    reject("REVISION_CONFLICT", stale)
    local divergent = copy(split)
    divergent.data.successor.time = "23:00"
    reject("OPERATION_CONFLICT", divergent)
    assert_equal(5, #db.seasonCalendar.audit)
  end)

  writeDependentIt("rejects cutover dates or future exceptions that cannot retain their original series identity", function()
    setupSeries()
    local successor = copy(db.seasonCalendar.seasons["season-1"].series.s1.data)
    successor.startDate = "2026-03-15"
    local split = operation("SERIES_FUTURE", "s1", 1, "split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor })
    local invalid = copy(split)
    invalid.data.cutDate, invalid.data.successor.startDate = "2026-03-16", "2026-03-16"
    reject("OCCURRENCE_NOT_FOUND", invalid)
    invalid.data.cutDate, invalid.data.successor.startDate = "2026-03-01", "2026-03-01"
    reject("SPLIT_REQUIRES_PRIOR_RANGE", invalid)
    apply(operation("OCCURRENCE", "s1#2026-03-15", 0, "cancel", {
      seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-15", cancelled = true }))
    local previous = db.seasonCalendar
    reject("EXCEPTION_CONFLICT", split)
    assert_true(db.seasonCalendar == previous)
    assert_nil(previous.seasons["season-1"].series.s2)
    assert_nil(previous.seasons["season-1"].series.s1.data.endDate)
  end)

  writeDependentIt("preserves split boundaries against later whole-series edits and repeated splits", function()
    setupSeries()
    local successor = copy(db.seasonCalendar.seasons["season-1"].series.s1.data)
    successor.startDate = "2026-03-15"
    apply(operation("SERIES_FUTURE", "s1", 1, "split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor }))
    local first = copy(db.seasonCalendar.seasons["season-1"].series.s1.data)
    first.endDate = nil
    reject("SERIES_PARTITION_CONFLICT", operation("SERIES", "s1", 2, "extend-first", first))
    local second = copy(db.seasonCalendar.seasons["season-1"].series.s2.data)
    second.startDate = "2026-03-08"
    reject("SERIES_PARTITION_CONFLICT", operation("SERIES", "s2", 1, "extend-second", second))
    local third = copy(db.seasonCalendar.seasons["season-1"].series.s2.data)
    third.startDate = "2026-03-29"
    apply(operation("SERIES_FUTURE", "s2", 1, "split-again", {
      cutDate = "2026-03-29", successorId = "s3", successor = third }))
    local state = db.seasonCalendar.seasons["season-1"]
    assert_equal("2026-03-14", state.series.s1.data.endDate)
    assert_equal("2026-03-28", state.series.s2.data.endDate)
    assert_equal("2026-03-15", state.series.s2.partitionStart)
    assert_equal("2026-03-29", state.series.s2.partitionEndExclusive)
    assert_equal("2026-03-29", state.series.s3.partitionStart)
    local march = assert(calendar.ProjectSeriesMonth("season-1", 2026, 3))
    assert_equal(6, #march)
    assert_equal("s1", march[1].seriesId)
    assert_equal("s2", march[3].seriesId)
    assert_equal("s3", march[5].seriesId)
  end)
  describe("attendance responses (FR-082)", function()
    local function enroll(id, owner, status)
      db.seasonalRoster.seasons["season-1"].enrollments[id] = {
        enrollmentId = id, seasonId = "season-1", status = status or "APPROVED",
        ownerCharacterKey = owner, character = owner }
    end
    local function responseOp(id, opId, revision, data)
      local key = data.eventId and ("event:" .. data.eventId)
        or ("series:" .. data.seriesId .. ":" .. data.originalDate)
      return operation("RESPONSE", data.enrollmentId .. ":at:" .. key, revision, opId, data)
    end
    local function asPlayer(body)
      player = "Player-Realm"
      assert_true(_G.Dibs.Identity.RefreshRoster())
      body()
      player = "Gm-Realm"
      assert_true(_G.Dibs.Identity.RefreshRoster())
    end
    local function copyValue(value)
      if type(value) ~= "table" then return value end
      local result = {}
      for key, item in pairs(value) do result[key] = copyValue(item) end
      return result
    end
    local function responseFixtureRecord(id, data)
      return { guildKey = "realm:guild", seasonId = "season-1", id = id,
        revision = 1, data = copyValue(data) }
    end
    local function fixtureSeasonStore()
      db.seasonCalendar = { schema = 1, guildKey = "realm:guild", seasons = {
        ["season-1"] = { groups = { g1 = responseFixtureRecord("g1", { name = "g1" }) },
          instances = { i1 = responseFixtureRecord("i1", { name = "Raid" }) }, events = {} },
      }, operations = {}, audit = {}, operationCount = 0 }
    end
    local function setupEvent()
      fixtureSeasonStore()
      db.seasonCalendar.seasons["season-1"].events.e1 = responseFixtureRecord("e1", {
        groupId = "g1", instanceId = "i1", date = "2026-03-01", time = "20:30",
        timeBasis = "server", duration = 180, difficulty = "HEROIC" })
    end
    local function fixtureWeeklySeries()
      fixtureSeasonStore()
      db.seasonCalendar.seasons["season-1"].series = { s1 = responseFixtureRecord("s1", {
        groupId = "g1", instanceId = "i1", startDate = "2026-03-01", weekday = 7,
        time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" }) }
    end
    local function fixtureCancelledException(id, data)
      local season = db.seasonCalendar.seasons["season-1"]
      season.occurrences = season.occurrences or {}
      season.occurrences[id] = responseFixtureRecord(id, data)
    end

    writeDependentIt("lets a non-privileged enrolled player write only their own response", function()
      setupEvent()
      enroll("p1", "player-realm")
      enroll("p2", "gm-realm")
      asPlayer(function()
        apply(responseOp("r1", "resp-1", 0, { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" }))
        local saved = db.seasonCalendar.seasons["season-1"].responses["p1:at:event:e1"]
        assert_not_nil(saved)
        assert_equal(1, saved.revision)
        assert_equal("CONFIRMED", saved.data.state)
        assert_nil(saved.data.reason)
        reject("OWNER_MISMATCH", responseOp("r2", "resp-2", 0,
          { enrollmentId = "p2", eventId = "e1", state = "CONFIRMED" }))
      end)
    end)

    writeDependentIt("requires a bounded reason exactly for absence and tentative", function()
      setupEvent()
      enroll("p1", "player-realm")
      asPlayer(function()
        reject("INVALID_DATA", responseOp("r1", "resp-1", 0,
          { enrollmentId = "p1", eventId = "e1", state = "ABSENT" }))
        reject("INVALID_DATA", responseOp("r2", "resp-2", 0,
          { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED", reason = "not allowed" }))
        apply(responseOp("r3", "resp-3", 0,
          { enrollmentId = "p1", eventId = "e1", state = "ABSENT", reason = "Work shift" }))
        apply(responseOp("r4", "resp-4", 1,
          { enrollmentId = "p1", eventId = "e1", state = "TENTATIVE", reason = "Maybe late" }))
        local saved = db.seasonCalendar.seasons["season-1"].responses["p1:at:event:e1"]
        assert_equal(2, saved.revision)
        assert_equal("TENTATIVE", saved.data.state)
        assert_equal("Maybe late", saved.data.reason)
      end)
    end)

    writeDependentIt("rejects stale revisions and replays the same operation idempotently", function()
      setupEvent()
      enroll("p1", "player-realm")
      asPlayer(function()
        apply(responseOp("r1", "resp-1", 0, { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" }))
        reject("REVISION_CONFLICT", responseOp("r2", "resp-2", 0,
          { enrollmentId = "p1", eventId = "e1", state = "ABSENT", reason = "x" }))
        local replay = responseOp("r1", "resp-1", 0,
          { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" })
        local result = apply(replay)
        assert_true(result.idempotent)
        local count = 0
        for _ in pairs(db.seasonCalendar.operations) do count = count + 1 end
        assert_equal(1, count)
      end)
    end)

    writeDependentIt("fails closed for unapproved, unknown or foreign enrollments and missing references", function()
      setupEvent()
      enroll("pending", "player-realm", "PENDING_REVIEW")
      asPlayer(function()
        reject("ENROLLMENT_NOT_APPROVED", responseOp("r1", "resp-1", 0,
          { enrollmentId = "pending", eventId = "e1", state = "CONFIRMED" }))
        reject("ENROLLMENT_NOT_FOUND", responseOp("r2", "resp-2", 0,
          { enrollmentId = "ghost", eventId = "e1", state = "CONFIRMED" }))
      end)
      enroll("p1", "player-realm")
      asPlayer(function()
        reject("REFERENCE_NOT_FOUND", responseOp("r3", "resp-3", 0,
          { enrollmentId = "p1", eventId = "missing", state = "CONFIRMED" }))
      end)
      db.seasonCalendar.seasons["season-1"].events.e1.cancelled = true
      asPlayer(function()
        reject("EVENT_CANCELLED", responseOp("r4", "resp-4", 0,
          { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" }))
      end)
    end)

    writeDependentIt("validates series occurrence references including cancelled exceptions", function()
      fixtureWeeklySeries()
      enroll("p1", "player-realm")
      asPlayer(function()
        apply(responseOp("r1", "resp-1", 0,
          { enrollmentId = "p1", seriesId = "s1", originalDate = "2026-03-01", state = "CONFIRMED" }))
        reject("OCCURRENCE_NOT_FOUND", responseOp("r2", "resp-2", 0,
          { enrollmentId = "p1", seriesId = "s1", originalDate = "2026-03-02", state = "CONFIRMED" }))
      end)
      fixtureCancelledException("s1#2026-03-08", {
        seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-08", cancelled = true })
      asPlayer(function()
        reject("EVENT_CANCELLED", responseOp("r3", "resp-3", 0,
          { enrollmentId = "p1", seriesId = "s1", originalDate = "2026-03-08", state = "CONFIRMED" }))
      end)
    end)

    writeDependentIt("keeps privileged writes privileged while responses stay owner-bound", function()
      setupEvent()
      enroll("p1", "player-realm")
      asPlayer(function()
        reject("GUILD_ADMIN_REQUIRED", group("g9", "group-9"))
        apply(responseOp("r1", "resp-1", 0, { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" }))
      end)
      apply(group("g9", "group-9"))
      assert_not_nil(db.seasonCalendar.seasons["season-1"].groups.g9)
    end)

    writeDependentIt("applies validated remote operations with the remote sender as actor", function()
      setupEvent()
      enroll("p1", "player-realm")
      local remote = responseOp("r1", "resp-remote-1", 0,
        { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" })
      local applied, reason = Dibs.SeasonCalendar.ApplyRemoteOperation(remote, "Player-Realm")
      assert_not_nil(applied, reason)
      assert_false(applied.idempotent)
      local savedOp = db.seasonCalendar.operations["resp-remote-1"]
      assert_not_nil(savedOp)
      assert_equal("player-realm", savedOp.actor)
      local saved = db.seasonCalendar.seasons["season-1"].responses["p1:at:event:e1"]
      assert_not_nil(saved)
      assert_equal("CONFIRMED", saved.data.state)
    end)

    writeDependentIt("replays a remote operation idempotently and rejects forged senders", function()
      setupEvent()
      enroll("p1", "player-realm")
      local remote = responseOp("r1", "resp-remote-1", 0,
        { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" })
      assert_not_nil(Dibs.SeasonCalendar.ApplyRemoteOperation(remote, "Player-Realm"))
      local replay = Dibs.SeasonCalendar.ApplyRemoteOperation(remote, "Player-Realm")
      assert_not_nil(replay)
      assert_true(replay.idempotent)
      local count = 0
      for _ in pairs(db.seasonCalendar.operations) do count = count + 1 end
      assert_equal(1, count)
      local foreign = responseOp("r2", "resp-remote-2", 1,
        { enrollmentId = "p1", eventId = "e1", state = "ABSENT", reason = "x" })
      local rejected, rejectReason = Dibs.SeasonCalendar.ApplyRemoteOperation(foreign, "Officer-Realm")
      assert_nil(rejected)
      assert_equal("OWNER_MISMATCH", rejectReason)
    end)

    writeDependentIt("applies remote privileged writes and surfaces divergent revisions without overwrite", function()
      fixtureSeasonStore()
      local created = group("g-remote", "remote-group")
      local applied, reason = Dibs.SeasonCalendar.ApplyRemoteOperation(created, "Officer-Realm")
      assert_not_nil(applied, reason)
      local savedOp = db.seasonCalendar.operations["remote-group"]
      assert_not_nil(savedOp)
      assert_equal("officer-realm", savedOp.actor)
      local divergent = operation("GROUP", "g-remote", 0, "group-divergent", { name = "other" })
      local rejected, rejectReason = Dibs.SeasonCalendar.ApplyRemoteOperation(divergent, "Officer-Realm")
      assert_nil(rejected)
      assert_equal("REVISION_CONFLICT", rejectReason)
      assert_equal("g-remote", db.seasonCalendar.seasons["season-1"].groups["g-remote"].data.name)
    end)

    writeDependentIt("converges out-of-order delivery once the missing revision arrives", function()
      fixtureSeasonStore()
      local first = group("g-seq", "first")
      local second = operation("GROUP", "g-seq", 1, "group-second", { name = "second" })
      local early, earlyReason = Dibs.SeasonCalendar.ApplyRemoteOperation(second, "Officer-Realm")
      assert_nil(early)
      assert_equal("REVISION_CONFLICT", earlyReason)
      assert_not_nil(Dibs.SeasonCalendar.ApplyRemoteOperation(first, "Officer-Realm"))
      local late, lateReason = Dibs.SeasonCalendar.ApplyRemoteOperation(second, "Officer-Realm")
      assert_not_nil(late, lateReason)
      assert_equal(2, db.seasonCalendar.seasons["season-1"].groups["g-seq"].revision)
      assert_equal("second", db.seasonCalendar.seasons["season-1"].groups["g-seq"].data.name)
    end)

    writeDependentIt("projects occurrence responses with the write-targeting evidence", function()
      setupEvent()
      enroll("p1", "player-realm")
      enroll("p2", "gm-realm")
      local first = responseOp("r1", "resp-1", 0, { enrollmentId = "p1", eventId = "e1", state = "CONFIRMED" })
      assert_not_nil(Dibs.SeasonCalendar.ApplyRemoteOperation(first, "Player-Realm"))
      local second = responseOp("r2", "resp-2", 0,
        { enrollmentId = "p2", eventId = "e1", state = "ABSENT", reason = "Raid overlap" })
      assert_not_nil(Dibs.SeasonCalendar.ApplyRemoteOperation(second, "Gm-Realm"))
      local rows, reason = Dibs.SeasonCalendar.GetOccurrenceResponses("season-1", { eventId = "e1" })
      assert_not_nil(rows, reason)
      assert_equal(2, #rows)
      assert_equal("p1", rows[1].enrollmentId)
      assert_equal("CONFIRMED", rows[1].state)
      assert_nil(rows[1].reason)
      assert_equal(1, rows[1].revision)
      assert_equal("p1:at:event:e1", rows[1].id)
      assert_equal("p2", rows[2].enrollmentId)
      assert_equal("Raid overlap", rows[2].reason)
      local empty = Dibs.SeasonCalendar.GetOccurrenceResponses("season-1",
        { seriesId = "s1", originalDate = "2026-03-01" })
      assert_not_nil(empty)
      assert_equal(0, #empty)
      local invalid, invalidReason = Dibs.SeasonCalendar.GetOccurrenceResponses("season-1",
        { seriesId = "s1", originalDate = "not-a-date" })
      assert_nil(invalid)
      assert_equal("INVALID_INPUT", invalidReason)
    end)
  end)
  describe("guild events (FR-081)", function()
    local function guildEvent(id, opId, extra)
      local data = { kind = "GUILD", title = "Social night", date = "2026-03-05",
        time = "20:30", timeBasis = "server", duration = 120 }
      if extra then for key, value in pairs(extra) do data[key] = value end end
      return operation("EVENT", id, 0, opId, data)
    end
    local function guildSeries(id, opId, extra)
      local data = { kind = "GUILD", title = "Weekly social", startDate = "2026-03-01",
        weekday = 7, time = "21:00", timeBasis = "server", duration = 90 }
      if extra then for key, value in pairs(extra) do data[key] = value end end
      return operation("SERIES", id, 0, opId, data)
    end

    writeDependentIt("creates guild events and series without any raid references", function()
      fixtureReferences()
      apply(guildEvent("ge1", "ge1-op"))
      apply(guildSeries("gs1", "gs1-op"))
      local season = db.seasonCalendar.seasons["season-1"]
      assert_equal("GUILD", season.events.ge1.data.kind)
      assert_equal("Social night", season.events.ge1.data.title)
      assert_nil(season.events.ge1.data.groupId)
      assert_equal("GUILD", season.series.gs1.data.kind)
      -- Raid entities in the same season are unaffected.
      apply(operation("EVENT", "e1", 0, "e1-op", { groupId = "g1", instanceId = "i1",
        date = "2026-03-02", time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" }))
      assert_equal("HEROIC", season.events.e1.data.difficulty)
    end)

    writeDependentIt("rejects invalid guild shapes and raid/guild hybrids", function()
      fixtureReferences()
      -- Guild event without a title (constructed explicitly: pairs() never
      -- iterates nil values, so a merge helper cannot express absence).
      local noTitle = guildEvent("ge1", "ge1-op")
      noTitle.data.title = nil
      reject("INVALID_DATA", noTitle)
      -- Guild event carrying raid references.
      reject("INVALID_DATA", guildEvent("ge1", "ge1-op", { groupId = "g1" }))
      reject("INVALID_DATA", guildEvent("ge1", "ge1-op", { instanceId = "i1" }))
      reject("INVALID_DATA", guildEvent("ge1", "ge1-op", { difficulty = "NORMAL" }))
      -- Unknown kind.
      reject("INVALID_DATA", guildEvent("ge1", "ge1-op", { kind = "OTHER" }))
      -- Raid event carrying a title.
      reject("INVALID_DATA", operation("EVENT", "e1", 0, "e1-op", { groupId = "g1",
        instanceId = "i1", date = "2026-03-02", time = "20:30", timeBasis = "server",
        duration = 180, difficulty = "HEROIC", title = "Hybrid" }))
      -- Oversized or blank titles, control characters in description.
      reject("INVALID_DATA", guildEvent("ge1", "ge1-op", { title = string.rep("x", 121) }))
      reject("INVALID_DATA", guildEvent("ge1", "ge1-op", { title = "   " }))
      reject("INVALID_DATA", guildEvent("ge1", "ge1-op", { description = "line\nbreak" }))
      -- Nothing was written.
      assert_nil(next(db.seasonCalendar.seasons["season-1"].events))
    end)

    writeDependentIt("keeps kind immutable on event and series edits", function()
      fixtureReferences()
      apply(guildEvent("ge1", "ge1-op"))
      local edit = guildEvent("ge1", "ge1-edit")
      edit.expectedRevision = 1
      edit.data = { groupId = "g1", instanceId = "i1", date = "2026-03-05",
        time = "20:30", timeBasis = "server", duration = 120, difficulty = "NORMAL" }
      reject("INVALID_DATA", edit)
      apply(guildSeries("gs1", "gs1-op"))
      local seriesEdit = operation("SERIES", "gs1", 1, "gs1-edit", {
        groupId = "g1", instanceId = "i1", startDate = "2026-03-01", weekday = 7,
        time = "21:00", timeBasis = "server", duration = 90, difficulty = "NORMAL" })
      reject("INVALID_DATA", seriesEdit)
    end)

    writeDependentIt("validates the occurrence kind mirror against the series", function()
      fixtureSeries()
apply(guildSeries("gs1", "gs1-op"))
      -- Guild occurrence mirroring GUILD: accepted, no difficulty.
      apply(operation("OCCURRENCE", "gs1#2026-03-01", 0, "occ-1", {
        seriesId = "gs1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = false,
        kind = "GUILD", date = "2026-03-02", time = "21:30", timeBasis = "server", duration = 60 }))
      -- Guild occurrence carrying difficulty: rejected.
      reject("INVALID_DATA", operation("OCCURRENCE", "gs1#2026-03-08", 0, "occ-2", {
        seriesId = "gs1", seriesRevision = 1, originalDate = "2026-03-08", cancelled = false,
        kind = "GUILD", date = "2026-03-09", time = "21:30", timeBasis = "server", duration = 60,
        difficulty = "NORMAL" }))
      -- Mirror mismatch: RAID-shaped occurrence on a GUILD series.
      reject("INVALID_DATA", operation("OCCURRENCE", "gs1#2026-03-15", 0, "occ-3", {
        seriesId = "gs1", seriesRevision = 1, originalDate = "2026-03-15", cancelled = false,
        date = "2026-03-16", time = "21:30", timeBasis = "server", duration = 60, difficulty = "NORMAL" }))
      -- Mirror mismatch: GUILD occurrence on a RAID series.
      reject("INVALID_DATA", operation("OCCURRENCE", "s1#2026-03-01", 0, "occ-4", {
        seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = false,
        kind = "GUILD", date = "2026-03-02", time = "21:30", timeBasis = "server", duration = 60 }))
      -- Cancelled occurrences carry no kind mirror at all.
      reject("INVALID_DATA", operation("OCCURRENCE", "gs1#2026-03-22", 0, "occ-5", {
        seriesId = "gs1", seriesRevision = 1, originalDate = "2026-03-22", cancelled = true,
        kind = "GUILD" }))
      apply(operation("OCCURRENCE", "gs1#2026-03-22", 0, "occ-6", {
        seriesId = "gs1", seriesRevision = 1, originalDate = "2026-03-22", cancelled = true }))
    end)

    writeDependentIt("projects guild rows with kind and title, moved occurrences included", function()
      fixtureSeries()
      apply(guildEvent("ge1", "ge1-op", { description = "Bring your alts" }))
      apply(guildSeries("gs1", "gs1-op"))
      apply(operation("OCCURRENCE", "gs1#2026-03-01", 0, "occ-1", {
        seriesId = "gs1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = false,
        kind = "GUILD", date = "2026-03-02", time = "21:30", timeBasis = "server", duration = 60 }))
      local rows = assert(calendar.ProjectMonth("season-1", 2026, 3))
      local eventRow, movedRow, plainRow
      for _, row in ipairs(rows) do
        if row.eventId == "ge1" then eventRow = row end
        if row.seriesId == "gs1" and row.originalDate == "2026-03-01" then movedRow = row end
        if row.seriesId == "gs1" and row.originalDate == "2026-03-08" then plainRow = row end
      end
      assert_not_nil(eventRow)
      assert_equal("GUILD", eventRow.kind)
      assert_equal("Social night", eventRow.title)
      assert_equal("Bring your alts", eventRow.description)
      assert_nil(eventRow.difficulty)
      assert_not_nil(movedRow)
      assert_equal("Weekly social", movedRow.title)
      assert_equal("21:30", movedRow.time)
      assert_not_nil(plainRow)
      assert_equal("Weekly social", plainRow.title)
      -- Raid rows keep their raid shape.
      local raidRow
      for _, row in ipairs(rows) do if row.seriesId == "s1" then raidRow = row break end end
      assert_not_nil(raidRow)
      assert_nil(raidRow.kind)
      assert_equal("HEROIC", raidRow.difficulty)
    end)

    writeDependentIt("accepts attendance responses on guild occurrences unchanged", function()
      fixtureReferences()
      apply(guildEvent("ge1", "ge1-op"))
      db.seasonalRoster.seasons["season-1"].enrollments.p1 = {
        enrollmentId = "p1", seasonId = "season-1", status = "APPROVED",
        ownerCharacterKey = "player-realm", character = "player-realm" }
      player = "Player-Realm"
      assert_true(_G.Dibs.Identity.RefreshRoster())
      apply(operation("RESPONSE", "p1:at:event:ge1", 0, "resp-1", {
        enrollmentId = "p1", eventId = "ge1", state = "CONFIRMED" }))
      player = "Gm-Realm"
      assert_true(_G.Dibs.Identity.RefreshRoster())
      local saved = db.seasonCalendar.seasons["season-1"].responses["p1:at:event:ge1"]
      assert_not_nil(saved)
      assert_equal("CONFIRMED", saved.data.state)
    end)
  end)
end)

describe("Season calendar with actual Dibs services", function()
  local H = require("helpers.season_activation")
  local dibs, seasonId, calendar, db, guildKey
  local function op(kind, id, revision, opId, data)
    return { guildKey = guildKey, seasonId = seasonId, entityType = kind, entityId = id,
      expectedRevision = revision, operationId = opId, data = data }
  end
  local function apply(value)
    local result, reason = calendar.ApplyLocalOperation(value)
    assert_not_nil(result, reason)
    return result
  end
  local function reject(code, value)
    local result, reason = calendar.ApplyLocalOperation(value)
    assert_nil(result)
    assert_equal(code, reason)
  end
  before_each(function()
    dibs, seasonId = H.make(false, true)
    assert(loadfile("src/modules/RaidCalendar.lua"))()
    assert(loadfile("src/modules/SeasonCalendar.lua"))()
    calendar, db, guildKey = dibs.SeasonCalendar, dibs.GetDB(), dibs.GetGuildKey()
  end)

  writeDependentIt("uses the real readiness and lifecycle services including archived seasons", function()
    assert_true(dibs.SeasonalRoster.CheckReady())
    assert_false(dibs.SeasonalRoster.GetSeasonLifecycle(seasonId).readOnly)
    apply(op("GROUP", "g1", 0, "g1-op", { name = "Group" }))
    local season = db.seasonalRoster.seasons[seasonId]
    season.revisions[tostring(season.currentRevision)].lifecycleState = "ARCHIVED"
    reject("SEASON_READ_ONLY", op("GROUP", "g2", 0, "g2-op", { name = "Group" }))
    assert_nil(db.seasonCalendar.seasons[seasonId].groups.g2)
    dibs.persistenceStatus = { state = "FUTURE_UNSUPPORTED", readOnly = true }
    reject("PERSISTENCE_READ_ONLY", op("GROUP", "g2", 0, "g2-op", { name = "Group" }))
  end)

  it("admits remote preflight for a real officer and respects local feature disablement", function()
    local officerOp = op("GROUP", "g1", 0, "g1-op", { name = "Group" })
    local decision, reason = calendar.ValidateReceivedOperation(officerOp, "Officer-Realm")
    assert_not_nil(decision, reason)
    assert_nil(dibs.GetDB().seasonCalendar)
    local unknown, why = calendar.ValidateReceivedOperation(officerOp, "Player-Realm")
    assert_nil(unknown)
    assert_equal("GUILD_ADMIN_REQUIRED", why)
    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = false }, nil, "test disable"))
    assert_false(dibs.SeasonalRoster.CheckReady())
    reject("MODULE_DISABLED", officerOp)
    assert_nil(dibs.GetDB().seasonCalendar)
  end)

  writeDependentIt("observes read-only recovery triggered by the real GetDB before writing", function()
    local rootName = dibs.SAVED_VARIABLE_NAME or "RCLootCouncil_dibsDB"
    local previousRoot, previousSource, previousStatus = _G[rootName], dibs._persistenceSource, dibs.persistenceStatus
    local future = { schemaVersion = 99999, marker = "unchanged" }
    _G[rootName] = future
    local result, reason = calendar.ApplyLocalOperation(op("GROUP", "g1", 0, "g1-op", { name = "Group" }))
    assert_nil(result)
    assert_equal("PERSISTENCE_READ_ONLY", reason)
    assert_equal("FUTURE_UNSUPPORTED", dibs.GetPersistenceStatus().state)
    assert_true(_G[rootName] == future)
    assert_equal("unchanged", future.marker)
    _G[rootName], dibs._persistenceSource, dibs.persistenceStatus = previousRoot, previousSource, previousStatus
    dibs._persistenceRuntimeDB = nil
  end)

  writeDependentIt("writes and projects an occurrence with real lifecycle, identity and persistence services", function()
    apply(op("GROUP", "g1", 0, "g1-op", { name = "Group" }))
    apply(op("INSTANCE", "i1", 0, "i1-op", { name = "Raid" }))
    apply(op("SERIES", "s1", 0, "s1-op", { groupId = "g1", instanceId = "i1",
      startDate = "2026-03-01", weekday = 7, time = "20:30", timeBasis = "server",
      duration = 180, difficulty = "HEROIC" }))
    apply(op("OCCURRENCE", "s1#2026-03-01", 0, "o1-op", {
      seriesId = "s1", seriesRevision = 1, originalDate = "2026-03-01", cancelled = false,
      date = "2026-04-10", time = "21:00", timeBasis = "server", duration = 120, difficulty = "NORMAL" }))
    local successor = dibs.DeepCopy(db.seasonCalendar.seasons[seasonId].series.s1.data)
    successor.startDate = "2026-03-15"
    local split = op("SERIES_FUTURE", "s1", 1, "s1-split", {
      cutDate = "2026-03-15", successorId = "s2", successor = successor })
    apply(split)
    assert_true(apply(split).idempotent)
    local april = assert(calendar.ProjectSeriesMonth(seasonId, 2026, 4))
    local found = false
    for _, item in ipairs(april) do
      if item.originalDate == "2026-03-01" then found = item.date == "2026-04-10" end
    end
    assert_true(found)
    assert_equal("gamemaster-realm", db.seasonCalendar.audit[4].actor)
    assert_equal("s1#2026-03-01", db.seasonCalendar.audit[5].retainedExceptions[1].id)
  end)

  writeDependentIt("assigns only a real same-season enrollment without changing its state", function()
    apply(op("GROUP", "g1", 0, "g1-op", { name = "Group" }))
    local enrollments = db.seasonalRoster.seasons[seasonId].enrollments
    local enrollmentId, enrollment = next(enrollments)
    assert_not_nil(enrollment)
    local before = dibs.DeepCopy(enrollment)
    local assignment = op("ASSIGNMENT", "a1", 0, "a1-op",
      { groupId = "g1", enrollmentId = enrollmentId, active = true })
    apply(assignment)
    assert_equal(before.revision, enrollment.revision)
    assert_equal(before.status, enrollment.status)
    assert_equal(before.characterKey, enrollment.characterKey)
    local duplicate = op("ASSIGNMENT", "a2", 0, "a2-op",
      { groupId = "g1", enrollmentId = enrollmentId, active = true })
    reject("ASSIGNMENT_ALREADY_EXISTS", duplicate)
    local missing = op("ASSIGNMENT", "a3", 0, "a3-op",
      { groupId = "g1", enrollmentId = "unknown", active = true })
    reject("ENROLLMENT_NOT_FOUND", missing)
    local removed = op("ASSIGNMENT", "a1", 1, "a1-revoke",
      { groupId = "g1", enrollmentId = enrollmentId, active = false })
    apply(removed)
    assert_true(db.seasonCalendar.audit[3].before.data.active)
    assert_false(db.seasonCalendar.seasons[seasonId].assignments.a1.data.active)
    assert_equal(before.revision, enrollment.revision)
    local changedIdentity = op("ASSIGNMENT", "a1", 2, "a1-move",
      { groupId = "g1", enrollmentId = "other", active = true })
    reject("ASSIGNMENT_ID_CONFLICT", changedIdentity)
  end)


end)

