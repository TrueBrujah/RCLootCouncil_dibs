-- Unmounted punctual-event and weekly-series creation editor.
-- Load after AceGUI and RaidCalendar.
-- NewState(mode, initial) copies only event fields; mode is "create" or "edit".
-- NewSeriesState(initial) copies SERIES fields into a create-only draft.
-- NewRecurringEditState(scope, initial) creates an "occurrence", "future" or
-- "series" edit draft; the controller owns identity, revision and confirmation.
-- The caller sets future.startDate to the original occurrence date. Occurrence
-- group/instance and future start date are read-only inherited values.
-- Render(shell, parent, state, options) requires groups/instances maps of ID to
-- display label, onSave(event), onBack(state), and onRefresh(). The caller releases old
-- children before rerendering and retains state across navigation. onBack(state)
-- leaves the editor at step one without discarding the draft.
-- onSave receives a fresh EVENT or SERIES data table, not identity/revision/authority.
-- Return true only for committed success; false/nil plus an optional safe error
-- code is failure. PENDING or an exception means the outcome is unknown: retain
-- this state and call ResolvePending(state, committed, code) only after a
-- definitive external result, then rerender. Never retry an uncertain write.
-- The caller owns this volatile state across navigation and reopening; it must
-- durably reconcile unresolved writes if the state or UI session is destroyed.
-- The caller owns the operation identity and its outcome evidence. Non-PENDING
-- failure must mean definitively not committed; otherwise return PENDING.
-- An edit may offer deletion only when onDelete() is supplied; it runs solely
-- after a second, explicit confirmation and follows the same return contract.
-- Neither input records nor choice maps are modified; no domain service is read.
local Dibs = _G.Dibs
local Editor = {}
Dibs.SeasonCalendarEditor = Editor

-- FR-081: the draft unions carry guild fields alongside raid fields; which
-- ones reach the wire is decided kind-aware at save time, never by the shape
-- of the draft itself. kind defaults to RAID, exactly what legacy data means.
local fields = { "kind", "title", "description", "groupId", "instanceId", "date",
  "time", "timeBasis", "duration", "difficulty" }
local seriesFields = { "kind", "title", "description", "groupId", "instanceId", "startDate",
  "endDate", "weekday", "time", "timeBasis", "duration", "difficulty" }
-- Output shapes per kind: guild events never carry raid references, raid
-- events never carry titles, and kind itself is only written when GUILD —
-- raid data stays byte-identical to the pre-FR-081 shape.
local raidEventOut = { "groupId", "instanceId", "date", "time", "timeBasis", "duration", "difficulty" }
local guildEventOut = { "kind", "title", "description", "date", "time", "timeBasis", "duration" }
local raidSeriesOut = { "groupId", "instanceId", "startDate", "endDate", "weekday",
  "time", "timeBasis", "duration", "difficulty" }
local guildSeriesOut = { "kind", "title", "description", "startDate", "endDate", "weekday",
  "time", "timeBasis", "duration" }
local weekdayNames = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }

local function text(key, fallback)
  local value = Dibs.L and Dibs.L["SEASON_CALENDAR_EDITOR_" .. key]
  return type(value) == "string" and value ~= "" and value or fallback
end

local function copyFields(source, keys)
  local copy = {}
  for _, field in ipairs(keys) do copy[field] = source[field] end
  return copy
end

function Editor.NewState(mode, initial)
  if (mode ~= "create" and mode ~= "edit") or (initial ~= nil and type(initial) ~= "table") then
    return nil, "invalid-parameters"
  end
  local draft = copyFields(initial or {}, fields)
  return { mode = mode, step = 1, draft = draft }
end

function Editor.NewSeriesState(initial)
  if initial ~= nil and type(initial) ~= "table" then return nil, "invalid-parameters" end
  local draft = copyFields(initial or {}, seriesFields)
  return { mode = "create-series", step = 1, draft = draft }
end

function Editor.NewRecurringEditState(scope, initial)
  if type(initial) ~= "table" or (scope ~= "occurrence" and scope ~= "future" and scope ~= "series") then
    return nil, "invalid-parameters"
  end
  local isSeries = scope ~= "occurrence"
  local draft = copyFields(initial, isSeries and seriesFields or fields)
  return { mode = "edit-recurring-" .. scope, step = 1, draft = draft }
