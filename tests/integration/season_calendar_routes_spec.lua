local loader = require("helpers.load_addon")
local wow = require("helpers.wow_api")
local writeDependentIt = require("helpers.calendar_write_test")

local function scene(editable, loadOptions)
  loadOptions = loadOptions or {}
  loadOptions.withAce3 = true
  local _, dibs = loader.load(loadOptions)
  local db = dibs.GetDB()
  db.seasonalRoster = { seasons = {
    s1 = { currentRevision = 1, revisions = { ["1"] = {} } },
    s2 = { currentRevision = 1, revisions = { ["1"] = {} } },
  } }
  dibs.SeasonalRoster.CheckReady = function() return true end
  dibs.SeasonalRoster.GetSeasonLifecycle = function() return { readOnly = false } end
  dibs.SeasonalRoster.ListSeasons = function() return {
    { seasonId = "s1", name = "One" }, { seasonId = "s2", name = "Two" },
  } end
  local shell = dibs.AceGUI.CreateWindow("Calendar routes", 900, 850)
  local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
  local frame = {}
  function frame:Refresh()
    parent:ReleaseChildren()
    dibs.PlayerUI.RenderSeasonCalendar(shell, parent, frame, editable)
  end
  -- FR-086: the wizard lives in a top-level window; track created windows so
  -- the search covers the popup trees exactly like the user sees them.
  local popupShells = {}
  local originalCreateWindow = dibs.AceGUI.CreateWindow
  dibs.AceGUI.CreateWindow = function(...)
    local created = originalCreateWindow(...)
    if created then popupShells[#popupShells + 1] = created end
    return created
  end
  local function find(kind, value, root)
    for _, child in ipairs((root or parent).children or {}) do
      if child.kind == kind and (child.text == value or child.label == value) then return child end
      local found = find(kind, value, child)
      if found then return found end
    end
    if not root then
      for _, popupShell in ipairs(popupShells) do
        if popupShell and popupShell.window then
          local found = find(kind, value, popupShell.window)
          if found then return found end
        end
      end
    end
  end
  local function click(value)
    local button = assert(find("Button", value), value)
    button.callbacks.OnClick(button, "OnClick")
  end
  local function set(kind, label, value)
    local widget = assert(find(kind, label), label)
    local event = kind == "Dropdown" and "OnValueChanged" or "OnTextChanged"
    widget.callbacks[event](widget, event, value)
  end
  frame:Refresh()
  return dibs, db, frame, find, click, set, parent
end

describe("Local season calendar routes", function()
  it("shows the selected season description, published rules, and Core criteria as rich text", function()
    local dibs, _, frame = scene(false)
    dibs.SeasonalRoster.ListSeasons = function() return {
      { seasonId = "s1", name = "One", description = "Season *intro*", raidRules = "**Rules**",
        rulesRevision = 3, promotionPolicy = "__Core__ review" },
    } end
    local viewers = {}
    dibs.AceGUI.AddRichTextViewer = function(_, _, label, source, width, height, maxLength)
      viewers[#viewers + 1] = { label = label, source = source, height = height, maxLength = maxLength }
      return {}
    end
    frame:Refresh()
    assert_equal(3, #viewers)
    assert_equal("Season *intro*", viewers[1].source)
    assert_equal("**Rules**", viewers[2].source)
    assert_true(viewers[2].label:find(string.format(dibs.L.SEASONAL_ROSTER_PUBLISHED_REVISION, 3), 1, true) ~= nil)
    assert_equal("__Core__ review", viewers[3].source)
    assert_equal(dibs.L.SEASONAL_ROSTER_CORE_POLICY, viewers[3].label)
    assert_equal(4000, viewers[3].maxLength)
  end)

  it("dispatches the Player and Officer navigation routes to the shared adapter", function()
    local dibs = scene(false)
    dibs.Wizard.GetNavigationAccess = function()
      return { foundationReady = true, preservedHistory = true,
        routes = { wizard = true, seasonalRoster = true, overview = true },
        dependencies = { seasonConfigured = true, rosterConfigured = true, ranksPublished = true, ledgerReady = true } }
    end
    local status = dibs.OperationalPolicy.GetModuleStatus
    dibs.OperationalPolicy.GetModuleStatus = function(key, ...)
      if key == "seasonalRoster" then return { enabled = true, label = "Seasonal Roster" } end
      return status(key, ...)
    end
    local render = dibs.PlayerUI.RenderSeasonCalendar
    local modes = {}
    dibs.PlayerUI.RenderSeasonCalendar = function(shell, parent, frame, editable)
      modes[#modes + 1] = editable
      return render(shell, parent, frame, editable)
    end
    local player = dibs.PlayerUI.CreateWindow()
    player.SelectTab("season-calendar")
    assert_equal("season-calendar", player.playerTab)
    assert_equal(false, modes[#modes])
    local officer = dibs.OfficerUI.CreateWindow("seasonCalendar")
    assert_equal("seasonCalendar", officer.activeTab)
    assert_equal(true, modes[#modes])
  end)

  it("distinguishes uninitialized calendars and provides a read-only player view", function()
    local _, db, frame, find = scene(false)
    assert_not_nil(find("Label", "Calendar data missing."))
    assert_nil(find("Label", "No sessions in this calendar range."))
    assert_nil(find("Button", "Groups and raids"))
    assert_nil(db.seasonCalendar)
    assert_equal(2026, frame.calendarStates.s1.calendar.year)
    assert_equal(9, frame.calendarStates.s1.calendar.month)
  end)

  it("offers editing with the authority boundary present and hides it when the boundary is missing", function()
    local dibs, db, frame, find = scene(true)
    assert_nil(find("Label", "Calendar editing is unavailable because current guild authority cannot be verified."))
    assert_not_nil(find("Button", "Groups and raids"))
    assert_not_nil(find("Button", "Group assignments"))
    assert_nil(db.seasonCalendar)
    -- Without the roster-refreshing authority boundary, editing is hidden again.
    dibs.Identity.RefreshRoster = nil
    frame:Refresh()
    assert_not_nil(find("Label", "Calendar editing is unavailable because current guild authority cannot be verified."))
    assert_nil(find("Button", "Groups and raids"))
    assert_nil(find("Button", "Group assignments"))
    assert_nil(db.seasonCalendar)
  end)

  it("renders the read-only view from the bounded month page exactly like the full projection", function()
    local dibs, db, frame, _, _, _, parent = scene(false)
    local guildKey = assert(dibs.GetGuildKey())
    local function record(id, data)
      return { guildKey = guildKey, seasonId = "s1", id = id, revision = 1, data = data }
    end
    local season = { groups = { g1 = record("g1", { name = "Group" }) },
      instances = { i1 = record("i1", { name = "Raid" }) }, series = {}, occurrences = {}, events = {} }
    for index = 1, 12 do
      local id = string.format("s%02d", index)
      season.series[id] = record(id, { groupId = "g1", instanceId = "i1", startDate = "2026-09-01", weekday = 2,
        time = string.format("20:%02d", index), timeBasis = "server", duration = 120, difficulty = "HEROIC" })
    end
    season.occurrences["s01#2026-09-08"] = record("s01#2026-09-08", { seriesId = "s01", seriesRevision = 1,
      originalDate = "2026-09-08", cancelled = false, date = "2026-09-01", time = "22:00", timeBasis = "server",
      duration = 120, difficulty = "NORMAL" })
    season.occurrences["s02#2026-09-01"] = record("s02#2026-09-01", { seriesId = "s02", seriesRevision = 1,
      originalDate = "2026-09-01", cancelled = true })
    season.events.e1 = record("e1", { groupId = "g1", instanceId = "i1", date = "2026-09-01", time = "19:00",
      timeBasis = "server", duration = 60, difficulty = "MYTHIC" })
    db.seasonCalendar = { schema = 1, guildKey = guildKey, seasons = { s1 = season },
      operations = {}, audit = {}, operationCount = 0 }
    local service = dibs.SeasonCalendar
    local function texts(root, out)
      out = out or {}
      for _, child in ipairs(root.children or {}) do
        out[#out + 1] = tostring(child.kind) .. "=" .. tostring(child.text or child.label)
          .. "/" .. tostring(child.disabled)
        texts(child, out)
      end
      return out
    end
    local projectMonth, captured, pageCalls = service.ProjectMonth, {}, 0
    local projectMonthPage = service.ProjectMonthPage
    service.ProjectMonthPage = function(...)
      pageCalls = pageCalls + 1
      return projectMonthPage(...)
    end
    for _, page in ipairs({ 1, 2, 9 }) do
      service.ProjectMonth = function() error("full month projection used") end
      frame.calendarStates.s1.calendar.selectedDate = "2026-09-01"
      frame.calendarStates.s1.calendar.page = page
      frame:Refresh()
      captured[page] = { bounded = texts(parent), page = frame.calendarStates.s1.calendar.page }
      service.ProjectMonth = projectMonth
      local bounded = service.ProjectMonthPage
      service.ProjectMonthPage = nil
      frame.calendarStates.s1.calendar.page = page
      frame:Refresh()
      captured[page].full = texts(parent)
      captured[page].fullPage = frame.calendarStates.s1.calendar.page
      service.ProjectMonthPage = bounded
    end
    assert_true(pageCalls >= 3)
    for _, page in ipairs({ 1, 2, 9 }) do
      local result = captured[page]
      assert_equal(result.fullPage, result.page)
      assert_equal(#result.full, #result.bounded)
      for index, value in ipairs(result.full) do assert_equal(value, result.bounded[index]) end
    end
    assert_equal(2, captured[9].page)
    local joined = table.concat(captured[1].bounded, "\n")
    assert_not_nil(joined:find("[1 · 13]", 1, true))
    assert_not_nil(joined:find("Label=Raid/", 1, true))
    assert_nil(joined:find("Calendar could not be displayed.", 1, true))
    assert_equal(0, #db.seasonCalendar.audit)
    assert_equal(0, db.seasonCalendar.operationCount)
  end)

  it("shows legacy weekly patterns separately without deriving calendar occurrences", function()
    local dibs, db, frame, find, _, _, parent = scene(false)
    local legacy = { { weekday = 1, startTime = "20:30", durationMinutes = 180, timeZone = "Server", difficulty = "HEROIC" } }
    dibs.SeasonalRoster.ListSeasons = function() return { { seasonId = "s1", name = "One", raidSchedule = legacy } } end
    frame:Refresh()
    assert_not_nil(find("Label", "Legacy raid nights (read only)"))
    assert_not_nil(find("Label", "Sunday — 20:30 — 180 min — Server — HEROIC"))
    assert_not_nil(find("Label", "Calendar data missing."))
    assert_nil(db.seasonCalendar)
    assert_equal(1, #legacy)
    assert_equal("20:30", legacy[1].startTime)
    local navigationIndex, legacyIndex
    for index, child in ipairs(parent.children) do
      if child.kind == "Label" and child.text == "Legacy raid nights (read only)" then legacyIndex = index end
      for _, nested in ipairs(child.children or {}) do
        if nested.kind == "Button" and nested.text == "Previous month" then navigationIndex = index end
      end
    end
    assert_not_nil(navigationIndex)
    assert_not_nil(legacyIndex)
    assert_true(navigationIndex < legacyIndex)
    legacy[1].weekday = 8
    frame:Refresh()
    assert_not_nil(find("Label", "Legacy raid nights unavailable."))
  end)

  it("uses localized adapter labels when present", function()
    local dibs, _, frame, find = scene(false)
    dibs.L.SEASON_CALENDAR_LEGACY_TITLE = "Synthetic legacy"
    dibs.L.SEASON_CALENDAR_CLOCK_UNAVAILABLE = "Synthetic clock error"
    dibs.L.SEASON_CALENDAR_NO_LEDGER = "Synthetic accounting notice"
    frame:Refresh()
    assert_not_nil(find("Label", "Synthetic accounting notice"))
    assert_not_nil(find("Label", "Synthetic legacy"))
    frame.calendarStates.s1 = nil
    _G.date = function() return nil end
    frame:Refresh()
    assert_not_nil(find("Label", "Synthetic clock error"))
    assert_not_nil(find("Label", "Synthetic legacy"))
  end)

  writeDependentIt("bootstraps group and instance using actual protected services and preserves drafts per season", function()
    local _, db, frame, find, click, set = scene(true)
    assert_not_nil(find("Label", "Calendar data missing."))
    click("Groups and raids")
    set("EditBox", "Group name", "Group one")
    click("Create group")
    assert_not_nil(find("Label", "Created locally."))
    assert_equal(1, db.seasonCalendar.operationCount)
    set("EditBox", "Raid name", "Raid one")
    click("Create raid")
    assert_equal(2, db.seasonCalendar.operationCount)
    set("EditBox", "Group name", "Unfinished draft")
    set("Dropdown", "Season", "s2")
    assert_equal("Unfinished draft", frame.calendarStates.s1.groupName)
    assert_not_nil(find("Label", "Calendar data missing."))
    set("Dropdown", "Season", "s1")
    assert_equal("Unfinished draft", frame.calendarStates.s1.groupName)
    assert_not_nil(find("EditBox", "Group name"))
  end)

  writeDependentIt("creates and deactivates an assignment using the existing enrollment and protected service", function()
    local dibs, db, frame, find, click, set = scene(true)
    db.seasonalRoster.schema = dibs.SeasonalRoster.SCHEMA_VERSION
    db.seasonalRoster.seasonAliases = { records = {} }
    db.seasonalRoster.auditLog, db.seasonalRoster.auditOperationIndex = {}, {}
    db.seasonalRoster.operations, db.seasonalRoster.nextId = {}, 1
    db.seasonalRoster.seasons.s1.enrollments = {
      e1 = { enrollmentId = "e1", seasonId = "s1", character = "Example-Realm",
        status = "APPROVED", revision = 1 },
    }
    click("Groups and raids")
    set("EditBox", "Group name", "Group"); click("Create group")
    local groupId = next(db.seasonCalendar.seasons.s1.groups)
    click("Group assignments")
    set("Dropdown", "Group", groupId)
    set("Dropdown", "Character enrollment", "e1")
    click("Create assignment"); click("Confirm creation")
    local id, saved = next(db.seasonCalendar.seasons.s1.assignments)
    assert_not_nil(id)
    assert_equal("e1", saved.data.enrollmentId)
    assert_true(saved.data.active)
    set("Dropdown", "Assignment on this page", id)
    click("Deactivate assignment"); click("Confirm deactivation")
    assert_false(db.seasonCalendar.seasons.s1.assignments[id].data.active)
    assert_equal(2, db.seasonCalendar.seasons.s1.assignments[id].revision)
    assert_equal("APPROVED", db.seasonalRoster.seasons.s1.enrollments.e1.status)
    assert_not_nil(find("Button", "Back to calendar"))
    frame:Refresh()
    assert_equal(1, #assert(dibs.SeasonCalendar.GetAssignments("s1")))
  end)

  it("retains unresolved local outcomes across calendar instances and blocks navigation while pending", function()
    local dibs, _, frame, find, click = scene(true)
    local state = frame.calendarStates.s1
    state.pending = { kind = "group" }
    frame:Refresh()
    -- The assignments entry renders but stays inert while an outcome is pending.
    assert_not_nil(find("Button", "Group assignments"))
    click("Group assignments")
    assert_false(frame.calendarAssignmentsMode == true)
    local shell = dibs.AceGUI.CreateWindow("Reopened", 900, 850)
    local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
    local reopened = { Refresh = function() end }
    dibs.PlayerUI.RenderSeasonCalendar(shell, parent, reopened, true)
    assert_equal(state, reopened.calendarStates.s1)
    assert_not_nil(reopened.calendarStates.s1.pending)
  end)

  writeDependentIt("creates and projects a weekly series through the real protected route", function()
    local dibs, db, _, find, click, set = scene(true)
    click("Groups and raids")
    set("EditBox", "Group name", "Group"); click("Create group")
    set("EditBox", "Raid name", "Raid"); click("Create raid")
    local state = db.seasonCalendar.seasons.s1
    local groupId, instanceId = next(state.groups), next(state.instances)
    click("Calendar"); click("Create weekly series")
    set("Dropdown", "Raid", instanceId); click("Next")
    set("EditBox", "Start date (YYYY-MM-DD)", "2026-09-01")
    set("Dropdown", "Weekday", 2)
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server")
    set("EditBox", "Duration (minutes)", "180")
    set("Dropdown", "Difficulty", "HEROIC")
    click("Next")
    assert_nil(state.series)
    click("Save")
    assert_not_nil(find("Label", "Weekly series saved locally."))
    local seriesId, saved = next(state.series)
    assert_not_nil(seriesId)
    assert_equal(2, saved.data.weekday)
    local rows = assert(dibs.SeasonCalendar.ProjectMonth("s1", 2026, 9, 1))
    assert_equal(seriesId, rows[1].seriesId)
    assert_equal("2026-09-01", rows[1].date)
  end)

  writeDependentIt("creates and projects a guild event through the real protected route without any raid bootstrap", function()
    local dibs, db, frame, find, click, set = scene(true)
    frame.calendarStates.s1.calendar.selectedDate = "2026-09-01"
    frame:Refresh()
    click("Punctual sessions")
    click("Create session")
    -- The kind choice is the first discrimination; guild needs no group or raid.
    set("Dropdown", "Event type", "GUILD")
    assert_nil(find("Dropdown", "Raid"))
    set("EditBox", "Title", "Crafting night")
    set("EditBox", "Description (optional)", "Bring your professions.")
    click("Next")
    assert_nil(find("Dropdown", "Difficulty"))
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "120")
    click("Next")
    click("Save")
    assert_not_nil(find("Label", "Session saved locally."))
    local season = db.seasonCalendar.seasons.s1
    local eventId, saved = next(season.events)
    assert_not_nil(eventId)
    assert_equal("GUILD", saved.data.kind)
    assert_equal("Crafting night", saved.data.title)
    assert_equal("Bring your professions.", saved.data.description)
    assert_nil(saved.data.groupId)
    assert_nil(saved.data.instanceId)
    assert_nil(saved.data.difficulty)
    -- Projection rows transport the guild identity for display.
    local rows = assert(dibs.SeasonCalendar.ProjectMonth("s1", 2026, 9, 1))
    assert_equal(1, #rows)
    assert_equal("GUILD", rows[1].kind)
    assert_equal("Crafting night", rows[1].title)
    -- The player surface shows the title in the raid column and no fabricated
    -- difficulty; the group column carries the localized kind tag.
    local tables = {}
    local addTable = dibs.AceGUI.AddTable
    dibs.AceGUI.AddTable = function(shellArg, parentArg, columns, rows, ...)
      tables[#tables + 1] = { columns = columns, rows = rows }
      return addTable(shellArg, parentArg, columns, rows, ...)
    end
    -- The month grid hosts the day sessions table; pin the mode as the
    -- controller defaults to the week grid (FR-076).
    frame.calendarStates.s1.calendar.mode = "month"
    frame.calendarStates.s1.calendar.selectedDate = "2026-09-01"
    click("Calendar")
    dibs.AceGUI.AddTable = addTable
    local monthRows
    for _, captured in ipairs(tables) do
      for _, row in ipairs(captured.rows or {}) do
        if row.eventId == eventId then monthRows = row end
      end
    end
    assert_not_nil(monthRows)
    assert_equal("Guild event", monthRows.groupLabel)
    assert_equal("Crafting night", monthRows.instanceLabel)
    assert_equal("", monthRows.difficultyLabel)
  end)

  writeDependentIt("creates and projects a weekly guild series through the real protected route", function()
    local dibs, db, frame, find, click, set = scene(true)
    frame.calendarStates.s1.calendar.selectedDate = "2026-09-01"
    frame:Refresh()
    click("Calendar"); click("Create weekly series")
    set("Dropdown", "Event type", "GUILD")
    assert_nil(find("Dropdown", "Raid"))
    set("EditBox", "Title", "Social night")
    click("Next")
    assert_nil(find("Dropdown", "Difficulty"))
    set("EditBox", "Start date (YYYY-MM-DD)", "2026-09-01")
    set("Dropdown", "Weekday", 2)
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server")
    set("EditBox", "Duration (minutes)", "120")
    click("Next"); click("Save")
    assert_not_nil(find("Label", "Weekly series saved locally."))
    local season = db.seasonCalendar.seasons.s1
    local seriesId, saved = next(season.series)
    assert_not_nil(seriesId)
    assert_equal("GUILD", saved.data.kind)
    assert_equal("Social night", saved.data.title)
    assert_nil(saved.data.groupId)
    assert_nil(saved.data.difficulty)
    local rows = assert(dibs.SeasonCalendar.ProjectMonth("s1", 2026, 9, 1))
    assert_true(#rows >= 4)
    assert_equal("GUILD", rows[1].kind)
    assert_equal("Social night", rows[1].title)
  end)

  writeDependentIt("edits a guild series occurrence schedule through the real recurring chain", function()
    local dibs, db, frame, find, click, set = scene(true)
    frame.calendarStates.s1.calendar.selectedDate = "2026-09-01"
    frame:Refresh()
    local season0 = db.seasonCalendar and db.seasonCalendar.seasons and db.seasonCalendar.seasons.s1
    local result = dibs.ProtectedActions.Execute("season.calendar.write", nil, {
      seasonId = "s1", entityType = "SERIES", expectedRevision = 0,
      data = { kind = "GUILD", title = "Social night", startDate = "2026-09-01", weekday = 2,
        time = "20:00", timeBasis = "server", duration = 120 },
    })
    assert_true(result.ok)
    local season = db.seasonCalendar.seasons.s1
    local seriesId = next(season.series)
    frame:Refresh()
    click("Recurring sessions")
    set("Dropdown", "Select a recurring session", 1)
    set("Dropdown", "Change scope", "occurrence")
    click("Edit recurring session")
    -- Occurrence scope: no title fields (inherited), no difficulty, schedule only.
    assert_nil(find("EditBox", "Title"))
    click("Next")
    assert_nil(find("Dropdown", "Difficulty"))
    set("EditBox", "Start time (HH:MM)", "21:00")
    click("Next"); click("Confirm changes"); click("Save")
    assert_not_nil(find("Label", "Recurring changes saved locally."))
    local exception = season.occurrences[seriesId .. "#2026-09-01"]
    assert_not_nil(exception)
    assert_equal("GUILD", exception.data.kind)
    assert_equal("21:00", exception.data.time)
    assert_nil(exception.data.difficulty)
    assert_nil(exception.data.title)
  end)

  writeDependentIt("edits one recurrence with its real series and exception revisions", function()
    local dibs, db, frame, find, click, set = scene(true)
    click("Groups and raids")
    set("EditBox", "Group name", "Group"); click("Create group")
    set("EditBox", "Raid name", "Raid"); click("Create raid")
    local season = db.seasonCalendar.seasons.s1
    local result = dibs.ProtectedActions.Execute("season.calendar.write", nil, {
      seasonId = "s1", entityType = "SERIES", expectedRevision = 0,
      data = { groupId = next(season.groups), instanceId = next(season.instances),
        startDate = "2026-09-01", weekday = 2, time = "20:00", timeBasis = "server",
        duration = 120, difficulty = "NORMAL" },
    })
    assert_true(result.ok)
    local seriesId = next(season.series)
    frame.calendarStates.s1.calendar.selectedDate = "2026-09-01"
    frame:Refresh()
    click("Recurring sessions")
    set("Dropdown", "Select a recurring session", 1)
    set("Dropdown", "Change scope", "occurrence")
    click("Edit recurring session")
    click("Next")
    set("EditBox", "Start time (HH:MM)", "21:00")
    click("Next"); click("Confirm changes"); click("Save")
    assert_not_nil(find("Label", "Recurring changes saved locally."))
    local exception = season.occurrences[seriesId .. "#2026-09-01"]
    assert_equal(1, exception.revision)
    assert_equal(1, exception.data.seriesRevision)
    assert_equal("21:00", exception.data.time)
    assert_equal("20:00", season.series[seriesId].data.time)
  end)

  writeDependentIt("edits future and whole series through the real protected route", function()
    for _, scope in ipairs({ "future", "series" }) do
      local dibs, db, frame, _, click, set = scene(true)
      click("Groups and raids")
      set("EditBox", "Group name", "Group"); click("Create group")
      set("EditBox", "Raid name", "Raid"); click("Create raid")
      local season = db.seasonCalendar.seasons.s1
      local result = dibs.ProtectedActions.Execute("season.calendar.write", nil, {
        seasonId = "s1", entityType = "SERIES", expectedRevision = 0,
        data = { groupId = next(season.groups), instanceId = next(season.instances),
          startDate = "2026-09-01", weekday = 2, time = "20:00", timeBasis = "server",
          duration = 120, difficulty = "NORMAL" },
      })
      assert_true(result.ok)
      local originalId = next(season.series)
      frame.calendarStates.s1.calendar.selectedDate = "2026-09-08"
      frame:Refresh()
      click("Recurring sessions")
      set("Dropdown", "Select a recurring session", 1)
      set("Dropdown", "Change scope", scope)
      click("Edit recurring session"); click("Next")
      set("EditBox", "Start time (HH:MM)", "21:00")
      click("Next"); click("Confirm changes"); click("Save")
      local original = season.series[originalId]
      assert_equal(2, original.revision)
      if scope == "series" then
        assert_equal("21:00", original.data.time)
      else
        assert_equal("2026-09-07", original.data.endDate)
        local successor
        for id, record in pairs(season.series) do if id ~= originalId then successor = record end end
        assert_not_nil(successor)
        assert_equal("2026-09-08", successor.data.startDate)
        assert_equal("21:00", successor.data.time)
      end
      assert_not_nil(db.seasonCalendar.audit[#db.seasonCalendar.audit].after)
    end
  end)

  it("rejects combat, sandbox, non-admin and actual-actor failures at the command boundary", function()
    local dibs, db = scene(true)
    local payload = { seasonId = "s1", entityType = "GROUP", expectedRevision = 0, data = { name = "Group" } }
    wow.setCombat(true)
    local result = dibs.ProtectedActions.Execute("season.calendar.write", nil, payload)
    assert_false(result.ok); assert_equal("COMBAT_OR_UNAVAILABLE", result.reasonCode)
    wow.setCombat(false)
    dibs.DeveloperSandbox.IsActive = function() return true end
    result = dibs.ProtectedActions.Execute("season.calendar.write", nil, payload)
    assert_false(result.ok); assert_equal("MIXED_PROVIDER_REJECTED", result.reasonCode)
    dibs.DeveloperSandbox.IsActive = function() return false end
    result = dibs.ProtectedActions.Execute("season.calendar.write", "SomeoneElse-Realm", payload)
    assert_false(result.ok); assert_equal("GUILD_ADMIN_REQUIRED", result.reasonCode)
    dibs.Identity.RefreshRoster = function() return false end
    result = dibs.ProtectedActions.Execute("season.calendar.write", nil, payload)
    assert_false(result.ok); assert_equal("AUTHORITY_UNAVAILABLE", result.reasonCode)
    assert_nil(db.seasonCalendar)
  end)

  writeDependentIt("lets an enrolled non-privileged player respond through the real protected route only for themselves", function()
    local _, dibs = loader.load({ withAce3 = true, wow = {
      playerName = "Tester-Realm", guildLeader = false,
      guildMembers = { "Gm-Realm", "Tester-Realm" }, guildRankIndices = { 0, 3 } } })
    assert(loadfile("src/modules/RaidCalendar.lua"))()
    assert(loadfile("src/modules/SeasonCalendar.lua"))()
    local db = dibs.GetDB()
    db.seasonalRoster = { seasons = { s1 = { currentRevision = 1, revisions = { ["1"] = {} },
      enrollments = {
        mine = { enrollmentId = "mine", seasonId = "s1", status = "APPROVED",
          ownerCharacterKey = "tester-realm", character = "Tester-Realm" },
        theirs = { enrollmentId = "theirs", seasonId = "s1", status = "APPROVED",
          ownerCharacterKey = "gm-realm", character = "Gm-Realm" },
      } } } }
    dibs.SeasonalRoster.CheckReady = function() return true end
    dibs.SeasonalRoster.GetSeasonLifecycle = function() return { readOnly = false } end
    db.seasonCalendar = { schema = 1, guildKey = dibs.GetGuildKey(), operationCount = 0,
      operations = {}, audit = {}, seasons = { s1 = {
        groups = { g1 = { guildKey = dibs.GetGuildKey(), seasonId = "s1", id = "g1", revision = 1, data = { name = "G" } } },
        instances = { i1 = { guildKey = dibs.GetGuildKey(), seasonId = "s1", id = "i1", revision = 1, data = { name = "R" } } },
        events = { e1 = { guildKey = dibs.GetGuildKey(), seasonId = "s1", id = "e1", revision = 1,
          data = { groupId = "g1", instanceId = "i1", date = "2026-09-01", time = "20:00",
            timeBasis = "server", duration = 120, difficulty = "NORMAL" } } },
      } } }
    local function respond(enrollmentId, state, reason, revision)
      return dibs.ProtectedActions.Execute("season.calendar.respond", nil, {
        seasonId = "s1", entityType = "RESPONSE",
        entityId = enrollmentId .. ":at:event:e1", expectedRevision = revision or 0,
        data = { enrollmentId = enrollmentId, eventId = "e1", state = state, reason = reason } })
    end
    local result = respond("mine", "TENTATIVE", "May be late")
    assert_true(result.ok, tostring(result.reasonCode))
    local saved = db.seasonCalendar.seasons.s1.responses["mine:at:event:e1"]
    assert_not_nil(saved)
    assert_equal("TENTATIVE", saved.data.state)
    local update = respond("mine", "CONFIRMED", nil, 1)
    assert_true(update.ok, tostring(update.reasonCode))
    assert_equal("CONFIRMED", db.seasonCalendar.seasons.s1.responses["mine:at:event:e1"].data.state)
    local foreign = respond("theirs", "CONFIRMED")
    assert_false(foreign.ok)
    assert_equal("OWNER_MISMATCH", foreign.reasonCode)
    local noReason = dibs.ProtectedActions.Execute("season.calendar.respond", nil, {
      seasonId = "s1", entityType = "RESPONSE", entityId = "mine:at:event:e1", expectedRevision = 2,
      data = { enrollmentId = "mine", eventId = "e1", state = "ABSENT" } })
    assert_false(noReason.ok)
    assert_equal("INVALID_DATA", noReason.reasonCode)
    wow.setCombat(true)
    local inCombat = respond("mine", "CONFIRMED", nil, 2)
    assert_false(inCombat.ok)
    assert_equal("COMBAT_OR_UNAVAILABLE", inCombat.reasonCode)
    wow.setCombat(false)
  end)

  writeDependentIt("rejects privileged calendar writes for non-privileged players while allowing their response", function()
    local _, dibs = loader.load({ withAce3 = true, wow = {
      playerName = "Tester-Realm", guildLeader = false,
      guildMembers = { "Gm-Realm", "Tester-Realm" }, guildRankIndices = { 0, 3 } } })
    local write = dibs.ProtectedActions.Execute("season.calendar.write", nil, {
      seasonId = "s1", entityType = "GROUP", expectedRevision = 0, data = { name = "Group" } })
    assert_false(write.ok)
    assert_equal("GUILD_ADMIN_REQUIRED", write.reasonCode)
    local respondPermission = dibs.Permissions.Evaluate("season.calendar.respond", nil)
    assert_true(respondPermission.allowed)
    assert_equal("GUILD_MEMBER", respondPermission.reasonCode)
    local outside = dibs.Permissions.Evaluate("season.calendar.respond", "SomeoneElse-Realm")
    assert_false(outside.allowed)
    assert_equal("GUILD_MEMBER_REQUIRED", outside.reasonCode)
  end)

  it("does not grant calendar authority to raid leaders or RCLootCouncil award roles", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { guildLeader = false, inRaid = true,
      raidLeader = true, masterLooter = true, guildRankIndices = { 3 } },
      rclootcouncil = loader.makeRCLootCouncil() })
    local result = dibs.ProtectedActions.Execute("season.calendar.write", nil, {
      seasonId = "s1", entityType = "GROUP", expectedRevision = 0, data = { name = "Group" },
    })
    assert_false(result.ok)
    assert_equal("GUILD_ADMIN_REQUIRED", result.reasonCode)
  end)

  it("shows service failures instead of an empty calendar and writes stay blocked", function()
    local dibs, db, frame, find = scene(true)
    db.seasonCalendar = { schema = 999, guildKey = dibs.GetGuildKey(), seasons = {},
      operations = {}, audit = {}, operationCount = 0 }
    frame:Refresh()
    assert_not_nil(find("Label", "Calendar could not be displayed."))
    assert_not_nil(find("Label", "Calendar status: CALENDAR_SCHEMA_UNSUPPORTED"))
    assert_nil(find("Label", "No sessions in this calendar range."))
    -- The write boundary itself stays closed for a corrupted store.
    local result = dibs.ProtectedActions.Execute("season.calendar.write", nil, {
      seasonId = "s1", entityType = "GROUP", expectedRevision = 0, data = { name = "Group" } })
    assert_false(result.ok)
    assert_equal("CALENDAR_SCHEMA_UNSUPPORTED", result.reasonCode)
    assert_equal(999, db.seasonCalendar.schema)
    assert_nil(db.seasonCalendar.seasons.s1)
  end)

  writeDependentIt("passes real event identity and revisions for edits and cancellations", function()
    local dibs, db, frame, find, click, set = scene(true)
    click("Groups and raids")
    set("EditBox", "Group name", "Group"); click("Create group")
    set("EditBox", "Raid name", "Raid"); click("Create raid")
    local state = db.seasonCalendar.seasons.s1
    local groupId, instanceId = next(state.groups), next(state.instances)
    local payload = { seasonId = "s1", entityType = "EVENT", expectedRevision = 0,
      data = { groupId = groupId, instanceId = instanceId, date = "2026-09-01", time = "20:00",
        timeBasis = "server", duration = 120, difficulty = "NORMAL" } }
    local result = dibs.ProtectedActions.Execute("season.calendar.write", nil, payload)
    assert_true(result.ok, tostring(result.diagnostic))
    local eventId = next(state.events)
    click("Calendar")
    frame.calendarStates.s1.calendar.selectedDate = "2026-09-01"
    frame.calendarStates.s1.calendar.mode = "month"
    frame:Refresh()
    click("Punctual sessions")
    local selector = assert(find("Dropdown", "Select a session"))
    assert_equal("20:00 — Group — Raid", selector.list[eventId])
    local getChoices = dibs.SeasonCalendar.GetChoices
    dibs.SeasonCalendar.GetChoices = function(id)
      local result, reason = getChoices(id)
      if result then result.groups[groupId] = nil end
      return result, reason
    end
    frame:Refresh()
    assert_not_nil(find("Label", "Calendar could not be displayed."))
    assert_nil(find("Dropdown", "Select a session"))
    dibs.SeasonCalendar.GetChoices = getChoices
    frame:Refresh()
    set("Dropdown", "Select a session", eventId)
    click("Edit selected session")
    click("Next")
    set("EditBox", "Start time (HH:MM)", "21:00")
    click("Calendar"); click("Next month"); click("Return to session draft")
    click("Next"); click("Confirm changes"); click("Save")
    assert_equal(2, state.events[eventId].revision)
    assert_equal("21:00", state.events[eventId].data.time)
    click("Calendar"); click("Previous month"); click("Punctual sessions")
    set("Dropdown", "Select a session", eventId)
    click("Cancel selected session"); click("Confirm cancellation")
    assert_equal(3, state.events[eventId].revision)
    assert_true(state.events[eventId].cancelled)
    assert_equal(eventId, db.seasonCalendar.audit[#db.seasonCalendar.audit].entityId)
  end)

  writeDependentIt("creates a raid inline from the series editor with the single group implicit", function()
    local dibs, db, frame, find, click, set = scene(true)
    click("Groups and raids")
    set("EditBox", "Group name", "Group"); click("Create group")
    click("Calendar"); click("Create weekly series")
    assert_nil(find("Dropdown", "Group"))
    assert_not_nil(find("EditBox", "Raid name"))
    set("EditBox", "Raid name", "Liberation of Undermine")
    click("Create raid")
    local season = db.seasonCalendar.seasons.s1
    assert_not_nil(next(season.instances))
    click("Next")
    assert_nil(find("Label", "Choose a raid."))
    assert_not_nil(find("Label", "Step 2 of 3: Set the schedule"))
    set("EditBox", "Start date (YYYY-MM-DD)", "2026-09-01")
    set("Dropdown", "Weekday", 2)
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server")
    set("EditBox", "Duration (minutes)", "180")
    set("Dropdown", "Difficulty", "HEROIC")
    click("Next")
    assert_nil(find("Label", "Group:"))
    click("Save")
    assert_not_nil(find("Label", "Weekly series saved locally."))
    local seriesId, saved = next(season.series)
    assert_not_nil(seriesId)
    assert_equal(next(season.groups), saved.data.groupId)
    assert_equal(next(season.instances), saved.data.instanceId)
  end)

  writeDependentIt("shows the group choice in the editor when several groups exist", function()
    local _, db, _, find, click, set = scene(true)
    click("Groups and raids")
    set("EditBox", "Group name", "Alpha"); click("Create group")
    set("EditBox", "Group name", "Beta"); click("Create group")
    set("EditBox", "Raid name", "Raid"); click("Create raid")
    click("Calendar"); click("Create weekly series")
    assert_not_nil(find("Dropdown", "Group"))
    local count = 0
    for _ in pairs(db.seasonCalendar.seasons.s1.groups) do count = count + 1 end
    assert_equal(2, count)
  end)

  writeDependentIt("creates the first raid team inline from the editor when no group exists", function()
    local _, db, _, find, click, set = scene(true)
    click("Calendar"); click("Create weekly series")
    assert_not_nil(find("EditBox", "Raid team name"))
    set("EditBox", "Raid team name", "Main team")
    click("Create team")
    local season = db.seasonCalendar.seasons.s1
    local groupId = next(season.groups)
    assert_not_nil(groupId)
    set("EditBox", "Raid name", "Raid"); click("Create raid")
    click("Next")
    assert_nil(find("Label", "Choose a group."))
    assert_not_nil(find("Label", "Step 2 of 3: Set the schedule"))
  end)

  describe("registration boundaries", function()
    local function noon(day) return os.time({ year = 2026, month = 9, day = day, hour = 12 }) end
    -- The shared WoW double ignores timestamps; use real formatting only for explicit timestamps.
    local function withRealDate(body)
      local original = _G.date
      _G.date = function(format, timestamp)
        if timestamp == nil then return original(format) end
        return os.date(format, timestamp)
      end
      local ok, failure = pcall(body)
      _G.date = original
      if not ok then error(failure, 0) end
    end
    local function useSeasons(dibs, seasons) dibs.SeasonalRoster.ListSeasons = function() return seasons end end
    local function labels(root, out)
      out = out or {}
      for _, child in ipairs(root.children or {}) do
        if child.kind == "Label" then out[#out + 1] = tostring(child.text or child.label) end
        labels(child, out)
      end
      return out
    end
    local function has(root, wanted)
      for _, value in ipairs(labels(root)) do if value == wanted then return true end end
    end
    local function buttonCaptions(root, out)
      out = out or {}
      for _, child in ipairs(root.children or {}) do
        if child.kind == "Button" then out[#out + 1] = tostring(child.text or child.label) end
        buttonCaptions(child, out)
      end
      return out
    end
    local function anyCaption(root, fragment)
      for _, value in ipairs(buttonCaptions(root)) do if value:find(fragment, 1, true) then return true end end
    end

    it("shows dates, real status and time basis without calendar data, and marks the month grid", function()
      local dibs, db, frame, _, _, _, parent = scene(false)
      useSeasons(dibs, { { seasonId = "s1", name = "One", registrationStartAt = noon(10),
        registrationEndAt = noon(20), lifecycle = { registrationStatus = "SCHEDULED" } } })
      withRealDate(function() frame:Refresh() end)
      assert_true(has(parent, "Registration opens: 2026-09-10"), table.concat(labels(parent), " | "))
      assert_true(has(parent, "Registration closes: 2026-09-20"))
      assert_true(has(parent, "Registration status: " .. dibs.OfficerUI.SeasonalText("SCHEDULED")))
      assert_true(has(parent, dibs.L.SEASON_CALENDAR_REGISTRATION_BASIS))
      assert_true(has(parent, "Calendar data missing."))
      assert_true(anyCaption(parent, "Reg. opens"))
      assert_true(anyCaption(parent, "Reg. closes"))
      assert_nil(db.seasonCalendar)
    end)

    it("shows unset and invalid boundaries instead of inventing dates", function()
      local dibs, _, frame, _, _, _, parent = scene(false)
      useSeasons(dibs, { { seasonId = "s1", name = "One", registrationStartAt = -5 } })
      frame:Refresh()
      assert_true(has(parent, "Registration opens: Invalid date"))
      assert_true(has(parent, "Registration closes: Not set"))
      assert_nil(anyCaption(parent, "Reg. opens"))
      assert_nil(anyCaption(parent, "Reg. closes"))
      assert_true(has(parent, "Registration status: Unknown"))
    end)

    it("localizes the registration section in French", function()
      local dibs, _, frame, _, _, _, parent = scene(false, { wow = { locale = "frFR" } })
      useSeasons(dibs, { { seasonId = "s1", name = "Un", registrationStartAt = noon(10) } })
      withRealDate(function() frame:Refresh() end)
      assert_true(has(parent, "Ouverture des inscriptions : 2026-09-10"))
      assert_true(has(parent, "Fermeture des inscriptions : Non définie"))
      assert_true(anyCaption(parent, "Insc. ouvre"))
    end)

    it("opens the Player registration for the selected season without writes and keeps drafts", function()
      local dibs, db, frame, _, click, _, parent = scene(false)
      local seasons = { { seasonId = "s1", name = "One", registrationStartAt = noon(10) },
        { seasonId = "s2", name = "Two", registrationStartAt = noon(12) } }
      useSeasons(dibs, seasons)
      dibs.PlayerUI.GetNavigation = function() return { { value = "seasonal-roster" } } end
      local opened
      function frame.SelectTab(tab) opened = tab end
      frame.calendarSeasonId = "s2"
      frame.seasonalRosterMessage = "unsaved"
      frame.seasonalRosterPage = "characters"
      frame:Refresh()
      local before = #dibs.Ledger.GetAllTransactions()
      click("Open my registration")
      assert_equal("seasonal-roster", opened)
      assert_equal("s2", frame.seasonalRosterSeasonId)
      assert_equal("enrollment", frame.seasonalRosterPage)
      assert_nil(frame.seasonalRosterMessage)
      assert_nil(db.seasonCalendar)
      assert_equal(before, #dibs.Ledger.GetAllTransactions())
      frame.seasonalRosterMessage = "kept"
      click("Open my registration")
      assert_equal("kept", frame.seasonalRosterMessage)
      assert_true(#labels(parent) > 0)
    end)

    it("opens Officer management only through the existing route and hides the shortcut otherwise", function()
      local dibs, _, frame, find, click = scene(true)
      useSeasons(dibs, { { seasonId = "s1", name = "One", registrationStartAt = noon(10) } })
      frame:Refresh()
      assert_nil(find("Button", "Manage this season's registration"))
      local opened
      function frame:ActivateRoute(route) opened = route end
      frame.seasonalRosterActivationPreview = { stale = true }
      frame.seasonalRosterPage = "configuration"
      frame:Refresh()
      click("Manage this season's registration")
      assert_equal("seasonalRoster", opened)
      assert_equal("s1", frame.seasonalRosterSeasonId)
      assert_equal("operations", frame.seasonalRosterPage)
      assert_nil(frame.seasonalRosterActivationPreview)
    end)

    it("opens registration directly from either marked day without calendar data or writes", function()
      for _, officer in ipairs({ false, true }) do
        local dibs, db, frame, find, click, _, parent = scene(officer)
        useSeasons(dibs, { { seasonId = "s2", name = "Two", registrationStartAt = noon(10),
          registrationEndAt = noon(20), lifecycle = { registrationStatus = "OPEN" } } })
        dibs.PlayerUI.GetNavigation = function() return { { value = "seasonal-roster" } } end
        local opened
        function frame.SelectTab(route) opened = route end
        function frame:ActivateRoute(route) opened = route end
        withRealDate(function() frame:Refresh() end)
        -- The marked-day buttons are a month-grid affordance; the two boundaries
        -- fall in different weeks, so present September in the month mode.
        local calendarState = frame.calendarStates.s2 and frame.calendarStates.s2.calendar
        if calendarState then
          calendarState.mode = "month"
          calendarState.year, calendarState.month = 2026, 9
          withRealDate(function() frame:Refresh() end)
        end
        local before = #dibs.Ledger.GetAllTransactions()
        for _, fragment in ipairs({ "Reg. opens", "Reg. closes" }) do
          local caption
          for _, value in ipairs(buttonCaptions(parent)) do
            if value:find(fragment, 1, true) then caption = value; break end
          end
          assert_not_nil(caption)
          frame.seasonalRosterPage = "characters"
          click(caption)
          assert_equal(officer and "seasonalRoster" or "seasonal-roster", opened)
          assert_equal(officer and "operations" or "enrollment", frame.seasonalRosterPage)
          assert_equal("s2", frame.seasonalRosterSeasonId)
        end
        assert_nil(db.seasonCalendar)
        assert_equal(before, #dibs.Ledger.GetAllTransactions())
      end
    end)

    it("hides the Player shortcut when the roster route is unavailable", function()
      local dibs, _, frame, find = scene(false)
      useSeasons(dibs, { { seasonId = "s1", name = "One", registrationStartAt = noon(10) } })
      dibs.PlayerUI.GetNavigation = function() return { { value = "setup-status" } } end
      function frame.SelectTab() error("must not navigate") end
      frame:Refresh()
      assert_nil(find("Button", "Open my registration"))
    end)
  end)
end)
