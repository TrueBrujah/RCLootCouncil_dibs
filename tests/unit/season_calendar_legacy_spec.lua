describe("Read-only legacy season schedule projection", function()
  local previousDibs, legacy, store

  local function fixture(schema)
    return { schema = schema or 2, seasons = {
      ["old-season"] = { seasonId = "old-season", currentRevision = 2, revisions = {
        ["1"] = { seasonId = "old-season", revision = 1, startAt = 1793491200,
          endAt = 1800000000, raidSchedule = {
            { weekday = 1, startTime = "20:00", durationMinutes = 180, timeZone = "America/Toronto" },
            { weekday = 2, startTime = "19:30", durationMinutes = 150, difficulty = "HEROIC" },
            { weekday = 7, startTime = "21:00", durationMinutes = 120, timeZone = "", difficulty = "" },
          } },
        ["2"] = { seasonId = "old-season", revision = 2, raidSchedule = {} },
      } },
    } }
  end

  local function project(first, last)
    return legacy.Project(store, "old-season", 1, first or "2026-03-01", last or "2026-03-14")
  end

  local function reject(code, index)
    local result, reason, actualIndex = project()
    assert_nil(result)
    assert_equal(code, reason)
    assert_equal(index, actualIndex)
  end

  before_each(function()
    previousDibs = _G.Dibs
    _G.Dibs = {}
    assert(loadfile("src/modules/RaidCalendar.lua"))()
    assert(loadfile("src/modules/SeasonCalendarLegacy.lua"))()
    legacy = _G.Dibs.SeasonCalendarLegacy
    store = fixture()
  end)

  after_each(function() _G.Dibs = previousDibs end)

  it("uses the requested immutable revision and Sunday-first historical weekdays", function()
    local result = assert_not_nil(project())
    assert_equal("LEGACY_WEEKLY_PATTERN", result.kind)
    assert_equal("seasonalRoster.revisions.raidSchedule", result.provenance.source)
    assert_equal("old-season", result.provenance.seasonId)
    assert_equal(1, result.provenance.revision)
    assert_equal("CALLER_SUPPLIED_STORE", result.provenance.guildScope)
    assert_equal("2026-03-01", result.patterns[1].candidateDates[1])
    assert_equal("2026-03-08", result.patterns[1].candidateDates[2])
    assert_equal("2026-03-02", result.patterns[2].candidateDates[1])
    assert_equal("2026-03-07", result.patterns[3].candidateDates[1])
    assert_equal("2026-03-14", result.patterns[3].candidateDates[2])
    assert_equal("SUNDAY_1", result.patterns[1].weekdayBasis)
    assert_equal(2, result.patterns[2].sourceIndex)
    assert_equal("HEROIC", result.patterns[2].difficulty)
    assert_equal("DESCRIPTIVE_ONLY", result.patterns[1].timeBasisStatus)
    assert_equal("UNSPECIFIED", result.patterns[2].timeBasisStatus)
    assert_equal("UNSPECIFIED", result.patterns[3].difficultyStatus)
    assert_equal("SEASON_BOUNDS_NOT_APPLIED", result.patterns[1].candidateStatus)
    assert_equal("UNRESOLVED_TIME_BASIS", result.seasonBounds.status)
    assert_equal(1793491200, result.seasonBounds.startAt)
    assert_equal(1800000000, result.seasonBounds.endAt)
    assert_nil(result.patterns[1].groupId)
    assert_nil(result.patterns[1].instanceId)
    assert_nil(result.patterns[1].assignmentId)
    assert_nil(result.patterns[1].seriesId)
  end)

  it("handles both supported schema versions and missing legacy optional fields without inventing defaults", function()
    store = fixture(1)
    local record = store.seasons["old-season"].revisions["1"]
    record.startAt, record.endAt = nil, nil
    record.raidSchedule = { { weekday = 5, startTime = "20:00" } }
    local result = assert_not_nil(project())
    assert_equal(1, result.provenance.schema)
    assert_equal("MISSING", result.seasonBounds.startStatus)
    assert_equal("UNSPECIFIED", result.seasonBounds.endStatus)
    assert_equal("2026-03-05", result.patterns[1].candidateDates[1])
    assert_equal("MISSING", result.patterns[1].durationStatus)
    assert_nil(result.patterns[1].durationMinutes)
    assert_equal("UNSPECIFIED", result.patterns[1].timeBasisStatus)
    assert_equal("UNSPECIFIED", result.patterns[1].difficultyStatus)
  end)

  it("maps all seven historical weekdays including leap day", function()
    local schedule = {}
    for day = 1, 7 do schedule[day] = { weekday = day, startTime = "20:00" } end
    store.seasons["old-season"].revisions["1"].raidSchedule = schedule
    local result = assert_not_nil(project("2024-02-25", "2024-03-02"))
    for day = 1, 7 do
      assert_equal(1, #result.patterns[day].candidateDates)
      assert_equal(_G.Dibs.RaidCalendar.AddDays("2024-02-25", day - 1), result.patterns[day].candidateDates[1])
    end
    assert_equal("2024-02-29", result.patterns[5].candidateDates[1])
  end)

  it("applies optional inclusive civil bounds only to unconfirmed candidates", function()
    local entry = store.seasons["old-season"].revisions["1"].raidSchedule[1]
    entry.startDate, entry.endDate = "2026-03-08", "2026-03-08"
    local pattern = assert_not_nil(project()).patterns[1]
    assert_equal(1, #pattern.candidateDates)
    assert_equal("2026-03-08", pattern.candidateDates[1])
    assert_equal("SEASON_BOUNDS_NOT_APPLIED", pattern.candidateStatus)
    entry.startDate, entry.endDate = "2026-03-09", nil
    assert_equal(0, #assert_not_nil(project()).patterns[1].candidateDates)
    entry.startDate, entry.endDate = nil, "2026-03-01"
    assert_equal("2026-03-01", assert_not_nil(project()).patterns[1].candidateDates[1])
    entry.startDate, entry.endDate = "2026-03-09", "2026-03-08"
    reject("LEGACY_ENTRY_CORRUPT", 1)
    entry.startDate, entry.endDate = "2026-02-29", nil
    reject("LEGACY_ENTRY_CORRUPT", 1)
  end)

  it("distinguishes an empty schedule from a missing schedule or snapshot", function()
    local empty = assert_not_nil(legacy.Project(store, "old-season", 2, "2026-03-01", "2026-03-14"))
    assert_equal("EMPTY", empty.scheduleStatus)
    assert_equal(0, #empty.patterns)
    store.seasons["old-season"].revisions["1"].raidSchedule = nil
    reject("LEGACY_SCHEDULE_MISSING")
    local result, reason = legacy.Project(store, "old-season", 3, "2026-03-01", "2026-03-14")
    assert_nil(result)
    assert_equal("SEASON_REVISION_NOT_COMMITTED", reason)
    store.seasons["old-season"].revisions["1"] = nil
    _, reason = legacy.Project(store, "old-season", 1, "2026-03-01", "2026-03-14")
    assert_equal("SEASON_REVISION_NOT_FOUND", reason)
  end)

  it("does not mutate the source or share mutable output with it or later calls", function()
    local record = store.seasons["old-season"].revisions["1"]
    local first = assert_not_nil(project())
    first.patterns[1].candidateDates[1] = "changed"
    first.patterns[1].startTime = "changed"
    first.provenance.seasonId = "changed"
    assert_equal("20:00", record.raidSchedule[1].startTime)
    assert_equal(1793491200, record.startAt)
    assert_equal(2, store.seasons["old-season"].currentRevision)
    local again = assert_not_nil(project())
    assert_equal("2026-03-01", again.patterns[1].candidateDates[1])
    assert_equal("20:00", again.patterns[1].startTime)
    assert_equal("old-season", again.provenance.seasonId)
  end)

  it("rejects malformed, sparse, over-limit, duplicate and unsupported schedules", function()
    local record = store.seasons["old-season"].revisions["1"]
    record.raidSchedule = "bad"
    reject("LEGACY_SCHEDULE_CORRUPT")
    record.raidSchedule = { [2] = { weekday = 1, startTime = "20:00" } }
    reject("LEGACY_SCHEDULE_CORRUPT", 1)
    record.raidSchedule = { [8] = { weekday = 1, startTime = "20:00" } }
    reject("LEGACY_SCHEDULE_CORRUPT")
    record.raidSchedule = { { weekday = 1, startTime = "20:00" }, { weekday = 1, startTime = "20:00" } }
    reject("LEGACY_SCHEDULE_DUPLICATE", 2)
    record.raidSchedule = { { weekday = 1, startTime = "20:00", futureField = true } }
    reject("LEGACY_ENTRY_UNSUPPORTED", 1)
  end)

  it("rejects every invalid entry without returning a partial projection", function()
    local invalid = {
      false, { weekday = 0, startTime = "20:00" }, { weekday = 1, startTime = "24:00" },
      { weekday = 1, startTime = "20:60" }, { weekday = 1, startTime = "2:00" },
      { weekday = 1, startTime = "20:00", durationMinutes = 29 },
      { weekday = 1, startTime = "20:00", durationMinutes = 601 },
      { weekday = 1, startTime = "20:00", timeZone = false },
      { weekday = 1, startTime = "20:00", timeZone = string.rep("x", 65) },
      { weekday = 1, startTime = "20:00", difficulty = "UNKNOWN" },
      { weekday = 1, startTime = "20:00", difficulty = 0 / 0 },
    }
    for _, value in ipairs(invalid) do
      store.seasons["old-season"].revisions["1"].raidSchedule[2] = value
      reject("LEGACY_ENTRY_CORRUPT", 2)
    end
  end)

  it("rejects missing, future, corrupt and inconsistent source structures", function()
    local result, reason = legacy.Project(nil, "old-season", 1, "2026-03-01", "2026-03-14")
    assert_nil(result)
    assert_equal("ROSTER_MISSING", reason)
    store.schema = 3
    reject("ROSTER_SCHEMA_UNSUPPORTED")
    store = fixture()
    store.seasons = false
    reject("ROSTER_CORRUPT")
    store = fixture()
    store.seasons["old-season"].seasonId = "other"
    reject("SEASON_CORRUPT")
    store = fixture()
    store.seasons["old-season"].revisions["1"].revision = 2
    reject("SEASON_REVISION_CORRUPT")
    store = fixture()
    store.seasons["old-season"].revisions["1"].startAt = -1
    reject("SEASON_DATES_CORRUPT")
    store = fixture()
    store.seasons["old-season"].revisions["1"].endAt = 1
    reject("SEASON_DATES_CORRUPT")
    store = fixture()
    store.seasons["old-season"].currentRevision = nil
    reject("SEASON_CORRUPT")
    store = fixture()
    store.seasons["old-season"].revisions["3"] = { raidSchedule = {} }
    local _, stagedReason = legacy.Project(store, "old-season", 3, "2026-03-01", "2026-03-14")
    assert_equal("SEASON_REVISION_NOT_COMMITTED", stagedReason)
  end)

  it("enforces explicit bounded civil ranges and dependencies", function()
    local _, reason = project("2026-03-01", "2026-04-12")
    assert_equal("range-too-large", reason)
    _, reason = legacy.Project(store, "old-season", 1, "2026-03-01", nil)
    assert_equal("invalid-date", reason)
    _, reason = project("2026-03-14", "2026-03-01")
    assert_equal("invalid-range", reason)
    local longest = assert_not_nil(project("2026-03-01", "2026-04-11"))
    assert_equal(6, #longest.patterns[1].candidateDates)
    _, reason = legacy.Project(store, "old-season", nil, "2026-03-01", "2026-03-14")
    assert_equal("INVALID_INPUT", reason)
    _G.Dibs.RaidCalendar = nil
    _, reason = project()
    assert_equal("CALENDAR_UNAVAILABLE", reason)
  end)
end)
