-- Unmounted composition. Load after AceGUI, RaidCalendar, SeasonCalendarView
-- and SeasonCalendarEditor. Nothing here supplies authority or writes a store.
--
-- NewState(year, month, selectedDate?) returns a presentation state.
-- Render(shell, parent, state, options) expects the caller to release children
-- and rerender on onRefresh(). Required options:
--   getProjection(firstISO, lastISO): the exact SeasonCalendarView contract
--   getEventPage(date, page, 10): {status="ready", total=N, events={
--     {id=string, revision=positiveInteger, label=string, data=EVENT}, ...}}
--   groups, instances: ID-to-label maps; onRefresh: function.
-- Other event-page statuses are missing/unavailable/stale/conflicted/error.
-- Pages are dense and contain exactly the requested slice. EVENT contains only
-- groupId, instanceId, date, time, timeBasis, duration, difficulty. The provider
-- supplies only punctual events, never recurring occurrences or cancelled rows.
-- Optional mutation callbacks, shown only when supplied:
--   onCreateGroup(name), onCreateInstance(name), onCreateEvent(event),
--   onCreateSeries(series),
--   onEditEvent(id, expectedRevision, event), onCancelEvent(id, expectedRevision)
-- SERIES contains groupId, instanceId, startDate, optional endDate, weekday
-- (ISO Monday=1..Sunday=7), time, timeBasis, duration, difficulty. Frequency
-- is always weekly.
--
-- Optional recurring-edit adapter (all reads are scope/authority checked by the
-- caller; missing or invalid evidence never enables editing):
-- getRecurringPage(displayDate,page,10) -> {status="ready",total=N,items={
--   {seriesId,originalDate,date,label},...}}. Items are a dense page of visible,
--   non-cancelled occurrences; date is the displayed date (possibly moved).
-- getRecurringDetail(seriesId,originalDate) -> {status="ready",seriesId,
--   originalDate,guildKey,seasonId,seriesRevision,exceptionState="absent"|"present",
--   occurrenceRevision,series=SERIES,occurrence=EVENT}. The adapter explicitly
--   proves absence with revision 0; a present exception has positive revision.
--   occurrence is the current effective EVENT, inheriting group/instance.
--   Reads must use the active guild/season and include moved exceptions.
-- Optional onEditOccurrence(request), onEditFuture(request), onEditSeries(request)
-- receive {guildKey,seasonId,seriesId,originalDate,seriesRevision,occurrenceRevision,exceptionState,
--   data}. For occurrence data is {date,time,timeBasis,duration,difficulty};
--   for future/series data is SERIES, future startDate equals originalDate.
-- The adapter must atomically revalidate both revisions and scope, obtain a
-- unique operation ID, then submit OCCURRENCE (id seriesId#originalDate,
-- expectedRevision=occurrenceRevision, cancelled=false and seriesRevision),
-- SERIES_FUTURE (expectedRevision=seriesRevision, cutDate=originalDate, unique
-- successorId, successor=data), or SERIES (expectedRevision=seriesRevision).
-- GetSeriesDetails can provide the evidence. SERIES and SERIES_FUTURE accept
-- exceptionGuard={seriesId=seriesId, originalDate=originalDate,
-- expectedRevision=occurrenceRevision}; pass it to enforce this precondition
-- atomically, or recheck immediately before ApplyLocalOperation without yield.
-- Preserve exceptions and propagate conflicts/pending; never infer revisions or
-- treat these UI prechecks as authority or an atomic transaction.
-- Return true only on committed success; nil/false, code means failure or
-- pending. Callers must validate authority, scope, revision and references,
-- generate operation IDs and handle idempotency; callbacks may fail closed.
-- PENDING or an exception locks all mutations and the draft across navigation
-- and rerenders. Retain the state; call ResolvePending(state, committed, code)
-- only after independently establishing the definitive outcome, then rerender.
-- An exception does not prove a write failed; never retry an uncertain write.
-- Keep this volatile state across navigation and reopening. The caller must
-- durably reconcile unresolved writes if the UI state or session is destroyed.
-- For an editor owned by this controller, resolve only via Controller, not Editor.
-- The callback owner retains operation identity and outcome evidence. A
-- non-PENDING failure must prove no commit; otherwise it must return PENDING.
-- Group and instance creation also permits "missing" for initial bootstrap;
-- this does not change the displayed projection status or grant authority.
-- Event IDs/revisions are copied from the provider, never fabricated. Editing
-- and cancellation recheck the selected page and revision before submission.
local Dibs = _G.Dibs
local Controller = {}
Dibs.SeasonCalendarController = Controller

local PAGE_SIZE = 10
local MAX_TOTAL = 2147483647
-- FR-081: the lists union raid and guild fields; absent fields compare and
-- copy as nil on both sides, so raid flows are byte-identical while guild
-- titles, descriptions and occurrence kind mirrors survive the whole chain.
local EVENT_FIELDS = { "kind", "title", "description", "groupId", "instanceId", "date",
  "time", "timeBasis", "duration", "difficulty" }
local SERIES_FIELDS = { "kind", "title", "description", "groupId", "instanceId", "startDate",
  "endDate", "weekday", "time", "timeBasis", "duration", "difficulty" }
local STATUS = {
  missing = "Calendar data missing.", unavailable = "Calendar unavailable.",
  stale = "Calendar data is stale.", conflicted = "Calendar data has unresolved conflicts.",
  error = "Calendar could not be displayed.",
}

local function text(key, fallback)
  local value = Dibs.L and Dibs.L["SEASON_CALENDAR_CONTROLLER_" .. key]
  return type(value) == "string" and value ~= "" and value or fallback
end

local function copyEvent(data)
  local result = {}
  for _, key in ipairs(EVENT_FIELDS) do result[key] = data[key] end
  return result
end

local function copyFields(data, fields)
  local result = {}
  for _, key in ipairs(fields) do result[key] = data[key] end
  return result
end

local function sameFields(left, right, fields)
  if type(left) ~= "table" or type(right) ~= "table" then return false end
  for _, key in ipairs(fields) do
    local a, b = left[key], right[key]
    if key == "duration" then a, b = tonumber(a), tonumber(b) end
    if key == "endDate" then
      if a == "" then a = nil end
      if b == "" then b = nil end
    end
    if a ~= b then return false end
  end
  return true
end

local function sameEvent(left, right)
  if type(left) ~= "table" or type(right) ~= "table" then return false end
  for _, field in ipairs(EVENT_FIELDS) do
    local a, b = left[field], right[field]
    if field == "duration" then a, b = tonumber(a), tonumber(b) end
    if a ~= b then return false end
  end
  return true
end

local function validInteger(number, low, high)
  return type(number) == "number" and number >= low and number <= high and number == math.floor(number)
end

local function validText(value, max)
  return type(value) == "string" and #value > 0 and #value <= max
    and value:match("%S") ~= nil and not value:find("[%c]")
end

local function validId(value)
  return validText(value, 96) and value:match("^[%w_%.%-:]+$") ~= nil
end

local function logError(code)
  if Dibs.DebugLogs and type(Dibs.DebugLogs.Add) == "function" then
    pcall(Dibs.DebugLogs.Add, "ui", 1, code or "SEASON_CALENDAR_CONTROLLER_CALLBACK_ERROR")
  end
end

function Controller.NewState(year, month, selectedDate)
  local calendar = Dibs.RaidCalendar
  if not calendar then return nil, "dependencies-unavailable" end
  local grid, reason = calendar.GetMonthGrid(year, month, 1)
  if not grid then return nil, reason end
  if selectedDate ~= nil and not calendar.ValidateDate(selectedDate) then return nil, "invalid-selected-date" end
  return {
    screen = "calendar", calendar = { year = year, month = month, selectedDate = selectedDate },
    eventPage = 1, recurringPage = 1, groupName = "", instanceName = "",
  }
end

local function readProjection(options, first, last)
  local ok, projection = pcall(options.getProjection, first, last)
  if not ok then logError(); return nil, "error" end
  if type(projection) ~= "table" then return nil, "error" end
  if projection.status ~= "ready" then return nil, STATUS[projection.status] and projection.status or "unavailable" end
  if type(projection.occurrences) ~= "table" then return nil, "error" end
  local count, maximum = 0, 0
  for index in pairs(projection.occurrences) do
    if not validInteger(index, 1, MAX_TOTAL) then return nil, "error" end
    count, maximum = count + 1, math.max(maximum, index)
  end
  if count ~= maximum then return nil, "error" end
  for _, event in ipairs(projection.occurrences) do
    if type(event) ~= "table" or not Dibs.RaidCalendar.ValidateDate(event.date)
      or event.date < first or event.date > last then return nil, "error" end
  end
  return projection, "ready"
