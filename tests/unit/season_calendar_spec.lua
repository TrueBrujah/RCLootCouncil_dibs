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

  it("uses the actual local roster actor and configured officer rank, not claims", function()
    local op = group("g1", "op1")
    op.author = "Gm-Realm"
    reject("INVALID_OPERATION", op)
    op.author = nil
    player = "Player-Realm"
    reject("GUILD_ADMIN_REQUIRED", op)
    assert_nil(db.seasonCalendar)
    player = "Officer-Realm"
    apply(op)
    assert_equal("officer-realm", db.seasonCalendar.audit[1].actor)
    assert_equal("realm:guild", db.seasonCalendar.audit[1].guildKey)
    assert_equal("season-1", db.seasonCalendar.audit[1].seasonId)
  end)

  it("fails closed if roster authority, guild, persistence or feature availability is unknown", function()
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

  it("rejects all remote actors without verifiable freshness, including stale privileged roster entries", function()
    local op = group("g1", "op1")
    local result, reason = calendar.ValidateReceivedOperation(op, nil)
    assert_nil(result)
    assert_equal("AUTHORITY_UNAVAILABLE", reason)
    assert_true(_G.Dibs.Identity.RefreshRoster())
    assert_equal("gm", _G.Dibs.Permissions.GetGuildRole("Gm-Realm"))
    -- The API still returns the former GM and officer; no server freshness proof exists.
    for _, sender in ipairs({ "Gm-Realm", "Officer-Realm", "Player-Realm" }) do
      result, reason = calendar.ValidateReceivedOperation(op, sender)
      assert_nil(result)
      assert_equal("ROSTER_FRESHNESS_UNAVAILABLE", reason)
    end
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
    apply(op)
    result, reason = calendar.ValidateReceivedOperation(op, "Gm-Realm")
    assert_nil(result)
    assert_equal("ROSTER_FRESHNESS_UNAVAILABLE", reason)
    assert_equal(1, #db.seasonCalendar.audit)
  end)

  it("retains revisions and audit history and rejects stale or divergent replay", function()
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

  it("preserves stored event versions and rejects missing or corrupted references before mutation", function()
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

  it("fails closed for unavailable audit clock, sandbox and archived season", function()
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

  it("rechecks persistence immediately before committing staged data", function()
    local getDB, calls = _G.Dibs.GetDB, 0
    _G.Dibs.GetDB = function()
      calls = calls + 1
      if calls >= 3 then readOnly = true end
      return getDB()
    end
    reject("PERSISTENCE_READ_ONLY", group("g1", "op1"))
    assert_nil(db.seasonCalendar)
  end)

  it("does not copy existing calendar history on each mutation", function()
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

  it("preserves an existing store if persistence becomes read-only before commit", function()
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

  it("validates punctual events, references and dates without prohibiting simultaneous events", function()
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

  it("isolates seasons and refuses unknown schema or foreign guild without replacing data", function()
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

  it("creates unbounded weekly series and projects only the selected grid", function()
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

  it("bounds and validates series dates and stops recurrence at the inclusive end", function()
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

  it("moves one occurrence outside its original grid and projects it into the destination grid", function()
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

  it("cancels a single original date and retains its prior replacement in audit", function()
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

  it("rejects malformed, stale and non-occurrence references before storing an exception", function()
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

  it("edits a whole series while preserving exceptions and their recorded revision", function()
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

  it("refuses a whole-series edit that would orphan an existing exception", function()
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

  it("refuses changing an exception's inherited group or instance", function()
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

  it("splits an endless series at an original occurrence while retaining earlier exceptions", function()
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

  it("rejects cutover dates or future exceptions that cannot retain their original series identity", function()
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

  it("preserves split boundaries against later whole-series edits and repeated splits", function()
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

  it("uses the real readiness and lifecycle services including archived seasons", function()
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

  it("denies remote preflight even for a real officer and respects local feature disablement", function()
    local officerOp = op("GROUP", "g1", 0, "g1-op", { name = "Group" })
    local decision, reason = calendar.ValidateReceivedOperation(officerOp, "Officer-Realm")
    assert_nil(decision)
    assert_equal("ROSTER_FRESHNESS_UNAVAILABLE", reason)
    local unknown, reason = calendar.ValidateReceivedOperation(officerOp, "Player-Realm")
    assert_nil(unknown)
    assert_equal("ROSTER_FRESHNESS_UNAVAILABLE", reason)
    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = false }, nil, "test disable"))
    assert_false(dibs.SeasonalRoster.CheckReady())
    reject("MODULE_DISABLED", officerOp)
    assert_nil(dibs.GetDB().seasonCalendar)
  end)

  it("observes read-only recovery triggered by the real GetDB before writing", function()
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

  it("writes and projects an occurrence with real lifecycle, identity and persistence services", function()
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

  it("assigns only a real same-season enrollment without changing its state", function()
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
