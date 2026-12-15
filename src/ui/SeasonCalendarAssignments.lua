--[[
Officer assignment component. No services, DB, authorization or sync
are accessed here. The caller releases old children before each Render and owns
the state and onRefresh(). Controls from an older render cannot submit.

Render(shell, parent, state, options):
  getSnapshot() returns a fresh, complete, same-guild/season snapshot:
    { status="ready", groups={ [groupId]=label },
      enrollments={ [enrollmentId]=characterLabel },
      assignments={ { id, groupId, enrollmentId, active, revision }, ... } }
  Include inactive assignments and every referenced group/enrollment. Read
  failures return status missing/stale/conflicted/unavailable/error, never ready.
  Labels are display-only; IDs are the exact stored IDs and appear in selectors.
  onCreate({entityType="ASSIGNMENT", expectedRevision=0, data={groupId,
    enrollmentId, active=true}}) allocates real entity/operation IDs and invokes
    the local protected domain boundary. It must atomically recheck readiness,
    guild/season, authorization, references and duplicate pair at commit.
  onSetActive({entityType="ASSIGNMENT", entityId, expectedRevision,
    data={groupId,enrollmentId,active}}) similarly rechecks and applies CAS.
  Both return true only for a committed write, otherwise nil/false, safe code.
  "PENDING" or a callback exception locks all writes until the caller explicitly
  resolves the outcome with ResolvePending(state, committed, code) and refreshes.
  An exception does not prove that the write failed. Do not retry an uncertain
  operation as a new one. The callbacks own audit and idempotency.
  getSnapshot is reread immediately before preparation and confirmation; this
  is not a substitute for atomic service validation. Provider exceptions and
  unsafe service codes never reveal their contents in UI or diagnostics.

Localization keys (prefix SEASON_CALENDAR_ASSIGNMENTS_; EN | FR):
  TITLE: Group assignments | Affectations aux groupes
  GROUP: Group | Groupe
  ENROLLMENT: Character enrollment | Inscription du personnage
  SELECT_ASSIGNMENT: Assignment on this page | Affectation sur cette page
  ACTIVE: Active | Active
  INACTIVE: Inactive | Inactive
  REVISION: Revision | Revision
  EMPTY: No assignments. | Aucune affectation.
  NO_GROUPS: No groups available. | Aucun groupe disponible.
  NO_ENROLLMENTS: No enrollments available. | Aucune inscription disponible.
  PREPARE_CREATE: Create assignment | Creer une affectation
  PREPARE_DISABLE: Deactivate assignment | Desactiver l'affectation
  PREPARE_ENABLE: Reactivate assignment | Reactiver l'affectation
  CONFIRM_CREATE: Confirm creation | Confirmer la creation
  CONFIRM_DISABLE: Confirm deactivation | Confirmer la desactivation
  CONFIRM_ENABLE: Confirm reactivation | Confirmer la reactivation
  CANCEL: Cancel | Annuler
  REVIEW: Review before confirming: | Verifiez avant de confirmer :
  SELECT_REQUIRED: Select a group and an enrollment. | Choisissez un groupe et une inscription.
  ASSIGNMENT_REQUIRED: Select an assignment on this page. | Choisissez une affectation sur cette page.
  DUPLICATE: This group and enrollment are already assigned; select the existing assignment. | Cette affectation existe deja ; selectionnez-la.
  CHANGED: Data changed; review and confirm again. | Les donnees ont change ; verifiez et confirmez de nouveau.
  MISSING: Assignment data missing. | Donnees d'affectation manquantes.
  STALE: Assignment data is stale. | Donnees d'affectation perimees.
  CONFLICTED: Assignment data has unresolved conflicts. | Donnees d'affectation en conflit.
  UNAVAILABLE: Assignments unavailable. | Affectations indisponibles.
  ERROR: Assignment data could not be displayed. | Impossible d'afficher les affectations.
  FAILED: The action failed. Review the error and try again. | L'action a echoue. Verifiez l'erreur et reessayez.
  PENDING: The action is pending; commitment is not confirmed. | L'action est en attente ; sa validation n'est pas confirmee.
  SAVED: Assignment saved. | Affectation enregistree.
]]
local Dibs = _G.Dibs
local View = {}
Dibs.SeasonCalendarAssignments = View

local PAGE_SIZE, LIMIT, MAX_REVISION = 10, 10000, 2147483646
local STATUS = {
  missing = { "MISSING", "Assignment data missing." },
  stale = { "STALE", "Assignment data is stale." },
  conflicted = { "CONFLICTED", "Assignment data has unresolved conflicts." },
  unavailable = { "UNAVAILABLE", "Assignments unavailable." },
  error = { "ERROR", "Assignment data could not be displayed." },
}