end

local function projectionStatus(state, options)
  local grid = Dibs.RaidCalendar.GetMonthGrid(state.calendar.year, state.calendar.month, 1)
  if not grid then return "error" end
  local _, status = readProjection(options, grid[1].date, grid[42].date)
  return status
end

local function statusMessage(status)
  return text("STATUS_" .. string.upper(status), STATUS[status] or STATUS.unavailable)
end

local function readPage(state, options)
  local date = state.calendar.selectedDate
  if not Dibs.RaidCalendar.ValidateDate(date) then return nil, "unavailable" end
  local ok, page = pcall(options.getEventPage, date, state.eventPage, PAGE_SIZE)
  if not ok then logError(); return nil, "error" end
  if type(page) ~= "table" then return nil, "error" end
  if page.status ~= "ready" then return nil, STATUS[page.status] and page.status or "unavailable" end
  if not validInteger(page.total, 0, MAX_TOTAL) or type(page.events) ~= "table" then return nil, "error" end
  local maxPage = math.max(1, math.ceil(page.total / PAGE_SIZE))
  if state.eventPage > maxPage then return nil, "error" end
  local expected = math.min(PAGE_SIZE, math.max(0, page.total - (state.eventPage - 1) * PAGE_SIZE))
  local events, seen, count = {}, {}, 0
  for key in pairs(page.events) do
    if not validInteger(key, 1, expected) then return nil, "error" end
    count = count + 1
  end
  if count ~= expected then return nil, "error" end
  for index = 1, expected do
    local row = page.events[index]
    if type(row) ~= "table" or not validId(row.id) or seen[row.id]
      or not validInteger(row.revision, 1, MAX_TOTAL) or not validText(row.label, 160)
      or type(row.data) ~= "table" or row.data.date ~= date then return nil, "error" end
    -- FR-081: validation is conditional on kind, never weakened — raid rows
    -- keep the whole structural contract and forbid titles, guild rows require
    -- their title and forbid raid references, exactly like the service.
    local guildRow = row.data.kind == "GUILD"
    for _, field in ipairs(EVENT_FIELDS) do
      local value = row.data[field]
      if field == "kind" then
        if value ~= nil and value ~= "GUILD" then return nil, "error" end
      elseif field == "title" then
        if guildRow and type(value) ~= "string" then return nil, "error" end
        if not guildRow and value ~= nil then return nil, "error" end
      elseif field == "description" then
        if value ~= nil and (not guildRow or type(value) ~= "string") then return nil, "error" end
      elseif field == "groupId" or field == "instanceId" or field == "difficulty" then
        if guildRow and value ~= nil then return nil, "error" end
        if not guildRow and type(value) ~= "string" then return nil, "error" end
      elseif field == "duration" then
        if not validInteger(value, 1, 1440) then return nil, "error" end
      elseif type(value) ~= "string" then return nil, "error" end
    end
    seen[row.id] = true
    events[index] = { id = row.id, revision = row.revision, label = row.label, data = copyEvent(row.data) }
  end
  return { events = events, total = page.total, maxPage = maxPage }
end

local function findSelected(page, selected)
  if not page or not selected then return nil end
  for _, row in ipairs(page.events) do
    if row.id == selected.id and row.revision == selected.revision then return row end
  end
end

local function checkSelected(state, options, selected)
  local checkState = state
  if selected and selected.date and selected.page and selected.year and selected.month then
    checkState = {
      calendar = { year = selected.year, month = selected.month, selectedDate = selected.date },
      eventPage = selected.page,
    }
  end
  local status = projectionStatus(checkState, options)
  if status ~= "ready" then return nil, statusMessage(status) end
  local page, errorStatus = readPage(checkState, options)
  if not page then return nil, statusMessage(errorStatus) end
  local current = findSelected(page, selected)
  if not current then return nil, text("REVISION_CONFLICT", "The selected session changed or is no longer available. Select it again.") end
  return current
end

local function readRecurringPage(state, options)
  if type(options.getRecurringPage) ~= "function" or not validInteger(state.recurringPage, 1, MAX_TOTAL)
    or not Dibs.RaidCalendar.ValidateDate(state.calendar.selectedDate) then return nil, "unavailable" end
  local ok, page = pcall(options.getRecurringPage, state.calendar.selectedDate, state.recurringPage, PAGE_SIZE)
  if not ok then logError(); return nil, "error" end
  if type(page) ~= "table" then return nil, "error" end
  if page.status ~= "ready" then return nil, STATUS[page.status] and page.status or "unavailable" end
  if not validInteger(page.total, 0, MAX_TOTAL) or type(page.items) ~= "table" then return nil, "error" end
  local maxPage = math.max(1, math.ceil(page.total / PAGE_SIZE))
  if state.recurringPage > maxPage then return nil, "error" end
  local expected = math.min(PAGE_SIZE, math.max(0, page.total - (state.recurringPage - 1) * PAGE_SIZE))
  local count, seen, items = 0, {}, {}
  for key in pairs(page.items) do
    if not validInteger(key, 1, expected) then return nil, "error" end
    count = count + 1
  end
  if count ~= expected then return nil, "error" end
  for index = 1, expected do
    local item = page.items[index]
    if type(item) ~= "table" or not validId(item.seriesId) or not validText(item.label, 160)
      or not Dibs.RaidCalendar.ValidateDate(item.originalDate) or item.date ~= state.calendar.selectedDate then
      return nil, "error"
    end
    local key = item.seriesId .. "#" .. item.originalDate
    if seen[key] then return nil, "error" end
    seen[key] = true
    items[index] = { seriesId = item.seriesId, originalDate = item.originalDate, date = item.date, label = item.label }
  end
  return { items = items, total = page.total, maxPage = maxPage }
end

local function validSchedule(data)
  local hour = type(data.time) == "string" and data.time:match("^([0-2][0-9]):[0-5][0-9]$")
  return hour ~= nil and tonumber(hour) <= 23 and validText(data.timeBasis, 80)
    and validInteger(data.duration, 1, 1440)
    and (data.difficulty == "NORMAL" or data.difficulty == "HEROIC" or data.difficulty == "MYTHIC")
end

-- FR-081: guild series and occurrences share the timetable contract without
-- the difficulty, which structurally cannot exist for them.
local function validGuildTimetable(data)
  local hour = type(data.time) == "string" and data.time:match("^([0-2][0-9]):[0-5][0-9]$")
  return hour ~= nil and tonumber(hour) <= 23 and validText(data.timeBasis, 80)
    and validInteger(data.duration, 1, 1440) and data.difficulty == nil
end

local function readRecurringDetail(options, selected)
  if type(options.getRecurringDetail) ~= "function" or type(selected) ~= "table" then return nil, "unavailable" end
  local ok, detail = pcall(options.getRecurringDetail, selected.seriesId, selected.originalDate)
  if not ok then logError(); return nil, "error" end
  if type(detail) ~= "table" then return nil, "error" end
  if detail.status ~= "ready" then return nil, STATUS[detail.status] and detail.status or "unavailable" end
  local rule, occurrence, civil = detail.series, detail.occurrence, Dibs.RaidCalendar
  if detail.seriesId ~= selected.seriesId or detail.originalDate ~= selected.originalDate
    or not validText(detail.guildKey, 256) or not validId(detail.seasonId)
    or not validInteger(detail.seriesRevision, 1, MAX_TOTAL)
    or not validInteger(detail.occurrenceRevision, 0, MAX_TOTAL)
    or not ((detail.exceptionState == "absent" and detail.occurrenceRevision == 0)
      or (detail.exceptionState == "present" and detail.occurrenceRevision > 0))
    or type(rule) ~= "table" or type(occurrence) ~= "table"
    or not civil.ValidateDate(rule.startDate)
    or (rule.endDate ~= nil and (not civil.ValidateDate(rule.endDate) or rule.endDate < rule.startDate))
    or not validInteger(rule.weekday, 1, 7)
    or not civil.ValidateDate(detail.originalDate) or detail.originalDate < rule.startDate
    or (rule.endDate ~= nil and detail.originalDate > rule.endDate)
    or type(civil.GetWeekday) ~= "function" or civil.GetWeekday(detail.originalDate) ~= rule.weekday
    or occurrence.groupId ~= rule.groupId or occurrence.instanceId ~= rule.instanceId
    or not civil.ValidateDate(occurrence.date) or occurrence.date ~= selected.date then
    return nil, "error"
  end
  -- FR-081: reference and schedule validation is kind-conditional, never
  -- weakened — raid series require group/instance and the raid schedule,
  -- guild series forbid them and require the guild timetable and title.
  local guildSeries = rule.kind == "GUILD"
  if guildSeries then
    if rule.groupId ~= nil or rule.instanceId ~= nil or not validText(rule.title, 160)
      or not validGuildTimetable(rule) or not validGuildTimetable(occurrence) then
      return nil, "error"
    end
  elseif rule.kind ~= nil
    or not validId(rule.groupId) or not validId(rule.instanceId)
    or not validSchedule(rule) or not validSchedule(occurrence) then
    return nil, "error"
  end
  if detail.exceptionState == "absent"
    and (occurrence.date ~= detail.originalDate or occurrence.time ~= rule.time
      or occurrence.timeBasis ~= rule.timeBasis or occurrence.duration ~= rule.duration
      or occurrence.difficulty ~= rule.difficulty) then return nil, "error" end
  return {
    seriesId = detail.seriesId, originalDate = detail.originalDate, date = occurrence.date,
    guildKey = detail.guildKey, seasonId = detail.seasonId,
    seriesRevision = detail.seriesRevision, occurrenceRevision = detail.occurrenceRevision,
    exceptionState = detail.exceptionState, series = copyFields(rule, SERIES_FIELDS),
    occurrence = copyEvent(occurrence),
  }
