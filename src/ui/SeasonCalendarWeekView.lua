-- Read-only Midnight week-grid component; load after RaidCalendar, AceGUI and
-- SeasonCalendar. Public namespace: Dibs.SeasonCalendarWeekView.
-- Render(shell, parent, state, options) owns only state.weekAnchor; the caller
-- owns/reuses state, releases the old parent's children and rerenders on
-- options.onRefresh(). Other state fields are untouched.
-- Required: state.weekAnchor ISO date (normalized in place to the ISO Monday
-- of its week) and options.getProjection(firstISO, lastISO) honoring the exact
-- SeasonCalendarView contract. Occurrence rows may additionally carry
-- startMinutes (0..1439) and durationMinutes (positive integers); rows without
-- a valid startMinutes are listed as unknown-time sessions below the grid
-- rather than positioned by invention. FR-075/076/077.
-- Optional options.onSlotClick(dateISO, minutes) is offered only when supplied
-- (editable contexts); minutes is snapped to 30. Optional
-- options.onEventClick(occurrence) receives the display row of a clicked block.
-- No edit actions or permissions are granted, no services/ledger/WoW clocks
-- called. Events are never moved or resized in the grid.
local Dibs = _G.Dibs
local WeekView = {}
Dibs.SeasonCalendarWeekView = WeekView

local HOUR_HEIGHT = 40
local DAY_WIDTH = 96
local TIME_WIDTH = 44
local GRID_HOURS = 24
local MIN_BLOCK_HEIGHT = 18
local SNAP_MINUTES = 30
local HEADER_HEIGHT = 30
local WEEKDAYS = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
local STATUS_TEXT = {
  missing = "Calendar data missing.",
  unavailable = "Calendar unavailable.",
  stale = "Calendar data is stale.",
  conflicted = "Calendar data has unresolved conflicts.",
  error = "Calendar could not be displayed.",
}

local function text(key, fallback)
  local value = Dibs.L and Dibs.L["SEASON_CALENDAR_WEEK_" .. key]
  return type(value) == "string" and value or fallback
end

local function notify(options, callback, ...)
  if type(options[callback]) == "function" then options[callback](...) end
end

local function requestRefresh(options)
  notify(options, "onRefresh")
end

-- Returns the ISO Monday of the week containing date, or nil, reason.
function WeekView.GetWeekStart(date)
  local calendar = Dibs.RaidCalendar
  if not calendar or type(calendar.GetWeekday) ~= "function" or type(calendar.AddDays) ~= "function" then
    return nil, "dependencies-unavailable"
  end
  local weekday, reason = calendar.GetWeekday(date)
  if not weekday then return nil, reason end
  return calendar.AddDays(date, 1 - weekday)
end

