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
end)