end

local function checkRecurring(state, options, target)
  if type(target) ~= "table" then return nil, statusMessage("unavailable") end
  local checkState = { calendar = { year = target.year, month = target.month } }
  local status = projectionStatus(checkState, options)
  if status ~= "ready" then return nil, statusMessage(status) end
  local detail, problem = readRecurringDetail(options, target)
  if not detail then return nil, statusMessage(problem) end
  if detail.guildKey ~= target.guildKey or detail.seasonId ~= target.seasonId
    or detail.seriesRevision ~= target.seriesRevision or detail.occurrenceRevision ~= target.occurrenceRevision
    or detail.exceptionState ~= target.exceptionState
    or not sameFields(detail.series, target.series, SERIES_FIELDS)
    or not sameFields(detail.occurrence, target.occurrence, EVENT_FIELDS) then
    return nil, text("RECURRING_CONFLICT", "The series or occurrence changed. Select it again.")
  end
  return detail
end

local function serviceMessage(code)
  local suffix = type(code) == "string" and #code <= 64 and code:match("^[%w_%-]+$") and " (" .. code .. ")" or ""
  return text("ERROR_SERVICE", "The action failed. Review the error and try again.") .. suffix
end

local function callService(state, callback, kind, ...)
  if state.busy or state.pending or (state.editor and state.editor.busy) then return false end
  state.busy = true
  local ok, result, code = pcall(callback, ...)
  state.busy = false
  if not ok or code == "PENDING" then
    state.pending = { kind = kind }
    logError(ok and "SEASON_CALENDAR_CONTROLLER_PENDING" or "SEASON_CALENDAR_CONTROLLER_CALLBACK_ERROR")
    return false, text("UNKNOWN_OUTCOME", "The outcome is unknown; resolve it before making further changes.")
  end
  if result ~= true then return false, serviceMessage(code) end
  return true
end

function Controller.ResolvePending(state, committed, code)
  if type(state) ~= "table" or type(state.pending) ~= "table" or type(committed) ~= "boolean"
    or code == "PENDING" then return nil, "invalid-parameters" end
  local pending = state.pending
  if pending.kind == "editor" then
    if state.editor ~= pending.editor or not Dibs.SeasonCalendarEditor
      or not Dibs.SeasonCalendarEditor.ResolvePending(state.editor, committed, code) then
      return nil, "invalid-parameters"
    end
    state.confirmEdit, state.confirmDiscard = nil, false
    if committed then
      local mode = state.editor.mode
      local recurring = mode:match("^edit%-recurring%-") ~= nil
      local series = mode == "create-series"
      state.editor, state.editTarget, state.recurringTarget = nil, nil, nil
      state.screen = recurring and "recurring" or (series and "calendar" or "events")
      state.message = recurring and text("RECURRING_SAVED", "Recurring changes saved locally.")
        or (series and text("SERIES_SAVED", "Weekly series saved locally.") or text("SAVED", "Session saved locally."))
    else
      state.screen, state.message = "editor", nil
    end
  elseif pending.kind == "group" or pending.kind == "instance" then
    if committed then
      state[pending.kind == "group" and "groupName" or "instanceName"] = ""
      state.message = text("CREATED", "Created locally.")
    else state.message = serviceMessage(code) end
  elseif pending.kind == "cancel" then
    state.confirmCancel = false
    if committed then
      state.selected, state.eventPage = nil, 1
      state.message = text("CANCELLED", "Session cancelled locally.")
    else state.message = serviceMessage(code) end
  else return nil, "invalid-parameters" end
  state.pending = nil
  state.renderVersion = (state.renderVersion or 0) + 1
  return true
end

-- FR-079: Outlook-style configuration popup. The popup is a small independent
-- window released through the adapter OnClose chain; every action re-fetches
-- fresh evidence through the exact events/recurring flows, so no new write
-- path exists and stale popups fail closed through the generation checks.
-- FR-086: the session wizard lives in a real top-level window, Outlook-style,
-- instead of replacing the calendar page. The window is created lazily at the
-- first editor render and reused while the draft lives; leaving the editor
-- screen by any path — save, discard, navigation — closes it at the next
-- render. The content scrolls so every configuration option stays reachable
-- whatever the window size.
local function ensureEditorPopup(state)
  local ui = Dibs.AceGUI
  if type(ui.CreateWindow) ~= "function" then return nil, nil end
  local popup = state.editorPopup
  if type(popup) == "table" and popup.parent then
    -- The window survives dismissal and re-renders; whenever the wizard is
    -- rendered or demanded it must come back to the user, never stay hidden
    -- while its draft locks every other creation path.
    local window = popup.shell and popup.shell.window
    if window then
      if window.Show then window:Show() end
      if window.frame and type(window.frame.Raise) == "function" then pcall(function() window.frame:Raise() end) end
    end
    return popup.shell, popup.parent
  end
  local shell = ui.CreateWindow(text("EDITOR_POPUP_TITLE", "Session editor"), 620, 640)
  if not shell or not shell.window then return nil, nil end
  local scroller = ui.Create(shell, "ScrollGroup", shell.window)
  local parent = scroller or ui.Create(shell, "SimpleGroup", shell.window) or shell.window
  if parent and parent.SetLayout then parent:SetLayout("List") end
  if parent and parent.SetFullWidth then parent:SetFullWidth(true) end
  if parent and parent.SetFullHeight then parent:SetFullHeight(true) end
  state.editorPopup = { shell = shell, parent = parent, scroller = scroller }
  -- CreateWindow deliberately hides every window at creation; hosts own the
  -- visibility decision. A wizard window is useless until shown.
  if shell.window and shell.window.Show then shell.window:Show() end
  return shell, parent
end

local function closeEditorPopup(state)
  local popup = type(state) == "table" and state.editorPopup or nil
  if type(popup) ~= "table" then return end
  state.editorPopup = nil
  -- Releasing the content matters beyond presentation: orphaned wizard
  -- widgets must become unreachable so no stale control can ever act on the
  -- draft after the window closes.
  if popup.parent and type(popup.parent.ReleaseChildren) == "function" then
    pcall(function() popup.parent:ReleaseChildren() end)
  end
  local window = popup.shell and popup.shell.window
  if window and window.Hide then window:Hide() end
  if popup.shell and type(popup.shell.release) == "function" then pcall(popup.shell.release) end
end

