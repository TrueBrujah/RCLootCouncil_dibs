-- FR-082: shared attendance-response (RSVP) section for session popups.
-- Load after AceGUI and the calendar service. Public namespace:
-- Dibs.SeasonCalendarRSVP. The module never grants authority: every write
-- goes through the season.calendar.respond protected action and the service
-- re-verifies the enrollment owner binding on each operation. All reads are
-- re-fetched at render time so stale popups show stale-state messages rather
-- than acting on invented evidence.
local Dibs = _G.Dibs
local RSVP = {}
Dibs.SeasonCalendarRSVP = RSVP

local function text(key, fallback)
  local value = Dibs.L and Dibs.L["SEASON_CALENDAR_RSVP_" .. key]
  return type(value) == "string" and value or fallback
end

local STATE_TEXT = {
  CONFIRMED = { "STATE_CONFIRMED", "Presence confirmed" },
  ABSENT = { "STATE_ABSENT", "Absent" },
  TENTATIVE = { "STATE_TENTATIVE", "Tentative" },
}

-- occurrenceRef(occurrence) maps a display row to the reference responses
-- carry: eventId for punctual sessions, seriesId+originalDate otherwise.
function RSVP.OccurrenceRef(occurrence)
  if type(occurrence) ~= "table" then return nil end
  if type(occurrence.eventId) == "string" then return { eventId = occurrence.eventId } end
  if type(occurrence.seriesId) == "string" and type(occurrence.originalDate) == "string" then
    return { seriesId = occurrence.seriesId, originalDate = occurrence.originalDate }
  end
  return nil
end

-- Read-only assembly of everything the section renders. Returns a table
-- whenever the reads succeed; enrollment may be nil (not enrolled) and
-- response may be nil (no response yet, implicit presence).
function RSVP.GetState(seasonId, reference)
  local roster, calendar = Dibs.SeasonalRoster, Dibs.SeasonCalendar
  if not roster or type(roster.GetOwnEnrollment) ~= "function"
    or not calendar or type(calendar.GetOccurrenceResponses) ~= "function" then
    return nil, "CALENDAR_UNAVAILABLE"
  end
  if type(seasonId) ~= "string" or type(reference) ~= "table" then return nil, "INVALID_INPUT" end
  local enrollment, enrollmentReason = roster.GetOwnEnrollment(seasonId)
  if not enrollment and enrollmentReason ~= "ENROLLMENT_NOT_FOUND" then
    return nil, enrollmentReason or "ROSTER_UNAVAILABLE"
  end
  local rows, rowsReason = calendar.GetOccurrenceResponses(seasonId, reference)
  if not rows then return nil, rowsReason or "CALENDAR_UNAVAILABLE" end
  local own
  if enrollment then
    for _, row in ipairs(rows) do
      if row.enrollmentId == enrollment.enrollmentId then own = row end
    end
  end
  return { enrollment = enrollment, response = own, rows = rows }
end

local function responseEntityId(enrollmentId, reference)
  local occurrenceKey = reference.eventId and ("event:" .. reference.eventId)
    or ("series:" .. reference.seriesId .. ":" .. reference.originalDate)
  return enrollmentId .. ":at:" .. occurrenceKey
end

-- One write through the protected route; revision is the CAS precondition of
-- the current response (0 when creating).
local function submitResponse(seasonId, reference, enrollmentId, revision, state, reason)
  local actions = Dibs.ProtectedActions
  if not actions or type(actions.Execute) ~= "function" then return false, "CALENDAR_UNAVAILABLE" end
  local data = { enrollmentId = enrollmentId, state = state }
  if reference.eventId then data.eventId = reference.eventId
  else data.seriesId, data.originalDate = reference.seriesId, reference.originalDate end
  if reason ~= nil then data.reason = reason end
  local result = actions.Execute("season.calendar.respond", nil, { seasonId = seasonId,
    entityType = "RESPONSE", entityId = responseEntityId(enrollmentId, reference),
    expectedRevision = revision, data = data })
  return result and result.ok == true, result and result.reasonCode or "CALENDAR_ERROR"
end

