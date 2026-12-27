local loader = require("helpers.load_addon")

local function mount(projection, state, service, locale)
  local _, dibs = loader.load({ withAce3 = true, wow = { locale = locale } })
  assert(loadfile("src/modules/RaidCalendar.lua"))()
  if service then dibs.SeasonCalendar = service end
  assert(loadfile("src/ui/SeasonCalendar.lua"))()
  local shell = dibs.AceGUI.CreateWindow("Synthetic calendar", 900, 850)
  local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
  local controls, requests = {}, {}
  local addButton, addLabel = dibs.AceGUI.AddButton, dibs.AceGUI.AddLabel
  local addPager = dibs.AceGUI.AddPaginationFooter
  dibs.AceGUI.AddButton = function(...)
    local widget = addButton(...)
    controls.buttons[#controls.buttons + 1] = widget
    return widget
  end
  dibs.AceGUI.AddLabel = function(...)
    local widget = addLabel(...)
    controls.labels[#controls.labels + 1] = widget.text
    return widget
  end
  dibs.AceGUI.AddPaginationFooter = function(...)
    controls.pager = addPager(...)
    return controls.pager
  end
  state = state or { year = 2026, month = 12 }
  local options = {
    getProjection = function(first, last)
      requests[#requests + 1] = { first, last }
      if type(projection) == "function" then return projection(first, last) end
      return projection
    end,
    onRefresh = function() controls.refreshes = (controls.refreshes or 0) + 1 end,
  }
  local function render()
    parent:ReleaseChildren()
    controls.buttons, controls.labels, controls.pager = {}, {}, nil
    return dibs.SeasonCalendarView.Render(shell, parent, state, options)
  end
  return dibs, state, options, controls, requests, render
end

local function click(widget)
  widget.callbacks.OnClick(widget, "OnClick")
end

local function deepEqualRows(left, right)
  if #left ~= #right then return false end
  for index, row in ipairs(left) do
    for column = 1, math.max(#row, #right[index]) do
      if row[column] ~= right[index][column] then return false end
    end
  end
  return true
end

local function hasLabel(controls, text)
  for _, value in ipairs(controls.labels) do if value == text then return true end end
  return false
end

describe("Reusable seasonal calendar UI (explicit synthetic projection)", function()
  it("uses French calendar labels and preserves the English fallback for other locales", function()
    local _, _, _, controls, _, render = mount({ status = "ready", occurrences = {} }, nil, nil, "frFR")
    render()
    assert_true(hasLabel(controls, "Lundi"))
    assert_true(hasLabel(controls, "Aucune seance ce jour."))
    assert_equal("Mois precedent", controls.buttons[1].text)
    assert_equal("Mois suivant", controls.buttons[2].text)
    local _, _, _, fallback, _, renderFallback = mount({ status = "unavailable" }, nil, nil, "esES")
    renderFallback()
    assert_true(hasLabel(fallback, "Calendar unavailable."))
    assert_true(hasLabel(fallback, "Monday"))
  end)

  it("rerenders real AceGUI/Midnight widgets with the WoW doubles and existing domain service", function()
    local _, dibs = loader.load({ withAce3 = true })
    assert(loadfile("src/modules/RaidCalendar.lua"))()
    assert(loadfile("src/modules/SeasonCalendar.lua"))()
    local service = dibs.SeasonCalendar
    local apply, project = service.ApplyLocalOperation, service.ProjectSeriesMonth
    assert(loadfile("src/ui/SeasonCalendar.lua"))()
    assert_equal(service, dibs.SeasonCalendar)
    local ui = dibs.AceGUI
    local shell = ui.CreateWindow("Synthetic unwrapped calendar", 900, 850)
    local parent = ui.Create(shell, "SimpleGroup", shell.window)
    parent:SetLayout("List")
    local state = { year = 2026, month = 12, selectedDate = "2026-12-01",
      draft = { reason = "Unsubmitted synthetic input" } }
    local status, refreshes, model = "ready", 0
    local requests, selections, navigation = {}, {}, {}
    local options = {
      getProjection = function(first, last)
        requests[#requests + 1] = { first, last }
        return { status = status, timeBasis = "Server civil time", occurrences = {
          { date = "2026-12-15", groupLabel = "Synthetic group", instanceLabel = "Synthetic raid",
            timeLabel = "20:30", difficultyLabel = "Heroic" },
        } }
      end,
      onSelectDay = function(date) selections[#selections + 1] = date end,
      onNavigate = function(year, month) navigation[#navigation + 1] = { year, month } end,
    }
    local function draw()
      parent:ReleaseChildren()
      model = assert(dibs.SeasonCalendarView.Render(shell, parent, state, options))
    end
    options.onRefresh = function()
      refreshes = refreshes + 1
      draw()
    end
    local function find(kind, value, root)
      for _, child in ipairs((root or parent).children or {}) do
        if child.kind == kind and child.text == value then return child end
        local found = find(kind, value, child)
        if found then return found end
      end
    end
    local function press(value)
      local button = find("Button", value)
      assert_not_nil(button)
      assert_false(button.disabled == true)
      click(button)
    end
    local function findDay(value, root)
      for _, child in ipairs((root or parent).children or {}) do
        if child.kind == "Button" and type(child.text) == "string"
          and (child.text == value or child.text:sub(1, #value + 1) == value .. "\n") then return child end
        local found = findDay(value, child)
        if found then return found end
      end
    end
    draw()
    assert_equal(42, #model.cells)
    assert_equal("2026-11-30", requests[1][1])
    assert_equal("2027-01-10", requests[1][2])
    local day = findDay("15 · 1")
    assert_not_nil(day)
    local tokens = ui.GetPresentationTokens()
    assert_not_nil(day.frame._backdropColor)
    for channel = 1, 4 do
      assert_equal(tokens.colors.SURFACE[channel], day.frame._backdropColor[channel])
      assert_equal(tokens.colors.BORDER[channel], day.frame._backdropBorderColor[channel])
    end
    click(day)
    assert_equal("2026-12-15", state.selectedDate)
    assert_equal("2026-12-15", selections[1])
    assert_not_nil(findDay("[15 · 1]"))
    assert_not_nil(find("Label", "Synthetic group"))
    assert_not_nil(find("Label", "Synthetic raid"))
    assert_not_nil(find("Label", "20:30"))
    assert_not_nil(find("Label", "Heroic"))
    -- January's range excludes the synthetic session: the provider must respect it.
    options.getProjection = function(first, last)
      requests[#requests + 1] = { first, last }
      return { status = status, occurrences = {} }
    end
    press("Next month")
    assert_equal(2027, state.year); assert_equal(1, state.month)
    assert_equal(2027, navigation[1][1]); assert_equal(1, navigation[1][2])
    assert_equal("2026-12-15", state.selectedDate)
    assert_not_nil(find("Label", "Selected day is outside the visible range."))
    press("Previous month")
    assert_equal(2026, state.year); assert_equal(12, state.month)
    assert_not_nil(find("Button", "[15]"))
    local states = {
      missing = "Calendar data missing.", unavailable = "Calendar unavailable.",
      stale = "Calendar data is stale.", conflicted = "Calendar data has unresolved conflicts.",
    }
    for unavailable, message in pairs(states) do
      status = unavailable
      draw()
      assert_equal(unavailable, model.status)
      assert_not_nil(find("Label", message))
      assert_nil(find("Label", "No sessions in this calendar range."))
      assert_nil(find("Label", "No sessions on this day."))
      assert_equal("2026-12-15", state.selectedDate)
      assert_not_nil(find("Button", "[15]"))
    end
    press("Next month")
    assert_not_nil(find("Label", states[status]))
    assert_equal("2026-12-15", state.selectedDate)
    assert_equal("Unsubmitted synthetic input", state.draft.reason)
    assert_equal(4, refreshes)
    assert_equal(service, dibs.SeasonCalendar)
    assert_equal(apply, service.ApplyLocalOperation)
    assert_equal(project, service.ProjectSeriesMonth)
    assert_nil(service.Render)
  end)

  it("preserves an existing calendar service when loading and using the view", function()
    local method = function() error("The view must not call the domain service") end
    local service = { GetProjection = method, revision = 17 }
    local dibs, _, _, controls, _, render = mount({ status = "ready", occurrences = {} }, nil, service)
    assert_equal(service, dibs.SeasonCalendar)
    assert_not_nil(dibs.SeasonCalendarView.Render)
    render()
    click(controls.buttons[2])
    render()
    assert_equal(service, dibs.SeasonCalendar)
    assert_equal(method, service.GetProjection)
    assert_equal(17, service.revision)
    assert_nil(service.Render)
  end)

  it("requests only the 42-day range and preserves draft/selection through year navigation", function()
    local draft = { reason = "Unsubmitted" }
    local _, state, options, controls, requests, render = mount(
      { status = "ready", occurrences = {}, timeBasis = "Server time" },
      { year = 2026, month = 12, selectedDate = "2026-12-31", draft = draft })
    local notified
    options.onNavigate = function(year, month) notified = { year, month } end
    local model = render()
    assert_equal(42, #model.cells)
    assert_equal(44, #controls.buttons)
    assert_equal("2026-11-30", requests[1][1])
    assert_equal("2027-01-10", requests[1][2])
    assert_equal(1 / 7 - 0.0001, controls.buttons[3].relWidth)
    click(controls.buttons[2])
    assert_equal(2027, notified[1]); assert_equal(1, notified[2])
    assert_equal("2026-12-31", state.selectedDate)
    assert_equal(draft, state.draft); assert_equal("Unsubmitted", state.draft.reason)
    render()
    click(controls.buttons[1])
    assert_equal(2026, state.year); assert_equal(12, state.month)
    assert_equal(2, controls.refreshes)
  end)

  it("selects padding days without changing month or notifying a business service", function()
    local _, state, options, controls, _, render = mount({ status = "ready", occurrences = {} })
    local selected
    options.onSelectDay = function(date) selected = date end
    render()
    click(controls.buttons[3])
    assert_equal("2026-11-30", selected)
    assert_equal(selected, state.selectedDate)
    assert_equal(12, state.month)
    assert_equal(1, state.page)
    local model = render()
    assert_equal(selected, model.cells[1].date)
    assert_true(hasLabel(controls, "No sessions on this day."))
  end)

  it("distinguishes empty from missing, stale, conflicted and unavailable evidence", function()
    local dibs, _, _, controls, _, render = mount({ status = "ready", occurrences = {} })
    assert_equal("ready", render().status)
    assert_true(hasLabel(controls, "No sessions in this calendar range."))
    dibs.L.SEASON_CALENDAR_EMPTY = "Synthetic localized empty"
    render()
    assert_true(hasLabel(controls, "Synthetic localized empty"))
    for _, status in ipairs({ "missing", "stale", "conflicted", "unavailable", "error" }) do
      local _, _, _, scene, _, draw = mount({ status = status, occurrences = {} })
      assert_equal(status, draw().status)
      assert_false(hasLabel(scene, "No sessions in this calendar range."))
      assert_false(hasLabel(scene, "No sessions on this day."))
      assert_equal(44, #scene.buttons)
      assert_nil(scene.pager)
    end
  end)

  it("fails closed for absent/unknown projections and contains provider errors", function()
    local _, _, options, controls, _, render = mount({})
    assert_equal("unavailable", render().status)
    options.getProjection = nil
    assert_equal("unavailable", render().status)
    options.getProjection = function() error("synthetic unavailable provider") end
    assert_equal("error", render().status)
    assert_true(hasLabel(controls, "Calendar could not be displayed."))
    options.getProjection = function() return { status = "ready" } end
    assert_equal("error", render().status)
    for _, date in ipairs({ "2026-02-30", "2027-02-01" }) do
      options.getProjection = function()
        return { status = "ready", occurrences = { { date = date } } }
      end
      assert_equal("error", render().status)
    end
  end)

  it("reports projection failures through existing diagnostics without provider data", function()
    local dibs, _, options, controls, _, render = mount({})
    local add = dibs.DebugLogs.Add
    dibs.DebugLogs.entries = {}
    local cases = {
      { function() error("PRIVATE synthetic guild data") end, "provider-exception" },
      { function() return "PRIVATE synthetic response" end, "invalid-projection" },
      { function() return { status = "error", reason = "PRIVATE synthetic reason" } end, "provider-error" },
      { function() return { status = "ready", occurrences = "PRIVATE synthetic data" } end, "invalid-occurrences" },
      { function() return { status = "ready", occurrences = { { date = "PRIVATE synthetic date" } } } end, "invalid-occurrence" },
    }
    for index, case in ipairs(cases) do
      options.getProjection = case[1]
      assert_equal("error", render().status)
      assert_true(hasLabel(controls, "Calendar could not be displayed."))
      assert_equal(index, #dibs.DebugLogs.entries)
      local entry = dibs.DebugLogs.entries[index]
      assert_equal("ui", entry.module)
      assert_equal("ERROR", entry.severity)
      assert_equal("SEASON_CALENDAR_PROJECTION_ERROR " .. case[2], entry.message)
      for _, value in ipairs(controls.labels) do assert_nil(value:find("PRIVATE", 1, true)) end
    end
    dibs.DebugLogs.Add = nil
    assert_equal("error", render().status)
    dibs.DebugLogs.Add = function() error("Unavailable synthetic diagnostics") end
    assert_equal("error", render().status)
    dibs.DebugLogs.Add = add
  end)

  it("bounds session rows, preserves projection order and updates the shared pager", function()
    local occurrences = {}
    for index = 1, 23 do
      occurrences[index] = {
        date = "2026-12-01", groupLabel = "Group " .. index, instanceLabel = "Synthetic raid",
        timeLabel = "20:30", difficultyLabel = "Heroic",
      }
    end
    local projection = { status = "ready", occurrences = occurrences, timeBasis = "Guild civil time" }
    local _, state, _, controls, _, render = mount(projection)
    local model = render()
    assert_equal(10, #model.rows); assert_equal(23, model.total); assert_equal(3, model.pageCount)
    assert_equal("Group 1", model.rows[1][1]); assert_equal("Synthetic raid", model.rows[1][2])
    assert_equal("20:30", model.rows[1][3]); assert_equal("Heroic", model.rows[1][4])
    assert_true(hasLabel(controls, "Time basis: Guild civil time"))
    assert_true(controls.pager.previous.disabled)
    assert_false(controls.pager.next.disabled)
    click(controls.pager.next)
    assert_equal(2, state.page)
    model = render()
    assert_equal("Group 11", model.rows[1][1])
    click(controls.pager.next)
    model = render()
    assert_equal(3, #model.rows)
    assert_true(controls.pager.next.disabled)
    assert_equal("Group 23", model.rows[3][1])
    model.rows[1][1] = "View-local change"
    assert_equal("Group 21", occurrences[21].groupLabel)
    assert_equal(23, #projection.occurrences)
    assert_nil(occurrences[1].selected)
    click(controls.pager.previous)
    assert_equal(2, state.page)
  end)

  it("prefers a bounded page provider and renders the same counts, rows and pager", function()
    local occurrences = {}
    for index = 1, 23 do
      occurrences[index] = { date = "2026-12-01", groupLabel = "Group " .. index, instanceLabel = "Raid",
        timeLabel = "20:30", difficultyLabel = "Heroic" }
    end
    occurrences[24] = { date = "2026-12-03", groupLabel = "Other" }
    local full = { status = "ready", occurrences = occurrences, timeBasis = "Guild civil time" }
    local _, legacyState, _, legacyControls, _, legacyRender = mount(full, { year = 2026, month = 12, page = 99 })
    local legacyModel = legacyRender()
    local _, state, options, controls, requests, render = mount(function() error("full projection used") end,
      { year = 2026, month = 12, page = 99 })
    local calls = {}
    options.getProjectionPage = function(first, last, selected, page, size)
      calls[#calls + 1] = { first, last, selected, page, size }
      local current = math.max(1, math.min(3, page))
      local rows = {}
      for index = (current - 1) * size + 1, math.min(current * size, 23) do rows[#rows + 1] = occurrences[index] end
      return { status = "ready", timeBasis = "Guild civil time", counts = { ["2026-12-01"] = 23, ["2026-12-03"] = 1 },
        total = 24, selectedTotal = 23, page = current, occurrences = rows,
        previews = { ["2026-12-01"] = { occurrences[1], occurrences[2] }, ["2026-12-03"] = { occurrences[24] } } }
    end
    local model = render()
    assert_equal(0, #requests)
    assert_equal("2026-11-30", calls[1][1]); assert_equal("2027-01-10", calls[1][2])
    assert_equal("2026-12-01", calls[1][3]); assert_equal(99, calls[1][4]); assert_equal(10, calls[1][5])
    assert_equal(3, state.page); assert_equal(legacyState.page, state.page)
    assert_true(deepEqualRows(legacyModel.rows, model.rows))
    assert_equal(legacyModel.total, model.total); assert_equal(legacyModel.pageCount, model.pageCount)
    assert_equal(#legacyControls.labels, #controls.labels)
    for index, value in ipairs(legacyControls.labels) do assert_equal(value, controls.labels[index]) end
    for index, button in ipairs(legacyControls.buttons) do assert_equal(button.text, controls.buttons[index].text) end
    assert_true(controls.pager.next.disabled)
    click(controls.pager.previous)
    model = render()
    assert_equal(2, calls[#calls][4]); assert_equal("Group 11", model.rows[1][1])
    occurrences[11].groupLabel = "Provider change"
    assert_equal("Group 11", model.rows[1][1])
  end)

  it("shows bounded previews in each tall day cell and opens the complete selected-day list", function()
    local occurrences = {
      { date = "2026-12-01", timeLabel = "19:00 (server)", groupLabel = "Alpha",
        instanceLabel = "Raid A", difficultyLabel = "Heroic" },
      { date = "2026-12-01", timeLabel = "20:00 (server)", groupLabel = "Beta",
        instanceLabel = "Raid B", difficultyLabel = "Normal" },
      { date = "2026-12-01", timeLabel = "21:00 (server)", groupLabel = "Gamma",
        instanceLabel = "Raid C", difficultyLabel = "Mythic" },
      { date = "2026-12-02", timeLabel = "18:00 (server)", groupLabel = "Delta",
        instanceLabel = "Raid D", difficultyLabel = "Heroic" },
    }
    local _, state, _, controls, _, render = mount({ status = "ready", occurrences = occurrences })
    local model = render()
    local first, second = controls.buttons[4], controls.buttons[5]
    assert_equal(88, first.height)
    assert_equal(false, first.autoWidth)
    assert_not_nil(first.text:find("19:00 Alpha", 1, true))
    assert_not_nil(first.text:find("20:00 Beta", 1, true))
    assert_not_nil(first.text:find("+1 more", 1, true))
    assert_nil(first.text:find("Gamma", 1, true))
    assert_not_nil(second.text:find("18:00 Delta", 1, true))
    assert_equal(3, model.total)
    assert_equal("Gamma", model.rows[3][1])
    click(second)
    assert_equal("2026-12-02", state.selectedDate)
    model = render()
    assert_equal(1, model.total)
    assert_equal("Delta", model.rows[1][1])
  end)

  it("restores shared button text geometry when calendar cells are released", function()
    local dibs, _, _, controls, _, render = mount({ status = "ready", occurrences = {} })
    local addButton = dibs.AceGUI.AddButton
    local released = 0
    dibs.AceGUI.AddButton = function(...)
      local widget = addButton(...)
      local font = widget.frame:GetFontString()
      font.points = { { "TOPLEFT", widget.frame, "TOPLEFT", 15, -1 },
        { "BOTTOMRIGHT", widget.frame, "BOTTOMRIGHT", -15, 1 } }
      font.horizontal, font.vertical, font.wrap = "CENTER", "MIDDLE", true
      function font:GetNumPoints() return #self.points end
      function font:GetPoint(index) return (unpack or table.unpack)(self.points[index]) end
      function font:ClearAllPoints() self.points = {} end
      function font:SetPoint(...) self.points[#self.points + 1] = { ... } end
      function font:GetJustifyH() return self.horizontal end
      function font:SetJustifyH(value) self.horizontal = value end
      function font:GetJustifyV() return self.vertical end
      function font:SetJustifyV(value) self.vertical = value end
      function font:GetWordWrap() return self.wrap end
      function font:SetWordWrap(value) self.wrap = value end
      widget.OnRelease = function() released = released + 1 end
      return widget
    end
    render()
    local cell = controls.buttons[3]
    local font = cell.frame:GetFontString()
    assert_equal("LEFT", font.horizontal); assert_equal("TOP", font.vertical)
    assert_false(font.wrap)
    assert_equal(5, font.points[1][4])
    cell:OnRelease()
    assert_equal("CENTER", font.horizontal); assert_equal("MIDDLE", font.vertical)
    assert_true(font.wrap)
    assert_equal(15, font.points[1][4])
    assert_equal(-15, font.points[2][4])
    assert_equal(1, released)
    cell:OnRelease()
    assert_equal(2, released)
  end)

  it("fails a bounded page provider closed on inconsistent counts, pages or rows", function()
    local dibs, _, options, controls, _, render = mount({ status = "ready", occurrences = {} })
    dibs.DebugLogs.entries = {}
    local function base()
      local rows = {}
      for index = 1, 10 do rows[index] = { date = "2026-12-01", groupLabel = "G" .. index } end
      return { status = "ready", counts = { ["2026-12-01"] = 12, ["2026-12-02"] = 1 }, total = 13,
        selectedTotal = 12, page = 1, occurrences = rows }
    end
    local cases = {
      { function(p) p.counts = nil end, "invalid-counts" },
      { function(p) p.total = 14 end, "invalid-counts" },
      { function(p) p.total = math.huge end, "invalid-counts" },
      { function(p) p.selectedTotal = 1 end, "invalid-counts" },
      { function(p) p.counts["2027-01-11"] = 1; p.total = 14 end, "invalid-counts" },
      { function(p) p.counts["2026-12-02"] = 0; p.total = 12 end, "invalid-counts" },
      { function(p) p.counts["2026-12-02"] = 0.5; p.total = 12.5 end, "invalid-counts" },
      { function(p) p.page = 2 end, "invalid-page" },
      { function(p) p.page = nil end, "invalid-page" },
      { function(p) p.occurrences = nil end, "invalid-occurrences" },
      { function(p) p.occurrences[10] = nil end, "invalid-occurrences" },
      { function(p) p.occurrences[11] = { date = "2026-12-01" } end, "invalid-occurrences" },
      { function(p) p.occurrences.extra = true end, "invalid-occurrences" },
      { function(p) p.occurrences[3] = { date = "2026-12-02" } end, "invalid-occurrence" },
      { function(p) p.occurrences[3] = "row" end, "invalid-occurrence" },
      { function(p) p.previews = {} end, "invalid-previews" },
      { function(p) p.previews = { ["2026-12-01"] = { { date = "2026-12-02" } } } end, "invalid-previews" },
      { function(p) p.previews = { ["2027-01-11"] = { { date = "2027-01-11" } } } end, "invalid-previews" },
      { function(p) p.status = "error" end, "provider-error" },
    }
    for index, case in ipairs(cases) do
      options.getProjectionPage = function() local p = base(); case[1](p); return p end
      assert_equal("error", render().status, case[2] .. " " .. index)
      assert_true(hasLabel(controls, "Calendar could not be displayed."))
      assert_equal("SEASON_CALENDAR_PROJECTION_ERROR " .. case[2], dibs.DebugLogs.entries[index].message)
    end
    options.getProjectionPage = function() error("PRIVATE synthetic provider") end
    assert_equal("error", render().status)
    assert_equal("SEASON_CALENDAR_PROJECTION_ERROR provider-exception", dibs.DebugLogs.entries[#cases + 1].message)
    for _, status in ipairs({ "missing", "stale", "conflicted", "unavailable" }) do
      options.getProjectionPage = function() return { status = status } end
      assert_equal(status, render().status)
    end
    options.getProjectionPage = function() return { status = "other" } end
    assert_equal("unavailable", render().status)
    options.getProjectionPage = function()
      return { status = "ready", counts = {}, total = 0, selectedTotal = 0, page = 1, occurrences = {} }
    end
    assert_equal("ready", render().status)
    assert_true(hasLabel(controls, "No sessions in this calendar range."))
  end)

  it("keeps the mounted day controls and rows bounded for 1000 concurrent sessions", function()
    local occurrences = {}
    for index = 1, 1000 do
      occurrences[index] = {
        date = "2026-12-01", groupLabel = "Group " .. index, instanceLabel = "Raid",
        timeLabel = "20:30", difficultyLabel = "Heroic",
      }
    end
    local _, _, _, controls, _, render = mount({ status = "ready", occurrences = occurrences })
    local model = render()
    assert_equal(1000, model.total)
    assert_equal(100, model.pageCount)
    assert_equal(10, #model.rows)
    assert_equal(46, #controls.buttons)
  end)

  it("retains a selected day outside the next month without claiming it is empty", function()
    local _, state, _, controls, _, render = mount({ status = "ready", occurrences = {} },
      { year = 2026, month = 12, selectedDate = "2026-11-30" })
    render()
    click(controls.buttons[2])
    render()
    assert_equal("2026-11-30", state.selectedDate)
    assert_true(hasLabel(controls, "Selected day is outside the visible range."))
    assert_false(hasLabel(controls, "No sessions on this day."))
  end)

  it("uses only explicit read inputs without implicit authority, persistence or synchronization", function()
    local dibs, _, _, controls, _, render = mount({
      status = "ready", occurrences = { { date = "2026-12-01" } },
    })
    local function forbidden() error("Unexpected production service access") end
    local boundary = setmetatable({}, { __index = forbidden, __newindex = forbidden })
    dibs.GetDB = forbidden
    dibs.Permissions, dibs.ProtectedActions = boundary, boundary
    dibs.SeasonalRoster, dibs.Ledger, dibs.Sync = boundary, boundary, boundary
    local model = render()
    assert_equal(1, #model.rows)
    for column = 1, 4 do assert_equal("Unknown", model.rows[1][column]) end
    assert_true(hasLabel(controls, "Time basis: Unknown"))
    -- Only two month controls, 42 day selectors and the shared read-only pager.
    assert_equal(46, #controls.buttons)
    click(controls.buttons[3])
    assert_equal("ready", render().status)
  end)

  it("handles civil-domain boundaries and rejects invalid mount dates without a clock", function()
    local dibs, state, _, controls, _, render = mount({ status = "ready", occurrences = {} },
      { year = 1, month = 1 })
    assert_equal("0001-01-01", render().cells[1].date)
    assert_true(controls.buttons[1].disabled)
    click(controls.buttons[1])
    assert_equal(1, state.month)
    state.year, state.month, state.selectedDate = 9999, 11, nil
    assert_equal(42, #render().cells)
    assert_true(controls.buttons[2].disabled)
    state.month = 12
    local model, reason = render()
    assert_nil(model); assert_equal("date-out-of-range", reason)
    state.year, state.month, state.selectedDate = 2026, 12, "invalid"
    model, reason = render()
    assert_nil(model); assert_equal("invalid-selected-date", reason)
    dibs.RaidCalendar = nil
    model, reason = render()
    assert_nil(model); assert_equal("dependencies-unavailable", reason)
  end)
end)