end

local function validChoice(choices, value)
  return type(value) == "string" and type(choices[value]) == "string" and choices[value] ~= ""
end

local function validText(value, bound)
  return type(value) == "string" and #value >= 1 and #value <= bound
    and value:match("%S") and not value:find("[%c]")
end

local function validate(state, options, step)
  local draft = state.draft
  local guild = draft.kind == "GUILD"
  if step == 1 then
    if guild then
      -- FR-081: guild events are identified by their title; there are no
      -- raid references to choose. The bounds mirror the service contract.
      -- Occurrence exceptions never carry titles — those live on the series —
      -- so their step 1 has nothing to validate at all.
      if state.mode ~= "edit-recurring-occurrence" then
        if not validText(draft.title, 120) then
          return text("ERROR_TITLE", "Enter a title of 1 to 120 characters.")
        end
        if draft.description ~= nil and draft.description ~= ""
          and not validText(draft.description, 2000) then
          return text("ERROR_DESCRIPTION", "The description must stay under 2000 characters.")
        end
      end
      return nil
    end
    if not validChoice(options.groups, draft.groupId) then
      return text("ERROR_GROUP", "Choose a group.")
    end
    if not validChoice(options.instances, draft.instanceId) then
      return text("ERROR_INSTANCE", "Choose a raid.")
    end
  else
    if state.mode == "create-series" or state.mode == "edit-recurring-future"
      or state.mode == "edit-recurring-series" then
      if not Dibs.RaidCalendar.ValidateDate(draft.startDate) then
        return text("SERIES_ERROR_START", "Enter a valid series start date (YYYY-MM-DD).")
      end
      if draft.endDate ~= nil and draft.endDate ~= "" then
        if not Dibs.RaidCalendar.ValidateDate(draft.endDate) then
          return text("SERIES_ERROR_END", "Enter a valid end date or leave it blank.")
        end
        if draft.endDate < draft.startDate then
          return text("SERIES_ERROR_RANGE", "The end date must not be before the start date.")
        end
      end
      if type(draft.weekday) ~= "number" or draft.weekday ~= math.floor(draft.weekday)
        or draft.weekday < 1 or draft.weekday > 7 then
        return text("SERIES_ERROR_WEEKDAY", "Choose a weekday for the weekly series.")
      end
    elseif not Dibs.RaidCalendar.ValidateDate(draft.date) then
      return text("ERROR_DATE", "Enter a valid date (YYYY-MM-DD).")
    end
    local hour = type(draft.time) == "string" and draft.time:match("^([0-2][0-9]):[0-5][0-9]$")
    if not hour or tonumber(hour) > 23 then return text("ERROR_TIME", "Enter a valid time (HH:MM).") end
    if type(draft.timeBasis) ~= "string" or #draft.timeBasis > 80
      or not draft.timeBasis:match("%S") or draft.timeBasis:find("[%c]") then
      return text("ERROR_TIME_BASIS", "Enter the time basis, for example server time.")
    end
    local duration = type(draft.duration) == "string" and draft.duration:match("^%d+$")
      and tonumber(draft.duration) or (type(draft.duration) == "number" and draft.duration or nil)
    if not duration or duration ~= math.floor(duration) or duration < 1 or duration > 1440 then
      return text("ERROR_DURATION", "Enter a duration from 1 to 1440 minutes.")
    end
    if not guild and draft.difficulty ~= "NORMAL" and draft.difficulty ~= "HEROIC"
      and draft.difficulty ~= "MYTHIC" then
      return text("ERROR_DIFFICULTY", "Choose a difficulty.")
    end
  end
end

local function refresh(options)
  if type(options.onRefresh) == "function" then options.onRefresh() end
end

local function failure(state, code)
  local suffix = ""
  if type(code) == "string" and #code <= 64 and code:match("^[%w_%-]+$") then
    suffix = " (" .. code .. ")"
  end
  state.message = text("ERROR_SERVICE", "The action failed. Review the error and try again.") .. suffix