local function text(key, fallback)
  local value = Dibs.L and Dibs.L["SEASON_CALENDAR_ASSIGNMENTS_" .. key]
  return type(value) == "string" and value ~= "" and value or fallback
end

local function id(value)
  return type(value) == "string" and #value > 0 and #value <= 96
    and value:match("^[%w_%.%-:]+$") ~= nil
end

local function label(value)
  return type(value) == "string" and #value > 0 and #value <= 256
    and value:match("%S") ~= nil and not value:find("[%c]")
end

local function revision(value)
  return type(value) == "number" and value == math.floor(value)
    and value >= 1 and value <= MAX_REVISION
end

local function report(code)
  if Dibs.DebugLogs and type(Dibs.DebugLogs.Add) == "function" then
    pcall(Dibs.DebugLogs.Add, "ui", 1, "SEASON_CALENDAR_ASSIGNMENTS_" .. code)
  end
end

local function choices(source)
  if type(source) ~= "table" then return nil end
  local result, count = {}, 0
  for key, value in pairs(source) do
    count = count + 1
    if count > LIMIT or not id(key) or not label(value) then return nil end
    result[key] = value
  end
  return result
end

local function snapshot(options)
  local ok, source = pcall(options.getSnapshot)
  if not ok then report("PROVIDER_EXCEPTION"); return { status = "error" } end
  if type(source) ~= "table" then report("INVALID_SNAPSHOT"); return { status = "error" } end
  if source.status ~= "ready" then
    return { status = STATUS[source.status] and source.status or "unavailable" }
  end
  local groups, enrollments = choices(source.groups), choices(source.enrollments)
  if not groups or not enrollments or type(source.assignments) ~= "table" then
    report("INVALID_SNAPSHOT"); return { status = "error" }
  end
  local count = 0
  for key in pairs(source.assignments) do
    count = count + 1
    if type(key) ~= "number" or key ~= math.floor(key) or key < 1 or key > LIMIT then
      report("INVALID_SNAPSHOT"); return { status = "error" }
    end
  end
  local rows, byId, pairsByGroup = {}, {}, {}
  for index = 1, count do
    local row = source.assignments[index]
    if type(row) ~= "table" or not id(row.id) or not id(row.groupId) or not id(row.enrollmentId)
      or type(row.active) ~= "boolean" or not revision(row.revision)
      or not groups[row.groupId] or not enrollments[row.enrollmentId] or byId[row.id] then
      report("INVALID_SNAPSHOT"); return { status = "error" }
    end
    pairsByGroup[row.groupId] = pairsByGroup[row.groupId] or {}
    if pairsByGroup[row.groupId][row.enrollmentId] then
      report("INVALID_SNAPSHOT"); return { status = "error" }
    end
    local copy = { id = row.id, groupId = row.groupId, enrollmentId = row.enrollmentId,
      active = row.active, revision = row.revision }
    rows[index], byId[row.id], pairsByGroup[row.groupId][row.enrollmentId] = copy, copy, true
  end
  return { status = "ready", groups = groups, enrollments = enrollments,
    rows = rows, byId = byId, pairsByGroup = pairsByGroup }
end

local function refresh(options)
  options.onRefresh()
end

local function failure(state, code)
  if code == "PENDING" then
    state.pending = true
    state.message = text("PENDING", "The action is pending; commitment is not confirmed.")
    return
  end
  local suffix = type(code) == "string" and #code <= 64 and code:match("^[A-Z0-9_]+$")
    and (" (" .. code .. ")") or ""
  state.message = text("FAILED", "The action failed. Review the error and try again.") .. suffix
end

-- Only a definitive provider outcome may unlock a pending action.
function View.ResolvePending(state, committed, code)
  if type(state) ~= "table" or state.pending ~= true or type(committed) ~= "boolean"
    or (not committed and code == "PENDING") then return nil, "invalid-parameters" end
  state.pending, state.confirmation = false, nil
  if committed then state.message = text("SAVED", "Assignment saved.")
  else failure(state, code) end
  return true
end

