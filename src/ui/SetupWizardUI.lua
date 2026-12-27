-- SetupWizardUI: standalone Guided Setup window (spec 021 FR-038 to FR-042).
-- The setup workflow renders in its own window instead of an embedded Officer
-- page; correction links close it and open the authoritative Officer page.
local Dibs = _G.Dibs

Dibs.SetupWizardUI = Dibs.SetupWizardUI or {}

local function wizardCanViewOfficerData()
  local role = Dibs.OfficerUI and Dibs.OfficerUI.GetPresentationRole and Dibs.OfficerUI.GetPresentationRole()
  return role == "gm" or role == "officer"
end

local WIZARD_OVERALL_LABEL = {
  NEW_INSTALLATION = "New installation", MIGRATION_REQUIRED = "Existing data requires review",
  BLOCKED = "Blocked", PARTIALLY_CONFIGURED = "Partially configured", READY_FOR_RAID = "Ready for raid",
}

local SETUP_ACTION_GUIDANCE = {
  initialize = "ledger", lootRules = "loot_types", policy = "operationalPolicy",
}

function Dibs.SetupWizardUI.SaveDraft(frame)
  if frame._wizardGuildKey and frame._wizardGuildKey ~= Dibs.GetGuildKey() then return false, "GUILD_CONTEXT_CHANGED" end
  if Dibs.Wizard.SaveSetupProgress and frame.turnkeySeasonDraft then
    local source, saved = frame.turnkeySeasonDraft, {}
    for _, key in ipairs({ "name", "categories", "raidRules", "timeZone", "scheduleRows",
      "raidDifficulties", "operationId", "enabled" }) do
      saved[key] = Dibs.DeepCopy(source[key])
    end
    for _, field in ipairs({ "Start", "End", "RegistrationStart", "RegistrationEnd" }) do
      for _, part in ipairs({ "Date", "Hour", "Minute" }) do
        local key = "seasonalRosterNew" .. field .. part
        saved[key] = source[key]
      end
    end
    local ok, reason = Dibs.Wizard.SaveSetupProgress({ seasonDraft = saved })
    frame.wizardSaveError = ok and nil or reason
    return ok, reason
  end
end

-- Rank allocations are edited with the season's own configuration. Reuse that
-- surface for the Guided Setup rank step without activating an accounting season.
local function seasonalRankRoute(frame)
  local currentId = Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId()
  local roster = Dibs.SeasonalRoster
  if not roster or type(roster.ListSeasons) ~= "function"
    or not Dibs.OperationalPolicy or not Dibs.OperationalPolicy.IsModuleEnabled
    or not Dibs.OperationalPolicy.IsModuleEnabled("seasonalRoster") then return nil end
  local ok, seasons = pcall(roster.ListSeasons)
  if not ok or type(seasons) ~= "table" then return nil end
  local selected, current, unique, count = nil, nil, nil, 0
  for _, season in ipairs(seasons) do
    local lifecycle = season.lifecycle or {}
    if not lifecycle.readOnly
      and lifecycle.seasonStatus ~= "COMPLETED" and lifecycle.seasonStatus ~= "ARCHIVED" then
      count, unique = count + 1, season
      if season.seasonId == frame.seasonalRosterSeasonId then selected = season end
      if season.seasonId == currentId then current = season end
    end
  end
  local target = selected or current or (count == 1 and unique)
  if target then
    if frame.seasonalRosterSeasonId ~= target.seasonId then
      frame.seasonalRosterSeasonId = target.seasonId
      frame.seasonalRosterDraftLoadedSeasonId = nil
      frame.seasonalRosterActivationPreview, frame.seasonalRosterReconciliationPreview = nil, nil
      frame.seasonActivateConfirmed, frame.seasonReconcileConfirmed = false, false
      frame.seasonalRosterCompleteConfirm, frame.seasonalRosterArchiveConfirm = nil, nil
    end
    frame.seasonalRosterPage, frame.seasonalRosterShowNewSeason = "configuration", false
    frame.seasonRankSections = frame.seasonRankSections or {}
    frame.seasonRankSections.sections = frame.seasonRankSections.sections or {}
    frame.seasonRankSections.sections.ranks = true
    frame.seasonRankSetupRequested = target.seasonId
    return "seasonalRoster"
  elseif count > 1 then
    frame.seasonalRosterPage, frame.seasonalRosterShowNewSeason = "configuration", false
    frame.seasonalRosterMessage = (Dibs.L or {}).SEASONAL_ROSTER_SELECT_RANK_SEASON
      or "Select the season whose rank allocations you want to configure. The active accounting season is unchanged."
    return "seasonalRoster"
  end
