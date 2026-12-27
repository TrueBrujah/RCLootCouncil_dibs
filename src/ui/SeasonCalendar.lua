-- Read-only Midnight component; load after RaidCalendar and AceGUI.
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
-- Optional bounded provider, preferred over getProjection when present:
--   options.getProjectionPage(firstISO, lastISO, selectedISO, page, 10) ->
--   { status = "ready", timeBasis, counts = { [ISO] = positiveInteger }, total = N,
--     selectedTotal = M, page = P, occurrences = { the dense page rows },
--     previews = { [ISO] = { up to two display rows } } }.
-- counts cover the whole range and sum to total; M equals counts[selectedISO] or 0;
-- P is page clamped to 1..ceil(M / 10) (1 when M is 0); occurrences hold exactly
-- page P of the selected day in the order getProjection would supply. Any
-- inconsistency is a projection error. Other statuses are handled as above.
-- No status is inferred as ready. Missing labels/time basis are visibly unknown.
-- Projection failures show error and log only static codes through DebugLogs,
-- when available; provider errors, records and identifiers are never logged.
-- Optional options.registrationMarkers = { { date = ISO, kind = "START"|"END" }, ... }
-- (at most two) adds read-only registration labels independent of the session projection.
-- Optional onNavigate(year, month), onSelectDay(ISO) are presentation notifications.
-- Optional onRegistrationDay(ISO) navigates from a marked day without a second refresh.
-- No edit actions or permissions are granted, no services/ledger/WoW clocks called.
-- Returns a fresh {status,cells,startDate,endDate,rows,total,pageCount,page?}
-- presentation model, or nil, code for invalid mount parameters. At most ten
-- session rows are mounted. Dates are civil, ISO-week/Monday first; no conversion.
local Dibs = _G.Dibs
local View = {}
Dibs.SeasonCalendarView = View

local PAGE_SIZE = 10
local PREVIEW_SIZE = 2
local CELL_HEIGHT = 88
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

local function displayRow(occurrence)
  -- FR-081: guild occurrences have no difficulty — an empty cell is honest,
  -- whereas the shared fallback would fabricate Unknown for a field that
  -- structurally cannot exist. Raid rows keep the fallback exactly as before.
  local difficultyLabel = occurrence.kind == "GUILD" and "" or label(occurrence.difficultyLabel)
  return {
    date = occurrence.date, groupLabel = label(occurrence.groupLabel),
    instanceLabel = label(occurrence.instanceLabel), timeLabel = label(occurrence.timeLabel),
    difficultyLabel = difficultyLabel,
    kind = occurrence.kind, title = occurrence.title, description = occurrence.description,
    -- Display-only passthrough for the configuration popup (FR-079): identity
    -- and structured time never grant authority; revisions are re-fetched.
    startMinutes = occurrence.startMinutes, durationMinutes = occurrence.durationMinutes,
    eventId = occurrence.eventId, seriesId = occurrence.seriesId, originalDate = occurrence.originalDate,
  }
end

local function validCount(value)
  return type(value) == "number" and value >= 0 and value == math.floor(value) and value < math.huge
end

local function readPreviews(previews, counts, first, last)
  if previews == nil then return {} end
  if type(previews) ~= "table" then return nil end
  local result = {}
  for date, rows in pairs(previews) do
    if not Dibs.RaidCalendar.ValidateDate(date) or date < first or date > last
      or not counts[date] or type(rows) ~= "table" then return nil end
    local expected = math.min(counts[date], PREVIEW_SIZE)
    local count = 0
    for key in pairs(rows) do
      if type(key) ~= "number" or key < 1 or key > expected or key ~= math.floor(key) then return nil end
      count = count + 1
    end
    if count ~= expected then return nil end
    result[date] = {}
    for index = 1, expected do
      local occurrence = rows[index]
      if type(occurrence) ~= "table" or occurrence.date ~= date then return nil end
      result[date][index] = displayRow(occurrence)
    end
  end
  for date in pairs(counts) do if not result[date] then return nil end end
  return result
end