-- The RSVP section embedded in a session popup. params:
--   seasonId, reference (OccurrenceRef), onWritten() callback after a write,
--   reasonExpanded() returning the expanded reason state when the host owns it.
-- Renders an honest availability line when the reads are impossible.
function RSVP.RenderSection(shell, parent, params)
  local ui = Dibs.AceGUI
  if not ui or type(params) ~= "table" or type(params.reference) ~= "table" then return end
  local state, reason = RSVP.GetState(params.seasonId, params.reference)
  if not state then
    ui.AddLabel(shell, parent, text("UNAVAILABLE", "Attendance responses unavailable: ")
      .. tostring(reason or "?"), true)
    return
  end
  ui.AddHeader(shell, parent, text("SECTION_TITLE", "Your attendance"))
  local enrollment = state.enrollment
  if not enrollment then
    ui.AddLabel(shell, parent, text("NOT_ENROLLED",
      "You are not enrolled for this season; enrollment counts as presence."), true)
    return
  end
  if enrollment.status ~= "APPROVED" then
    ui.AddLabel(shell, parent, text("NOT_APPROVED",
      "Your enrollment is not approved yet; you cannot respond."), true)
    return
  end
  local revision = 0
  if state.response then
    revision = state.response.revision
    local stateText = STATE_TEXT[state.response.state]
    local line = text("CURRENT", "Current response: ")
      .. text(stateText and stateText[1] or "STATE_CONFIRMED", stateText and stateText[2] or state.response.state)
    if state.response.reason then line = line .. " — " .. tostring(state.response.reason) end
    ui.AddLabel(shell, parent, line, true)
  elseif params.kind == "GUILD" then
    -- FR-081: guild events are opt-in by nature — no implicit presence, no
    -- meaning attached to the absence of a response.
    ui.AddLabel(shell, parent, text("IMPLICIT_GUILD", "No response recorded."), true)
  else
    ui.AddLabel(shell, parent, text("IMPLICIT",
      "No response recorded; your enrollment counts as presence."), true)
  end
  local function report(success, failure)
    if success and type(params.onWritten) == "function" then params.onWritten() end
    if not success then
      ui.AddLabel(shell, parent, text("WRITE_FAILED", "The response could not be recorded: ")
        .. tostring(failure or "?"), true)
    end
  end
  if not (state.response and state.response.state == "CONFIRMED") then
    ui.AddButton(shell, parent, text("CONFIRM", "Confirm presence"), function()
      report(submitResponse(params.seasonId, params.reference, enrollment.enrollmentId, revision, "CONFIRMED"))
    end, 220)
  end
  for _, action in ipairs({ { state = "ABSENT", key = "ABSENT", label = "Declare absence" },
    { state = "TENTATIVE", key = "TENTATIVE", label = "Declare tentative" } }) do
    if not (state.response and state.response.state == action.state) then
      ui.AddButton(shell, parent, text(action.key, action.label), function()
        if type(params.onReasonToggle) == "function" then params.onReasonToggle(action.state) end
      end, 220)
    end
  end
  local expanded = type(params.reasonExpanded) == "function" and params.reasonExpanded() or nil
  if expanded then
    ui.AddEditBox(shell, parent, text("REASON", "Reason (required)"), function(value)
      if type(params.onReasonEdit) == "function" then params.onReasonEdit(value) end
    end, 320)
    ui.AddButton(shell, parent, text("SUBMIT_REASON", "Record with reason"), function()
      local value = type(params.reasonValue) == "function" and params.reasonValue() or ""
      local cleaned = type(value) == "string" and value:match("^%s*(.-)%s*$") or ""
      if #cleaned < 1 or #cleaned > 200 then
        report(false, "REASON_REQUIRED")
        return
      end
      report(submitResponse(params.seasonId, params.reference, enrollment.enrollmentId,
        revision, expanded, cleaned))
    end, 220)
  end
end