end

function Dibs.SetupWizardUI.OpenCorrection(frame, step)
  Dibs.SetupWizardUI.SaveDraft(frame)
  local route = step.route or "wizard"
  if step.prepareSeason then
    frame.turnkeySeasonDraft = frame.turnkeySeasonDraft or { categories = "MYTHIC, HEROIC" }
    frame.turnkeySeasonDraft.enabled = true
    Dibs.SetupWizardUI.SaveDraft(frame)
  end
  if route == "wizard" then
    -- Stage-only corrections (configure/verify navigation) stay inside the wizard.
    Dibs.Wizard.SaveSetupProgress({ correctionRoute = route, issueId = step.id })
    if step.stage then Dibs.Wizard.SetCurrentStage(step.stage) end
    if frame and frame.Refresh then frame:Refresh() end
    return
  end
  -- FR-040: corrections run on the authoritative Officer page. Close the wizard
  -- (progress is already persisted) and open the Officer window on that page.
  -- The seasonal rank targeting applies to the Officer frame, carrying over the
  -- season the wizard was pointing at.
  Dibs.SetupWizardUI.Close()
  local officer = Dibs.OfficerUI and Dibs.OfficerUI.CreateWindow and Dibs.OfficerUI.CreateWindow(nil, true)
  if officer then
    if frame.seasonalRosterSeasonId then
      officer.seasonalRosterSeasonId = frame.seasonalRosterSeasonId
    end
    if step.id == "rankRules" and route == "ranks" then
      route = seasonalRankRoute(officer) or route
    end
    Dibs.Wizard.SaveSetupProgress({ correctionRoute = route, issueId = step.id })
    if step.stage then Dibs.Wizard.SetCurrentStage(step.stage) end
    officer:ActivateRoute(route)
  end
end

function Dibs.SetupWizardUI.BuildSeasonOptions(frame, previewOnly)
  local draft = frame.turnkeySeasonDraft
  if not draft or not draft.enabled then return nil end
  local previousSections = Dibs.DeepCopy(draft.sections or {})
  local input, reason = Dibs.OfficerUI.BuildSeasonFormInput(draft)
  if previewOnly then draft.sections = previousSections end
  if not input then return nil, reason end
  input.registrationState, input.lifecycleState = "DRAFT", "DRAFT"
  -- Reuse this ID across retries. The domain service owns replay and conflicts.
  draft.operationId = draft.operationId or Dibs.NewId("wizard-season")
  Dibs.SetupWizardUI.SaveDraft(frame)
  return { seasonDraft = input, seasonOperationId = draft.operationId }
end

function Dibs.SetupWizardUI.RenderSeasonDraft(shell, parent, frame)
  local ui, strings = Dibs.AceGUI, Dibs.L or {}
  local section = Dibs.Midnight.CreatePanel(shell, parent, strings.WIZARD_ACTION_SEASON_DRAFT_TITLE)
  local seasons, historyReason
  if Dibs.SeasonalRoster and Dibs.SeasonalRoster.GetPreservedHistory then
    seasons, historyReason = Dibs.SeasonalRoster.GetPreservedHistory()
  end
  if not seasons then
    ui.AddLabel(shell, section, tostring(historyReason or "SEASON_SERVICE_UNAVAILABLE"), true)
    return
  end
  if #seasons > 0 then
    ui.AddLabel(shell, section, strings.WIZARD_SEASON_EXISTING, true)
    -- A completed/retried wizard must never submit the old draft a second time.
    if frame.turnkeySeasonDraft then frame.turnkeySeasonDraft.enabled = false end
    if Dibs.Wizard.GetNavigationAccess().routes.seasonalRoster then
      ui.AddButton(shell, section, strings.WIZARD_SEASON_OPEN, function()
        frame:ActivateRoute("seasonalRoster")
      end, 220)
    end
    return
  end
  local module = Dibs.OperationalPolicy.GetModuleStatus("seasonalRoster")
  if not module or not module.enabled then
    ui.AddLabel(shell, section, strings.WIZARD_SEASON_DISABLED, true)
    if frame.turnkeySeasonDraft then frame.turnkeySeasonDraft.enabled = false end
    return
  end
  frame.turnkeySeasonDraft = frame.turnkeySeasonDraft or { categories = "MYTHIC, HEROIC" }
  local draft = frame.turnkeySeasonDraft
  draft.onDraftChanged = function() Dibs.SetupWizardUI.SaveDraft(frame) end
  draft.enabledControl = ui.AddCheckBox(shell, section, strings.WIZARD_SEASON_ENABLE, draft.enabled == true,
    function(value)
      draft.enabled = value == true; draft.message = nil
      draft.onDraftChanged(); frame:Refresh()
    end, 560)
  ui.AddLabel(shell, section, strings.WIZARD_SEASON_HELP, true)
  if not draft.enabled then return end
  Dibs.OfficerUI.RenderSeasonForm(shell, section, frame, draft)
  if draft.message then ui.AddLabel(shell, section, draft.message, true) end
