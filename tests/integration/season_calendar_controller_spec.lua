local loader = require("helpers.load_addon")
local writeDependentIt = require("helpers.calendar_write_test")

local function event(id, revision)
  return {
    id = id, revision = revision or 1, label = "Session " .. id,
    data = { groupId = "g1", instanceId = "i1", date = "2026-12-01",
      time = "20:30", timeBasis = "Server time", duration = 180, difficulty = "HEROIC" },
  }
end

local function recurringAdapter(options)
  local row = { seriesId = "s1", originalDate = "2026-11-24", date = "2026-12-01", label = "Moved weekly session" }
  local detail = {
    status = "ready", seriesId = "s1", originalDate = "2026-11-24", guildKey = "realm:guild", seasonId = "season-1",
    seriesRevision = 4, exceptionState = "present", occurrenceRevision = 2,
    series = { groupId = "g1", instanceId = "i1", startDate = "2026-11-03", weekday = 2,
      time = "20:30", timeBasis = "Server time", duration = 180, difficulty = "HEROIC" },
    occurrence = { groupId = "g1", instanceId = "i1", date = "2026-12-01",
      time = "21:30", timeBasis = "Server time", duration = 120, difficulty = "HEROIC" },
  }
  options.getRecurringPage = function(date, page, size)
    assert_equal("2026-12-01", date); assert_equal(1, page); assert_equal(10, size)
    return { status = "ready", total = 1, items = { row } }
  end
  options.getRecurringDetail = function(seriesId, originalDate)
    assert_equal("s1", seriesId); assert_equal("2026-11-24", originalDate)
    return detail
  end
  return row, detail
end

