-- Unmounted, read-only Midnight component; load after RaidCalendar and AceGUI.
-- Public namespace: Dibs.SeasonCalendarView (never the SeasonCalendar service).
-- Render(shell, parent, state, options) owns only state.year/month/selectedDate/page.
-- The caller owns/reuses state, releases the old parent's children, and rerenders
-- on options.onRefresh(). Other state fields (including editor drafts) are untouched.
-- Required: explicit state.year/month and options.getProjection(firstISO, lastISO).
-- Projection: { status = "ready", timeBasis = string, occurrences = {
--   { date = ISO, groupLabel = string, instanceLabel = string,
--     timeLabel = string, difficultyLabel = string }, ... } } (dense array).
-- The provider owns authorization, guild/season isolation, completeness, ordering,
-- recurrence expansion and synchronization evidence for this inclusive 42-day range.
-- Other statuses: missing, unavailable, stale, conflicted, error (no data displayed).
-- No status is inferred as ready. Missing labels/time basis are visibly unknown.
-- Projection failures show error and log only static codes through DebugLogs,
-- when available; provider errors, records and identifiers are never logged.
-- Optional onNavigate(year, month), onSelectDay(ISO) are presentation notifications.
-- No edit actions or permissions are granted, no services/ledger/WoW clocks called.
-- Returns a fresh {status,cells,startDate,endDate,rows,total,pageCount,page?}
-- presentation model, or nil, code for invalid mount parameters. At most ten
-- session rows are mounted. Dates are civil, ISO-week/Monday first; no conversion.
local Dibs = _G.Dibs
local View = {}
Dibs.SeasonCalendarView = View

local PAGE_SIZE = 10
local WEEKDAYS = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
local STATUS_TEXT = {
  missing = "Calendar data missing.",
  unavailable = "Calendar unavailable.",
  stale = "Calendar data is stale.",
  conflicted = "Calendar data has unresolved conflicts.",
  error = "Calendar could not be displayed.",
}

local function text(key, fallback)
  local value = Dibs.L and Dibs.L["SEASON_CALENDAR_" .. key]
  return type(value) == "string" and value or fallback
end

local function label(value)
  return type(value) == "string" and value ~= "" and value or text("UNKNOWN", "Unknown")
end

local function notify(options, callback, ...)
  if type(options[callback]) == "function" then options[callback](...) end
end

local function requestRefresh(options)
  notify(options, "onRefresh")
end

local function setDisabled(widget, disabled)
  if widget and widget.SetDisabled then widget:SetDisabled(disabled) end
end

local function projectionError(code)
  if Dibs.DebugLogs and type(Dibs.DebugLogs.Add) == "function" then
    pcall(Dibs.DebugLogs.Add, "ui", 1, "SEASON_CALENDAR_PROJECTION_ERROR " .. code)
  end
  return { status = "error" }
end

local function readProjection(options, first, last)
  if type(options.getProjection) ~= "function" then return { status = "unavailable" } end
  local ok, projection = pcall(options.getProjection, first, last)
  if not ok then return projectionError("provider-exception") end
  if type(projection) ~= "table" then return projectionError("invalid-projection") end
  if projection.status == "error" then return projectionError("provider-error") end
  if projection.status ~= "ready" then
    return { status = STATUS_TEXT[projection.status] and projection.status or "unavailable" }
  end
  if type(projection.occurrences) ~= "table" then return projectionError("invalid-occurrences") end
  -- Copy only display scalars; never sort, annotate, or retain provider records.
  local result = { status = "ready", timeBasis = label(projection.timeBasis), occurrences = {} }
  for _, occurrence in ipairs(projection.occurrences) do
    if type(occurrence) ~= "table" or not Dibs.RaidCalendar.ValidateDate(occurrence.date)
      or occurrence.date < first or occurrence.date > last then
      return projectionError("invalid-occurrence")
    end
    result.occurrences[#result.occurrences + 1] = {
      date = occurrence.date, groupLabel = label(occurrence.groupLabel),
      instanceLabel = label(occurrence.instanceLabel), timeLabel = label(occurrence.timeLabel),
      difficultyLabel = label(occurrence.difficultyLabel),
    }
  end
  return result
end