end

local function renderWizardContent(shell, parent, frame, dbOverride)
  local strings = Dibs.L or {}
  if not wizardCanViewOfficerData() then
    Dibs.AceGUI.AddHeading(shell, parent, strings.OFFICER_NAV_GUIDED_SETUP_LABEL or "Guided Setup")
    Dibs.AceGUI.AddLabel(shell, parent, "Officer access required.", true)
    return
  end

  local guildKey = Dibs.GetGuildKey()
  if frame._wizardGuildKey ~= guildKey then
    local progress = Dibs.Wizard.GetSetupProgress()
    frame.turnkeySeasonDraft = progress.seasonDraft
    frame.turnkeySetupResult, frame.setupFeedback = nil, nil
    frame.turnkeyShowDetails = false
    frame._wizardGuildKey = guildKey
  end

  local viewModelStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local stage = Dibs.Wizard.GetCurrentStage()
  local selectedProfileId = Dibs.Wizard.GetSelectedProfileId()
  -- The full turnkey projection walks installation, ledger, sync, rank-rule,
  -- and readiness state. Only Verify displays those results, so defer it on
  -- Choose and Configure where it was adding noticeable UI-open latency.
  local status = stage == "verify" and Dibs.Wizard.GetTurnkeyStatus(nil, dbOverride) or nil
  local profiles, selectedProfile
  if stage == "choose" or stage == "configure" then
    profiles = Dibs.Wizard.GetProfiles()
    for _, profile in ipairs(profiles) do
      if profile.id == selectedProfileId then
        selectedProfile = profile
        break
      end
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "wizard-view-model", viewModelStartedAt)
  end

  Dibs.AceGUI.AddHeading(shell, parent, strings.WIZARD_TITLE or "DIBS Guided Setup",
    strings.UI_HELP_WIZARD)
  if status and frame.turnkeyShowDetails then
    Dibs.Midnight.AddStatusBadge(shell, parent,
      status.overallState == "READY_FOR_RAID" and "success"
        or status.overallState == "BLOCKED" and "danger" or "warning",
      tostring(strings["WIZARD_OVERALL_" .. status.overallState] or WIZARD_OVERALL_LABEL[status.overallState]))
  elseif status then
    Dibs.Midnight.AddStatusBadge(shell, parent, status.overallState == "READY_FOR_RAID" and "success" or "warning",
      status.overallState == "READY_FOR_RAID" and strings.WIZARD_PROGRESS_READY or strings.WIZARD_PROGRESS_PENDING)
  else
    Dibs.Midnight.AddStatusBadge(shell, parent, "info",
      strings.WIZARD_VERIFY_ON_STAGE or "Guild checks run on the Verify stage.")
  end

  local stageLabels = {
    choose = strings.WIZARD_STAGE_CHOOSE or "1 Choose",
    configure = strings.WIZARD_STAGE_CONFIGURE or "2 Configure",
    verify = strings.WIZARD_STAGE_VERIFY or "3 Verify",
  }
  local stageNavigationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local stageNav = Dibs.AceGUI.AddInlineGroup(shell, parent)
  for _, id in ipairs({ "choose", "configure", "verify" }) do
    local stageId = id
    local label = (stageId == stage and "> " or "") .. stageLabels[stageId]
    Dibs.AceGUI.AddButton(shell, stageNav, label, function()
      Dibs.Wizard.SetCurrentStage(stageId)
      frame:Refresh()
    end, 180)
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "wizard-stage-navigation", stageNavigationStartedAt)
  end

  local stageContentStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  if stage == "choose" then
    Dibs.AceGUI.AddHeading(shell, parent, stageLabels.choose)
    Dibs.AceGUI.AddLabel(shell, parent, strings.WIZARD_CHOOSE_HELP or
      "Choose a profile. Nothing changes until the next stage.", true)
    local profileList = Dibs.AceGUI.AddScrollableList(shell, parent, 540, 245) or parent
    for _, profile in ipairs(profiles or {}) do
      local profileId = profile.id
      local section = Dibs.Midnight.CreatePanel(shell, profileList, profile.label)
      Dibs.AceGUI.AddLabel(shell, section, profile.summary, true)
      for _, benefit in ipairs(profile.benefits or {}) do
        Dibs.AceGUI.AddLabel(shell, section, "- " .. tostring(benefit), true)
      end
      Dibs.AceGUI.AddButton(shell, section,
        profileId == selectedProfileId
          and ((strings.WIZARD_SELECTED or "Selected") .. ": " .. profile.label)
          or ((strings.WIZARD_CHOOSE or "Choose") .. " " .. profile.label),
        function()
          Dibs.Wizard.SetSelectedProfileId(profileId)
          Dibs.Wizard.SetCurrentStage("configure")
          frame:Refresh()
        end, 240)
    end
  elseif stage == "configure" then
    Dibs.AceGUI.AddHeading(shell, parent, stageLabels.configure .. " - " .. tostring(selectedProfile.label))
    Dibs.AceGUI.AddLabel(shell, parent, strings.WIZARD_CONFIGURE_HELP or
      "Review what will change before applying the selected setup.", true)
    local configurationList = Dibs.AceGUI.AddScrollableList(shell, parent, 520, 300) or parent
    Dibs.AceGUI.AddLabel(shell, configurationList, selectedProfile.summary, true)
    if selectedProfileId ~= "custom" then
      Dibs.SetupWizardUI.RenderSeasonDraft(shell, configurationList, frame)
    end
    local seasonOptions, seasonInputReason
    if selectedProfileId ~= "custom" then
      seasonOptions, seasonInputReason = Dibs.SetupWizardUI.BuildSeasonOptions(frame, true)
    end
    if seasonInputReason then
      Dibs.AceGUI.AddLabel(shell, configurationList,
        (strings.WIZARD_SEASON_INCOMPLETE or "Complete the season form before applying:")
          .. " " .. tostring(seasonInputReason), true)
    end
    local preview = Dibs.Wizard.PreviewProfile(selectedProfileId, nil, seasonOptions)
    frame.turnkeyConfigureDetails = frame.turnkeyConfigureDetails or {}
    local details = Dibs.OfficerUI.RenderSeasonDisclosure(shell, configurationList, frame,
      frame.turnkeyConfigureDetails, "profile", strings.WIZARD_PROFILE_DETAILS,
      strings.WIZARD_PRESERVED_TITLE)
    for _, action in ipairs(preview.actions or {}) do
      local tone = action.disposition == "ALREADY_READY" and "success"
        or action.disposition == "DEFERRED" and "warning" or "info"
      local disposition = strings["WIZARD_DISPOSITION_" .. tostring(action.disposition)]
        or strings.WIZARD_ACTION_FAILED
      local target = details or configurationList
      local badge = Dibs.Midnight.AddStatusBadge(shell, target, tone, action.title .. " — " .. disposition)
      Dibs.AceGUI.AddTooltip(badge, action.title, Dibs.OfficerUI.SetupIssueHelp({
        explanation = action.explanation, impact = action.outcome,
        nextAction = action.disposition == "DEFERRED"
          and Dibs.SetupAssistant.GetGuidance(SETUP_ACTION_GUIDANCE[action.id] or action.id)
          or action.disposition == "APPLY" and strings.WIZARD_CONFIGURE_HELP or nil,
      }))
      if details then
        Dibs.AceGUI.AddLabel(shell, details, action.explanation, true)
        Dibs.AceGUI.AddLabel(shell, details,
          (strings.WIZARD_RESULT or "Result") .. ": " .. tostring(action.outcome), true)
      end
    end
    if details then
      Dibs.AceGUI.AddHeader(shell, details, strings.WIZARD_PRESERVED_TITLE)
      for _, item in ipairs(preview.preserved or {}) do Dibs.AceGUI.AddLabel(shell, details, "- " .. tostring(item), true) end
    end
    local actions = Dibs.AceGUI.AddInlineGroup(shell, parent)
    if selectedProfileId == "custom" then
      local access = Dibs.Wizard.GetNavigationAccess()
      if not access.foundationReady then
        -- Custom setup must not depend on a settings route that is still hidden.
        -- Reuse the existing protected installation workflow inside the wizard.
        Dibs.OfficerUI.RenderInstallationPage(shell, configurationList, frame, dbOverride)
      else
        Dibs.AceGUI.AddButton(shell, actions, strings.WIZARD_OPEN_ADVANCED or "Open advanced settings", function()
          frame:ActivateRoute("settings")
        end, 200)
      end
    else
      Dibs.AceGUI.AddButton(shell, actions, strings.WIZARD_APPLY or "Apply this setup", function()
        local options, inputReason = Dibs.SetupWizardUI.BuildSeasonOptions(frame)
        if inputReason then
          frame.turnkeySeasonDraft.message = inputReason
          frame:SetStatus(inputReason, "danger")
          frame:Refresh()
          return
        end
        local result = Dibs.Wizard.ApplyProfile(selectedProfileId, nil, options)
        frame.turnkeySetupResult = result
        local firstFailure
        for _, action in ipairs(result.actions or {}) do
          if action.outcome == "FAILED" then firstFailure = action break end
        end
        local failureText = firstFailure
          and (tostring(firstFailure.title or firstFailure.id) .. " - " .. tostring(firstFailure.reasonCode))
          or tostring(result.reasonCode)
        frame:SetStatus(result.ok and (strings.WIZARD_APPLIED_STATUS or "Setup applied. Review the current guild status.")
          or ((strings.WIZARD_ATTENTION_STATUS or "Setup needs attention") .. ": " .. failureText),
          result.ok and "success" or "danger")
        if Dibs.PlayerUI and Dibs.PlayerUI.RefreshSetupAccess then Dibs.PlayerUI.RefreshSetupAccess() end
        Dibs.Wizard.SetCurrentStage("verify")
        frame:Refresh()
      end, 260)
    end
    local secondaryActions = Dibs.AceGUI.AddInlineGroup(shell, parent)
    Dibs.AceGUI.AddButton(shell, secondaryActions, strings.WIZARD_BACK_PROFILES or "Back to profiles", function()
      Dibs.Wizard.SetCurrentStage("choose")
      frame:Refresh()
    end, 180)
  else
    Dibs.AceGUI.AddHeading(shell, parent, stageLabels.verify)
    local nextStep = Dibs.Wizard.GetNextSetupStep(status)
    frame.turnkeyNextStep = nextStep
    if not frame.turnkeyShowDetails then
    local nextSection = Dibs.Midnight.CreatePanel(shell, parent, nextStep.title)
    Dibs.AceGUI.AddLabel(shell, nextSection,
      string.format(strings.WIZARD_PROGRESS_COUNT, nextStep.completed or 0, nextStep.total or 0), true)
    Dibs.AceGUI.AddLabel(shell, nextSection, nextStep.explanation, true)
    if not nextStep.done then
      Dibs.AceGUI.AddLabel(shell, nextSection, nextStep.nextAction, true)
      Dibs.AceGUI.AddButton(shell, nextSection, strings.WIZARD_CONTINUE_STEP, function()
        if nextStep.seasonId then frame.seasonalRosterSeasonId = nextStep.seasonId end
        Dibs.SetupWizardUI.OpenCorrection(frame, nextStep)
      end, 240)
    end
    Dibs.AceGUI.AddLabel(shell, parent, strings.WIZARD_RESUME_HELP, true)
    end
    local guidedActions = Dibs.AceGUI.AddInlineGroup(shell, parent)
    Dibs.AceGUI.AddButton(shell, guidedActions, strings.WIZARD_RECHECK_STEP, function() frame:Refresh() end, 180)
    Dibs.AceGUI.AddButton(shell, guidedActions,
      frame.turnkeyShowDetails and strings.WIZARD_HIDE_DETAILS or strings.WIZARD_SHOW_DETAILS, function()
        frame.turnkeyShowDetails = not frame.turnkeyShowDetails
        frame:Refresh()
      end, 220)
    if not frame.turnkeyShowDetails then
      Dibs.AceGUI.AddButton(shell, guidedActions, strings.WIZARD_REVIEW_PROFILE, function()
        Dibs.Wizard.SetCurrentStage("configure"); frame:Refresh()
      end, 180)
    else
    Dibs.AceGUI.AddLabel(shell, parent, strings.WIZARD_VERIFY_HELP, true)
    Dibs.AceGUI.AddLabel(shell, parent, strings.SETUP_HELP_HOVER, true)
    local verificationList = Dibs.AceGUI.AddScrollableList(shell, parent, 520, 300) or parent
    local lastAttempt = frame.turnkeySetupResult
    if lastAttempt and type(lastAttempt.actions) == "table" then
      local attempt = Dibs.Midnight.CreatePanel(shell, verificationList,
        strings.WIZARD_LAST_ATTEMPT or "Last setup attempt")
      for _, action in ipairs(lastAttempt.actions) do
        local actionRoute = action.route
        local outcomeText = action.outcome == "APPLIED" and (strings.WIZARD_ACTION_APPLIED or "Applied")
          or action.outcome == "FAILED" and (strings.WIZARD_ACTION_FAILED or "Failed")
          or action.outcome == "DEFERRED" and (strings.WIZARD_ACTION_DEFERRED or "Deferred")
          or (strings.WIZARD_ACTION_READY or "Already ready")
        local tone = action.outcome == "FAILED" and "danger"
          or action.outcome == "DEFERRED" and "warning"
          or "success"
        local badge = Dibs.Midnight.AddStatusBadge(shell, attempt, tone,
          tostring(action.title or action.id) .. " - " .. outcomeText)
        local nextAction = (action.outcome == "FAILED" or action.outcome == "DEFERRED")
          and Dibs.SetupAssistant.GetGuidance(SETUP_ACTION_GUIDANCE[action.id] or action.id, action.reasonCode) or nil
        local help = Dibs.OfficerUI.SetupIssueHelp({
          explanation = action.title or action.id, nextAction = nextAction, reasonCode = action.reasonCode,
        })
        Dibs.AceGUI.AddTooltip(badge, action.title, help)
        if action.reasonCode and (action.outcome == "FAILED" or action.outcome == "DEFERRED") then
          Dibs.AceGUI.AddLabel(shell, attempt,
            (strings.WIZARD_FAILURE_REASON or "Reason") .. ": " .. tostring(action.reasonCode), true)
        end
        if action.stage then
          Dibs.AceGUI.AddLabel(shell, attempt,
            (strings.WIZARD_FAILURE_STAGE or "Stage") .. ": " .. tostring(action.stage), true)
        end
        if action.id == "seasonDraft" and action.outcome == "APPLIED" and action.value then
          Dibs.AceGUI.AddButton(shell, attempt, strings.WIZARD_SEASON_OPEN, function()
            frame.seasonalRosterSeasonId = action.value
            Dibs.SetupWizardUI.OpenCorrection(frame, { id = "seasonDraft", route = "seasonalRoster" })
          end, 220)
        end
        if action.outcome == "FAILED" and actionRoute then
          Dibs.AceGUI.AddLabel(shell, attempt, nextAction, true)
          local correction = Dibs.AceGUI.AddButton(shell, attempt,
            (strings.WIZARD_OPEN or "Open") .. " "
              .. (actionRoute == "sync" and "Synchronization" or tostring(action.title or action.id)),
            function() Dibs.SetupWizardUI.OpenCorrection(frame, { id = action.id, route = actionRoute }) end, 220)
          Dibs.AceGUI.AddTooltip(correction, action.title, help)
        end
      end
    end
    for _, result in ipairs(status.verification or {}) do
      local correctionRoute = result.route
      local correctionTitle = result.title
      local section = Dibs.Midnight.CreatePanel(shell, verificationList,
        tostring(result.category) .. " - " .. tostring(result.title))
      local tone = result.severity == "BLOCKING" and "danger"
        or result.severity == "WARNING" and "warning"
        or result.severity == "READY" and "success" or "info"
      local badge = Dibs.Midnight.AddStatusBadge(shell, section, tone, result.severity)
      Dibs.AceGUI.AddTooltip(badge, result.title, Dibs.OfficerUI.SetupIssueHelp(result))
      Dibs.AceGUI.AddLabel(shell, section,
        (strings.WIZARD_CHECKED or "What DIBS checked") .. ": " .. tostring(result.explanation), true)
      Dibs.AceGUI.AddLabel(shell, section,
        (strings.WIZARD_IMPACT or "Impact") .. ": " .. tostring(result.impact), true)
      if result.route then
        if result.nextAction then
          Dibs.AceGUI.AddLabel(shell, section,
            (strings.WIZARD_NEXT or "Next") .. ": " .. tostring(result.nextAction), true)
        end
        local correction = Dibs.AceGUI.AddButton(shell, section,
          (strings.WIZARD_OPEN or "Open") .. " " .. tostring(correctionTitle), function()
          Dibs.SetupWizardUI.OpenCorrection(frame, { id = result.id, route = correctionRoute })
        end, 200)
        Dibs.AceGUI.AddTooltip(correction, result.title, Dibs.OfficerUI.SetupIssueHelp(result))
      end
    end
    local primary
    for _, result in ipairs(status.verification or {}) do
      if result.id == status.primaryIssueId then primary = result break end
    end
    local actions = Dibs.AceGUI.AddInlineGroup(shell, parent)
    Dibs.AceGUI.AddButton(shell, actions,
      strings.WIZARD_REVIEW_PROFILE or "Review setup profile", function()
      Dibs.Wizard.SetCurrentStage("configure")
      frame:Refresh()
    end, 180)
    if primary and primary.route then
      local primaryRoute = primary.route
      local primaryLabel = primary.severity == "BLOCKING"
        and (strings.WIZARD_FIX_FIRST_BLOCKER or "Fix first blocking issue")
        or (strings.WIZARD_REVIEW_FIRST_WARNING or "Review first warning")
      local correction = Dibs.AceGUI.AddButton(shell, actions, primaryLabel, function()
        Dibs.SetupWizardUI.OpenCorrection(frame, { id = primary.id, route = primaryRoute })
      end, 190)
      Dibs.AceGUI.AddTooltip(correction, primary.title, Dibs.OfficerUI.SetupIssueHelp(primary))
    end
    end
  end
  local feedback = frame.setupFeedback
  if feedback then
    local outcome = Dibs.Midnight.CreatePanel(shell, parent, strings.WIZARD_FEEDBACK_TITLE)
    Dibs.Midnight.AddStatusBadge(shell, outcome, feedback.tone or "warning", feedback.text)
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "wizard-stage-content", stageContentStartedAt)
  end
