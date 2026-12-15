--[[
Read-only inspection of a caller-supplied seasonalRoster store. This module is
independent of the operational calendar.

Project(store, seasonId, revision, firstDate, lastDate) returns legacy weekly
patterns and candidate dates, never confirmed sessions. revision is explicit:
the caller chooses the historical snapshot, not an inferred identity or alias.
The store's guild context is supplied and isolated by the caller.

Season boundaries are timestamps created in the author's local time basis;
the saved timezone is only a descriptive label. Candidate dates are therefore
not clipped to the season and MUST NOT be presented as confirmed occurrences.
Errors return nil, code, optional schedule index; no partial result is returned.
]]

local Dibs = _G.Dibs
Dibs.SeasonCalendarLegacy = Dibs.SeasonCalendarLegacy or {}
local Legacy = Dibs.SeasonCalendarLegacy

local DIFFICULTIES = { NORMAL = true, HEROIC = true, MYTHIC = true }
local ENTRY_FIELDS = { weekday = true, startTime = true, durationMinutes = true,
  timeZone = true, difficulty = true, startDate = true, endDate = true }

local function integer(value, minimum, maximum)
  return type(value) == "number" and value >= minimum and value <= maximum
    and value == math.floor(value)
end

local function validTimestamp(value)
  return value == nil or integer(value, 0, 4102444800)
end

