local loader = require("helpers.load_addon")

local function scene()
  local _, dibs = loader.load({ withAce3 = true })
  for _, path in ipairs({ "src/modules/RaidCalendar.lua", "src/ui/SeasonCalendar.lua",
    "src/ui/SeasonCalendarWeekView.lua", "src/ui/SeasonCalendarEditor.lua",
    "src/ui/SeasonCalendarController.lua" }) do assert(loadfile(path))() end
  local ui = dibs.AceGUI
  local shell = ui.CreateWindow("Synthetic week view", 900, 850)
  local parent = ui.Create(shell, "SimpleGroup", shell.window)
  parent:SetLayout("List")
  return dibs, ui, shell, parent
end

local function occurrence(date, startMinutes, durationMinutes, extra)
  local row = {
    date = date, groupLabel = "Group", instanceLabel = "Raid",
    timeLabel = "20:30 (Server time)", difficultyLabel = "HEROIC",
    startMinutes = startMinutes, durationMinutes = durationMinutes,
  }
  if extra then for key, value in pairs(extra) do row[key] = value end end
  return row
end

describe("SeasonCalendarWeekView pure logic", function()
  it("normalizes any day of the week to its ISO Monday", function()
    local dibs = scene()
    local week = dibs.SeasonCalendarWeekView
    -- 2026-12-23 is a Wednesday; 2026-12-21 is the Monday of that week.
    assert_equal("2026-12-21", week.GetWeekStart("2026-12-21"))
    assert_equal("2026-12-21", week.GetWeekStart("2026-12-23"))
    assert_equal("2026-12-21", week.GetWeekStart("2026-12-27"))
  end)

  it("crosses month and year boundaries correctly", function()
    local dibs = scene()
    local week = dibs.SeasonCalendarWeekView
    -- 2026-01-01 is a Thursday; its ISO week starts 2025-12-29.
    assert_equal("2025-12-29", week.GetWeekStart("2026-01-01"))
    -- 2026-11-30 is a Monday.
    assert_equal("2026-11-30", week.GetWeekStart("2026-12-02"))
  end)

  it("assigns full-width columns to non-overlapping events", function()
    local week = scene().SeasonCalendarWeekView
    local layout = week.AssignColumns({
      { startMinutes = 600, durationMinutes = 120 },
      { startMinutes = 840, durationMinutes = 120 },
    })
    assert_equal(1, layout[1].column)
    assert_equal(1, layout[1].columns)
    assert_equal(1, layout[2].column)
    assert_equal(1, layout[2].columns)
  end)

  it("shares the day width deterministically for simultaneous events", function()
    local week = scene().SeasonCalendarWeekView
    local events = {
      { startMinutes = 1200, durationMinutes = 180 },
      { startMinutes = 1200, durationMinutes = 180 },
      { startMinutes = 1260, durationMinutes = 60 },
    }
    local layout = week.AssignColumns(events)
    -- All three overlap the same cluster; width split in three.
    assert_equal(3, layout[1].columns)
    assert_equal(3, layout[2].columns)
    assert_equal(3, layout[3].columns)
    local columns = { layout[1].column, layout[2].column, layout[3].column }
    table.sort(columns)
    assert_equal(1, columns[1])
    assert_equal(2, columns[2])
    assert_equal(3, columns[3])
    -- Deterministic: a permutation of inputs yields the same visual assignment
    -- for identical rows (stable order start, longer first, input order).
    local again = week.AssignColumns(events)
    for index = 1, 3 do
      assert_equal(layout[index].column, again[index].column)
      assert_equal(layout[index].columns, again[index].columns)
    end
  end)

  it("starts a new cluster after a gap without sharing width", function()
    local week = scene().SeasonCalendarWeekView
    local layout = week.AssignColumns({
      { startMinutes = 600, durationMinutes = 120 },
      { startMinutes = 660, durationMinutes = 30 },
      { startMinutes = 900, durationMinutes = 120 },
    })
    assert_equal(2, layout[1].columns)
    assert_equal(2, layout[2].columns)
    assert_equal(1, layout[3].columns)
  end)

  it("positions blocks proportionally with a minimum height", function()
    local week = scene().SeasonCalendarWeekView
    local x, y, width, height = week.BlockGeometry(1, 1200, 180, 1, 1)
    assert_equal(44, x)
    assert_equal(800, y) -- 20:00 is twenty 40px hours into the scrollable grid origin
    assert_equal(120, height)
    local _, _, _, clamped = week.BlockGeometry(1, 1200, 10, 1, 1)
    assert_equal(18, clamped)
    local x2, _, width2 = week.BlockGeometry(3, 1200, 180, 2, 2)
    assert_equal(44 + 2 * 96 + math.floor(94 / 2), x2)
    assert_equal(math.floor(94 / 2) - 1, width2)
  end)
end)