local function readProjectionPage(options, first, last, selectedDate, page)
  local ok, projection = pcall(options.getProjectionPage, first, last, selectedDate, page, PAGE_SIZE)
  if not ok then return projectionError("provider-exception") end
  if type(projection) ~= "table" then return projectionError("invalid-projection") end
  if projection.status == "error" then return projectionError("provider-error") end
  if projection.status ~= "ready" then
    return { status = STATUS_TEXT[projection.status] and projection.status or "unavailable" }
  end
  if type(projection.counts) ~= "table" or not validCount(projection.total)
    or not validCount(projection.selectedTotal) then return projectionError("invalid-counts") end
  local counts, sum = {}, 0
  for date, count in pairs(projection.counts) do
    if not Dibs.RaidCalendar.ValidateDate(date) or date < first or date > last
      or not validCount(count) or count < 1 then return projectionError("invalid-counts") end
    counts[date], sum = count, sum + count
  end
  if sum ~= projection.total or projection.selectedTotal ~= (counts[selectedDate] or 0) then
    return projectionError("invalid-counts")
  end
  local previews = readPreviews(projection.previews, counts, first, last)
  if not previews then return projectionError("invalid-previews") end
  local selectedTotal = projection.selectedTotal
  local current = math.max(1, math.min(math.ceil(selectedTotal / PAGE_SIZE), page))
  if projection.page ~= current then return projectionError("invalid-page") end
  if type(projection.occurrences) ~= "table" then return projectionError("invalid-occurrences") end
  local expected = math.min(PAGE_SIZE, math.max(0, selectedTotal - (current - 1) * PAGE_SIZE))
  local keys = 0
  for key in pairs(projection.occurrences) do
    if type(key) ~= "number" or key < 1 or key > expected or key ~= math.floor(key) then
      return projectionError("invalid-occurrences")
    end
    keys = keys + 1
  end
  if keys ~= expected then return projectionError("invalid-occurrences") end
  local result = { status = "ready", timeBasis = label(projection.timeBasis), counts = counts, previews = previews,
    total = projection.total, selectedTotal = selectedTotal, page = current, occurrences = {} }
  for index = 1, expected do
    local occurrence = projection.occurrences[index]
    if type(occurrence) ~= "table" or occurrence.date ~= selectedDate then
      return projectionError("invalid-occurrence")
    end
    result.occurrences[index] = displayRow(occurrence)
  end
  return result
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
    result.occurrences[#result.occurrences + 1] = displayRow(occurrence)
  end
  return result
end

local function compact(value, limit)
  value = tostring(value):gsub("[%c]", " ")
  if #value <= limit then return value end
  local last = limit - 3
  while last > 0 do
    local byte = value:byte(last + 1)
    if not byte or byte < 128 or byte > 191 then break end
    last = last - 1
  end
  return value:sub(1, last) .. "..."
end

local MARKER_SHORT = { START = "REGISTRATION_START_SHORT", END = "REGISTRATION_END_SHORT" }
local MARKER_DAY = { START = "REGISTRATION_ON_START", END = "REGISTRATION_ON_END" }
local MARKER_FALLBACK = { START = "Reg. opens", END = "Reg. closes" }
local MARKER_DAY_FALLBACK = { START = "Registration opens on this day.", END = "Registration closes on this day." }

-- Registration boundaries are derived by the caller, never stored here. Any
-- malformed list is ignored as a whole so a bad provider cannot place markers.
local function readMarkers(options, first, last)
  local source = options.registrationMarkers
  local result = {}
  if type(source) ~= "table" then return result end
  local seen = {}
  for key in pairs(source) do
    if type(key) ~= "number" or key < 1 or key > 2 or key ~= math.floor(key) then return {} end
  end
  for index = 1, 2 do
    local marker = source[index]
    if marker ~= nil then
      if type(marker) ~= "table" or not MARKER_SHORT[marker.kind] or seen[marker.kind]
        or not Dibs.RaidCalendar.ValidateDate(marker.date) then return {} end
      seen[marker.kind] = true
      if marker.date >= first and marker.date <= last then
        result[marker.date] = result[marker.date] or {}
        result[marker.date][#result[marker.date] + 1] = marker.kind
      end
    end
  end
  return result
end

local function dayText(cell, selectedDate, count, previews, markers)
  local heading = tostring(cell.day)
  if not cell.inMonth then heading = "(" .. heading .. ")" end
  if count then heading = heading .. " · " .. count end
  if selectedDate == cell.date then heading = "[" .. heading .. "]" end
  local lines, details = { heading }, {}
  for _, kind in ipairs(markers or {}) do
    local short = text(MARKER_SHORT[kind], MARKER_FALLBACK[kind])
    lines[#lines + 1] = compact(short, 16)
    details[#details + 1] = text(MARKER_DAY[kind], MARKER_DAY_FALLBACK[kind])
  end
  for _, occurrence in ipairs(previews or {}) do
    local time = occurrence.timeLabel:match("^(%d%d:%d%d)") or occurrence.timeLabel
    if occurrence.kind == "GUILD" then
      -- FR-081: the title is the whole identity of a guild occurrence in a
      -- compact cell; a second raid-shaped line would be noise.
      lines[#lines + 1] = compact(time .. " " .. occurrence.title, 16)
      details[#details + 1] = occurrence.timeLabel .. " — " .. occurrence.title
    else
      lines[#lines + 1] = compact(time .. " " .. occurrence.groupLabel, 16)
      lines[#lines + 1] = compact(occurrence.instanceLabel .. " · " .. occurrence.difficultyLabel, 16)
      details[#details + 1] = occurrence.timeLabel .. " — " .. occurrence.groupLabel
        .. " — " .. occurrence.instanceLabel .. " — " .. occurrence.difficultyLabel
    end
  end
  local remaining = (count or 0) - #(previews or {})
  if remaining > 0 and previews and #previews > 0 then
    lines[#lines + 1] = string.format(text("MORE", "+%d more"), remaining)
  end
  local help = text("SELECT_DAY", "Select day")
  if #details > 0 then help = help .. "\n" .. table.concat(details, "\n") end
  return table.concat(lines, "\n"), help
end

local function alignDayText(button)
  local font = button and button.frame and button.frame.GetFontString and button.frame:GetFontString()
  if not font or not font.GetNumPoints or not font.GetPoint or not font.ClearAllPoints or not font.SetPoint
    or not font.GetJustifyH or not font.SetJustifyH or not font.GetJustifyV or not font.SetJustifyV then return end
  local anchors = {}
  for index = 1, font:GetNumPoints() do
    local point, relativeTo, relativePoint, x, y = font:GetPoint(index)
    anchors[index] = { point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y }
  end
  local horizontal, vertical = font:GetJustifyH(), font:GetJustifyV()
  local wordWrap = font.GetWordWrap and font.SetWordWrap and font:GetWordWrap()
  local onRelease = button.OnRelease
  button.OnRelease = function(widget)
    font:ClearAllPoints()
    for _, anchor in ipairs(anchors) do
      font:SetPoint(anchor.point, anchor.relativeTo, anchor.relativePoint, anchor.x, anchor.y)
    end
    font:SetJustifyH(horizontal)
    font:SetJustifyV(vertical)
    if wordWrap ~= nil then font:SetWordWrap(wordWrap) end
    widget.OnRelease = onRelease
    if onRelease then onRelease(widget) end
  end
  font:ClearAllPoints()
  font:SetPoint("TOPLEFT", button.frame, "TOPLEFT", 5, -5)
  font:SetPoint("BOTTOMRIGHT", button.frame, "BOTTOMRIGHT", -5, 5)
  font:SetJustifyH("LEFT")
  font:SetJustifyV("TOP")
  if wordWrap ~= nil then font:SetWordWrap(false) end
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
  local requestedPage = type(state.page) == "number" and state.page == state.page
    and math.floor(state.page) or 1
  local projection, counts, previews, selected, rangeTotal, pageRows
  if type(options.getProjectionPage) == "function" then
    projection = readProjectionPage(options, first, last, state.selectedDate, math.max(1, requestedPage))
    counts, previews, selected = projection.counts or {}, projection.previews or {}, projection.selectedTotal or 0
    rangeTotal, pageRows = projection.total or 0, projection.occurrences
  else
    projection = readProjection(options, first, last)
    counts, previews, pageRows = {}, {}, {}
    for _, occurrence in ipairs(projection.occurrences or {}) do
      counts[occurrence.date] = (counts[occurrence.date] or 0) + 1
      previews[occurrence.date] = previews[occurrence.date] or {}
      if #previews[occurrence.date] < PREVIEW_SIZE then
        previews[occurrence.date][#previews[occurrence.date] + 1] = occurrence
      end
      if occurrence.date == state.selectedDate then pageRows[#pageRows + 1] = occurrence end
    end
    selected, rangeTotal = #pageRows, #(projection.occurrences or {})
  end
  local model = {
    status = projection.status, cells = cells, startDate = first, endDate = last,
    rows = {}, total = 0, pageCount = 1,
  }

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
    if rangeTotal == 0 then
      ui.AddLabel(shell, parent, text("EMPTY", "No sessions in this calendar range."), true)
    end
  end
  local weekdays = ui.AddInlineGroup(shell, parent)
  for index, name in ipairs(WEEKDAYS) do
    local widget = ui.AddLabel(shell, weekdays, text("WEEKDAY_" .. index, name), false)
    if widget and widget.SetRelativeWidth then widget:SetRelativeWidth(1 / 7 - 0.0001) end
  end
  local markers = readMarkers(options, first, last)
  for week = 0, 5 do
    local row = ui.AddInlineGroup(shell, parent)
    for column = 1, 7 do
      local cell = cells[week * 7 + column]
      local caption, help = dayText(cell, state.selectedDate, counts[cell.date], previews[cell.date], markers[cell.date])
      local button = ui.AddButton(shell, row, caption, function()
        state.selectedDate, state.page = cell.date, 1
        -- FR-085: the count travels with the notification so the controller
        -- can offer direct creation on empty days without re-reading the
        -- projection; nil means the count is unknown, never zero.
        notify(options, "onSelectDay", cell.date, counts[cell.date], projection.status)
        if markers[cell.date] and type(options.onRegistrationDay) == "function" then
          options.onRegistrationDay(cell.date)
          return
        end
        requestRefresh(options)
      end)
      if button and button.SetAutoWidth then button:SetAutoWidth(false) end
      if button and button.SetHeight then button:SetHeight(CELL_HEIGHT) end
      if button and button.SetRelativeWidth then button:SetRelativeWidth(1 / 7 - 0.0001) end
      alignDayText(button)
      ui.AttachHelp(button, cell.date, help)
    end
  end
  ui.AddHeader(shell, parent, text("SESSIONS", "Sessions") .. " — " .. state.selectedDate)
  for _, kind in ipairs(markers[state.selectedDate] or {}) do
    ui.AddLabel(shell, parent, text(MARKER_DAY[kind], MARKER_DAY_FALLBACK[kind]), true)
  end
  if projection.status ~= "ready" then return model end
  if state.selectedDate < first or state.selectedDate > last then
    ui.AddLabel(shell, parent, text("OUTSIDE_RANGE", "Selected day is outside the visible range."), true)
    return model
  end
  if selected == 0 then
    ui.AddLabel(shell, parent, text("EMPTY_DAY", "No sessions on this day."), true)
    return model
  end
  model.total, model.pageCount = selected, math.ceil(selected / PAGE_SIZE)
  state.page = projection.page or math.max(1, math.min(model.pageCount, requestedPage))
  model.page = state.page
  local offset = projection.page and 0 or (state.page - 1) * PAGE_SIZE
  for index = offset + 1, math.min(offset + PAGE_SIZE, #pageRows) do
    local event = pageRows[index]
    model.rows[#model.rows + 1] = { event.groupLabel, event.instanceLabel, event.timeLabel, event.difficultyLabel,
      date = event.date, startMinutes = event.startMinutes, durationMinutes = event.durationMinutes,
      groupLabel = event.groupLabel, instanceLabel = event.instanceLabel,
      timeLabel = event.timeLabel, difficultyLabel = event.difficultyLabel,
      eventId = event.eventId, seriesId = event.seriesId, originalDate = event.originalDate }
  end
  ui.AddTable(shell, parent, {
    { title = text("GROUP", "Group"), width = 140 },
    { title = text("INSTANCE", "Raid"), width = 180 },
    { title = text("TIME", "Time"), width = 100 },
    { title = text("DIFFICULTY", "Difficulty"), width = 100 },
  }, model.rows, 180, nil, { fluidColumns = true, disableContextMenu = true,
    onRowClick = type(options.onEventClick) ~= "function" and nil or function(row)
      if type(row) ~= "table" or type(row.date) ~= "string" then return end
      options.onEventClick(row)
    end })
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
