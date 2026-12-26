describe("Pure raid civil calendar", function()
  local previousDibs, calendar

  before_each(function()
    previousDibs = _G.Dibs
    _G.Dibs = {}
    assert(loadfile("src/modules/RaidCalendar.lua"))()
    calendar = _G.Dibs.RaidCalendar
  end)

  after_each(function()
    _G.Dibs = previousDibs
  end)

  local function rejects(reason, method, ...)
    local result, actualReason = method(...)
    assert_nil(result)
    assert_equal(reason, actualReason)
  end

  it("validates strict ISO dates and Gregorian leap centuries", function()
    for _, date in ipairs({ "0001-01-01", "9999-12-31", "2000-02-29", "2024-02-29" }) do
      assert_true(calendar.ValidateDate(date))
    end
    assert_true(calendar.IsLeapYear(2000))
    assert_true(calendar.IsLeapYear(2024))
    assert_false(calendar.IsLeapYear(1900))
    assert_false(calendar.IsLeapYear(2100))
    assert_equal(29, calendar.GetDaysInMonth(2000, 2))
    assert_equal(28, calendar.GetDaysInMonth(1900, 2))
    assert_equal(30, calendar.GetDaysInMonth(2026, 4))
    assert_equal(31, calendar.GetDaysInMonth(2026, 12))
  end)

  it("rejects malformed, impossible and non-string civil dates", function()
    local invalid = {
      "", "2024-2-29", "2024-02-9", "02024-02-29", "2024-02-29\n",
      " 2024-02-29", "2024-02-29T00:00:00Z", "0000-01-01", "10000-01-01",
      "1900-02-29", "2100-02-29", "2023-02-29", "2024-04-31",
      "2024-00-01", "2024-13-01", "2024-01-00", "2024-01-32",
      false, true, 20240229, {},
    }
    for _, value in ipairs(invalid) do
      local valid, reason = calendar.ValidateDate(value)
      assert_false(valid, tostring(value))
      assert_equal("invalid-date", reason)
    end
    local valid, reason = calendar.ValidateDate()
    assert_false(valid)
    assert_equal("invalid-date", reason)
  end)

  it("adds civil days across leap, month and year boundaries in both directions", function()
    assert_equal("2024-02-29", calendar.AddDays("2024-02-28", 1))
    assert_equal("2024-03-01", calendar.AddDays("2024-02-29", 1))
    assert_equal("2024-02-29", calendar.AddDays("2024-03-01", -1))
    assert_equal("1900-03-01", calendar.AddDays("1900-02-28", 1))
    assert_equal("2027-01-01", calendar.AddDays("2026-12-31", 1))
    assert_equal("2026-12-31", calendar.AddDays("2027-01-01", -1))
    assert_equal("2026-03-08", calendar.AddDays("2026-03-07", 1))
    assert_equal("2026-11-02", calendar.AddDays("2026-11-01", 1))
    assert_equal("2000-02-29", calendar.AddDays("2000-02-29", 0))
    assert_equal("9999-12-31", calendar.AddDays("0001-01-01", 3652058))
    assert_equal("0001-01-01", calendar.AddDays("9999-12-31", -3652058))
    rejects("date-out-of-range", calendar.AddDays, "0001-01-01", -1)
    rejects("date-out-of-range", calendar.AddDays, "9999-12-31", 1)
  end)

  it("navigates months without assuming a day or mutating previous results", function()
    local nextMonth = calendar.NavigateMonth(2026, 12, 1)
    assert_equal(2027, nextMonth.year)
    assert_equal(1, nextMonth.month)
    local previousMonth = calendar.NavigateMonth(2027, 1, -1)
    assert_equal(2026, previousMonth.year)
    assert_equal(12, previousMonth.month)
    local jump = calendar.NavigateMonth(2026, 2, -25)
    assert_equal(2024, jump.year)
    assert_equal(1, jump.month)
    local same = calendar.NavigateMonth(2026, 2, 0)
    same.month = 9
    assert_equal(2, calendar.NavigateMonth(2026, 2, 0).month)
    rejects("date-out-of-range", calendar.NavigateMonth, 1, 1, -1)
    rejects("date-out-of-range", calendar.NavigateMonth, 9999, 12, 1)
  end)

  it("uses ISO weekdays including Sunday and dates before the Unix epoch", function()
    assert_equal(1, calendar.GetWeekday("0001-01-01"))
    assert_equal(4, calendar.GetWeekday("1970-01-01"))
    assert_equal(2, calendar.GetWeekday("2000-02-29"))
    assert_equal(7, calendar.GetWeekday("2026-03-01"))
    assert_equal(1, calendar.GetWeekday("2026-03-02"))
    assert_equal(5, calendar.GetWeekday("9999-12-31"))
  end)

  it("projects six full weeks including leap day and adjacent months", function()
    local cells = calendar.GetMonthGrid(2024, 2)
    assert_equal(42, #cells)
    assert_equal("2024-01-29", cells[1].date)
    assert_equal("2024-03-10", cells[42].date)
    local inMonth = 0
    for index, cell in ipairs(cells) do
      assert_equal(calendar.AddDays(cells[1].date, index - 1), cell.date)
      assert_equal((index - 1) % 7 + 1, cell.weekday)
      assert_equal(string.format("%04d-%02d-%02d", cell.year, cell.month, cell.day), cell.date)
      if cell.inMonth then inMonth = inMonth + 1 end
    end
    assert_equal(29, inMonth)
    assert_false(cells[1].inMonth)
    assert_true(cells[32].inMonth)
    assert_equal("2024-02-29", cells[32].date)
    assert_false(cells[33].inMonth)
  end)

  it("supports configurable week starts and grids spanning years", function()
    local monday = calendar.GetMonthGrid(2026, 3, 1)
    local sunday = calendar.GetMonthGrid(2026, 3, 7)
    assert_equal("2026-02-23", monday[1].date)
    assert_equal("2026-03-01", sunday[1].date)
    assert_equal(7, sunday[1].weekday)
    assert_equal(6, sunday[42].weekday)
    assert_equal("2025-12-29", calendar.GetMonthGrid(2026, 1)[1].date)
    assert_equal("2027-01-10", calendar.GetMonthGrid(2026, 12)[42].date)
    assert_equal("0001-01-01", calendar.GetMonthGrid(1, 1, 1)[1].date)
    rejects("date-out-of-range", calendar.GetMonthGrid, 1, 1, 7)
    rejects("date-out-of-range", calendar.GetMonthGrid, 9999, 12, 1)
  end)

  it("returns isolated projections, even after a caller edits cells", function()
    local first = calendar.GetMonthGrid(2024, 2)
    first[1].date = "modified"
    first[2] = nil
    local second = calendar.GetMonthGrid(2024, 2)
    assert_equal(42, #second)
    assert_equal("2024-01-29", second[1].date)
    assert_equal("2024-01-30", second[2].date)
  end)

  it("generates weekly dates within inclusive explicit bounds", function()
    local dates = calendar.GetWeeklyDates("2024-02-22", "2024-03-07", 4)
    assert_equal(3, #dates)
    assert_equal("2024-02-22", dates[1])
    assert_equal("2024-02-29", dates[2])
    assert_equal("2024-03-07", dates[3])
    local clipped = calendar.GetWeeklyDates("2024-02-23", "2024-03-06", 4)
    assert_equal(1, #clipped)
    assert_equal("2024-02-29", clipped[1])
    local yearBoundary = calendar.GetWeeklyDates("2026-12-28", "2027-01-11", 1)
    assert_equal(3, #yearBoundary)
    assert_equal("2026-12-28", yearBoundary[1])
    assert_equal("2027-01-04", yearBoundary[2])
    assert_equal("2027-01-11", yearBoundary[3])
  end)

  it("handles single-day, empty-match and supported-domain boundary ranges", function()
    assert_equal("2024-02-29", calendar.GetWeeklyDates("2024-02-29", "2024-02-29", 4)[1])
    assert_equal(0, #calendar.GetWeeklyDates("2024-02-29", "2024-02-29", 1))
    assert_equal("0001-01-01", calendar.GetWeeklyDates("0001-01-01", "0001-01-01", 1)[1])
    assert_equal("9999-12-31", calendar.GetWeeklyDates("9999-12-31", "9999-12-31", 5)[1])
    assert_equal(0, #calendar.GetWeeklyDates("9999-12-31", "9999-12-31", 7))
  end)

  it("rejects missing ends, reversed ranges and invalid dates rather than expanding forever", function()
    rejects("invalid-date", calendar.GetWeeklyDates, "2024-01-01", nil, 1)
    rejects("invalid-date", calendar.GetWeeklyDates, "2024-01-01", "", 1)
    rejects("invalid-date", calendar.GetWeeklyDates, nil, "2024-01-01", 1)
    rejects("invalid-date", calendar.GetWeeklyDates, "2024-01-01", {}, 1)
    rejects("invalid-date", calendar.GetWeeklyDates, "2023-02-29", "2024-01-01", 1)
    rejects("invalid-range", calendar.GetWeeklyDates, "2024-02-01", "2024-01-01", 1)
    rejects("range-too-large", calendar.GetWeeklyDates, "0001-01-01", "9999-12-31", 1)
    rejects("range-too-large", calendar.GetWeeklyDates, "2024-01-01", "2024-02-12", 1)
    assert_equal(6, #calendar.GetWeeklyDates("2024-01-01", "2024-02-11", 1))
    rejects("invalid-date", calendar.GetWeekday, "2023-02-29")
    rejects("invalid-date", calendar.AddDays, "bad", 1)
  end)

  it("rejects fractional, nonfinite, nonnumeric and out-of-domain numeric arguments", function()
    for _, year in ipairs({ 0, 10000, 2024.5, "2024", false, {}, math.huge, -math.huge, 0 / 0 }) do
      rejects("invalid-year", calendar.IsLeapYear, year)
      rejects("invalid-year", calendar.GetDaysInMonth, year, 1)
      rejects("invalid-year", calendar.NavigateMonth, year, 1, 0)
      rejects("invalid-year", calendar.GetMonthGrid, year, 1)
    end
    rejects("invalid-year", calendar.IsLeapYear)
    for _, month in ipairs({ 0, 13, 1.5, "2", false, {}, math.huge, 0 / 0 }) do
      rejects("invalid-month", calendar.GetDaysInMonth, 2024, month)
      rejects("invalid-month", calendar.NavigateMonth, 2024, month, 0)
      rejects("invalid-month", calendar.GetMonthGrid, 2024, month)
    end
    rejects("invalid-month", calendar.GetDaysInMonth, 2024)
    for _, offset in ipairs({ 0.5, "1", false, {}, math.huge, -math.huge, 0 / 0, 1e20 }) do
      rejects("invalid-offset", calendar.AddDays, "2024-01-01", offset)
      rejects("invalid-offset", calendar.NavigateMonth, 2024, 1, offset)
    end
    rejects("invalid-offset", calendar.AddDays, "2024-01-01")
    rejects("invalid-offset", calendar.NavigateMonth, 2024, 1)
    for _, day in ipairs({ 0, 8, 1.5, "1", false, {}, math.huge, 0 / 0 }) do
      rejects("invalid-weekday", calendar.GetMonthGrid, 2024, 1, day)
      rejects("invalid-weekday", calendar.GetWeeklyDates, "2024-01-01", "2024-02-01", day)
    end
    rejects("invalid-weekday", calendar.GetWeeklyDates, "2024-01-01", "2024-02-01")
  end)
end)