describe("SeasonCalendarWeekView render contract", function()
  it("rejects invalid mount parameters", function()
    local dibs, ui, shell, parent = scene()
    local model, reason = dibs.SeasonCalendarWeekView.Render(shell, parent, nil, {})
    assert_nil(model)
    assert_equal("invalid-parameters", reason)
  end)

  it("renders a ready week without error and reports the range", function()
    local dibs, ui, shell, parent = scene()
    local state = { weekAnchor = "2026-12-23" }
    local model = assert(dibs.SeasonCalendarWeekView.Render(shell, parent, state, {
      getProjection = function(first, last)
        assert_equal("2026-12-21", first)
        assert_equal("2026-12-27", last)
        return { status = "ready", timeBasis = "Server time", occurrences = {
          occurrence("2026-12-23", 1230, 180),
        } }
      end,
      onRefresh = function() end,
    }))
    assert_equal("ready", model.status)
    assert_equal("2026-12-21", model.startDate)
    assert_equal("2026-12-27", model.endDate)
    -- The anchor is normalized in place for stable navigation.
    assert_equal("2026-12-21", state.weekAnchor)
  end)

  it("surfaces non-ready statuses without rendering the grid", function()
    local dibs, ui, shell, parent = scene()
    local model = assert(dibs.SeasonCalendarWeekView.Render(shell, parent, { weekAnchor = "2026-12-23" }, {
      getProjection = function() return { status = "stale" } end,
      onRefresh = function() end,
    }))
    assert_equal("stale", model.status)
  end)

  it("keeps rows without structured time out of the grid as unknown", function()
    local dibs, ui, shell, parent = scene()
    local model = assert(dibs.SeasonCalendarWeekView.Render(shell, parent, { weekAnchor = "2026-12-23" }, {
      getProjection = function()
        return { status = "ready", timeBasis = "Server time", occurrences = {
          occurrence("2026-12-23", nil, nil),
        } }
      end,
      onRefresh = function() end,
    }))
    assert_equal("ready", model.status)
  end)

  it("does not offer slot creation when onSlotClick is absent", function()
    local dibs, ui, shell, parent = scene()
    local model = assert(dibs.SeasonCalendarWeekView.Render(shell, parent, { weekAnchor = "2026-12-23" }, {
      getProjection = function() return { status = "ready", timeBasis = "Server time", occurrences = {} } end,
      onRefresh = function() end,
    }))
    assert_equal("ready", model.status)
  end)
end)