function View.Render(shell, parent, state, options)
  local calendar, ui = Dibs.RaidCalendar, Dibs.AceGUI
  if not calendar or not ui then return nil, "dependencies-unavailable" end
  if type(state) ~= "table" or type(options) ~= "table" then return nil, "invalid-parameters" end
  local cells, reason = calendar.GetMonthGrid(state.year, state.month, 1)
  if not cells then return nil, reason end
  if state.selectedDate ~= nil and not calendar.ValidateDate(state.selectedDate) then
    return nil, "invalid-selected-date"
  end
  if state.selectedDate == nil then state.selectedDate = string.format("%04d-%02d-01", state.year, state.month) end
  local first, last = cells[1].date, cells[42].date
  local projection = readProjection(options, first, last)
  local model = {
    status = projection.status, cells = cells, startDate = first, endDate = last,
    rows = {}, total = 0, pageCount = 1,
  }
  local counts, selected = {}, {}
  for _, occurrence in ipairs(projection.occurrences or {}) do
    counts[occurrence.date] = (counts[occurrence.date] or 0) + 1
    if occurrence.date == state.selectedDate then selected[#selected + 1] = occurrence end
  end

  local navigation = ui.AddInlineGroup(shell, parent)
  local function monthButton(offset, title)
    local target = calendar.NavigateMonth(state.year, state.month, offset)
    if target and not calendar.GetMonthGrid(target.year, target.month, 1) then target = nil end
    local button = ui.AddButton(shell, navigation, title, function()
      if not target then return end
      state.year, state.month, state.page = target.year, target.month, 1
      notify(options, "onNavigate", state.year, state.month)
      requestRefresh(options)
    end)
    setDisabled(button, not target)
  end
  monthButton(-1, text("PREVIOUS_MONTH", "Previous month"))
  ui.AddLabel(shell, navigation, string.format("%04d-%02d", state.year, state.month), false)
  monthButton(1, text("NEXT_MONTH", "Next month"))

  if projection.status ~= "ready" then
    ui.AddLabel(shell, parent, text(string.upper(projection.status), STATUS_TEXT[projection.status]), true)
  else
    ui.AddLabel(shell, parent, text("TIME_BASIS", "Time basis:") .. " " .. projection.timeBasis, true)
    if #projection.occurrences == 0 then
      ui.AddLabel(shell, parent, text("EMPTY", "No sessions in this calendar range."), true)
    end
  end
  local weekdays = ui.AddInlineGroup(shell, parent)
  for index, name in ipairs(WEEKDAYS) do
    local widget = ui.AddLabel(shell, weekdays, text("WEEKDAY_" .. index, name), false)
    if widget and widget.SetRelativeWidth then widget:SetRelativeWidth(1 / 7 - 0.0001) end
  end
  for week = 0, 5 do
    local row = ui.AddInlineGroup(shell, parent)
    for column = 1, 7 do
      local cell = cells[week * 7 + column]
      local dayText = tostring(cell.day)
      if not cell.inMonth then dayText = "(" .. dayText .. ")" end
      if counts[cell.date] then dayText = dayText .. " · " .. counts[cell.date] end
      if state.selectedDate == cell.date then dayText = "[" .. dayText .. "]" end
      local button = ui.AddButton(shell, row, dayText, function()
        state.selectedDate, state.page = cell.date, 1
        notify(options, "onSelectDay", cell.date)
        requestRefresh(options)
      end)
      if button and button.SetRelativeWidth then button:SetRelativeWidth(1 / 7 - 0.0001) end
      ui.AttachHelp(button, cell.date, text("SELECT_DAY", "Select day"))
    end
  end
  ui.AddHeader(shell, parent, text("SESSIONS", "Sessions") .. " — " .. state.selectedDate)
  if projection.status ~= "ready" then return model end
  if state.selectedDate < first or state.selectedDate > last then
    ui.AddLabel(shell, parent, text("OUTSIDE_RANGE", "Selected day is outside the visible range."), true)
    return model
  end
  if #selected == 0 then
    ui.AddLabel(shell, parent, text("EMPTY_DAY", "No sessions on this day."), true)
    return model
  end
  model.total, model.pageCount = #selected, math.ceil(#selected / PAGE_SIZE)
  local page = type(state.page) == "number" and state.page == state.page
    and math.floor(state.page) or 1
  state.page = math.max(1, math.min(model.pageCount, page))
  model.page = state.page
  for index = (state.page - 1) * PAGE_SIZE + 1, math.min(state.page * PAGE_SIZE, #selected) do
    local event = selected[index]
    model.rows[#model.rows + 1] = { event.groupLabel, event.instanceLabel, event.timeLabel, event.difficultyLabel }
  end
  ui.AddTable(shell, parent, {
    { title = text("GROUP", "Group"), width = 140 },
    { title = text("INSTANCE", "Instance"), width = 180 },
    { title = text("TIME", "Time"), width = 100 },
    { title = text("DIFFICULTY", "Difficulty"), width = 100 },
  }, model.rows, 180, nil, { fluidColumns = true, disableContextMenu = true })
  local footer = ui.AddInlineGroup(shell, parent)
  local pager = ui.AddPaginationFooter(shell, { footer = footer }, {
    pageSize = PAGE_SIZE, showPageSize = false,
    onPrevious = function()
      if state.page <= 1 then return end
      state.page = state.page - 1
      requestRefresh(options)
    end,
    onNext = function()
      if state.page >= model.pageCount then return end
      state.page = state.page + 1
      requestRefresh(options)
    end,
  })
  if pager then pager.UpdateState(state.page, model.total, PAGE_SIZE) end
  return model
end