end

-- ---------------------------------------------------------------------------
-- Standalone window (FR-038/039)
-- ---------------------------------------------------------------------------

local wizardShell, wizardFrame, wizardContentHost, wizardVisible

local function buildWizardWindow()
  local strings = Dibs.L or {}
  local shell = Dibs.AceGUI and Dibs.AceGUI.CreateWindow
    and Dibs.AceGUI.CreateWindow("RCLootCouncil - Dibs | " .. (strings.WIZARD_TITLE or "Guided Setup"), 760, 700,
      { "CENTER", 0, 0 }, "SetupWizardWindowPosition")
  if not shell then return nil end
  local frame = shell.frame
  if frame and frame.SetUserPlaced then frame:SetUserPlaced(true) end
  frame.dibsAceGUIShell = shell
  frame._dibsUiShell = shell
  frame.activeTab = "wizard"

  frame.SetStatus = function(self, message, tone)
    -- Same contract as the embedded surface: setup feedback renders inside the
    -- addon as a colored badge, never as chat spam (FR-035).
    self.statusMessage = tostring(message or "")
    self.setupFeedback = { text = self.statusMessage, tone = tone or "warning" }
  end

  frame.ActivateRoute = function(self, route)
    if route == "wizard" then
      if self.Refresh then self:Refresh() end
      return
    end
    -- FR-040: route navigation leaves the wizard surface. Close it and open the
    -- Officer window on the requested authoritative page.
    Dibs.SetupWizardUI.Close()
    local officer = Dibs.OfficerUI and Dibs.OfficerUI.CreateWindow and Dibs.OfficerUI.CreateWindow(nil, true)
    if officer then officer:ActivateRoute(route) end
  end

  frame.Refresh = function(self)
    if not wizardContentHost then return end
    Dibs.AceGUI.Clear(wizardContentHost)
    local ok, renderError = xpcall(function()
      renderWizardContent(shell, wizardContentHost, self, Dibs.GetDB and Dibs.GetDB() or nil)
    end, function(message) return tostring(message) end)
    if not ok then
      -- A truncated wizard on a fresh install must never fail silently: surface
      -- the error inside the window so it can be reported and fixed.
      Dibs.AceGUI.AddLabel(shell, wizardContentHost,
        "Guided Setup rendering error - please report: " .. tostring(renderError), true)
    end
    if wizardContentHost.DoLayout then wizardContentHost:DoLayout() end
    if shell.window and shell.window.DoLayout then shell.window:DoLayout() end
  end

  shell.onRelease = function()
    if wizardFrame then Dibs.SetupWizardUI.SaveDraft(wizardFrame) end
    -- The window chrome releases the AceGUI widget itself: every reference is
    -- dead afterwards and the next open must rebuild the window from scratch.
    wizardShell, wizardFrame, wizardContentHost = nil, nil, nil
    wizardVisible = false
  end

  wizardContentHost = Dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
  if wizardContentHost then
    wizardContentHost:SetFullWidth(true)
    if wizardContentHost.SetFullHeight then wizardContentHost:SetFullHeight(true) end
    if wizardContentHost.SetLayout then wizardContentHost:SetLayout("List") end
  end
  return shell, frame
