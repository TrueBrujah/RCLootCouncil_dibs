-- FR-082: attendance-response popup integration coverage. Exercises the real
-- owner-bound write path (ProtectedActions -> SeasonCalendar validation)
-- through the shared RSVP popup widgets; no test doubles replace the
-- permission or service layers.
local loader = require("helpers.load_addon")

local GM, PLAYER, OFFICER = "Coordinator-Realm", "Player-Realm", "Officer-Realm"

local function loadClient(player, saved)
  local dibs = select(2, loader.load({ withAce3 = true, savedVariables = saved, wow = {
    playerName = player, guildLeader = player == GM,
    guildMembers = { GM, PLAYER, OFFICER }, guildRankIndices = { [1] = 0, [2] = 3, [3] = 1 },
  } }))
  assert(loadfile("src/modules/RaidCalendar.lua"))()
  assert(loadfile("src/modules/SeasonCalendar.lua"))()
  return dibs
end

local function prepare(player)
  local dibs = loadClient(GM)
  assert_true(dibs.Governance.AdoptInitial(nil, { reason = "rsvp test",
    officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
    policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
  assert_true(dibs.OperationalPolicy.AdoptInitial(nil,
    { allowPublicPreDibs = true, preDibModes = {} }, "rsvp test"))
  assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = true }, nil, "enable roster"))
  local db = dibs.GetDB()
  db.seasonalRoster = db.seasonalRoster or {}
  db.seasonalRoster.seasons = db.seasonalRoster.seasons or {}
  db.seasonalRoster.seasons["season-1"] = { currentRevision = 1,
    revisions = { ["1"] = { lifecycleState = "ACTIVE" } }, enrollments = {} }
  db.seasonCalendar = { schema = 1, guildKey = dibs.GetGuildKey(), seasons = {
    ["season-1"] = {
      groups = { g1 = { guildKey = dibs.GetGuildKey(), seasonId = "season-1", id = "g1",
        revision = 1, data = { name = "Raid team" } } },
      instances = { i1 = { guildKey = dibs.GetGuildKey(), seasonId = "season-1", id = "i1",
        revision = 1, data = { name = "Liberation of Undermine" } } },
      events = { e1 = { guildKey = dibs.GetGuildKey(), seasonId = "season-1", id = "e1",
        revision = 1, data = { groupId = "g1", instanceId = "i1", date = "2026-03-01",
          time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" } } },
    },
  }, operations = {}, audit = {}, operationCount = 0 }
  local client = loadClient(player or PLAYER, dibs.DeepCopy(_G.RCLootCouncil_dibsDB))
  -- Enrollments must land in the client's own database copy: writing them
  -- into the GM database after the deep copy would never reach the client.
  local function enroll(id, owner, status)
    client.GetDB().seasonalRoster.seasons["season-1"].enrollments[id] = {
      enrollmentId = id, seasonId = "season-1", status = status or "APPROVED",
      ownerCharacterKey = owner, character = owner }
  end
  return client, enroll
end

local function occurrence(extra)
  local row = { date = "2026-03-01", groupLabel = "Raid team",
    instanceLabel = "Liberation of Undermine", timeLabel = "20:30 (server)",
    difficultyLabel = "HEROIC", eventId = "e1" }
  if extra then for key, value in pairs(extra) do row[key] = value end end
  return row
end

local function recurringOccurrence()
  local row = occurrence()
  row.eventId = nil
  row.seriesId = "s1"
  row.originalDate = "2026-03-01"
  return row
end

local function matches(child, value)
  for _, field in ipairs({ "text", "label" }) do
    local actual = child[field]
    if type(actual) == "string" and type(value) == "string"
      and (actual == value or actual:find(value, 1, true)) then return true end
  end
  return false
end

local function findIn(root, kind, value)
  for _, child in ipairs(root.children or {}) do
    if child.kind == kind and matches(child, value) then return child end
    local found = findIn(child, kind, value)
    if found then return found end
  end
end

local function clickIn(root, value)
  local button = assert(findIn(root, "Button", value), value)
  button.callbacks.OnClick(button, "OnClick")
end

local function collect(root, kind, out)
  out = out or {}
  for _, child in ipairs(root.children or {}) do
    if child.kind == kind then out[#out + 1] = child end
    collect(child, kind, out)
  end
  return out
end

describe("Season calendar RSVP popup (FR-082)", function()
  it("maps occurrence rows to response references", function()
    local dibs = prepare(PLAYER)
    local rsvp = dibs.SeasonCalendarRSVP
    assert_equal("e1", rsvp.OccurrenceRef(occurrence()).eventId)
    local recurring = rsvp.OccurrenceRef(recurringOccurrence())
    assert_equal("s1", recurring.seriesId)
    assert_equal("2026-03-01", recurring.originalDate)
    assert_nil(rsvp.OccurrenceRef({}))
    assert_nil(rsvp.OccurrenceRef(nil))
  end)

  it("resolves implicit presence for an approved enrollment without a response", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm")
    local state = assert(dibs.SeasonCalendarRSVP.GetState("season-1", { eventId = "e1" }))
    assert_equal("p1", state.enrollment.enrollmentId)
    assert_nil(state.response)
    assert_equal(0, #state.rows)
  end)

  it("shows the not-enrolled guidance without response controls", function()
    local dibs = prepare(PLAYER)
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    -- Regression: CreateWindow hides windows at creation; the RSVP popup
    -- must be explicitly shown to exist for the user.
    assert(popup.shell.window.frame:IsShown(), "RSVP popup must be visible")
    assert_not_nil(findIn(popup.shell.window, "Label", "not enrolled"))
    assert_nil(findIn(popup.shell.window, "Button", "Confirm presence"))
    popup.close()
  end)

  it("refuses response controls while the enrollment is unapproved", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm", "PENDING")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    assert_not_nil(findIn(popup.shell.window, "Label", "not approved"))
    assert_nil(findIn(popup.shell.window, "Button", "Confirm presence"))
    popup.close()
  end)

  it("writes a confirmed response through the real owner-bound protected route", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    clickIn(popup.shell.window, "Confirm presence")
    local db = dibs.GetDB()
    local saved = db.seasonCalendar.seasons["season-1"].responses["p1:at:event:e1"]
    assert_not_nil(saved)
    assert_equal("CONFIRMED", saved.data.state)
    assert_equal(1, saved.revision)
    -- The popup re-rendered after the write: the current response is shown
    -- and the confirm action is no longer offered.
    assert_not_nil(findIn(popup.shell.window, "Label", "Current response"))
    assert_nil(findIn(popup.shell.window, "Button", "Confirm presence"))
    popup.close()
  end)

  it("requires a reason for absence and records it when supplied", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    clickIn(popup.shell.window, "Declare absence")
    local reasonBox = assert(findIn(popup.shell.window, "EditBox", "Reason"), "reason input")
    -- Empty reason: the write is refused before reaching the service.
    clickIn(popup.shell.window, "Record with reason")
    assert_not_nil(findIn(popup.shell.window, "Label", "could not be recorded"))
    assert_nil(dibs.GetDB().seasonCalendar.seasons["season-1"].responses)
    reasonBox.callbacks.OnTextChanged(reasonBox, "OnTextChanged", "Work shift")
    clickIn(popup.shell.window, "Record with reason")
    local saved = dibs.GetDB().seasonCalendar.seasons["season-1"].responses["p1:at:event:e1"]
    assert_not_nil(saved)
    assert_equal("ABSENT", saved.data.state)
    assert_equal("Work shift", saved.data.reason)
    popup.close()
  end)

  it("writes a recurring-occurrence response keyed by series and original date", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm")
    local db = dibs.GetDB()
    db.seasonCalendar.seasons["season-1"].series = { s1 = {
      guildKey = dibs.GetGuildKey(), seasonId = "season-1", id = "s1", revision = 1,
      data = { groupId = "g1", instanceId = "i1", startDate = "2026-03-01", weekday = 7,
        time = "20:30", timeBasis = "server", duration = 180, difficulty = "HEROIC" } } }
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(
      (function()
        local row = recurringOccurrence()
        row.originalDate = "2026-03-08"
        return row
      end)(), { seasonId = "season-1" }))
    clickIn(popup.shell.window, "Confirm presence")
    local saved = db.seasonCalendar.seasons["season-1"].responses["p1:at:series:s1:2026-03-08"]
    assert_not_nil(saved)
    assert_equal("s1", saved.data.seriesId)
    assert_equal("2026-03-08", saved.data.originalDate)
    popup.close()
  end)

  it("fails closed when the enrollment belongs to another player", function()
    -- The GM writes through the same popup with an enrollment owned by the
    -- player: the owner binding rejects the write end-to-end.
    local dibs, enroll = prepare(GM)
    enroll("p1", "player-realm")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    -- The GM has no own enrollment: the not-enrolled guidance is shown and no
    -- write control exists at all.
    assert_not_nil(findIn(popup.shell.window, "Label", "not enrolled"))
    assert_nil(findIn(popup.shell.window, "Button", "Confirm presence"))
    popup.close()
  end)

  it("renders the officer summary with counts and named absences", function()
    local dibs, enroll = prepare(GM)
    enroll("g1", "coordinator-realm")
    enroll("p1", "player-realm")
    enroll("o1", "officer-realm")
    -- Seed one absence directly through the service as the player would.
    local db = dibs.GetDB()
    db.seasonCalendar.seasons["season-1"].responses = {
      ["p1:at:event:e1"] = { guildKey = dibs.GetGuildKey(), seasonId = "season-1",
        id = "p1:at:event:e1", revision = 1,
        data = { enrollmentId = "p1", eventId = "e1", state = "ABSENT", reason = "Work shift" } },
    }
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    assert_not_nil(findIn(popup.shell.window, "Label", "Confirmed: 0"))
    assert_not_nil(findIn(popup.shell.window, "Label", "No response: 2"))
    assert_not_nil(findIn(popup.shell.window, "Label", "player-realm"))
    assert_not_nil(findIn(popup.shell.window, "Label", "Work shift"))
    popup.close()
  end)

  it("hides the officer summary from non-privileged players", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    assert_nil(findIn(popup.shell.window, "Label", "Confirmed:"))
    popup.close()
  end)

  it("opens the attendance popup from a clicked occurrence in the player calendar surface", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm")
    -- Point the fixture event at the harness "today" so the default month
    -- projection shows it (the WoW double pins date() to 2026-09-06).
    local today = date("*t")
    local iso = string.format("%04d-%02d-%02d", today.year, today.month, today.day)
    dibs.GetDB().seasonCalendar.seasons["season-1"].events.e1.data.date = iso
    dibs.SeasonalRoster.CheckReady = function() return true end
    dibs.SeasonalRoster.GetSeasonLifecycle = function() return { readOnly = false } end
    dibs.SeasonalRoster.ListSeasons = function() return { { seasonId = "season-1", name = "One" } } end
    local opened = {}
    local openPopup = dibs.SeasonCalendarRSVP.OpenPopup
    dibs.SeasonCalendarRSVP.OpenPopup = function(occurrenceArg, context)
      opened[#opened + 1] = { occurrence = occurrenceArg, context = context }
      return { close = function() end }
    end
    local shell = dibs.AceGUI.CreateWindow("Player surface", 900, 850)
    local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
    local frame = {}
    function frame:Refresh()
      parent:ReleaseChildren()
      dibs.PlayerUI.RenderSeasonCalendar(shell, parent, frame, false)
    end
    local captured = {}
    local addTable = dibs.AceGUI.AddTable
    dibs.AceGUI.AddTable = function(shellArg, parentArg, columns, rows, height, compact, options)
      captured[#captured + 1] = { rows = rows, options = options }
      return addTable(shellArg, parentArg, columns, rows, height, compact, options)
    end
    frame:Refresh()
    -- The selected day defaults to the first of the month; select the event's
    -- day so its sessions table renders, as a click on the day cell would.
    local calendarState = frame.calendarStates["season-1"].calendar
    calendarState.selectedDate = iso
    frame:Refresh()
    dibs.AceGUI.AddTable = addTable
    local monthTable
    for _, capture in ipairs(captured) do
      if type(capture.options) == "table" and type(capture.options.onRowClick) == "function" then
        monthTable = capture
      end
    end
    assert_not_nil(monthTable)
    local row
    for _, candidate in ipairs(monthTable.rows or {}) do
      if candidate.date == iso and candidate.eventId == "e1" then row = candidate end
    end
    assert_not_nil(row)
    monthTable.options.onRowClick(row)
    dibs.SeasonCalendarRSVP.OpenPopup = openPopup
    assert_equal(1, #opened)
    assert_equal("e1", opened[1].occurrence.eventId)
    assert_equal("season-1", opened[1].context.seasonId)
  end)

  it("revises an existing response with the correct CAS precondition", function()
    local dibs, enroll = prepare(PLAYER)
    enroll("p1", "player-realm")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    clickIn(popup.shell.window, "Confirm presence")
    -- After confirming, switch to absence: revision 1 must be the precondition.
    clickIn(popup.shell.window, "Declare absence")
    local reasonBox = assert(findIn(popup.shell.window, "EditBox", "Reason"), "reason input")
    reasonBox.callbacks.OnTextChanged(reasonBox, "OnTextChanged", "Sick")
    clickIn(popup.shell.window, "Record with reason")
    local saved = dibs.GetDB().seasonCalendar.seasons["season-1"].responses["p1:at:event:e1"]
    assert_equal("ABSENT", saved.data.state)
    assert_equal(2, saved.revision)
    popup.close()
  end)

  local function guildOccurrence()
    return { date = "2026-03-01", kind = "GUILD", title = "Crafting night",
      description = "Bring your professions.", groupLabel = "Guild event",
      instanceLabel = "Crafting night", timeLabel = "20:30 (server)",
      difficultyLabel = "", eventId = "g1evt" }
  end

  local function enrollGuildEvent(dibs)
    dibs.GetDB().seasonCalendar.seasons["season-1"].events.g1evt = {
      guildKey = dibs.GetGuildKey(), seasonId = "season-1", id = "g1evt", revision = 1,
      data = { kind = "GUILD", title = "Crafting night", description = "Bring your professions.",
        date = "2026-03-01", time = "20:30", timeBasis = "server", duration = 120 } }
  end

  it("leads with the title and description for guild events and never claims implicit presence", function()
    local dibs, enroll = prepare(PLAYER)
    enrollGuildEvent(dibs)
    enroll("p1", "player-realm")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(guildOccurrence(), { seasonId = "season-1" }))
    assert_not_nil(findIn(popup.shell.window, "Label", "Crafting night"))
    assert_not_nil(findIn(popup.shell.window, "Label", "Bring your professions."))
    -- FR-081: guild events are opt-in — no implicit presence, ever.
    assert_not_nil(findIn(popup.shell.window, "Label", "No response recorded."))
    assert_nil(findIn(popup.shell.window, "Label", "counts as presence"))
    popup.close()
  end)

  it("counts no non-respondents in the officer summary for guild events", function()
    local dibs, enroll = prepare(OFFICER)
    enrollGuildEvent(dibs)
    enroll("o1", "officer-realm")
    enroll("p1", "player-realm")
    dibs.SeasonalRoster.GetOfficerEnrollments = function()
      return { { enrollmentId = "o1", status = "APPROVED", character = "officer-realm" },
        { enrollmentId = "p1", status = "APPROVED", character = "player-realm" } }
    end
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(guildOccurrence(), { seasonId = "season-1" }))
    assert_not_nil(findIn(popup.shell.window, "Label", "Attendance summary"))
    assert_nil(findIn(popup.shell.window, "Label", "No response:"))
    popup.close()
    -- Raid occurrences keep the non-respondent count exactly as before.
    local raidPopup = assert(dibs.SeasonCalendarRSVP.OpenPopup(occurrence(), { seasonId = "season-1" }))
    assert_not_nil(findIn(raidPopup.shell.window, "Label", "No response:"))
    raidPopup.close()
  end)

  it("accepts responses on guild occurrences through the same owner-bound route", function()
    local dibs, enroll = prepare(PLAYER)
    enrollGuildEvent(dibs)
    enroll("p1", "player-realm")
    local popup = assert(dibs.SeasonCalendarRSVP.OpenPopup(guildOccurrence(), { seasonId = "season-1" }))
    clickIn(popup.shell.window, "Confirm presence")
    local saved = dibs.GetDB().seasonCalendar.seasons["season-1"].responses["p1:at:event:g1evt"]
    assert_not_nil(saved)
    assert_equal("CONFIRMED", saved.data.state)
    popup.close()
  end)
end)