-- FR-082/T117: officer visibility — per-state counts with the enrolled
-- approved non-respondents. Read-only; rendered only when the officer
-- enrollment read is available, so players never see officer evidence.
function RSVP.RenderOfficerSummary(shell, parent, params)
  local ui, roster = Dibs.AceGUI, Dibs.SeasonalRoster
  if not ui or not roster or type(roster.GetOfficerEnrollments) ~= "function" then return end
  if type(params) ~= "table" or type(params.reference) ~= "table" then return end
  local enrollments = roster.GetOfficerEnrollments(params.seasonId)
  if type(enrollments) ~= "table" then return end
  local calendar = Dibs.SeasonCalendar
  local rows = calendar and calendar.GetOccurrenceResponses
    and calendar.GetOccurrenceResponses(params.seasonId, params.reference)
  if type(rows) ~= "table" then return end
  local byEnrollment = {}
  for _, row in ipairs(rows) do byEnrollment[row.enrollmentId] = row end
  local counts, nonRespondents = { CONFIRMED = 0, ABSENT = 0, TENTATIVE = 0 }, 0
  for _, enrollment in ipairs(enrollments) do
    if enrollment.status == "APPROVED" then
      local response = byEnrollment[enrollment.enrollmentId]
      if response and counts[response.state] ~= nil then
        counts[response.state] = counts[response.state] + 1
      elseif not response then
        nonRespondents = nonRespondents + 1
      end
    end
  end
  ui.AddHeader(shell, parent, text("SUMMARY_TITLE", "Attendance summary"))
  -- FR-081: for guild events the absence of a response means nothing — the
  -- summary aggregates declared states only and never counts non-respondents.
  local summaryLine = text("SUMMARY_CONFIRMED", "Confirmed: ") .. counts.CONFIRMED
    .. " — " .. text("SUMMARY_ABSENT", "Absent: ") .. counts.ABSENT
    .. " — " .. text("SUMMARY_TENTATIVE", "Tentative: ") .. counts.TENTATIVE
  if params.kind ~= "GUILD" then
    summaryLine = summaryLine .. " — " .. text("SUMMARY_NO_RESPONSE", "No response: ") .. nonRespondents
  end
  ui.AddLabel(shell, parent, summaryLine, true)
  local lines = {}
  for _, enrollment in ipairs(enrollments) do
    if enrollment.status == "APPROVED" then
      local response = byEnrollment[enrollment.enrollmentId]
      if response and (response.state == "ABSENT" or response.state == "TENTATIVE") then
        local stateText = STATE_TEXT[response.state]
        lines[#lines + 1] = tostring(enrollment.character) .. " — "
          .. text(stateText and stateText[1] or "STATE_ABSENT", stateText and stateText[2] or response.state)
          .. (response.reason and (" — " .. tostring(response.reason)) or "")
      end
    end
  end
  table.sort(lines)
  for _, line in ipairs(lines) do ui.AddLabel(shell, parent, line, false) end
end

-- Self-contained RSVP popup window with its own render cycle: session
-- summary, the player's response section and — when the officer enrollment
-- read is available — the attendance summary. Every interaction re-renders
-- the popup in place, so the reason input flow never acts on stale evidence.
-- context: { seasonId, onClose() } — reads are re-fetched on each render.
function RSVP.OpenPopup(occurrence, context)
  local ui = Dibs.AceGUI
  if not ui or type(ui.CreateWindow) ~= "function" then return nil end
  if type(occurrence) ~= "table" or type(occurrence.date) ~= "string" then return nil end
  if type(context) ~= "table" or type(context.seasonId) ~= "string" then return nil end
  local reference = RSVP.OccurrenceRef(occurrence)
  if not reference then return nil end
  local popupShell = ui.CreateWindow(text("POPUP_TITLE", "Attendance") .. " — " .. occurrence.date, 440, 460)
  if not popupShell or not popupShell.window then return nil end
  local host = popupShell.window
  local state = { reasonState = nil, reasonText = "" }
  local function close()
    if host and host.Hide then host:Hide() end
    if type(context.onClose) == "function" then context.onClose() end
  end
  local parent = ui.Create(popupShell, "SimpleGroup", host) or host
  if parent and parent.SetLayout then parent:SetLayout("List") end
  if parent and parent.SetFullWidth then parent:SetFullWidth(true) end
  local render
  render = function()
    if parent and parent.ReleaseChildren then parent:ReleaseChildren() end
    local kind = occurrence.eventId and text("POPUP_KIND_PUNCTUAL", "Punctual session")
      or text("POPUP_KIND_RECURRING", "Recurring session")
    ui.AddLabel(popupShell, parent, kind, true)
    -- FR-081: guild occurrences lead with their title; the raid pair would
    -- show the kind tag first, which inverts the information hierarchy.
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
    RSVP.RenderSection(popupShell, parent, {
      seasonId = context.seasonId, reference = reference,
      kind = occurrence.kind,
      onWritten = render,
      onReasonToggle = function(value)
        state.reasonState = state.reasonState == value and nil or value
        state.reasonText = ""
        render()
      end,
      reasonExpanded = function() return state.reasonState end,
      onReasonEdit = function(value) state.reasonText = value or "" end,
      reasonValue = function() return state.reasonText end,
    })
    RSVP.RenderOfficerSummary(popupShell, parent, { seasonId = context.seasonId, reference = reference,
      kind = occurrence.kind })
    ui.AddButton(popupShell, parent, text("POPUP_CLOSE", "Close"), close, 160)
  end
  render()
  -- CreateWindow hides every window at creation by design; the popup only
  -- exists for the user once it is shown.
  if host and host.Show then host:Show() end
  return { close = close, render = render, shell = popupShell }
end
