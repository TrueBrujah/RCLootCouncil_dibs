local H = require("helpers.season_activation")

describe("season calendar projection budgets", function()
  for _, size in ipairs({ 20, 1000 }) do
    it("bounds the visible projection for " .. size .. " synthetic punctual events", function()
      local dibs, seasonId = H.make(false, true)
      assert(loadfile("src/modules/RaidCalendar.lua"))()
      assert(loadfile("src/modules/SeasonCalendar.lua"))()
      local db, guildKey = dibs.GetDB(), dibs.GetGuildKey()
      local group = { guildKey = guildKey, seasonId = seasonId, id = "g1", revision = 1, data = { name = "Group" } }
      local instance = { guildKey = guildKey, seasonId = seasonId, id = "i1", revision = 1, data = { name = "Raid" } }
      local season = { groups = { g1 = group }, instances = { i1 = instance }, events = {} }
      for index = 1, size do
        local id = "event-" .. index
        season.events[id] = { guildKey = guildKey, seasonId = seasonId, id = id, revision = 1,
          data = { groupId = "g1", instanceId = "i1", date = "2026-03-08",
            time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" } }
      end
      db.seasonCalendar = { schema = 1, guildKey = guildKey, seasons = { [seasonId] = season },
        operations = {}, audit = {}, operationCount = 0 }
      local validate, dateCalls = dibs.RaidCalendar.ValidateDate, 0
      dibs.RaidCalendar.ValidateDate = function(...)
        dateCalls = dateCalls + 1
        return validate(...)
      end
      local measureHeap = type(os.getenv) == "function" and os.getenv("DIBS_CALENDAR_MEASURE_HEAP") == "1"
      if measureHeap then collectgarbage("collect") end
      local heapBefore = measureHeap and collectgarbage("count") or nil
      local started = os.clock()
      local rows, reason = dibs.SeasonCalendar.ProjectMonth(seasonId, 2026, 3)
      local seconds = os.clock() - started
      if measureHeap then
        local heapAfter = collectgarbage("count")
        collectgarbage("collect")
        io.write(string.format("METRIC calendar_heap events=%d transient_kib=%.2f retained_kib=%.2f\n",
          size, heapAfter - heapBefore, collectgarbage("count") - heapBefore))
      end
      dibs.RaidCalendar.ValidateDate = validate
      assert_not_nil(rows, reason)
      assert_equal(size, #rows)
      assert_true(dateCalls <= size + 42, "date validation work must remain linear in stored events")
      rows[1].date = "modified"
      assert_equal("2026-03-08", season.events["event-1"].data.date)
      io.write(string.format("METRIC calendar_projection events=%d seconds=%.6f date_validations=%d\n",
        size, seconds, dateCalls))
    end)
  end

  it("keeps the bounded month page independent of the projected row count", function()
    local dibs, seasonId = H.make(false, true)
    assert(loadfile("src/modules/RaidCalendar.lua"))()
    assert(loadfile("src/modules/SeasonCalendar.lua"))()
    local db, guildKey = dibs.GetDB(), dibs.GetGuildKey()
    local function record(id, data)
      return { guildKey = guildKey, seasonId = seasonId, id = id, revision = 1, data = data }
    end
    local seriesCount = tonumber(type(os.getenv) == "function" and os.getenv("DIBS_CALENDAR_PAGE_SERIES") or nil) or 1400
    local season = { groups = { g1 = record("g1", { name = "Group" }) },
      instances = { i1 = record("i1", { name = "Raid" }) }, series = {}, occurrences = {}, events = {} }
    for index = 1, seriesCount do
      local id = string.format("series-%05d", index)
      season.series[id] = record(id, { groupId = "g1", instanceId = "i1", startDate = "2026-02-23",
        weekday = (index - 1) % 7 + 1, time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" })
    end
    season.occurrences["series-00001#2026-03-02"] = record("series-00001#2026-03-02", { seriesId = "series-00001",
      seriesRevision = 1, originalDate = "2026-03-02", cancelled = false, date = "2026-03-01", time = "21:00",
      timeBasis = "server", duration = 120, difficulty = "NORMAL" })
    season.occurrences["series-00007#2026-03-01"] = record("series-00007#2026-03-01", { seriesId = "series-00007",
      seriesRevision = 1, originalDate = "2026-03-01", cancelled = true })
    db.seasonCalendar = { schema = 1, guildKey = guildKey, seasons = { [seasonId] = season },
      operations = {}, audit = {}, operationCount = 0 }
    local function reachableTables(value, seen)
      if type(value) ~= "table" or seen[value] then return 0 end
      seen[value] = true
      local count = 1
      for key, child in pairs(value) do count = count + reachableTables(key, seen) + reachableTables(child, seen) end
      return count
    end
    local measureHeap = type(os.getenv) == "function" and os.getenv("DIBS_CALENDAR_MEASURE_HEAP") == "1"
    local function measure(run)
      if measureHeap then collectgarbage("collect") end
      local before = measureHeap and collectgarbage("count") or 0
      local started = os.clock()
      local result, reason = run()
      local seconds = os.clock() - started
      local transient = measureHeap and collectgarbage("count") - before or 0
      if measureHeap then collectgarbage("collect") end
      return result, reason, seconds, transient, measureHeap and collectgarbage("count") - before or 0
    end
    assert_not_nil(dibs.SeasonCalendar.ProjectMonthPage(seasonId, 2026, 3, 1, "2026-03-02", 1, 10))
    local page, pageReason, pageSeconds, pageTransient, pageRetained = measure(function()
      return dibs.SeasonCalendar.ProjectMonthPage(seasonId, 2026, 3, 1, "2026-03-01", math.huge, 10)
    end)
    assert_not_nil(page, pageReason)
    local full, fullReason, fullSeconds, fullTransient, fullRetained = measure(function()
      return dibs.SeasonCalendar.ProjectMonth(seasonId, 2026, 3, 1)
    end)
    assert_not_nil(full, fullReason)
    assert_equal(#full, page.total)
    assert_true(#full >= seriesCount * 5, "synthetic month must expand every series")
    local day, seen = {}, {}
    for _, row in ipairs(full) do
      if row.date == "2026-03-01" then day[#day + 1] = row end
      seen[row.date] = (seen[row.date] or 0) + 1
      if seen[row.date] <= 2 then
        local preview = page.previews[row.date][seen[row.date]]
        assert_not_nil(preview)
        for key, value in pairs(row) do assert_equal(value, preview[key], key) end
        for key in pairs(preview) do assert_not_nil(row[key], key) end
      end
    end
    assert_equal(#day, page.selectedTotal)
    assert_equal(math.ceil(#day / 10), page.page)
    local offset = (page.page - 1) * 10
    assert_equal(#day - offset, #page.rows)
    for index, row in ipairs(page.rows) do
      local expected = day[offset + index]
      for key, value in pairs(expected) do assert_equal(value, row[key], key) end
      for key in pairs(row) do assert_not_nil(expected[key], key) end
    end
    local countKeys = 0
    local previewRows = 0
    for date, count in pairs(page.counts) do
      countKeys = countKeys + 1
      assert_equal(count, seen[date])
      assert_equal(math.min(2, count), #page.previews[date])
      previewRows = previewRows + #page.previews[date]
    end
    for date in pairs(page.previews) do assert_not_nil(page.counts[date]) end
    assert_true(countKeys <= 42)
    assert_true(previewRows <= 84)
    if seriesCount >= 21 then assert_equal(84, previewRows) end
    assert_true(#page.rows <= 10)
    local tables = reachableTables(page, {})
    assert_true(tables <= 4 + 42 + 84 + 10, "bounded page must not retain projected rows")
    assert_true(reachableTables(full, {}) > tables)
    full, day = nil, nil
    io.write(string.format("METRIC calendar_month_page series=%d rows=%d page_tables=%d page_seconds=%.6f "
      .. "full_seconds=%.6f\n", seriesCount, page.total, tables, pageSeconds, fullSeconds))
    if measureHeap then
      io.write(string.format("METRIC calendar_month_page_heap series=%d page_transient_kib=%.2f "
        .. "page_retained_kib=%.2f full_transient_kib=%.2f full_retained_kib=%.2f\n",
        seriesCount, pageTransient, pageRetained, fullTransient, fullRetained))
    end
  end)
end)