end

function Dibs.SetupWizardUI.IsOpen()
  return wizardShell ~= nil and wizardShell.window ~= nil and wizardVisible == true
end

function Dibs.SetupWizardUI.Close()
  if wizardFrame then Dibs.SetupWizardUI.SaveDraft(wizardFrame) end
  wizardVisible = false
  if wizardShell and wizardShell.window and wizardShell.window.Hide then
    wizardShell.window:Hide()
  end
end

function Dibs.SetupWizardUI.CreateWindow()
  if type(InCombatLockdown) == "function" and InCombatLockdown() then
    -- FR-042: same combat restriction as the Officer window had for the embedded
    -- surface. The window opens once combat ends.
    Dibs.SetupWizardUI.pendingShow = true
    Dibs.Message((Dibs.L and Dibs.L.UI_DEFERRED_COMBAT) or "Guided Setup will open after combat.")
    return nil
  end
  Dibs.SetupWizardUI.pendingShow = nil
  if wizardShell and wizardShell.window then
    if wizardShell.window.Show then wizardShell.window:Show() end
    wizardVisible = true
    if wizardFrame and wizardFrame.Refresh then wizardFrame:Refresh() end
    return wizardFrame
  end
  local shell, frame = buildWizardWindow()
  if not shell then return nil end
  wizardShell, wizardFrame = shell, frame
  if shell.window and shell.window.Show then shell.window:Show() end
  wizardVisible = true
  frame:Refresh()
  -- Textures applied while the loading screen finishes can stick translucent;
  -- one deferred re-render after the world UI settles rebuilds them cleanly.
  if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
    C_Timer.After(1, function()
      if wizardVisible and wizardFrame == frame and frame.Refresh then frame:Refresh() end
    end)
  end
  return frame