local function scene(locale)
  local _, dibs = loader.load({ withAce3 = true, wow = { locale = locale } })
  for _, path in ipairs({ "src/modules/RaidCalendar.lua", "src/ui/SeasonCalendar.lua",
    "src/ui/SeasonCalendarEditor.lua", "src/ui/SeasonCalendarController.lua" }) do assert(loadfile(path))() end
  local ui = dibs.AceGUI
  local shell = ui.CreateWindow("Synthetic controller", 900, 850)
  local parent = ui.Create(shell, "SimpleGroup", shell.window)
  parent:SetLayout("List")
  -- FR-086: the wizard renders in a top-level window. Track every window
  -- created after the host shell so the widget helpers search both the page
  -- and the popup trees exactly the way a user sees them together.
  local popupShells = {}
  local originalCreateWindow = ui.CreateWindow
  ui.CreateWindow = function(...)
    local created = originalCreateWindow(...)
    if created then popupShells[#popupShells + 1] = created end
    return created
  end
  local state = assert(dibs.SeasonCalendarController.NewState(2026, 12, "2026-12-01"))
  -- These scenarios exercise the month grid composition; pin the view mode
  -- explicitly now that the controller defaults to the week grid (FR-076).
  state.calendar.mode = "month"
  local source = { status = "ready", rows = { event("e1", 7) }, calls = {} }
  local options = {
    groups = { g1 = "Group one" }, instances = { i1 = "Raid one" },
    getProjection = function()
      return { status = source.status, timeBasis = "Server time", occurrences = {} }
    end,
    getEventPage = function(date, page, size)
      source.calls[#source.calls + 1] = { date, page, size }
      if source.pageStatus then return { status = source.pageStatus } end
      local rows = {}
      for i = (page - 1) * size + 1, math.min(page * size, #source.rows) do rows[#rows + 1] = source.rows[i] end
      return { status = "ready", total = #source.rows, events = rows }
    end,
  }
  local model
  local function render()
    parent:ReleaseChildren()
    model = assert(dibs.SeasonCalendarController.Render(shell, parent, state, options))
    return model
  end
  options.onRefresh = render
  local function find(kind, value, root)
    for _, child in ipairs((root or parent).children or {}) do
      if child.kind == kind and (child.text == value or child.label == value) then return child end
      local found = find(kind, value, child)
      if found then return found end
    end
    if not root then
      for _, popupShell in ipairs(popupShells) do
        -- Closed popups release their children in production code, so only
        -- the live window ever carries searchable widgets here.
        if popupShell and popupShell.window then
          local found = find(kind, value, popupShell.window)
          if found then return found end
        end
      end
    end
  end
  local function click(value)
    local control = assert(find("Button", value), value)
    control.callbacks.OnClick(control, "OnClick")
  end
  local function set(kind, label, value)
    local control = assert(find(kind, label), label)
    local eventName = kind == "Dropdown" and "OnValueChanged" or "OnTextChanged"
    control.callbacks[eventName](control, eventName, value)
  end
  return dibs, state, options, source, render, find, click, set, function() return model end, parent
end

describe("Unmounted calendar controller", function()
  it("locks a persisted-but-thrown creation across navigation until resolved", function()
    local dibs, state, options, _, render, find, click, set = scene()
    local writes, calls = 0, 0
    dibs.DebugLogs.entries = {}
    options.onCreateEvent = function()
      calls = calls + 1; writes = writes + 1; error("private creation details")
    end
    render(); click("Punctual sessions"); click("Create session")
    set("Dropdown", "Raid", "i1"); click("Next")
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "180"); set("Dropdown", "Difficulty", "HEROIC")
    local staleInput = find("EditBox", "Start time (HH:MM)")
    click("Next")
    local staleDiscard, staleSave = find("Button", "Discard draft"), find("Button", "Save")
    click("Save")
    assert_equal(1, writes); assert_equal(1, calls)
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    assert_equal("SEASON_CALENDAR_EDITOR_CALLBACK_ERROR", dibs.DebugLogs.entries[1].message)
    click("Calendar"); render(); click("Return to session draft")
    assert_nil(find("Button", "Save")); assert_nil(find("Button", "Discard draft"))
    staleSave.callbacks.OnClick(staleSave, "OnClick")
    staleDiscard.callbacks.OnClick(staleDiscard, "OnClick")
    staleInput.callbacks.OnTextChanged(staleInput, "OnTextChanged", "22:00")
    assert_equal(1, calls); assert_equal("20:30", state.editor.draft.time)
    assert_nil(dibs.SeasonCalendarController.ResolvePending(state, false, "PENDING"))
    assert_not_nil(state.pending)
    assert(dibs.SeasonCalendarController.ResolvePending(state, true))
    staleSave.callbacks.OnClick(staleSave, "OnClick"); assert_equal(1, calls)
    render()
    assert_nil(state.editor); assert_nil(state.pending)
    assert_not_nil(find("Label", "Session saved locally."))
    staleSave.callbacks.OnClick(staleSave, "OnClick"); assert_equal(1, calls)
  end)

  it("locks setup writes and retains names until a definitive outcome", function()
    for _, kind in ipairs({ "group", "instance" }) do
      local dibs, state, options, _, render, find, click, set = scene()
      local calls = 0
      dibs.DebugLogs.entries = {}
      options.onCreateGroup = function() calls = calls + 1; return false, "PENDING" end
      options.onCreateInstance = options.onCreateGroup
      render(); click("Groups and raids")
      set("EditBox", "Group name", "Example group"); set("EditBox", "Raid name", "Example raid")
      local staleGroup = find("Button", "Create group")
      local staleInstance = find("Button", "Create raid")
      click(kind == "group" and "Create group" or "Create raid")
      assert_equal(1, calls)
      assert_equal("SEASON_CALENDAR_CONTROLLER_PENDING", dibs.DebugLogs.entries[1].message)
      click("Calendar"); click("Groups and raids"); render()
      assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
      staleGroup.callbacks.OnClick(staleGroup, "OnClick")
      staleInstance.callbacks.OnClick(staleInstance, "OnClick")
      assert_equal(1, calls); assert_equal("Example group", state.groupName)
      assert_equal("Example raid", state.instanceName)
      assert(dibs.SeasonCalendarController.ResolvePending(state, false, "NOT_COMMITTED")); render()
      assert_equal("Example group", state.groupName); assert_equal("Example raid", state.instanceName)
      staleGroup.callbacks.OnClick(staleGroup, "OnClick"); assert_equal(1, calls)
      click(kind == "group" and "Create group" or "Create raid")
      assert_equal(2, calls)
      assert(dibs.SeasonCalendarController.ResolvePending(state, true)); render()
      assert_equal("", state[kind == "group" and "groupName" or "instanceName"])
    end
  end)

  it("locks a pending edit and persisted-but-thrown cancellation, including stale controls", function()
    for _, kind in ipairs({ "edit", "cancel" }) do
      local dibs, state, options, _, render, find, click, set = scene()
      local calls, writes = 0, 0
      dibs.DebugLogs.entries = {}
      options.onEditEvent = function() calls = calls + 1; return false, "PENDING" end
      options.onCancelEvent = function() calls = calls + 1; writes = writes + 1; error("private cancellation") end
      render(); click("Punctual sessions"); set("Dropdown", "Select a session", "e1")
      local submit
      if kind == "edit" then
        click("Edit selected session"); click("Next"); click("Next"); click("Confirm changes")
        submit = find("Button", "Save"); click("Save")
      else
        click("Cancel selected session"); submit = find("Button", "Confirm cancellation"); click("Confirm cancellation")
      end
      assert_equal(1, calls); assert_equal(kind == "cancel" and 1 or 0, writes)
      assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
      click("Calendar"); click("Punctual sessions"); render()
      assert_nil(find("Button", "Cancel selected session")); assert_nil(find("Button", "Edit selected session"))
      submit.callbacks.OnClick(submit, "OnClick"); assert_equal(1, calls)
      assert_equal(kind == "edit" and "SEASON_CALENDAR_EDITOR_PENDING"
        or "SEASON_CALENDAR_CONTROLLER_CALLBACK_ERROR", dibs.DebugLogs.entries[1].message)
      assert(dibs.SeasonCalendarController.ResolvePending(state, kind == "cancel", "NOT_COMMITTED")); render()
      submit.callbacks.OnClick(submit, "OnClick"); assert_equal(1, calls)
      if kind == "edit" then
        assert_not_nil(state.editor); assert_equal("20:30", state.editor.draft.time)
        assert_not_nil(find("Button", "Confirm changes"))
      else assert_not_nil(find("Label", "Session cancelled locally.")) end
    end
  end)

  it("renders the real French local-only warning and navigation", function()
    local _, state, _, _, render, find, click = scene("frFR")
    render()
    assert_not_nil(find("Label", "Synchronisation de guilde active ; les conflits sont exposés dans les diagnostics, jamais écrasés."))
    assert_not_nil(find("Label", "La modification des series recurrentes et la delegation ne sont pas disponibles ici."))
    assert_not_nil(find("Button", "Calendrier"))
    assert_not_nil(find("Button", "Groupes et raids"))
    assert_not_nil(find("Button", "Seances ponctuelles"))
    click("Groupes et raids")
    assert_equal("setup", state.screen)
    assert_not_nil(find("Label", "Préparer les groupes et les raids"))
    click("Seances ponctuelles")
    assert_equal("events", state.screen)
    assert_not_nil(find("Label", "Jour choisi : 2026-12-01"))
    click("Calendrier")
    assert_equal("calendar", state.screen)
    assert_not_nil(find("Label", "Synchronisation de guilde active ; les conflits sont exposés dans les diagnostics, jamais écrasés."))
  end)

  it("composes the monthly view with explicit navigation, honest local status and localization", function()
    local dibs, state, _, _, render, find, click = scene()
    dibs.L.SEASON_CALENDAR_CONTROLLER_LOCAL_ONLY = "Synthetic local-only"
    local model = render()
    assert_equal(42, #model.cells)
    assert_not_nil(find("Label", "Synthetic local-only"))
    assert_not_nil(find("Label", "Recurring series editing and delegation are not available here."))
    click("Next month"); assert_equal(2027, state.calendar.year)
    click("Groups and raids")
    assert_not_nil(find("Label", "Group and raid creation is unavailable."))
    click("Calendar")
    assert_equal(1, state.calendar.month)
    assert_not_nil(find("Label", "Synthetic local-only"))
  end)

  it("preserves missing, stale, conflicted, unavailable and malformed states without showing empty", function()
    local _, _, options, source, render, find, click = scene()
    local messages = {
      missing = "Calendar data missing.", stale = "Calendar data is stale.",
      conflicted = "Calendar data has unresolved conflicts.", unavailable = "Calendar unavailable.",
    }
    for status, message in pairs(messages) do
      source.status = status
      -- A store in a non-ready state fails the page read the same way; the
      -- two reads are independent mocks here, so the test mirrors the status.
      source.pageStatus = status
      render()
      assert_not_nil(find("Label", message))
      assert_nil(find("Label", "No sessions in this calendar range."))
      click("Punctual sessions")
      assert_not_nil(find("Label", message))
      assert_nil(find("Label", "No punctual sessions on this day."))
      click("Calendar")
    end
    source.pageStatus = nil
    source.status = "ready"
    options.getProjection = function() return { status = "ready", occurrences = { [2] = { date = "2026-12-01" } } } end
    assert_equal("error", render().status)
    assert_not_nil(find("Label", "Calendar could not be displayed."))
    assert_nil(find("Label", "No sessions in this calendar range."))
    click("Punctual sessions")
    assert_not_nil(find("Label", "Calendar could not be displayed."))
  end)

  it("creates groups and instances only on explicit action and displays service failures", function()
    local _, state, options, source, render, find, click, set = scene()
    local calls = {}
    options.onCreateGroup = function(name) calls[#calls + 1] = { "group", name }; return true end
    options.onCreateInstance = function(name) calls[#calls + 1] = { "instance", name }; return nil, "CONFLICT" end
    render(); click("Groups and raids"); click("Create group")
    assert_not_nil(find("Label", "Enter a name of 1 to 80 characters."))
    set("EditBox", "Group name", "Example group")
    source.status = "stale"
    click("Create group")
    assert_equal(0, #calls)
    assert_not_nil(find("Label", "Calendar data is stale."))
    source.status = "ready"; click("Create group")
    assert_equal(1, #calls); assert_equal("Example group", calls[1][2])
    assert_equal("", state.groupName)
    set("EditBox", "Raid name", "Example raid")
    click("Create raid")
    assert_equal(2, #calls); assert_equal("Example raid", calls[2][2])
    assert_equal("Example raid", state.instanceName)
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (CONFLICT)"))
  end)

  it("allows bootstrap creation from missing while refusing other unavailable states", function()
    local _, _, options, source, render, find, click, set = scene()
    local calls = {}
    source.status = "missing"
    options.onCreateGroup = function(name) calls[#calls + 1] = { "group", name }; return true end
    options.onCreateInstance = function(name) calls[#calls + 1] = { "instance", name }; return true end
    options.onCreateEvent = function() error("Unexpected session creation") end
    assert_equal("missing", render().status)
    assert_not_nil(find("Label", "Calendar data missing."))
    assert_nil(find("Label", "No sessions in this calendar range."))
    source.pageStatus = "missing"
    click("Punctual sessions")
    assert_not_nil(find("Label", "Calendar data missing."))
    assert_nil(find("Label", "No punctual sessions on this day."))
    -- Spec-approved bootstrap: session/series creation is an initial-bootstrap
    -- operation on a missing store, exactly like group/instance creation.
    assert_not_nil(find("Button", "Create session"))
    source.pageStatus = nil
    click("Groups and raids")
    set("EditBox", "Group name", "First group")
    set("EditBox", "Raid name", "First raid")
    assert_equal(0, #calls)
    click("Create group"); click("Create raid")
    assert_equal(2, #calls)
    assert_equal("group", calls[1][1]); assert_equal("First group", calls[1][2])
    assert_equal("instance", calls[2][1]); assert_equal("First raid", calls[2][2])
    set("EditBox", "Group name", "Blocked group")
    set("EditBox", "Raid name", "Blocked raid")
    local messages = {
      unavailable = "Calendar unavailable.", stale = "Calendar data is stale.",
      conflicted = "Calendar data has unresolved conflicts.", error = "Calendar could not be displayed.",
    }
    for status, message in pairs(messages) do
      source.status = status
      click("Create group")
      assert_not_nil(find("Label", message))
      click("Create raid")
      assert_not_nil(find("Label", message))
      assert_equal(2, #calls)
      click("Calendar")
      assert_not_nil(find("Label", message))
      assert_nil(find("Label", "No sessions in this calendar range."))
      click("Punctual sessions")
      assert_not_nil(find("Label", message))
      assert_nil(find("Label", "No punctual sessions on this day."))
      assert_nil(find("Button", "Create session"))
      click("Groups and raids")
    end
  end)

  it("preserves a create draft across navigation, saves only after review, and resets on success", function()
    local dibs, state, options, _, render, find, click, set = scene()
    local submitted
    options.onCreateEvent = function(data) submitted = data; return true end
    local function forbidden() error("Unexpected domain access") end
    local boundary = setmetatable({}, { __index = forbidden, __newindex = forbidden })
    dibs.SeasonCalendar, dibs.SeasonalRoster, dibs.Ledger = boundary, boundary, boundary
    dibs.Permissions, dibs.ProtectedActions, dibs.Sync = boundary, boundary, boundary
    render(); click("Punctual sessions"); click("Create session")
    set("Dropdown", "Raid", "i1")
    click("Calendar"); click("Return to session draft")
    assert_equal("g1", state.editor.draft.groupId)
    click("Next")
    set("EditBox", "Start time (HH:MM)", "21:15")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "120")
    set("Dropdown", "Difficulty", "NORMAL")
    click("Next")
    assert_nil(submitted)
    click("Save")
    assert_equal("2026-12-01", submitted.date)
    assert_equal(120, submitted.duration)
    assert_nil(state.editor)
    assert_equal("events", state.screen)
    assert_not_nil(find("Label", "Session saved locally."))
    click("Create session")
    assert_not_nil(state.editor)
  end)

  it("creates a weekly series through the injected callback without losing pending or failed drafts", function()
    local dibs, state, options, source, render, find, click, set = scene()
    local calls, result, submitted = 0, "PENDING"
    local function forbidden() error("Unexpected production service access") end
    local boundary = setmetatable({}, { __index = forbidden, __newindex = forbidden })
    dibs.SeasonCalendar, dibs.SeasonalRoster, dibs.Ledger = boundary, boundary, boundary
    dibs.Permissions, dibs.ProtectedActions, dibs.Sync = boundary, boundary, boundary
    render()
    assert_nil(find("Button", "Create weekly series"))
    options.onCreateSeries = function(data)
      calls = calls + 1; submitted = data
      if result == "OK" then return true end
      return false, result
    end
    render(); click("Create weekly series")
    assert_equal("create-series", state.editor.mode)
    set("Dropdown", "Raid", "i1")
    click("Calendar")
    assert_not_nil(find("Button", "Return to series draft"))
    click("Punctual sessions"); click("Create weekly series")
    assert_not_nil(find("Label", "A weekly series draft already exists. Return to it before starting another."))
    click("Return to series draft"); click("Next")
    set("Dropdown", "Weekday", 2)
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "180")
    set("Dropdown", "Difficulty", "HEROIC")
    click("Next")
    assert_not_nil(find("Label", "Frequency: Weekly"))
    assert_equal(0, calls)
    source.status = "stale"; click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Calendar data is stale."))
    source.status = "ready"; click("Save")
    assert_equal(1, calls)
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    assert_equal("2026-12-01", submitted.startDate)
    assert_equal(2, submitted.weekday); assert_nil(submitted.endDate)
    assert_nil(submitted.frequency); assert_nil(submitted.date)
    assert(dibs.SeasonCalendarController.ResolvePending(state, false, "NOT_COMMITTED")); render()
    result = "CONFLICT"; click("Save")
    assert_equal(2, calls)
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (CONFLICT)"))
    assert_equal("2026-12-01", state.editor.draft.startDate)
    result = "OK"; click("Save")
    assert_equal(3, calls)
    assert_nil(state.editor)
    assert_equal("calendar", state.screen)
    assert_not_nil(find("Label", "Weekly series saved locally."))
  end)

  it("hides series creation when projection is not ready and preserves its draft on back or discard", function()
    local _, state, options, source, render, find, click = scene()
    options.onCreateSeries = function() error("Unexpected series write") end
    source.status = "stale"
    render()
    assert_nil(find("Button", "Create weekly series"))
    source.status = "missing"
    render()
    assert_not_nil(find("Button", "Create weekly series"))
    source.status = "ready"; render(); click("Create weekly series")
    click("Back")
    assert_not_nil(state.editor)
    click("Return to series draft")
    click("Discard series draft")
    assert_not_nil(find("Label", "Discard this unsaved series draft?"))
    click("Keep draft"); assert_not_nil(state.editor)
    click("Discard series draft"); click("Confirm discard")
    assert_nil(state.editor)
    assert_equal("calendar", state.screen)
  end)

  writeDependentIt("passes the composed weekly form through the real local series service", function()
    local dibs, state, options, _, render, find, click, set = scene()
    local oldInGuild, oldGuildInfo = _G.IsInGuild, _G.GetGuildInfo
    local ok, problem = pcall(function()
      local db = { seasonalRoster = { seasons = {
        ["season-1"] = { currentRevision = 1, revisions = { ["1"] = {} } },
      } } }
      _G.IsInGuild = function() return true end
      _G.GetGuildInfo = function() return "Synthetic guild" end
      dibs.GetDB = function() return db end
      dibs.GetGuildKey = function() return "realm:guild" end
      dibs.GetPlayerName = function() return "Gm-Realm" end
      dibs.GetTimestamp = function() return 123 end
      dibs.GetPersistenceStatus = function() return { readOnly = false } end
      dibs.SeasonalRoster = { CheckReady = function() return true end,
        GetSeasonLifecycle = function() return { readOnly = false } end }
      local member = { status = "RESOLVED", memberKey = "gm-realm", displayName = "Gm-Realm", rankIndex = 0 }
      dibs.Identity = { RefreshRoster = function() return true end,
        ResolveRosterMember = function() return member end, GetRosterSnapshot = function() return { member } end }
      dibs.Permissions = { GetGuildRole = function() return "gm" end }
      dibs.DeveloperSandbox = nil
      assert(loadfile("src/modules/SeasonCalendar.lua"))()
      local service = dibs.SeasonCalendar
      local function operation(kind, id, operationId, data)
        return { guildKey = "realm:guild", seasonId = "season-1", entityType = kind,
          entityId = id, expectedRevision = 0, operationId = operationId, data = data }
      end
      assert(service.ApplyLocalOperation(operation("GROUP", "g1", "group-1", { name = "Group one" })))
      assert(service.ApplyLocalOperation(operation("INSTANCE", "i1", "instance-1", { name = "Raid one" })))
      local invocations = 0
      options.onCreateSeries = function(data)
        invocations = invocations + 1
        local result, reason = service.ApplyLocalOperation(operation("SERIES", "series-1", "series-op-1", data))
        return result ~= nil, reason
      end
      render(); click("Create weekly series")
      set("Dropdown", "Raid", "i1"); click("Next")
      set("Dropdown", "Weekday", 2)
      set("EditBox", "Start time (HH:MM)", "20:30")
      set("EditBox", "Time basis (for example server time)", "Server time")
      set("EditBox", "Duration (minutes)", "180")
      set("Dropdown", "Difficulty", "HEROIC")
      click("Next")
      assert_nil(db.seasonCalendar.seasons["season-1"].series)
      click("Save")
      assert_equal(1, invocations)
      assert_nil(state.editor)
      assert_not_nil(find("Label", "Weekly series saved locally."))
      local saved = db.seasonCalendar.seasons["season-1"].series["series-1"]
      assert_equal(1, saved.revision)
      assert_equal(2, saved.data.weekday)
      assert_equal("2026-12-01", saved.data.startDate)
      assert_nil(saved.data.endDate)
      local occurrences = assert(service.ProjectSeriesMonth("season-1", 2026, 12, 1))
      assert_equal("2026-12-01", occurrences[1].date)
      assert_equal("series-1", occurrences[1].seriesId)
    end)
    _G.IsInGuild, _G.GetGuildInfo = oldInGuild, oldGuildInfo
    if not ok then error(problem) end
  end)

  it("edits a moved occurrence only after confirmation and preserves its original identity and revisions", function()
    local _, state, options, _, render, find, click, set = scene()
    local _, detail = recurringAdapter(options)
    local calls, request = 0
    options.onEditOccurrence = function(value) calls = calls + 1; request = value; return true end
    render(); click("Recurring sessions")
    set("Dropdown", "Select a recurring session", 1)
    assert_not_nil(find("Label", "Original occurrence: 2026-11-24"))
    set("Dropdown", "Change scope", "occurrence")
    click("Edit recurring session")
    assert_equal("edit-recurring-occurrence", state.editor.mode)
    assert_nil(find("Dropdown", "Group"))
    assert_not_nil(find("Label", "Group and raid are inherited from the series."))
    click("Next")
    set("EditBox", "Start time (HH:MM)", "22:00")
    click("Next"); click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Confirm these changes before saving."))
    click("Confirm changes")
    detail.occurrenceRevision = 3
    click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "The series or occurrence changed. Select it again."))
    detail.occurrenceRevision = 2
    click("Save")
    assert_equal(1, calls)
    assert_equal("s1", request.seriesId)
    assert_equal("realm:guild", request.guildKey); assert_equal("season-1", request.seasonId)
    assert_equal("2026-11-24", request.originalDate)
    assert_equal(4, request.seriesRevision); assert_equal(2, request.occurrenceRevision)
    assert_equal("present", request.exceptionState)
    assert_equal("2026-12-01", request.data.date); assert_equal("22:00", request.data.time)
    assert_nil(request.data.groupId); assert_nil(request.data.instanceId)
    assert_nil(state.editor)
  end)

  it("requires explicit absence evidence and fails closed for invalid recurring reads", function()
    local _, state, options, _, render, find, click, set = scene()
    local row, detail = recurringAdapter(options)
    options.onEditOccurrence = function() error("Unexpected mutation") end
    row.originalDate, detail.originalDate = "2026-12-01", "2026-12-01"
    detail.occurrence.time, detail.occurrence.duration = detail.series.time, detail.series.duration
    options.getRecurringDetail = function() return detail end
    detail.occurrenceRevision = nil
    render(); click("Recurring sessions")
    set("Dropdown", "Select a recurring session", 1)
    set("Dropdown", "Change scope", "occurrence"); click("Edit recurring session")
    assert_nil(state.editor)
    assert_not_nil(find("Label", "Calendar could not be displayed."))
    detail.occurrenceRevision, detail.exceptionState = 0, "present"
    click("Edit recurring session")
    assert_nil(state.editor)
    detail.exceptionState = "absent"
    click("Edit recurring session")
    assert_not_nil(state.editor)
    assert_equal(0, state.recurringTarget.occurrenceRevision)
  end)

  it("passes future and whole-series scopes intact and preserves conflicts and drafts", function()
    for _, selectedScope in ipairs({ "future", "series" }) do
      local _, state, options, _, render, find, click, set = scene()
      local _, detail = recurringAdapter(options)
      local calls, submitted = 0
      local callback = function(request) calls = calls + 1; submitted = request; return false, "EXCEPTION_CONFLICT" end
      options.onEditFuture, options.onEditSeries = callback, callback
      render(); click("Recurring sessions"); set("Dropdown", "Select a recurring session", 1)
      set("Dropdown", "Change scope", selectedScope); click("Edit recurring session")
      click("Next")
      if selectedScope == "future" then
        assert_not_nil(find("Label", "Split at the original occurrence date: 2026-11-24"))
        assert_nil(find("EditBox", "Start date (YYYY-MM-DD)"))
      end
      click("Next")
      assert_not_nil(find("Label", "Existing exceptions are retained or the service reports a conflict."))
      click("Confirm changes"); click("Save")
      assert_equal(1, calls)
      assert_equal("s1", submitted.seriesId)
      assert_equal("2026-11-24", submitted.originalDate)
      assert_equal(4, submitted.seriesRevision); assert_equal(2, submitted.occurrenceRevision)
      assert_equal("present", submitted.exceptionState)
      assert_equal(selectedScope == "future" and "2026-11-24" or "2026-11-03", submitted.data.startDate)
      assert_not_nil(find("Label", "The action failed. Review the error and try again. (EXCEPTION_CONFLICT)"))
      assert_not_nil(state.editor)
    end
  end)

  it("rechecks series revisions, confirmation and callback availability on recurring edits", function()
    local dibs, state, options, source, render, find, click, set = scene()
    local _, detail = recurringAdapter(options)
    local calls = 0
    options.onEditSeries = function() calls = calls + 1; return false, "PENDING" end
    render(); click("Recurring sessions"); set("Dropdown", "Select a recurring session", 1)
    set("Dropdown", "Change scope", "series"); click("Edit recurring session")
    click("Next"); click("Next"); click("Confirm changes")
    detail.seriesRevision = 5; click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "The series or occurrence changed. Select it again."))
    detail.seriesRevision = 4
    detail.guildKey = "other:guild"; click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "The series or occurrence changed. Select it again."))
    detail.guildKey = "realm:guild"
    detail.seasonId = "season-2"; click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "The series or occurrence changed. Select it again."))
    detail.seasonId = "season-1"
    source.status = "conflicted"; click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Calendar data has unresolved conflicts."))
    source.status = "ready"
    local callback = options.onEditSeries
    options.onEditSeries = nil; click("Save")
    assert_equal(0, calls)
    options.onEditSeries = callback; click("Save")
    assert_equal(1, calls)
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    assert_not_nil(state.editor)
    assert(dibs.SeasonCalendarController.ResolvePending(state, false, "NOT_COMMITTED")); render()
    click("Back")
    set("EditBox", "Start time (HH:MM)", "21:45")
    click("Next"); click("Save")
    assert_equal(1, calls)
    assert_not_nil(find("Label", "Confirm these changes before saving."))
    click("Confirm changes"); click("Save")
    assert_equal(2, calls)
  end)

  it("does not mistake missing recurring pages for empty data or offer unsupported scopes", function()
    local _, _, options, _, render, find, click, set = scene()
    recurringAdapter(options)
    options.onEditOccurrence = function() error("Unexpected mutation") end
    local read = options.getRecurringPage
    options.getRecurringPage = function() return { status = "stale" } end
    render(); click("Recurring sessions")
    assert_not_nil(find("Label", "Calendar data is stale."))
    assert_nil(find("Label", "No recurring sessions on this day."))
    options.getRecurringPage = read; render()
    set("Dropdown", "Select a recurring session", 1)
    local scopes = assert(find("Dropdown", "Change scope")).list
    assert_not_nil(scopes.occurrence); assert_nil(scopes.future); assert_nil(scopes.series)
    assert_nil(find("Button", "Edit recurring session"))
    set("Dropdown", "Change scope", "future")
    assert_nil(find("Button", "Edit recurring session"))
  end)

  it("bounds recurring selections and clears selection when changing pages", function()
    local _, state, options, _, render, find, click, set = scene()
    options.getRecurringPage = function(date, page, size)
      local items = {}
      for i = (page - 1) * size + 1, page * size do
        items[#items + 1] = { seriesId = "s" .. i, originalDate = date, date = date, label = "Series " .. i }
      end
      return { status = "ready", total = 1000, items = items }
    end
    options.getRecurringDetail = function() error("Unexpected detail read") end
    options.onEditSeries = function() error("Unexpected mutation") end
    render(); click("Recurring sessions")
    local choices, count = assert(find("Dropdown", "Select a recurring session")).list, 0
    for _ in pairs(choices) do count = count + 1 end
    assert_equal(10, count)
    set("Dropdown", "Select a recurring session", 1)
    assert_not_nil(find("Dropdown", "Change scope"))
    click("Next")
    assert_equal(2, state.recurringPage)
    assert_nil(state.recurringSelected)
    assert_nil(find("Dropdown", "Change scope"))
    assert_equal("Series 11", assert(find("Dropdown", "Select a recurring session")).list[1])
  end)

  writeDependentIt("maps all confirmed scopes to real local operations without losing an earlier exception", function()
    for _, scope in ipairs({ "occurrence", "future", "series" }) do
      local dibs, state, options, _, render, _, click, set = scene()
      local oldInGuild, oldGuildInfo = _G.IsInGuild, _G.GetGuildInfo
      local ok, problem = pcall(function()
        local db = { seasonalRoster = { seasons = {
          ["season-1"] = { currentRevision = 1, revisions = { ["1"] = {} } },
        } } }
        _G.IsInGuild, _G.GetGuildInfo = function() return true end, function() return "Synthetic guild" end
        dibs.GetDB = function() return db end
        dibs.GetGuildKey = function() return "realm:guild" end
        dibs.GetPlayerName = function() return "Gm-Realm" end
        dibs.GetTimestamp = function() return 123 end
        dibs.GetPersistenceStatus = function() return { readOnly = false } end
        dibs.SeasonalRoster = { CheckReady = function() return true end,
          GetSeasonLifecycle = function() return { readOnly = false } end }
        local member = { status = "RESOLVED", memberKey = "gm-realm", displayName = "Gm-Realm", rankIndex = 0 }
        dibs.Identity = { RefreshRoster = function() return true end,
          ResolveRosterMember = function() return member end, GetRosterSnapshot = function() return { member } end }
        dibs.Permissions = { GetGuildRole = function() return "gm" end }
        dibs.DeveloperSandbox = nil
        assert(loadfile("src/modules/SeasonCalendar.lua"))()
        local service = dibs.SeasonCalendar
        local function operation(kind, id, revision, opId, data)
          return { guildKey = "realm:guild", seasonId = "season-1", entityType = kind,
            entityId = id, expectedRevision = revision, operationId = opId, data = data }
        end
        local function apply(kind, id, revision, opId, data)
          return assert(service.ApplyLocalOperation(operation(kind, id, revision, opId, data)))
        end
        apply("GROUP", "g1", 0, "group-1", { name = "Group one" })
        apply("INSTANCE", "i1", 0, "instance-1", { name = "Raid one" })
        apply("SERIES", "s1", 0, "series-1", { groupId = "g1", instanceId = "i1",
          startDate = "2026-11-03", weekday = 2, time = "20:30", timeBasis = "Server time",
          duration = 180, difficulty = "HEROIC" })
        apply("OCCURRENCE", "s1#2026-11-24", 0, "earlier-exception", {
          seriesId = "s1", seriesRevision = 1, originalDate = "2026-11-24", cancelled = false,
          date = "2026-11-25", time = "21:00", timeBasis = "Server time", duration = 120, difficulty = "NORMAL" })
        options.getRecurringPage = function(date, page, size)
          local year, month = date:match("^(%d%d%d%d)%-(%d%d)%-")
          local occurrences = service.ProjectSeriesMonth("season-1", tonumber(year), tonumber(month), 1)
          if not occurrences then return { status = "error" } end
          local all, items = {}, {}
          for _, occurrence in ipairs(occurrences) do
            if occurrence.date == date then
              all[#all + 1] = { seriesId = occurrence.seriesId, originalDate = occurrence.originalDate,
                date = occurrence.date, label = "Weekly" }
            end
          end
          for index = (page - 1) * size + 1, math.min(page * size, #all) do
            items[#items + 1] = all[index]
          end
          return { status = "ready", total = #all, items = items }
        end
        options.getRecurringDetail = function(seriesId, originalDate)
          local details = service.GetSeriesDetails("season-1", seriesId, originalDate)
          if not details then return { status = "error" } end
          local rule, exception = details.series, details.exception
          local effective = exception and exception.data or rule.data
          return { status = "ready", seriesId = seriesId, originalDate = originalDate,
            guildKey = rule.guildKey, seasonId = rule.seasonId,
            seriesRevision = rule.revision, exceptionState = exception and "present" or "absent",
            occurrenceRevision = exception and exception.revision or 0, series = rule.data,
            occurrence = { groupId = rule.data.groupId, instanceId = rule.data.instanceId,
              date = exception and effective.date or originalDate, time = effective.time,
              timeBasis = effective.timeBasis, duration = effective.duration, difficulty = effective.difficulty } }
        end
        local function commit(request)
          local current = options.getRecurringDetail(request.seriesId, request.originalDate)
          if current.guildKey ~= request.guildKey or current.seasonId ~= request.seasonId
            or current.seriesRevision ~= request.seriesRevision or current.occurrenceRevision ~= request.occurrenceRevision
            or current.exceptionState ~= request.exceptionState then return false, "REVISION_CONFLICT" end
          local kind, id, revision, data
          if scope == "occurrence" then
            kind, id, revision = "OCCURRENCE", request.seriesId .. "#" .. request.originalDate, request.occurrenceRevision
            data = { seriesId = request.seriesId, seriesRevision = request.seriesRevision,
              originalDate = request.originalDate, cancelled = false, date = request.data.date,
              time = request.data.time, timeBasis = request.data.timeBasis,
              duration = request.data.duration, difficulty = request.data.difficulty }
          elseif scope == "future" then
            kind, id, revision = "SERIES_FUTURE", request.seriesId, request.seriesRevision
            data = { cutDate = request.originalDate, successorId = "successor-1", successor = request.data }
          else
            kind, id, revision, data = "SERIES", request.seriesId, request.seriesRevision, request.data
          end
          local result, reason = service.ApplyLocalOperation(operation(kind, id, revision, "edit-op", data))
          return result ~= nil, reason
        end
        local callbackNames = { occurrence = "onEditOccurrence", future = "onEditFuture", series = "onEditSeries" }
        options[callbackNames[scope]] = commit
        if scope == "occurrence" then state.calendar.selectedDate = "2026-11-25" end
        render(); click("Recurring sessions"); set("Dropdown", "Select a recurring session", 1)
        set("Dropdown", "Change scope", scope); click("Edit recurring session")
        click("Next"); set("EditBox", "Start time (HH:MM)", "21:15")
        click("Next"); click("Confirm changes"); click("Save")
        assert_nil(state.editor)
        local season = db.seasonCalendar.seasons["season-1"]
        assert_equal("2026-11-25", season.occurrences["s1#2026-11-24"].data.date)
        if scope == "occurrence" then
          assert_equal(2, season.occurrences["s1#2026-11-24"].revision)
          assert_equal("21:15", season.occurrences["s1#2026-11-24"].data.time)
        elseif scope == "future" then
          assert_equal("2026-12-01", season.series["successor-1"].data.startDate)
          assert_equal("21:15", season.series["successor-1"].data.time)
        else
          assert_equal(2, season.series.s1.revision)
          assert_equal("21:15", season.series.s1.data.time)
        end
      end)
      _G.IsInGuild, _G.GetGuildInfo = oldInGuild, oldGuildInfo
      if not ok then error(problem) end
    end
  end)

  it("requires a fresh revision for edit and retains a failed draft", function()
    local dibs, state, options, source, render, find, click, set = scene()
    local calls = 0
    options.onEditEvent = function(id, revision, data)
      calls = calls + 1
      assert_equal("e1", id); assert_equal(7, revision); assert_equal("20:30", data.time)
      return nil, "CONFLICT"
    end
    render(); click("Punctual sessions")
    set("Dropdown", "Select a session", "e1")
    click("Edit selected session")
    assert_equal(7, state.editTarget.revision)
    click("Next"); click("Next")
    click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Confirm these changes before saving."))
    click("Confirm changes")
    source.rows[1].revision = 8
    click("Save")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "The selected session changed or is no longer available. Select it again."))
    assert_not_nil(state.editor)
    source.rows[1].revision = 7
    click("Save")
    assert_equal(1, calls)
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (CONFLICT)"))
    assert_not_nil(state.editor)
  end)

  it("rechecks the original selected day and page after navigating away from an edit draft", function()
    local _, state, options, source, render, _, click, set = scene()
    local calls = 0
    options.onEditEvent = function(id, revision)
      calls = calls + 1; assert_equal("e1", id); assert_equal(7, revision)
      assert_equal("2026-12-01", source.calls[#source.calls][1])
      return true
    end
    render(); click("Punctual sessions"); set("Dropdown", "Select a session", "e1")
    click("Edit selected session")
    click("Next"); click("Next"); click("Confirm changes")
    click("Calendar"); click("Next month"); click("Return to session draft")
    state.calendar.selectedDate = "2027-01-03"
    click("Save")
    assert_equal(1, calls)
    assert_nil(state.editor)
  end)

  it("keeps a pending create draft and refuses save while its data page is stale", function()
    local dibs, state, options, source, render, find, click, set = scene()
    local count = 0
    options.onCreateEvent = function() count = count + 1; return false, "PENDING" end
    render(); click("Punctual sessions"); click("Create session")
    set("Dropdown", "Raid", "i1"); click("Next")
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "180")
    set("Dropdown", "Difficulty", "HEROIC"); click("Next")
    source.pageStatus = "stale"
    click("Save")
    assert_equal(0, count)
    assert_not_nil(find("Label", "Calendar data is stale."))
    source.pageStatus = nil; click("Save")
    assert_equal(1, count)
    assert_not_nil(state.editor)
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    click("Punctual sessions")
    assert_nil(find("Button", "Create session"))
    assert(dibs.SeasonCalendarController.ResolvePending(state, false, "NOT_COMMITTED")); render()
    click("Punctual sessions"); source.pageStatus = "conflicted"; render()
    assert_nil(find("Button", "Create session"))
    assert_not_nil(find("Label", "Calendar data has unresolved conflicts."))
  end)

  it("cancels only after confirmation, rechecking exact revision and current status", function()
    local _, state, options, source, render, find, click, set = scene()
    local count = 0
    options.onCancelEvent = function(id, revision)
      count = count + 1; assert_equal("e1", id); assert_equal(7, revision)
      return true
    end
    render(); click("Punctual sessions"); set("Dropdown", "Select a session", "e1")
    click("Cancel selected session")
    assert_equal(0, count)
    local staleConfirm = find("Button", "Confirm cancellation")
    click("Keep session")
    staleConfirm.callbacks.OnClick(staleConfirm, "OnClick")
    assert_equal(0, count)
    click("Cancel selected session")
    source.status = "stale"; click("Confirm cancellation")
    assert_equal(0, count); assert_not_nil(find("Label", "Calendar data is stale."))
    source.status = "ready"; render()
    click("Cancel selected session")
    source.rows[1].revision = 8; click("Confirm cancellation")
    assert_equal(0, count)
    assert_not_nil(find("Label", "The selected session changed or is no longer available. Select it again."))
    source.rows[1].revision = 7; render()
    set("Dropdown", "Select a session", "e1")
    click("Cancel selected session"); click("Confirm cancellation")
    assert_equal(1, count)
    assert_equal(1, state.eventPage)
    assert_not_nil(find("Label", "Session cancelled locally."))
  end)

  it("allows explicit draft discard but not an accidental replacement", function()
    local _, state, options, _, render, find, click = scene()
    options.onCreateEvent = function() error("Unexpected save") end
    render(); click("Punctual sessions"); click("Create session")
    click("Punctual sessions"); click("Create session")
    assert_not_nil(find("Label", "A session draft already exists. Return to it before starting another."))
    click("Return to session draft"); click("Discard draft")
    click("Keep draft"); assert_not_nil(state.editor)
    click("Discard draft"); click("Confirm discard")
    assert_nil(state.editor)
    assert_equal("events", state.screen)
  end)

  it("bounds selection to ten records and rejects incomplete or non-ready pages", function()
    local _, _, options, source, render, find, click, set, current = scene()
    source.rows = {}
    for i = 1, 1000 do source.rows[i] = event("e" .. i, 1) end
    options.onEditEvent = function() error("Unexpected edit") end
    render(); click("Punctual sessions")
    assert_equal(1000, current().total)
    local dropdown = assert(find("Dropdown", "Select a session"))
    local count = 0
    for _ in pairs(dropdown.list) do count = count + 1 end
    assert_equal(10, count)
    assert_equal(10, source.calls[#source.calls][3])
    set("Dropdown", "Select a session", "e1")
    assert_not_nil(find("Button", "Edit selected session"))
    click("Next")
    assert_equal(2, source.calls[#source.calls][2])
    assert_nil(find("Button", "Edit selected session"))
    set("Dropdown", "Select a session", "e11")
    assert_not_nil(find("Button", "Edit selected session"))
    click("Previous")
    source.pageStatus = "conflicted"; render()
    assert_not_nil(find("Label", "Calendar data has unresolved conflicts."))
    assert_nil(find("Label", "No punctual sessions on this day."))
    assert_nil(find("Button", "Edit selected session"))
    source.pageStatus = nil
    options.getEventPage = function() return { status = "ready", total = 2, events = { event("e1", 1) } } end
    render()
    assert_not_nil(find("Label", "Calendar could not be displayed."))
    assert_nil(find("Label", "No punctual sessions on this day."))
  end)

  -- FR-085: direct-manipulation creation entries. The empty-day click opens
  -- the kind-choice popup; the popup itself performs no write and only the
  -- chosen kind preselects the wizard draft.
  local function captureWindows(dibs)
    local created = {}
    local original = dibs.AceGUI.CreateWindow
    dibs.AceGUI.CreateWindow = function(...)
      local shell = original(...)
      created[#created + 1] = shell
      return shell
    end
    return created, function() dibs.AceGUI.CreateWindow = original end
  end

  local function findIn(root, kind, value)
    for _, child in ipairs(root.children or {}) do
      if child.kind == kind and type(child.text) == "string" and child.text:find(value, 1, true) then return child end
      if child.kind == kind and type(child.label) == "string" and child.label:find(value, 1, true) then return child end
      local found = findIn(child, kind, value)
      if found then return found end
    end
  end

  it("opens the kind-choice popup when an officer clicks an empty month day", function()
    local dibs, state, options, _, render, _, click = scene()
    options.onCreateEvent = function() error("popup must not write") end
    render()
    local created, restore = captureWindows(dibs)
    click("15")
    restore()
    assert_equal(1, #created)
    local window = created[1].window
    -- Regression: CreateWindow hides every window at creation; a popup the
    -- user never sees is the exact in-game defect this suite must catch.
    assert(window.frame:IsShown(), "creation popup must be visible")
    assert_not_nil(findIn(window, "Label", "What do you want to schedule"))
    assert_not_nil(findIn(window, "Button", "Raid session"))
    assert_not_nil(findIn(window, "Button", "Guild event"))
    assert_nil(state.editor)
  end)

  it("preselects the guild kind and prefills the date when the choice resolves", function()
    local dibs, state, options, _, render, _, click = scene()
    options.onCreateEvent = function() error("popup must not write") end
    render()
    local created, restore = captureWindows(dibs)
    click("15")
    local window = created[1].window
    local guild = assert(findIn(window, "Button", "Guild event"))
    guild.callbacks.OnClick(guild, "OnClick")
    restore()
    assert_equal("editor", state.screen)
    assert_equal("GUILD", state.editor.draft.kind)
    assert_equal("2026-12-15", state.editor.draft.date)
    -- Regression: the wizard window must be shown, never just created.
    assert(state.editorPopup and state.editorPopup.shell.window.frame:IsShown(),
      "wizard window must be visible while editing")
  end)

  it("keeps the raid choice kindless so raid data keeps the legacy shape", function()
    local dibs, state, options, _, render, _, click = scene()
    options.onCreateEvent = function() error("popup must not write") end
    render()
    local created, restore = captureWindows(dibs)
    click("15")
    local window = created[1].window
    local raid = assert(findIn(window, "Button", "Raid session"))
    raid.callbacks.OnClick(raid, "OnClick")
    restore()
    assert_equal("editor", state.screen)
    assert_nil(state.editor.draft.kind)
    assert_equal("2026-12-15", state.editor.draft.date)
  end)

  it("opens no creation popup on a busy day or a read-only surface", function()
    local dibs, state, options, _, render, _, click, _, _, parent = scene()
    options.onCreateEvent = function() error("popup must not write") end
    options.getProjection = function()
      return { status = "ready", timeBasis = "Server time", occurrences = {
        { date = "2026-12-15", timeLabel = "20:30", groupLabel = "Group one",
          instanceLabel = "Raid one", difficultyLabel = "Heroic" },
      } }
    end
    render()
    local created, restore = captureWindows(dibs)
    local function clickPrefix(prefix)
      local function walk(root)
        for _, child in ipairs(root.children or {}) do
          if child.kind == "Button" and type(child.text) == "string"
            and child.text:sub(1, #prefix) == prefix then
            child.callbacks.OnClick(child, "OnClick")
            return true
          end
          if walk(child) then return true end
        end
      end
      assert(walk(parent), "no day button starting with " .. prefix)
    end
    clickPrefix("15")
    assert_equal(0, #created)
    -- A read-only surface never offers creation, even on an empty day.
    options.onCreateEvent = nil
    options.getProjection = function()
      return { status = "ready", timeBasis = "Server time", occurrences = {} }
    end
    render()
    -- 15 is now the selected day (its caption is bracketed); any other empty
    -- day proves the read-only surface never opens the creation popup.
    click("16")
    restore()
    assert_equal(0, #created)
  end)

  it("keeps the creation popup out of unreadable projection states", function()
    local dibs, state, options, _, render, _, click = scene()
    options.onCreateEvent = function() error("popup must not write") end
    options.getProjection = function() return { status = "conflicted" } end
    render()
    local created, restore = captureWindows(dibs)
    click("15")
    restore()
    assert_equal(0, #created)
    assert_nil(state.editor)
  end)
end)