-- Deterministic overlap layout for one day. events is a dense array of rows
-- with numeric startMinutes/durationMinutes. Returns a table keyed by input
-- index holding { column = 1..columns, columns = clusterWidth }. Events are
-- processed in a stable order (start, longer first, input order) so equal
-- inputs always produce equal layouts; simultaneous events share the day width.
function WeekView.AssignColumns(events)
  local order = {}
  for index in ipairs(events) do order[#order + 1] = index end
  table.sort(order, function(left, right)
    local a, b = events[left], events[right]
    local aEnd = a.startMinutes + math.max(tonumber(a.durationMinutes) or 0, 1)
    local bEnd = b.startMinutes + math.max(tonumber(b.durationMinutes) or 0, 1)
    if a.startMinutes ~= b.startMinutes then return a.startMinutes < b.startMinutes end
    if aEnd ~= bEnd then return aEnd > bEnd end
    return left < right
  end)
  local result = {}
  local clusterEnds, clusterWidth, clusterMaxEnd = {}, 0, -1
  local current = {}
  local function flush()
    for _, index in ipairs(current) do
      result[index].columns = clusterWidth
    end
    current = {}
  end
  for _, index in ipairs(order) do
    local event = events[index]
    local duration = math.max(tonumber(event.durationMinutes) or 0, 1)
    local ends = event.startMinutes + duration
    if event.startMinutes >= clusterMaxEnd then
      flush()
      clusterEnds, clusterWidth, clusterMaxEnd = {}, 0, -1
    end
    if ends > clusterMaxEnd then clusterMaxEnd = ends end
    local column = nil
    for candidate = 1, clusterWidth do
      if (clusterEnds[candidate] or 0) <= event.startMinutes then column = candidate break end
    end
    if not column then
      clusterWidth = clusterWidth + 1
      column = clusterWidth
    end
    clusterEnds[column] = ends
    result[index] = { column = column, columns = 1 }
    current[#current + 1] = index
  end
  flush()
  return result
end

-- Pixel geometry for one block within the grid content frame.
function WeekView.BlockGeometry(dayIndex, startMinutes, durationMinutes, column, columns)
  local width = math.floor((DAY_WIDTH - 2) / math.max(columns, 1))
  local x = TIME_WIDTH + (dayIndex - 1) * DAY_WIDTH + (column - 1) * width
  -- Blocks live inside the scrollable grid whose origin is the first hour row;
  -- the fixed day captions are a separate strip outside the scroll viewport.
  local y = math.floor(startMinutes / 60 * HOUR_HEIGHT)
  local height = math.max(math.floor(durationMinutes / 60 * HOUR_HEIGHT), MIN_BLOCK_HEIGHT)
  return x, y, width - 1, height
end

local function validMinutes(value)
  return type(value) == "number" and value == value and value >= 0 and value < 1440 and math.floor(value) == value
end

local function positionFrame(widget, x, y, width, height)
  if not widget or not widget.frame then return end
  local frame = widget.frame
  if frame.ClearAllPoints then frame:ClearAllPoints() end
  if frame.SetPoint and frame.GetParent then frame:SetPoint("TOPLEFT", frame:GetParent(), "TOPLEFT", x, -y) end
  if frame.SetWidth then frame:SetWidth(width) end
  if frame.SetHeight then frame:SetHeight(height) end
end

local function registerAbsoluteLayout(gui)
  if type(gui) ~= "table" or type(gui.RegisterLayout) ~= "function" then return false end
  local ok = pcall(gui.RegisterLayout, gui, "DibsAbsolute", function(content, children)
    for index = 1, #children do
      if children[index].frame and children[index].frame.Show then children[index].frame:Show() end
    end
    local height = content.obj and content.obj._dibsAbsoluteHeight or 0
    if content.obj and content.obj.LayoutFinished then
      pcall(content.obj.LayoutFinished, content.obj, nil, height)
    end
  end)
  return ok == true
end

function WeekView.Render(shell, parent, state, options)
  local calendar, ui = Dibs.RaidCalendar, Dibs.AceGUI
  if not calendar or not ui then return nil, "dependencies-unavailable" end
  if type(state) ~= "table" or type(options) ~= "table"
    or type(state.weekAnchor) ~= "string" or type(options.getProjection) ~= "function" then
    return nil, "invalid-parameters"
  end
  local monday, reason = WeekView.GetWeekStart(state.weekAnchor)
  if not monday then return nil, reason end
  state.weekAnchor = monday
  local sunday = calendar.AddDays(monday, 6)
  if not sunday then return nil, "invalid-range" end
  if not shell or not shell.gui or not registerAbsoluteLayout(shell.gui) then
    return nil, "dependencies-unavailable"
  end

  local projection = options.getProjection(monday, sunday)
  if type(projection) ~= "table" or type(projection.status) ~= "string" then
    projection = { status = "error" }
  end
  local model = { status = projection.status, startDate = monday, endDate = sunday, rows = {} }

  local navigation = ui.AddInlineGroup(shell, parent)
  local function weekButton(offset, title)
    local target = calendar.AddDays(monday, offset)
    local button = ui.AddButton(shell, navigation, title, function()
      if not target then return end
      state.weekAnchor = target
      notify(options, "onNavigateWeek", target)
      requestRefresh(options)
    end)
    if button and button.SetDisabled then button:SetDisabled(not target) end
  end
  weekButton(-7, text("PREVIOUS_WEEK", "Previous week"))
  ui.AddLabel(shell, navigation, monday .. " - " .. sunday, false)
  weekButton(7, text("NEXT_WEEK", "Next week"))

  if projection.status ~= "ready" then
    ui.AddLabel(shell, parent, text(string.upper(projection.status), STATUS_TEXT[projection.status]), true)
    return model
  end
  ui.AddLabel(shell, parent, text("TIME_BASIS", "Time basis:") .. " " .. tostring(projection.timeBasis), true)

  -- Bucket occurrences per day; rows without structured time stay unknown.
  local days, unknown = {}, {}
  for index = 1, 7 do days[index] = {} end
  local total = 0
  for _, occurrence in ipairs(projection.occurrences or {}) do
    if type(occurrence.date) == "string" and occurrence.date >= monday and occurrence.date <= sunday then
      total = total + 1
      local dayIndex = nil
      for index = 1, 7 do
        if calendar.AddDays(monday, index - 1) == occurrence.date then dayIndex = index break end
      end
      if dayIndex then
        if validMinutes(occurrence.startMinutes) and tonumber(occurrence.durationMinutes) then
          local rows = days[dayIndex]
          rows[#rows + 1] = occurrence
        else
          unknown[#unknown + 1] = occurrence
        end
      end
    end
  end
  if total == 0 then
    ui.AddLabel(shell, parent, text("EMPTY", "No sessions in this calendar range."), true)
  end

  -- Fixed day-header strip above the scroll viewport, aligned with the day
  -- columns below: scrolling the grid never hides the weekday captions.
  local markers = {}
  for _, marker in ipairs(options.registrationMarkers or {}) do
    if type(marker) == "table" and type(marker.date) == "string" then markers[marker.date] = marker.kind end
  end
  local headerStrip = ui.Create(shell, "SimpleGroup", parent)
  if headerStrip then
    if headerStrip.SetFullWidth then headerStrip:SetFullWidth(true) end
    headerStrip._dibsAbsoluteHeight = HEADER_HEIGHT
    if headerStrip.SetLayout then headerStrip:SetLayout("DibsAbsolute") end
    if headerStrip.frame and headerStrip.frame.SetHeight then headerStrip.frame:SetHeight(HEADER_HEIGHT) end
    for dayIndex = 1, 7 do
      local dateISO = calendar.AddDays(monday, dayIndex - 1)
      local caption = text("WEEKDAY_" .. dayIndex, WEEKDAYS[dayIndex]) .. " " .. tostring(dateISO):sub(6)
      if markers[dateISO] then
        caption = caption .. " " .. text("MARKER_" .. tostring(markers[dateISO]), "[registration]")
      end
      local header = ui.AddLabel(shell, headerStrip, caption, false)
      positionFrame(header, TIME_WIDTH + (dayIndex - 1) * DAY_WIDTH + 2, 2, DAY_WIDTH - 4, HEADER_HEIGHT - 4)
    end
  end

  local contentHeight = GRID_HOURS * HOUR_HEIGHT
  local scroll = ui.AddScrollableList(shell, parent, 480, 240) or parent
  local host = ui.Create(shell, "SimpleGroup", scroll)
  if not host then return model end
  if host.SetFullWidth then host:SetFullWidth(true) end
  host._dibsAbsoluteHeight = contentHeight
  if host.SetLayout then host:SetLayout("DibsAbsolute") end
  if host.frame and host.frame.SetHeight then host.frame:SetHeight(contentHeight) end

  -- Hour labels along the left gutter.
  for hour = 0, GRID_HOURS - 1 do
    local label = ui.AddLabel(shell, host, string.format("%02d:00", hour), false)
    positionFrame(label, 2, hour * HOUR_HEIGHT + 2, TIME_WIDTH - 4, 14)
  end

  local editable = type(options.onSlotClick) == "function"

  for dayIndex = 1, 7 do
    local dateISO = calendar.AddDays(monday, dayIndex - 1)
    local columnX = TIME_WIDTH + (dayIndex - 1) * DAY_WIDTH

    local columnTop = 0
    local columnRef
    local column = ui.AddButton(shell, host, "", function()
      -- Empty-slot click: derive the time from the cursor height, snapped.
      if not editable or not columnRef or not columnRef.frame then return end
      local frame = columnRef.frame
      if type(GetCursorPosition) ~= "function" or not frame.GetTop or not frame.GetEffectiveScale then return end
      local _, cursorY = GetCursorPosition()
      local scale = frame:GetEffectiveScale()
      if not scale or scale == 0 or not cursorY then return end
      local top = frame:GetTop()
      if not top then return end
      local relY = top - cursorY / scale
      if not relY or relY < 0 then return end
      local minutes = math.floor(relY / HOUR_HEIGHT * 60 / SNAP_MINUTES) * SNAP_MINUTES
      if minutes >= 0 and minutes < 1440 then options.onSlotClick(dateISO, minutes) end
    end)
    columnRef = column
    positionFrame(column, columnX + 1, columnTop, DAY_WIDTH - 3, contentHeight - columnTop)

    local rows = days[dayIndex]
    table.sort(rows, function(a, b)
      if a.startMinutes ~= b.startMinutes then return a.startMinutes < b.startMinutes end
      return tostring(a.groupLabel) < tostring(b.groupLabel)
    end)
    local layout = WeekView.AssignColumns(rows)
    for index, occurrence in ipairs(rows) do
      local assigned = layout[index] or { column = 1, columns = 1 }
      local x, y, width, height = WeekView.BlockGeometry(dayIndex, occurrence.startMinutes,
        tonumber(occurrence.durationMinutes) or 60, assigned.column, assigned.columns)
      -- FR-081: guild blocks show their title alone — the kind tag and an
      -- empty difficulty line would be noise in a width-constrained block.
      local blockText = tostring(occurrence.timeLabel or "?") .. "\n"
      if occurrence.kind == "GUILD" then
        blockText = blockText .. tostring(occurrence.title or occurrence.instanceLabel
          or text("UNKNOWN", "Unknown"))
      else
        blockText = blockText .. tostring(occurrence.groupLabel or text("UNKNOWN", "Unknown")) .. " - "
          .. tostring(occurrence.instanceLabel or text("UNKNOWN", "Unknown"))
        if occurrence.difficultyLabel then
          blockText = blockText .. "\n" .. tostring(occurrence.difficultyLabel)
        end
      end
      local block = ui.AddButton(shell, host, blockText, function()
        notify(options, "onEventClick", occurrence)
      end)
      positionFrame(block, x + 1, y, width - 1, height)
      ui.AttachHelp(block, dateISO, blockText)
    end
  end

  if #unknown > 0 then
    ui.AddHeader(shell, parent, text("UNKNOWN_TIME", "Sessions with unknown time"))
    for _, occurrence in ipairs(unknown) do
      ui.AddLabel(shell, parent, tostring(occurrence.date) .. " - " .. tostring(occurrence.timeLabel) .. " - "
        .. tostring(occurrence.groupLabel or "?") .. " - " .. tostring(occurrence.instanceLabel or "?"), true)
    end
  end
  return model
end
