local loader = require("helpers.load_addon")
local writeDependentIt = require("helpers.calendar_write_test")

local function scene()
  local _, dibs = loader.load({ withAce3 = true })
  assert(loadfile("src/ui/SeasonCalendarAssignments.lua"))()
  local ui = dibs.AceGUI
  local shell = ui.CreateWindow("Synthetic assignments", 900, 850)
  local parent = ui.Create(shell, "SimpleGroup", shell.window)
  parent:SetLayout("List")
  local state = {}
  local source = {
    status = "ready", groups = { g1 = "Same group", g2 = "Same group" },
    enrollments = { p1 = "Same character", p2 = "Same character" },
    assignments = {},
  }
  local options = { getSnapshot = function() return source end }
  local function render()
    parent:ReleaseChildren()
    return assert(dibs.SeasonCalendarAssignments.Render(shell, parent, state, options))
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
  local function select(label, value)
    local control = assert(find("Dropdown", label), label)
    control.callbacks.OnValueChanged(control, "OnValueChanged", value)
  end
  return dibs, state, options, source, render, find, click, select
end

local function assignment(id, groupId, enrollmentId, active, rev)
  return { id = id, groupId = groupId, enrollmentId = enrollmentId, active = active, revision = rev }
end

describe("Unmounted local season assignment UI", function()
  it("uses injected identifiers, explicit confirmation and an isolated fresh operation", function()
    local dibs, state, options, source, render, find, click, select = scene()
    local received, calls = nil, 0
    options.onCreate = function(operation)
      calls = calls + 1
      received = operation
      operation.data.groupId = "changed-by-callback"
      return true
    end
    local forbidden = function() error("Unexpected production access") end
    local guard = setmetatable({}, { __index = forbidden, __newindex = forbidden })
    dibs.GetDB = forbidden
    dibs.SeasonCalendar, dibs.SeasonalRoster, dibs.Ledger = guard, guard, guard
    dibs.Permissions, dibs.ProtectedActions, dibs.Sync = guard, guard, guard
    render()
    local groupControl = assert(find("Dropdown", "Group"))
    assert_equal("Same group (g1)", groupControl.list.g1)
    assert_equal("Same group (g2)", groupControl.list.g2)
    local enrollmentControl = assert(find("Dropdown", "Character enrollment"))
    assert_equal("Same character (p1)", enrollmentControl.list.p1)
    assert_equal("Same character (p2)", enrollmentControl.list.p2)
    click("Create assignment")
    assert_not_nil(find("Label", "Select a group and an enrollment."))
    select("Group", "g1"); select("Character enrollment", "p1")
    click("Create assignment")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Review before confirming: Same group (g1) / Same character (p1)"))
    click("Confirm creation")
    assert_equal(1, calls)
    assert_equal("ASSIGNMENT", received.entityType)
    assert_nil(received.entityId)
    assert_equal(0, received.expectedRevision)
    assert_equal("p1", received.data.enrollmentId)
    assert_true(received.data.active)
    assert_equal("g1", state.groupId)
    assert_equal("Same group", source.groups.g1)
    assert_not_nil(find("Label", "Assignment saved."))
  end)

  it("paginates to ten rows, selects on the current page and toggles at the exact revision", function()
    local _, state, options, source, render, find, click, select = scene()
    for i = 1, 23 do
      local id = "person-" .. i
      source.enrollments[id] = "Player " .. i
      source.assignments[i] = assignment("assignment-" .. i, "g1", id, i % 2 == 1, i)
    end
    local received, calls
    calls = 0
    options.onSetActive = function(operation) calls = calls + 1; received = operation; return true end
    local model = render()
    assert_equal(23, model.total); assert_equal(3, model.pageCount); assert_equal(10, #model.rows)
    assert_equal("Player 1 (person-1)", model.rows[1][2])
    click("Next")
    model = render()
    assert_equal(2, state.page); assert_equal("Player 11 (person-11)", model.rows[1][2])
    select("Assignment on this page", "assignment-12")
    click("Reactivate assignment")
    assert_equal(0, calls)
    click("Confirm reactivation")
    assert_equal(1, calls)
    assert_equal("assignment-12", received.entityId)
    assert_equal(12, received.expectedRevision)
    assert_equal("person-12", received.data.enrollmentId)
    assert_true(received.data.active)
    click("Next")
    model = render()
    assert_equal(3, #model.rows)
    assert_nil(find("Dropdown", "Assignment on this page").list["assignment-12"])
    assert_true(find("Button", "Reactivate assignment").disabled)
  end)

  it("never submits on cancellation, stale controls, duplicate pairs or changed choices", function()
    local _, _, options, source, render, find, click, select = scene()
    local calls = 0
    options.onCreate = function() calls = calls + 1; return true end
    render(); select("Group", "g1"); select("Character enrollment", "p1")
    click("Create assignment")
    local staleConfirm = find("Button", "Confirm creation")
    click("Cancel")
    staleConfirm.callbacks.OnClick(staleConfirm, "OnClick")
    assert_equal(0, calls)
    click("Create assignment")
    source.assignments[1] = assignment("a1", "g1", "p1", false, 1)
    click("Confirm creation")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Data changed; review and confirm again."))
    click("Create assignment")
    assert_not_nil(find("Label", "This group and enrollment are already assigned; select the existing assignment."))
    source.assignments = {}
    click("Create assignment")
    source.enrollments.p1 = nil
    click("Confirm creation")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Data changed; review and confirm again."))
  end)

  it("rechecks status, references, active state and revision immediately before confirmation", function()
    local _, _, options, source, render, find, click, select = scene()
    local calls = 0
    source.assignments = { assignment("a1", "g1", "p1", true, 5) }
    options.onSetActive = function() calls = calls + 1; return true end
    render(); select("Assignment on this page", "a1")
    click("Deactivate assignment")
    source.assignments[1].revision = 6
    click("Confirm deactivation")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Data changed; review and confirm again."))
    click("Deactivate assignment")
    source.status = "stale"
    click("Confirm deactivation")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Assignment data is stale."))
    source.status = "ready"; render()
    click("Deactivate assignment")
    source.assignments[1].active = false
    click("Confirm deactivation")
    assert_equal(0, calls)
    assert_not_nil(find("Label", "Data changed; review and confirm again."))
  end)

  it("blocks missing, stale, conflicted, unavailable and malformed evidence, including stale widget callbacks", function()
    local dibs, _, options, source, render, find, click, select = scene()
    local calls = 0
    options.onCreate = function() calls = calls + 1; return true end
    render(); select("Group", "g1"); select("Character enrollment", "p1")
    click("Create assignment")
    local confirmation = find("Button", "Confirm creation")
    for _, status in ipairs({ "missing", "stale", "conflicted", "unavailable", "error" }) do
      source.status = status
      assert_equal(status, render().status)
      assert_nil(find("Button", "Create assignment"))
      assert_nil(find("Label", "No assignments."))
      confirmation.callbacks.OnClick(confirmation, "OnClick")
    end
    assert_equal(0, calls)
    source.status = "ready"
    source.assignments = { [2] = assignment("a1", "g1", "p1", true, 1) }
    assert_equal("error", render().status)
    assert_not_nil(find("Label", "Assignment data could not be displayed."))
    source.assignments = { assignment("a1", "g1", "p1", true, 1),
      assignment("a2", "g1", "p1", false, 1) }
    assert_equal("error", render().status)
    source.assignments = { assignment("a1", "unknown", "p1", true, 1) }
    assert_equal("error", render().status)
    options.getSnapshot = function() error("PRIVATE synthetic error") end
    assert_equal("error", render().status)
    assert_equal("SEASON_CALENDAR_ASSIGNMENTS_PROVIDER_EXCEPTION",
      dibs.DebugLogs.entries[#dibs.DebugLogs.entries].message)
    assert_equal(0, calls)
  end)

  it("surfaces conflicts, exceptions and pending without duplicate submissions", function()
    local dibs, state, options, _, render, find, click, select = scene()
    local calls = 0
    render(); select("Group", "g1"); select("Character enrollment", "p1")
    options.onCreate = function() calls = calls + 1; return nil, "REVISION_CONFLICT" end
    click("Create assignment"); click("Confirm creation")
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (REVISION_CONFLICT)"))
    assert_nil(find("Button", "Confirm creation"))
    options.onCreate = function() calls = calls + 1; error("PRIVATE synthetic details") end
    click("Create assignment"); click("Confirm creation")
    assert_true(state.pending)
    assert_not_nil(find("Label", "The action is pending; commitment is not confirmed."))
    assert_equal("SEASON_CALENDAR_ASSIGNMENTS_CALLBACK_EXCEPTION",
      dibs.DebugLogs.entries[#dibs.DebugLogs.entries].message)
    assert_true(dibs.SeasonCalendarAssignments.ResolvePending(state, false, "NOT_COMMITTED"))
    render()
    options.onCreate = function() calls = calls + 1; return false, "PENDING" end
    click("Create assignment")
    local confirm = find("Button", "Confirm creation")
    click("Confirm creation")
    assert_equal(3, calls); assert_true(state.pending)
    assert_not_nil(find("Label", "The action is pending; commitment is not confirmed."))
    confirm.callbacks.OnClick(confirm, "OnClick")
    click("Create assignment")
    assert_equal(3, calls)
    assert_nil(dibs.SeasonCalendarAssignments.ResolvePending(state, false, "PENDING"))
    assert_true(state.pending)
    assert_true(dibs.SeasonCalendarAssignments.ResolvePending(state, false, "REVISION_CONFLICT"))
    render()
    assert_false(state.pending)
    assert_not_nil(find("Label", "The action failed. Review the error and try again. (REVISION_CONFLICT)"))
  end)

  it("locks all writes when a callback commits then throws until its outcome is resolved", function()
    local dibs, state, options, source, render, find, click, select = scene()
    local creates, updates = 0, 0
    options.onCreate = function(op)
      creates = creates + 1
      source.assignments[1] = assignment("a1", op.data.groupId, op.data.enrollmentId, true, 1)
      error("PRIVATE creation details")
    end
    options.onSetActive = function(op)
      updates = updates + 1
      source.assignments[1].active = op.data.active
      source.assignments[1].revision = op.expectedRevision + 1
      error("PRIVATE update details")
    end
    render(); select("Group", "g1"); select("Character enrollment", "p1")
    click("Create assignment")
    local oldConfirm = find("Button", "Confirm creation")
    click("Confirm creation")
    assert_equal(1, creates)
    assert_true(source.assignments[1].active)
    assert_true(state.pending)
    assert_not_nil(find("Label", "The action is pending; commitment is not confirmed."))
    assert_nil(find("Label", "Assignment saved."))
    assert_equal("SEASON_CALENDAR_ASSIGNMENTS_CALLBACK_EXCEPTION",
      dibs.DebugLogs.entries[#dibs.DebugLogs.entries].message)
    oldConfirm.callbacks.OnClick(oldConfirm, "OnClick")
    click("Create assignment")
    select("Assignment on this page", "a1")
    click("Reactivate assignment")
    assert_equal(1, creates); assert_equal(0, updates)
    assert_true(dibs.SeasonCalendarAssignments.ResolvePending(state, true))
    render(); select("Assignment on this page", "a1")
    click("Deactivate assignment")
    local oldToggle = find("Button", "Confirm deactivation")
    click("Confirm deactivation")
    assert_equal(1, updates)
    assert_false(source.assignments[1].active)
    assert_true(state.pending)
    oldToggle.callbacks.OnClick(oldToggle, "OnClick")
    click("Create assignment")
    click("Reactivate assignment")
    assert_equal(1, creates); assert_equal(1, updates)
    assert_true(dibs.SeasonCalendarAssignments.ResolvePending(state, true))
    render()
    options.onSetActive = function(op)
      updates = updates + 1
      source.assignments[1].active = op.data.active
      return true
    end
    click("Reactivate assignment"); click("Confirm reactivation")
    assert_equal(2, updates)
    assert_true(source.assignments[1].active)
  end)

  writeDependentIt("uses the actual local assignment service and preserves enrollment and ledger through CAS conflicts", function()
    local dibs, _, options, _, render, find, click, select = scene()
    local oldInGuild, oldGuildInfo = _G.IsInGuild, _G.GetGuildInfo
    local ok, err = pcall(function()
      local enrollment = { enrollmentId = "p1", seasonId = "season-1", status = "ACTIVE", character = "Example-Realm" }
      local ledger = { sentinel = 42 }
      local db = { seasonalRoster = { seasons = { ["season-1"] = {
        currentRevision = 1, revisions = { ["1"] = {} }, enrollments = { p1 = enrollment },
      } } }, ledger = ledger }
      _G.IsInGuild = function() return true end
      _G.GetGuildInfo = function() return "Synthetic Guild" end
      dibs.GetDB = function() return db end
      dibs.GetGuildKey = function() return "realm:guild" end
      dibs.GetPlayerName = function() return "Officer-Realm" end
      dibs.GetTimestamp = function() return 123 end
      dibs.GetPersistenceStatus = function() return { readOnly = false } end
      dibs.DeveloperSandbox = nil
      dibs.SeasonalRoster = { CheckReady = function() return true end,
        GetSeasonLifecycle = function() return { readOnly = false } end }
      local member = { status = "RESOLVED", memberKey = "officer-realm",
        displayName = "Officer-Realm", rankIndex = 2 }
      dibs.Identity = { RefreshRoster = function() return true end,
        ResolveRosterMember = function() return member end,
        GetRosterSnapshot = function() return { member } end }
      dibs.Permissions = { GetGuildRole = function() return "officer" end }
      assert(loadfile("src/modules/SeasonCalendar.lua"))()
      local service = dibs.SeasonCalendar
      local sequence = 0
      local function apply(kind, entityId, expectedRevision, data)
        sequence = sequence + 1
        return service.ApplyLocalOperation({ guildKey = "realm:guild", seasonId = "season-1",
          operationId = "op-" .. sequence, entityType = kind, entityId = entityId,
          expectedRevision = expectedRevision, data = data })
      end
      assert_not_nil(apply("GROUP", "g1", 0, { name = "Group one" }))
      options.getSnapshot = function()
        local choices = assert(service.GetChoices("season-1"))
        local assignments = assert(service.GetAssignments("season-1"))
        local rows = {}
        for _, item in ipairs(assignments) do
          rows[#rows + 1] = assignment(item.id, item.data.groupId, item.data.enrollmentId,
            item.data.active, item.revision)
        end
        return { status = "ready", groups = choices.groups,
          enrollments = { p1 = "Example-Realm" }, assignments = rows }
      end
      options.onCreate = function(op)
        local result, reason = apply(op.entityType, "assignment-1", op.expectedRevision, op.data)
        return result ~= nil, reason
      end
      options.onSetActive = function(op)
        local result, reason = apply(op.entityType, op.entityId, op.expectedRevision, op.data)
        return result ~= nil, reason
      end
      render(); select("Group", "g1"); select("Character enrollment", "p1")
      click("Create assignment"); click("Confirm creation")
      local stored = db.seasonCalendar.seasons["season-1"].assignments["assignment-1"]
      assert_equal(1, stored.revision); assert_true(stored.data.active)
      select("Assignment on this page", "assignment-1")
      click("Deactivate assignment"); click("Confirm deactivation")
      stored = db.seasonCalendar.seasons["season-1"].assignments["assignment-1"]
      assert_equal(2, stored.revision); assert_false(stored.data.active)
      click("Reactivate assignment")
      options.onSetActive = function(op)
        assert_not_nil(apply("ASSIGNMENT", "assignment-1", 2,
          { groupId = "g1", enrollmentId = "p1", active = false }))
        local result, reason = apply(op.entityType, op.entityId, op.expectedRevision, op.data)
        return result ~= nil, reason
      end
      click("Confirm reactivation")
      assert_not_nil(find("Label", "The action failed. Review the error and try again. (REVISION_CONFLICT)"))
      stored = db.seasonCalendar.seasons["season-1"].assignments["assignment-1"]
      assert_equal(3, stored.revision); assert_false(stored.data.active)
      options.onSetActive = function(op)
        local result, reason = apply(op.entityType, op.entityId, op.expectedRevision, op.data)
        return result ~= nil, reason
      end
      click("Reactivate assignment"); click("Confirm reactivation")
      stored = db.seasonCalendar.seasons["season-1"].assignments["assignment-1"]
      assert_equal(4, stored.revision); assert_true(stored.data.active)
      assert_equal(enrollment, db.seasonalRoster.seasons["season-1"].enrollments.p1)
      assert_equal("ACTIVE", enrollment.status)
      assert_equal("Example-Realm", enrollment.character)
      assert_equal(ledger, db.ledger); assert_equal(42, ledger.sentinel)
      assert_equal(5, #db.seasonCalendar.audit)
    end)
    _G.IsInGuild, _G.GetGuildInfo = oldInGuild, oldGuildInfo
    assert_true(ok, tostring(err))
  end)

  it("uses locale keys supplied by the caller with English fallback", function()
    local dibs, _, _, _, render, find = scene()
    dibs.L.SEASON_CALENDAR_ASSIGNMENTS_TITLE = "Affectations aux groupes"
    dibs.L.SEASON_CALENDAR_ASSIGNMENTS_EMPTY = "Aucune affectation."
    render()
    assert_not_nil(find("Label", "Affectations aux groupes"))
    assert_not_nil(find("Label", "Aucune affectation."))
    assert_not_nil(find("Dropdown", "Group"))
  end)
end)