-- FR-085: direct-manipulation creation entry. The popup only offers the kind
-- choice up front — it carries no data and performs no write itself; choosing
-- a kind opens the ordinary creation wizard with date, time and kind
-- preselected, and every save still travels the protected route. The popup is
-- a pure presentation entry point and never grants authority.
local function openCreateChoicePopup(state, options, dateISO, minutes, popupAlive, refresh)
  local ui, editor, calendar = Dibs.AceGUI, Dibs.SeasonCalendarEditor, Dibs.RaidCalendar
  if not ui or not editor or not calendar or type(ui.CreateWindow) ~= "function" then return end
  if type(dateISO) ~= "string" or not calendar.ValidateDate(dateISO) then return end
  if state.editor then
    state.message = text("DRAFT_EXISTS", "A session draft already exists. Return to it before starting another.")
    -- Resurfacing is the recovery path: the draft's window comes back to the
    -- foreground instead of leaving the user locked out with a bare message.
    ensureEditorPopup(state)
    refresh()
    return
  end
  local popupShell = ui.CreateWindow(text("CREATE_CHOICE_TITLE", "Create") .. " — " .. dateISO, 360, 200)
  if not popupShell or not popupShell.window then return end
  local host = popupShell.window
  local function close()
    if host and host.Hide then host:Hide() end
  end
  local parent = ui.Create(popupShell, "SimpleGroup", host) or host
  if parent and parent.SetLayout then parent:SetLayout("List") end
  if parent and parent.SetFullWidth then parent:SetFullWidth(true) end
  ui.AddLabel(popupShell, parent, text("CREATE_CHOICE_HELP", "What do you want to schedule on this day?"), true)
  local function beginCreation(kind)
    if not popupAlive() then close() return end
    if state.editor then close() refresh() return end
    local initial = { date = dateISO, kind = kind }
    if type(minutes) == "number" then
      local hour = math.floor(minutes / 60)
      initial.time = string.format("%02d:%02d", hour, minutes - hour * 60)
    end
    state.calendar.selectedDate = dateISO
    state.editor = editor.NewState("create", initial)
    state.editTarget, state.screen, state.message = nil, "editor", nil
    close()
    refresh()
  end
  ui.AddButton(popupShell, parent, text("KIND_RAID", "Raid session"), function()
    beginCreation(nil)
  end, 260)
  ui.AddButton(popupShell, parent, text("KIND_GUILD", "Guild event"), function()
    beginCreation("GUILD")
  end, 260)
  -- Same visibility contract as the session popup: CreateWindow hides every
  -- window at creation, so the host must show what the user should see.
  if host.Show then host:Show() end
end

local function openSessionPopup(state, options, occurrence, popupAlive, refresh, navigate)
  local ui, editor, calendar = Dibs.AceGUI, Dibs.SeasonCalendarEditor, Dibs.RaidCalendar
  if not ui or not editor or not calendar or type(ui.CreateWindow) ~= "function" then return end
  if type(occurrence) ~= "table" or type(occurrence.date) ~= "string" then return end
  local popupShell = ui.CreateWindow(text("POPUP_TITLE", "Session") .. " — " .. occurrence.date, 440, 420)
  if not popupShell or not popupShell.window then return end
  local host = popupShell.window
  local function close()
    if host and host.Hide then host:Hide() end
  end
  local parent = ui.Create(popupShell, "SimpleGroup", host) or host
  if parent and parent.SetLayout then parent:SetLayout("List") end
  if parent and parent.SetFullWidth then parent:SetFullWidth(true) end

  local kind = occurrence.eventId and text("POPUP_KIND_PUNCTUAL", "Punctual session")
    or text("POPUP_KIND_RECURRING", "Recurring session")
  ui.AddLabel(popupShell, parent, kind, true)
  -- FR-081: guild occurrences lead with their title and description, and
  -- never show a difficulty line — the field structurally cannot exist.
  if occurrence.kind == "GUILD" then
    ui.AddLabel(popupShell, parent, tostring(occurrence.title or text("UNKNOWN", "Unknown")), true)
    if type(occurrence.description) == "string" and occurrence.description ~= "" then
      ui.AddLabel(popupShell, parent, occurrence.description, false)
    end
  else
    ui.AddLabel(popupShell, parent, tostring(occurrence.groupLabel or text("UNKNOWN", "Unknown"))
      .. " — " .. tostring(occurrence.instanceLabel or text("UNKNOWN", "Unknown")), true)
  end
  ui.AddLabel(popupShell, parent, tostring(occurrence.timeLabel or "?"), false)
  if tonumber(occurrence.durationMinutes) then
    ui.AddLabel(popupShell, parent, text("POPUP_DURATION", "Duration:") .. " "
      .. tostring(occurrence.durationMinutes) .. " " .. text("POPUP_MINUTES", "min"), false)
  end
  if occurrence.difficultyLabel and occurrence.kind ~= "GUILD" then
    ui.AddLabel(popupShell, parent, tostring(occurrence.difficultyLabel), false)
  end

  local editable = type(options.onCreateEvent) == "function"
  if not editable then
    ui.AddLabel(popupShell, parent, text("POPUP_READ_ONLY", "This calendar is read-only here."), true)
  end

  local function findPunctualEvidence(dateISO, eventId)
    local probe = {
      calendar = { year = state.calendar.year, month = state.calendar.month, selectedDate = dateISO },
      eventPage = 1,
    }
    local year, month = dateISO:match("^(%d%d%d%d)%-(%d%d)%-")
    probe.calendar.year, probe.calendar.month = tonumber(year), tonumber(month)
    for page = 1, 20 do
      probe.eventPage = page
      local result, problem = readPage(probe, options)
      if not result then return nil, statusMessage(problem or "error") end
      for _, row in ipairs(result.events or {}) do
        if row.id == eventId then return row, nil, page end
      end
      if not result.maxPage or page >= result.maxPage then return nil, text("REVISION_CONFLICT",
        "The selected session changed or is no longer available. Select it again.") end
    end
    return nil, text("REVISION_CONFLICT", "The selected session changed or is no longer available. Select it again.")
  end

  if editable and occurrence.eventId and type(options.onEditEvent) == "function" then
    ui.AddButton(popupShell, parent, text("EDIT_EVENT", "Edit selected session"), function()
      if not popupAlive() then close() return end
      if state.editor then
        state.message = text("DRAFT_EXISTS", "A session draft already exists. Return to it before starting another.")
        close(); refresh(); return
      end
      local fresh, problem, page = findPunctualEvidence(occurrence.date, occurrence.eventId)
      if not fresh then
        state.message = problem or text("REVISION_CONFLICT", "The selected session changed or is no longer available. Select it again.")
        close(); refresh(); return
      end
      state.calendar.selectedDate = occurrence.date
      state.editTarget = { id = fresh.id, revision = fresh.revision, date = occurrence.date,
        page = page or 1, year = tonumber(occurrence.date:sub(1, 4)), month = tonumber(occurrence.date:sub(6, 7)) }
      state.editor = editor.NewState("edit", fresh.data)
      state.screen, state.message = "editor", nil
      close()
      refresh()
    end, 260)
  end

  if editable and occurrence.seriesId and not occurrence.eventId then
    ui.AddButton(popupShell, parent, text("EDIT_RECURRING", "Edit recurring session"), function()
      if not popupAlive() then close() return end
      state.calendar.selectedDate = occurrence.date
      state.recurringSelected = { seriesId = occurrence.seriesId,
        originalDate = occurrence.originalDate or occurrence.date, date = occurrence.date }
      state.recurringScope, state.recurringPage, state.message = nil, 1, nil
      close()
      navigate("recurring")
    end, 260)
  end

  if editable and occurrence.eventId and type(options.onCancelEvent) == "function" then
    local confirming = false
    local confirmLabel
    local cancelButton
    cancelButton = ui.AddButton(popupShell, parent, text("CANCEL_SESSION", "Cancel this session"), function()
      if not popupAlive() then close() return end
      if not confirming then
        confirming = true
        if confirmLabel and ui.SetText then ui.SetText(confirmLabel, text("CANCEL_WARNING",
          "Cancel this session? Confirm before recording the cancellation.")) end
        if cancelButton and ui.SetText then ui.SetText(cancelButton, text("CONFIRM_CANCEL", "Confirm cancellation")) end
        return
      end
      local fresh, problem = findPunctualEvidence(occurrence.date, occurrence.eventId)
      if not fresh then
        state.message = problem or text("REVISION_CONFLICT", "The selected session changed or is no longer available. Select it again.")
        close(); refresh(); return
      end
      local success, message = callService(state, options.onCancelEvent, "cancel", fresh.id, fresh.revision)
      state.message = success and text("CANCELLED", "Session cancelled locally.") or message
      close()
      refresh()
    end, 260)
    confirmLabel = ui.AddLabel(popupShell, parent, "", true)
  end

  -- FR-082: attendance is visible in the same popup — the read-only summary
  -- for officers, and the interactive RSVP popup for the officer's own
  -- owner-bound response (no privileged RSVP authority exists).
  local rsvp = Dibs.SeasonCalendarRSVP
  if rsvp and type(rsvp.RenderOfficerSummary) == "function" and type(options.seasonId) == "string" then
    local reference = rsvp.OccurrenceRef and rsvp.OccurrenceRef(occurrence)
    if reference then
      rsvp.RenderOfficerSummary(popupShell, parent, { seasonId = options.seasonId, reference = reference,
        kind = occurrence.kind })
      if type(rsvp.OpenPopup) == "function" then
        local rsvpText = Dibs.L and Dibs.L.SEASON_CALENDAR_RSVP_OPEN_RSVP or "Attendance (RSVP)"
        ui.AddButton(popupShell, parent, rsvpText, function()
          rsvp.OpenPopup(occurrence, { seasonId = options.seasonId })
        end, 260)
      end
    end
  end

  ui.AddButton(popupShell, parent, text("POPUP_CLOSE", "Close"), close, 160)
  if host.Show then host:Show() end
