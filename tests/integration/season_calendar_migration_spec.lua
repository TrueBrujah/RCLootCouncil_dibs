local H = require("helpers.season_activation")

local function loadCalendar()
  assert(loadfile("src/modules/RaidCalendar.lua"))()
  assert(loadfile("src/modules/SeasonCalendar.lua"))()
  assert(loadfile("src/modules/SeasonCalendarLegacy.lua"))()
end

-- Persist synthetic history directly: calendar writes are unavailable until
-- roster freshness can be verified; these tests exercise recovery, not authority.
local function saveCalendarFixture(dibs, operation)
  local db = dibs.GetDB()
  local calendar = db.seasonCalendar or {
    schema = 1, guildKey = dibs.GetGuildKey(), seasons = {}, operations = {}, audit = {}, operationCount = 0,
  }
  local season = calendar.seasons[operation.seasonId] or { groups = {}, instances = {}, events = {}, assignments = {} }
  local collection = operation.entityType == "GROUP" and season.groups or season.assignments
  local record = { guildKey = operation.guildKey, seasonId = operation.seasonId,
    id = operation.entityId, revision = 1, data = dibs.DeepCopy(operation.data) }
  collection[operation.entityId] = record
  calendar.seasons[operation.seasonId] = season
  calendar.operations[operation.operationId] = { actor = H.members[1]:lower(), operation = dibs.DeepCopy(operation) }
  calendar.audit[#calendar.audit + 1] = { operationId = operation.operationId, actor = H.members[1]:lower(),
    guildKey = operation.guildKey, seasonId = operation.seasonId, entityType = operation.entityType,
    entityId = operation.entityId, revision = 1, after = dibs.DeepCopy(record), timestamp = dibs.GetTimestamp() }
  calendar.operationCount = calendar.operationCount + 1
  db.seasonCalendar = calendar
end

local function addAssignment(dibs, seasonId, enrollmentId, active)
  saveCalendarFixture(dibs, {
    guildKey = dibs.GetGuildKey(), seasonId = seasonId, entityType = "GROUP",
    entityId = "restore-group", expectedRevision = 0, operationId = "restore-group",
    data = { name = "Synthetic restore group" },
  })
  saveCalendarFixture(dibs, {
    guildKey = dibs.GetGuildKey(), seasonId = seasonId, entityType = "ASSIGNMENT",
    entityId = "restore-assignment", expectedRevision = 0, operationId = "restore-assignment",
    data = { groupId = "restore-group", enrollmentId = enrollmentId, active = active },
  })
end

local function assertRestoreRejected(dibs, restore)
  local db = dibs.GetDB()
  local before = assert(dibs.ImportExport.Encode(db))
  local result, reason = restore()
  assert_nil(result)
  assert_equal("CALENDAR_RESTORE_REFERENCES_CONFLICT", reason)
  assert_equal(before, assert(dibs.ImportExport.Encode(db)))
end