function Legacy.Project(store, seasonId, revision, firstDate, lastDate)
  local civil = Dibs.RaidCalendar
  if type(civil) ~= "table" or type(civil.GetWeeklyDates) ~= "function"
    or type(civil.ValidateDate) ~= "function" then
    return nil, "CALENDAR_UNAVAILABLE"
  end
  local _, rangeReason = civil.GetWeeklyDates(firstDate, lastDate, 1)
  if rangeReason then return nil, rangeReason end
  if type(seasonId) ~= "string" or seasonId == "" or #seasonId > 96
    or not integer(revision, 1, 2147483647) then return nil, "INVALID_INPUT" end
  if type(store) ~= "table" then return nil, "ROSTER_MISSING" end
  if store.schema ~= 1 and store.schema ~= 2 then return nil, "ROSTER_SCHEMA_UNSUPPORTED" end
  if type(store.seasons) ~= "table" then return nil, "ROSTER_CORRUPT" end
  local season = store.seasons[seasonId]
  if season == nil then return nil, "SEASON_NOT_FOUND" end
  if type(season) ~= "table" or (season.seasonId ~= nil and season.seasonId ~= seasonId)
    or type(season.revisions) ~= "table" then return nil, "SEASON_CORRUPT" end
  local currentRevision = tonumber(season.currentRevision)
  if not integer(currentRevision, 1, 2147483647) then return nil, "SEASON_CORRUPT" end
  if revision > currentRevision then return nil, "SEASON_REVISION_NOT_COMMITTED" end
  local record = season.revisions[tostring(revision)]
  if record == nil then return nil, "SEASON_REVISION_NOT_FOUND" end
  if type(record) ~= "table" or (record.seasonId ~= nil and record.seasonId ~= seasonId)
    or (record.revision ~= nil and record.revision ~= revision) then
    return nil, "SEASON_REVISION_CORRUPT"
  end
  if not validTimestamp(record.startAt) or not validTimestamp(record.endAt)
    or (record.startAt ~= nil and record.endAt ~= nil and record.endAt < record.startAt) then
    return nil, "SEASON_DATES_CORRUPT"
  end
  local schedule = record.raidSchedule
  if schedule == nil then return nil, "LEGACY_SCHEDULE_MISSING" end
  if type(schedule) ~= "table" then return nil, "LEGACY_SCHEDULE_CORRUPT" end
  local count = 0
  for key in pairs(schedule) do
    if not integer(key, 1, 7) then return nil, "LEGACY_SCHEDULE_CORRUPT" end
    count = count + 1
    if count > 7 then return nil, "LEGACY_SCHEDULE_CORRUPT" end
  end
  for index = 1, count do
    if schedule[index] == nil then return nil, "LEGACY_SCHEDULE_CORRUPT", index end
  end

  local result = {
    kind = "LEGACY_WEEKLY_PATTERN",
    provenance = { source = "seasonalRoster.revisions.raidSchedule",
      schema = store.schema, seasonId = seasonId, revision = revision,
      guildScope = "CALLER_SUPPLIED_STORE" },
    range = { firstDate = firstDate, lastDate = lastDate },
    seasonBounds = { status = "UNRESOLVED_TIME_BASIS", startAt = record.startAt,
      startStatus = record.startAt == nil and "MISSING" or "PRESENT",
      endAt = record.endAt, endStatus = record.endAt == nil and "UNSPECIFIED" or "PRESENT" },
    scheduleStatus = count == 0 and "EMPTY" or "PRESENT",
    patterns = {},
  }
  local seen = {}
  for index = 1, count do
    local entry = schedule[index]
    if type(entry) ~= "table" then return nil, "LEGACY_ENTRY_CORRUPT", index end
    for key in pairs(entry) do
      if not ENTRY_FIELDS[key] then return nil, "LEGACY_ENTRY_UNSUPPORTED", index end
    end
    local hour, minute
    if type(entry.startTime) == "string" then
      hour, minute = entry.startTime:match("^(%d%d):(%d%d)$")
    end
    if not integer(entry.weekday, 1, 7) or not hour
      or tonumber(hour) > 23 or tonumber(minute) > 59
      or (entry.durationMinutes ~= nil and not integer(entry.durationMinutes, 30, 600))
      or (entry.timeZone ~= nil and (type(entry.timeZone) ~= "string" or #entry.timeZone > 64))
      or (entry.difficulty ~= nil and (type(entry.difficulty) ~= "string"
        or (entry.difficulty ~= "" and not DIFFICULTIES[entry.difficulty])))
      or (entry.startDate ~= nil and civil.ValidateDate(entry.startDate) ~= true)
      or (entry.endDate ~= nil and civil.ValidateDate(entry.endDate) ~= true)
      or (entry.startDate ~= nil and entry.endDate ~= nil and entry.endDate < entry.startDate) then
      return nil, "LEGACY_ENTRY_CORRUPT", index
    end
    local key = tostring(entry.weekday) .. "@" .. entry.startTime
    if seen[key] then return nil, "LEGACY_SCHEDULE_DUPLICATE", index end
    seen[key] = true
    -- Historic UI numbering is Sunday=1; RaidCalendar uses ISO Monday=1.
    local isoWeekday = (entry.weekday + 5) % 7 + 1
    local dates, reason = civil.GetWeeklyDates(firstDate, lastDate, isoWeekday)
    if not dates then return nil, reason end
    local boundedDates = {}
    for _, date in ipairs(dates) do
      if (entry.startDate == nil or date >= entry.startDate)
        and (entry.endDate == nil or date <= entry.endDate) then
        boundedDates[#boundedDates + 1] = date
      end
    end
    result.patterns[index] = {
      sourceIndex = index, weekday = entry.weekday, weekdayBasis = "SUNDAY_1",
      startTime = entry.startTime, durationMinutes = entry.durationMinutes,
      durationStatus = entry.durationMinutes == nil and "MISSING" or "PRESENT",
      timeZone = entry.timeZone,
      timeBasisStatus = (entry.timeZone == nil or entry.timeZone == "") and "UNSPECIFIED" or "DESCRIPTIVE_ONLY",
      difficulty = entry.difficulty,
      difficultyStatus = (entry.difficulty == nil or entry.difficulty == "") and "UNSPECIFIED" or "PRESENT",
      startDate = entry.startDate, endDate = entry.endDate,
      candidateDates = boundedDates, candidateStatus = "SEASON_BOUNDS_NOT_APPLIED",
    }
  end
  return result
end