function View.Render(shell, parent, state, options)
  local ui = Dibs.AceGUI
  if not ui then return nil, "dependencies-unavailable" end
  if type(state) ~= "table" or type(options) ~= "table"
    or type(options.getSnapshot) ~= "function" or type(options.onRefresh) ~= "function" then
    return nil, "invalid-parameters"
  end
  state.renderVersion = (state.renderVersion or 0) + 1
  local generation = state.renderVersion
  local data = snapshot(options)
  local model = { status = data.status, rows = {}, total = 0, pageCount = 1 }
  ui.AddHeader(shell, parent, text("TITLE", "Group assignments"))
  if state.pending then
    ui.AddLabel(shell, parent, text("PENDING", "The action is pending; commitment is not confirmed."), true)
  elseif state.message then
    ui.AddLabel(shell, parent, state.message, true)
  end
  if data.status ~= "ready" then
    state.confirmation = nil
    local entry = STATUS[data.status]
    ui.AddLabel(shell, parent, text(entry[1], entry[2]), true)
    return model
  end

  local function alive()
    return state.renderVersion == generation and not state.busy and not state.pending
  end
  local function changed()
    state.confirmation, state.message = nil, nil
  end
  local function decorated(values)
    local result = {}
    for key, value in pairs(values) do result[key] = value .. " (" .. key .. ")" end
    return result
  end
  local function select(labelText, values, field)
    local initializing = true
    local widget = ui.AddDropdown(shell, parent, labelText, values, function(value)
      if not initializing and alive() and values[value] then
        state[field] = value; changed(); refresh(options)
      end
    end, 300)
    if widget and values[state[field]] then ui.SetValue(widget, state[field]) end
    if widget and widget.SetDisabled then widget:SetDisabled(state.pending == true or state.busy == true) end
    initializing = false
  end
  if not next(data.groups) then ui.AddLabel(shell, parent, text("NO_GROUPS", "No groups available."), true) end
  if not next(data.enrollments) then
    ui.AddLabel(shell, parent, text("NO_ENROLLMENTS", "No enrollments available."), true)
  end
  select(text("GROUP", "Group"), decorated(data.groups), "groupId")
  select(text("ENROLLMENT", "Character enrollment"), decorated(data.enrollments), "enrollmentId")

  local function blocked(fresh)
    if fresh.status == "ready" then return false end
    state.confirmation = nil
    local entry = STATUS[fresh.status]
    state.message = text(entry[1], entry[2])
    refresh(options)
    return true
  end
  local function prepareCreate()
    if not alive() or type(options.onCreate) ~= "function" then return end
    local fresh = snapshot(options)
    if blocked(fresh) then return end
    local groupId, enrollmentId = state.groupId, state.enrollmentId
    if not fresh.groups[groupId] or not fresh.enrollments[enrollmentId] then
      state.message = text("SELECT_REQUIRED", "Select a group and an enrollment.")
    elseif fresh.pairsByGroup[groupId] and fresh.pairsByGroup[groupId][enrollmentId] then
      state.message = text("DUPLICATE", "This group and enrollment are already assigned; select the existing assignment.")
    else
      state.confirmation = { kind = "create", groupId = groupId, enrollmentId = enrollmentId,
        groupLabel = fresh.groups[groupId], enrollmentLabel = fresh.enrollments[enrollmentId] }
      state.message = nil
    end
    refresh(options)
  end
  local create = ui.AddButton(shell, parent, text("PREPARE_CREATE", "Create assignment"), prepareCreate)
  if create and create.SetDisabled then
    create:SetDisabled(state.pending == true or type(options.onCreate) ~= "function")
  end

  model.total = #data.rows
  model.pageCount = math.max(1, math.ceil(model.total / PAGE_SIZE))
  local page = type(state.page) == "number" and state.page == state.page
    and state.page > -math.huge and state.page < math.huge and math.floor(state.page) or 1
  state.page = math.max(1, math.min(model.pageCount, page))
  model.page = state.page
  local visible = {}
  for index = (state.page - 1) * PAGE_SIZE + 1, math.min(state.page * PAGE_SIZE, model.total) do
    local row = data.rows[index]
    local status = row.active and text("ACTIVE", "Active") or text("INACTIVE", "Inactive")
    local group = data.groups[row.groupId] .. " (" .. row.groupId .. ")"
    local enrollment = data.enrollments[row.enrollmentId] .. " (" .. row.enrollmentId .. ")"
    model.rows[#model.rows + 1] = { group, enrollment, status, tostring(row.revision) }
    visible[row.id] = group .. " / " .. enrollment .. " / " .. status .. " (" .. row.id .. ")"
  end
  if model.total == 0 then
    ui.AddLabel(shell, parent, text("EMPTY", "No assignments."), true)
  else
    ui.AddTable(shell, parent, {
      { title = text("GROUP", "Group"), width = 180 },
      { title = text("ENROLLMENT", "Character enrollment"), width = 220 },
      { title = text("ACTIVE", "Active"), width = 100 },
      { title = text("REVISION", "Revision"), width = 80 },
    }, model.rows, 180, nil, { fluidColumns = true, disableContextMenu = true })
    local footer = ui.AddInlineGroup(shell, parent)
    local pager = ui.AddPaginationFooter(shell, { footer = footer }, {
      pageSize = PAGE_SIZE, showPageSize = false,
      onPrevious = function()
        if state.renderVersion ~= generation or state.page <= 1 then return end
        state.page = state.page - 1; changed(); refresh(options)
      end,
      onNext = function()
        if state.renderVersion ~= generation or state.page >= model.pageCount then return end
        state.page = state.page + 1; changed(); refresh(options)
      end,
    })
    if pager then pager.UpdateState(state.page, model.total, PAGE_SIZE) end
    select(text("SELECT_ASSIGNMENT", "Assignment on this page"), visible, "assignmentId")
    local selected = visible[state.assignmentId] and data.byId[state.assignmentId]
    local action = selected and selected.active and text("PREPARE_DISABLE", "Deactivate assignment")
      or text("PREPARE_ENABLE", "Reactivate assignment")
    local button = ui.AddButton(shell, parent, action, function()
      if not alive() or type(options.onSetActive) ~= "function" then return end
      local fresh = snapshot(options)
      if blocked(fresh) then return end
      local row = visible[state.assignmentId] and fresh.byId[state.assignmentId]
      if not row then
        state.message = text("ASSIGNMENT_REQUIRED", "Select an assignment on this page.")
      elseif row.revision >= MAX_REVISION then
        failure(state, "REVISION_LIMIT")
      else
        state.confirmation = { kind = "toggle", id = row.id, revision = row.revision,
          groupId = row.groupId, enrollmentId = row.enrollmentId, active = row.active,
          groupLabel = fresh.groups[row.groupId], enrollmentLabel = fresh.enrollments[row.enrollmentId] }
        state.message = nil
      end
      refresh(options)
    end)
    if button and button.SetDisabled then
      button:SetDisabled(not selected or state.pending == true or type(options.onSetActive) ~= "function")
    end
  end

  local confirmation = state.confirmation
  if confirmation and not state.pending then
    ui.AddLabel(shell, parent, text("REVIEW", "Review before confirming:") .. " "
      .. confirmation.groupLabel .. " (" .. confirmation.groupId .. ") / "
      .. confirmation.enrollmentLabel .. " (" .. confirmation.enrollmentId .. ")", true)
    local caption = confirmation.kind == "create" and text("CONFIRM_CREATE", "Confirm creation")
      or (confirmation.active and text("CONFIRM_DISABLE", "Confirm deactivation")
      or text("CONFIRM_ENABLE", "Confirm reactivation"))
    local actions = ui.AddInlineGroup(shell, parent)
    ui.AddButton(shell, actions, caption, function()
      if not alive() or state.confirmation ~= confirmation then return end
      local fresh = snapshot(options)
      if blocked(fresh) then return end
      local row = confirmation.id and fresh.byId[confirmation.id]
      local unchanged = fresh.groups[confirmation.groupId] == confirmation.groupLabel
        and fresh.enrollments[confirmation.enrollmentId] == confirmation.enrollmentLabel
      if confirmation.kind == "create" then
        unchanged = unchanged and state.groupId == confirmation.groupId
          and state.enrollmentId == confirmation.enrollmentId
          and not (fresh.pairsByGroup[confirmation.groupId]
            and fresh.pairsByGroup[confirmation.groupId][confirmation.enrollmentId])
      else
        unchanged = unchanged and state.assignmentId == confirmation.id and visible[confirmation.id]
          and row and row.groupId == confirmation.groupId
          and row.enrollmentId == confirmation.enrollmentId and row.active == confirmation.active
          and row.revision == confirmation.revision
      end
      if not unchanged then
        state.confirmation = nil
        state.message = text("CHANGED", "Data changed; review and confirm again.")
        refresh(options)
        return
      end
      local callback = confirmation.kind == "create" and options.onCreate or options.onSetActive
      if type(callback) ~= "function" then
        state.confirmation = nil; failure(state, "UNAVAILABLE"); refresh(options); return
      end
      local operation = { entityType = "ASSIGNMENT", entityId = confirmation.id,
        expectedRevision = confirmation.kind == "create" and 0 or confirmation.revision,
        data = { groupId = confirmation.groupId, enrollmentId = confirmation.enrollmentId,
          active = confirmation.kind == "create" or not confirmation.active } }
      state.confirmation, state.busy = nil, true
      local ok, committed, code = pcall(callback, operation)
      state.busy = false
      if ok and committed == true then
        state.message = text("SAVED", "Assignment saved.")
      elseif not ok then
        failure(state, "PENDING")
        report("CALLBACK_EXCEPTION")
      else
        failure(state, code)
      end
      refresh(options)
    end)
    ui.AddButton(shell, actions, text("CANCEL", "Cancel"), function()
      if not alive() or state.confirmation ~= confirmation then return end
      changed(); refresh(options)
    end)
  end
  return model
end