end

function Controller.Render(shell, parent, state, options)
  local ui, view, editor, calendar = Dibs.AceGUI, Dibs.SeasonCalendarView, Dibs.SeasonCalendarEditor, Dibs.RaidCalendar
  local weekView = Dibs.SeasonCalendarWeekView
  if not ui or not view or not editor or not calendar then return nil, "dependencies-unavailable" end
  if type(state) ~= "table" or type(state.calendar) ~= "table"
    or (state.editor ~= nil and (type(state.editor) ~= "table" or type(state.editor.mode) ~= "string"))
    or (state.screen ~= "calendar" and state.screen ~= "setup" and state.screen ~= "events"
      and state.screen ~= "recurring" and state.screen ~= "editor")
    or not validInteger(state.eventPage, 1, MAX_TOTAL)
    or type(options) ~= "table" or type(options.groups) ~= "table" or type(options.instances) ~= "table"
    or type(options.getProjection) ~= "function" or type(options.getEventPage) ~= "function"
    or type(options.onRefresh) ~= "function" then return nil, "invalid-parameters" end
  -- FR-086: any path that leaves the editor screen — save, discard, plain
  -- navigation — closes the wizard window at the next render.
  if state.screen ~= "editor" or type(state.editor) ~= "table" then closeEditorPopup(state) end
  state.renderVersion = (state.renderVersion or 0) + 1
  local generation = state.renderVersion
  local function alive()
    return state.renderVersion == generation and not state.pending and not state.busy
      and not (state.editor and (state.editor.busy or state.editor.pending))
  end
  -- Popup windows are separate top-level frames: they survive the calendar
  -- re-renders that release embedded widgets, so the render-generation guard
  -- does not apply to them. Their buttons only need the pending/busy guard —
  -- state itself persists across renders and every write revalidates through
  -- the protected route regardless.
  local function popupAlive()
    return not state.pending and not state.busy
      and not (state.editor and (state.editor.busy or state.editor.pending))
  end
  local function refresh()
    if state.editor and state.editor.pending and not state.pending then
      state.pending = { kind = "editor", editor = state.editor }
    end
    options.onRefresh()
  end
  local function navigate(screen)
    state.screen, state.confirmCancel, state.confirmDiscard, state.message = screen, false, false, nil
    refresh()
  end
  local function addSeriesAction()
    if type(options.onCreateSeries) ~= "function" then return end
    ui.AddButton(shell, parent, text("NEW_SERIES", "Create weekly series"), function()
      if not alive() then return end
      if state.editor then
        state.message = state.editor.mode == "create-series"
          and text("SERIES_DRAFT_EXISTS", "A weekly series draft already exists. Return to it before starting another.")
          or text("DRAFT_EXISTS", "A session draft already exists. Return to it before starting another.")
      else
        local status = projectionStatus(state, options)
        if status ~= "ready" and status ~= "missing" then state.message = statusMessage(status)
        elseif type(options.onCreateSeries) ~= "function" then state.message = statusMessage("unavailable")
        else
          state.editor = editor.NewSeriesState({ startDate = state.calendar.selectedDate })
          state.editTarget, state.screen, state.message = nil, "editor", nil
        end
      end
      refresh()
    end)
  end
  local recurringAvailable = type(options.getRecurringPage) == "function" and type(options.getRecurringDetail) == "function"
    and (type(options.onEditOccurrence) == "function" or type(options.onEditFuture) == "function"
      or type(options.onEditSeries) == "function")
  ui.AddLabel(shell, parent, text("LOCAL_ONLY", "Local data only; synchronization unavailable."), true)
  ui.AddLabel(shell, parent, recurringAvailable
    and text("RECURRING_NOTICE", "Recurring edits require a verified adapter; delegation is unavailable.")
    or text("UNSUPPORTED", "Recurring series editing and delegation are not available here."), true)
  local nav = ui.AddInlineGroup(shell, parent)
  ui.AddButton(shell, nav, text("NAV_CALENDAR", "Calendar"), function() navigate("calendar") end)
  ui.AddButton(shell, nav, text("NAV_SETUP", "Groups and instances"), function() navigate("setup") end)
  ui.AddButton(shell, nav, text("NAV_EVENTS", "Punctual sessions"), function() navigate("events") end)
  if recurringAvailable then
    ui.AddButton(shell, nav, text("NAV_RECURRING", "Recurring sessions"), function()
      state.recurringPage = state.recurringPage or 1
      navigate("recurring")
    end)
  end
  if state.editor then
    ui.AddButton(shell, nav, (state.editor.mode == "create-series" or state.editor.mode:match("^edit%-recurring%-"))
      and text("NAV_SERIES_DRAFT", "Return to series draft") or text("NAV_DRAFT", "Return to session draft"),
      function() navigate("editor") end)
  end
  if state.pending or (state.editor and state.editor.pending) or state.busy then
    ui.AddLabel(shell, parent, text("UNKNOWN_OUTCOME", "The outcome is unknown; resolve it before making further changes."), true)
    return { screen = state.screen, status = "pending" }
  end
  if state.message then ui.AddLabel(shell, parent, state.message, true) end
  if state.screen == "calendar" then
    -- FR-076: Week/Month toggle. The mode is presentation state only; the
    -- caller may persist it through onModeChange. Anchors are kept coherent:
    -- entering the week view seeds it from the selected day, and leaving it
    -- points the month view at the displayed week.
    if state.calendar.mode ~= "week" and state.calendar.mode ~= "month" then
      state.calendar.mode = weekView and "week" or "month"
    end
    if weekView then
      local toggle = ui.AddInlineGroup(shell, parent)
      local function modeButton(mode, label)
        local button = ui.AddButton(shell, toggle, label, function()
          if not alive() or state.calendar.mode == mode then return end
          if mode == "week" then
            state.calendar.weekAnchor = state.calendar.selectedDate
          else
            local anchor = state.calendar.weekAnchor
            if type(anchor) == "string" and calendar.ValidateDate(anchor) then
              local year, month = anchor:match("^(%d%d%d%d)%-(%d%d)%-")
              state.calendar.year, state.calendar.month = tonumber(year) or state.calendar.year,
                tonumber(month) or state.calendar.month
              state.calendar.selectedDate = state.calendar.selectedDate or anchor
              state.calendar.page = 1
            end
          end
          state.calendar.mode = mode
          if type(options.onModeChange) == "function" then pcall(options.onModeChange, mode) end
          refresh()
        end)
        if button and button.SetDisabled then button:SetDisabled(state.calendar.mode == mode) end
      end
      modeButton("week", text("MODE_WEEK", "Week"))
      modeButton("month", text("MODE_MONTH", "Month"))
    end
    if state.calendar.mode == "week" and weekView then
      if type(state.calendar.weekAnchor) ~= "string" or not calendar.ValidateDate(state.calendar.weekAnchor) then
        state.calendar.weekAnchor = state.calendar.selectedDate
      end
      if type(state.calendar.weekAnchor) ~= "string" then
        state.calendar.weekAnchor = string.format("%04d-%02d-01", state.calendar.year, state.calendar.month)
      end
      local model, reason = weekView.Render(shell, parent, state.calendar, {
        getProjection = function(first, last)
          local projection, status = readProjection(options, first, last)
          return projection or { status = status }
        end, onRefresh = refresh,
        registrationMarkers = options.registrationMarkers,
        onSlotClick = type(options.onCreateEvent) ~= "function" and nil or function(dateISO, minutes)
          if not alive() then return end
          if type(dateISO) ~= "string" or type(minutes) ~= "number"
            or not calendar.ValidateDate(dateISO) then return end
          openCreateChoicePopup(state, options, dateISO, minutes, popupAlive, refresh)
        end,
        onEventClick = function(occurrence)
          if not alive() or type(occurrence) ~= "table" or type(occurrence.date) ~= "string"
            or not calendar.ValidateDate(occurrence.date) then return end
          state.calendar.selectedDate = occurrence.date
          state.eventPage, state.selected, state.confirmCancel = 1, nil, false
          state.recurringPage, state.recurringSelected, state.recurringScope = 1, nil, nil
          openSessionPopup(state, options, occurrence, popupAlive, refresh, navigate)
        end,
      })
      if not model then
        ui.AddLabel(shell, parent, text("ERROR_VIEW", "Calendar could not be displayed."), true)
        return nil, reason
      end
      if model.status == "ready" or model.status == "missing" then addSeriesAction() end
      return model
    end
    local model, reason = view.Render(shell, parent, state.calendar, {
      getProjection = function(first, last)
        local projection, status = readProjection(options, first, last)
        return projection or { status = status }
      end, onRefresh = refresh,
      registrationMarkers = options.registrationMarkers,
      onRegistrationDay = options.onRegistrationDay,
      onSelectDay = function(dateISO, count, projectionStatus)
        state.eventPage, state.selected, state.confirmCancel = 1, nil, false
        state.recurringPage, state.recurringSelected, state.recurringScope = 1, nil, nil
        -- FR-085: clicking an empty day on an editable surface offers direct
        -- creation. The popup only opens when the projection is meaningfully
        -- readable — "missing" is the bootstrap case where creation is the
        -- intended path; any other unreadable state stays purely selective.
        if type(options.onCreateEvent) ~= "function" then return end
        if not alive() or type(dateISO) ~= "string" then return end
        if projectionStatus ~= "ready" and projectionStatus ~= "missing" then return end
        if (tonumber(count) or 0) > 0 then return end
        openCreateChoicePopup(state, options, dateISO, nil, popupAlive, refresh)
      end,
      onEventClick = function(occurrence)
        if not alive() or type(occurrence) ~= "table" or type(occurrence.date) ~= "string"
          or not calendar.ValidateDate(occurrence.date) then return end
        state.calendar.selectedDate = occurrence.date
        state.eventPage, state.selected, state.confirmCancel = 1, nil, false
        state.recurringPage, state.recurringSelected, state.recurringScope = 1, nil, nil
        openSessionPopup(state, options, occurrence, popupAlive, refresh, navigate)
      end,
    })
    if not model then
      ui.AddLabel(shell, parent, text("ERROR_VIEW", "Calendar could not be displayed."), true)
      return nil, reason
    end
    if model.status == "ready" or model.status == "missing" then addSeriesAction() end
    return model
  end
  if state.screen == "setup" then
    ui.AddHeader(shell, parent, text("SETUP", "Prepare groups and instances"))
    local function form(kind, label, nameKey, callbackName)
      if type(options[callbackName]) ~= "function" then return end
      local initializing = true
      local input = ui.AddEditBox(shell, parent, label, function(value)
        if not initializing and alive() then state[nameKey] = value; state.message = nil end
      end, 300)
      if input and input.DisableButton then input:DisableButton(true) end
      if input and input.SetText then input:SetText(state[nameKey] or "") end
      initializing = false
      ui.AddButton(shell, parent, kind, function()
        if not alive() then return end
        if not validText(state[nameKey], 80) then
          state.message = text("ERROR_NAME", "Enter a name of 1 to 80 characters."); refresh(); return
        end
        local status = projectionStatus(state, options)
        if status ~= "ready" and status ~= "missing" then state.message = statusMessage(status); refresh(); return end
        local callback = options[callbackName]
        if type(callback) ~= "function" then state.message = statusMessage("unavailable"); refresh(); return end
        local success, message = callService(state, callback, nameKey == "groupName" and "group" or "instance", state[nameKey])
        state.message = success and text("CREATED", "Created locally.") or message
        if success then state[nameKey] = "" end
        refresh()
      end)
    end
    form(text("CREATE_GROUP", "Create group"), text("GROUP_NAME", "Group name"), "groupName", "onCreateGroup")
    form(text("CREATE_INSTANCE", "Create instance"), text("INSTANCE_NAME", "Instance name"), "instanceName", "onCreateInstance")
    if type(options.onCreateGroup) ~= "function" and type(options.onCreateInstance) ~= "function" then
      ui.AddLabel(shell, parent, text("SETUP_UNAVAILABLE", "Group and raid creation is unavailable."), true)
    end
    return { screen = state.screen }
  end
  if state.screen == "editor" then
    if type(state.editor) ~= "table" then return nil, "invalid-editor-state" end
    -- FR-086: the wizard renders into its own top-level window; the page
    -- behind simply stays whatever the host last rendered, exactly like an
    -- Outlook modal over the calendar.
    local popupShell, popupParent = ensureEditorPopup(state)
    if popupShell and popupParent then
      if type(popupParent.ReleaseChildren) == "function" then popupParent:ReleaseChildren() end
      shell, parent = popupShell, popupParent
    end
    local activeEditor = state.editor
    local isRecurring = activeEditor.mode:match("^edit%-recurring%-") ~= nil
    local isSeries = activeEditor.mode == "create-series" or isRecurring
    local returnScreen = isRecurring and "recurring" or (isSeries and "calendar" or "events")
    if state.confirmDiscard then
      ui.AddLabel(shell, parent, isSeries and text("SERIES_DISCARD_WARNING", "Discard this unsaved series draft?")
        or text("DISCARD_WARNING", "Discard this unsaved session draft?"), true)
      ui.AddButton(shell, parent, text("CONFIRM_DISCARD", "Confirm discard"), function()
        if not alive() or state.screen ~= "editor" or state.editor ~= activeEditor or not state.confirmDiscard then return end
        state.editor, state.editTarget, state.recurringTarget, state.confirmDiscard, state.confirmEdit = nil, nil, nil, false, nil
        navigate(returnScreen)
      end)
      ui.AddButton(shell, parent, text("KEEP_DRAFT", "Keep draft"), function()
        if not alive() then return end
        state.confirmDiscard = false; refresh()
      end)
    else
      ui.AddButton(shell, parent, isSeries and text("SERIES_DISCARD_DRAFT", "Discard series draft")
        or text("DISCARD_DRAFT", "Discard draft"), function()
        if not alive() or state.screen ~= "editor" or state.editor ~= activeEditor then return end
        state.confirmDiscard = true; refresh()
      end)
    end
    local confirmationFields = isRecurring and (activeEditor.mode == "edit-recurring-occurrence" and EVENT_FIELDS or SERIES_FIELDS)
      or EVENT_FIELDS
    if (activeEditor.mode == "edit" or isRecurring) and activeEditor.step == 3 then
      if isRecurring then
        local target = state.recurringTarget
        ui.AddLabel(shell, parent, text("RECURRING_REVIEW", "Review the selected scope and original occurrence before confirming."), true)
        if target then
          local scopeLabels = {
            occurrence = text("SCOPE_OCCURRENCE", "This occurrence"),
            future = text("SCOPE_FUTURE", "This occurrence and later"),
            series = text("SCOPE_SERIES", "Entire series"),
          }
          ui.AddLabel(shell, parent, text("RECURRING_SCOPE", "Scope:") .. " " .. tostring(scopeLabels[target.scope] or ""), true)
          ui.AddLabel(shell, parent, text("RECURRING_ORIGINAL", "Original occurrence:") .. " " .. target.originalDate, true)
          ui.AddLabel(shell, parent, text("RECURRING_EXCEPTION_WARNING",
            "Existing exceptions are retained or the service reports a conflict."), true)
        end
      end
      if sameFields(state.confirmEdit, activeEditor.draft, confirmationFields) then
        ui.AddLabel(shell, parent, text("EDIT_CONFIRMED", "Changes confirmed. Select Save to apply them."), true)
      else
        ui.AddLabel(shell, parent, text("EDIT_WARNING", "Confirm these changes before saving."), true)
        ui.AddButton(shell, parent, text("CONFIRM_EDIT", "Confirm changes"), function()
          if not alive() or state.screen ~= "editor" or state.editor ~= activeEditor or activeEditor.step ~= 3 then return end
          state.confirmEdit = copyFields(activeEditor.draft, confirmationFields)
          state.message = nil
          refresh()
        end)
      end
    end
    local groupCount, singleGroupId = 0, nil
    for id in pairs(options.groups or {}) do groupCount = groupCount + 1; singleGroupId = id end
    if groupCount == 1 and activeEditor.draft
      and type(options.groups[singleGroupId]) == "string"
      and type(options.groups[activeEditor.draft.groupId]) ~= "string" then
      activeEditor.draft.groupId = singleGroupId
    end
    local editorOptions = {
      groups = options.groups, instances = options.instances, onRefresh = refresh,
      hideGroup = groupCount == 1,
      onCreateChoice = function(kind, name)
        if state.screen ~= "editor" or state.editor ~= activeEditor then
          return false, statusMessage("unavailable")
        end
        local callback = kind == "group" and options.onCreateGroup or options.onCreateInstance
        if type(callback) ~= "function" then return false, statusMessage("unavailable") end
        local success, message = callService(state, callback, kind, name)
        return success, message
      end,
      isActive = function() return alive() and state.screen == "editor" and state.editor == activeEditor end,
      onBack = function() navigate(returnScreen) end,
      onSave = function(event)
        if state.screen ~= "editor" or state.editor ~= activeEditor then return false, "UNAVAILABLE" end
        local accepted, code
        if isRecurring then
          local target = state.recurringTarget
          if not sameFields(state.confirmEdit, event, confirmationFields) then
            state.message = text("EDIT_WARNING", "Confirm these changes before saving.")
            return false, "CONFIRM_REQUIRED"
          end
          local current, problem = checkRecurring(state, options, target)
          if not current then state.message = problem; return false, "REVISION_CONFLICT" end
          if (target.scope == "occurrence" and (event.groupId ~= current.series.groupId
              or event.instanceId ~= current.series.instanceId))
            or (target.scope == "future" and event.startDate ~= target.originalDate) then
            state.message = text("RECURRING_CONFLICT", "The series or occurrence changed. Select it again.")
            return false, "INVALID_DATA"
          end
          local callbacks = { occurrence = "onEditOccurrence", future = "onEditFuture", series = "onEditSeries" }
          local callback = options[callbacks[target.scope]]
          if type(callback) ~= "function" then return false, "UNAVAILABLE" end
          -- FR-081: occurrence exceptions mirror the series kind; the editor
          -- output already strips kind when RAID, so copying it here only
          -- ever transports the guild mirror the service cross-checks.
          local data = target.scope == "occurrence"
            and copyFields(event, { "kind", "date", "time", "timeBasis", "duration", "difficulty" })
            or copyFields(event, SERIES_FIELDS)
          state.message = nil
          accepted, code = callback({ seriesId = current.seriesId, originalDate = current.originalDate,
            guildKey = current.guildKey, seasonId = current.seasonId,
            seriesRevision = current.seriesRevision, occurrenceRevision = current.occurrenceRevision,
            exceptionState = current.exceptionState, data = data })
        elseif isSeries then
          local status = projectionStatus(state, options)
          if status ~= "ready" and status ~= "missing" then state.message = statusMessage(status); return false, "UNAVAILABLE" end
          if type(options.onCreateSeries) ~= "function" then return false, "UNAVAILABLE" end
          state.message = nil
          accepted, code = options.onCreateSeries(event)
        elseif activeEditor.mode == "edit" then
          if not sameEvent(state.confirmEdit, event) then
            state.message = text("EDIT_WARNING", "Confirm these changes before saving.")
            return false, "CONFIRM_REQUIRED"
          end
          local current, problem = checkSelected(state, options, state.editTarget)
          if not current then state.message = problem; return false, "REVISION_CONFLICT" end
          if type(options.onEditEvent) ~= "function" then return false, "UNAVAILABLE" end
          state.message = nil
          accepted, code = options.onEditEvent(current.id, current.revision, event)
        else
          local status = projectionStatus(state, options)
          if status ~= "ready" and status ~= "missing" then state.message = statusMessage(status); return false, "UNAVAILABLE" end
          if status ~= "missing" then
            local page, problem = readPage(state, options)
            if not page then state.message = statusMessage(problem); return false, "UNAVAILABLE" end
          end
          if type(options.onCreateEvent) ~= "function" then return false, "UNAVAILABLE" end
          state.message = nil
          accepted, code = options.onCreateEvent(event)
        end
        if accepted == true then
          state.editor, state.editTarget, state.recurringTarget, state.confirmDiscard, state.confirmEdit = nil, nil, nil, false, nil
          state.screen = isRecurring and "recurring" or (isSeries and "calendar" or "events")
          state.message = isRecurring and text("RECURRING_SAVED", "Recurring changes saved locally.")
            or (isSeries and text("SERIES_SAVED", "Weekly series saved locally.") or text("SAVED", "Session saved locally."))
        end
        return accepted, code
      end,
    }
    return editor.Render(shell, parent, state.editor, editorOptions)
  end
  if state.screen == "recurring" then
    ui.AddHeader(shell, parent, text("RECURRING_TITLE", "Recurring sessions"))
    local status = projectionStatus(state, options)
    if status ~= "ready" then
      ui.AddLabel(shell, parent, statusMessage(status), true)
      return { screen = state.screen, status = status }
    end
    if not recurringAvailable then
      ui.AddLabel(shell, parent, statusMessage("unavailable"), true)
      return { screen = state.screen, status = "unavailable" }
    end
    if not calendar.ValidateDate(state.calendar.selectedDate) then
      ui.AddLabel(shell, parent, text("SELECT_DAY", "Select a day on the calendar first."), true)
      return { screen = state.screen, status = "unavailable" }
    end
    ui.AddLabel(shell, parent, text("SELECTED_DAY", "Selected day:") .. " " .. state.calendar.selectedDate, true)
    local page, errorStatus = readRecurringPage(state, options)
    if not page then
      ui.AddLabel(shell, parent, statusMessage(errorStatus), true)
      return { screen = state.screen, status = errorStatus }
    end
    if page.total == 0 then
      state.recurringSelected, state.recurringScope = nil, nil
      ui.AddLabel(shell, parent, text("NO_RECURRING", "No recurring sessions on this day."), true)
      return { screen = state.screen, status = "ready", total = 0 }
    end
    local choices, selectedIndex = {}, nil
    for index, item in ipairs(page.items) do
      choices[index] = item.label
      if state.recurringSelected and state.recurringSelected.seriesId == item.seriesId
        and state.recurringSelected.originalDate == item.originalDate and state.recurringSelected.date == item.date then
        selectedIndex = index
      end
    end
    if not selectedIndex then state.recurringSelected, state.recurringScope = nil, nil end
    local initializing = true
    local selector = ui.AddDropdown(shell, parent, text("SELECT_RECURRING", "Select a recurring session"), choices, function(index)
      if initializing or not alive() then return end
      local item = page.items[index]
      state.recurringSelected = item and { seriesId = item.seriesId, originalDate = item.originalDate, date = item.date } or nil
      state.recurringScope, state.message = nil, nil
      refresh()
    end, 300)
    if selectedIndex then ui.SetValue(selector, selectedIndex) end
    initializing = false
    local footer = ui.AddInlineGroup(shell, parent)
    local pager = ui.AddPaginationFooter(shell, { footer = footer }, {
      pageSize = PAGE_SIZE, showPageSize = false,
      onPrevious = function()
        if not alive() then return end
        if state.recurringPage > 1 then
          state.recurringPage, state.recurringSelected, state.recurringScope = state.recurringPage - 1, nil, nil
          refresh()
        end
      end,
      onNext = function()
        if not alive() then return end
        if state.recurringPage < page.maxPage then
          state.recurringPage, state.recurringSelected, state.recurringScope = state.recurringPage + 1, nil, nil
          refresh()
        end
      end,
    })
    if pager then pager.UpdateState(state.recurringPage, page.total, PAGE_SIZE) end
    if selectedIndex then
      local scopes = {}
      if type(options.onEditOccurrence) == "function" then scopes.occurrence = text("SCOPE_OCCURRENCE", "This occurrence") end
      if type(options.onEditFuture) == "function" then scopes.future = text("SCOPE_FUTURE", "This occurrence and later") end
      if type(options.onEditSeries) == "function" then scopes.series = text("SCOPE_SERIES", "Entire series") end
      ui.AddLabel(shell, parent, text("RECURRING_ORIGINAL", "Original occurrence:") .. " "
        .. state.recurringSelected.originalDate, true)
      ui.AddLabel(shell, parent, text("SCOPE_HELP",
        "Choose what to change. Existing exceptions are preserved or reported as conflicts."), true)
      local settingScope = true
      local scope = ui.AddDropdown(shell, parent, text("SCOPE_CHOICE", "Change scope"), scopes, function(value)
        if settingScope or not alive() then return end
        state.recurringScope, state.message = scopes[value] and value or nil, nil
        refresh()
      end, 300)
      if state.recurringScope and scopes[state.recurringScope] then ui.SetValue(scope, state.recurringScope) end
      settingScope = false
      if state.recurringScope and scopes[state.recurringScope] then
        ui.AddButton(shell, parent, text("EDIT_RECURRING", "Edit recurring session"), function()
          if not alive() or state.screen ~= "recurring" or not state.recurringSelected then return end
          if state.editor then
            state.message = text("RECURRING_DRAFT_EXISTS", "A draft already exists. Return to it before starting another.")
            refresh(); return
          end
          local currentStatus = projectionStatus(state, options)
          if currentStatus ~= "ready" then state.message = statusMessage(currentStatus); refresh(); return end
          local currentPage, pageProblem = readRecurringPage(state, options)
          if not currentPage then state.message = statusMessage(pageProblem); refresh(); return end
          local selected
          for _, item in ipairs(currentPage.items) do
            if item.seriesId == state.recurringSelected.seriesId and item.originalDate == state.recurringSelected.originalDate
              and item.date == state.recurringSelected.date then selected = item; break end
          end
          if not selected then
            state.message = text("RECURRING_CONFLICT", "The series or occurrence changed. Select it again.")
            refresh(); return
          end
          local detail, problem = readRecurringDetail(options, selected)
          if not detail then state.message = statusMessage(problem); refresh(); return end
          local chosen = state.recurringScope
          local callbackNames = { occurrence = "onEditOccurrence", future = "onEditFuture", series = "onEditSeries" }
          if not callbackNames[chosen] or type(options[callbackNames[chosen]]) ~= "function" then
            state.message = statusMessage("unavailable"); refresh(); return
          end
          detail.scope, detail.year, detail.month = chosen, state.calendar.year, state.calendar.month
          local initial = chosen == "occurrence" and copyEvent(detail.occurrence) or copyFields(detail.series, SERIES_FIELDS)
          if chosen == "future" then initial.startDate = detail.originalDate end
          state.recurringTarget, state.confirmEdit = detail, nil
          state.editor = editor.NewRecurringEditState(chosen, initial)
          state.screen, state.message = "editor", nil
          refresh()
        end)
      end
    end
    return { screen = state.screen, status = "ready", total = page.total, page = state.recurringPage }
  end
  ui.AddHeader(shell, parent, text("EVENTS", "Punctual sessions"))
  local status = projectionStatus(state, options)
  -- FR-081/FR-083 bootstrap coherence: a missing store means nothing exists
  -- to conflict with, so creation must stay reachable — a guild event can be
  -- the very first write of a virgin calendar, before any group or raid.
  -- The missing message still renders below through the page path; every
  -- other unreadable state offers no creation, exactly as before.
  if status ~= "ready" and status ~= "missing" then
    ui.AddLabel(shell, parent, statusMessage(status), true)
    return { screen = state.screen, status = status }
  end
  if not calendar.ValidateDate(state.calendar.selectedDate) then
    ui.AddLabel(shell, parent, text("SELECT_DAY", "Select a day on the calendar first."), true)
    return { screen = state.screen, status = "ready" }
  end
  ui.AddLabel(shell, parent, text("SELECTED_DAY", "Selected day:") .. " " .. state.calendar.selectedDate, true)
  addSeriesAction()
  local function addCreateAction()
    if type(options.onCreateEvent) ~= "function" then return end
    ui.AddButton(shell, parent, text("NEW_EVENT", "Create session"), function()
      if not alive() then return end
      if state.editor then
        state.message = state.editor.mode == "create-series"
          and text("SERIES_DRAFT_EXISTS", "A weekly series draft already exists. Return to it before starting another.")
          or text("DRAFT_EXISTS", "A session draft already exists. Return to it before starting another.")
      else
        state.editor = editor.NewState("create", { date = state.calendar.selectedDate })
        state.editTarget = nil; state.screen = "editor"; state.message = nil
      end
      refresh()
    end)
  end
  local page, errorStatus = readPage(state, options)
  if not page then
    -- Creation is an initial-bootstrap path: it stays available when the season
    -- store is still missing, like group/instance creation, because nothing
    -- exists to conflict with. Other unreadable states offer no creation.
    if errorStatus == "missing" then addCreateAction() end
    ui.AddLabel(shell, parent, statusMessage(errorStatus), true)
    return { screen = state.screen, status = errorStatus }
  end
  addCreateAction()
  if page.total == 0 then
    state.selected = nil
    ui.AddLabel(shell, parent, text("NO_EVENTS", "No punctual sessions on this day."), true)
    return { screen = state.screen, status = "ready", total = 0 }
  end
  local choices = {}
  for _, row in ipairs(page.events) do choices[row.id] = row.label end
  local current = findSelected(page, state.selected)
  if not current then state.selected, state.confirmCancel = nil, false end
  local initializing = true
  local dropdown = ui.AddDropdown(shell, parent, text("SELECT_EVENT", "Select a session"), choices, function(id)
    if initializing or not alive() then return end
    state.selected, state.confirmCancel, state.message = nil, false, nil
    for _, row in ipairs(page.events) do
      if row.id == id then state.selected = row; break end
    end
    refresh()
  end, 300)
  if current then ui.SetValue(dropdown, current.id) end
  initializing = false
  local footer = ui.AddInlineGroup(shell, parent)
  local pager = ui.AddPaginationFooter(shell, { footer = footer }, {
    pageSize = PAGE_SIZE, showPageSize = false,
    onPrevious = function()
      if not alive() then return end
      if state.eventPage > 1 then state.eventPage = state.eventPage - 1; state.selected = nil; state.confirmCancel = false; refresh() end
    end,
    onNext = function()
      if not alive() then return end
      if state.eventPage < page.maxPage then state.eventPage = state.eventPage + 1; state.selected = nil; state.confirmCancel = false; refresh() end
    end,
  })
  if pager then pager.UpdateState(state.eventPage, page.total, PAGE_SIZE) end
  if current and type(options.onEditEvent) == "function" then
    ui.AddButton(shell, parent, text("EDIT_EVENT", "Edit selected session"), function()
      if not alive() then return end
      if state.editor then
        state.message = state.editor.mode == "create-series"
          and text("SERIES_DRAFT_EXISTS", "A weekly series draft already exists. Return to it before starting another.")
          or text("DRAFT_EXISTS", "A session draft already exists. Return to it before starting another.")
      else
        local fresh, problem = checkSelected(state, options, current)
        if fresh then
          state.editTarget = { id = fresh.id, revision = fresh.revision, date = state.calendar.selectedDate,
            page = state.eventPage, year = state.calendar.year, month = state.calendar.month }
          state.editor = editor.NewState("edit", fresh.data)
          state.screen, state.message = "editor", nil
        else state.message = problem end
      end
      refresh()
    end)
  end
  if current and type(options.onCancelEvent) == "function" then
    if state.confirmCancel then
      ui.AddLabel(shell, parent, text("CANCEL_WARNING", "Cancel this session? Confirm before recording the cancellation."), true)
      ui.AddButton(shell, parent, text("CONFIRM_CANCEL", "Confirm cancellation"), function()
        if not alive() or state.screen ~= "events" or not state.confirmCancel or not state.selected
          or state.selected.id ~= current.id or state.selected.revision ~= current.revision then return end
        local fresh, problem = checkSelected(state, options, current)
        if not fresh then state.confirmCancel = false; state.message = problem
        elseif type(options.onCancelEvent) ~= "function" then state.confirmCancel = false; state.message = statusMessage("unavailable")
        else
          local success, message = callService(state, options.onCancelEvent, "cancel", fresh.id, fresh.revision)
          state.message = success and text("CANCELLED", "Session cancelled locally.") or message
          if success then state.confirmCancel, state.selected, state.eventPage = false, nil, 1 end
        end
        refresh()
      end)
      ui.AddButton(shell, parent, text("KEEP_EVENT", "Keep session"), function()
        if not alive() then return end
        state.confirmCancel, state.message = false, nil; refresh()
      end)
    else
      ui.AddButton(shell, parent, text("CANCEL_EVENT", "Cancel selected session"), function()
        if not alive() then return end
        state.confirmCancel, state.message = true, nil; refresh()
      end)
    end
  end
  return { screen = state.screen, status = "ready", total = page.total, page = state.eventPage }
end
