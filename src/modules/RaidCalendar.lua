--[[
Pure proleptic Gregorian civil calendar, years 0001..9999; no clock or time zone.
Only module registration writes to Dibs. Calls never mutate inputs or shared state.
Weekdays are ISO: Monday = 1, Sunday = 7. Ranges include both endpoints.
Failures return nil, errorCode, except ValidateDate which returns false, errorCode.
The module is intentionally not loaded by the TOC pending contract integration.
]]

local Dibs = _G.Dibs
Dibs.RaidCalendar = Dibs.RaidCalendar or {}
local Calendar = Dibs.RaidCalendar

local MONTH_DAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local MAX_ORDINAL = 3652059
local MAX_MONTH_INDEX = 119987
local MAX_PROJECTION_DAYS = 42

local function isInteger(value, minimum, maximum)
  return type(value) == "number" and value >= minimum and value <= maximum
    and value == math.floor(value)
end

local function isLeapYear(year)
  return year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
end

local function daysInMonth(year, month)
  if month == 2 and isLeapYear(year) then return 29 end
  return MONTH_DAYS[month]
end

local function validateMonth(year, month)
  if not isInteger(year, 1, 9999) then return nil, "invalid-year" end
  if not isInteger(month, 1, 12) then return nil, "invalid-month" end
  return true
end

local function parseDate(date)
  if type(date) ~= "string" then return nil, "invalid-date" end
  local year, month, day = date:match("^([0-9][0-9][0-9][0-9])%-([0-9][0-9])%-([0-9][0-9])$")
  year, month, day = tonumber(year), tonumber(month), tonumber(day)
  if not year or not validateMonth(year, month)
    or not isInteger(day, 1, daysInMonth(year, month)) then
    return nil, "invalid-date"
  end
  return year, month, day
end

local function daysBeforeYear(year)
  local previous = year - 1
  return 365 * previous + math.floor(previous / 4) - math.floor(previous / 100)
    + math.floor(previous / 400)
end

local function toOrdinal(year, month, day)
  local ordinal = daysBeforeYear(year) + day
  for index = 1, month - 1 do
    ordinal = ordinal + daysInMonth(year, index)
  end
  return ordinal
end

local function dateOrdinal(date)
  local year, month, day = parseDate(date)
  if not year then return nil, month end
  return toOrdinal(year, month, day)
end

local function fromOrdinal(ordinal)
  local low, high = 1, 9999
  while low < high do
    local middle = math.floor((low + high + 1) / 2)
    if daysBeforeYear(middle) < ordinal then
      low = middle
    else
      high = middle - 1
    end
  end
  local day = ordinal - daysBeforeYear(low)
  local month = 1
  while day > daysInMonth(low, month) do
    day = day - daysInMonth(low, month)
    month = month + 1
  end
  return string.format("%04d-%02d-%02d", low, month, day), low, month, day
end

local function weekday(ordinal)
  -- 0001-01-01 is Monday in the proleptic Gregorian calendar.
  return (ordinal - 1) % 7 + 1
end

function Calendar.ValidateDate(date)
  local year, reason = parseDate(date)
  if not year then return false, reason end
  return true
end

function Calendar.IsLeapYear(year)
  if not isInteger(year, 1, 9999) then return nil, "invalid-year" end
  return isLeapYear(year)
end

function Calendar.GetDaysInMonth(year, month)
  local valid, reason = validateMonth(year, month)
  if not valid then return nil, reason end
  return daysInMonth(year, month)
end

-- Returns an ISO date; offsets are integral civil days, never elapsed seconds.
function Calendar.AddDays(date, offset)
  local ordinal, reason = dateOrdinal(date)
  if not ordinal then return nil, reason end
  if not isInteger(offset, -MAX_ORDINAL, MAX_ORDINAL) then return nil, "invalid-offset" end
  ordinal = ordinal + offset
  if ordinal < 1 or ordinal > MAX_ORDINAL then return nil, "date-out-of-range" end
  local result = fromOrdinal(ordinal)
  return result
end

-- Returns a fresh { year, month }; accepts any integral month offset in domain.
function Calendar.NavigateMonth(year, month, offset)
  local valid, reason = validateMonth(year, month)
  if not valid then return nil, reason end
  if not isInteger(offset, -MAX_MONTH_INDEX, MAX_MONTH_INDEX) then return nil, "invalid-offset" end
  local index = (year - 1) * 12 + month - 1 + offset
  if index < 0 or index > MAX_MONTH_INDEX then return nil, "date-out-of-range" end
  return { year = math.floor(index / 12) + 1, month = index % 12 + 1 }
end

function Calendar.GetWeekday(date)
  local ordinal, reason = dateOrdinal(date)
  if not ordinal then return nil, reason end
  return weekday(ordinal)
end

-- Returns 42 consecutive cells { date, year, month, day, weekday, inMonth }.
-- weekStartsOn defaults to Monday; the first cell starts the containing week.
-- A grid requiring a date outside 0001..9999 fails rather than being truncated.
function Calendar.GetMonthGrid(year, month, weekStartsOn)
  local valid, reason = validateMonth(year, month)
  if not valid then return nil, reason end
  if weekStartsOn == nil then weekStartsOn = 1 end
  if not isInteger(weekStartsOn, 1, 7) then return nil, "invalid-weekday" end
  local first = toOrdinal(year, month, 1)
  local start = first - (weekday(first) - weekStartsOn) % 7
  if start < 1 or start + 41 > MAX_ORDINAL then return nil, "date-out-of-range" end
  local cells = {}
  for index = 1, 42 do
    local ordinal = start + index - 1
    local date, cellYear, cellMonth, day = fromOrdinal(ordinal)
    cells[index] = {
      date = date, year = cellYear, month = cellMonth, day = day,
      weekday = weekday(ordinal), inMonth = cellYear == year and cellMonth == month,
    }
  end
  return cells
end

-- Returns ascending ISO dates on one required weekday, within explicit bounds.
-- No season object or implicit/unbounded end is accepted; no matches returns {}.
function Calendar.GetWeeklyDates(startDate, endDate, dayOfWeek)
  local first, reason = dateOrdinal(startDate)
  if not first then return nil, reason end
  local last, endReason = dateOrdinal(endDate)
  if not last then return nil, endReason end
  if not isInteger(dayOfWeek, 1, 7) then return nil, "invalid-weekday" end
  if last < first then return nil, "invalid-range" end
  if last - first + 1 > MAX_PROJECTION_DAYS then return nil, "range-too-large" end
  first = first + (dayOfWeek - weekday(first)) % 7
  local dates = {}
  for ordinal = first, last, 7 do
    local date = fromOrdinal(ordinal)
    dates[#dates + 1] = date
  end
  return dates
end