end

function Dibs.SetupWizardUI.Toggle()
  if Dibs.SetupWizardUI.IsOpen() then
    Dibs.SetupWizardUI.Close()
    return nil
  end
  return Dibs.SetupWizardUI.CreateWindow()
end

-- ---------------------------------------------------------------------------
-- Fresh-install auto-open, once per guild and character (FR-041)
-- ---------------------------------------------------------------------------

function Dibs.SetupWizardUI.MaybeAutoOpen()
  if not wizardCanViewOfficerData() then return false, "NOT_AN_ADMIN" end
  local access = Dibs.Wizard and Dibs.Wizard.GetNavigationAccess and Dibs.Wizard.GetNavigationAccess()
  if type(access) ~= "table" or access.foundationReady then return false, "NOT_A_FRESH_INSTALL" end
  local progress = Dibs.Wizard.GetSetupProgress and Dibs.Wizard.GetSetupProgress() or {}
  if progress.standaloneAutoOpened then return false, "ALREADY_OPENED" end
  if Dibs.Wizard.SaveSetupProgress then
    Dibs.Wizard.SaveSetupProgress({ standaloneAutoOpened = true })
  end
  Dibs.SetupWizardUI.CreateWindow()
  return true
end

do
  local events = CreateFrame and CreateFrame("Frame") or nil
  if events and events.RegisterEvent then
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent", function(_, event)
      if event == "PLAYER_REGEN_ENABLED" then
        if Dibs.SetupWizardUI.pendingShow then
          Dibs.SetupWizardUI.pendingShow = nil
          Dibs.SetupWizardUI.CreateWindow()
        end
        return
      end
      if not (Dibs.SetupWizardUI and Dibs.SetupWizardUI.MaybeAutoOpen) then return end
      -- PLAYER_ENTERING_WORLD fires while the loading screen is still tearing
      -- down. A window built in that window keeps washed-out, half-initialized
      -- textures; defer the auto-open until the world UI is actually up.
      if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(2, function()
          if Dibs.SetupWizardUI and Dibs.SetupWizardUI.MaybeAutoOpen then
            Dibs.SetupWizardUI.MaybeAutoOpen()
          end
        end)
      else
        Dibs.SetupWizardUI.MaybeAutoOpen()
      end
    end)
  end
end
