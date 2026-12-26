local loader = require("helpers.load_addon")

local function scene(mode, initial, locale)
  local _, dibs = loader.load({ withAce3 = true, wow = { locale = locale } })
  assert(loadfile("src/modules/RaidCalendar.lua"))()
  assert(loadfile("src/ui/SeasonCalendarEditor.lua"))()
  local ui = dibs.AceGUI
  local shell = ui.CreateWindow("Synthetic editor", 900, 850)
  local parent = ui.Create(shell, "SimpleGroup", shell.window)
  parent:SetLayout("List")
  local state = mode == "create-series" and assert(dibs.SeasonCalendarEditor.NewSeriesState(initial))
    or assert(dibs.SeasonCalendarEditor.NewState(mode or "create", initial))
  local options = {
    groups = { g1 = "Group one", g2 = "Group two" },
    instances = { i1 = "Raid one" },
    onSave = function() error("Unexpected save") end,
    onBack = function() end,
  }
  local function render()
    parent:ReleaseChildren()
    assert(dibs.SeasonCalendarEditor.Render(shell, parent, state, options))
  end
  options.onRefresh = render
  local function find(kind, value, root)
    for _, child in ipairs((root or parent).children or {}) do
      if child.kind == kind and (child.text == value or child.label == value) then return child end
      local found = find(kind, value, child)
      if found then return found end
    end
  end
  local function click(value)
    local control = assert(find("Button", value), value)
    control.callbacks.OnClick(control, "OnClick")
  end
  local function set(kind, label, value)
    local control = assert(find(kind, label), label)
    local event = kind == "Dropdown" and "OnValueChanged" or "OnTextChanged"
    control.callbacks[event](control, event, value)
  end
  return dibs, state, options, render, find, click, set
end

local function valid()
  return { groupId = "g1", instanceId = "i1", date = "2026-12-01",
    time = "20:30", timeBasis = "Server time", duration = 180, difficulty = "HEROIC" }
end