describe("season calendar persistence compatibility", function()
  it("preserves old schedules and ledger across repeated reloads without creating calendar identities", function()
    local dibs, seasonId = H.make(false, true)
    local db = dibs.GetDB()
    local season = db.seasonalRoster.seasons[seasonId]
    local revision = season.currentRevision
    local record = season.revisions[tostring(revision)]
    record.raidSchedule = { { weekday = 1, startTime = "20:00", durationMinutes = 180, timeZone = "server" } }
    local scheduleHash = dibs.Sync.CalculateContentHash(record.raidSchedule)
    local transactions = {}
    for id, tx in pairs(db.ledger.transactions) do transactions[id] = dibs.Sync.CalculateContentHash(tx) end
    assert_not_nil(next(transactions))
    local saved = _G.RCLootCouncil_dibsDB
    for _ = 1, 2 do
      dibs = H.load(nil, saved)
      loadCalendar()
      db = dibs.GetDB()
      season = db.seasonalRoster.seasons[seasonId]
      record = season.revisions[tostring(revision)]
      assert_equal(scheduleHash, dibs.Sync.CalculateContentHash(record.raidSchedule))
      for id, hash in pairs(transactions) do
        assert_equal(hash, dibs.Sync.CalculateContentHash(db.ledger.transactions[id]))
      end
      assert_nil(db.seasonCalendar)
      local legacy, reason = dibs.SeasonCalendarLegacy.Project(db.seasonalRoster, seasonId,
        revision, "2026-03-01", "2026-03-14")
      assert_not_nil(legacy, reason)
      assert_equal("SEASON_BOUNDS_NOT_APPLIED", legacy.patterns[1].candidateStatus)
      assert_nil(legacy.patterns[1].groupId)
      assert_nil(legacy.patterns[1].instanceId)
      saved = _G.RCLootCouncil_dibsDB
    end
  end)

  it("preserves an unsupported future calendar schema and rejects projection after reload", function()
    local dibs, seasonId = H.make(false, true)
    local db, guildKey = dibs.GetDB(), dibs.GetGuildKey()
    db.seasonCalendar = { schema = 999, guildKey = guildKey, marker = "preserved" }
    local saved = _G.RCLootCouncil_dibsDB
    dibs = H.load(nil, saved)
    loadCalendar()
    db = dibs.GetDB()
    local ledgerHash = dibs.Sync.CalculateContentHash(db.ledger.transactions)
    local result, reason = dibs.SeasonCalendar.GetChoices(seasonId)
    assert_nil(result)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", reason)
    assert_equal(999, db.seasonCalendar.schema)
    assert_equal("preserved", db.seasonCalendar.marker)
    assert_equal(ledgerHash, dibs.Sync.CalculateContentHash(db.ledger.transactions))
  end)

  it("persists a calendar operation and its replay index across repeated reloads", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    local operation = { guildKey = dibs.GetGuildKey(), seasonId = seasonId,
      entityType = "GROUP", entityId = "g1", expectedRevision = 0,
      operationId = "persisted-operation", data = { name = "Synthetic group" } }
    saveCalendarFixture(dibs, operation)
    local operationHash = dibs.Sync.CalculateContentHash(dibs.GetDB().seasonCalendar.operations)
    local saved = _G.RCLootCouncil_dibsDB
    for _ = 1, 2 do
      dibs = H.load(nil, saved)
      loadCalendar()
      local store = dibs.GetDB().seasonCalendar
      assert_equal(operationHash, dibs.Sync.CalculateContentHash(store.operations))
      assert_equal(1, store.operationCount)
      assert_equal(1, #store.audit)
      assert_equal("Synthetic group", store.seasons[seasonId].groups.g1.data.name)
      saved = _G.RCLootCouncil_dibsDB
    end
  end)

  it("preserves live calendar data when restoring an older full backup", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    local snapshot = assert(dibs.Backup.Create("full", "calendar backup test"))
    saveCalendarFixture(dibs, {
      guildKey = dibs.GetGuildKey(), seasonId = seasonId, entityType = "GROUP",
      entityId = "g1", expectedRevision = 0, operationId = "backup-group",
      data = { name = "Synthetic group" },
    })
    local before = dibs.Sync.CalculateContentHash(dibs.GetDB().seasonCalendar)
    local preview = assert(dibs.Backup.PreviewRestore(snapshot.snapshotId))
    local result = assert(dibs.Backup.Restore(preview.previewId, true, "calendar backup test"))
    assert_equal(before, dibs.Sync.CalculateContentHash(dibs.GetDB().seasonCalendar))
    local reported = false
    for _, key in ipairs(result.keptLocal) do if key == "seasonCalendar" then reported = true end end
    assert_true(reported)
  end)

  it("recovers a calendar from a full snapshot when no live calendar exists", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    local enrollmentId = next(dibs.GetDB().seasonalRoster.seasons[seasonId].enrollments)
    addAssignment(dibs, seasonId, enrollmentId, true)
    local before = dibs.Sync.CalculateContentHash(dibs.GetDB().seasonCalendar)
    local snapshot = assert(dibs.Backup.Create("full", "calendar recovery test"))
    dibs.GetDB().seasonCalendar = nil
    local preview = assert(dibs.Backup.PreviewRestore(snapshot.snapshotId))
    assert(dibs.Backup.Restore(preview.previewId, true, "calendar recovery test"))
    assert_equal(before, dibs.Sync.CalculateContentHash(dibs.GetDB().seasonCalendar))
    local assignments = assert(dibs.SeasonCalendar.GetAssignments(seasonId))
    assert_equal(enrollmentId, assignments[1].data.enrollmentId)
  end)

  it("refuses an older full backup missing a season referenced by the live calendar", function()
    local dibs = H.make(false, true)
    loadCalendar()
    local snapshot = assert(dibs.Backup.Create("full", "before calendar season"))
    local created = dibs.SeasonalRoster.CreateSeason({
      name = "Later calendar season", startAt = dibs.GetTimestamp() + 3000,
      registrationStartAt = dibs.GetTimestamp() + 2000,
    }, "restore-later-season", H.members[1])
    assert_true(created.ok, created.code)
    saveCalendarFixture(dibs, {
      guildKey = dibs.GetGuildKey(), seasonId = created.value, entityType = "GROUP",
      entityId = "later-group", expectedRevision = 0, operationId = "later-group",
      data = { name = "Synthetic later group" },
    })
    assertRestoreRejected(dibs, function() return dibs.Backup.PreviewRestore(snapshot.snapshotId) end)
  end)

  for _, active in ipairs({ true, false }) do
    it("refuses rollback of an enrollment referenced by an " .. (active and "active" or "inactive")
      .. " calendar assignment", function()
      local dibs, seasonId = H.make(false, true)
      loadCalendar()
      local snapshot = assert(dibs.Backup.Create("full", "before later enrollment"))
      local season = dibs.GetDB().seasonalRoster.seasons[seasonId]
      local enrollment = dibs.DeepCopy(select(2, next(season.enrollments)))
      enrollment.enrollmentId = "later-enrollment"
      season.enrollments[enrollment.enrollmentId] = enrollment
      addAssignment(dibs, seasonId, enrollment.enrollmentId, active)
      assertRestoreRejected(dibs, function() return dibs.Backup.PreviewRestore(snapshot.snapshotId) end)
    end)
  end

  it("does not reinterpret an existing enrollment when its calendar assignment survives", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    local season = dibs.GetDB().seasonalRoster.seasons[seasonId]
    local enrollmentId, enrollment = next(season.enrollments)
    addAssignment(dibs, seasonId, enrollmentId, true)
    local snapshot = assert(dibs.Backup.Create("full", "before enrollment change"))
    enrollment.status = "WITHDRAWN"
    assertRestoreRejected(dibs, function() return dibs.Backup.PreviewRestore(snapshot.snapshotId) end)
  end)

  it("rechecks roster compatibility at confirmation before creating a safety snapshot or publishing", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    local snapshot = assert(dibs.Backup.Create("full", "before calendar change"))
    local preview = assert(dibs.Backup.PreviewRestore(snapshot.snapshotId))
    local season = dibs.GetDB().seasonalRoster.seasons[seasonId]
    local enrollmentId, enrollment = next(season.enrollments)
    addAssignment(dibs, seasonId, enrollmentId, true)
    enrollment.status = "WITHDRAWN"
    assertRestoreRejected(dibs, function()
      return dibs.Backup.Restore(preview.previewId, true, "stale calendar preview")
    end)
  end)

  for _, missing in ipairs({ "season", "enrollment" }) do
    it("refuses snapshot calendar recovery over a roster missing its referenced " .. missing, function()
      local dibs, seasonId = H.make(false, true)
      loadCalendar()
      local db = dibs.GetDB()
      local enrollmentId = next(db.seasonalRoster.seasons[seasonId].enrollments)
      addAssignment(dibs, seasonId, enrollmentId, true)
      local snapshot = assert(dibs.Backup.Create("full", "calendar references recovery"))
      db.seasonCalendar = nil
      if missing == "season" then db.seasonalRoster.seasons[seasonId] = nil
      else db.seasonalRoster.seasons[seasonId].enrollments[enrollmentId] = nil end
      assertRestoreRejected(dibs, function() return dibs.Backup.PreviewRestore(snapshot.snapshotId) end)
    end)
  end

  it("rechecks snapshot calendar references at confirmation when no live calendar exists", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    local db = dibs.GetDB()
    local enrollmentId = next(db.seasonalRoster.seasons[seasonId].enrollments)
    addAssignment(dibs, seasonId, enrollmentId, true)
    local snapshot = assert(dibs.Backup.Create("full", "calendar recovery confirmation"))
    db.seasonCalendar = nil
    local preview = assert(dibs.Backup.PreviewRestore(snapshot.snapshotId))
    db.seasonalRoster.seasons[seasonId].enrollments[enrollmentId] = nil
    assertRestoreRejected(dibs, function()
      return dibs.Backup.Restore(preview.previewId, true, "changed recovery references")
    end)
  end)

  for _, historicalOnly in ipairs({ false, true }) do
    it("refuses a snapshot with an orphan " .. (historicalOnly and "historical" or "current")
      .. " assignment even when its roster matches live", function()
      local dibs, seasonId = H.make(false, true)
      loadCalendar()
      local db = dibs.GetDB()
      local enrollmentId = next(db.seasonalRoster.seasons[seasonId].enrollments)
      addAssignment(dibs, seasonId, enrollmentId, false)
      if historicalOnly then db.seasonCalendar.seasons[seasonId].assignments = {} end
      db.seasonalRoster.seasons[seasonId].enrollments[enrollmentId] = nil
      local snapshot = assert(dibs.Backup.Create("full", "orphan reference fixture"))
      db.seasonCalendar = nil
      assertRestoreRejected(dibs, function() return dibs.Backup.PreviewRestore(snapshot.snapshotId) end)
    end)
  end

  it("refuses calendar recovery when an unknown schema prevents reference verification", function()
    local dibs = H.make(false, true)
    dibs.GetDB().seasonCalendar = { schema = 999, guildKey = dibs.GetGuildKey(), marker = "preserved" }
    local snapshot = assert(dibs.Backup.Create("full", "future calendar recovery"))
    dibs.GetDB().seasonCalendar = nil
    assertRestoreRejected(dibs, function() return dibs.Backup.PreviewRestore(snapshot.snapshotId) end)
  end)

  it("keeps the existing full restore behavior when neither side has a calendar", function()
    local dibs, seasonId = H.make(false, true)
    local snapshot = assert(dibs.Backup.Create("full", "without calendar"))
    local db = dibs.GetDB()
    local enrollmentId, enrollment = next(db.seasonalRoster.seasons[seasonId].enrollments)
    local originalStatus = enrollment.status
    enrollment.status = "WITHDRAWN"
    local preview = assert(dibs.Backup.PreviewRestore(snapshot.snapshotId))
    assert(dibs.Backup.Restore(preview.previewId, true, "restore roster without calendar"))
    assert_equal(originalStatus, db.seasonalRoster.seasons[seasonId].enrollments[enrollmentId].status)
    assert_nil(db.seasonCalendar)
  end)

  it("rejects a full import containing unverified calendar data without changing live data", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    saveCalendarFixture(dibs, {
      guildKey = dibs.GetGuildKey(), seasonId = seasonId, entityType = "GROUP",
      entityId = "g1", expectedRevision = 0, operationId = "import-group",
      data = { name = "Synthetic group" },
    })
    local exported = assert(dibs.ImportExport.Export("full"))
    local before = dibs.Sync.CalculateContentHash(dibs.GetDB().seasonCalendar)
    local preview, reason = dibs.ImportExport.Preview(exported, "full", "append")
    assert_nil(preview)
    assert_equal("CALENDAR_IMPORT_UNAVAILABLE", reason)
    assert_equal(before, dibs.Sync.CalculateContentHash(dibs.GetDB().seasonCalendar))
  end)

  it("rechecks the calendar import gate at confirmation", function()
    local dibs = H.make(false, true)
    local exported = assert(dibs.ImportExport.Export("full"))
    local preview = assert(dibs.ImportExport.Preview(exported, "full", "append"))
    dibs.GetDB().pendingImports[preview.previewId].package.payload.seasonCalendar = { schema = 999 }
    local result, reason = dibs.ImportExport.Apply(preview.previewId, true, "calendar gate test")
    assert_nil(result)
    assert_equal("CALENDAR_IMPORT_UNAVAILABLE", reason)
    assert_nil(dibs.GetDB().seasonCalendar)
  end)

  for _, missing in ipairs({ "season", "enrollment" }) do
    it("rejects a full import that would orphan a live calendar " .. missing, function()
      local dibs, seasonId = H.make(false, true)
      loadCalendar()
      local db = dibs.GetDB()
      local enrollmentId = next(db.seasonalRoster.seasons[seasonId].enrollments)
      local package = assert(dibs.ImportExport.Decode(assert(dibs.ImportExport.Export("full"))))
      addAssignment(dibs, seasonId, enrollmentId, true)
      if missing == "season" then package.payload.seasonalRoster.seasons[seasonId] = nil
      else package.payload.seasonalRoster.seasons[seasonId].enrollments[enrollmentId] = nil end
      local before = assert(dibs.ImportExport.Encode(db))
      local preview, reason = dibs.ImportExport.Preview(package, "full", "append")
      assert_nil(preview)
      assert_equal("CALENDAR_IMPORT_ROSTER_CONFLICT", reason)
      assert_equal(before, assert(dibs.ImportExport.Encode(db)))
    end)
  end

  it("rechecks the imported roster against a calendar created after preview", function()
    local dibs, seasonId = H.make(false, true)
    loadCalendar()
    local db = dibs.GetDB()
    local package = assert(dibs.ImportExport.Decode(assert(dibs.ImportExport.Export("full"))))
    local enrollmentId = next(db.seasonalRoster.seasons[seasonId].enrollments)
    package.payload.seasonalRoster.seasons[seasonId].enrollments[enrollmentId] = nil
    local preview = assert(dibs.ImportExport.Preview(package, "full", "append"))
    addAssignment(dibs, seasonId, enrollmentId, true)
    local before = assert(dibs.ImportExport.Encode(db))
    local result, reason = dibs.ImportExport.Apply(preview.previewId, true, "stale calendar import")
    assert_nil(result)
    assert_equal("CALENDAR_IMPORT_ROSTER_CONFLICT", reason)
    assert_equal(before, assert(dibs.ImportExport.Encode(db)))
  end)

  for _, omitted in ipairs({ false, true }) do
    it("allows an older full import with " .. (omitted and "no" or "the unchanged")
      .. " roster beside a retained calendar", function()
      local dibs, seasonId = H.make(false, true)
      loadCalendar()
      local db = dibs.GetDB()
      local enrollmentId = next(db.seasonalRoster.seasons[seasonId].enrollments)
      local package = assert(dibs.ImportExport.Decode(assert(dibs.ImportExport.Export("full"))))
      if omitted then package.payload.seasonalRoster = nil end
      addAssignment(dibs, seasonId, enrollmentId, true)
      local preview = assert(dibs.ImportExport.Preview(package, "full", "append"))
      assert(dibs.ImportExport.Apply(preview.previewId, true, "compatible calendar import"))
      assert_equal(enrollmentId, assert(dibs.SeasonCalendar.GetAssignments(seasonId))[1].data.enrollmentId)
    end)
  end
end)