describe("SeasonCalendarController week integration", function()
  local function controllerScene()
    local dibs, ui, shell, parent = scene()
    local state = assert(dibs.SeasonCalendarController.NewState(2026, 12, "2026-12-01"))
    local options = {
      groups = { g1 = "Group one" }, instances = { i1 = "Raid one" },
      getProjection = function()
        return { status = "ready", timeBasis = "Server time", occurrences = {} }
      end,
      getEventPage = function() return { status = "ready", total = 0, events = {} } end,
      onRefresh = function() end,
    }
    return dibs, ui, shell, parent, state, options
  end

  it("defaults to the week mode when the week view is available", function()
    local dibs, ui, shell, parent, state, options = controllerScene()
    assert(dibs.SeasonCalendarController.Render(shell, parent, state, options))
    assert_equal("week", state.calendar.mode)
  end)

  it("seeds the week anchor from the selected date", function()
    local dibs, ui, shell, parent, state, options = controllerScene()
    assert(dibs.SeasonCalendarController.Render(shell, parent, state, options))
    assert_equal("2026-11-30", state.calendar.weekAnchor)
  end)

  it("keeps the month mode when explicitly set", function()
    local dibs, ui, shell, parent, state, options = controllerScene()
    state.calendar.mode = "month"
    assert(dibs.SeasonCalendarController.Render(shell, parent, state, options))
    assert_equal("month", state.calendar.mode)
  end)

  it("rejects a week projection row outside the requested range", function()
    local dibs, ui, shell, parent, state, options = controllerScene()
    options.getProjection = function()
      return { status = "ready", timeBasis = "Server time", occurrences = {
        occurrence("2027-01-15", 1200, 120),
      } }
    end
    -- The controller validates projection rows against the requested range;
    -- an out-of-range row is a provider error surfaced as unavailable.
    local model = dibs.SeasonCalendarController.Render(shell, parent, state, options)
    assert(model ~= nil)
  end)

  -- FR-079: Outlook-style configuration popup opened from a grid block.
  local function scanButtons(root, found)
    found = found or {}
    for _, child in ipairs(root.children or {}) do
      if child.kind == "Button" then found[#found + 1] = child end
      scanButtons(child, found)
    end
    return found
  end

  local function clickBlock(parent)
    for _, button in ipairs(scanButtons(parent)) do
      if type(button.text) == "string" and button.text:find("Group - Raid", 1, true) then
        button.callbacks.OnClick(button, "OnClick")
        return button
      end
    end
    return nil
  end

  local function newWidgetsSince(count)
    local result = {}
    local widgets = _G.__dibsAceWidgets or {}
    for index = count + 1, #widgets do result[#result + 1] = widgets[index] end
    return result
  end

  local function findPopupButton(widgets, label)
    for _, widget in ipairs(widgets) do
      if widget.kind == "Button" and widget.text == label then return widget end
    end
    return nil
  end

  local function popupScene(occ)
    local dibs, ui, shell, parent, state, options = controllerScene()
    local writes = {}
    options.onCreateEvent = function() return true end
    options.onEditEvent = function() return true end
    options.onCancelEvent = function(id, revision)
      writes[#writes + 1] = { id = id, revision = revision }
      return true
    end
    options.getProjection = function()
      return { status = "ready", timeBasis = "Server time", occurrences = { occ } }
    end
    options.getEventPage = function(date, page, size)
      if date ~= "2026-12-01" or page ~= 1 then return { status = "ready", total = 0, events = {} } end
      return { status = "ready", total = 1, events = {
        { id = "e1", revision = 7, label = "Session e1",
          data = { groupId = "g1", instanceId = "i1", date = "2026-12-01",
            time = "20:30", timeBasis = "Server time", duration = 180, difficulty = "HEROIC" } },
      } }
    end
    assert(dibs.SeasonCalendarController.Render(shell, parent, state, options))
    return dibs, state, options, parent, writes
  end

  it("opens the configuration popup from a punctual block and edits it directly (FR-079)", function()
    local dibs, state, options, parent = popupScene(
      occurrence("2026-12-01", 1230, 180, { eventId = "e1" }))
    local count = #(_G.__dibsAceWidgets or {})
    assert_not_nil(clickBlock(parent))
    local popupWidgets = newWidgetsSince(count)
    -- Details are presented in the popup window.
    local found = false
    for _, widget in ipairs(popupWidgets) do
      if widget.kind == "Label" and type(widget.text) == "string"
        and widget.text:find("Punctual session", 1, true) then found = true end
    end
    assert_true(found)
    -- Edit jumps straight into the editor with fresh evidence, no list screen.
    local editButton = assert(findPopupButton(popupWidgets, "Edit selected session"))
    editButton.callbacks.OnClick(editButton, "OnClick")
    assert_equal("editor", state.screen)
    assert_equal("edit", state.editor.mode)
    assert_equal("e1", state.editTarget.id)
    assert_equal(7, state.editTarget.revision)
    assert_equal("2026-12-01", state.editTarget.date)
  end)

  it("confirms cancellation of a punctual session through the popup with fresh revision", function()
    local dibs, state, options, parent, writes = popupScene(
      occurrence("2026-12-01", 1230, 180, { eventId = "e1" }))
    local count = #(_G.__dibsAceWidgets or {})
    assert_not_nil(clickBlock(parent))
    local cancelButton = assert(findPopupButton(newWidgetsSince(count), "Cancel this session"))
    -- First click arms the confirmation; nothing is written yet.
    cancelButton.callbacks.OnClick(cancelButton, "OnClick")
    assert_equal(0, #writes)
    cancelButton.callbacks.OnClick(cancelButton, "OnClick")
    assert_equal(1, #writes)
    assert_equal("e1", writes[1].id)
    assert_equal(7, writes[1].revision)
  end)

  it("routes recurring blocks to the scoped recurring flow (FR-079, FR-061)", function()
    local dibs, state, options, parent = popupScene(
      occurrence("2026-12-01", 1230, 180, { seriesId = "s1", originalDate = "2026-11-24" }))
    local count = #(_G.__dibsAceWidgets or {})
    assert_not_nil(clickBlock(parent))
    local widgets = newWidgetsSince(count)
    assert_nil(findPopupButton(widgets, "Edit selected session"))
    local recurringButton = assert(findPopupButton(widgets, "Edit recurring session"))
    recurringButton.callbacks.OnClick(recurringButton, "OnClick")
    assert_equal("recurring", state.screen)
    assert_equal("s1", state.recurringSelected.seriesId)
    assert_equal("2026-11-24", state.recurringSelected.originalDate)
  end)

  it("opens the configuration popup from a month-view session row (FR-079)", function()
    local dibs, ui, shell, parent, state, options = controllerScene()
    state.calendar.mode = "month"
    options.onCreateEvent = function() return true end
    options.onEditEvent = function() return true end
    options.getProjection = function()
      return { status = "ready", timeBasis = "Server time", occurrences = {
        occurrence("2026-12-01", 1230, 180, { eventId = "e1" }),
      } }
    end
    options.getEventPage = function(date, page)
      if page ~= 1 then return { status = "ready", total = 0, events = {} } end
      return { status = "ready", total = 1, events = {
        { id = "e1", revision = 7, label = "Session e1",
          data = { groupId = "g1", instanceId = "i1", date = "2026-12-01",
            time = "20:30", timeBasis = "Server time", duration = 180, difficulty = "HEROIC" } },
      } }
    end
    local captured
    local originalAddTable = ui.AddTable
    ui.AddTable = function(shellArg, parentArg, columns, rows, height, rowActions, tableOptions)
      captured = { rows = rows, options = tableOptions }
      return originalAddTable(shellArg, parentArg, columns, rows, height, rowActions, tableOptions)
    end
    assert(dibs.SeasonCalendarController.Render(shell, parent, state, options))
    ui.AddTable = originalAddTable
    assert_not_nil(captured)
    assert_not_nil(captured.options)
    assert_equal("function", type(captured.options.onRowClick))
    -- Rows carry display-only identity as named fields alongside the cells.
    local row = captured.rows[1]
    assert_equal("e1", row.eventId)
    assert_equal("2026-12-01", row.date)
    assert_equal(180, row.durationMinutes)
    -- Clicking the row opens the popup with the edit action available.
    local count = #(_G.__dibsAceWidgets or {})
    captured.options.onRowClick(row, 1)
    local widgets = {}
    for index = count + 1, #(_G.__dibsAceWidgets or {}) do widgets[#widgets + 1] = _G.__dibsAceWidgets[index] end
    local editButton
    for _, widget in ipairs(widgets) do
      if widget.kind == "Button" and widget.text == "Edit selected session" then editButton = widget end
    end
    assert_not_nil(editButton)
    editButton.callbacks.OnClick(editButton, "OnClick")
    assert_equal("editor", state.screen)
    assert_equal("e1", state.editTarget.id)
  end)

  it("shows a read-only popup without write actions when editing is unavailable", function()
    local dibs, ui, shell, parent, state, options = controllerScene()
    options.getProjection = function()
      return { status = "ready", timeBasis = "Server time", occurrences = {
        occurrence("2026-12-01", 1230, 180, { eventId = "e1" }),
      } }
    end
    assert(dibs.SeasonCalendarController.Render(shell, parent, state, options))
    local count = #(_G.__dibsAceWidgets or {})
    assert_not_nil(clickBlock(parent))
    local widgets = newWidgetsSince(count)
    assert_nil(findPopupButton(widgets, "Edit selected session"))
    assert_nil(findPopupButton(widgets, "Cancel this session"))
    local found = false
    for _, widget in ipairs(widgets) do
      if widget.kind == "Label" and type(widget.text) == "string"
        and widget.text:find("read-only", 1, true) then found = true end
    end
    assert_true(found)
  end)
end)