end

local function invoke(state, options, callback, argument, successText)
  if state.busy or state.pending then return end
  state.busy = true
  local ok, accepted, code = pcall(callback, argument)
  state.busy = false
  if ok and accepted == true then
    state.message = successText
    state.confirmDelete = false
  elseif not ok or code == "PENDING" then
    state.pending = { successText = successText }
    state.message = text("UNKNOWN_OUTCOME", "The outcome is unknown; resolve it before making further changes.")
    if Dibs.DebugLogs and type(Dibs.DebugLogs.Add) == "function" then
      pcall(Dibs.DebugLogs.Add, "ui", 1, ok and "SEASON_CALENDAR_EDITOR_PENDING"
        or "SEASON_CALENDAR_EDITOR_CALLBACK_ERROR")
    end
  else
    failure(state, code)
  end
  refresh(options)
end

function Editor.ResolvePending(state, committed, code)
  if type(state) ~= "table" or type(state.pending) ~= "table" or type(committed) ~= "boolean"
    or code == "PENDING" then return nil, "invalid-parameters" end
  local pending = state.pending
  state.renderVersion = (state.renderVersion or 0) + 1
  state.pending, state.confirmDelete = nil, false
  if committed then state.message = pending.successText else failure(state, code) end
  return true
end

function Editor.Render(shell, parent, state, options)
  local ui, calendar = Dibs.AceGUI, Dibs.RaidCalendar
  if not ui or not calendar or type(calendar.ValidateDate) ~= "function" then
    return nil, "dependencies-unavailable"
  end
  if type(state) ~= "table" or type(state.draft) ~= "table"
    or (state.mode ~= "create" and state.mode ~= "edit" and state.mode ~= "create-series"
      and state.mode ~= "edit-recurring-occurrence" and state.mode ~= "edit-recurring-future"
      and state.mode ~= "edit-recurring-series")
    or (state.step ~= 1 and state.step ~= 2 and state.step ~= 3)
    or type(options) ~= "table" or type(options.groups) ~= "table"
    or type(options.instances) ~= "table" or type(options.onSave) ~= "function"
    or type(options.onBack) ~= "function" or type(options.onRefresh) ~= "function" then
    return nil, "invalid-parameters"
  end
  state.renderVersion = (state.renderVersion or 0) + 1
  local generation = state.renderVersion
  local function alive()
    return state.renderVersion == generation and not state.busy and not state.pending
      and (type(options.isActive) ~= "function" or options.isActive())
  end
  if state.pending then
    ui.AddLabel(shell, parent, text("UNKNOWN_OUTCOME", "The outcome is unknown; resolve it before making further changes."), true)
    return true
  end
  local draft = state.draft
  local isRecurring = state.mode:match("^edit%-recurring%-") ~= nil
  local isOccurrence = state.mode == "edit-recurring-occurrence"
  local isSeries = state.mode == "create-series" or state.mode == "edit-recurring-future"
    or state.mode == "edit-recurring-series"
  local weekdays = {}
  for index, name in ipairs(weekdayNames) do
    local value = Dibs.L and Dibs.L["SEASON_CALENDAR_WEEKDAY_" .. index]
    weekdays[index] = type(value) == "string" and value ~= "" and value or name
  end
  local difficulty = {
    NORMAL = text("NORMAL", "Normal"), HEROIC = text("HEROIC", "Heroic"),
    MYTHIC = text("MYTHIC", "Mythic"),
  }
  local function changed(field, value)
    if not alive() then return end
    draft[field], state.message, state.confirmDelete = value, nil, false
  end
  local function selectField(field, label, values)
    local initializing = true
    local control = ui.AddDropdown(shell, parent, label, values, function(value)
      if not initializing then changed(field, value) end
    end, 300)
    if control and draft[field] ~= nil then ui.SetValue(control, draft[field]) end
    initializing = false
  end
  local function editField(field, label)
    local initializing = true
    local control = ui.AddEditBox(shell, parent, label, function(value)
      if not initializing then changed(field, value) end
    end, 300)
    if control and control.DisableButton then control:DisableButton(true) end
    if control and control.SetText then control:SetText(tostring(draft[field] or "")) end
    initializing = false
  end
  ui.AddHeader(shell, parent, isRecurring and text("RECURRING_EDIT", "Edit recurring session")
    or (isSeries and text("SERIES_CREATE", "Create a weekly series")
    or (state.mode == "create" and text("CREATE", "Create a session") or text("EDIT", "Edit a session"))))
  if state.message then ui.AddLabel(shell, parent, state.message, true) end
  local guild = draft.kind == "GUILD"
  local kindChoice = {
    RAID = text("KIND_RAID", "Raid session"),
    GUILD = text("KIND_GUILD", "Guild event"),
  }
  if state.step == 1 then
    -- FR-081: the kind is the first discrimination of the creation journey,
    -- Outlook-style. It is immutable once saved — edit modes never offer it.
    if state.mode == "create" or state.mode == "create-series" then
      local initializingKind = true
      local kindControl = ui.AddDropdown(shell, parent, text("KIND", "Event type"), kindChoice, function(value)
        if initializingKind or not alive() then return end
        -- nil is RAID everywhere below the UI, exactly the service semantics;
        -- the discriminator is only ever written when it is GUILD.
        local selected = value ~= "GUILD" and nil or "GUILD"
        if selected ~= draft.kind then
          draft.kind, state.message, state.confirmDelete = selected, nil, false
          refresh(options)
        end
      end, 300)
      if kindControl then ui.SetValue(kindControl, draft.kind or "RAID") end
      initializingKind = false
    end
    if guild then
      if isOccurrence then
        ui.AddLabel(shell, parent, text("GUILD_OCCURRENCE_INHERITED",
          "The title and description are inherited from the series; only the schedule can change here."), true)
      else
        ui.AddHeader(shell, parent, text("STEP_1_GUILD", "Step 1 of 3: Describe the event"))
        ui.AddLabel(shell, parent, text("STEP_1_GUILD_HELP", "Guild events are visible to the whole guild; they carry no raid, group or difficulty."), true)
        editField("title", text("EVENT_TITLE", "Title"))
        editField("description", text("EVENT_DESCRIPTION", "Description (optional)"))
      end
    end
    if not guild then
    ui.AddHeader(shell, parent, text("STEP_1", "Step 1 of 3: Choose the raid"))
    ui.AddLabel(shell, parent, text("STEP_1_HELP", "Choose who will attend and where the session takes place."), true)
    end
    if guild then
      -- No raid references exist for guild events; step 1 is complete above.
    elseif isOccurrence then
      ui.AddLabel(shell, parent, text("RECURRING_INHERITED", "Group and raid are inherited from the series."), true)
      ui.AddLabel(shell, parent, text("GROUP", "Group") .. ": " .. tostring(options.groups[draft.groupId] or text("UNKNOWN", "Unknown")), true)
      ui.AddLabel(shell, parent, text("INSTANCE", "Raid") .. ": " .. tostring(options.instances[draft.instanceId] or text("UNKNOWN", "Unknown")), true)
    else
      if type(state.pendingSelection) == "table" then
        local choices = state.pendingSelection.field == "groupId" and options.groups or options.instances
        local matches = {}
        for id, label in pairs(choices) do
          if label == state.pendingSelection.name then matches[#matches + 1] = id end
        end
        if #matches == 1 then
          draft[state.pendingSelection.field] = matches[1]
          state.pendingSelection = nil
        elseif #matches > 1 then state.pendingSelection = nil end
      end
      if options.hideGroup ~= true then
        selectField("groupId", text("GROUP", "Group"), options.groups)
      end
      if not next(options.instances) then
        ui.AddLabel(shell, parent, text("NO_INSTANCES", "No raids are available yet. Create one below."), true)
      end
      selectField("instanceId", text("INSTANCE", "Raid"), options.instances)
      local function inlineCreation(fieldName, nameLabel, buttonLabel, stateField)
        if type(options.onCreateChoice) ~= "function" then return end
        if fieldName == "groupId" and next(options.groups) then return end
        local row = ui.AddInlineGroup(shell, parent)
        local initializing = true
        local control = ui.AddEditBox(shell, row, nameLabel, function(value)
          if not initializing then
            if not alive() then return end
            state[stateField] = value
          end
        end, 200)
        if control and control.DisableButton then control:DisableButton(true) end
        if control and control.SetText then control:SetText(tostring(state[stateField] or "")) end
        initializing = false
        ui.AddButton(shell, row, buttonLabel, function()
          if not alive() then return end
          local name = state[stateField]
          if type(name) ~= "string" or not name:match("%S") or #name > 80 then
            state.message = text("ERROR_NAME", "Enter a name of 1 to 80 characters.")
            refresh(options)
            return
          end
          local accepted, message = options.onCreateChoice(fieldName == "groupId" and "group" or "instance", name)
          if accepted == true then
            state[stateField] = nil
            state.pendingSelection = { field = fieldName, name = name }
            state.message = message or text("CREATED", "Created locally.")
          else
            state.message = message or text("ERROR_SERVICE", "The action failed. Review the error and try again.")
          end
          refresh(options)
        end)
      end
      inlineCreation("instanceId", text("INSTANCE_NAME", "Raid name"), text("CREATE_INSTANCE", "Create raid"), "newInstanceName")
      inlineCreation("groupId", text("GROUP_NAME", "Group name"), text("CREATE_GROUP", "Create group"), "newGroupName")
    end
  elseif state.step == 2 then
    ui.AddHeader(shell, parent, text("STEP_2", "Step 2 of 3: Set the schedule"))
    ui.AddLabel(shell, parent, text("STEP_2_HELP", "Use a civil date and state the time basis; no time-zone conversion is performed."), true)
    if isSeries then
      ui.AddLabel(shell, parent, text("SERIES_HELP",
        "Repeats every week on the chosen weekday between the inclusive dates. Leave the end date blank for no end."), true)
      if state.mode == "edit-recurring-future" then
        ui.AddLabel(shell, parent, text("RECURRING_CUT", "Split at the original occurrence date:") .. " "
          .. tostring(draft.startDate or ""), true)
      else
        editField("startDate", text("SERIES_START", "Start date (YYYY-MM-DD)"))
      end
      editField("endDate", text("SERIES_END", "End date (YYYY-MM-DD, optional)"))
      selectField("weekday", text("SERIES_WEEKDAY", "Weekday"), weekdays)
    else
      editField("date", text("DATE", "Date (YYYY-MM-DD)"))
    end
    editField("time", text("TIME", "Start time (HH:MM)"))
    editField("timeBasis", text("TIME_BASIS", "Time basis (for example server time)"))
    editField("duration", text("DURATION", "Duration (minutes)"))
    if not guild then
      selectField("difficulty", text("DIFFICULTY", "Difficulty"), difficulty)
    end
  else
    ui.AddHeader(shell, parent, text("STEP_3", "Step 3 of 3: Review and save"))
    ui.AddLabel(shell, parent, text("STEP_3_HELP", "Nothing is saved until you select Save."), true)
    local summary = {}
    if guild then
      summary[#summary + 1] = { text("KIND", "Event type"), kindChoice[draft.kind] }
      if not isOccurrence then
        summary[#summary + 1] = { text("EVENT_TITLE", "Title"), draft.title }
        if draft.description ~= nil and draft.description ~= "" then
          summary[#summary + 1] = { text("EVENT_DESCRIPTION", "Description (optional)"), draft.description }
        end
      end
    else
      if options.hideGroup ~= true then
        summary[#summary + 1] = { text("GROUP", "Group"), options.groups[draft.groupId] }
      end
      summary[#summary + 1] = { text("INSTANCE", "Raid"), options.instances[draft.instanceId] }
    end
    if isSeries then
      summary[#summary + 1] = { text("SERIES_FREQUENCY", "Frequency"), text("SERIES_WEEKLY", "Weekly") }
      summary[#summary + 1] = { text("SERIES_START", "Start date (YYYY-MM-DD)"), draft.startDate }
      summary[#summary + 1] = { text("SERIES_END", "End date (YYYY-MM-DD, optional)"),
        draft.endDate ~= nil and draft.endDate ~= "" and draft.endDate or text("SERIES_NO_END", "No end date") }
      summary[#summary + 1] = { text("SERIES_WEEKDAY", "Weekday"), weekdays[draft.weekday] }
    else
      summary[#summary + 1] = { text("DATE", "Date (YYYY-MM-DD)"), draft.date }
    end
    summary[#summary + 1] = { text("TIME", "Start time (HH:MM)"), draft.time }
    summary[#summary + 1] = { text("TIME_BASIS", "Time basis (for example server time)"), draft.timeBasis }
    summary[#summary + 1] = { text("DURATION", "Duration (minutes)"), draft.duration }
    if not guild then
      summary[#summary + 1] = { text("DIFFICULTY", "Difficulty"), difficulty[draft.difficulty] }
    end
    for _, row in ipairs(summary) do
      ui.AddLabel(shell, parent, row[1] .. ": " .. tostring(row[2] or text("UNKNOWN", "Unknown")), true)
    end
  end
  local actions = ui.AddInlineGroup(shell, parent)
  ui.AddButton(shell, actions, text("BACK", "Back"), function()
    if not alive() then return end
    state.message, state.confirmDelete = nil, false
    if state.step > 1 then state.step = state.step - 1; refresh(options)
    else options.onBack(state) end
  end)
  if state.step < 3 then
    ui.AddButton(shell, actions, text("NEXT", "Next"), function()
      if not alive() then return end
      state.message = validate(state, options, state.step)
      if not state.message then state.step = state.step + 1 end
      state.confirmDelete = false
      refresh(options)
    end)
  else
    ui.AddButton(shell, actions, text("SAVE", "Save"), function()
      if not alive() then return end
      state.message = validate(state, options, 1)
      if state.message then state.step = 1; refresh(options); return end
      state.message = validate(state, options, 2)
      if state.message then state.step = 2; refresh(options); return end
      -- FR-081: the wire shape is decided by kind, never by the draft union —
      -- guild output carries no raid references, raid output no titles, and
      -- kind itself is written only when GUILD so raid data keeps the legacy
      -- shape byte for byte.
      local occurrenceGuildOut = { "kind", "date", "time", "timeBasis", "duration" }
      local outFields
      if state.mode == "edit-recurring-occurrence" then
        -- Titles never live on occurrence exceptions, whatever the kind.
        outFields = guild and occurrenceGuildOut
          or { "groupId", "instanceId", "date", "time", "timeBasis", "duration", "difficulty" }
      else
        outFields = guild
          and (isSeries and guildSeriesOut or guildEventOut)
          or (isSeries and raidSeriesOut or raidEventOut)
      end
      local event = copyFields(draft, outFields)
      event.duration = tonumber(event.duration)
      if event.description == "" then event.description = nil end
      if isSeries and event.endDate == "" then event.endDate = nil end
      invoke(state, options, options.onSave, event,
        isRecurring and text("RECURRING_SAVED", "Recurring session changes saved.")
          or (isSeries and text("SERIES_SAVED", "Weekly series saved.") or text("SAVED", "Session saved.")))
    end)
  end
  if state.mode == "edit" and type(options.onDelete) == "function" then
    if state.confirmDelete then
      ui.AddLabel(shell, parent, text("DELETE_WARNING", "Delete this session? This action may be irreversible."), true)
      local confirmation = ui.AddInlineGroup(shell, parent)
      ui.AddButton(shell, confirmation, text("CONFIRM_DELETE", "Confirm deletion"), function()
        if not alive() or not state.confirmDelete or type(options.onDelete) ~= "function" then return end
        invoke(state, options, options.onDelete, nil, text("DELETED", "Session deleted."))
      end)
      ui.AddButton(shell, confirmation, text("CANCEL_DELETE", "Cancel deletion"), function()
        if not alive() then return end
        state.confirmDelete = false; state.message = nil; refresh(options)
      end)
    else
      ui.AddButton(shell, parent, text("DELETE", "Delete session"), function()
        if not alive() then return end
        state.confirmDelete = true; state.message = nil; refresh(options)
      end)
    end
  end
  return true
end