describe("Unmounted punctual calendar editor", function()
  it("renders the guided steps and validation in French", function()
    local _, state, _, render, find, click = scene("create", nil, "frFR")
    render()
    assert_not_nil(find("Label", "Étape 1 sur 3 : choisir le raid"))
    click("Suivant")
    assert_not_nil(find("Label", "Choisissez un groupe."))
    state.draft.groupId, state.draft.instanceId = "g1", "i1"
    click("Suivant")
    assert_not_nil(find("Label", "Etape 2 sur 3 : choisir l'horaire"))
    assert_not_nil(find("EditBox", "Date (AAAA-MM-JJ)"))
  end)

  it("guides creation, retains a draft on back and sends a fresh event only on save", function()
    local initial = { date = "2026-12-01", secret = "ignored" }
    local dibs, state, options, render, find, click, set = scene("create", initial)
    local saves, submitted, back = 0
    options.onSave = function(event)
      saves = saves + 1; submitted = event; event.timeBasis = "callback mutation"; return true
    end
    options.onBack = function(value) back = value end
    local function forbidden() error("Unexpected domain access") end
    local boundary = setmetatable({}, { __index = forbidden, __newindex = forbidden })
    dibs.SeasonCalendar, dibs.SeasonalRoster, dibs.Ledger = boundary, boundary, boundary
    dibs.ProtectedActions, dibs.Permissions, dibs.Sync = boundary, boundary, boundary
    render()
    assert_not_nil(find("Label", "Step 1 of 3: Choose the raid"))
    click("Next")
    assert_not_nil(find("Label", "Choose a group."))
    set("Dropdown", "Group", "g1")
    click("Next")
    assert_not_nil(find("Label", "Choose a raid."))
    set("Dropdown", "Raid", "i1")
    click("Next")
    assert_equal(2, state.step)
    click("Back"); click("Back")
    assert_equal(state, back)
    assert_equal("g1", state.draft.groupId)
    assert_equal("i1", state.draft.instanceId)
    assert_equal("2026-12-01", state.draft.date)
    render(); click("Next")
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "180")
    set("Dropdown", "Difficulty", "HEROIC")
    assert_equal(0, saves)
    click("Next")
    assert_not_nil(find("Label", "Group: Group one"))
    assert_not_nil(find("Label", "Difficulty: Heroic"))
    assert_not_nil(find("Label", "Nothing is saved until you select Save."))
    assert_equal(0, saves)
    click("Save")
    assert_equal(1, saves)
    assert_equal("g1", submitted.groupId); assert_equal("i1", submitted.instanceId)
    assert_equal(180, submitted.duration); assert_equal("HEROIC", submitted.difficulty)
    assert_nil(submitted.secret)
    assert_equal("Server time", state.draft.timeBasis)
    assert_nil(initial.groupId)
    assert_not_nil(find("Label", "Session saved."))
  end)

  it("validates civil date, time, time basis, duration and difficulty without writes", function()
    local _, state, options, render, find, click = scene("create", valid())
    local calls = 0
    options.onSave = function() calls = calls + 1; return true end
    render(); click("Next")
    local cases = {
      { "date", "2026-02-29", "Enter a valid date (YYYY-MM-DD)." },
      { "time", "24:00", "Enter a valid time (HH:MM)." },
      { "timeBasis", "  ", "Enter the time basis, for example server time." },
      { "timeBasis", "Server\nTime", "Enter the time basis, for example server time." },
      { "duration", "0", "Enter a duration from 1 to 1440 minutes." },
      { "duration", "1441", "Enter a duration from 1 to 1440 minutes." },
      { "duration", "1.5", "Enter a duration from 1 to 1440 minutes." },
      { "difficulty", "UNKNOWN", "Choose a difficulty." },
    }
    for _, case in ipairs(cases) do
      local old = state.draft[case[1]]
      state.draft[case[1]] = case[2]
      click("Next")
      assert_equal(2, state.step)
      assert_not_nil(find("Label", case[3]))
      state.draft[case[1]] = old
      render()
    end
    assert_equal(0, calls)
    state.draft.date = "2028-02-29"
    state.draft.duration = "1440"
    click("Next"); click("Save")
    assert_equal(1, calls)
  end)

  it("rechecks removed choices and schedule before calling the service", function()
    local _, state, options, render, find, click = scene("edit", valid())
    local calls = 0
    options.onSave = function() calls = calls + 1; return true end
    render(); click("Next"); click("Next")
    options.groups.g1 = nil
    click("Save")
    assert_equal(1, state.step)
    assert_not_nil(find("Label", "Choose a group."))
    options.groups.g1 = "Group one"
    click("Next"); click("Next")
    state.draft.time = "bad"
    click("Save")
    assert_equal(2, state.step)
    assert_not_nil(find("Label", "Enter a valid time (HH:MM)."))
    assert_equal(0, calls)
  end)

  it("shows failed, pending and thrown service outcomes without exposing exception content", function()
    local dibs, state, options, render, find, click = scene("edit", valid())
    dibs.DebugLogs.entries = {}
    render(); click("Next"); click("Next")
    options.onSave = function() return nil, "REVISION_CONFLICT" end
    click("Save")
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (REVISION_CONFLICT)"))
    assert_equal("20:30", state.draft.time)
    options.onSave = function() return false, "PENDING" end
    click("Save")
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    assert(dibs.SeasonCalendarEditor.ResolvePending(state, false, "NOT_COMMITTED"))
    render()
    options.onSave = function() error("PRIVATE synthetic exception") end
    click("Save")
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    assert_nil(find("Label", "Session saved."))
    assert_equal("SEASON_CALENDAR_EDITOR_PENDING", dibs.DebugLogs.entries[1].message)
    assert_equal("SEASON_CALENDAR_EDITOR_CALLBACK_ERROR", dibs.DebugLogs.entries[2].message)
  end)

  it("offers deletion only for edits with a callback and requires fresh confirmation", function()
    local _, state, options, render, find, click = scene("edit", valid())
    local deletes = 0
    render()
    assert_nil(find("Button", "Delete session"))
    options.onDelete = function() deletes = deletes + 1; return nil, "UNSUPPORTED" end
    render(); click("Delete session")
    local staleConfirm = find("Button", "Confirm deletion")
    assert_not_nil(find("Label", "Delete this session? This action may be irreversible."))
    assert_equal(0, deletes)
    click("Cancel deletion")
    staleConfirm.callbacks.OnClick(staleConfirm, "OnClick")
    assert_equal(0, deletes)
    click("Delete session"); click("Confirm deletion")
    assert_equal(1, deletes)
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (UNSUPPORTED)"))
    options.onDelete = function() deletes = deletes + 1; return true end
    click("Confirm deletion")
    assert_equal(2, deletes)
    assert_false(state.confirmDelete)
    assert_not_nil(find("Label", "Session deleted."))
    local _, _, createOptions, createRender, createFind = scene("create", valid())
    createOptions.onDelete = function() error("Unexpected deletion") end
    createRender()
    assert_nil(createFind("Button", "Delete session"))
  end)

  it("uses localized strings with English fallback and never mutates the source record", function()
    local initial = valid()
    local dibs, state, _, render, find, click = scene("edit", initial)
    dibs.L.SEASON_CALENDAR_EDITOR_EDIT = "Synthetic translation"
    dibs.L.SEASON_CALENDAR_EDITOR_NEXT = "Synthetic next"
    render()
    assert_not_nil(find("Label", "Synthetic translation"))
    assert_not_nil(find("Button", "Synthetic next"))
    click("Synthetic next")
    state.draft.time = "21:45"
    assert_equal("20:30", initial.time)
    assert_not_nil(find("Label", "Step 2 of 3: Set the schedule"))
    assert_nil(dibs.SeasonCalendarEditor.NewState("series", initial))
  end)

  it("reports missing choices and requires a back callback", function()
    local dibs, state, options, render, find, click = scene("create")
    options.groups, options.instances = {}, {}
    render()
    assert_not_nil(find("Label", "No raids are available yet. Create one below."))
    click("Next")
    assert_equal(1, state.step)
    options.onBack = nil
    local result, reason = dibs.SeasonCalendarEditor.Render({}, {}, state, options)
    assert_nil(result)
    assert_equal("invalid-parameters", reason)
  end)

  it("validates and summarizes a weekly series with an optional inclusive end date", function()
    local initial = { groupId = "g1", instanceId = "i1", startDate = "2026-12-01",
      time = "20:30", timeBasis = "Server time", duration = 180, difficulty = "HEROIC" }
    local _, state, options, render, find, click, set = scene("create-series", initial)
    local calls, submitted = 0
    options.onSave = function(data) calls = calls + 1; submitted = data; return true end
    render(); click("Next")
    local cases = {
      { "startDate", "2026-02-29", "Enter a valid series start date (YYYY-MM-DD)." },
      { "endDate", "2026-02-29", "Enter a valid end date or leave it blank." },
      { "endDate", "2026-11-30", "The end date must not be before the start date." },
      { "weekday", 0, "Choose a weekday for the weekly series." },
      { "weekday", 8, "Choose a weekday for the weekly series." },
      { "weekday", 2.5, "Choose a weekday for the weekly series." },
      { "time", "24:00", "Enter a valid time (HH:MM)." },
      { "timeBasis", "", "Enter the time basis, for example server time." },
      { "duration", 0, "Enter a duration from 1 to 1440 minutes." },
      { "difficulty", "UNKNOWN", "Choose a difficulty." },
    }
    state.draft.weekday = 2
    for _, case in ipairs(cases) do
      local old = state.draft[case[1]]
      state.draft[case[1]] = case[2]
      click("Next")
      assert_equal(2, state.step)
      assert_not_nil(find("Label", case[3]))
      state.draft[case[1]] = old
      render()
    end
    set("Dropdown", "Weekday", 7)
    set("EditBox", "End date (YYYY-MM-DD, optional)", "2027-01-31")
    click("Next")
    assert_not_nil(find("Label", "Frequency: Weekly"))
    assert_not_nil(find("Label", "Weekday: Sunday"))
    assert_not_nil(find("Label", "End date (YYYY-MM-DD, optional): 2027-01-31"))
    assert_equal(0, calls)
    click("Save")
    assert_equal(1, calls)
    assert_equal("2026-12-01", submitted.startDate)
    assert_equal("2027-01-31", submitted.endDate)
    assert_equal(7, submitted.weekday)
    assert_nil(submitted.date); assert_nil(submitted.frequency)
    assert_equal(180, submitted.duration)
    assert_nil(initial.weekday)
  end)

  it("uses localized weekday names and rechecks series group and instance before saving", function()
    local dibs, state, options, render, find, click = scene("create-series", {
      groupId = "g1", instanceId = "i1", startDate = "2026-12-01", weekday = 1,
      time = "20:30", timeBasis = "Server time", duration = 180, difficulty = "HEROIC" }, "frFR")
    local calls = 0
    options.onSave = function() calls = calls + 1; return true end
    render(); click("Suivant"); click("Suivant")
    assert_not_nil(find("Label", "Jour de la semaine: Lundi"))
    options.instances.i1 = nil
    click("Enregistrer")
    assert_equal(1, state.step)
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Choisissez un raid."))
  end)

  it("preserves weekly drafts on failures and sends blank end dates as nil", function()
    local dibs, state, options, render, find, click = scene("create-series", {
      groupId = "g1", instanceId = "i1", startDate = "2028-02-29", endDate = "", weekday = 1,
      time = "20:30", timeBasis = "Server time", duration = "120", difficulty = "NORMAL" })
    local submitted
    options.onSave = function(data) submitted = data; return false, "PENDING" end
    render(); click("Next"); click("Next")
    assert_not_nil(find("Label", "End date (YYYY-MM-DD, optional): No end date"))
    click("Save")
    assert_nil(submitted.endDate)
    assert_equal(120, submitted.duration)
    assert_equal("", state.draft.endDate)
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    assert(dibs.SeasonCalendarEditor.ResolvePending(state, false, "NOT_COMMITTED")); render()
    options.onSave = function() return false, "CONFLICT" end
    click("Save")
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (CONFLICT)"))
    assert_equal("2028-02-29", state.draft.startDate)
    options.onSave = function() error("PRIVATE synthetic series error") end
    click("Save")
    assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
    assert_equal(1, state.draft.weekday)
  end)

  it("locks a persisted-but-thrown save and a pending deletion until definitive resolution", function()
    for _, action in ipairs({ "save", "delete" }) do
      local dibs, state, options, render, find, click = scene("edit", valid())
      local writes, calls = 0, 0
      dibs.DebugLogs.entries = {}
      local callback = function()
        calls = calls + 1
        if action == "save" then writes = writes + 1; error("private details") end
        return false, "PENDING"
      end
      options.onSave, options.onDelete = callback, callback
      render()
      local submit, staleEdit
      if action == "save" then
        staleEdit = find("Dropdown", "Group")
        click("Next"); click("Next")
        submit = find("Button", "Save")
      else
        click("Delete session"); submit = find("Button", "Confirm deletion")
      end
      submit.callbacks.OnClick(submit, "OnClick")
      assert_equal(1, calls)
      assert_equal(action == "save" and 1 or 0, writes)
      assert_not_nil(find("Label", "The outcome is unknown; resolve it before making further changes."))
      assert_nil(find("Button", "Save")); assert_nil(find("Button", "Confirm deletion"))
      render()
      submit.callbacks.OnClick(submit, "OnClick")
      if staleEdit then staleEdit.callbacks.OnValueChanged(staleEdit, "OnValueChanged", "g2") end
      assert_equal(1, calls); assert_equal("g1", state.draft.groupId)
      assert_nil(dibs.SeasonCalendarEditor.ResolvePending(state, false, "PENDING"))
      assert_not_nil(state.pending)
      assert(dibs.SeasonCalendarEditor.ResolvePending(state, action == "save", "NOT_COMMITTED"))
      submit.callbacks.OnClick(submit, "OnClick")
      assert_equal(1, calls)
      render()
      assert_nil(state.pending)
      if action == "save" then assert_not_nil(find("Label", "Session saved."))
      else assert_not_nil(find("Label", "The action failed. Review the error and try again. (NOT_COMMITTED)")) end
      assert_equal(action == "save" and "SEASON_CALENDAR_EDITOR_CALLBACK_ERROR"
        or "SEASON_CALENDAR_EDITOR_PENDING", dibs.DebugLogs.entries[1].message)
    end
  end)

  it("offers the kind choice at creation and saves a guild-shaped event", function()
    local _, state, options, render, find, click, set = scene("create", { date = "2026-12-01" })
    local submitted
    options.onSave = function(event) submitted = event; return true end
    render()
    assert_not_nil(find("Dropdown", "Event type"))
    assert_not_nil(find("Dropdown", "Raid"))
    set("Dropdown", "Event type", "GUILD")
    -- The kind switch re-renders: raid references give way to title/description.
    assert_nil(find("Dropdown", "Raid"))
    assert_not_nil(find("EditBox", "Title"))
    assert_not_nil(find("EditBox", "Description (optional)"))
    click("Next")
    assert_not_nil(find("Label", "Enter a title of 1 to 120 characters."))
    set("EditBox", "Title", "Crafting night")
    set("EditBox", "Description (optional)", "Bring your professions.")
    click("Next")
    assert_nil(find("Dropdown", "Difficulty"))
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "120")
    click("Next")
    assert_not_nil(find("Label", "Title: Crafting night"))
    click("Save")
    assert_not_nil(submitted)
    assert_equal("GUILD", submitted.kind)
    assert_equal("Crafting night", submitted.title)
    assert_equal("Bring your professions.", submitted.description)
    assert_equal("2026-12-01", submitted.date)
    assert_equal(120, submitted.duration)
    assert_nil(submitted.groupId)
    assert_nil(submitted.instanceId)
    assert_nil(submitted.difficulty)
  end)

  it("keeps the raid wire shape byte-identical without any kind key", function()
    local _, state, options, render, find, click, set = scene("create", { date = "2026-12-01" })
    local submitted
    options.onSave = function(event) submitted = event; return true end
    render()
    set("Dropdown", "Group", "g1")
    set("Dropdown", "Raid", "i1")
    click("Next")
    set("EditBox", "Start time (HH:MM)", "20:30")
    set("EditBox", "Time basis (for example server time)", "Server time")
    set("EditBox", "Duration (minutes)", "180")
    set("Dropdown", "Difficulty", "HEROIC")
    click("Next"); click("Save")
    assert_not_nil(submitted)
    assert_nil(submitted.kind)
    assert_nil(submitted.title)
    assert_nil(submitted.description)
    assert_equal("g1", submitted.groupId)
    assert_equal("HEROIC", submitted.difficulty)
  end)

  it("never offers the kind choice in edit mode", function()
    local initial = { kind = "GUILD", title = "PvP evening", date = "2026-12-01",
      time = "20:30", timeBasis = "Server time", duration = 90 }
    local _, state, options, render, find, click, set = scene("edit", initial)
    options.onSave = function() return true end
    render()
    assert_nil(find("Dropdown", "Event type"))
    assert_not_nil(find("EditBox", "Title"))
    -- The guild title is immutable-proof: editing preserves it through save.
    click("Next")
    assert_nil(find("Dropdown", "Difficulty"))
    click("Next")
    assert_not_nil(find("Label", "Title: PvP evening"))
  end)
end)
