--[[
Module: Dibs.OfficerUI
Layer: Officer UI controller
Purpose: Provide navigation and actions for seasons, rules, requests, history, and audits.
Responsibilities: Build permission-filtered views and delegate mutations to services.
Non-responsibilities: It does not contain the accounting source of truth.
Dependencies: AceGUI, CoreAPI, all officer-facing domain modules, optional RCOptions.
Blizzard events: PLAYER_REGEN_ENABLED for deferred UI work.
Internal events/messages: UI callbacks and refreshes.
SavedVariables: Through delegated services.
RCLootCouncil: Shows capability/status and reconciliation tools.
Combat safety: ProtectedActions and readiness gate authoritative callbacks.
Invariants: DIBS-RULE-007, DIBS-RULE-008, DIBS-RULE-009.
Related docs: docs/officer/README.md.
]]

local Dibs = _G.Dibs
Dibs.OfficerUI = Dibs.OfficerUI or {}

function Dibs.OfficerUI.DescribeCorrectionOutcome(outcome)
  local key = "DISPUTE_CORRECTION_OUTCOME_" .. tostring(outcome or "UNKNOWN")
  local labels = Dibs.L or {}
  return labels[key] or labels.DISPUTE_OUTCOME_UNKNOWN,
    labels[key .. "_HELP"] or labels.DISPUTE_OUTCOME_UNKNOWN_HELP
end

function Dibs.OfficerUI.DescribeOperationState(state)
  local key = "DISPUTE_OPERATION_STATE_" .. tostring(state or "UNKNOWN")
  local labels = Dibs.L or {}
  return labels[key] or labels.DISPUTE_OUTCOME_UNKNOWN,
    labels[key .. "_HELP"] or labels.DISPUTE_OUTCOME_UNKNOWN_HELP
end

function Dibs.OfficerUI.DescribeHistoricalReport(report)
  local rows, summary = {}, type(report) == "table" and report.summary or {}
  for _, descriptor in ipairs({ { "complete", "COMPLETE" }, { "partial", "PARTIAL" },
    { "ambiguous", "AMBIGUOUS" }, { "localOnly", "LOCAL_ONLY" }, { "unverifiable", "UNVERIFIABLE" } }) do
    local label, explanation = Dibs.OfficerUI.DescribeOperationState("HISTORY_" .. descriptor[2])
    rows[#rows + 1] = { key = descriptor[1], label = label, explanation = explanation,
      count = tonumber(summary and summary[descriptor[1]]) or 0 }
  end
  return rows
end

function Dibs.OfficerUI.GetRequestOperationState(request)
  if type(request) ~= "table" or not request.correctionTransactionId then return nil end
  local db = Dibs.GetDB()
  local found, ledgerId
  for id, ledger in pairs(db.ledgers or {}) do
    local transaction = type(ledger) == "table" and (ledger.transactions or {})[request.correctionTransactionId]
    if transaction then
      if found then return "PROJECTION_INCOMPLETE", "ORIGINAL_TRANSACTION_AMBIGUOUS" end
      found, ledgerId = transaction, id
    end
  end
  if not found then return "PROJECTION_INCOMPLETE", "CORRECTION_TRANSACTION_MISSING" end
  if type(found) ~= "table" then return "PROJECTION_INCOMPLETE", "INVALID_CORRECTION_TRANSACTION" end
  if not found.operationId then return "HISTORY_REPORT", "LEGACY_CORRECTION_IS_NOT_CANONICAL_PROOF" end
  local recovery = Dibs.Ledger.ClassifyCanonicalRecovery(ledgerId)
  if not recovery or recovery.classification ~= "VALID" then
    return "PROJECTION_INCOMPLETE", recovery and recovery.reasonCode or "CANONICAL_RECOVERY_UNAVAILABLE"
  end
  if Dibs.Sync.IsSyncBehind() then
    for _, reason in ipairs(Dibs.Sync.GetSyncBehindReasons() or {}) do
      local code = type(reason) == "table" and reason.code or reason
      if code == "OPERATION_PEER_INCOMPATIBLE" or code == "UNSUPPORTED_OPERATION_COMMIT" then
        return "INCOMPATIBLE", code
      end
    end
    return "BEHIND", "SYNC_BEHIND"
  end
  -- Only startup evidence for this exact operation and dossier revision can
  -- justify an observed-after-reload label. A live acceptance cannot do so.
  local observed = (Dibs.canonicalOperationRecoveryStatuses or {})[ledgerId]
  local state = observed and observed.rebuilt == true and (observed.states or {})[found.operationId]
  if observed and observed.guildKey == Dibs.GetGuildKey() and state and state.linked == true
    and state.requestId == request.requestId and tonumber(state.requestRevision) == tonumber(request.correctionRevision) then
    return "RECOVERED_AFTER_RELOAD"
  end
  return "PERSISTENCE_UNCONFIRMED"
end

function Dibs.OfficerUI.OpenHistoricalCorrectionReport(ledgerId)
  local report, reason = Dibs.Disputes.BuildLegacyCorrectionReport(ledgerId)
  if not report then return nil, reason end
  local title, help = Dibs.OfficerUI.DescribeOperationState("HISTORY_REPORT")
  local shell = Dibs.AceGUI.CreateWindow(title, 900, 650)
  if not shell then return nil, "UI_UNAVAILABLE" end
  local entries, page = {}, 1
  for _, entry in pairs(report.entries) do entries[#entries + 1] = entry end
  table.sort(entries, function(a, b) return tostring(a.transactionId) < tostring(b.transactionId) end)
  local function render()
    Dibs.AceGUI.Clear(shell.window)
    Dibs.AceGUI.AddHeader(shell, shell.window, title)
    Dibs.AceGUI.AddLabel(shell, shell.window, help, true)
    for _, row in ipairs(Dibs.OfficerUI.DescribeHistoricalReport(report)) do
      Dibs.AceGUI.AddLabel(shell, shell.window, row.label .. ": " .. tostring(row.count), true)
    end
    local rows = {}
    for index = (page - 1) * 20 + 1, math.min(page * 20, #entries) do
      local entry = entries[index]
      local label = Dibs.OfficerUI.DescribeOperationState("HISTORY_" .. entry.classification)
      rows[#rows + 1] = { entry.transactionId, label, entry.originalTransactionId or "—",
        entry.requestId or "—", entry.reasonCode }
    end
    local labels = Dibs.L or {}
    Dibs.AceGUI.AddTable(shell, shell.window, {
      { title = labels.DISPUTE_REPORT_TRANSACTION, width = 190 },
      { title = labels.DISPUTE_REPORT_CLASSIFICATION, width = 140 },
      { title = labels.DISPUTE_REPORT_ORIGINAL, width = 160 },
      { title = labels.DISPUTE_REPORT_REQUEST, width = 130 },
      { title = labels.DISPUTE_REPORT_DIAGNOSTIC, width = 180 },
    }, rows, 240, nil, { emptyText = labels.DISPUTE_REPORT_EMPTY, fluidColumns = true })
    Dibs.AceGUI.AddLabel(shell, shell.window, tostring(page) .. " / " .. tostring(math.max(1, math.ceil(#entries / 20))), true)
    if page > 1 then Dibs.AceGUI.AddButton(shell, shell.window, labels.DISPUTE_REPORT_PREVIOUS,
      function() page = page - 1; render() end, 120) end
    if page * 20 < #entries then Dibs.AceGUI.AddButton(shell, shell.window, labels.DISPUTE_REPORT_NEXT,
      function() page = page + 1; render() end, 120) end
  end
  render()
  return shell
end

function Dibs.OfficerUI.SeasonalText(code)
  return (Dibs.L or {})["SEASONAL_ROSTER_CODE_" .. tostring(code)] or tostring(code or "")
end

function Dibs.OfficerUI.RenderPreservedSeasonHistory(shell, parent, frame)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_PRESERVED_HISTORY)
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_PRESERVED_HELP, true)
  local seasons, failure
  if Dibs.SeasonalRoster and Dibs.SeasonalRoster.GetPreservedHistory then
    seasons, failure = Dibs.SeasonalRoster.GetPreservedHistory()
  end
  if not seasons then ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText(failure or "SERVICE_UNAVAILABLE"), true); return end
  local rows, choices, selected = {}, {}, nil
  for _, season in ipairs(seasons.seasons or seasons) do
    choices[season.seasonId] = season.name
    if not selected or season.seasonId == frame.seasonHistorySelected then selected = season end
  end
  if not selected then ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_NO_SEASONS, true); return end
  local selector = ui.AddDropdown(shell, parent, labels.SEASONAL_ROSTER_SEASON, choices, function(value)
    frame.seasonHistorySelected, frame.seasonHistoryPage = value, 1; frame:Refresh()
  end, 320)
  ui.SetValue(selector, selected.seasonId)
  if selected.description and selected.description ~= "" then
    ui.AddRichTextViewer(shell, parent, labels.SEASONAL_ROSTER_DESCRIPTION or "Season description",
      selected.description, 680, 100, 500)
  end
  ui.AddRichTextViewer(shell, parent, labels.SEASONAL_ROSTER_RULES or "Season raid rules",
    selected.raidRules or "", 680, 160, 8000)
  ui.AddRichTextViewer(shell, parent, labels.SEASONAL_ROSTER_CORE_POLICY or "Guild promotion criteria",
    selected.promotionPolicy or "", 680, 100, 4000)
  local history = selected.revisionHistory or {}
  local page = math.max(1, math.min(frame.seasonHistoryPage or 1, math.max(1, math.ceil(#history / 20))))
  for index = #history - (page - 1) * 20, math.max(1, #history - page * 20 + 1), -1 do
    local record = history[index]
    if record then rows[#rows + 1] = { tostring(record.revision), tostring(record.action or ""),
      tostring(record.updatedBy or "—"), tostring(record.reason or ""),
      record.updatedAt and date("%Y-%m-%d %H:%M", record.updatedAt) or "—" } end
  end
  if #history == 0 then rows[1] = { tostring(selected.revision), selected.name,
    Dibs.OfficerUI.SeasonalText(selected.lifecycleState or (selected.lifecycle or {}).seasonStatus), "", "" } end
  ui.AddTable(shell, parent, { { title = labels.SEASONAL_ROSTER_REVISION_HISTORY, width = 90 },
    { title = labels.SEASONAL_ROSTER_HISTORY_ACTION, width = 140 },
    { title = labels.SEASONAL_ROSTER_HISTORY_ACTOR, width = 130 },
    { title = labels.SEASONAL_ROSTER_REVIEW_REASON, width = 200 },
    { title = labels.SEASONAL_ROSTER_HISTORY_DATE, width = 120 } }, rows, 250, nil,
    { fluidColumns = true, widthHint = 680, shrinkToFit = true, emptyText = labels.SEASONAL_ROSTER_NO_SEASONS })
  local pager = ui.AddPaginationFooter(shell, { footer = ui.AddInlineGroup(shell, parent) }, { showPageSize = false,
    onPrevious = function() frame.seasonHistoryPage = page - 1; frame:Refresh() end,
    onNext = function() frame.seasonHistoryPage = page + 1; frame:Refresh() end })
  if pager then pager.UpdateState(page, #history, 20) end
end

function Dibs.OfficerUI.RenderSeasonIdentity(shell, parent, frame, season)
  local ui, labels, service = Dibs.AceGUI, Dibs.L or {}, Dibs.SeasonalRoster
  ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_IDENTITY)
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_IDENTITY_HELP, true)
  if not service.GetSeasonIdentityReview then ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText("SERVICE_UNAVAILABLE"), true); return end
  local review, failure = service.GetSeasonIdentityReview(season.seasonId)
  if not review then ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText(failure), true); return end
  local reason = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_REVIEW_REASON,
    function(value) frame.seasonIdentityReason = value or "" end, 360)
  if reason and reason.SetText then reason:SetText(frame.seasonIdentityReason or "") end
  local rows = {}
  for _, relationship in ipairs(review.relationships or {}) do
    rows[#rows + 1] = { relationship.mainCharacterName or relationship.mainCharacterId,
      relationship.altCharacterName or relationship.altCharacterId, Dibs.OfficerUI.SeasonalText(relationship.status), object = relationship, kind = "relationship" }
  end
  for _, change in ipairs(review.mainChanges or {}) do
    rows[#rows + 1] = { change.oldMainName or change.oldMainId, change.newMainName or change.newMainId,
      Dibs.OfficerUI.SeasonalText(change.status), object = change, kind = "main" }
    if change.probationEndsAt then ui.AddLabel(shell, parent, string.format(labels.SEASONAL_ROSTER_PROBATION,
      date("%Y-%m-%d %H:%M", change.probationEndsAt), change.approverName or change.approverId or "—"), true) end
  end
  local page = math.max(1, math.min(frame.seasonIdentityPage or 1, math.max(1, math.ceil(#rows / 20))))
  local visible = {}
  for index = (page - 1) * 20 + 1, math.min(page * 20, #rows) do visible[#visible + 1] = rows[index] end
  ui.AddTable(shell, parent, { { title = labels.SEASONAL_ROSTER_MAIN, width = 180 },
    { title = labels.SEASONAL_ROSTER_ALT_CHARACTER, width = 210 },
    { title = labels.SEASONAL_ROSTER_ENROLLMENT_STATUS, width = 120 } }, visible, 180, nil, {
    fluidColumns = true, widthHint = 680, shrinkToFit = true, emptyText = labels.SEASONAL_ROSTER_EMPTY,
    onRowClick = function(row) frame.seasonIdentitySelected = row; frame:Refresh() end,
  })
  local pager = ui.AddPaginationFooter(shell, { footer = ui.AddInlineGroup(shell, parent) }, {
    showPageSize = false, onPrevious = function() frame.seasonIdentityPage = page - 1; frame:Refresh() end,
    onNext = function() frame.seasonIdentityPage = page + 1; frame:Refresh() end })
  if pager then pager.UpdateState(page, #rows, 20) end
  local selected
  for _, row in ipairs(rows) do
    local previous = frame.seasonIdentitySelected
    if previous and row.kind == previous.kind
      and (row.object.relationshipId or row.object.changeId) == (previous.object.relationshipId or previous.object.changeId) then selected = row end
  end
  if not selected then selected = rows[1] end
  if selected and selected.object.status == "pending" and not (season.lifecycle or {}).readOnly then
    local decisions = selected.kind == "relationship" and { "approved", "rejected", "suspended" } or { "approved", "rejected" }
    for _, status in ipairs(decisions) do
      ui.AddButton(shell, parent, (status == "approved" and labels.SEASONAL_ROSTER_APPROVE
        or status == "suspended" and labels.UI_IDENTITY_SUSPEND or labels.SEASONAL_ROSTER_REJECT)
        .. " — " .. tostring(selected[2]), function()
        local result
        if not tostring(frame.seasonIdentityReason or ""):find("%S") then result = { ok = false, code = "REASON_REQUIRED" }
        elseif selected.kind == "relationship" then
          result = service.ReviewRelationship(season.seasonId, selected.object.relationshipId, status, review.revision,
            Dibs.NewId("season-link-review"), frame.seasonIdentityReason)
        else
          result = service.ReviewMainChange(season.seasonId, selected.object.changeId, status, review.revision,
            Dibs.NewId("season-main-review"), frame.seasonIdentityReason)
        end
        frame.seasonalRosterMessage = result and result.ok and labels.SEASONAL_ROSTER_IDENTITY_REVIEWED
          or Dibs.OfficerUI.SeasonalText(result and result.code or "SERVICE_UNAVAILABLE")
        frame:Refresh()
      end, 280)
    end
  end
  ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_LEGACY_REVIEW, function()
    frame.seasonLegacyCharacter = selected and selected[1] or ""
    frame.seasonLegacyReview, frame.seasonLegacyPreview = true, nil
    frame:Refresh()
  end, 300)
  if frame.seasonLegacyReview then Dibs.OfficerUI.RenderSeasonLegacyBalance(shell, parent, frame, season) end
end

function Dibs.OfficerUI.RenderSeasonLegacyBalance(shell, parent, frame, season)
  local ui, labels, service = Dibs.AceGUI, Dibs.L or {}, Dibs.SeasonalRoster
  ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_LEGACY_REVIEW)
  local character = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_CHARACTER, function(value)
    frame.seasonLegacyCharacter, frame.seasonLegacyPreview, frame.seasonLegacyConfirmed = value or "", nil, false
  end, 300)
  if character and character.SetText then character:SetText(frame.seasonLegacyCharacter or "") end
  ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_BALANCE_PREVIEW, function()
    frame.seasonLegacyPreview, frame.seasonLegacyFailure = service.GetBalanceReconciliationPreview(season.seasonId,
      frame.seasonLegacyCharacter)
    frame.seasonLegacyConfirmed = false; frame:Refresh()
  end, 260)
  local preview = frame.seasonLegacyPreview
  if not preview or preview.seasonId ~= season.seasonId then
    if frame.seasonLegacyFailure then ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText(frame.seasonLegacyFailure), true) end
    return
  end
  local rows, choices = {}, {}
  for _, source in ipairs(preview.sourceBalances or {}) do rows[#rows + 1] = { source.character,
    tostring(source.balance), tostring(source.pendingReservations), source.characterKey == preview.mainCharacterKey
      and labels.SEASONAL_ROSTER_BALANCE_RETAIN_MAIN or labels.SEASONAL_ROSTER_BALANCE_REVIEW_ALT } end
  for _, adjustment in ipairs(preview.adjustments or {}) do choices[adjustment.character] = adjustment.character end
  local page = math.max(1, math.min(frame.seasonLegacyPage or 1, math.max(1, math.ceil(#rows / 20))))
  local visible = {}
  for index = (page - 1) * 20 + 1, math.min(page * 20, #rows) do visible[#visible + 1] = rows[index] end
  ui.AddTable(shell, parent, { { title = labels.SEASONAL_ROSTER_CHARACTER, width = 200 },
    { title = labels.SEASONAL_ROSTER_BALANCE_CURRENT, width = 100 },
    { title = labels.SEASONAL_ROSTER_BALANCE_PENDING, width = 100 },
    { title = labels.SEASONAL_ROSTER_ENROLLMENT_STATUS, width = 200 } }, visible, 170, nil,
    { fluidColumns = true, widthHint = 680, shrinkToFit = true })
  local pager = ui.AddPaginationFooter(shell, { footer = ui.AddInlineGroup(shell, parent) }, { showPageSize = false,
    onPrevious = function() frame.seasonLegacyPage = page - 1; frame:Refresh() end,
    onNext = function() frame.seasonLegacyPage = page + 1; frame:Refresh() end })
  if pager then pager.UpdateState(page, #rows, 20) end
  ui.AddLabel(shell, parent, string.format(labels.SEASONAL_ROSTER_BALANCE_PERSON, preview.resultingPersonBalance), true)
  if preview.pendingReservations or (season.lifecycle or {}).readOnly then return end
  local selected = choices[frame.seasonLegacyAlt] and frame.seasonLegacyAlt or next(choices)
  if not selected then return end
  local target = ui.AddDropdown(shell, parent, labels.SEASONAL_ROSTER_BALANCE_REVIEW_ALT, choices,
    function(value) frame.seasonLegacyAlt, frame.seasonLegacyConfirmed = value, false; frame:Refresh() end, 300)
  ui.SetValue(target, selected)
  local reason = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_BALANCE_CORRECTION_REASON, function(value)
    frame.seasonLegacyReason, frame.seasonLegacyConfirmed = value or "", false
    if frame.seasonLegacyConfirmControl then ui.SetValue(frame.seasonLegacyConfirmControl, false) end
  end, 360)
  if reason and reason.SetText then reason:SetText(frame.seasonLegacyReason or "") end
  frame.seasonLegacyConfirmControl = ui.AddCheckBox(shell, parent, labels.SEASONAL_ROSTER_BALANCE_CONFIRM,
    frame.seasonLegacyConfirmed == true, function(value) frame.seasonLegacyConfirmed = value == true end)
  ui.AddButton(shell, parent, string.format(labels.SEASONAL_ROSTER_BALANCE_CORRECT_ALT, selected), function()
    local result
    if not frame.seasonLegacyConfirmed then result = { ok = false, code = "CONFIRMATION_REQUIRED" }
    elseif not tostring(frame.seasonLegacyReason or ""):find("%S") then result = { ok = false, code = "REASON_REQUIRED" }
    else result = service.ApplyLegacyBalanceCorrection(season.seasonId, selected, preview, frame.seasonLegacyReason,
      Dibs.NewId("season-legacy-correction"), true) end
    frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_BALANCE_CORRECTED
      or Dibs.OfficerUI.SeasonalText(result.code)
    frame.seasonLegacyConfirmed, frame.seasonLegacyPreview = false, nil
    frame:Refresh()
  end, 300)
end

-- Confirmation is tied to the displayed preview and reason, never to a row click.
function Dibs.OfficerUI.RenderSeasonCommit(shell, parent, frame, season, preview, reconciliation)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  local prefix = reconciliation and "seasonReconcile" or "seasonActivate"
  local permission = reconciliation and "season.reconcile" or "season.activate"
  local decision = Dibs.Permissions and Dibs.Permissions.Evaluate(permission)
  if not preview or not preview.ready or not decision or not decision.allowed then return end
  local token = tostring(season.seasonId) .. ":" .. tostring(preview.previewId)
  if frame[prefix .. "Token"] ~= token then
    frame[prefix .. "Token"], frame[prefix .. "Confirmed"] = token, false
  end
  ui.AddLabel(shell, parent, reconciliation and labels.SEASONAL_ROSTER_RECONCILE_HELP
    or labels.SEASONAL_ROSTER_ACTIVATE_HELP, true)
  local reason = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_ADMIN_REASON, function(value)
    frame[prefix .. "Reason"], frame[prefix .. "Confirmed"] = value or "", false
    if frame[prefix .. "Check"] then ui.SetValue(frame[prefix .. "Check"], false) end
  end, 360)
  if reason and reason.SetText then reason:SetText(frame[prefix .. "Reason"] or "") end
  frame[prefix .. "Check"] = ui.AddCheckBox(shell, parent, reconciliation
    and labels.SEASONAL_ROSTER_CONFIRM_RECONCILE or labels.SEASONAL_ROSTER_CONFIRM_ACTIVATE,
    frame[prefix .. "Confirmed"] == true, function(value) frame[prefix .. "Confirmed"] = value == true end)
  frame[prefix .. "Button"] = ui.AddButton(shell, parent, reconciliation
    and labels.SEASONAL_ROSTER_APPLY_RECONCILE or labels.SEASONAL_ROSTER_ACTIVATE, function()
    local result
    if frame[prefix .. "Token"] ~= token or frame[prefix .. "Confirmed"] ~= true then
      result = { ok = false, code = "CONFIRMATION_REQUIRED" }
    elseif not tostring(frame[prefix .. "Reason"] or ""):find("%S") then
      result = { ok = false, code = "REASON_REQUIRED" }
    elseif reconciliation then
      result = Dibs.SeasonalRoster.ApplySeasonReconciliation(nil, preview.previewId, {
        seasonId = season.seasonId, seasonRevision = preview.seasonRevision or season.revision,
        rosterRevision = preview.rosterRevision, sourceLedgerRevision = preview.sourceLedgerRevision or preview.ledgerRevision,
      }, Dibs.NewId("season-reconcile"), frame[prefix .. "Reason"], true)
    else
      result = Dibs.SeasonalRoster.ActivateSeason(season.seasonId, preview.previewId,
        season.revision, Dibs.NewId("season-activate"), frame[prefix .. "Reason"], nil, true)
    end
    frame.seasonalRosterMessage = result and result.ok and (reconciliation
      and labels.SEASONAL_ROSTER_RECONCILED or labels.SEASONAL_ROSTER_ACTIVATED)
      or Dibs.OfficerUI.SeasonalText(result and (result.code or result.reasonCode) or "SERVICE_UNAVAILABLE")
    frame[prefix .. "Confirmed"], frame[prefix .. "Token"] = false, nil
    frame.seasonalRosterActivationPreview, frame.seasonalRosterReconciliationPreview = nil, nil
    frame:Refresh()
  end, 260)
end

function Dibs.OfficerUI.RenderSeasonReconciliation(shell, parent, frame, season)
  local ui, labels, service = Dibs.AceGUI, Dibs.L or {}, Dibs.SeasonalRoster
  if not service.PreviewSeasonReconciliation then return end
  ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_RECONCILIATION)
  local reason = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_ALLOCATION_PUBLISH_REASON,
    function(value) frame.seasonalRosterAllocationPublishReason = value or "" end, 360)
  if reason and reason.SetText then reason:SetText(frame.seasonalRosterAllocationPublishReason or "") end
  ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_ALLOCATION_PUBLISH, function()
    local result = service.PublishRankAllocations(season.seasonId, season.revision,
      Dibs.NewId("season-allocations"), frame.seasonalRosterAllocationPublishReason or "")
    frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_ALLOCATION_PUBLISHED
      or Dibs.OfficerUI.SeasonalText(result.code)
    frame.seasonalRosterReconciliationPreview, frame.seasonReconcileConfirmed = nil, false
    frame:Refresh()
  end, 320)
  ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_PREVIEW_RECONCILE, function()
    frame.seasonalRosterReconciliationPreview, frame.seasonalRosterReconciliationReason =
      service.PreviewSeasonReconciliation(season.seasonId)
    frame.seasonReconcileConfirmed = false
    frame:Refresh()
  end, 260)
  local preview = frame.seasonalRosterReconciliationPreview
  if not preview or preview.seasonId ~= season.seasonId then
    if frame.seasonalRosterReconciliationReason then
      ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText(frame.seasonalRosterReconciliationReason), true)
    end
    return
  end
  local rows, affected = {}, 0
  for _, row in ipairs(preview.rows or {}) do if (tonumber(row.delta) or 0) ~= 0 then affected = affected + 1 end end
  ui.AddLabel(shell, parent, string.format(labels.SEASONAL_ROSTER_RECONCILE_COUNTS, #(preview.rows or {}), affected), true)
  local page = math.max(1, math.min(frame.seasonalRosterReconciliationPage or 1, math.max(1, math.ceil(#(preview.rows or {}) / 20))))
  for index = (page - 1) * 20 + 1, math.min(page * 20, #(preview.rows or {})) do
    local row = preview.rows[index]
    rows[#rows + 1] = { row.character, tostring(row.assignedAllocation), tostring(row.allocation), tostring(row.delta) }
  end
  ui.AddTable(shell, parent, {
    { title = labels.SEASONAL_ROSTER_MAIN, width = 180 },
    { title = labels.SEASONAL_ROSTER_ASSIGNED, width = 110 },
    { title = labels.SEASONAL_ROSTER_EXPECTED, width = 110 },
    { title = labels.SEASONAL_ROSTER_DELTA, width = 90 },
  }, rows, 230, nil, { fluidColumns = true, widthHint = 680, shrinkToFit = true,
    emptyText = labels.SEASONAL_ROSTER_EMPTY })
  local pager = ui.AddPaginationFooter(shell, { footer = ui.AddInlineGroup(shell, parent) }, { page = page, pageSize = 20, showPageSize = false,
    totalCount = #(preview.rows or {}), onPrevious = function()
      frame.seasonalRosterReconciliationPage = page - 1; frame:Refresh()
    end, onNext = function() frame.seasonalRosterReconciliationPage = page + 1; frame:Refresh() end })
  if pager and pager.UpdateState then pager.UpdateState(page, #(preview.rows or {}), 20) end
  for index = 1, math.min(30, #(preview.blockers or {})) do
    local blocker = preview.blockers[index]
    ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText(blocker.code)
      .. (blocker.character and (" — " .. blocker.character) or ""), true)
  end
  Dibs.OfficerUI.RenderSeasonCommit(shell, parent, frame, season, preview, true)
end

local RANK_LABELS = {
  [0] = "Guild Master",
  [1] = "Officer",
  [2] = "Veteran",
  [3] = "Member",
  [4] = "Initiate",
  [5] = "Alt",
}

local ANNOUNCEMENT_CHANNEL_VALUES = {
  NONE = "None",
  RAID = "Raid",
  RAID_WARNING = "Raid Warning",
  RAID_DIBS = "Raid Dibs",
  SAY = "Say",
  YELL = "Yell",
  GUILD = "Guild",
  OFFICER = "Officer",
  PARTY = "Party",
  INSTANCE_CHAT = "Instance Chat",
}
local DEFAULT_PREDIB_TEMPLATE = "[Dibs] %player requested %item (%difficulty) - %date %time"
local DEFAULT_REMINDER_TEMPLATE = "[Dibs] Review your eligible Pre-Dibs before the encounter. [%date %time]"
local cachedSeasonStatistics
local cachedDashboardActivePreDibs
local cachedDashboardRecentActivity
local cachedDashboardPreDibsRequests

local function uiDebug(message)
  if Dibs.DebugLogs and type(Dibs.DebugLogs.Add) == "function" then
    Dibs.DebugLogs.Add("ui", 4, tostring(message))
  elseif type(Dibs.Message) == "function" then
    Dibs.Message("[ui debug] " .. tostring(message), { chat = false })
  end
end

local function moduleUiDebug(message)
  if Dibs.DebugEnabled and Dibs.DebugEnabled("ui", 4) then uiDebug(message) end
end

local function widgetIdentity(widget)
  return widget and tostring(widget) or "nil"
end

  local function parseHistoryDate(value)
    local year, month, day = tostring(value or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    year, month, day = tonumber(year), tonumber(month), tonumber(day)
    if not year or month < 1 or month > 12 then return nil end
    local daysInMonth = { 31, (year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)) and 29 or 28,
      31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
    if not day or day < 1 or day > daysInMonth[month] then return nil end
    return year, month, day
  end

local SEASON_HOUR_CHOICES, SEASON_MINUTE_CHOICES = {}, {}
for hour = 0, 23 do
  local value = string.format("%02d", hour)
  SEASON_HOUR_CHOICES[value] = value
end
for minute = 0, 59 do
  local value = string.format("%02d", minute)
  SEASON_MINUTE_CHOICES[value] = value
end

local function seasonDateToTimestamp(value)
  local year, month, day = parseHistoryDate(value)
  if not year then return nil end
  local timestamp = time({ year = year, month = month, day = day, hour = 0, min = 0, sec = 0 })
  local parsed = date("*t", timestamp)
  if parsed.year ~= year or parsed.month ~= month or parsed.day ~= day then return nil end
  return timestamp
end

local function seasonDateFromTimestamp(timestamp)
  if type(timestamp) ~= "number" then return "" end
  local parsed = date("*t", timestamp)
  return string.format("%04d-%02d-%02d", parsed.year, parsed.month, parsed.day)
end

local function renderSeasonDateTimePicker(shell, parent, frame, field, label, defaultHour, defaultMinute)
  local labels = Dibs.L or {}
  parent = Dibs.AceGUI.AddInlineGroup(shell, parent) or parent
  if field == "Start" or field == "RegistrationStart" then label = label .. " *" end
  local prefix = "seasonalRosterNew" .. field
  local dateKey, hourKey, minuteKey = prefix .. "Date", prefix .. "Hour", prefix .. "Minute"
  frame[hourKey] = frame[hourKey] or defaultHour or "00"
  frame[minuteKey] = frame[minuteKey] or defaultMinute or "00"

  local datePicker = Dibs.AceGUI.Create(shell, "LAGW-DatePicker", parent)
  if datePicker then
    if datePicker.SetLabel then pcall(datePicker.SetLabel, datePicker, label) end
    if datePicker.SetRelativeWidth then datePicker:SetRelativeWidth(0.55)
    elseif datePicker.SetWidth then pcall(datePicker.SetWidth, datePicker, 240) end
    if datePicker.SetRequired then pcall(datePicker.SetRequired, datePicker, field == "Start" or field == "RegistrationStart") end
    if datePicker.SetValue then pcall(datePicker.SetValue, datePicker, seasonDateToTimestamp(frame[dateKey])) end
    if datePicker.SetCallback then
      datePicker:SetCallback("OnValueChanged", function(_, _, timestamp)
        frame[dateKey] = seasonDateFromTimestamp(timestamp)
        if frame.onDraftChanged then frame.onDraftChanged() end
      end)
    end
  else
    local dateInput = Dibs.AceGUI.AddEditBox(shell, parent,
      label .. " (YYYY-MM-DD)", function(value)
        frame[dateKey] = value or ""
        if frame.onDraftChanged then frame.onDraftChanged() end
      end, 240)
    if dateInput then
      if dateInput.SetRelativeWidth then dateInput:SetRelativeWidth(0.55) end
      dateInput._dibsText = tostring(frame[dateKey] or "")
      if dateInput.SetText then dateInput:SetText(dateInput._dibsText) end
    end
  end

  local timeRow = Dibs.AceGUI.AddInlineGroup(shell, parent)
  if timeRow and timeRow.SetRelativeWidth then timeRow:SetRelativeWidth(0.44) end
  local hour = Dibs.AceGUI.AddDropdown(shell, timeRow, labels.SEASONAL_ROSTER_HOUR or "Hour",
    SEASON_HOUR_CHOICES, function(value)
      frame[hourKey] = value
      if frame.onDraftChanged then frame.onDraftChanged() end
    end, 90)
  Dibs.AceGUI.SetValue(hour, frame[hourKey])
  local minute = Dibs.AceGUI.AddDropdown(shell, timeRow, labels.SEASONAL_ROSTER_MINUTE or "Minute",
    SEASON_MINUTE_CHOICES, function(value)
      frame[minuteKey] = value
      if frame.onDraftChanged then frame.onDraftChanged() end
    end, 90)
  Dibs.AceGUI.SetValue(minute, frame[minuteKey])
  if hour and hour.SetRelativeWidth then hour:SetRelativeWidth(0.49) end
  if minute and minute.SetRelativeWidth then minute:SetRelativeWidth(0.49) end
end

function Dibs.OfficerUI.ParseSeasonDateTime(text, hour, minute, required)
  text = tostring(text or ""):match("^%s*(.-)%s*$")
  if text == "" then return nil, required and "REQUIRED_DATES" or nil end
  local year, month, day = parseHistoryDate(text)
  hour, minute = tonumber(hour), tonumber(minute)
  if not year then return nil, "INVALID_DATE" end
  if not hour or hour % 1 ~= 0 or hour < 0 or hour > 23
    or not minute or minute % 1 ~= 0 or minute < 0 or minute > 59 then return nil, "INVALID_TIME" end
  local timestamp = time({ year = year, month = month, day = day, hour = hour, min = minute, sec = 0 })
  local parsed = date("*t", timestamp)
  if parsed.year ~= year or parsed.month ~= month or parsed.day ~= day or parsed.hour ~= hour or parsed.min ~= minute then
    return nil, "INVALID_DATE_TIME"
  end
  return timestamp
end

function Dibs.OfficerUI.ReadRaidScheduleRows(rows, timeZone, replaceZones)
  local result, seen = {}, {}
  if type(rows) ~= "table" or #rows > 7 then return nil, "INVALID_SCHEDULE" end
  for _, row in ipairs(rows) do
    local day = tonumber(row.weekday)
    local hour, minute = tostring(row.startTime or ""):match("^(%d%d):(%d%d)$")
    hour, minute = tonumber(hour), tonumber(minute)
    if not day or day % 1 ~= 0 or day < 1 or day > 7 or not hour or hour > 23 or not minute or minute > 59 then
      return nil, "INVALID_SCHEDULE"
    end
    local key = tostring(day) .. "@" .. row.startTime
    if seen[key] then return nil, "INVALID_SCHEDULE" end
    seen[key] = true
    local difficulty = row.difficulty
    if difficulty == "NONE" or difficulty == "" then difficulty = nil end
    if difficulty ~= nil and difficulty ~= "NORMAL" and difficulty ~= "HEROIC" and difficulty ~= "MYTHIC" then
      return nil, "INVALID_SCHEDULE"
    end
    result[#result + 1] = { weekday = day, startTime = row.startTime,
      durationMinutes = row.durationMinutes,
      timeZone = replaceZones and (timeZone or "") or row.timeZone or timeZone or "",
      difficulty = difficulty }
  end
  return result
end

local function seasonRegistrationSelection(state)
  local selected, ordered = {}, {}
  for category in tostring(state.categories or ""):gmatch("[^,]+") do
    selected[category:match("^%s*(.-)%s*$")] = true
  end
  for _, difficulty in ipairs(state.raidDifficulties or {}) do selected[difficulty] = true end
  for _, difficulty in ipairs({ "NORMAL", "HEROIC", "MYTHIC" }) do
    if selected[difficulty] then ordered[#ordered + 1] = difficulty end
  end
  return ordered
end

function Dibs.OfficerUI.RenderRaidDifficultySelector(shell, parent, frame, state, registrationCategories)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  local available = { "NORMAL", "HEROIC", "MYTHIC" }
  if registrationCategories then
    state.raidDifficulties = seasonRegistrationSelection(state)
    state.categories = table.concat(state.raidDifficulties, ", ")
  end
  local selected = {}
  for _, difficulty in ipairs(state.raidDifficulties or {}) do selected[difficulty] = true end
  state.difficultyControls = {}
  ui.AddLabel(shell, parent, registrationCategories and labels.SEASONAL_ROSTER_CATEGORIES
    or labels.SEASONAL_ROSTER_DIFFICULTIES or "Available raid difficulties", true)
  for _, difficulty in ipairs(available) do
    local key = difficulty
    local control = ui.AddCheckBox(shell, parent,
      labels["SEASONAL_ROSTER_DIFFICULTY_" .. key] or key, selected[key] == true,
      function(checked)
        local current, found = {}, false
        for _, value in ipairs(state.raidDifficulties or {}) do
          if value == key then found = true elseif value ~= nil then current[#current + 1] = value end
        end
        if checked and not found then current[#current + 1] = key end
        local ordered = {}
        for _, value in ipairs(available) do
          for _, chosen in ipairs(current) do
            if chosen == value then ordered[#ordered + 1] = value; break end
          end
        end
        state.raidDifficulties = ordered
        if registrationCategories then state.categories = table.concat(ordered, ", ") end
        if state.onDraftChanged then state.onDraftChanged() end
      end, 180)
    state.difficultyControls[#state.difficultyControls + 1] = { difficulty = key, checkbox = control }
  end
end

function Dibs.OfficerUI.RenderRaidScheduleEditor(shell, parent, frame, state, nightsOnly)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  state.scheduleRows = state.scheduleRows or {}
  state.scheduleControls = {}
  if not nightsOnly then Dibs.OfficerUI.RenderRaidDifficultySelector(shell, parent, frame, state) end
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_SCHEDULE or "Raid nights", true)
  local difficulties = { NONE = labels.SEASONAL_ROSTER_DIFFICULTY_UNSPECIFIED or "Not specified" }
  for _, key in ipairs({ "NORMAL", "HEROIC", "MYTHIC" }) do
    difficulties[key] = labels["SEASONAL_ROSTER_DIFFICULTY_" .. key] or key
  end
  local weekdays = {}
  for index, day in ipairs({ "SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY" }) do
    weekdays[index] = labels["SEASONAL_ROSTER_DAY_" .. day] or day
  end
  for index, row in ipairs(state.scheduleRows) do
    local rowIndex, entry = index, row
    local group = ui.AddInlineGroup(shell, parent)
    local day = ui.AddDropdown(shell, group, labels.SEASONAL_ROSTER_SCHEDULE_DAY or "Day", weekdays,
      function(value)
        entry.weekday = tonumber(value)
        if state.onDraftChanged then state.onDraftChanged() end
      end, 150)
    ui.SetValue(day, entry.weekday)
    local clock = ui.AddEditBox(shell, group, labels.SEASONAL_ROSTER_SCHEDULE_TIME or "Start (HH:MM)",
      function(value)
        entry.startTime = tostring(value or ""):match("^%s*(.-)%s*$")
        if state.onDraftChanged then state.onDraftChanged() end
      end, 110)
    if clock and clock.SetText then clock:SetText(entry.startTime or "") end
    local difficulty = ui.AddDropdown(shell, group,
      labels.SEASONAL_ROSTER_SCHEDULE_DIFFICULTY or "Expected difficulty", difficulties,
      function(value)
        if value == "NONE" then entry.difficulty = nil else entry.difficulty = value end
        if state.onDraftChanged then state.onDraftChanged() end
      end, 170)
    ui.SetValue(difficulty, entry.difficulty or "NONE")
    local remove = ui.AddButton(shell, group, labels.SEASONAL_ROSTER_REMOVE_NIGHT or "Remove", function()
      table.remove(state.scheduleRows, rowIndex)
      if state.onDraftChanged then state.onDraftChanged() end
      frame:Refresh()
    end, 100)
    for _, control in ipairs({ day, clock, difficulty, remove }) do
      if control and control.SetRelativeWidth then
        control:SetRelativeWidth(control == day and 0.27 or control == clock and 0.20
          or control == difficulty and 0.33 or 0.19)
      end
    end
    state.scheduleControls[#state.scheduleControls + 1] = { day = day, time = clock,
      difficulty = difficulty, remove = remove }
    if entry.durationMinutes or (entry.timeZone or "") ~= "" then
      ui.AddLabel(shell, parent, (labels.SEASONAL_ROSTER_DURATION or "Duration (minutes)") .. ": "
        .. tostring(entry.durationMinutes or "") .. " — " .. labels.SEASONAL_ROSTER_TIME_ZONE .. ": "
        .. tostring(entry.timeZone or ""), true)
    end
  end
  state.addScheduleNight = ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_ADD_NIGHT or "Add raid night", function()
    if #state.scheduleRows >= 7 then return end
    state.scheduleRows[#state.scheduleRows + 1] = { startTime = "" }
    if state.onDraftChanged then state.onDraftChanged() end
    frame:Refresh()
  end, 170)
  if state.addScheduleNight and state.addScheduleNight.SetDisabled then
    state.addScheduleNight:SetDisabled(#state.scheduleRows >= 7)
  end
end

function Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame, state, key, title, summary)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  state.sections = state.sections or {}
  state.sectionControls = state.sectionControls or {}
  local section = ui.AddSection(shell, parent, title)
  local compact, length = {}, 0
  for character in tostring(summary or ""):gsub("%s+", " "):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    length = length + 1
    if length > 180 then compact[#compact + 1] = "…"; break end
    compact[#compact + 1] = character
  end
  local summaryLabel = ui.AddLabel(shell, section, table.concat(compact), true)
  if length > 180 and summaryLabel and ui.AddTooltip then ui.AddTooltip(summaryLabel, title, summary) end
  local open = state.sections[key] == true
  state.sectionControls[key] = ui.AddButton(shell, section,
    (open and (labels.SEASONAL_ROSTER_HIDE_SECTION or "Hide") or (labels.SEASONAL_ROSTER_SHOW_SECTION or "Edit"))
      .. " — " .. title, function()
        state.sections[key] = not open
        frame:Refresh()
      end, 300)
  return open and section or nil
end

function Dibs.OfficerUI.RevealSeasonFormError(state, key)
  state.sections = state.sections or {}
  local stage = 1
  if key == "optionalDates" or key == "schedule" then stage = 2
  elseif key == "rules" or key == "extra" then stage = 3 end
  if key == "optionalDates" or key == "schedule" or key == "rules" or key == "extra" then
    state.sections[key] = true
  end
  state.seasonStep = stage
end

local function readSeasonTimingInput(state)
  local input = {}
  for _, entry in ipairs({ { "Start", "startAt", true }, { "RegistrationStart", "registrationStartAt", true },
    { "End", "endAt" }, { "RegistrationEnd", "registrationEndAt" } }) do
    local prefix = "seasonalRosterNew" .. entry[1]
    local value, reason = Dibs.OfficerUI.ParseSeasonDateTime(state[prefix .. "Date"],
      state[prefix .. "Hour"] or (entry[3] and "00" or "23"),
      state[prefix .. "Minute"] or (entry[3] and "00" or "59"), entry[3])
    if reason then
      Dibs.OfficerUI.RevealSeasonFormError(state, entry[3] and "basics" or "optionalDates")
      return nil, Dibs.OfficerUI.SeasonalText(reason)
    end
    input[entry[2]] = value
  end
  if (input.endAt and input.endAt < input.startAt)
    or (input.registrationEndAt and input.registrationEndAt < input.registrationStartAt) then
    Dibs.OfficerUI.RevealSeasonFormError(state, "optionalDates")
    return nil, (Dibs.L or {}).SEASONAL_ROSTER_DATE_ORDER or "End dates must follow their start dates."
  end
  local schedule, reason = Dibs.OfficerUI.ReadRaidScheduleRows(state.scheduleRows or {}, state.timeZone, state.timeZoneChanged)
  if not schedule then
    Dibs.OfficerUI.RevealSeasonFormError(state, "schedule")
    return nil, (Dibs.L or {}).SEASONAL_ROSTER_INVALID_SCHEDULE or reason
  end
  input.raidSchedule = schedule
  return input
end

function Dibs.OfficerUI.BuildSeasonFormInput(state)
  local labels = Dibs.L or {}
  local categories = seasonRegistrationSelection(state)
  if #categories == 0 then
    Dibs.OfficerUI.RevealSeasonFormError(state, "basics")
    return nil, labels.SEASONAL_ROSTER_CATEGORY_REQUIRED or "Select at least one raid category."
  end
  local input, failure = readSeasonTimingInput(state)
  if not input then return nil, failure end
  input.name, input.categories, input.raidRules = state.name or "", categories, state.raidRules or ""
  input.raidDifficulties, input.description = Dibs.DeepCopy(categories), state.description
  do
    local known, catalog = {}, {}
    for _, entry in ipairs(state.categoryCatalog or {}) do known[entry.id] = entry end
    local selected = {}
    for _, id in ipairs(input.categories) do
      local entry = Dibs.DeepCopy(known[id] or { id = id,
        name = labels["SEASONAL_ROSTER_DIFFICULTY_" .. id] or id, description = "", active = true })
      entry.active = true
      catalog[#catalog + 1], selected[id] = entry, true
    end
    -- Retain historical catalog identities when an active category is removed.
    for _, entry in ipairs(state.categoryCatalog or {}) do
      if not selected[entry.id] then
        local retained = Dibs.DeepCopy(entry)
        retained.active = false
        catalog[#catalog + 1] = retained
      end
    end
    input.categoryCatalog = catalog
  end
  if state.promotionPolicy ~= nil then input.promotionPolicy = state.promotionPolicy end
  if state.noRankMode then
    input.noRankPolicy = state.noRankMode == "FIXED"
      and { mode = "FIXED", allocation = tonumber(state.noRankAllocation) } or { mode = state.noRankMode }
  end
  if Dibs.SeasonalRoster and Dibs.SeasonalRoster.ValidateSeasonInput then
    local valid, validationReason = Dibs.SeasonalRoster.ValidateSeasonInput(input, true)
    if not valid then
      local field = validationReason == "REGISTRATION_EXCEEDS_SEASON_END" and "optionalDates"
        or validationReason == "REGISTRATION_MUST_PRECEDE_SEASON" and "basics"
        or validationReason == "CATEGORY_REQUIRED" and "basics"
      if not field then
        -- The domain uses INVALID_INPUT for several fields. Probe each group
        -- against valid defaults so even multiple errors return to the first one.
        for _, group in ipairs({
          { "basics", { "name" } },
          { "extra", { "description" } },
          { "rules", { "raidRules" } },
          { "extra", { "promotionPolicy", "noRankPolicy" } },
          { "basics", { "categories", "categoryCatalog", "raidDifficulties" } },
          { "basics", { "startAt", "registrationStartAt" } },
          { "optionalDates", { "endAt", "registrationEndAt" } },
          { "schedule", { "raidSchedule" } },
        }) do
          local probe = { name = "Season", categories = { "NORMAL" } }
          for _, key in ipairs(group[2]) do probe[key] = input[key] end
          if not Dibs.SeasonalRoster.ValidateSeasonInput(probe, false) then
            field = group[1]
            if field == "schedule" and state.timeZoneChanged then
              local zoneProbe = { name = "Season", categories = { "NORMAL" },
                raidSchedule = { { weekday = 1, startTime = "20:00", timeZone = state.timeZone } } }
              if not Dibs.SeasonalRoster.ValidateSeasonInput(zoneProbe, false) then field = "extra" end
            end
            break
          end
        end
      end
      field = field or "extra"
      Dibs.OfficerUI.RevealSeasonFormError(state, field)
      return nil, Dibs.OfficerUI.SeasonalText(validationReason)
    end
  end
  return input
end

function Dibs.OfficerUI.RenderSeasonForm(shell, parent, frame, state, renderExtra, stepwise)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  local function changed() if state.onDraftChanged then state.onDraftChanged() end end
  local function edit(key, label, target, multiline)
    local callback = function(value)
      state[key] = value or ""
      if key == "timeZone" then
        state.timeZoneChanged = true
        for _, row in ipairs(state.scheduleRows or {}) do row.timeZone = state.timeZone end
      end
      changed()
    end
    local control
    if multiline and key == "raidRules" then
      control = ui.AddRichTextEditor(shell, target, label, state[key], callback, 600, 180, 8000)
    elseif key == "description" then
      control = ui.AddRichTextEditor(shell, target, label, state[key], callback, 600, 120, 500)
    elseif key == "promotionPolicy" then
      control = ui.AddRichTextEditor(shell, target, label, state[key], callback, 600, 120, 4000)
    elseif multiline then
      control = ui.AddPlainTextEditor(shell, target, label, state[key], callback, 600, 95)
    else
      control = ui.AddEditBox(shell, target, label, callback, 360)
    end
    if control and control.SetText then control:SetText(state[key] or "") end
    if control and control.SetFullWidth then control:SetFullWidth(true) end
    return control
  end
  local stages = {
    labels.SEASONAL_ROSTER_STEP_BASICS or "1. Basics",
    labels.SEASONAL_ROSTER_STEP_SCHEDULE or "2. Schedule",
    labels.SEASONAL_ROSTER_STEP_RULES or "3. Rules and settings",
    labels.SEASONAL_ROSTER_STEP_REVIEW or "4. Review",
  }
  local stage = stepwise and math.max(1, math.min(4, tonumber(state.seasonStep) or 1)) or 0
  if stepwise then
    state.seasonStep = stage
    ui.AddHeader(shell, parent, string.format(labels.SEASONAL_ROSTER_STEP_PROGRESS or "Step %d of 4 — %s",
      stage, stages[stage]))
  end
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_REQUIRED_HELP or
    "* Required. Saving a draft does not publish or activate it.", true)

  if stage == 1 or stage == 0 then
    state.nameControl = edit("name", labels.SEASONAL_ROSTER_NAME, parent)
    renderSeasonDateTimePicker(shell, parent, state, "Start", labels.SEASONAL_ROSTER_START_DATE, "00", "00")
    renderSeasonDateTimePicker(shell, parent, state, "RegistrationStart", labels.SEASONAL_ROSTER_REGISTRATION_START, "00", "00")
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_DATETIME_HELP, true)
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_REGISTRATION_DATES_HELP, true)
    Dibs.OfficerUI.RenderRaidDifficultySelector(shell, parent, frame, state, true)
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_CATEGORIES_HELP, true)
  end
  if stage == 2 or stage == 0 then
    local dates = {}
    for _, field in ipairs({ "End", "RegistrationEnd" }) do
      local prefix = "seasonalRosterNew" .. field
      dates[#dates + 1] = (field == "End" and labels.SEASONAL_ROSTER_END_DATE or labels.SEASONAL_ROSTER_REGISTRATION_END)
        .. ": " .. ((state[prefix .. "Date"] or "") ~= "" and (state[prefix .. "Date"] .. " "
          .. (state[prefix .. "Hour"] or "23") .. ":" .. (state[prefix .. "Minute"] or "59"))
          or (labels.SEASONAL_ROSTER_NOT_SET or "Not set"))
    end
    local optionalDates = Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame, state, "optionalDates",
      labels.SEASONAL_ROSTER_OPTIONAL_DATES or "Optional end dates", table.concat(dates, " • "))
    if optionalDates then
      renderSeasonDateTimePicker(shell, optionalDates, state, "End", labels.SEASONAL_ROSTER_END_DATE, "23", "59")
      renderSeasonDateTimePicker(shell, optionalDates, state, "RegistrationEnd", labels.SEASONAL_ROSTER_REGISTRATION_END, "23", "59")
    end
    local nights = {}
    local weekdays = { "SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY" }
    for _, row in ipairs(state.scheduleRows or {}) do
      nights[#nights + 1] = tostring(labels["SEASONAL_ROSTER_DAY_" .. (weekdays[tonumber(row.weekday)] or "")]
          or labels.SEASONAL_ROSTER_NOT_SET) .. " " .. tostring(row.startTime or "")
        .. " — " .. (labels["SEASONAL_ROSTER_DIFFICULTY_" .. (row.difficulty or "UNSPECIFIED")] or row.difficulty or "")
        .. (row.durationMinutes and (" / " .. tostring(row.durationMinutes) .. " min") or "")
        .. ((row.timeZone or state.timeZone or "") ~= "" and (" / " .. (row.timeZone or state.timeZone)) or "")
    end
    state.scheduleControls, state.addScheduleNight = {}, nil
    local schedule = Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame, state, "schedule",
      labels.SEASONAL_ROSTER_SCHEDULE, #nights > 0 and table.concat(nights, " • ")
        or labels.SEASONAL_ROSTER_NO_NIGHTS or "No raid nights specified")
    if schedule then Dibs.OfficerUI.RenderRaidScheduleEditor(shell, schedule, frame, state, true) end
  end
  if stage == 3 or stage == 0 then
    local rulesText = state.raidRules or ""
    local rules = Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame, state, "rules", labels.SEASONAL_ROSTER_RULES,
      rulesText:match("%S") and rulesText or (labels.SEASONAL_ROSTER_RULES_MISSING
        or "No rules entered. Rules must be configured before registration can open."))
    state.rulesControl = rules and edit("raidRules", labels.SEASONAL_ROSTER_RULES, rules, true) or nil
    local extraSummary = { state.description or "", labels.SEASONAL_ROSTER_TIME_ZONE .. ": "
      .. ((state.timeZone or "") ~= "" and state.timeZone or labels.SEASONAL_ROSTER_NOT_SET) }
    if state.promotionPolicy and state.promotionPolicy ~= "" then extraSummary[#extraSummary + 1] = state.promotionPolicy end
    if state.noRankMode then
      extraSummary[#extraSummary + 1] = labels["SEASONAL_ROSTER_NO_RANK_" .. state.noRankMode] or state.noRankMode
      if state.noRankMode == "FIXED" then extraSummary[#extraSummary + 1] = tostring(state.noRankAllocation or "") end
    end
    local extra = Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame, state, "extra",
      labels.SEASONAL_ROSTER_EXTRA_SETTINGS or "Additional settings", table.concat(extraSummary, " • "))
    if extra then
      edit("timeZone", labels.SEASONAL_ROSTER_TIME_ZONE, extra)
      if state.description ~= nil then edit("description", labels.SEASONAL_ROSTER_DESCRIPTION, extra, true) end
      if state.promotionPolicy ~= nil then
        edit("promotionPolicy", labels.SEASONAL_ROSTER_CORE_POLICY, extra, true)
        ui.AddLabel(shell, extra, labels.SEASONAL_ROSTER_NO_RANK_HELP, true)
        local options = {}
        for _, mode in ipairs({ "UNCONFIGURED", "EXCLUDE", "FIXED" }) do options[mode] = labels["SEASONAL_ROSTER_NO_RANK_" .. mode] end
        local mode = ui.AddDropdown(shell, extra, labels.SEASONAL_ROSTER_NO_RANK_POLICY, options,
          function(value) state.noRankMode = value; changed(); frame:Refresh() end, 360)
        ui.SetValue(mode, state.noRankMode)
        if state.noRankMode == "FIXED" then edit("noRankAllocation", labels.SEASONAL_ROSTER_NO_RANK_ALLOCATION, extra) end
      end
      if renderExtra then renderExtra(extra) end
    end
  end
  if stage == 4 then
    local notSet = labels.SEASONAL_ROSTER_NOT_SET or "Not set"
    local function dateSummary(field, required)
      local prefix = "seasonalRosterNew" .. field
      local day = state[prefix .. "Date"] or ""
      if day == "" then return notSet end
      return day .. " " .. (state[prefix .. "Hour"] or (required and "00" or "23"))
        .. ":" .. (state[prefix .. "Minute"] or (required and "00" or "59"))
    end
    local categories = {}
    for _, id in ipairs(seasonRegistrationSelection(state)) do
      categories[#categories + 1] = labels["SEASONAL_ROSTER_DIFFICULTY_" .. id] or id
    end
    local nights = {}
    local weekdays = { "SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY" }
    for _, row in ipairs(state.scheduleRows or {}) do
      nights[#nights + 1] = tostring(labels["SEASONAL_ROSTER_DAY_" .. (weekdays[tonumber(row.weekday)] or "")]
          or labels.SEASONAL_ROSTER_NOT_SET) .. " " .. tostring(row.startTime or "")
        .. " — " .. (labels["SEASONAL_ROSTER_DIFFICULTY_" .. (row.difficulty or "UNSPECIFIED")] or row.difficulty or "")
    end
    local rulesSet = (state.raidRules or ""):match("%S") ~= nil
    ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_REVIEW_TITLE or "Review season draft")
    local function reviewLine(label, value)
      local text = type(value) == "string" and value:match("^%s*(.-)%s*$") or value
      if text == "" then text = nil end
      ui.AddLabel(shell, parent, tostring(label or "") .. ": " .. tostring(text or notSet), true)
    end
    reviewLine(labels.SEASONAL_ROSTER_NAME, state.name)
    reviewLine(labels.SEASONAL_ROSTER_START_DATE, dateSummary("Start", true))
    reviewLine(labels.SEASONAL_ROSTER_REGISTRATION_START, dateSummary("RegistrationStart", true))
    reviewLine(labels.SEASONAL_ROSTER_END_DATE, dateSummary("End", false))
    reviewLine(labels.SEASONAL_ROSTER_REGISTRATION_END, dateSummary("RegistrationEnd", false))
    reviewLine(labels.SEASONAL_ROSTER_CATEGORIES, #categories > 0 and table.concat(categories, ", ") or notSet)
    reviewLine(labels.SEASONAL_ROSTER_SCHEDULE, #nights > 0 and table.concat(nights, ", ")
      or labels.SEASONAL_ROSTER_NO_NIGHTS or notSet)
    reviewLine(labels.SEASONAL_ROSTER_RULES, rulesSet and (labels.SEASONAL_ROSTER_REVIEW_ENTERED or "Entered")
      or (labels.SEASONAL_ROSTER_REVIEW_NOT_SET or "Not entered"))
    reviewLine(labels.SEASONAL_ROSTER_TIME_ZONE, state.timeZone)
    if state.description ~= nil then reviewLine(labels.SEASONAL_ROSTER_DESCRIPTION, state.description) end
    if state.promotionPolicy ~= nil then reviewLine(labels.SEASONAL_ROSTER_CORE_POLICY, state.promotionPolicy) end
    if state.noRankMode then
      reviewLine(labels.SEASONAL_ROSTER_NO_RANK_POLICY,
        labels["SEASONAL_ROSTER_NO_RANK_" .. state.noRankMode] or state.noRankMode)
      if state.noRankMode == "FIXED" then
        reviewLine(labels.SEASONAL_ROSTER_NO_RANK_ALLOCATION, state.noRankAllocation)
      end
    end
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_REVIEW_DRAFT_ONLY
      or "Saving only creates or updates a draft. It does not publish, open registration or activate the season.", true)
  end

  if stage > 0 then
    local navigation = ui.AddInlineGroup(shell, parent)
    if stage > 1 then
      ui.AddButton(shell, navigation, labels.SEASONAL_ROSTER_PREVIOUS or "Previous", function()
        state.seasonStep = stage - 1
        changed()
        frame:Refresh()
      end, 140)
    end
    if stage < 4 then
      ui.AddButton(shell, navigation, labels.SEASONAL_ROSTER_NEXT or "Next", function()
        state.sections = state.sections or {}
        local defaults = stage + 1 == 2 and { "optionalDates", "schedule" }
          or stage + 1 == 3 and { "rules", "extra" } or {}
        for _, key in ipairs(defaults) do
          if state.sections[key] == nil then state.sections[key] = true end
        end
        state.seasonStep = stage + 1
        changed()
        frame:Refresh()
      end, 140)
    end
  end
end

function Dibs.OfficerUI.RenderNewSeasonForm(shell, parent, frame)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_CREATE_TITLE)
  if not frame.seasonalRosterNewForm then
    frame.seasonalRosterNewForm = { name = frame.seasonalRosterNewName or "",
      categories = frame.seasonalRosterNewCategories or "MYTHIC, HEROIC",
      raidRules = frame.seasonalRosterNewRules or "", timeZone = frame.seasonalRosterNewTimeZone or "",
      scheduleRows = Dibs.DeepCopy((frame.seasonalRosterNewScheduleState or {}).scheduleRows or {}),
      raidDifficulties = Dibs.DeepCopy((frame.seasonalRosterNewScheduleState or {}).raidDifficulties or {}) }
    for _, field in ipairs({ "Start", "End", "RegistrationStart", "RegistrationEnd" }) do
      for _, part in ipairs({ "Date", "Hour", "Minute" }) do
        local key = "seasonalRosterNew" .. field .. part
        frame.seasonalRosterNewForm[key] = frame[key]
      end
    end
  end
  local state = frame.seasonalRosterNewForm
  Dibs.OfficerUI.RenderSeasonForm(shell, parent, frame, state, nil, true)
  frame.seasonalRosterCreateButton = nil
  if state.seasonStep == 4 then
    frame.seasonalRosterCreateButton = ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_CREATE, function()
      local input, failure = Dibs.OfficerUI.BuildSeasonFormInput(state)
      if not input then frame.seasonalRosterMessage = failure; frame:Refresh(); return end
      input.registrationState = "DRAFT"
      local result = Dibs.SeasonalRoster.CreateSeason(input, Dibs.NewId("seasonal-create"))
      frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_CREATED
        or (labels.SEASONAL_ROSTER_SAVE_FAILED or "") .. Dibs.OfficerUI.SeasonalText(result.code)
      if result.ok then
        frame.seasonalRosterSeasonId = result.value
        frame.seasonalRosterShowNewSeason, frame.seasonalRosterNewForm = false, nil
      end
      frame:Refresh()
    end, 260)
  end
end

local function populateSeasonTimingState(state, season)
  state.scheduleRows, state.timeZone = Dibs.DeepCopy(season.raidSchedule or {}), ""
  for _, raid in ipairs(season.raidSchedule or {}) do state.timeZone = raid.timeZone or "" end
  for _, field in ipairs({ { "Start", season.startAt }, { "End", season.endAt },
    { "RegistrationStart", season.registrationStartAt }, { "RegistrationEnd", season.registrationEndAt } }) do
    local prefix, value = "seasonalRosterNew" .. field[1], field[2]
    state[prefix .. "Date"] = value and date("%Y-%m-%d", value) or ""
    state[prefix .. "Hour"] = value and date("%H", value) or "00"
    state[prefix .. "Minute"] = value and date("%M", value) or "00"
  end
end

function Dibs.OfficerUI.RenderSeasonTimingConfiguration(shell, parent, frame, season)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  local status = (season.lifecycle or {}).seasonStatus
  if status ~= "REGISTRATION_OPEN" and status ~= "REVIEW" and status ~= "READY" then return end
  local guildKey = Dibs.GetGuildKey()
  if not frame.seasonTiming or frame.seasonTiming.id ~= season.seasonId
    or frame.seasonTiming.guildKey ~= guildKey then
    frame.seasonTiming = { id = season.seasonId, revision = season.revision, guildKey = guildKey, reason = "" }
    populateSeasonTimingState(frame.seasonTiming, season)
  end
  local state = frame.seasonTiming
  state.saveControl, state.previewControl = nil, nil
  state.onDraftChanged = function()
    state.confirmation = nil
    if state.saveControl and state.saveControl.SetText then state.saveControl:SetText(labels.SEASONAL_ROSTER_PREVIEW_TIMING) end
    if state.previewControl and state.previewControl.SetText then
      state.previewControl:SetText(labels.SEASONAL_ROSTER_TIMING_PREVIEW_INVALIDATED)
    end
  end
  ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_TIMING_TITLE)
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_TIMING_HELP, true)
  if state.revision ~= season.revision then
    state.onDraftChanged()
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_LOCAL_REVISION_CONFLICT, true)
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_RELOAD_CONFIGURATION, function()
      frame.seasonTiming = nil; frame:Refresh()
    end, 300)
  end
  if state.confirmation then
    state.previewControl = ui.AddLabel(shell, parent,
      string.format(labels.SEASONAL_ROSTER_TIMING_PREVIEW, Dibs.OfficerUI.SeasonalText(state.registrationStatus)), true)
  end
  state.saveControl = ui.AddButton(shell, parent,
    state.confirmation and labels.SEASONAL_ROSTER_CONFIRM_TIMING or labels.SEASONAL_ROSTER_PREVIEW_TIMING, function()
      if not guildKey or Dibs.GetGuildKey() ~= guildKey then
        frame.seasonalRosterMessage = Dibs.OfficerUI.SeasonalText("GUILD_CONTEXT_CHANGED"); frame:Refresh(); return
      end
      local patch, failure = readSeasonTimingInput(state)
      if not patch then
        state.onDraftChanged(); frame.seasonalRosterMessage = failure; frame:Refresh(); return
      end
      patch.endAt, patch.registrationEndAt = patch.endAt or false, patch.registrationEndAt or false
      local preview = Dibs.SeasonalRoster.PreviewSeasonTiming(season.seasonId, patch, state.revision, state.reason)
      if not preview.ok then
        state.onDraftChanged()
        frame.seasonalRosterMessage = Dibs.OfficerUI.SeasonalText(preview.code)
      elseif state.confirmation ~= preview.value.confirmation then
        state.confirmation, state.registrationStatus = preview.value.confirmation, preview.value.registrationStatus
        frame.seasonalRosterMessage = string.format(labels.SEASONAL_ROSTER_TIMING_PREVIEW,
          Dibs.OfficerUI.SeasonalText(state.registrationStatus))
      else
        local result = Dibs.SeasonalRoster.UpdateSeasonTiming(season.seasonId, patch, state.revision,
          Dibs.NewId("season-timing"), state.reason, nil, state.confirmation)
        frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_TIMING_SAVED
          or Dibs.OfficerUI.SeasonalText(result.code)
        if result.ok then frame.seasonTiming = nil else state.onDraftChanged() end
      end
      frame:Refresh()
    end, 300)
  local reason = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_TIMING_REASON, function(value)
    state.reason = value or ""; state.onDraftChanged()
  end, 360)
  if reason and reason.SetText then reason:SetText(state.reason) end
  if reason and reason.SetFullWidth then reason:SetFullWidth(true) end
  renderSeasonDateTimePicker(shell, parent, state, "Start", labels.SEASONAL_ROSTER_START_DATE, "00", "00")
  renderSeasonDateTimePicker(shell, parent, state, "RegistrationStart", labels.SEASONAL_ROSTER_REGISTRATION_START, "00", "00")
  renderSeasonDateTimePicker(shell, parent, state, "End", labels.SEASONAL_ROSTER_END_DATE, "23", "59")
  renderSeasonDateTimePicker(shell, parent, state, "RegistrationEnd", labels.SEASONAL_ROSTER_REGISTRATION_END, "23", "59")
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_DATETIME_HELP, true)
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_REGISTRATION_DATES_HELP, true)
  local schedule = Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame, state, "schedule",
    labels.SEASONAL_ROSTER_SCHEDULE, labels.SEASONAL_ROSTER_TIMING_SCHEDULE_HELP)
  if schedule then Dibs.OfficerUI.RenderRaidScheduleEditor(shell, schedule, frame, state, true) end
end

function Dibs.OfficerUI.RenderSeasonConfiguration(shell, parent, frame, season, seasons)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  local lifecycle = season.lifecycle or {}
  if lifecycle.readOnly or lifecycle.seasonStatus == "COMPLETED" or lifecycle.seasonStatus == "ARCHIVED" then return end
  if lifecycle.seasonStatus ~= "DRAFT" then
    Dibs.OfficerUI.RenderSeasonTimingConfiguration(shell, parent, frame, season)
    frame.seasonRankSections = frame.seasonRankSections or {}
    local ranks = Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame, frame.seasonRankSections, "ranks",
      labels.SEASONAL_ROSTER_RANK_CONFIG, labels.SEASONAL_ROSTER_ALLOCATION_PUBLISH_HELP)
    if ranks then Dibs.OfficerUI.RenderSeasonRankConfiguration(shell, ranks, frame, season, false) end
    frame.seasonRankSetupRequested = nil
    return
  end
  if not frame.seasonConfig or frame.seasonConfig.id ~= season.seasonId then
    local policy = season.noRankPolicy or { mode = "UNCONFIGURED" }
    frame.seasonConfig = { id = season.seasonId, revision = season.revision, name = season.name,
      description = season.description or "", raidRules = season.raidRules or "",
      promotionPolicy = season.promotionPolicy or "", noRankMode = policy.mode,
      noRankAllocation = policy.allocation and tostring(policy.allocation) or "",
      categories = table.concat(season.categories or {}, ", "), categoryCatalog = Dibs.DeepCopy(season.categoryCatalog),
      raidDifficulties = Dibs.DeepCopy(season.raidDifficulties or {}) }
    populateSeasonTimingState(frame.seasonConfig, season)
  end
  local config = frame.seasonConfig
  if frame.seasonRankSetupRequested == season.seasonId then
    config.seasonStep = 3
    config.sections = config.sections or {}
    config.sections.extra = true
    frame.seasonRankSetupRequested = nil
  end
  if config.revision ~= season.revision then
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_LOCAL_REVISION_CONFLICT, true)
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_RELOAD_CONFIGURATION, function()
      frame.seasonConfig = nil
      frame:Refresh()
    end, 300)
  end
  Dibs.OfficerUI.RenderSeasonForm(shell, parent, frame, config, function(extra)
    local choices = {}
    for _, source in ipairs(seasons or {}) do if source.seasonId ~= season.seasonId then choices[source.seasonId] = source.name end end
    local copy = ui.AddDropdown(shell, extra, labels.SEASONAL_ROSTER_COPY_FROM, choices,
      function(value) frame.seasonCopySource = value end, 300)
    ui.SetValue(copy, frame.seasonCopySource)
    ui.AddButton(shell, extra, labels.SEASONAL_ROSTER_COPY_SETTINGS, function()
      local result = Dibs.SeasonalRoster.CopySeasonSettings(frame.seasonCopySource, season.seasonId, config.revision,
        Dibs.NewId("season-copy"), frame.seasonalRosterChangeReason or "")
      frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_DRAFT_SAVED or Dibs.OfficerUI.SeasonalText(result.code)
      if result.ok then frame.seasonConfig = nil end
      frame:Refresh()
    end, 240)
    Dibs.OfficerUI.RenderSeasonRankConfiguration(shell, extra, frame, season)
  end, true)
  if config.seasonStep == 4 then
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_SAVE_CONFIGURATION, function()
      local patch, failure = Dibs.OfficerUI.BuildSeasonFormInput(config)
      if not patch then frame.seasonalRosterMessage = failure; frame:Refresh(); return end
      patch.endAt, patch.registrationEndAt = patch.endAt or false, patch.registrationEndAt or false
      local result = Dibs.SeasonalRoster.UpdateDraft(season.seasonId, patch, config.revision,
        Dibs.NewId("season-dates"), frame.seasonalRosterChangeReason or "")
      frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_DRAFT_SAVED or Dibs.OfficerUI.SeasonalText(result.code)
      if result.ok then frame.seasonConfig = nil end
      frame:Refresh()
    end, 260)
  end
end

local renderRankAllocationRows

function Dibs.OfficerUI.RenderSeasonRankConfiguration(shell, parent, frame, season, withHeading)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  if withHeading ~= false then
    ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_RANK_CONFIG)
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_ALLOCATION_PUBLISH_HELP, true)
  end
  local guildKey = Dibs.GetGuildKey and Dibs.GetGuildKey()
  if frame.seasonRankGuildKey ~= guildKey then
    frame.seasonRankGuildKey, frame.seasonRankDrafts = guildKey, {}
  end
  frame.seasonRankDrafts = frame.seasonRankDrafts or {}
  frame.seasonRankDrafts[season.seasonId] = frame.seasonRankDrafts[season.seasonId] or {}
  local drafts = frame.seasonRankDrafts[season.seasonId]
  renderRankAllocationRows(shell, parent, frame, season.seasonId, {
    drafts = drafts, seasonal = true,
    onSave = function(row)
      if not guildKey or not Dibs.GetGuildKey or Dibs.GetGuildKey() ~= guildKey then
        frame.seasonalRosterMessage = Dibs.OfficerUI.SeasonalText("GUILD_CONTEXT_CHANGED"); frame:Refresh(); return
      end
      if not Dibs.OperationalPolicy.IsModuleEnabled("seasonalRoster") then
        frame.seasonalRosterMessage = Dibs.OfficerUI.SeasonalText("MODULE_DISABLED"); frame:Refresh(); return
      end
      local rankIndex, allocation = tonumber(row.rankIndex), tonumber(row.allocation)
      if not rankIndex or rankIndex % 1 ~= 0 or rankIndex < 0 or rankIndex > 9
        or not allocation or allocation % 1 ~= 0 or allocation < 0 or allocation > 100000 then
        frame.seasonalRosterMessage = Dibs.OfficerUI.SeasonalText("INVALID_ALLOCATION"); frame:Refresh(); return
      end
      local result = Dibs.ProtectedActions.Execute("rank.set", nil, { seasonId = season.seasonId,
        rankIndex = rankIndex, rankName = row.rankName, allocation = allocation, enabled = row.enabled ~= false })
      frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_RANK_SAVED
        or Dibs.OfficerUI.SeasonalText(result.code or result.reasonCode)
      if result.ok then drafts[rankIndex] = nil end
      frame.seasonalRosterActivationPreview, frame.seasonalRosterReconciliationPreview = nil, nil
      frame:Refresh()
    end,
  })
end

function Dibs.OfficerUI.RenderSeasonCategoryCatalog(shell, parent, frame, season)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  local guildKey = Dibs.GetGuildKey()
  if frame.seasonCategoryGuildKey ~= guildKey then
    frame.seasonCategoryGuildKey, frame.seasonCategoryDrafts = guildKey, {}
  end
  frame.seasonCategoryDrafts = frame.seasonCategoryDrafts or {}
  local state = frame.seasonCategoryDrafts[season.seasonId]
  if not state then
    state = { seasonId = season.seasonId, guildKey = guildKey, revision = season.revision,
      entries = Dibs.DeepCopy(season.categoryCatalog or {}), originalCount = #(season.categoryCatalog or {}), page = 1 }
    frame.seasonCategoryDrafts[season.seasonId] = state
  end
  if state.revision ~= season.revision then
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_LOCAL_REVISION_CONFLICT, true)
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_RELOAD_CATALOG, function()
      frame.seasonCategoryDrafts[season.seasonId] = nil
      frame:Refresh()
    end, 300)
  end
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_CATEGORY_EDITOR_HELP, true)
  local pageCount = math.max(1, math.ceil(#state.entries / 4))
  state.page = math.max(1, math.min(pageCount, state.page))
  for index = (state.page - 1) * 4 + 1, math.min(state.page * 4, #state.entries) do
    local entry = state.entries[index]
    local section = ui.AddInlineGroup(shell, parent)
    if index <= state.originalCount then
      ui.AddLabel(shell, section, labels.SEASONAL_ROSTER_CATEGORY_ID .. ": " .. entry.id, true)
    else
      local id = ui.AddEditBox(shell, section, labels.SEASONAL_ROSTER_CATEGORY_ID,
        function(value) entry.id = value or "" end, 300)
      if id and id.SetText then id:SetText(entry.id) end
    end
    local name = ui.AddEditBox(shell, section, labels.SEASONAL_ROSTER_CATEGORY_NAME,
      function(value) entry.name = value or "" end, 360)
    if name and name.SetText then name:SetText(entry.name or "") end
    local description = ui.AddMultilineEditBox(shell, section, labels.SEASONAL_ROSTER_CATEGORY_DESCRIPTION,
      function(value) entry.description = value or "" end, 600, 70)
    if description and description.SetText then description:SetText(entry.description or "") end
    if description and description.SetFullWidth then description:SetFullWidth(true) end
    ui.AddCheckBox(shell, section, labels.SEASONAL_ROSTER_CATEGORY_ACTIVE,
      entry.active ~= false, function(value) entry.active = value == true end, 300)
  end
  local pager = ui.AddPaginationFooter(shell, { footer = ui.AddInlineGroup(shell, parent) }, {
    showPageSize = false,
    onPrevious = function() state.page = state.page - 1; frame:Refresh() end,
    onNext = function() state.page = state.page + 1; frame:Refresh() end,
  })
  if pager then pager.UpdateState(state.page, #state.entries, 4) end
  if #state.entries < 16 then
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_ADD_CATEGORY, function()
      state.entries[#state.entries + 1] = { id = "", name = "", description = "", active = true }
      state.page = math.ceil(#state.entries / 4)
      frame:Refresh()
    end, 260)
  end
  ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_SAVE_STATUS_CATALOG, function()
    if Dibs.GetGuildKey() ~= state.guildKey then
      frame.seasonalRosterMessage = Dibs.OfficerUI.SeasonalText("GUILD_CONTEXT_CHANGED")
      frame:Refresh()
      return
    end
    local result = Dibs.SeasonalRoster.UpdateCategoryCatalog(state.seasonId, Dibs.DeepCopy(state.entries),
      state.revision, frame.seasonalRosterChangeReason or "", Dibs.NewId("season-status-catalog"))
    frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_STATUS_CATALOG_SAVED
      or (labels.SEASONAL_ROSTER_SAVE_FAILED or "Change rejected: ") .. Dibs.OfficerUI.SeasonalText(result.code)
    if result.ok then frame.seasonCategoryDrafts[state.seasonId] = nil end
    frame:Refresh()
  end, 260)
end

function Dibs.OfficerUI.RenderSeasonOverview(shell, parent, frame, season)
  local ui, labels = Dibs.AceGUI, Dibs.L or {}
  ui.AddHeader(shell, parent, labels.UI_TAB_SUMMARY or "Summary")
  ui.AddSummaryRow(shell, parent, labels.SEASONAL_ROSTER_SEASON, season.name)
  for _, field in ipairs({
    { labels.SEASONAL_ROSTER_START_DATE, season.startAt },
    { labels.SEASONAL_ROSTER_END_DATE, season.endAt },
    { labels.SEASONAL_ROSTER_REGISTRATION_START, season.registrationStartAt },
    { labels.SEASONAL_ROSTER_REGISTRATION_END, season.registrationEndAt },
  }) do
    ui.AddSummaryRow(shell, parent, field[1],
      field[2] and date("%Y-%m-%d %H:%M", field[2]) or labels.SEASONAL_ROSTER_NOT_SET)
  end
  if season.description and season.description ~= "" then
    ui.AddRichTextViewer(shell, parent, labels.SEASONAL_ROSTER_DESCRIPTION or "Season description",
      season.description, 680, 100, 500)
  end
  ui.AddSummaryRow(shell, parent, labels.SEASONAL_ROSTER_APPROVED,
    season.enrollmentCount ~= nil and tostring(season.enrollmentCount) or labels.SEASONAL_ROSTER_NOT_SET)
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_OPERATIONS_HELP, true)
  local lifecycle = season.lifecycle or {}
  local guidance = lifecycle.seasonStatus == "ARCHIVED" and labels.SEASONAL_ROSTER_SEASON_ARCHIVED
    or (lifecycle.readOnly or lifecycle.seasonStatus == "COMPLETED") and labels.SEASONAL_ROSTER_SEASON_COMPLETED
    or lifecycle.registrationStatus == "OPEN" and labels.SEASONAL_ROSTER_OPERATIONS_OPEN
    or labels.SEASONAL_ROSTER_OPERATIONS_CLOSED
  ui.AddLabel(shell, parent, guidance, true)
  ui.AddButton(shell, parent, labels.UI_TAB_ROSTER, function()
    frame.seasonalRosterPage = "roster"; frame:Refresh()
  end, 220)
  ui.AddButton(shell, parent, labels.UI_TAB_CONFIGURATION, function()
    frame.seasonalRosterPage = "configuration"; frame:Refresh()
  end, 220)
end

  local function historyDateTimestamp(value, endOfDay)
    local year, month, day = parseHistoryDate(value)
    if not year then return nil end
    local timestamp = time({ year = year, month = month, day = day, hour = 0, min = 0, sec = 0 })
    if endOfDay then
      timestamp = time({ year = year, month = month, day = day + 1, hour = 0, min = 0, sec = 0 }) - 1
    end
    return timestamp
  end

  local function historyCalendarWeekday(year, month, day)
    if month < 3 then year, month = year - 1, month + 12 end
    local weekday = (day + math.floor(13 * (month + 1) / 5) + year + math.floor(year / 4)
      - math.floor(year / 100) + math.floor(year / 400)) % 7
    return (weekday + 6) % 7
  end

  local function historyCalendarDate(year, month, day)
    return string.format("%04d-%02d-%02d", year, month, day)
  end

local OFFICER_NAV_TREE = {
  { section = "OVERVIEW", text = "Dashboard", value = "overview" },
  { section = "OVERVIEW", text = "Raid Readiness", labelKey = "DOC_SETUP_ASSISTANT_LABEL", value = "setup" },
  { section = "GUILD SETUP", text = "Guided Setup", labelKey = "OFFICER_NAV_GUIDED_SETUP_LABEL", value = "wizard" },
  { section = "GUILD SETUP", text = "Guild Setup Checks", labelKey = "OFFICER_NAV_GUILD_SETUP_CHECKS_LABEL", value = "guildSetup" },
  { section = "GUILD SETUP", text = "Guild Ledgers", labelKey = "OFFICER_NAV_GUILD_LEDGERS_LABEL", value = "installation" },
  { section = "GUILD RULES", text = "Seasonal Roster", labelKey = "OFFICER_NAV_SEASONAL_ROSTER_LABEL", value = "seasonalRoster", module = "seasonalRoster" },
  { section = "GUILD RULES", text = "Season calendar", labelKey = "SEASON_CALENDAR_TITLE", value = "seasonCalendar", module = "seasonalRoster" },
  { section = "DIBS", text = "Automatic Dibs", value = "automaticDibs" },
  { section = "DIBS", text = "Dibs Administration", value = "dibsAdmin" },
  { section = "DIBS", text = "History", value = "history" },
  { section = "DIBS", text = "Statistics", labelKey = "OFFICER_NAV_STATISTICS_LABEL", value = "statistics" },
  { section = "REQUESTS", text = "Requests", value = "disputes", module = "requests" },
  { section = "REQUESTS", text = "Pre-Dib Requests", value = "preDibRequests", module = "preDibs" },
  { section = "REQUESTS", text = "Pending Awards", value = "pendingAwards" },
  { section = "REQUESTS", text = "Vault Review", value = "vault" },
  { section = "GUILD RULES", text = "Seasons", value = "seasons" },
  { section = "GUILD RULES", text = "Rank Rules", value = "ranks" },
  { section = "GUILD RULES", text = "Loot Rules", value = "lootTypes" },
  { section = "GUILD RULES", text = "Loot Eligibility", value = "eligibility", module = "lootEligibility" },
  { section = "GUILD RULES", text = "Pre-Dibs Settings", value = "preDibs", module = "preDibs" },
  { section = "GUILD RULES", text = "Announcements", value = "announcements", module = "announcements" },
  { section = "INTEGRATIONS", text = "RCLootCouncil", value = "integration", module = "rclootcouncil" },
  { section = "INTEGRATIONS", text = "Independent Raid", value = "independentRaid", module = "independentRaid" },
  { section = "SYSTEM", text = "Settings", value = "settings" },
  { section = "SYSTEM", text = "Modules", value = "modules" },
  { section = "SYSTEM", text = "Synchronization", value = "sync" },
  { section = "SYSTEM", text = "Diagnostics", value = "diagnostics" },
  { section = "DEVELOPER", text = "Developer", value = "developer" },
  { section = "DEVELOPER", text = "Debug", value = "debug" },
}
local OFFICER_NAV_SECTION_LABELS = {
  OVERVIEW = { key = "OFFICER_NAV_SECTION_OVERVIEW", fallback = "Overview" },
  ["GUILD SETUP"] = { key = "OFFICER_NAV_SECTION_GUILD_SETUP", fallback = "Guild Setup" },
  DIBS = { key = "OFFICER_NAV_SECTION_DIBS", fallback = "Dibs" },
  REQUESTS = { key = "OFFICER_NAV_SECTION_REQUESTS", fallback = "Requests" },
  ["GUILD RULES"] = { key = "OFFICER_NAV_SECTION_GUILD_RULES", fallback = "Guild Rules" },
  INTEGRATIONS = { key = "OFFICER_NAV_SECTION_INTEGRATIONS", fallback = "Integrations" },
  SYSTEM = { key = "OFFICER_NAV_SECTION_SYSTEM", fallback = "System" },
  DEVELOPER = { key = "OFFICER_NAV_SECTION_DEVELOPER", fallback = "Developer" },
}
-- Keep the old programmatic names working for macros and existing tests while
-- presenting the same Officer tree as the RCLootCouncil options panel.
local OFFICER_TAB_ALIASES = {
  dashboard = "overview",
  requests = "disputes",
  lootRules = "lootTypes",
  rclootcouncil = "integration",
  predibs = "preDibs",
  dispute = "disputes",
  review = "disputes",
  historyReconciliation = "reconciliation",
  rcHistory = "reconciliation",
  independentRaid = "independentRaid",
  independent = "independentRaid",
}

local canViewOfficerData

local function moduleEnabled(moduleKey, dbOverride)
  return not moduleKey or not Dibs.OperationalPolicy or not Dibs.OperationalPolicy.GetModuleStatus
    or Dibs.OperationalPolicy.GetModuleStatus(moduleKey, dbOverride).enabled == true
end

local function hasSeasonWorkspace(dbOverride, access)
  if not access.routes.seasonalRoster or not moduleEnabled("seasonalRoster", dbOverride) then return false end
  local db = dbOverride or Dibs.GetDB()
  local store = db and db.seasonalRoster
  if not Dibs.SeasonalRoster or type(store) ~= "table"
    or store.schema ~= Dibs.SeasonalRoster.SCHEMA_VERSION then return false end
  local status = Dibs.GetPersistenceStatus and Dibs.GetPersistenceStatus()
  if status and status.readOnly then return false end
  local seasons = store.seasons
  return type(seasons) == "table" and next(seasons) ~= nil
end

local function getOfficerNavigationTree(dbOverride, access)
  local role = Dibs.OfficerUI.GetPresentationRole()
  if role ~= "gm" and role ~= "officer" then return {} end
  local developerEnabled = Dibs.DeveloperMode and Dibs.DeveloperMode.IsEnabled and Dibs.DeveloperMode.IsEnabled() == true
  local labels = Dibs.L or {}
  local tree = {}
  access = access or (Dibs.Wizard and Dibs.Wizard.GetNavigationAccess
    and Dibs.Wizard.GetNavigationAccess(nil, dbOverride)) or { routes = { wizard = true } }
  local seasonal = hasSeasonWorkspace(dbOverride, access)
  for _, entry in ipairs(OFFICER_NAV_TREE) do
    if ((entry.value ~= "developer" and entry.value ~= "debug") or developerEnabled)
      and access.routes[entry.value == "seasonCalendar" and "seasonalRoster" or entry.value] == true
      and not (seasonal and (entry.value == "seasons" or entry.value == "ranks"))
      and (entry.value == "seasonalRoster" or moduleEnabled(entry.module, dbOverride)) then
      table.insert(tree, { section = entry.section,
        text = seasonal and entry.value == "seasonalRoster" and (labels.UI_SEASON_WORKSPACE or "Seasons")
          or labels[entry.labelKey] or entry.text, value = entry.value })
    end
  end
  return tree
end

local function buildOfficerTree(entries)
  local sections, order = {}, {}
  local strings = Dibs.L or {}
  for _, entry in ipairs(entries or {}) do
    if not sections[entry.section] then
      local section = entry.section or ""
      local label = OFFICER_NAV_SECTION_LABELS[section]
      sections[section] = {
        text = label and (strings[label.key] or label.fallback) or section,
        value = "section_" .. string.lower(section:gsub("%s+", "_")),
        children = {},
      }
      table.insert(order, sections[section])
    end
    table.insert(sections[entry.section].children, { text = entry.text, value = entry.value })
  end
  return order
end

local function normalizeOfficerTab(tab)
  local route = tab
  if type(tab) == "string" then
    local separator = string.char(1)
    for segment in tab:gmatch("[^" .. separator .. "]+") do route = segment end
  end
  return OFFICER_TAB_ALIASES[route] or route
end

local function officerTreeSelectionValue(route, dbOverride, entries)
  entries = entries or getOfficerNavigationTree(dbOverride)
  local seasonal
  for _, entry in ipairs(entries) do
    if entry.value == route then
      local section = "section_" .. string.lower((entry.section or ""):gsub("%s+", "_"))
      return section .. string.char(1) .. entry.value
    end
    if entry.value == "seasonalRoster" then seasonal = entry end
  end
  if seasonal and (route == "ranks" or route == "seasons") then
    return "section_" .. string.lower(seasonal.section:gsub("%s+", "_")) .. string.char(1) .. seasonal.value
  end
  return route
end

local function officerRouteVisible(route, dbOverride, access)
  access = access or (Dibs.Wizard and Dibs.Wizard.GetNavigationAccess
    and Dibs.Wizard.GetNavigationAccess(nil, dbOverride)) or { routes = { wizard = true } }
  if not access.routes[route == "seasonCalendar" and "seasonalRoster" or route] then return false end
  if route == "developer" or route == "debug" then
    if Dibs.DeveloperMode and Dibs.DeveloperMode.IsEnabled then
      if Dibs.DeveloperMode.IsEnabled() == true then return true end
      if canViewOfficerData() then return true end
    end
    return false
  end
  local role = Dibs.OfficerUI.GetPresentationRole()
  if role ~= "gm" and role ~= "officer" then
    return route == "overview" or route == "reconciliation"
  end
  -- The visible navigation tree is rebuilt for display. Route validation only
  -- needs the selected static entry, so do not re-query every feature module
  -- whenever an Officer changes pages.
  for _, entry in ipairs(OFFICER_NAV_TREE) do
    if entry.value == route then
      return route == "seasonalRoster" or moduleEnabled(entry.module, dbOverride)
    end
  end
  return route == "overview" or route == "reconciliation"
end

function Dibs.OfficerUI.GetNavigationTree()
  return getOfficerNavigationTree()
end

function Dibs.OfficerUI.GetPresentationRole()
  if Dibs.DeveloperSandbox and Dibs.DeveloperSandbox.IsActive and Dibs.DeveloperSandbox.IsActive()
    and Dibs.DeveloperSandbox.GetStatus then
    local status = Dibs.DeveloperSandbox.GetStatus()
    if status.role == "guild_master" then return "gm" end
    if status.role == "officer" then return "officer" end
    return "player"
  end
  if Dibs.Permissions and type(Dibs.Permissions.GetGuildRole) == "function" then
    local ok, role = pcall(Dibs.Permissions.GetGuildRole, nil)
    if ok then return role end
  end
  return "player"
end

-- Officer views contain the guild-wide ledger, Pre-Dibs history and rank
-- diagnostics.  Keep the authorization check at the read boundary so a
-- normal player cannot bypass the UI by calling these Lua functions directly.
canViewOfficerData = function()
  local role = Dibs.OfficerUI.GetPresentationRole()
  return role == "gm" or role == "officer"
end

local function trimText(value)
  return tostring(value or ""):match("^%s*(.-)%s*$")
end

local REQUEST_STATUS_PRESENTATIONS = {
  ["Open"] = { label = "Open", nextAction = "Review request", explanation = "An Officer can review the request and its attached evidence." },
  ["Under review"] = { label = "Under review", nextAction = "Continue review", explanation = "An Officer is reviewing the request." },
  ["Need information"] = { label = "Need information", nextAction = "Reply to Officer", explanation = "The Officer requested more information before deciding." },
  pending = { label = "Pending", nextAction = "Wait for Officer confirmation", explanation = "The request is waiting for confirmation." },
  confirmed = { label = "Confirmed", nextAction = "Review before encounter", explanation = "The Pre-Dib is confirmed for the recorded item and difficulty." },
  fulfilled = { label = "Fulfilled", nextAction = "View history", explanation = "The request was fulfilled and remains available in history." },
  cancelled = { label = "Cancelled", nextAction = "View history", explanation = "The request was cancelled and cannot be reused." },
  invalidated = { label = "Unavailable", nextAction = "Contact an Officer", explanation = "This request is no longer available for the current workflow." },
  Resolved = { label = "Resolved", nextAction = "View resolution", explanation = "The Officer completed the review." },
  Rejected = { label = "Rejected", nextAction = "View resolution", explanation = "The Officer rejected the request with an audit reason." },
}

local function boundedPresentationText(value, limit)
  local text = trimText(value)
  local maximum = tonumber(limit) or 240
  if #text > maximum then return text:sub(1, maximum) end
  return text
end

local function requestStatusPresentation(status, unavailable)
  if unavailable == "SYNC_BEHIND" then
    return { label = "Syncing guild data", nextAction = "Try again shortly", explanation = "The request data is catching up. Try again shortly.", tone = "warning" }
  end
  if unavailable == "RECOVERY_PENDING" then
    return { label = "Recovery in progress", nextAction = "Try again later", explanation = "Guild Dibs is restoring shared request data.", tone = "warning" }
  end
  if unavailable then
    return { label = "Unavailable", nextAction = "Contact an Officer", explanation = "Request details are unavailable right now.", tone = "warning" }
  end
  local presentation = REQUEST_STATUS_PRESENTATIONS[status] or {
    label = tostring(status or "Unavailable"), nextAction = "Review status", explanation = "The request status is available for review.",
  }
  return { label = presentation.label, nextAction = presentation.nextAction, explanation = presentation.explanation, tone = "normal" }
end

local requestEvidencePresentation

local function requestPlayerPresentation(request)
  if request and request.privacyFiltered then return "" end
  return boundedPresentationText(request and request.player and request.player.name or request and request.playerName, 80)
end

local REQUEST_CATEGORY_PRESENTATIONS = {
  missing_debit = "Missing Dib",
  wrong_debit = "Incorrect removal",
  wrong_item_player = "Wrong player/item",
  wrong_recipient = "Wrong recipient",
  award_recipient_mismatch = "Award-recipient mismatch",
  predib_problem = "Pre-Dib problem",
  refund_request = "Refund request",
  history_problem = "History problem",
  general_dibs_question = "General Dibs question",
  other = "Other",
  duplicate = "Duplicate",
  eligibility = "Eligibility decision",
  integration = "Integration problem",
}

local REQUEST_CATEGORY_ALIASES = {
  missing_dibs = "missing_debit",
  incorrect_removal = "wrong_debit",
  wrong_item_or_player = "wrong_item_player",
  wrong_player_item = "wrong_item_player",
  pre_dib_problem = "predib_problem",
  general_question = "general_dibs_question",
}

local function requestCategoryPresentation(request)
  local raw = request and (request.category or request.categoryLabel)
  local key = string.lower(trimText(raw)):gsub("%s+", "_"):gsub("-", "_"):gsub("/", "_")
  key = REQUEST_CATEGORY_ALIASES[key] or key
  return REQUEST_CATEGORY_PRESENTATIONS[key] or "Other"
end

local function buildOfficerRequestRow(request)
  local evidence = request and request.evidence and request.evidence[1] or {}
  local status = requestStatusPresentation(request and request.status, request and (request.unavailable or request.status == "Unavailable"))
  local summary = requestEvidencePresentation(request, evidence)
  return {
    requestId = request and request.requestId,
    status = status,
    nextAction = status.nextAction,
    explanation = status.explanation,
    details = {
      player = summary.player,
      category = summary.issue,
      item = summary.item,
      note = summary.note,
      source = boundedPresentationText(evidence.source, 80),
      evidence = summary.evidence,
    },
  }
end

requestEvidencePresentation = function(request, evidence)
  evidence = evidence or {}
  local unavailable = type(evidence.unavailableFields) == "table" and #evidence.unavailableFields > 0
  local hasItem = trimText(evidence.item or evidence.itemID) ~= ""
  local hasSource = trimText(evidence.source) ~= ""
  return {
    player = requestPlayerPresentation(request),
    item = boundedPresentationText(evidence.item or evidence.itemID, 180),
    issue = requestCategoryPresentation(request),
    note = boundedPresentationText(request and request.note, 240),
    evidence = (unavailable or not hasItem or not hasSource) and "Evidence incomplete" or "Evidence available",
  }
end

---@param request table|nil Permission-filtered request record.
---@return table projection Transient support-ticket detail projection.
function Dibs.OfficerUI.BuildRequestDetailView(request)
  request = type(request) == "table" and request or {}
  local evidence = request.evidence and request.evidence[1] or {}
  local status = requestStatusPresentation(request.status, request.unavailable or request.status == "Unavailable")
  return {
    requestId = request.requestId,
    status = status,
    nextAction = status.nextAction,
    explanation = status.explanation,
    summary = requestEvidencePresentation(request, evidence),
  }
end

local function buildPreDibRow(request)
  local status = requestStatusPresentation(request and request.status)
  return {
    requestId = request and request.requestId,
    createdAt = request and tonumber(request.createdAt),
    status = status,
    nextAction = status.nextAction,
    explanation = status.explanation,
    details = {
      player = boundedPresentationText(request and request.playerName, 80),
      item = boundedPresentationText(request and (request.itemName or request.itemLink or request.itemID), 180),
      difficulty = boundedPresentationText(request and request.difficulty, 32),
      mode = boundedPresentationText(request and request.modeAtCreation, 32),
      delivery = boundedPresentationText(request and request.delivery and request.delivery.state, 32),
    },
  }
end

---@param scope string "officer" or "player".
---@param filter table|nil Permission-filtered request options.
---@return table rows Bounded request rows for the requested scope.
function Dibs.OfficerUI.BuildRequestView(scope, filter)
  filter = type(filter) == "table" and filter or {}
  if scope == "player" then
    return {}
  end
  if not canViewOfficerData() then
    return {}
  end
  local source, reason
  local sourceStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  if filter.kind == "predibs" then
    source = Dibs.PreDibs and Dibs.PreDibs.GetHistory and Dibs.PreDibs.GetHistory() or {}
  elseif Dibs.Disputes and Dibs.Disputes.ListForOfficer then
    source, reason = Dibs.Disputes.ListForOfficer(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil, filter)
  else
    source = {}
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "request-view-source", sourceStartedAt)
  end
  if reason then return {} end
  if filter.kind == "predibs" then
    if not Dibs.HistoryFilters or type(Dibs.HistoryFilters.FilterRecords) ~= "function" then
      return {}, "FILTER_UNAVAILABLE"
    end
    local filterStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local filtered, filterError = Dibs.HistoryFilters.FilterRecords(source or {}, filter, {
      queryFields = {
        "itemName", "itemLink", "itemID", "playerName", "source", "status",
        "verificationState", "difficulty", "modeAtCreation", "raidName",
        "instanceName", "bossName", "encounterName",
      },
      fieldMap = {
        item = { "itemName", "itemLink", "itemID" },
        playerName = { "playerName" },
        raid = { "raidName", "instanceName" },
        boss = { "bossName", "encounterName" },
        status = { "status", "verificationState" },
        source = { "source" },
      },
      timestampFields = { "createdAt", "timestamp" },
      identityFields = { "requestId" },
    })
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "request-view-filter", filterStartedAt)
    end
    if not filtered then return {}, filterError end
    source = filtered
  end
  local projectionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local rows, limit = {}, math.max(1, math.min(50, tonumber(filter.limit) or 25))
  for _, request in ipairs(source or {}) do
    if #rows >= limit then break end
    if filter.kind == "predibs" then
      table.insert(rows, buildPreDibRow(request))
    else
      table.insert(rows, buildOfficerRequestRow(request))
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "request-view-row-projection", projectionStartedAt)
  end
  return rows
end

local ELIGIBILITY_CATEGORY_DEFINITIONS = {
  { key = "curio", label = "Curio", family = "TOKEN", recommended = "allow", reasonCode = "CURIO_POLICY", reason = "Curio progress follows the active protected-loot policy." },
  { key = "tier_set", label = "Tier Set", family = "TOKEN_SET", recommended = "allow", reasonCode = "TIER_SET_POLICY", reason = "Tier Set progress follows the class-token policy." },
  { key = "token", label = "Token", family = "TOKEN", recommended = "allow", reasonCode = "TOKEN_POLICY", reason = "Recognized progression tokens are eligible for the current round." },
  { key = "mount", label = "Mount", family = "MOUNTS", recommended = "block", reasonCode = "NON_PROGRESSION_FAMILY", reason = "Mounts are not a protected progression family in the Recommended preset." },
  { key = "pet", label = "Pet", family = "PETS", recommended = "block", reasonCode = "NON_PROGRESSION_FAMILY", reason = "Pets are not a protected progression family in the Recommended preset." },
  { key = "cosmetic", label = "Cosmetic", family = "COSMETIC", recommended = "block", reasonCode = "COSMETIC_PERSONAL", reason = "Cosmetic items do not use Dibs eligibility." },
  { key = "catalyst", label = "Catalyst", family = "CATALYST", recommended = "block", reasonCode = "CATALYST_PERSONAL", reason = "Catalyst progress is personal and cannot use Dibs." },
}

local function copyProjection(value)
  if Dibs.DeepCopy then return Dibs.DeepCopy(value) end
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = copyProjection(item) end
  return result
end

---@param seasonId string|number|nil Season scope.
---@param options table|nil Expansion and unsaved draft options.
---@return table projection Recommended-first eligibility presentation.
---@doc.id loot.eligibility
---@doc.category governance
---@doc.since 0.6.5
---@doc.audience player,officer,gm
---@doc.scope guild-season
---@doc.audit false
---@doc.help-key UI_HELP_LOOT_ELIGIBILITY
---@doc.label-key DOC_LOOT_ELIGIBILITY_LABEL
function Dibs.OfficerUI.GetEligibilityProjection(seasonId, options)
  options = type(options) == "table" and options or {}
  if not canViewOfficerData() then return { hidden = true, categories = {}, byFamily = {} } end
  local projection = {
    preset = { key = "recommended", label = "Recommended", description = "Common progression loot first; personal and collection items stay blocked." },
    customize = { visible = true, label = "Customize" },
    advanced = { expanded = options.expanded == true },
    seasonId = seasonId,
    categories = {},
    byFamily = {},
    unsaved = type(options.draft) == "table" and next(options.draft) ~= nil or false,
  }
  for _, definition in ipairs(ELIGIBILITY_CATEGORY_DEFINITIONS) do
    local category = {
      key = definition.key, label = definition.label, semanticFamily = definition.family,
      state = definition.recommended, reasonCode = definition.reasonCode, reason = definition.reason,
      editable = definition.family == "TOKEN" or definition.family == "TOKEN_SET",
      customizable = definition.family ~= "CATALYST",
      currentState = { enabled = definition.recommended == "allow", source = "recommended" },
    }
    if (definition.family == "TOKEN" or definition.family == "TOKEN_SET") and Dibs.CharacterEligibility and Dibs.CharacterEligibility.GetPolicy then
      local policy = Dibs.CharacterEligibility.GetPolicy(seasonId, definition.family, options.db)
      category.currentState = copyProjection(policy or category.currentState)
      local draft = options.draft and options.draft[definition.family]
      if type(draft) == "table" then
        for key, value in pairs(draft) do category.currentState[key] = copyProjection(value) end
      end
      if category.currentState.enabled == false then category.state = "block" end
      projection.byFamily[definition.family] = category
    end
    if projection.advanced.expanded then
      category.advanced = { semanticCategory = definition.label, reason = definition.reason, currentState = copyProjection(category.currentState) }
    end
    table.insert(projection.categories, category)
  end
  return projection
end

local function emptyOfficerPage(view, query)
  local selectedView = view == "actions" and "actions" or (view == "predibs" and "predibs" or "players")
  local title = selectedView == "actions" and "Actions"
    or (selectedView == "predibs" and "Pre-Dibs" or "Players")
  return {
    title = title,
    lines = { "Officer access required." },
    page = 1,
    totalPages = 1,
    totalCount = 0,
    query = string.lower(tostring(query or "")),
    hiddenCount = 0,
  }
end

local HAS_DROPDOWN = type(_G.UIDropDownMenu_Initialize) == "function"
  and type(_G.UIDropDownMenu_CreateInfo) == "function"
  and type(_G.UIDropDownMenu_AddButton) == "function"
  and type(_G.UIDropDownMenu_SetText) == "function"

local function sortedLabels(values)
  local entries = {}
  for key, label in pairs(values or {}) do
    table.insert(entries, { key = key, label = label })
  end
  table.sort(entries, function(a, b) return tostring(a.label) < tostring(b.label) end)
  local result = {}
  for _, entry in ipairs(entries) do result[entry.key] = entry.label end
  return result
end

local function disputeStatusText(request)
  if not request then return "" end
  return tostring(request.status or "Open") .. " | " .. tostring(request.categoryLabel or request.category or "Other")
end

local function setControlText(control, text)
  if not control then
    return
  end
  control._dibsText = tostring(text or "")
  if control.SetText then
    control:SetText(control._dibsText)
  end
end

function Dibs.OfficerUI.RenderSeasonPublishedPolicy(shell, parent, frame, season)
  local ui, labels, guildKey = Dibs.AceGUI, Dibs.L or {}, Dibs.GetGuildKey()
  if frame.seasonalRosterPublishedPolicySeasonId ~= season.seasonId
    or frame.seasonalRosterPublishedPolicyGuildKey ~= guildKey then
    frame.seasonalRosterPublishedPolicySeasonId, frame.seasonalRosterPublishedPolicyRevision = season.seasonId, season.revision
    frame.seasonalRosterPublishedPolicyGuildKey = guildKey
    frame.seasonalRosterPublishedRules = season.raidRules or ""
    frame.seasonalRosterPublishedPromotionPolicy = season.promotionPolicy or ""
    frame.seasonalRosterPolicyReason = nil
  end
  frame.seasonalRosterPublishedSections = frame.seasonalRosterPublishedSections or {}
  local revision = frame.seasonalRosterPublishedPolicyRevision
  if revision ~= season.revision then
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_LOCAL_REVISION_CONFLICT, true)
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_RELOAD_CONFIGURATION, function()
      frame.seasonalRosterPublishedPolicySeasonId = nil; frame:Refresh()
    end, 300)
  end
  local policyParent = Dibs.OfficerUI.RenderSeasonDisclosure(shell, parent, frame,
    frame.seasonalRosterPublishedSections, "rules", labels.SEASONAL_ROSTER_RULES,
    string.format(labels.SEASONAL_ROSTER_PUBLISHED_REVISION, season.rulesRevision or 1))
  if not policyParent then return end
  ui.AddLabel(shell, policyParent, labels.SEASONAL_ROSTER_POLICY_LOCAL_HELP, true)
  -- Keep the reason beside Publish: the shared page reason is out of view on long pages.
  local policyReason = ui.AddEditBox(shell, policyParent,
    labels.SEASONAL_ROSTER_POLICY_REASON or "Reason for publishing rules *", function(value)
      frame.seasonalRosterPolicyReason = value or ""
    end, 420)
  setControlText(policyReason, frame.seasonalRosterPolicyReason or "")
  ui.AddButton(shell, policyParent, labels.SEASONAL_ROSTER_PUBLISH_POLICY, function()
    if not guildKey or Dibs.GetGuildKey() ~= guildKey then
      frame.seasonalRosterMessage = Dibs.OfficerUI.SeasonalText("GUILD_CONTEXT_CHANGED")
      frame.seasonalRosterPolicyMessage = frame.seasonalRosterMessage; frame:Refresh(); return
    end
    local reason = frame.seasonalRosterPolicyReason
    if type(reason) ~= "string" or reason:match("^%s*$") then reason = frame.seasonalRosterChangeReason or "" end
    local result = Dibs.SeasonalRoster.PublishSeasonPolicy(season.seasonId, {
      raidRules = frame.seasonalRosterPublishedRules or "",
      promotionPolicy = frame.seasonalRosterPublishedPromotionPolicy or "",
    }, revision, Dibs.NewId("season-policy"), reason, nil)
    frame.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_POLICY_PUBLISHED
      or (labels.SEASONAL_ROSTER_POLICY_PUBLISH_FAILED or "Rules not published: ")
        .. Dibs.OfficerUI.SeasonalText(result.code)
    frame.seasonalRosterPolicyMessage = frame.seasonalRosterMessage
    frame.seasonalRosterPolicyMessageKey = guildKey .. "|" .. tostring(season.seasonId)
    if result.ok then
      frame.seasonalRosterPublishedPolicySeasonId, frame.seasonalRosterPolicyReason = nil, nil
    else
      frame.seasonalRosterPublishedSections.sections.rules = true
    end
    frame:Refresh()
  end, 300)
  if frame.seasonalRosterPolicyMessage
    and frame.seasonalRosterPolicyMessageKey == tostring(guildKey) .. "|" .. tostring(season.seasonId) then
    ui.AddLabel(shell, policyParent, frame.seasonalRosterPolicyMessage, true)
  end
  local rules = ui.AddRichTextEditor(shell, policyParent, labels.SEASONAL_ROSTER_RULES,
    frame.seasonalRosterPublishedRules, function(value) frame.seasonalRosterPublishedRules = value or "" end,
    680, 180, 8000)
  setControlText(rules, frame.seasonalRosterPublishedRules)
  local promotion = ui.AddRichTextEditor(shell, policyParent, labels.SEASONAL_ROSTER_CORE_POLICY,
    frame.seasonalRosterPublishedPromotionPolicy,
    function(value) frame.seasonalRosterPublishedPromotionPolicy = value or "" end, 680, 120, 4000)
  setControlText(promotion, frame.seasonalRosterPublishedPromotionPolicy)
  Dibs.OfficerUI.RenderSeasonPolicyDraft(shell, policyParent, frame, season)
end

local function formatSeasonTime(value)
  return tonumber(value) and date("%Y-%m-%d %H:%M", tonumber(value)) or "—"
end

local function seasonTimingSummary(timing)
  local labels = Dibs.L or {}
  timing = timing or {}
  return string.format(labels.SEASONAL_ROSTER_TIMING_SUMMARY or "Season %s → %s · Registration %s → %s · %d raid nights",
    formatSeasonTime(timing.startAt), formatSeasonTime(timing.endAt),
    formatSeasonTime(timing.registrationStartAt), formatSeasonTime(timing.registrationEndAt),
    #(timing.raidSchedule or {}))
end

-- Shared GM/Officer draft: saved and synchronized on the OFFICER channel only;
-- publishing still goes through the confirmed rules/timing paths.
function Dibs.OfficerUI.RenderSeasonPolicyDraft(shell, parent, frame, season)
  local ui, labels, service = Dibs.AceGUI, Dibs.L or {}, Dibs.SeasonalRoster
  if not service or not service.GetPolicyDraft then return end
  ui.AddHeader(shell, parent, labels.SEASONAL_ROSTER_DRAFT_TITLE or "Shared draft (GM/Officers)")
  ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_DRAFT_HELP, true)
  local state = frame.seasonPolicyDraft
  if not state or state.seasonId ~= season.seasonId then
    state = { seasonId = season.seasonId, reason = "" }
    frame.seasonPolicyDraft = state
  end
  local drafts, failure = service.GetPolicyDraft(season.seasonId)
  if not drafts then ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText(failure), true); return end
  local current = drafts.current
  local open = current and current.status == "OPEN" and current or nil
  if state.confirmationDraft and (not open or open.draftRevision ~= state.confirmationDraft
    or state.confirmationRevision ~= season.revision) then
    state.confirmation, state.confirmationDraft = nil, nil
  end
  if current then
    ui.AddLabel(shell, parent, string.format(labels.SEASONAL_ROSTER_DRAFT_STATUS
      or "Draft revision %d · %s · %s · %s", current.draftRevision,
      Dibs.OfficerUI.SeasonalText("DRAFT_" .. tostring(current.status)), tostring(current.updatedBy),
      formatSeasonTime(current.updatedAt)), true)
    if current.reason then ui.AddLabel(shell, parent, tostring(current.reason), true) end
    if open and open.baseSeasonRevision ~= season.revision then
      ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_DRAFT_BASE_CHANGED, true)
    end
  else
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_DRAFT_NONE or "No shared draft.", true)
  end
  if #(drafts.conflicts or {}) > 0 then
    ui.AddLabel(shell, parent, string.format(labels.SEASONAL_ROSTER_DRAFT_CONFLICTS
      or "%d concurrent draft version(s) were kept aside.", #drafts.conflicts), true)
  end
  local timingState = frame.seasonTiming
  local seasonStatus = (season.lifecycle or {}).seasonStatus
  local timingEditable = timingState and timingState.id == season.seasonId and (seasonStatus == "REGISTRATION_OPEN"
    or seasonStatus == "REVIEW" or seasonStatus == "READY")
  if timingEditable then
    ui.AddCheckBox(shell, parent, labels.SEASONAL_ROSTER_DRAFT_INCLUDE_TIMING or "Include dates and raid nights",
      state.includeTiming == true, function(value) state.includeTiming = value == true end, 360)
  end
  local function finish(result, success)
    frame.seasonalRosterMessage = result.ok and success or Dibs.OfficerUI.SeasonalText(result.code)
    if result.code == "DRAFT_STALE" then
      frame.seasonalRosterMessage = labels.SEASONAL_ROSTER_DRAFT_STALE or frame.seasonalRosterMessage
    end
    state.message = frame.seasonalRosterMessage
    frame:Refresh()
  end
  ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_DRAFT_SAVE or "Save editors as shared draft", function()
    local content = { raidRules = frame.seasonalRosterPublishedRules or "",
      promotionPolicy = frame.seasonalRosterPublishedPromotionPolicy or "" }
    if timingEditable and state.includeTiming then
      local timing, timingFailure = readSeasonTimingInput(timingState)
      if not timing then frame.seasonalRosterMessage = timingFailure; state.message = timingFailure; frame:Refresh(); return end
      content.timing = timing
    end
    finish(service.SavePolicyDraft(season.seasonId, content, current and current.draftRevision or 0),
      labels.SEASONAL_ROSTER_POLICY_DRAFT_SAVED or "Shared draft saved.")
  end, 300)
  if open then
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_DRAFT_LOAD or "Load draft into editors", function()
      frame.seasonalRosterPublishedRules = open.content.raidRules or ""
      frame.seasonalRosterPublishedPromotionPolicy = open.content.promotionPolicy or ""
      if open.content.timing and timingEditable then
        populateSeasonTimingState(timingState, open.content.timing)
        if timingState.onDraftChanged then timingState.onDraftChanged() end
      end
      state.message = labels.SEASONAL_ROSTER_DRAFT_LOADED or "Draft loaded into the local editors."
      frame:Refresh()
    end, 300)
    local reason = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_POLICY_DRAFT_REASON
      or "Reason to publish or discard the draft *", function(value)
        state.reason, state.confirmation = value or "", nil
      end, 420)
    setControlText(reason, state.reason or "")
    if state.confirmation then
      ui.AddLabel(shell, parent, state.previewText or "", true)
    end
    ui.AddButton(shell, parent, state.confirmation and (labels.SEASONAL_ROSTER_DRAFT_CONFIRM_PUBLISH
      or "Confirm draft publication") or (labels.SEASONAL_ROSTER_DRAFT_REVIEW_PUBLISH or "Review draft publication"),
      function()
        if not state.confirmation then
          local preview = service.PreviewPolicyDraftPublish(season.seasonId, open.draftRevision, season.revision,
            state.reason)
          if not preview.ok then finish(preview); return end
          state.confirmation, state.confirmationDraft = preview.value.confirmation, open.draftRevision
          state.confirmationRevision = season.revision
          local parts = {}
          if preview.value.changes.rules then parts[#parts + 1] = labels.SEASONAL_ROSTER_RULES or "rules" end
          if preview.value.changes.timing then parts[#parts + 1] = labels.SEASONAL_ROSTER_TIMING_TITLE or "dates" end
          state.previewText = string.format(labels.SEASONAL_ROSTER_DRAFT_PREVIEW
            or "Publishing creates a new season revision (%s). Status after publication: %s.",
            table.concat(parts, ", "),
            Dibs.OfficerUI.SeasonalText(preview.value.registrationStatus or season.registrationState))
          frame:Refresh(); return
        end
        local result = service.PublishPolicyDraft(season.seasonId, open.draftRevision, season.revision,
          Dibs.NewId("season-draft"), state.reason, nil, state.confirmation)
        state.confirmation, state.confirmationDraft = nil, nil
        if result.ok then
          frame.seasonalRosterPublishedPolicySeasonId, frame.seasonTiming = nil, nil
          state.reason = ""
        end
        finish(result, labels.SEASONAL_ROSTER_DRAFT_PUBLISHED or "Draft published as a new season revision.")
      end, 300)
    ui.AddButton(shell, parent, labels.SEASONAL_ROSTER_DRAFT_DISCARD or "Discard draft", function()
      local result = service.DiscardPolicyDraft(season.seasonId, open.draftRevision, state.reason)
      if result.ok then state.reason, state.confirmation = "", nil end
      finish(result, labels.SEASONAL_ROSTER_DRAFT_DISCARDED or "Draft discarded.")
    end, 300)
  end
  if state.message then ui.AddLabel(shell, parent, state.message, true) end
  local history = service.GetPolicyDraftHistory(season.seasonId) or {}
  if #history > 0 then
    local rows = {}
    for index = #history, math.max(1, #history - 9), -1 do
      local record = history[index]
      rows[#rows + 1] = { tostring(record.draftRevision), Dibs.OfficerUI.SeasonalText("DRAFT_" .. tostring(record.status)),
        tostring(record.updatedBy), formatSeasonTime(record.updatedAt), tostring(record.reason or "") }
    end
    ui.AddTable(shell, parent, { { title = labels.SEASONAL_ROSTER_REVISION_HISTORY or "Revision", width = 70 },
      { title = labels.SEASONAL_ROSTER_HISTORY_ACTION or "Status", width = 110 },
      { title = labels.SEASONAL_ROSTER_HISTORY_ACTOR or "Officer", width = 150 },
      { title = labels.SEASONAL_ROSTER_HISTORY_DATE or "Date", width = 120 },
      { title = labels.SEASONAL_ROSTER_REVIEW_REASON or "Reason", width = 200 } }, rows,
      math.min(220, math.max(72, #rows * 22)), nil, { fluidColumns = true, widthHint = 680, shrinkToFit = true })
  end
end

-- Revision detail and restore: restoring publishes the selected content as a
-- new revision; history entries are never edited.
function Dibs.OfficerUI.RenderSeasonRevisionDetail(shell, parent, frame, season)
  local ui, labels, service = Dibs.AceGUI, Dibs.L or {}, Dibs.SeasonalRoster
  if not service or not service.GetSeasonRevisionDetail then return end
  local selectedRevision = frame.seasonRevisionSelected
  if not selectedRevision or frame.seasonRevisionSelectedSeasonId ~= season.seasonId then
    ui.AddLabel(shell, parent, labels.SEASONAL_ROSTER_REVISION_SELECT_HELP
      or "Select a revision to view its content and compare it with the current revision.", true)
    return
  end
  local detail, failure = service.GetSeasonRevisionDetail(season.seasonId, selectedRevision)
  if not detail then ui.AddLabel(shell, parent, Dibs.OfficerUI.SeasonalText(failure), true); return end
  ui.AddHeader(shell, parent, string.format(labels.SEASONAL_ROSTER_REVISION_DETAIL or "Revision %d — %s",
    detail.revision, detail.action))
  ui.AddLabel(shell, parent, string.format(labels.SEASONAL_ROSTER_REVISION_BY
    or "Changed by %s on %s. Reason: %s", detail.updatedBy, formatSeasonTime(detail.updatedAt), detail.reason), true)
  local differences = {}
  if detail.changes.raidRules then differences[#differences + 1] = labels.SEASONAL_ROSTER_RULES or "rules" end
  if detail.changes.promotionPolicy then differences[#differences + 1] = labels.SEASONAL_ROSTER_CORE_POLICY or "Core" end
  if detail.changes.timing then differences[#differences + 1] = labels.SEASONAL_ROSTER_TIMING_TITLE or "dates" end
  ui.AddLabel(shell, parent, #differences == 0
    and (labels.SEASONAL_ROSTER_REVISION_SAME or "Identical to the current revision.")
    or string.format(labels.SEASONAL_ROSTER_REVISION_DIFFERS or "Differs from the current revision: %s",
      table.concat(differences, ", ")), true)
  ui.AddRichTextViewer(shell, parent, labels.SEASONAL_ROSTER_RULES or "Season raid rules",
    detail.raidRules, 680, 140, 8000)
  ui.AddRichTextViewer(shell, parent, labels.SEASONAL_ROSTER_CORE_POLICY or "Guild promotion criteria",
    detail.promotionPolicy or "", 680, 100, 4000)
  ui.AddLabel(shell, parent, seasonTimingSummary(detail.timing), true)
  if (season.lifecycle or {}).readOnly or detail.revision == detail.currentRevision then return end
  local state = frame.seasonRevisionRestore
  if not state or state.seasonId ~= season.seasonId or state.source ~= detail.revision then
    state = { seasonId = season.seasonId, source = detail.revision,
      reason = string.format(labels.SEASONAL_ROSTER_RESTORE_REASON_DEFAULT or "Restore revision %d: ", detail.revision) }
    frame.seasonRevisionRestore = state
  end
  if state.confirmation and state.revision ~= season.revision then state.confirmation, state.scope = nil, nil end
  local reason = ui.AddEditBox(shell, parent, labels.SEASONAL_ROSTER_RESTORE_REASON or "Reason for restoring *",
    function(value) state.reason, state.confirmation, state.scope = value or "", nil, nil end, 420)
  setControlText(reason, state.reason or "")
  if state.confirmation then ui.AddLabel(shell, parent, state.previewText or "", true) end
  local function restoreButton(scope, label, confirmLabel)
    ui.AddButton(shell, parent, state.confirmation and state.scope == scope and confirmLabel or label, function()
      if state.confirmation and state.scope == scope then
        local result = service.RestoreSeasonRevision(season.seasonId, detail.revision, scope, state.revision,
          Dibs.NewId("season-restore"), state.reason, nil, state.confirmation)
        frame.seasonalRosterMessage = result.ok and (labels.SEASONAL_ROSTER_RESTORED or "Revision restored as a new revision.")
          or Dibs.OfficerUI.SeasonalText(result.code)
        frame.seasonRevisionRestore = nil
        if result.ok then frame.seasonalRosterPublishedPolicySeasonId, frame.seasonTiming = nil, nil end
        state.message = frame.seasonalRosterMessage
        frame:Refresh(); return
      end
      local preview = service.PreviewSeasonRevisionRestore(season.seasonId, detail.revision, scope, season.revision,
        state.reason)
      if not preview.ok then
        state.confirmation, state.scope = nil, nil
        state.message = Dibs.OfficerUI.SeasonalText(preview.code)
      else
        state.confirmation, state.scope, state.revision = preview.value.confirmation, scope, season.revision
        state.previewText = string.format(labels.SEASONAL_ROSTER_RESTORE_PREVIEW
          or "Restoring creates revision %d. Status after restore: %s.", season.revision + 1,
          Dibs.OfficerUI.SeasonalText(preview.value.registrationStatus or season.registrationState))
        state.message = nil
      end
      frame:Refresh()
    end, 300)
  end
  if detail.changes.raidRules or detail.changes.promotionPolicy then
    restoreButton("RULES", labels.SEASONAL_ROSTER_RESTORE_RULES or "Review restore of rules and Core",
      labels.SEASONAL_ROSTER_CONFIRM_RESTORE_RULES or "Confirm restore of rules and Core")
  end
  if detail.changes.timing then
    restoreButton("TIMING", labels.SEASONAL_ROSTER_RESTORE_TIMING or "Review restore of dates and raid nights",
      labels.SEASONAL_ROSTER_CONFIRM_RESTORE_TIMING or "Confirm restore of dates and raid nights")
  end
  if state.message then ui.AddLabel(shell, parent, state.message, true) end
end

local function focusControlAtEnd(control)
  local target = control and (control.editbox or control.frame)
  if not target then return false end
  if type(target.SetFocus) == "function" then pcall(target.SetFocus, target) end
  if type(target.SetCursorPosition) == "function" then
    pcall(target.SetCursorPosition, target, #(control._dibsText or ""))
  end
  return true
end

local function getControlText(control)
  if not control then
    return ""
  end
  if control.GetText then
    local ok, value = pcall(control.GetText, control)
    if ok then
      return tostring(value or "")
    end
  end
  return tostring(control._dibsText or "")
end

local function setDropdownText(control, text)
  if control and HAS_DROPDOWN and _G.UIDropDownMenu_SetText then
    _G.UIDropDownMenu_SetText(control, tostring(text or ""))
  elseif control and control.SetText then
    control:SetText(tostring(text or ""))
  end
end

local function setControlsVisible(controls, visible)
  for _, control in ipairs(controls or {}) do
    if control then
      if visible and control.Show then
        control:Show()
      elseif not visible and control.Hide then
        control:Hide()
      end
    end
  end
end

local function formatHistoryDate(timestamp, fallback)
  local value = tonumber(timestamp)
  if type(date) == "function" and value and value > 0 then
    local ok, formatted = pcall(date, "%Y-%m-%d %H:%M:%S", value)
    if ok and formatted then
      return tostring(formatted)
    end
  end
  local text = trimText(fallback)
  if text ~= "" and not text:match("^0[%s:/%-]*0?$") then return text end
  return "Unknown date"
end

local HISTORY_REVIEW_LABELS = {
  HISTORY_FINAL_STATUS_INFERRED = "Final status inferred from RC history",
  HISTORY_FINAL_STATUS_UNKNOWN = "Final status missing",
  HISTORY_RESPONSE_IDENTITY_AMBIGUOUS = "Response identity needs review",
  HISTORY_IDENTITY_REQUIRED = "Stable history identity missing",
  HISTORY_UNSUPPORTED = "Item or winner is missing",
  HISTORY_NON_FINAL = "Award is not finalized",
  HISTORY_ALREADY_ACCOUNTED = "Already transferred",
  HISTORY_REJECTED_BY_OFFICER = "Rejected by Officer",
  NON_DIB_RESPONSE = "Response is not a DIB alias",
}

local function historyReviewLabel(candidate)
  local sourceReason = trimText(candidate and candidate.awardReason)
  if sourceReason ~= "" then return sourceReason end
  local code = tostring(candidate and candidate.reasonCode or "ready")
  return HISTORY_REVIEW_LABELS[code] or code
end

local function configureDropdown(control, width, initializer)
  if not control or not HAS_DROPDOWN then
    return false
  end
  if _G.UIDropDownMenu_SetWidth then
    _G.UIDropDownMenu_SetWidth(control, width or 120)
  end
  if _G.UIDropDownMenu_JustifyText then
    _G.UIDropDownMenu_JustifyText(control, "LEFT")
  end
  _G.UIDropDownMenu_Initialize(control, initializer)
  return true
end

local function getSeasonList(dbOverride)
  -- Seasons.List already returns seasons in createdAt order.
  return Dibs.Seasons and Dibs.Seasons.List and Dibs.Seasons.List(false, dbOverride) or {}
end

local function findSeasonById(seasonId, dbOverride)
  return Dibs.Seasons and Dibs.Seasons.GetById and Dibs.Seasons.GetById(seasonId, dbOverride) or nil
end

local function getSelectedSeason(frame, dbOverride)
  local selected = frame and frame.selectedSeasonId or nil
  local season = selected and findSeasonById(selected, dbOverride) or nil
  if season and not season.isArchived then
    return season
  end
  return Dibs.Seasons and Dibs.Seasons.GetCurrent and Dibs.Seasons.GetCurrent(dbOverride) or nil
end

local function getGuildRankNames()
  local names = {}

  if type(_G.GuildControlGetNumRanks) == "function" and type(_G.GuildControlGetRankName) == "function" then
    local okCount, rankCount = pcall(_G.GuildControlGetNumRanks)
    if okCount and tonumber(rankCount) then
      for i = 1, tonumber(rankCount) do
        local okName, rankName = pcall(_G.GuildControlGetRankName, i)
        if okName and rankName and rankName ~= "" then
          names[i - 1] = tostring(rankName)
        end
      end
    end
  end

  if next(names) == nil and Dibs.Identity and Dibs.Identity.GetRosterSnapshot then
    for _, member in ipairs(Dibs.Identity.GetRosterSnapshot() or {}) do
      local idx = tonumber(member.rankIndex)
      if idx and member.rankName and names[idx] == nil then names[idx] = member.rankName end
    end
  end
  if next(names) == nil and type(_G.GetNumGuildMembers) == "function" and type(_G.GetGuildRosterInfo) == "function" then
    local memberCount = _G.GetNumGuildMembers()
    local count = tonumber(memberCount) or 0
    for i = 1, count do
      local _, rankName, rankIndex = _G.GetGuildRosterInfo(i)
      local idx = tonumber(rankIndex)
      if idx ~= nil and rankName and rankName ~= "" and names[idx] == nil then
        names[idx] = tostring(rankName)
      end
    end
  end

  for idx, fallback in pairs(RANK_LABELS) do
    if names[idx] == nil then
      names[idx] = fallback
    end
  end

  return names
end

local currentGuildMemberNamesCache
local currentGuildMemberNamesGeneration
local currentGuildMemberNamesCacheReady = false

local function getCurrentGuildMemberNames()
  if type(_G.GetNumGuildMembers) ~= "function" or type(_G.GetGuildRosterInfo) ~= "function" then
    return nil
  end

  local identity = Dibs.Identity
  local getRoster = identity and (identity.GetRosterSnapshot or identity.GetRosterMembers)
  if type(getRoster) == "function"
    and type(identity.GetInvalidationGeneration) == "function"
  then
    local generation = identity.GetInvalidationGeneration()
    if currentGuildMemberNamesCacheReady and currentGuildMemberNamesGeneration == generation then
      return currentGuildMemberNamesCache
    end
    local ok, roster = pcall(getRoster)
    if ok and type(roster) == "table" then
      local memberNames = {}
      for _, member in ipairs(roster) do
        local name = member.displayName
        if type(name) == "string" and name ~= "" then
          local fullName = string.lower(name)
          memberNames[fullName] = name
          local shortName = fullName:match("^([^-]+)")
          if shortName then memberNames[shortName] = name end
        end
      end
      currentGuildMemberNamesCache = next(memberNames) and memberNames or nil
      currentGuildMemberNamesGeneration = generation
      currentGuildMemberNamesCacheReady = true
      return currentGuildMemberNamesCache
    end
  end

  local memberNames = {}
  local memberCount = _G.GetNumGuildMembers()
  local count = tonumber(memberCount) or 0
  for index = 1, count do
    local name = _G.GetGuildRosterInfo(index)
    if name and name ~= "" then
      local fullName = string.lower(tostring(name))
      memberNames[fullName] = tostring(name)
      local shortName = fullName:match("^([^-]+)")
      if shortName then
        memberNames[shortName] = tostring(name)
      end
    end
  end

  return next(memberNames) and memberNames or nil
end

local function getCurrentGuildMemberName(memberNames, playerName)
  if not memberNames then
    return tostring(playerName or "Unknown")
  end
  local fullName = string.lower(tostring(playerName or ""))
  local shortName = fullName:match("^([^-]+)")
  return memberNames[fullName] or (shortName ~= nil and memberNames[shortName]) or nil
end

local function classColorCode(classFileName)
  local colors = _G.RAID_CLASS_COLORS
  local color = colors and classFileName and colors[classFileName]
  return color and color.colorStr or "ffffffff"
end

local function buildGuildMemberChoices(query, selectedName)
  local roster = getCurrentGuildMemberNames() or {}
  local unique = {}
  for _, name in pairs(roster) do
    if name and name ~= "" then unique[tostring(name)] = true end
  end

  local needle = string.lower(trimText(query))
  local values = {}
  local count = 0
  for name in pairs(unique) do
    local matches = needle == "" or string.find(string.lower(name), needle, 1, true) ~= nil
    if matches or (selectedName and string.lower(name) == string.lower(tostring(selectedName))) then
      values[name] = name
      count = count + 1
    end
  end
  return sortedLabels(values), count
end

local function normalizeCandidateText(value)
  return string.lower(trimText(value))
end

local function itemCandidateContext(request, evidence)
  local attached = request and request.attachedContext or {}
  local current = Dibs.EncounterJournal and Dibs.EncounterJournal.GetCurrentLootContext
    and Dibs.EncounterJournal.GetCurrentLootContext() or {}
  return {
    explicitInstanceID = tonumber(attached.instanceID or attached.raidID or attached.dungeonID or evidence and evidence.instanceID),
    expansionID = attached.expansionID or evidence and evidence.expansionID,
    seasonID = attached.seasonID or evidence and evidence.seasonID,
    instanceID = tonumber(attached.instanceID or attached.raidID or attached.dungeonID or evidence and evidence.instanceID),
    instanceName = attached.instanceName or attached.raidName or attached.dungeonName or evidence and evidence.instanceName
      or nil,
    encounterID = tonumber(attached.encounterID or evidence and evidence.encounterID or current.encounterID),
    encounterName = attached.encounterName or attached.bossName or evidence and evidence.encounterName
      or current.encounterName,
  }
end

local function getCurrentExpansionID()
  if type(_G.GetExpansionLevel) == "function" then
    local ok, level = pcall(_G.GetExpansionLevel)
    if ok and tonumber(level) then return tonumber(level) end
  end
  return nil
end

local function expansionLabel(expansionID)
  local key = tonumber(expansionID)
  local label = key and _G["EXPANSION_NAME" .. tostring(key)] or nil
  return type(label) == "string" and label ~= "" and label or (key and ("Expansion " .. tostring(key)) or "Unknown expansion")
end

local function filterValue(value)
  local text = trimText(value)
  return text ~= "" and text or nil
end

local function addFilterChoice(values, key, label)
  if key ~= nil and tostring(key) ~= "" then values[tostring(key)] = tostring(label or key) end
end

local function buildAdventureGuideFilterChoices(catalog, state)
  local expansions, seasons, raids, bosses = { [""] = "All expansions" }, { [""] = "All seasons" }, { [""] = "All raids" }, { [""] = "All bosses" }
  local expansionSet, seasonSet, raidSet, bossSet = {}, {}, {}, {}
  for _, item in ipairs(catalog or {}) do
    local expansionID = item.expansionID and tostring(item.expansionID) or nil
    if expansionID and not expansionSet[expansionID] then
      expansionSet[expansionID] = true
      addFilterChoice(expansions, expansionID, expansionLabel(expansionID))
    end
  end
  local selectedExpansion = filterValue(state and state.expansionID)
  local selectedSeason = filterValue(state and state.seasonID)
  for _, item in ipairs(catalog or {}) do
    if not selectedExpansion or tostring(item.expansionID) == selectedExpansion then
      local seasonID = item.seasonID and tostring(item.seasonID) or nil
      if seasonID and not seasonSet[seasonID] then
        seasonSet[seasonID] = true
        addFilterChoice(seasons, seasonID, item.seasonName or seasonID)
      end
    end
  end
  for _, item in ipairs(catalog or {}) do
    local inExpansion = not selectedExpansion or tostring(item.expansionID) == selectedExpansion
    local inSeason = not selectedSeason or tostring(item.seasonID) == selectedSeason
    if inExpansion and inSeason then
      local raidID = item.instanceID and tostring(item.instanceID) or nil
      if raidID and not raidSet[raidID] then
        raidSet[raidID] = true
        addFilterChoice(raids, raidID, item.instanceName)
      end
    end
  end
  local selectedRaid = filterValue(state and state.raidID)
  for _, item in ipairs(catalog or {}) do
    local inExpansion = not selectedExpansion or tostring(item.expansionID) == selectedExpansion
    local inSeason = not selectedSeason or tostring(item.seasonID) == selectedSeason
    local inRaid = not selectedRaid or tostring(item.instanceID) == selectedRaid
    if inExpansion and inSeason and inRaid then
      local bossID = item.encounterID and tostring(item.encounterID) or nil
      if bossID and not bossSet[bossID] then
        bossSet[bossID] = true
        addFilterChoice(bosses, bossID, item.bossName .. " (" .. bossID .. ")")
      end
    end
  end
  return sortedLabels(expansions), sortedLabels(seasons), sortedLabels(raids), sortedLabels(bosses), {
    hasSeasonMetadata = next(seasonSet) ~= nil,
    hasExpansionMetadata = next(expansionSet) ~= nil,
  }
end

local function isSafeDibsCandidate(item)
  local rclc = Dibs.RCLootCouncil
  if type(rclc) ~= "table" or type(rclc.GetItemSemanticFamily) ~= "function"
    or type(rclc.IsItemDibTypeAllowed) ~= "function" then
    return false
  end
  local family = rclc.GetItemSemanticFamily(tonumber(item.itemID), item.responseType)
  if not family or tostring(family) == "" or tostring(family) == "UNKNOWN" then return false end
  local ok, allowed = pcall(rclc.IsItemDibTypeAllowed, tonumber(item.itemID), item.responseType, { strictWhitelist = true })
  return ok and allowed == true
end

local function itemMatchesScope(item, context)
  if context.expansionID and tostring(item.expansionID) ~= tostring(context.expansionID) then return false end
  if context.seasonID and tostring(item.seasonID) ~= tostring(context.seasonID) then return false end
  if context.raidID and tostring(item.instanceID) ~= tostring(context.raidID) then return false end
  if context.bossID and tostring(item.encounterID) ~= tostring(context.bossID) then return false end
  if context.instanceID and tostring(item.instanceID) ~= tostring(context.instanceID) then return false end
  if not context.instanceID and trimText(context.instanceName) ~= ""
    and normalizeCandidateText(item.instanceName) ~= normalizeCandidateText(context.instanceName) then return false end
  return true
end

local function buildAdventureGuideItemChoices(catalog, query, selectedKey, maxResults, context)
  local needle = string.lower(trimText(query))
  local resultLimit = math.max(1, tonumber(maxResults) or 200)
  local values = {}
  local ranked = {}
  local count = 0
  local matchingCatalogItems = 0
  for _, item in ipairs(catalog or {}) do
    if itemMatchesScope(item, context or {}) then
      local searchable = string.lower(table.concat({ tostring(item.itemName or ""), tostring(item.itemID or ""), tostring(item.bossName or ""), tostring(item.encounterID or ""), tostring(item.instanceName or ""), tostring(item.expansionName or "") }, " "))
      local matches = needle == "" or string.find(searchable, needle, 1, true) ~= nil
      if matches then
        matchingCatalogItems = matchingCatalogItems + 1
        local selected = selectedKey and tostring(item.key) == tostring(selectedKey)
        if isSafeDibsCandidate(item) or selected then
          local rank = context and context.encounterID and tonumber(item.encounterID) == context.encounterID and 0 or 1
          table.insert(ranked, { item = item, rank = rank })
        end
      end
    end
  end
  table.sort(ranked, function(left, right)
    local leftItem, rightItem = left.item, right.item
    if left.rank ~= right.rank then return left.rank < right.rank end
    local leftName = string.lower(tostring(leftItem.itemName or ""))
    local rightName = string.lower(tostring(rightItem.itemName or ""))
    if leftName ~= rightName then return leftName < rightName end
    return tostring(leftItem.itemID or "") < tostring(rightItem.itemID or "")
  end)
  for _, entry in ipairs(ranked) do
    if count >= resultLimit and not (selectedKey and tostring(entry.item.key) == tostring(selectedKey)) then break end
    local item = entry.item
    local contextParts = {}
    if trimText(item.expansionName) ~= "" then table.insert(contextParts, tostring(item.expansionName)) end
    if trimText(item.seasonName) ~= "" then table.insert(contextParts, tostring(item.seasonName)) end
    if trimText(item.instanceName) ~= "" then table.insert(contextParts, tostring(item.instanceName)) end
    if trimText(item.bossName) ~= "" and item.bossName ~= "Unknown boss" then
      table.insert(contextParts, tostring(item.bossName) .. " (" .. tostring(item.encounterID or "?") .. ")")
    end
    table.insert(contextParts, tostring(item.itemName or ("Item " .. tostring(item.itemID))) .. " (" .. tostring(item.itemID or "?") .. ")")
    local label = table.concat(contextParts, " | ")
    values[tostring(item.key)] = label
    count = count + 1
  end
  return sortedLabels(values), count, matchingCatalogItems > 0 and count == 0
end

local function getRankName(rankIndex)
  local idx = tonumber(rankIndex) or 0
  local names = getGuildRankNames()
  return names[idx] or ("Rank " .. tostring(idx))
end

local function buildRankLabel(rankIndex)
  local idx = tonumber(rankIndex) or 0
  return tostring(idx) .. " - " .. getRankName(idx)
end

local applyRankRule

local function getGuildRankCount(rankNames, rules, drafts)
  local count
  if type(_G.GuildControlGetNumRanks) == "function" then
    local ok, value = pcall(_G.GuildControlGetNumRanks)
    if ok then count = tonumber(value) end
  end
  if not count or count < 1 then
    local maximum = -1
    local foundRosterRank = false
    if Dibs.Identity and Dibs.Identity.GetRosterSnapshot then
      for _, member in ipairs(Dibs.Identity.GetRosterSnapshot() or {}) do
        if tonumber(member.rankIndex) then
          maximum = math.max(maximum, tonumber(member.rankIndex))
          foundRosterRank = true
        end
      end
    end
    if not foundRosterRank and type(_G.GetNumGuildMembers) == "function" and type(_G.GetGuildRosterInfo) == "function" then
      local guildMemberCount = _G.GetNumGuildMembers()
      for index = 1, (tonumber(guildMemberCount) or 0) do
        local ok, _, _, rankIndex = pcall(_G.GetGuildRosterInfo, index)
        if ok and tonumber(rankIndex) then
          maximum = math.max(maximum, tonumber(rankIndex))
          foundRosterRank = true
        end
      end
    end
    if not foundRosterRank then
      for rankIndex in pairs(rankNames or {}) do
        if tonumber(rankIndex) then maximum = math.max(maximum, tonumber(rankIndex)) end
      end
    end
    for rankIndex in pairs(rules or {}) do
      if tonumber(rankIndex) then maximum = math.max(maximum, tonumber(rankIndex)) end
    end
    for rankIndex in pairs(drafts or {}) do
      if tonumber(rankIndex) then maximum = math.max(maximum, tonumber(rankIndex)) end
    end
    count = maximum + 1
  end
  for rankIndex in pairs(rules or {}) do
    local numericIndex = tonumber(rankIndex)
    if numericIndex and numericIndex >= 0 then count = math.max(count, math.floor(numericIndex) + 1) end
  end
  for rankIndex in pairs(drafts or {}) do
    local numericIndex = tonumber(rankIndex)
    if numericIndex and numericIndex >= 0 then count = math.max(count, math.floor(numericIndex) + 1) end
  end
  return math.max(1, math.min(100, math.floor(count or 1)))
end

renderRankAllocationRows = function(shell, parent, frame, seasonId, options)
  options = options or {}
  local drafts = options.drafts or frame.rankDrafts
  local rules = Dibs.RankRules and Dibs.RankRules.GetRulesForSeason
    and Dibs.RankRules.GetRulesForSeason(seasonId) or {}
  local rankNames = getGuildRankNames()
  local rankCount = getGuildRankCount(rankNames, rules, drafts)
  if options.seasonal then rankCount = math.min(rankCount, 10)
  else frame.rankRows, frame.rankRowCount = {}, rankCount end
  for rankIndex = 0, rankCount - 1 do
    local saved = rules[tostring(rankIndex)] or rules[rankIndex]
    local source = drafts[rankIndex] or saved
      or { rankIndex = rankIndex, allocation = options.seasonal and 0 or 1, enabled = not options.seasonal }
    local row = {
      rankIndex = rankIndex,
      rankName = rankNames[rankIndex] or source.rankName or ("Rank " .. tostring(rankIndex)),
      allocation = tonumber(source.allocation) or 0,
      enabled = source.enabled ~= false,
    }
    row.displayLabel = tostring(rankIndex) .. " - " .. row.rankName
    if not options.seasonal then
      drafts[rankIndex] = row
      frame.rankRows[#frame.rankRows + 1] = row
    end

    local section = Dibs.AceGUI.AddSection(shell, parent, row.displayLabel,
      (Dibs.L or {}).UI_HELP_RANK_ALLOCATION)
    if options.seasonal and not saved then
      Dibs.AceGUI.AddLabel(shell, section, (Dibs.L or {}).SEASONAL_ROSTER_RANK_UNCONFIGURED
        or "Not configured. Save this rank to set a working value.", true)
    end
    local controls = Dibs.AceGUI.AddInlineGroup(shell, section)
    local enabled = Dibs.AceGUI.AddCheckBox(shell, controls,
      (Dibs.L or {}).RANK_DIBS_ENABLED or "Enable Dibs for this rank", row.enabled, function(value)
        row.enabled = value == true
        drafts[rankIndex] = row
        frame:Refresh()
      end, 210)
    Dibs.AceGUI.AddTooltip(enabled, options.seasonal and ((Dibs.L or {}).RANK_DIBS_ENABLED or "Enable Dibs for this rank")
      or "Enable Dibs for " .. row.rankName,
      (Dibs.L or {}).UI_HELP_RANK_DIBS_ENABLED or (Dibs.L or {}).UI_HELP_RANK_ALLOCATION)
    local decrease = Dibs.AceGUI.AddButton(shell, controls, "−", function()
      row.allocation = math.max(0, row.allocation - 1)
      drafts[rankIndex] = row
      frame:Refresh()
    end, 34)
    Dibs.AceGUI.AddTooltip(decrease, options.seasonal and ((Dibs.L or {}).SEASONAL_ROSTER_RANK_DECREASE or "Decrease starting Dibs")
      or "Decrease starting Dibs")
    local value = Dibs.AceGUI.AddLabel(shell, controls,
      (options.seasonal and ((Dibs.L or {}).SEASONAL_ROSTER_RANK_STARTING or "Starting Dibs") or "Starting Dibs")
        .. ": " .. tostring(row.allocation), false)
    row.valueText = value
    local increase = Dibs.AceGUI.AddButton(shell, controls, "+", function()
      row.allocation = options.seasonal and math.min(100000, row.allocation + 1) or row.allocation + 1
      drafts[rankIndex] = row
      frame:Refresh()
    end, 34)
    Dibs.AceGUI.AddTooltip(increase, options.seasonal and ((Dibs.L or {}).SEASONAL_ROSTER_RANK_INCREASE or "Increase starting Dibs")
      or "Increase starting Dibs")
    local save = Dibs.AceGUI.AddButton(shell, controls,
      options.seasonal and ((Dibs.L or {}).SEASONAL_ROSTER_SAVE_RANK or "Save rank") or "Save rank", function()
      if options.onSave then options.onSave(row) else applyRankRule(frame, row) end
    end, options.seasonal and 190 or 86)
    Dibs.AceGUI.AddTooltip(save, options.seasonal and ((Dibs.L or {}).SEASONAL_ROSTER_SAVE_RANK or "Save rank")
      or "Save starting Dibs for " .. row.rankName,
      (Dibs.L or {}).UI_HELP_RANK_RULE_SAVE)
  end
end

local function getExpansionName()
  if type(_G.GetExpansionLevel) == "function" then
    local ok, level = pcall(_G.GetExpansionLevel)
    local idx = ok and tonumber(level) or nil
    if idx then
      local current = _G["EXPANSION_NAME" .. tostring(idx)]
      if type(current) == "string" and current ~= "" then
        return current
      end
    end
  end

  if type(_G.GetBuildInfo) == "function" then
    local ok, _, _, interfaceVersion = pcall(_G.GetBuildInfo)
    local iv = ok and tonumber(interfaceVersion) or nil
    if iv then
      local idx = math.floor(iv / 10000)
      local fromBuild = _G["EXPANSION_NAME" .. tostring(idx)]
      if type(fromBuild) == "string" and fromBuild ~= "" then
        return fromBuild
      end
    end
  end

  for i = 1, 20 do
    local name = _G["EXPANSION_NAME" .. tostring(i)]
    if type(name) == "string" and name ~= "" and not string.find(name, "^Expansion%d+$") then
      return name
    end
  end

  return "Season"
end

local function getDefaultSeasonName()
  local count = #getSeasonList()
  local expansion = tostring(getExpansionName()):gsub("%s+", "")
  if expansion == "" then
    expansion = "Season"
  end
  return expansion .. "_Season" .. tostring(count + 1)
end

local function normalizeSeasonName(name)
  return trimText(name):lower()
end

local function findSeasonByName(name, excludeSeasonId)
  local needle = normalizeSeasonName(name)
  if needle == "" then
    return nil
  end
  for _, season in ipairs(getSeasonList()) do
    if season.id ~= excludeSeasonId and normalizeSeasonName(season.name) == needle then
      return season
    end
  end
  return nil
end

local function makeUniqueSeasonName(name)
  local base = trimText(name)
  if base == "" then
    base = getDefaultSeasonName()
  end
  if not findSeasonByName(base, nil) then
    return base
  end

  local suffix = 2
  while suffix < 999 do
    local candidate = base .. "_" .. tostring(suffix)
    if not findSeasonByName(candidate, nil) then
      return candidate
    end
    suffix = suffix + 1
  end

  return base .. "_dup"
end

applyRankRule = function(frame, row)
  local season = getSelectedSeason(frame)
  if not season then
    frame:SetStatus("No active season available.")
    return
  end

  local rankIndex = tonumber(row.rankIndex) or 0
  local allocation = tonumber(row.allocation) or 0
  if allocation < 0 then
    allocation = 0
  end

  local result = Dibs.ProtectedActions.Execute("rank.set", nil, {
    seasonId = season.id,
    rankIndex = rankIndex,
    rankName = getRankName(rankIndex),
    allocation = allocation,
    enabled = row.enabled ~= false,
  })

  frame:SetStatus(result.ok and ("Saved " .. buildRankLabel(rankIndex) .. " = " .. tostring(allocation)) or result.diagnostic,
    result.ok and "success" or "danger")
  frame:Refresh()
end

-- Dedicated rank configuration view. Keeping this separate from the generic
-- player ledger view avoids scanning transaction histories for a rules page.
function Dibs.OfficerUI.RenderRankRulesPage(shell, parent, frame, seasonId)
  local strings = Dibs.L or {}
  local season = getSelectedSeason(frame)
  Dibs.AceGUI.AddHeading(shell, parent, "Rank allocations", strings.UI_HELP_RANK_ALLOCATION)
  Dibs.AceGUI.AddLabel(shell, parent,
    "Season: " .. tostring(season and season.name or "None"), true)
  Dibs.AceGUI.AddLabel(shell, parent,
    "Each guild rank has its own starting allocation. Changes are saved per rank.", true)
  renderRankAllocationRows(shell, parent, frame, seasonId)
end

local function refreshRankRowVisual(row)
  if not row then
    return
  end
  if row.rankButton then
    row.rankButton:SetText(buildRankLabel(row.rankIndex))
  end
  if row.rankDropdown then
    setDropdownText(row.rankDropdown, buildRankLabel(row.rankIndex))
  end
  if row.valueText then
    row.valueText:SetText("Dibs: " .. tostring(row.allocation))
  end
end

local function createRankRow(frame, index)
  local row = CreateFrame("Frame", nil, frame)
  row:SetSize(600, 24)
  row:SetPoint("TOPLEFT", 14, -310 - ((index - 1) * 26))
  row.rankIndex = index - 1
  row.allocation = 1

  local rankButton = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  rankButton:SetSize(160, 22)
  rankButton:SetPoint("LEFT", 0, 0)
  rankButton:SetScript("OnClick", function()
    row.rankIndex = ((tonumber(row.rankIndex) or 0) + 1) % 10
    refreshRankRowVisual(row)
  end)
  row.rankButton = rankButton

  if HAS_DROPDOWN then
    local rankDropdown = CreateFrame("Frame", nil, row, "UIDropDownMenuTemplate")
    rankDropdown:SetPoint("LEFT", -12, 0)
    configureDropdown(rankDropdown, 150, function(_, level)
      if level ~= 1 then
        return
      end
      local maxRank = math.max(9, (_G.GuildControlGetNumRanks and _G.GuildControlGetNumRanks() - 1) or 9)
      for idx = 0, maxRank do
        local info = _G.UIDropDownMenu_CreateInfo()
        info.text = buildRankLabel(idx)
        info.func = function()
          row.rankIndex = idx
          refreshRankRowVisual(row)
        end
        info.checked = tonumber(row.rankIndex) == idx
        _G.UIDropDownMenu_AddButton(info, level)
      end
    end)
    row.rankDropdown = rankDropdown
    if row.rankButton.Hide then
      row.rankButton:Hide()
    end
  end

  local minusButton = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  minusButton:SetSize(28, 22)
  minusButton:SetPoint("LEFT", rankButton, "RIGHT", 8, 0)
  minusButton:SetText("-")
  minusButton:SetScript("OnClick", function()
    row.allocation = math.max(0, (tonumber(row.allocation) or 0) - 1)
    refreshRankRowVisual(row)
  end)

  local plusButton = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  plusButton:SetSize(28, 22)
  plusButton:SetPoint("LEFT", minusButton, "RIGHT", 4, 0)
  plusButton:SetText("+")
  plusButton:SetScript("OnClick", function()
    row.allocation = (tonumber(row.allocation) or 0) + 1
    refreshRankRowVisual(row)
  end)

  local valueText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  valueText:SetPoint("LEFT", plusButton, "RIGHT", 10, 0)
  valueText:SetWidth(90)
  valueText:SetJustifyH("LEFT")
  row.valueText = valueText

  local applyButton = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  applyButton:SetSize(72, 22)
  applyButton:SetPoint("LEFT", valueText, "RIGHT", 8, 0)
  applyButton:SetText("Set")
  applyButton:SetScript("OnClick", function()
    applyRankRule(frame, row)
  end)

  refreshRankRowVisual(row)
  return row
end

local function syncRowsToSeason(frame, season)
  local rules = Dibs.RankRules and Dibs.RankRules.GetRulesForSeason and Dibs.RankRules.GetRulesForSeason(season and season.id or Dibs.GetCurrentSeasonId()) or {}
  local list = {}
  for _, rule in pairs(rules) do
    table.insert(list, rule)
  end
  table.sort(list, function(a, b)
    return (a.rankIndex or 0) < (b.rankIndex or 0)
  end)

  if #list == 0 then
    list = {
      { rankIndex = 0, allocation = 1 },
      { rankIndex = 1, allocation = 1 },
    }
  end

  for i, row in ipairs(frame.rankRows or {}) do
    local source = list[i]
    if source then
      row.rankIndex = tonumber(source.rankIndex) or 0
      row.allocation = tonumber(source.allocation) or 0
      if row.Show then
        row:Show()
      end
      refreshRankRowVisual(row)
    elseif row.Hide then
      row:Hide()
    end
  end
end

function Dibs.OfficerUI.GetLedgerOverview()
  if not canViewOfficerData() then
    return { count = 0, transactions = {}, isOfficer = false, hidden = true }
  end
  local transactions = Dibs.Ledger and Dibs.Ledger.GetAllTransactions() or {}
  return {
    count = #transactions,
    transactions = transactions,
    isOfficer = Dibs.Permissions and Dibs.Permissions.IsOfficer() or false,
  }
end

local function filterOfficerHistoryRecords(records, criteria, options)
  if not Dibs.HistoryFilters or type(Dibs.HistoryFilters.FilterRecords) ~= "function" then
    return nil, "FILTER_UNAVAILABLE"
  end
  return Dibs.HistoryFilters.FilterRecords(records, criteria, options)
end

local function officerHistoryFilterErrorText(reason)
  local strings = Dibs.L or {}
  local keys = {
    INVALID_FROM_DATE = "HISTORY_FILTER_INVALID_FROM_DATE",
    INVALID_TO_DATE = "HISTORY_FILTER_INVALID_TO_DATE",
    INVALID_DATE_RANGE = "HISTORY_FILTER_INVALID_DATE_RANGE",
    DATE_UNAVAILABLE = "HISTORY_FILTER_DATE_UNAVAILABLE",
  }
  local key = keys[reason]
  return key and (strings[key] or reason)
    or strings.HISTORY_FILTER_SOURCE_UNAVAILABLE or "This history source is currently unavailable."
end

local function hasOfficerHistoryFilters(criteria)
  for _, field in ipairs({ "query", "fromDate", "toDate", "source", "status" }) do
    if trimText(criteria and criteria[field]) ~= "" then return true end
  end
  return false
end

function Dibs.OfficerUI.BuildLedgerDetails(seasonId, filter, ledgerId)
  if not canViewOfficerData() then
    return { players = {}, actions = {}, transactionCount = 0, hiddenTransactionCount = 0, hidden = true }
  end
  filter = type(filter) == "table" and filter or {}
  local allTransactions = Dibs.Ledger and Dibs.Ledger.GetTransactions and Dibs.Ledger.GetTransactions(seasonId, nil, ledgerId) or {}
  local memberNames = getCurrentGuildMemberNames()
  local authorizedTransactions = {}
  local hiddenTransactionCount = 0
  for _, tx in ipairs(allTransactions) do
    local playerName = getCurrentGuildMemberName(memberNames, tx.playerName or tx.playerKey or tx.playerId)
    local timestamp = tonumber(tx.createdAt or tx.timestamp) or 0
    local playerNeedle = string.lower(trimText(filter.playerName or ""))
    local matchesPlayer = playerNeedle == "" or string.find(string.lower(playerName or ""), playerNeedle, 1, true) ~= nil
    local matchesType = not filter.actionType or tostring(tx.type or tx.actionType) == tostring(filter.actionType)
    local sourceNeedle = string.lower(trimText(filter.source or ""))
    local matchesSource = sourceNeedle == "" or string.find(string.lower(tostring(tx.source or "")), sourceNeedle, 1, true) ~= nil
    local matchesFrom = not filter.fromTime or timestamp >= tonumber(filter.fromTime)
    local matchesTo = not filter.toTime or timestamp <= tonumber(filter.toTime)
    if playerName and matchesPlayer and matchesType and matchesSource and matchesFrom and matchesTo then
      local searchable = {}
      for key, value in pairs(tx) do searchable[key] = value end
      searchable.playerName = playerName
      searchable.status = tx.status or tx.type or tx.actionType
      searchable.transaction = tx
      searchable.guildPlayerName = playerName
      authorizedTransactions[#authorizedTransactions + 1] = searchable
    else
      hiddenTransactionCount = hiddenTransactionCount + 1
    end
  end
  local searchableTransactions, filterError = filterOfficerHistoryRecords(authorizedTransactions, filter, {
    queryFields = {
      "itemName", "itemLink", "itemID", "playerName", "playerKey", "source", "status",
      "verificationState", "state", "type", "actionType", "reason", "raidName",
      "instanceName", "bossName", "encounterName",
    },
    fieldMap = {
      item = { "itemName", "itemLink", "itemID" },
      playerName = { "playerName" },
      raid = { "raidName", "instanceName" },
      boss = { "bossName", "encounterName" },
      status = { "status", "verificationState", "state", "type", "actionType" },
      source = { "source" },
    },
    timestampFields = { "createdAt", "timestamp" },
    identityFields = { "transactionId", "id" },
  })
  if not searchableTransactions then
    return {
      players = {}, actions = {}, transactionCount = 0,
      hiddenTransactionCount = hiddenTransactionCount, filterError = filterError,
    }
  end
  local transactions = {}
  hiddenTransactionCount = hiddenTransactionCount + (#authorizedTransactions - #searchableTransactions)
  for _, searchable in ipairs(searchableTransactions) do
    transactions[#transactions + 1] = {
      transaction = searchable.transaction,
      playerName = searchable.guildPlayerName,
    }
  end
  local players = {}

  for _, entry in ipairs(transactions) do
    local tx = entry.transaction
    local playerName = entry.playerName
    local playerKey = string.lower(playerName)
    if not players[playerKey] then
      local rankInfo = Dibs.RankRules and Dibs.RankRules.GetPlayerRankInfo and Dibs.RankRules.GetPlayerRankInfo(playerName) or {}
      local allocation = Dibs.RankRules and Dibs.RankRules.GetAllocation and Dibs.RankRules.GetAllocation(seasonId, rankInfo.rankIndex) or 0
      players[playerKey] = {
        name = playerName,
        balance = tonumber(allocation) or 0,
        count = 0,
      }
    end
    players[playerKey].count = players[playerKey].count + 1
    if tx.type ~= "SEASON_ALLOCATION" then
      players[playerKey].balance = players[playerKey].balance + (tonumber(tx.amount or tx.quantityDelta) or 0)
    end
  end

  local playerLines = {}
  for _, player in pairs(players) do
    table.insert(playerLines, player.name .. " | " .. tostring(player.balance) .. " dibs | " .. tostring(player.count) .. " actions")
  end
  table.sort(playerLines)

  table.sort(transactions, function(a, b)
    local first = a.transaction
    local second = b.transaction
    return (first.createdAt or first.timestamp or 0) > (second.createdAt or second.timestamp or 0)
  end)
  local actionLines = {}
  for index = 1, #transactions do
    local entry = transactions[index]
    local tx = entry.transaction
    local amount = tonumber(tx.amount or tx.quantityDelta) or 0
    local sign = amount >= 0 and "+" or ""
    table.insert(actionLines, formatHistoryDate(tx.createdAt or tx.timestamp) .. " | " .. entry.playerName .. " | " .. tostring(tx.type or tx.actionType or "UNKNOWN") .. " | " .. sign .. tostring(amount) .. " | " .. tostring(tx.reason or ""))
  end

  return {
    players = playerLines,
    actions = actionLines,
    transactionCount = #transactions,
    hiddenTransactionCount = hiddenTransactionCount,
  }
end

local function ensureAutomaticReconciliationSnapshot(row, force)
  if type(row) ~= "table" or (row.snapshotDeferred ~= true and force ~= true) then return end
  row.snapshotDeferred = nil
  if Dibs.Ledger and type(Dibs.Ledger.GetRankReconciliationSnapshot) == "function" then
    row.reconciliationSnapshot, row.blockedReason = Dibs.Ledger.GetRankReconciliationSnapshot(
      row.plainPlayerName, row.seasonId)
  else
    row.blockedReason = "RECONCILIATION_UNAVAILABLE"
  end
  row.actionable = row.reconciliationSnapshot ~= nil
end

function Dibs.OfficerUI.BuildAutomaticAllocationDetails(seasonId, options)
  local renderStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  options = type(options) == "table" and options or {}
  if not canViewOfficerData() then
    return { allocations = {}, hiddenTransactionCount = 0, hidden = true }
  end
  local targetSeason = seasonId or (Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId())
  local includeBalance = options.includeBalance ~= false
  local catalogStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
  local catalog = Dibs.Seasons and (Dibs.Seasons.GetCatalogSummary and Dibs.Seasons.GetCatalogSummary()
    or (Dibs.Seasons.GetCatalogState and Dibs.Seasons.GetCatalogState())) or {}
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "allocation-catalog-summary", catalogStartedAt)
  end
  local classByMember = {}
  local rosterMembers
  local identity = Dibs.Identity
  local members
  local getRoster = identity and (identity.GetRosterSnapshot or identity.GetRosterMembers)
  local rosterStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  if type(getRoster) == "function" then
    local ok, result = pcall(getRoster)
    if ok then members = result end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "allocation-roster-snapshot", rosterStartedAt)
  end
  if type(members) == "table" then
    rosterMembers = members
    for _, member in ipairs(members) do
      local name = member.displayName
      if type(name) == "string" and name ~= "" then
        classByMember[string.lower(name)] = {
          className = member.className, classFileName = member.classFileName,
        }
      end
    end
  end
  local rows = {}
  local projectionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  local projection = Dibs.RankRules and Dibs.RankRules.GetAllocationReconciliation
    and Dibs.RankRules.GetAllocationReconciliation(targetSeason,
      type(members) == "table" and rosterMembers or nil, { includeBalance = includeBalance },
      type(options.db) == "table" and { db = options.db } or nil) or {}
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "allocation-projection", projectionStartedAt)
  end
  local lines = {}
  for _, sourceRow in ipairs(projection) do
    local playerName = sourceRow.playerName
    local classInfo = classByMember[string.lower(tostring(playerName))] or {}
    local difference = tonumber(sourceRow.difference) or 0
    local row = {
      seasonId = targetSeason, dateText = "Current", timestamp = 0,
      playerName = "|c" .. classColorCode(classInfo.classFileName) .. playerName .. "|r",
      plainPlayerName = playerName, className = classInfo.className, classFileName = classInfo.classFileName,
      rankIndex = sourceRow.rankIndex, rankName = sourceRow.rankName,
      expected = sourceRow.expectedAllocation, assigned = sourceRow.assignedAllocation,
      amount = difference, difference = difference, balance = sourceRow.balance,
      seasonCatalogRevision = tonumber(catalog.catalogRevision) or 0, seasonCatalogHash = catalog.hash,
    }
    if difference > 0 then
      row.action = "Reconciliation required"
      row.reason = "An explicit, reasoned top-up is required."
      if options.deferSnapshots == true then
        row.snapshotDeferred = true
      else
        ensureAutomaticReconciliationSnapshot(row, true)
      end
    elseif difference < 0 then
      row.action = "No clawback under current policy"
      row.reason = string.format("Player has %d Dib above the current rank allocation. Previously granted Dibs are retained under the current reconciliation policy.", math.abs(difference))
    else
      row.action, row.reason = "Ready", "Allocation matches the current rank rule."
    end
    row.text = table.concat({ playerName, tostring(row.rankName or "Guild Member"),
      "Expected " .. tostring(row.expected), "Assigned " .. tostring(row.assigned),
      "Difference " .. (difference > 0 and "+" or "") .. tostring(difference), row.action, row.reason }, " | ")
    rows[#rows + 1] = row
    lines[#lines + 1] = row.text
  end
  local blockedReason, blockedCount = nil, 0
  for _, row in ipairs(rows) do
    if (tonumber(row.difference) or 0) > 0 and not row.actionable then
      blockedCount = blockedCount + 1
      if row.blockedReason == "SYNC_BEHIND" or not blockedReason then blockedReason = row.blockedReason or "RECONCILIATION_UNAVAILABLE" end
    end
  end
  local result = { allocations = lines, rows = rows, hiddenTransactionCount = 0, seasonId = targetSeason,
    seasonCatalogRevision = tonumber(catalog.catalogRevision) or 0,
    blockedReason = blockedReason, blockedCount = blockedCount }
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "automatic-allocation-details", renderStartedAt)
  end
  return result
end

local RECONCILIATION_BLOCK_TEXT = {
  SYNC_BEHIND = { "Sync behind", "This client is behind on guild synchronization. Fix synchronization before reconciling." },
  V2_ENFORCED_REQUIRED = { "Ledger inactive", "The guild ledger is not active on this client. Finish Guild Configuration first." },
  COORDINATOR_UNAVAILABLE = { "No coordinator", "No active ledger coordinator is known. Confirm the coordinator in Guild Configuration." },
  STALE_SEASON = { "Not current season", "Reconciliation is only available for the current season." },
  SEASON_CATALOG_UNPUBLISHED = { "Catalog unpublished", "The guild season catalog is not published yet. Publish guild configuration first." },
  RANK_UNAVAILABLE = { "Rank unknown", "The player's guild rank is not available. Refresh the guild roster." },
  ROSTER_UNAVAILABLE = { "Not in roster", "The player is not in the current guild roster. Refresh the guild roster." },
}

function Dibs.OfficerUI.DescribeReconciliationBlock(code)
  local key = tostring(code or "RECONCILIATION_UNAVAILABLE")
  local strings = Dibs.L or {}
  local fallback = RECONCILIATION_BLOCK_TEXT[key]
  return strings["RECONCILE_BLOCKED_" .. key .. "_SHORT"] or (fallback and fallback[1]) or strings.RECONCILE_BLOCKED_SHORT or "Unavailable",
    strings["RECONCILE_BLOCKED_" .. key] or (fallback and fallback[2])
      or string.format(strings.RECONCILE_BLOCKED_GENERIC or "Reconciliation is unavailable (%s).", key)
end

local function automaticDibsSortTitle(title, key, sortKey, descending)
  if key ~= sortKey then return title end
  return title .. (descending and " v" or " ^")
end

local function automaticDibsColumns(mode, sortKey, descending)
  local reconcileLabel = (Dibs.L or {}).UI_ACTION_RECONCILE or "RECONCILE"
  local actionWidth = Dibs.AceGUI.GetContentSizedActionWidth({ reconcileLabel },
    Dibs.AceGUI.GetLayoutMetrics().actionMinWidth)
  if mode == "NARROW" then
    return {
      { title = automaticDibsSortTitle("Player Name", "name", sortKey, descending),
        width = 140, minWidth = 100, weight = 3, wrap = false, sortKey = "name" },
      { title = automaticDibsSortTitle("Diff", "difference", sortKey, descending),
        width = 60, minWidth = 48, fixed = true, align = "CENTER", sortKey = "difference" },
      { title = automaticDibsSortTitle("Status", "status", sortKey, descending),
        width = 88, minWidth = 64, weight = 2, align = "CENTER", sortKey = "status" },
      { title = "Action", width = actionWidth, minWidth = actionWidth, fixed = true, action = true,
        actionLabels = { reconcileLabel }, sortable = false, align = "CENTER" },
    }
  elseif mode == "COMPACT" then
    return {
      { title = automaticDibsSortTitle("Player Name", "name", sortKey, descending),
        width = 170, minWidth = 125, weight = 5, sortKey = "name" },
      { title = automaticDibsSortTitle("Guild Rank", "rank", sortKey, descending),
        width = 105, minWidth = 78, weight = 2, align = "CENTER", sortKey = "rank" },
      { title = automaticDibsSortTitle("Allocation", "allocation", sortKey, descending),
        width = 80, minWidth = 72, fixed = true, align = "CENTER", sortKey = "allocation" },
      { title = automaticDibsSortTitle("Difference", "difference", sortKey, descending),
        width = 64, minWidth = 56, fixed = true, align = "CENTER", sortKey = "difference" },
      { title = automaticDibsSortTitle("Status", "status", sortKey, descending),
        width = 130, minWidth = 90, weight = 3, align = "CENTER", sortKey = "status" },
      { title = "Action", width = actionWidth, minWidth = actionWidth, fixed = true, action = true,
        actionLabels = { reconcileLabel }, sortable = false, align = "CENTER" },
    }
  end
  return {
    { title = automaticDibsSortTitle("Player Name", "name", sortKey, descending),
      width = 200, minWidth = 120, weight = 2, sortKey = "name" },
    { title = automaticDibsSortTitle("Guild Rank", "rank", sortKey, descending),
      width = 160, minWidth = 90, weight = 2, align = "CENTER", sortKey = "rank" },
    { title = automaticDibsSortTitle("Expected", "expected", sortKey, descending),
      width = 64, minWidth = 54, fixed = true, align = "CENTER", sortKey = "expected" },
    { title = automaticDibsSortTitle("Assigned", "assigned", sortKey, descending),
      width = 64, minWidth = 54, fixed = true, align = "CENTER", sortKey = "assigned" },
    { title = automaticDibsSortTitle("Difference", "difference", sortKey, descending),
      width = 88, minWidth = 72, fixed = true, align = "CENTER", sortKey = "difference" },
    { title = automaticDibsSortTitle("Status", "status", sortKey, descending),
      width = 170, minWidth = 95, weight = 3, align = "CENTER", sortKey = "status" },
    { title = "Action", width = actionWidth, minWidth = actionWidth, fixed = true, action = true,
      actionLabels = { reconcileLabel }, sortable = false, align = "CENTER" },
  }
end

local function sortAutomaticDibsRows(rows, sortKey, descending)
  local sorted = {}
  for index, row in ipairs(rows or {}) do sorted[index] = row end
  if not sortKey then return sorted end
  table.sort(sorted, function(left, right)
    local leftRow, rightRow = left.source or {}, right.source or {}
    local first, second
    if sortKey == "name" then
      first, second = string.lower(tostring(leftRow.plainPlayerName or leftRow.playerName or "")),
        string.lower(tostring(rightRow.plainPlayerName or rightRow.playerName or ""))
    elseif sortKey == "rank" then
      first, second = tonumber(leftRow.rankIndex) or math.huge, tonumber(rightRow.rankIndex) or math.huge
    elseif sortKey == "expected" then
      first, second = tonumber(leftRow.expected) or 0, tonumber(rightRow.expected) or 0
    elseif sortKey == "assigned" then
      first, second = tonumber(leftRow.assigned) or 0, tonumber(rightRow.assigned) or 0
    elseif sortKey == "difference" then
      first, second = tonumber(leftRow.difference) or 0, tonumber(rightRow.difference) or 0
    elseif sortKey == "status" then
      first, second = string.lower(tostring(left.status or "")), string.lower(tostring(right.status or ""))
    elseif sortKey == "allocation" then
      first, second = tonumber(leftRow.expected) or 0, tonumber(rightRow.expected) or 0
      if first == second then
        first, second = tonumber(leftRow.assigned) or 0, tonumber(rightRow.assigned) or 0
      end
    end
    if first ~= second then
      if descending then return first > second end
      return first < second
    end
    first = string.lower(tostring(leftRow.plainPlayerName or leftRow.playerName or ""))
    second = string.lower(tostring(rightRow.plainPlayerName or rightRow.playerName or ""))
    if descending then return first > second end
    return first < second
  end)
  return sorted
end

function Dibs.OfficerUI.GetAutomaticDibsResponsiveLayoutMode(width)
  local metrics = Dibs.AceGUI.GetLayoutMetrics()
  local allocatorOptions = {
    horizontalPadding = metrics.tableHorizontalPadding,
    scrollbarReserve = metrics.tableScrollbarReserve,
    columnGap = metrics.tableColumnGap,
  }
  local availableWidth = tonumber(width) or 760
  local full = automaticDibsColumns("MEDIUM")
  if availableWidth >= Dibs.AceGUI.GetFluidColumnPreferredWidth(full, allocatorOptions) then return "WIDE" end
  if availableWidth >= Dibs.AceGUI.GetFluidColumnMinimumWidth(full, allocatorOptions) then return "MEDIUM" end
  local compact = automaticDibsColumns("COMPACT")
  if availableWidth >= Dibs.AceGUI.GetFluidColumnMinimumWidth(compact, allocatorOptions) then return "COMPACT" end
  return "NARROW"
end

function Dibs.OfficerUI.BuildAutomaticDibsPresentation(details, filter, query)
  local renderStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  details = type(details) == "table" and details or {}
  local selectedFilter = filter or "needsReconciliation"
  local needle = string.lower(trimText(query) or "")
  local result = {
    rows = {}, filter = selectedFilter, query = needle,
    summary = { playersNeedingReconciliation = 0, totalMissing = 0, actionablePlayers = 0, actionableTotal = 0,
      blockedPlayers = tonumber(details.blockedCount) or 0, blockedReason = details.blockedReason },
  }
  for _, row in ipairs(details.rows or {}) do
    local difference = tonumber(row.difference) or 0
    local status = difference > 0 and "Needs action"
      or (difference < 0 and "Keep granted" or "Ready")
    if difference > 0 then
      result.summary.playersNeedingReconciliation = result.summary.playersNeedingReconciliation + 1
      result.summary.totalMissing = result.summary.totalMissing + difference
      if row.actionable then
        result.summary.actionablePlayers = result.summary.actionablePlayers + 1
        result.summary.actionableTotal = result.summary.actionableTotal + difference
      end
    end
    local matchesFilter = selectedFilter == "all"
      or (selectedFilter == "needsReconciliation" and difference > 0)
      or (selectedFilter == "ready" and difference == 0)
      or (selectedFilter == "surplus" and difference < 0)
    local searchable = string.lower(tostring(row.plainPlayerName or row.playerName or "") .. " " .. tostring(row.rankName or ""))
    if matchesFilter and (needle == "" or searchable:find(needle, 1, true)) then
      result.rows[#result.rows + 1] = {
        source = row, status = status,
        actionText = difference > 0 and (row.actionable and "RECONCILE"
          or (Dibs.OfficerUI.DescribeReconciliationBlock(row.blockedReason))) or "-",
      }
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-presentation", renderStartedAt)
  end
  return result
end

local function automaticDibsDeltaText(value)
  local difference = tonumber(value) or 0
  return difference > 0 and ("+" .. tostring(difference)) or tostring(difference)
end

local function automaticDibsTableRows(presentation, layoutMode, firstRow, lastRow)
  local rows = {}
  local presentationRows = presentation.rows or {}
  for index = firstRow or 1, math.min(lastRow or #presentationRows, #presentationRows) do
    local projected = presentationRows[index]
    local row = projected.source
    local allocation = tostring(row.expected or 0) .. " / " .. tostring(row.assigned or 0)
    if layoutMode == "NARROW" then
      rows[#rows + 1] = {
        tostring(row.plainPlayerName or row.playerName or "Unknown"), automaticDibsDeltaText(row.difference), projected.status,
        projected.actionText, reconciliationRow = row,
        automaticDetailTooltip = tostring(row.rankName or "Unknown rank") .. " | Expected "
          .. tostring(row.expected or 0) .. " | Assigned " .. tostring(row.assigned or 0),
      }
    elseif layoutMode == "COMPACT" then
      rows[#rows + 1] = {
        tostring(row.plainPlayerName or row.playerName or "Unknown"), tostring(row.rankName or "Unknown rank"),
        allocation, automaticDibsDeltaText(row.difference), projected.status, projected.actionText,
        reconciliationRow = row,
      }
    else
      rows[#rows + 1] = {
        tostring(row.plainPlayerName or row.playerName or "Unknown"), tostring(row.rankName or "Unknown rank"),
        tostring(row.expected or 0), tostring(row.assigned or 0), automaticDibsDeltaText(row.difference),
        projected.status, projected.actionText, reconciliationRow = row,
      }
    end
  end
  return rows
end

function Dibs.OfficerUI.ReconcileRankAllocation(row, reason, actor)
  if type(row) ~= "table" or (tonumber(row.difference) or 0) <= 0 then
    return { ok = false, outcome = "REJECTED", reasonCode = "POSITIVE_DELTA_REQUIRED" }
  end
  return Dibs.ProtectedActions.Execute("rank.reconcile", actor, {
    playerName = row.plainPlayerName, seasonId = row.seasonId, amount = row.difference,
    reason = reason, source = "rank_reconciliation", reconciliationSnapshot = row.reconciliationSnapshot,
  })
end

function Dibs.OfficerUI.ReconcileAllAllocations(seasonId, reason, rows, actor)
  local candidates = type(rows) == "table" and rows or (Dibs.OfficerUI.BuildAutomaticAllocationDetails(seasonId).rows or {})
  local report = { succeeded = 0, stale = 0, skipped = 0, failed = 0, pending = 0, results = {} }
  for _, row in ipairs(candidates) do
    local delta = tonumber(row.difference) or 0
    local outcome, reasonCode
    if delta <= 0 then
      outcome, reasonCode = "SKIPPED", delta < 0 and "KEEP_GRANTED" or "ALIGNED"
    elseif row.snapshotDeferred then
      ensureAutomaticReconciliationSnapshot(row)
      if row.reconciliationSnapshot then
        local result = Dibs.OfficerUI.ReconcileRankAllocation(row, reason, actor)
        reasonCode = result.reasonCode
        if result.outcome == "COMMITTED" then outcome = "SUCCEEDED"
        elseif result.outcome == "PENDING" then outcome = "PENDING"
        elseif string.match(tostring(reasonCode), "STALE") or reasonCode == "AUTHORITY_CHANGED" then outcome = "STALE"
        else outcome = "FAILED" end
      else
        outcome, reasonCode = "FAILED", row.blockedReason or "RECONCILIATION_UNAVAILABLE"
      end
    elseif not row.reconciliationSnapshot then
      outcome, reasonCode = "FAILED", row.blockedReason or "RECONCILIATION_UNAVAILABLE"
    else
      local result = Dibs.OfficerUI.ReconcileRankAllocation(row, reason, actor)
      reasonCode = result.reasonCode
      if result.outcome == "COMMITTED" then outcome = "SUCCEEDED"
      elseif result.outcome == "PENDING" then outcome = "PENDING"
      elseif string.match(tostring(reasonCode), "STALE") or reasonCode == "AUTHORITY_CHANGED" then outcome = "STALE"
      else outcome = "FAILED" end
    end
    report[outcome:lower()] = report[outcome:lower()] + 1
    report.results[#report.results + 1] = { playerName = row.plainPlayerName, outcome = outcome, reasonCode = reasonCode }
  end
  return report
end

function Dibs.OfficerUI.BuildDibsAdministrationRoster(seasonId, query, sortKey, descending, options)
  local renderStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  options = type(options) == "table" and options or {}
  if not canViewOfficerData() then return { state = "hidden", rows = {} } end
  local identity = Dibs.Identity
  local getRoster = identity and (identity.GetRosterSnapshot or identity.GetRosterMembers)
  local rosterMembers
  if type(getRoster) == "function" then
    local ok, snapshot = pcall(getRoster)
    if ok and type(snapshot) == "table" and #snapshot > 0 then rosterMembers = snapshot end
  end
  -- A stale empty identity snapshot can occur while WoW is still populating
  -- the guild roster. Keep this page usable by falling back to the native
  -- roster API until GUILD_ROSTER_UPDATE replaces the shared snapshot.
  if not rosterMembers and type(_G.GetNumGuildMembers) == "function"
    and type(_G.GetGuildRosterInfo) == "function" then
    local countOK, memberCount = pcall(_G.GetNumGuildMembers)
    memberCount = countOK and math.max(0, tonumber(memberCount) or 0) or 0
    local fallback = {}
    for index = 1, memberCount do
      local result = { pcall(_G.GetGuildRosterInfo, index) }
      local name, rankName, rankIndex = result[1] and result[2], result[1] and result[3], result[1] and result[4]
      if type(name) == "string" and name ~= "" then
        local displayName = identity and identity.NormalizeDisplayName
          and identity.NormalizeDisplayName(name) or name
        if not displayName:find("-", 1, true) and type(_G.GetRealmName) == "function" then
          local realm = _G.GetRealmName()
          if type(realm) == "string" and realm ~= "" then displayName = displayName .. "-" .. realm end
        end
        fallback[#fallback + 1] = {
          displayName = displayName,
          memberKey = identity and identity.CanonicalMemberKey and identity.CanonicalMemberKey(name)
            or string.lower(displayName),
          rankName = rankName, rankIndex = rankIndex,
        }
      end
    end
    if #fallback > 0 then rosterMembers = fallback end
  end
  if not rosterMembers then return { state = "loading", rows = {} } end
  local rows = {}
  local memberKeyCounts = {}
  local needle = string.lower(trimText(query or ""))
  local includeBalances = options.deferBalances ~= true or sortKey == "balance"
  local balanceStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  for _, member in ipairs(rosterMembers) do
    local displayName, memberKey = member.displayName, member.memberKey
    if type(displayName) == "string" and displayName ~= "" then
      local matches = needle == "" or string.find(string.lower(displayName), needle, 1, true) ~= nil
      if matches then
        rows[#rows + 1] = {
          playerName = displayName,
          memberKey = memberKey,
          guid = nil,
          rankName = type(member.rankName) == "string" and member.rankName ~= "" and member.rankName or "Unknown",
          rankIndex = tonumber(member.rankIndex) or math.huge,
          balance = nil,
          identityAvailable = memberKey ~= nil,
        }
        if memberKey then memberKeyCounts[memberKey] = (memberKeyCounts[memberKey] or 0) + 1 end
      end
    end
  end
  if includeBalances and #rows > 0 then
    local balancePlayers = {}
    for _, row in ipairs(rows) do
      balancePlayers[#balancePlayers + 1] = { playerName = row.playerName, memberKey = row.memberKey }
    end
    if Dibs.Ledger and Dibs.Ledger.GetPlayerHistorySummaries then
      local summariesOK, summaries = pcall(Dibs.Ledger.GetPlayerHistorySummaries, balancePlayers, seasonId)
      if summariesOK and type(summaries) == "table" then
        for index, row in ipairs(rows) do
          local summary = summaries[index]
          if type(summary) == "table" then row.balance = tonumber(summary.balance) end
        end
      end
    end
    for index, row in ipairs(rows) do
      if row.balance == nil and Dibs.Ledger and Dibs.Ledger.GetPlayerHistorySummary then
        local summaryOK, summary = pcall(Dibs.Ledger.GetPlayerHistorySummary, row.playerName, seasonId)
        if summaryOK and type(summary) == "table" then row.balance = tonumber(summary.balance) end
      end
      if row.balance == nil and Dibs.Ledger and Dibs.Ledger.GetBalance then
        local balanceOK, value = pcall(Dibs.Ledger.GetBalance, row.playerName, seasonId)
        if balanceOK then row.balance = tonumber(value) end
      end
      row.balance = row.balance or 0
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dibs-admin-member-balances", balanceStartedAt)
  end
  for _, row in ipairs(rows) do
    if row.memberKey and memberKeyCounts[row.memberKey] > 1 then row.identityAvailable = false end
  end
  sortKey = (sortKey == "rank" or sortKey == "balance") and sortKey or "name"
  if sortKey ~= "rank" and sortKey ~= "balance" then sortKey = "name" end
  table.sort(rows, function(left, right)
    local first, second
    if sortKey == "rank" then first, second = left.rankIndex, right.rankIndex
    elseif sortKey == "balance" then first, second = left.balance, right.balance
    else first, second = string.lower(left.playerName), string.lower(right.playerName) end
    if first == second then first, second = string.lower(left.playerName), string.lower(right.playerName) end
    if descending == true then return first > second end
    return first < second
  end)
  local result = { state = #rows > 0 and "ready" or "empty", rows = rows }
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dibs-admin-roster", renderStartedAt)
  end
  return result
end

function Dibs.OfficerUI.BuildPreDibDetails(seasonId, filter)
  if not canViewOfficerData() then
    return { requests = {}, activeRequestCount = 0, hiddenRequestCount = 0, hidden = true }
  end
  filter = type(filter) == "table" and filter or {}
  local memberNames = getCurrentGuildMemberNames()
  local records = {}
  local hiddenRequestCount = 0
  local requests = Dibs.PreDibs and Dibs.PreDibs.GetHistory and Dibs.PreDibs.GetHistory() or {}
  local activeRequestCount = 0

  for _, request in ipairs(requests) do
    local isActive = request.status == "pending" or request.status == "confirmed"
    if request.seasonId == seasonId then
      local playerName = getCurrentGuildMemberName(memberNames, request.playerName)
      if playerName then
        local searchable = {}
        for key, value in pairs(request) do searchable[key] = value end
        searchable.playerName = playerName
        searchable.request = request
        searchable.isActiveRequest = isActive
        searchable.deliveryState = request.delivery and request.delivery.state
        records[#records + 1] = searchable
      else
        hiddenRequestCount = hiddenRequestCount + 1
      end
    end
  end

  local acquisitions = Dibs.PreDibs and Dibs.PreDibs.GetAcquisitions and Dibs.PreDibs.GetAcquisitions() or {}
  for _, record in ipairs(acquisitions) do
    if record.seasonId == nil or record.seasonId == seasonId then
      local playerName = getCurrentGuildMemberName(memberNames, record.playerName)
      if playerName then
        local searchable = {}
        for key, value in pairs(record) do searchable[key] = value end
        searchable.playerName = playerName
        searchable.status = record.verificationState or "Acquired"
        searchable.historyKind = "Acquired"
        searchable.acquisition = record
        searchable.createdAt = record.acquiredAt or record.createdAt
        searchable.isActiveRequest = false
        records[#records + 1] = searchable
      else
        hiddenRequestCount = hiddenRequestCount + 1
      end
    end
  end

  local filtered, filterError = filterOfficerHistoryRecords(records, filter, {
    queryFields = {
      "itemName", "itemLink", "itemID", "playerName", "source", "status",
      "verificationState", "difficulty", "modeAtCreation", "deliveryState",
      "historyKind", "raidName", "instanceName", "bossName", "encounterName",
    },
    fieldMap = {
      item = { "itemName", "itemLink", "itemID" },
      playerName = { "playerName" },
      raid = { "raidName", "instanceName" },
      boss = { "bossName", "encounterName" },
      status = { "status", "verificationState" },
      source = { "source" },
    },
    timestampFields = { "createdAt", "acquiredAt" },
    identityFields = { "requestId", "acquisitionId" },
  })
  if filterError then
    return {
      requests = {}, activeRequestCount = 0, hiddenRequestCount = hiddenRequestCount,
      filterError = filterError,
    }
  end
  hiddenRequestCount = hiddenRequestCount + (#records - #filtered)

  local result = {}
  for _, record in ipairs(filtered) do
    if record.isActiveRequest then activeRequestCount = activeRequestCount + 1 end
    if record.request then
      local request = record.request
      table.insert(result, formatHistoryDate(request.createdAt) .. " | " .. record.playerName
        .. " | " .. tostring(request.status) .. " | "
        .. tostring(request.itemName or ("Item " .. tostring(request.itemID or "?"))) .. " | "
        .. tostring(request.difficulty or "UNKNOWN") .. " | "
        .. tostring(request.modeAtCreation or "WILD_OPEN") .. " | "
        .. tostring(request.delivery and request.delivery.state or "PENDING"))
    else
      local acquisition = record.acquisition
      table.insert(result, formatHistoryDate(acquisition.acquiredAt) .. " | " .. record.playerName
        .. " | Acquired | Item " .. tostring(acquisition.itemID) .. " | "
        .. tostring(acquisition.difficulty or "UNKNOWN") .. " | "
        .. tostring(acquisition.source or "VAULT"))
    end
  end
  return {
    requests = result, activeRequestCount = activeRequestCount,
    hiddenRequestCount = hiddenRequestCount,
  }
end

function Dibs.OfficerUI.BuildVaultAcquisitionReview(filter)
  filter = type(filter) == "table" and filter or {}
  if not canViewOfficerData() then return { rows = {}, hidden = true, hiddenCount = 0 } end
  local criteria = {}
  for key, value in pairs(filter) do criteria[key] = value end
  criteria.query = filter.query or ""
  criteria.status = filter.verificationState or filter.status or ""
  criteria.seasonId = nil
  local searchableRows, hiddenCount = {}, 0
  local members = getCurrentGuildMemberNames()
  for _, conflict in ipairs(Dibs.PreDibs and Dibs.PreDibs.GetVaultConflicts and Dibs.PreDibs.GetVaultConflicts() or {}) do
    local incoming = conflict.incoming or {}
    local playerName = getCurrentGuildMemberName(members, incoming.playerName)
    if playerName and conflict.status == "REVIEW_REQUIRED"
      and (not filter.seasonId or incoming.seasonId == nil or incoming.seasonId == filter.seasonId) then
      local searchable = {}
      for key, value in pairs(incoming) do searchable[key] = value end
      searchable.acquisitionId = conflict.acquisitionId
      searchable.conflictId = conflict.conflictId
      searchable.playerName = playerName
      searchable.status = conflict.status
      searchable.createdAt = conflict.createdAt
      searchable.conflict = true
      searchable.projection = incoming
      searchable.text = table.concat({ formatHistoryDate(conflict.createdAt), playerName, "CONFLICT_REVIEW_REQUIRED",
        incoming.itemName or ("Item " .. tostring(incoming.itemID)), incoming.source or "VAULT",
        incoming.resetId or "UNKNOWN", incoming.syncState or "SYNCED", "Immutable identity conflict" }, " | ")
      searchableRows[#searchableRows + 1] = searchable
    elseif not playerName then
      hiddenCount = hiddenCount + 1
    end
  end
  for _, record in ipairs(Dibs.PreDibs and Dibs.PreDibs.GetAcquisitions and Dibs.PreDibs.GetAcquisitions() or {}) do
    local playerName = getCurrentGuildMemberName(members, record.playerName)
    if not playerName then
      hiddenCount = hiddenCount + 1
    elseif (not filter.seasonId or record.seasonId == nil or record.seasonId == filter.seasonId) then
      local searchable = {}
      for key, value in pairs(record) do searchable[key] = value end
      searchable.playerName = playerName
      searchable.projection = Dibs.PreDibs.ProjectVaultAcquisition(record, "officer")
      searchable.text = table.concat({ formatHistoryDate(record.acquiredAt or record.createdAt), playerName,
        record.verificationState or "UNVERIFIED", record.itemName or ("Item " .. tostring(record.itemID)),
        record.source or "VAULT", record.resetId or "UNKNOWN", record.syncState or "LOCAL",
        record.review and record.review.reason or "" }, " | ")
      searchableRows[#searchableRows + 1] = searchable
    end
  end
  local filtered, filterError = filterOfficerHistoryRecords(searchableRows, criteria, {
    queryFields = {
      "itemName", "itemLink", "itemID", "playerName", "playerKey", "source",
      "status", "verificationState", "state", "resetId", "syncState",
      "raidName", "instanceName", "bossName", "encounterName",
    },
    fieldMap = {
      item = { "itemName", "itemLink", "itemID" },
      playerName = { "playerName" },
      raid = { "raidName", "instanceName" },
      boss = { "bossName", "encounterName" },
      status = { "status", "verificationState", "state" },
      source = { "source" },
    },
    timestampFields = { "acquiredAt", "createdAt" },
    identityFields = { "acquisitionId", "conflictId" },
  })
  if not filtered then return { rows = {}, hiddenCount = hiddenCount, filterError = filterError } end
  hiddenCount = hiddenCount + (#searchableRows - #filtered)
  local rows = {}
  for _, searchable in ipairs(filtered) do
    rows[#rows + 1] = {
      acquisitionId = searchable.acquisitionId,
      conflictId = searchable.conflictId,
      conflict = searchable.conflict,
      projection = searchable.projection,
      playerName = searchable.playerName,
      text = searchable.text,
    }
  end
  return { rows = rows, hiddenCount = hiddenCount }
end

function Dibs.OfficerUI.BuildVaultMigrationPreview(filter)
  filter = type(filter) == "table" and filter or {}
  return Dibs.OfficerUI.BuildVaultAcquisitionReview({
    seasonId = filter.seasonId, query = filter.query, verificationState = "LEGACY_RECORDED",
  })
end

function Dibs.OfficerUI.ReviewVaultAcquisition(acquisitionId, decision, reason, actor)
  if not canViewOfficerData() then return nil, "GUILD_ADMIN_REQUIRED" end
  local reviewer = actor or (Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
  return Dibs.PreDibs and Dibs.PreDibs.ReviewVaultAcquisition
    and Dibs.PreDibs.ReviewVaultAcquisition(acquisitionId, decision, reviewer, reason)
    or nil, "ACQUISITIONS_UNAVAILABLE"
end

function Dibs.OfficerUI.ResolveVaultConflict(conflictId, decision, reason, actor)
  if not canViewOfficerData() then return nil, "GUILD_ADMIN_REQUIRED" end
  local reviewer = actor or (Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
  return Dibs.PreDibs and Dibs.PreDibs.ResolveVaultConflict
    and Dibs.PreDibs.ResolveVaultConflict(conflictId, decision, reviewer, reason)
    or nil, "CONFLICTS_UNAVAILABLE"
end

---@param view string Officer view identifier.
---@param seasonId string|nil Season scope.
---@param page integer|nil One-based page number.
---@param pageSize integer|nil Bounded page size.
---@param query string|nil Search/filter text.
---@return table page Paged rows and pagination metadata.
function Dibs.OfficerUI.GetPagedView(view, seasonId, page, pageSize, query, statusFilter, ledgerId)
  if not canViewOfficerData() then
    return emptyOfficerPage(view, query)
  end
  local selectedView = view == "actions" and "actions" or (view == "automaticDibs" and "automaticDibs" or (view == "predibs" and "predibs" or (view == "vault" and "vault" or "players")))
  local structuredFilter = {}
  if type(statusFilter) == "table" then
    for key, value in pairs(statusFilter) do structuredFilter[key] = value end
  end
  if type(query) == "table" then
    for key, value in pairs(query) do structuredFilter[key] = value end
    query = query.query or structuredFilter.query
  elseif query ~= nil then
    structuredFilter.query = query
  end
  if type(statusFilter) == "string" and selectedView == "vault" then
    structuredFilter.verificationState = statusFilter
  end
  local lines, structuredRows, hiddenCount
  local filterError
  if selectedView == "actions" or selectedView == "players" then
    local ledger = Dibs.OfficerUI.BuildLedgerDetails(seasonId, structuredFilter, ledgerId)
    lines = selectedView == "actions" and ledger.actions or ledger.players
    hiddenCount = ledger.hiddenTransactionCount
    filterError = ledger.filterError
  elseif selectedView == "automaticDibs" then
    local automatic = Dibs.OfficerUI.BuildAutomaticAllocationDetails(seasonId)
    lines = automatic.allocations
    structuredRows = automatic.rows or {}
    hiddenCount = automatic.hiddenTransactionCount
  elseif selectedView == "predibs" then
    local preDibs = Dibs.OfficerUI.BuildPreDibDetails(seasonId, structuredFilter)
    lines = preDibs.requests
    hiddenCount = preDibs.hiddenRequestCount
    filterError = preDibs.filterError
  else
    structuredFilter.seasonId = seasonId
    if structuredFilter.verificationState == nil then
      structuredFilter.verificationState = structuredFilter.status
    end
    local vault = Dibs.OfficerUI.BuildVaultAcquisitionReview(structuredFilter)
    structuredRows = vault.rows or {}
    lines = {}
    for _, row in ipairs(structuredRows) do lines[#lines + 1] = row.text end
    hiddenCount = vault.hiddenCount
    filterError = vault.filterError
  end
  local emptyText = selectedView == "actions" and "No history for this season."
    or (selectedView == "automaticDibs" and "No automatic Dibs allocations for this season."
    or (selectedView == "predibs" and "No pre-Dibs for this season."
      or (selectedView == "vault" and "No Great Vault records for this season." or "No player activity for this season.")))
  local title = selectedView == "actions" and "Actions"
    or (selectedView == "automaticDibs" and "Automatic Dibs"
    or (selectedView == "predibs" and "Pre-Dibs" or (selectedView == "vault" and "Vault Review" or "Players")))
  local needle = string.lower(tostring(query or ""))
  if selectedView == "automaticDibs" and needle ~= "" then
    local filtered, filteredRows = {}, {}
    for originalIndex, line in ipairs(lines) do
      if string.find(string.lower(line), needle, 1, true) then
        table.insert(filtered, line)
        if selectedView == "automaticDibs" then table.insert(filteredRows, structuredRows[originalIndex]) end
      end
    end
    lines = filtered
    if selectedView == "automaticDibs" then structuredRows = filteredRows end
  end
  local size = math.max(1, tonumber(pageSize) or 8)
  local totalPages = math.max(1, math.ceil(#lines / size))
  local currentPage = math.max(1, math.min(tonumber(page) or 1, totalPages))
  local first = ((currentPage - 1) * size) + 1
  local visible = {}
  local visibleRows = {}
  for index = first, math.min(first + size - 1, #lines) do
    table.insert(visible, lines[index])
    if selectedView == "automaticDibs" and structuredRows[index] then table.insert(visibleRows, structuredRows[index]) end
  end
  if #visible == 0 then
    visible[1] = filterError and officerHistoryFilterErrorText(filterError)
      or (hasOfficerHistoryFilters(structuredFilter) and ((Dibs.L or {}).HISTORY_FILTER_NO_RESULTS or "No history records match these filters."))
      or emptyText
  end

  return {
    title = title,
    lines = visible,
    rows = visibleRows,
    page = currentPage,
    totalPages = totalPages,
    totalCount = #lines,
    query = needle,
    hiddenCount = hiddenCount,
    filterError = filterError,
    sourceRows = selectedView == "vault" and structuredRows or nil,
  }
end

function Dibs.OfficerUI.BuildSeasonStatistics(seasonId, ledgerId, includeRecentActivity,
  activeLedgerIdForRequests, requestHistoryOverride, resolvedDatabase, activitySummary)
  local authorizationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  if not canViewOfficerData() then
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "statistics-summary-authorization", authorizationStartedAt)
    end
    return {
      players = 0,
      transactions = 0,
      granted = 0,
      used = 0,
      awards = 0,
      corrections = 0,
      activePreDibs = 0,
      fairness = { awardCount = {}, meanAwards = 0, medianAwards = 0, minAwards = 0, maxAwards = 0 },
      hidden = true,
    }
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "statistics-summary-authorization", authorizationStartedAt)
  end
  local cacheKeyStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local activeLedgerId = ledgerId or (Dibs.Ledger and Dibs.Ledger.GetActiveLedgerId and Dibs.Ledger.GetActiveLedgerId())
  local activeSeasonId = seasonId or (Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId())
  local database = type(resolvedDatabase) == "table" and resolvedDatabase
    or (Dibs.GetDB and Dibs.GetDB() or _G.DibsDB)
  local revision = Dibs.Ledger and Dibs.Ledger.GetDataRevision
    and Dibs.Ledger.GetDataRevision(activeLedgerId, database)
  local generation = Dibs.Identity and Dibs.Identity.GetInvalidationGeneration and Dibs.Identity.GetInvalidationGeneration()
  local cache = cachedSeasonStatistics
  local cacheMatches = cache and cache.database == database and cache.ledgerId == activeLedgerId
    and cache.seasonId == activeSeasonId and cache.ledgerRevision == revision
    and cache.rosterGeneration == generation
  local needsRecentActivity = includeRecentActivity == true
    and (not cacheMatches or type(cache.recentTransactions) ~= "table")
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "statistics-summary-cache-key", cacheKeyStartedAt)
  end
  local summaryRebuildStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  if not cacheMatches or needsRecentActivity then
    local memberNames = getCurrentGuildMemberNames()
    local metrics = type(activitySummary) == "table" and includeRecentActivity ~= true and activitySummary
    if not metrics then
      metrics = Dibs.Ledger and Dibs.Ledger.GetSeasonActivitySummary
        and Dibs.Ledger.GetSeasonActivitySummary(activeSeasonId, activeLedgerId, function(playerName)
          return getCurrentGuildMemberName(memberNames, playerName)
        end, includeRecentActivity == true and 5 or nil, database) or { transactions = 0, players = 0,
          granted = 0, used = 0, awards = 0, corrections = 0, awardCount = {}, recentTransactions = {} }
    end
    local awardCount = metrics.awardCount or {}
    local awardValues = {}
    for _, count in pairs(awardCount) do awardValues[#awardValues + 1] = count end
    table.sort(awardValues)
    local awardTotal = 0
    for _, count in ipairs(awardValues) do awardTotal = awardTotal + count end
    local median = 0
    if #awardValues > 0 then
      local middle = math.floor((#awardValues + 1) / 2)
      median = #awardValues % 2 == 1 and awardValues[middle] or (awardValues[middle] + awardValues[middle + 1]) / 2
    end
    if cacheMatches then
      cache.recentTransactions = metrics.recentTransactions or {}
    else
      cachedSeasonStatistics = {
        database = database, ledgerId = activeLedgerId, seasonId = activeSeasonId, ledgerRevision = revision,
        rosterGeneration = generation, players = metrics.players or 0, transactions = metrics.transactions or 0,
        granted = metrics.granted or 0, used = metrics.used or 0, awards = metrics.awards or 0,
        corrections = metrics.corrections or 0,
        awardCount = awardCount,
        meanAwards = #awardValues > 0 and awardTotal / #awardValues or 0,
        medianAwards = median, minAwards = awardValues[1] or 0, maxAwards = awardValues[#awardValues] or 0,
        recentTransactions = includeRecentActivity == true and (metrics.recentTransactions or {}) or nil,
      }
      cache = cachedSeasonStatistics
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "statistics-summary-cache-rebuild", summaryRebuildStartedAt)
  end

  activeLedgerIdForRequests = activeLedgerIdForRequests or (Dibs.Ledger and Dibs.Ledger.GetActiveLedgerId
    and Dibs.Ledger.GetActiveLedgerId() or nil)
  local historyRevision = Dibs.PreDibs and Dibs.PreDibs.GetHistoryRevisionFast
    and Dibs.PreDibs.GetHistoryRevisionFast(activeLedgerIdForRequests) or nil
  local rosterGeneration = Dibs.Identity and Dibs.Identity.GetInvalidationGeneration
    and Dibs.Identity.GetInvalidationGeneration() or nil
  local activeCache = cachedDashboardActivePreDibs
  local activePredibStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  if not activeCache or activeCache.seasonId ~= activeSeasonId
    or activeCache.ledgerId ~= activeLedgerIdForRequests
    or activeCache.historyRevision ~= historyRevision
    or activeCache.rosterGeneration ~= rosterGeneration then
    local memberNames = getCurrentGuildMemberNames()
    local activeCount = 0
    local requestHistory = requestHistoryOverride or (Dibs.PreDibs and Dibs.PreDibs.GetHistory
      and Dibs.PreDibs.GetHistory(activeLedgerIdForRequests)) or {}
    for _, request in ipairs(requestHistory) do
      if request.seasonId == activeSeasonId
        and (request.status == "pending" or request.status == "confirmed")
        and getCurrentGuildMemberName(memberNames, request.playerName) then
        activeCount = activeCount + 1
      end
    end
    cachedDashboardActivePreDibs = {
      seasonId = activeSeasonId, ledgerId = activeLedgerIdForRequests,
      historyRevision = historyRevision, rosterGeneration = rosterGeneration,
      count = activeCount,
    }
    activeCache = cachedDashboardActivePreDibs
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "statistics-active-predib-projection", activePredibStartedAt)
  end
  local resultProjectionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local activePreDibs = activeCache.count
  local awardCount = {}
  for player, count in pairs(cache.awardCount) do awardCount[player] = count end
  local result = {
    players = cache.players,
    transactions = cache.transactions,
    granted = cache.granted,
    used = cache.used,
    awards = cache.awards,
    corrections = cache.corrections,
    activePreDibs = activePreDibs,
    fairness = {
      awardCount = awardCount,
      meanAwards = cache.meanAwards,
      medianAwards = cache.medianAwards,
      minAwards = cache.minAwards,
      maxAwards = cache.maxAwards,
    },
    recentTransactions = cache.recentTransactions,
  }
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "statistics-summary-result-projection", resultProjectionStartedAt)
  end
  return result
end

function Dibs.OfficerUI.BuildPlayerPeriodStatistics(seasonId, criteria, resolvedDatabase)
  local empty = {
    status = "UNAVAILABLE",
    rows = {},
    count = 0,
    undatedExcluded = 0,
    unmatchedPlayers = 0,
  }
  if not canViewOfficerData() then
    empty.status = "DENIED"
    return empty
  end
  if not Dibs.Ledger or type(Dibs.Ledger.GetTransactions) ~= "function" then
    empty.reason = "LEDGER_UNAVAILABLE"
    return empty
  end
  local filters = Dibs.HistoryFilters
  if not filters or type(filters.FilterRecords) ~= "function" then
    empty.reason = "FILTER_UNAVAILABLE"
    return empty
  end
  criteria = type(criteria) == "table" and criteria or {}
  local fromDate, toDate = tostring(criteria.fromDate or ""), tostring(criteria.toDate or "")
  local _, filterError = filters.FilterRecords({}, {
    fromDate = fromDate,
    toDate = toDate,
  }, {
    timestampFields = { "createdAt", "timestamp" },
    identityFields = { "transactionId", "id" },
  })
  if filterError then
    empty.status = "INVALID_RANGE"
    empty.reason = filterError
    return empty
  end

  local memberNames = getCurrentGuildMemberNames()
  local database = type(resolvedDatabase) == "table" and resolvedDatabase
    or (Dibs.GetDB and Dibs.GetDB() or _G.DibsDB)
  local rowsByPlayer = {}
  local function rowForDisplayName(displayName)
    if displayName == nil or tostring(displayName) == "" then return nil end
    local key = string.lower(tostring(displayName))
    local row = rowsByPlayer[key]
    if not row then
      row = { playerName = tostring(displayName), transactions = 0, awards = 0, grantedDibs = 0,
        usedDibs = 0, corrections = 0, undatedExcluded = 0, partial = false }
      rowsByPlayer[key] = row
    end
    return row
  end

  if memberNames then
    for _, memberName in pairs(memberNames) do rowForDisplayName(memberName) end
  end

  local fromTimestamp, toTimestamp
  if fromDate:match("%S") then fromTimestamp = filters.ParseDate(fromDate) end
  if toDate:match("%S") then local _, endExclusive = filters.ParseDate(toDate); toTimestamp = endExclusive end
  local aggregateStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  local transactionCount, undatedExcluded, unmatchedPlayers
  if not Dibs.Ledger or type(Dibs.Ledger.GetSeasonPlayerActivity) ~= "function" then
    empty.reason = "LEDGER_UNAVAILABLE"
    return empty
  end
  local ok, aggregateRows, count, undated, unmatched, seasonSummary, activeLedgerId = pcall(Dibs.Ledger.GetSeasonPlayerActivity,
    seasonId, nil, function(playerName)
      if playerName == nil or tostring(playerName) == "" then return nil end
      if memberNames then return getCurrentGuildMemberName(memberNames, playerName) end
      return tostring(playerName)
    end, fromTimestamp, toTimestamp, database)
  if not ok or type(aggregateRows) ~= "table" then
    empty.reason = "LEDGER_UNAVAILABLE"
    return empty
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "player-period-aggregate", aggregateStartedAt)
  end
  for key, aggregate in pairs(aggregateRows) do rowsByPlayer[key] = aggregate end
  transactionCount, undatedExcluded, unmatchedPlayers = count or 0, undated or 0, unmatched or 0

  local rows = {}
  for _, row in pairs(rowsByPlayer) do rows[#rows + 1] = row end
  table.sort(rows, function(first, second)
    return string.lower(first.playerName) < string.lower(second.playerName)
  end)
  return {
    status = "READY",
    rows = rows,
    count = transactionCount,
    undatedExcluded = undatedExcluded,
    unmatchedPlayers = unmatchedPlayers,
    rosterAvailable = memberNames ~= nil,
    seasonSummary = seasonSummary,
    database = database,
    ledgerId = activeLedgerId,
    fromDate = fromDate,
    toDate = toDate,
  }
end

local function guildMemberOnline(displayName)
  if not displayName or type(_G.GetNumGuildMembers) ~= "function" or type(_G.GetGuildRosterInfo) ~= "function" then
    return nil
  end
  local okCount, memberCount = pcall(_G.GetNumGuildMembers)
  if not okCount then return nil end
  local targetName = string.lower(tostring(displayName))
  local targetShortName = targetName:match("^([^-]+)")
  local shortMatch
  for index = 1, tonumber(memberCount) or 0 do
    local ok, roster = pcall(function() return { _G.GetGuildRosterInfo(index) } end)
    local name = ok and roster[1]
    if name then
      local rosterName = string.lower(tostring(name))
      if rosterName == targetName then
        local online = roster[9]
        if online == nil then return nil end
        return online == true or online == 1
      end
      if targetShortName and rosterName:match("^([^-]+)") == targetShortName then
        if shortMatch then return nil end
        shortMatch = roster
      end
    end
  end
  if shortMatch then
    local online = shortMatch[9]
    if online == nil then return nil end
    return online == true or online == 1
  end
  return nil
end

local function dashboardStatus(label, explanation, technical, tone, memberName)
  return { label = label, explanation = explanation, technical = technical, tone = tone, memberName = memberName }
end

local function syncDashboardStatus(status)
  status = status or {}
  local state = status.state or status.status
  if state == "SYNC_BEHIND" or status.syncBehind == true then return dashboardStatus("Behind / Synchronizing", "The guild ledger is catching up.", status, "warning") end
  if state == "SYNC_UNAVAILABLE" then return dashboardStatus("Unavailable", "Synchronization is unavailable.", status, "danger") end
  if state == "SYNC_READY" then return dashboardStatus("Ready", "Synchronization is ready.", status, "success") end
  return dashboardStatus("Verification unavailable", (Dibs.L or {}).DASHBOARD_SYNC_UNKNOWN_HELP or "Synchronization status could not be verified.", status, "warning")
end

local function coordinatorDashboardStatus(authority)
  authority = authority or {}
  local state = authority.state or "LEGACY_LOCAL"
  local coordinatorName = authority.coordinator and tostring(authority.coordinator.displayName or "") or ""
  local memberName = coordinatorName ~= "" and coordinatorName or nil
  if state == "RECOVERY_PENDING" then
    return dashboardStatus("Recovery in progress", "Coordinator recovery is in progress.", authority, "warning", memberName)
  end
  if state == "COORDINATOR_UNAVAILABLE" then
    return dashboardStatus("Unavailable", "The coordinator is unavailable.", authority, "danger", memberName)
  end
  if state == "ACTIVE" then
    local online = guildMemberOnline(memberName)
    if online == true then
      return dashboardStatus("Online", "Coordinator authority is active and " .. memberName .. " is online.",
        authority, "success", memberName)
    end
    if online == false then
      return dashboardStatus("Offline", "Coordinator authority is active, but " .. memberName .. " is offline.",
        authority, "warning", memberName)
    end
    return dashboardStatus("Presence unknown", memberName and (memberName .. " holds active coordinator authority; online presence is unknown or unavailable before the roster loads.")
      or "Coordinator authority is active; online presence is unavailable.", authority, "warning", memberName)
  end
  return dashboardStatus("Local only", "No distributed coordinator is active.", authority, "warning", memberName)
end

local function rclootCouncilDashboardStatus(status)
  status = status or {}
  local availability = status.availability or status.status
  if availability == "degraded" then return dashboardStatus("Degraded", "RCLootCouncil is available with limitations.", status, "warning") end
  if availability == "operational" or availability == "ready" then return dashboardStatus("Operational", "RCLootCouncil is operational.", status, "success") end
  return dashboardStatus("Unavailable", (Dibs.L or {}).DASHBOARD_RC_OPTIONAL_HELP or "Optional RCLootCouncil integration is unavailable. Standalone Dibs remains available.", status, "info")
end

local function buildDashboardPreDibBossGroups(seasonId, requestHistory, ledgerId, historyRevision)
  local activeRequests, pendingRequestCount
  local cached = cachedDashboardPreDibsRequests
  if historyRevision ~= nil and cached and cached.requests == requestHistory
    and cached.seasonId == seasonId and cached.ledgerId == ledgerId
    and cached.historyRevision == historyRevision then
    activeRequests, pendingRequestCount = cached.activeRequests, cached.pendingRequestCount
  else
    activeRequests, pendingRequestCount = {}, 0
    for _, request in ipairs(requestHistory or {}) do
      if tostring(request.seasonId) == tostring(seasonId) then
        if request.status == "pending" then pendingRequestCount = pendingRequestCount + 1 end
        if request.status == "pending" or request.status == "confirmed" then
          activeRequests[#activeRequests + 1] = request
        end
      end
    end
    if historyRevision ~= nil then
      cachedDashboardPreDibsRequests = {
        requests = requestHistory, seasonId = seasonId, ledgerId = ledgerId,
        historyRevision = historyRevision, activeRequests = activeRequests,
        pendingRequestCount = pendingRequestCount,
      }
    end
  end
  if not seasonId then return {}, false, pendingRequestCount end
  if #activeRequests == 0 then
    -- No active request needs item-to-boss mapping; avoid a synchronous scan
    -- of the full Adventure Guide catalog on the common empty dashboard.
    return {}, true, pendingRequestCount
  end
  local journal = Dibs.EncounterJournal
  local catalog, catalogMeta
  if journal and type(journal.GetLootCatalog) == "function" then
    catalog, catalogMeta = journal.GetLootCatalog("", { limit = 3500 })
  end
  local catalogAvailable = type(catalog) == "table"
    and not (type(catalogMeta) == "table" and catalogMeta.available == false)
  local itemById = {}
  for _, item in ipairs(catalog or {}) do
    local itemID = tonumber(item.itemID)
    if itemID and not itemById[itemID] then itemById[itemID] = item end
  end

  local memberNames = getCurrentGuildMemberNames()
  local groupsByKey = {}
  for _, request in ipairs(activeRequests) do
    local playerName = getCurrentGuildMemberName(memberNames, request.playerName)
    if playerName then
      local item = itemById[tonumber(request.itemID)]
      local encounterID = item and tonumber(item.encounterID) or nil
      local instanceID = item and tonumber(item.instanceID) or nil
      local groupKey = encounterID and (tostring(encounterID) .. "|" .. tostring(instanceID or "")) or "unmapped"
      local group = groupsByKey[groupKey]
      if not group then
        group = {
          encounterID = encounterID,
          instanceID = instanceID,
          encounterName = item and tostring(item.bossName or "") or "",
          instanceName = item and tostring(item.instanceName or "") or "",
          rows = {},
          activeRequestCount = 0,
        }
        if group.encounterName == "" then
          group.encounterName = catalogAvailable and "Boss unavailable" or "Boss catalog unavailable"
        end
        groupsByKey[groupKey] = group
      end
      group.rows[#group.rows + 1] = {
        itemID = tonumber(request.itemID),
        itemName = tostring(request.itemName or (item and item.itemName) or ("Item " .. tostring(request.itemID or "?"))),
        playerName = playerName,
        difficulty = tostring(request.difficulty or "UNKNOWN"),
        status = tostring(request.status),
        createdAt = tonumber(request.createdAt) or 0,
      }
    end
  end

  local groups = {}
  for _, group in pairs(groupsByKey) do
    table.sort(group.rows, function(left, right)
      if left.createdAt ~= right.createdAt then return left.createdAt > right.createdAt end
      local leftKey = string.lower(left.itemName) .. "|" .. string.lower(left.playerName)
      local rightKey = string.lower(right.itemName) .. "|" .. string.lower(right.playerName)
      return leftKey < rightKey
    end)
    group.activeRequestCount = #group.rows
    group.moreCount = math.max(0, group.activeRequestCount - 5)
    local visibleRows = {}
    for index = 1, math.min(5, group.activeRequestCount) do
      visibleRows[index] = group.rows[index]
    end
    group.rows = visibleRows
    groups[#groups + 1] = group
  end
  table.sort(groups, function(left, right)
    local leftKey = string.lower(left.instanceName) .. "|" .. string.lower(left.encounterName)
    local rightKey = string.lower(right.instanceName) .. "|" .. string.lower(right.encounterName)
    return leftKey < rightKey
  end)
  return groups, catalogAvailable, pendingRequestCount
end

-- The dashboard only needs a few newest Pre-Dibs lines. Avoid routing this
-- bounded fallback through BuildPreDibDetails, which copies every historical
-- request/acquisition and sorts the full projection.
local function buildRecentPreDibActivity(seasonId, limit, requests)
  local rosterStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local memberNames = getCurrentGuildMemberNames()
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-predibs-roster", rosterStartedAt)
  end
  local recent, sequence = {}, 0
  local function add(record, isAcquisition)
    if type(record) ~= "table" then return end
    if isAcquisition then
      if record.seasonId ~= nil and record.seasonId ~= seasonId then return end
    elseif record.seasonId ~= seasonId then
      return
    end
    local playerName = getCurrentGuildMemberName(memberNames, record.playerName)
    if not playerName then return end
    sequence = sequence + 1
    local timestamp = isAcquisition and tonumber(record.acquiredAt or record.createdAt)
      or tonumber(record.createdAt or record.acquiredAt)
    local identity = tostring(record.requestId or record.acquisitionId or "")
    local candidate = {
      record = record, playerName = playerName, acquisition = isAcquisition,
      timestamp = timestamp or 0, identity = identity, sequence = sequence,
    }
    local insertAt = #recent + 1
    for index, current in ipairs(recent) do
      if candidate.timestamp > current.timestamp
        or (candidate.timestamp == current.timestamp and candidate.identity < current.identity)
        or (candidate.timestamp == current.timestamp and candidate.identity == current.identity
          and candidate.sequence < current.sequence) then
        insertAt = index
        break
      end
    end
    if insertAt <= limit then
      table.insert(recent, insertAt, candidate)
      if #recent > limit then table.remove(recent) end
    end
  end

  requests = type(requests) == "table" and requests or {}
  local requestScanStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  for _, request in ipairs(requests) do
    add(request, false)
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-predibs-request-scan", requestScanStartedAt)
  end
  local acquisitionReadStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local acquisitions
  if Dibs.PreDibs and type(Dibs.PreDibs.GetAcquisitionsSnapshotFast) == "function" then
    acquisitions = Dibs.PreDibs.GetAcquisitionsSnapshotFast()
  end
  if type(acquisitions) ~= "table" then
    acquisitions = Dibs.PreDibs and Dibs.PreDibs.GetAcquisitions
      and Dibs.PreDibs.GetAcquisitions() or {}
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-predibs-acquisition-read", acquisitionReadStartedAt)
  end
  local acquisitionScanStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  for _, acquisition in ipairs(acquisitions) do
    add(acquisition, true)
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-predibs-acquisition-scan", acquisitionScanStartedAt)
  end

  local formatStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local lines = {}
  for _, entry in ipairs(recent) do
    local record = entry.record
    if entry.acquisition then
      lines[#lines + 1] = formatHistoryDate(record.acquiredAt) .. " | " .. entry.playerName
        .. " | Acquired | Item " .. tostring(record.itemID) .. " | "
        .. tostring(record.difficulty or "UNKNOWN") .. " | " .. tostring(record.source or "VAULT")
    else
      lines[#lines + 1] = formatHistoryDate(record.createdAt) .. " | " .. entry.playerName
        .. " | " .. tostring(record.status) .. " | "
        .. tostring(record.itemName or ("Item " .. tostring(record.itemID or "?"))) .. " | "
        .. tostring(record.difficulty or "UNKNOWN") .. " | " .. tostring(record.modeAtCreation or "WILD_OPEN")
        .. " | " .. tostring(record.delivery and record.delivery.state or "PENDING")
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-predibs-format", formatStartedAt)
  end
  return lines
end

function Dibs.OfficerUI.GetDashboardProjection(dbOverride)
  if not canViewOfficerData() then
    return { hidden = true, role = Dibs.OfficerUI.GetPresentationRole(), provider = "production" }
  end
  local renderStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()

  local contextStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local roleStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local role = Dibs.OfficerUI.GetPresentationRole()
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-role", roleStartedAt)
  end
  local sandboxStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local sandboxStatus = Dibs.DeveloperSandbox and Dibs.DeveloperSandbox.GetStatus and Dibs.DeveloperSandbox.GetStatus() or {}
  local provider = sandboxStatus.active and "sandbox" or "production"
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-sandbox", sandboxStartedAt)
  end
  local databaseStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local database = type(dbOverride) == "table" and dbOverride
    or Dibs.GetDB and Dibs.GetDB() or _G.DibsDB
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-database", databaseStartedAt)
  end
  local seasonStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local season = Dibs.Seasons and Dibs.Seasons.GetCurrent and Dibs.Seasons.GetCurrent(database) or nil
  local seasonId = season and season.id or nil
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-season", seasonStartedAt)
  end
  local multiLedger = Dibs.MultiLedger
  local activeLedgerStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local activeLedgerId = multiLedger and type(multiLedger.GetActiveLedgerId) == "function"
    and multiLedger.GetActiveLedgerId(database) or (Dibs.Ledger and Dibs.Ledger.GetActiveLedgerId
      and Dibs.Ledger.GetActiveLedgerId(database)) or nil
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-active-ledger", activeLedgerStartedAt)
  end
  local viewLedgerStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local viewLedgerId = multiLedger and type(multiLedger.GetViewLedgerId) == "function"
    and multiLedger.GetViewLedgerId(database) or activeLedgerId
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-view-ledger", viewLedgerStartedAt)
  end
  local ledgerChoicesStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local ledgerChoices = multiLedger and type(multiLedger.GetLedgers) == "function"
    and multiLedger.GetLedgers({ includeTransactionCount = false }, database) or {}
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-ledger-choices", ledgerChoicesStartedAt)
  end
  local viewingOtherLedger = viewLedgerId ~= activeLedgerId
  local requestLedgerId = activeLedgerId
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-context-ledger", contextStartedAt)
  end
  local preDibReadStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local historyRevision = Dibs.PreDibs and Dibs.PreDibs.GetHistoryRevisionFast
    and Dibs.PreDibs.GetHistoryRevisionFast(requestLedgerId) or nil
  local requestHistory = Dibs.PreDibs and Dibs.PreDibs.GetHistory
    and Dibs.PreDibs.GetHistory(requestLedgerId) or {}
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-predibs-history-read", preDibReadStartedAt)
  end
  local statisticsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  local statistics = Dibs.OfficerUI.BuildSeasonStatistics(seasonId, viewLedgerId, true,
    requestLedgerId, requestHistory, database)
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "season-statistics", statisticsStartedAt)
  end
  local fairness = statistics.fairness or {}
  local awardRecipients = 0
  for _ in pairs(fairness.awardCount or {}) do awardRecipients = awardRecipients + 1 end
  local preDibGroupsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  local preDibBossGroups, preDibCatalogAvailable, pendingRequests =
    buildDashboardPreDibBossGroups(seasonId, requestHistory, requestLedgerId, historyRevision)
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-predib-groups", preDibGroupsStartedAt)
  end
  local syncStatusStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local getSyncStatus = Dibs.Sync and (Dibs.Sync.GetStatusSummary or Dibs.Sync.GetStatus)
  local sync = getSyncStatus and getSyncStatus() or {}
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-sync-status", syncStatusStartedAt)
  end
  local authorityStatusStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local authority = Dibs.Governance and Dibs.Governance.GetAuthorityState
    and Dibs.Governance.GetAuthorityState(database) or {}
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-authority-status", authorityStatusStartedAt)
  end
  local rcStatusStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local rc = Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetLocalStatus and Dibs.RCLootCouncil.GetLocalStatus() or {}
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-rclootcouncil-status", rcStatusStartedAt)
  end
  local encounterStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local currentBossPreDibs = { state = "idle", rows = {}, activeRequestCount = 0, message = "No active boss encounter." }
  if not seasonId then
    currentBossPreDibs = { state = "unavailable", rows = {}, activeRequestCount = 0, message = "No active season." }
  elseif Dibs.EncounterJournal and type(Dibs.EncounterJournal.GetActiveEncounter) == "function" then
    local encounter = Dibs.EncounterJournal.GetActiveEncounter()
    if type(encounter) == "table" and tonumber(encounter.encounterID) then
      currentBossPreDibs = {
        state = "empty",
        encounterID = tonumber(encounter.encounterID),
        encounterName = tostring(encounter.encounterName or ("Encounter " .. tostring(encounter.encounterID))),
        instanceName = encounter.instanceName,
        rows = {},
        activeRequestCount = 0,
        message = "No active Pre-Dibs for this boss.",
      }
      local currentGroup
      for _, group in ipairs(preDibBossGroups) do
        if group.encounterID == currentBossPreDibs.encounterID
          and (not tonumber(encounter.instanceID) or not group.instanceID
            or group.instanceID == tonumber(encounter.instanceID)) then
          currentGroup = group
          break
        end
      end
      if not preDibCatalogAvailable then
        currentBossPreDibs.state = "unavailable"
        currentBossPreDibs.message = "Encounter Journal loot data is unavailable."
      elseif currentGroup then
        currentBossPreDibs.rows = currentGroup.rows
        currentBossPreDibs.activeRequestCount = currentGroup.activeRequestCount
        currentBossPreDibs.state = currentBossPreDibs.activeRequestCount > 0 and "ready" or "empty"
        if currentBossPreDibs.activeRequestCount > 0 then
          currentBossPreDibs.message = tostring(currentBossPreDibs.activeRequestCount) .. " active Pre-Dib(s) for this boss."
        end
      end
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-encounter-projection", encounterStartedAt)
  end
  local recent = {}
  local recentStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  local ledgerRevision = Dibs.Ledger and Dibs.Ledger.GetDataRevision
    and Dibs.Ledger.GetDataRevision(viewLedgerId, database) or nil
  local rosterGeneration = Dibs.Identity and Dibs.Identity.GetInvalidationGeneration
    and Dibs.Identity.GetInvalidationGeneration() or nil
  local recentCache = cachedDashboardRecentActivity
  local cacheable = ledgerRevision ~= nil and rosterGeneration ~= nil and historyRevision ~= nil
  local cacheMatches = cacheable and recentCache
    and recentCache.seasonId == seasonId and recentCache.ledgerId == viewLedgerId
    and recentCache.ledgerRevision == ledgerRevision
    and recentCache.rosterGeneration == rosterGeneration
    and recentCache.requestLedgerId == requestLedgerId
    and recentCache.historyRevision == historyRevision
  if cacheMatches then
    for index, line in ipairs(recentCache.lines) do recent[index] = line end
  else
    local recentBuildStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
    local recentQueryStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local recentTransactions = statistics.recentTransactions
    local memberNames
    if recentTransactions == nil then
      memberNames = getCurrentGuildMemberNames()
      recentTransactions = Dibs.Ledger and Dibs.Ledger.GetRecentTransactions
        and Dibs.Ledger.GetRecentTransactions(seasonId, 5, viewLedgerId, function(tx)
          return not memberNames or getCurrentGuildMemberName(memberNames,
            tx.playerName or tx.playerKey or tx.playerId) ~= nil
        end) or nil
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-transaction-query", recentQueryStartedAt)
    end
    local recentFormatStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    if recentTransactions then
      for _, tx in ipairs(recentTransactions) do
        local playerName = tx.playerName or getCurrentGuildMemberName(memberNames,
          tx.playerKey or tx.playerId)
        if playerName then
          local amount = tonumber(tx.amount or tx.quantityDelta) or 0
          local sign = amount >= 0 and "+" or ""
          recent[#recent + 1] = formatHistoryDate(tx.createdAt or tx.timestamp) .. " | " .. playerName
            .. " | " .. tostring(tx.type or tx.actionType or "UNKNOWN") .. " | " .. sign .. tostring(amount)
            .. " | " .. tostring(tx.reason or "")
        end
      end
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-transaction-format", recentFormatStartedAt)
    end
    if not recentTransactions then
      local actionFallbackStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      local ledgerPage = Dibs.OfficerUI.GetPagedView("actions", seasonId, 1, 5, nil, nil, viewLedgerId)
      for _, line in ipairs(ledgerPage.lines or {}) do
        if #recent < 5 and line ~= "No history for this season." then recent[#recent + 1] = line end
      end
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-actions-fallback", actionFallbackStartedAt)
      end
    end
    if #recent < 5 then
      local preDibsFallbackStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      local preDibLines = buildRecentPreDibActivity(seasonId, 5 - #recent, requestHistory)
      for _, line in ipairs(preDibLines) do
        if #recent < 5 and line ~= "No pre-Dibs for this season." then recent[#recent + 1] = line end
      end
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "dashboard-recent-predibs-fallback", preDibsFallbackStartedAt)
      end
    end
    if cacheable then
      cachedDashboardRecentActivity = {
        seasonId = seasonId, ledgerId = viewLedgerId, ledgerRevision = ledgerRevision,
        rosterGeneration = rosterGeneration, requestLedgerId = requestLedgerId,
        historyRevision = historyRevision, lines = recent,
      }
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "recent-activity-cache-miss-build", recentBuildStartedAt)
    end
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "recent-activity", recentStartedAt)
  end
  local projectionAssemblyStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
    and Dibs.UIRenderStats.Begin(false)
  local strings = Dibs.L or {}
  local function label(key, fallback) return strings[key] or fallback end
  local persistenceOK, persistence = false, nil
  if type(Dibs.GetPersistenceStatus) == "function" then persistenceOK, persistence = pcall(Dibs.GetPersistenceStatus) end
  local ledgerStatus = season and dashboardStatus(label("DASHBOARD_SEASON_AVAILABLE", "Season available"), label("DASHBOARD_SEASON_AVAILABLE_HELP", "Season data is available. This is not a verification of accounting integrity."), { state = "SEASON_AVAILABLE", seasonId = seasonId })
    or dashboardStatus("Unavailable", "No active season is configured.", { state = "NO_ACTIVE_SEASON" }, "danger")
  if season then ledgerStatus.tone = "success" end
  if season and persistenceOK and type(persistence) == "table" and persistence.readOnly == true then
    ledgerStatus = dashboardStatus(label("DASHBOARD_RECOVERY_REQUIRED", "Recovery required"), label("DASHBOARD_RECOVERY_HELP", "Persistence recovery requires attention. Historical consultation remains available to authorized users."), persistence, "danger")
  elseif season and (not persistenceOK or type(persistence) ~= "table" or persistence.state ~= "VALID") then
    ledgerStatus = dashboardStatus(label("DASHBOARD_VERIFICATION_UNAVAILABLE", "Verification unavailable"), label("DASHBOARD_VERIFICATION_HELP", "Persistence status could not be verified. Open diagnostics before changing accounting data."), {}, "warning")
  end

  local projection = {
    role = role,
    provider = provider,
    authorityOrigin = sandboxStatus.authorityOrigin or "production",
    season = { id = seasonId, name = season and season.name or "No active season" },
    ledgerChoices = ledgerChoices,
    activeLedgerId = activeLedgerId,
    viewLedger = { id = viewLedgerId, readOnly = viewingOtherLedger },
    metrics = {
      activePlayers = statistics.players,
      pendingRequests = pendingRequests,
      activePreDibs = statistics.activePreDibs,
      transactions = statistics.transactions,
      awards = statistics.awards,
      grantedDibs = statistics.granted,
      usedDibs = statistics.used,
      corrections = statistics.corrections,
      awardRecipients = awardRecipients,
      averageAwardsPerRecipient = fairness.meanAwards or 0,
      medianAwardsPerRecipient = fairness.medianAwards or 0,
      maxAwardsPerRecipient = fairness.maxAwards or 0,
    },
    status = {
      ledger = ledgerStatus,
      sync = syncDashboardStatus(sync),
      coordinator = coordinatorDashboardStatus(authority),
      rclootcouncil = rclootCouncilDashboardStatus(rc),
    },
    currentBossPreDibs = currentBossPreDibs,
    preDibBossGroups = preDibBossGroups,
    recentActivity = recent,
    empty = {
      pendingRequests = pendingRequests == 0 and label("DASHBOARD_NO_PENDING", "No pending requests.") or nil,
      activePreDibs = statistics.activePreDibs == 0 and label("DASHBOARD_NO_PREDIBS", "No active Pre-Dibs.") or nil,
      recentActivity = #recent == 0 and label("DASHBOARD_NO_ACTIVITY", "No recent activity.") or nil,
    },
    technical = { sync = sync, coordinator = authority, rclootcouncil = rc },
    capabilities = { governance = role == "gm", manageDibs = true, reviewRequests = true },
  }
  if season and ledgerStatus.tone == "danger" or ledgerStatus.tone == "warning" then
    projection.nextAction = { route = "diagnostics", label = label("DASHBOARD_OPEN_DIAGNOSTICS", "Review data diagnostics"), explanation = ledgerStatus.explanation }
  elseif not season then
    projection.nextAction = { route = "wizard", label = label("DASHBOARD_OPEN_SETUP", "Review guild setup"), explanation = label("DASHBOARD_SETUP_ACTION_HELP", "Continue the existing guided setup and review its remaining prerequisites.") }
  elseif projection.status.sync.tone ~= "success" or projection.status.coordinator.tone ~= "success" then
    projection.nextAction = { route = "sync", label = label("DASHBOARD_OPEN_SYNC", "Review synchronization"), explanation = label("DASHBOARD_SYNC_ACTION_HELP", "Check missing data or coordinator availability. Sending alone does not confirm reception by other members.") }
  elseif pendingRequests > 0 then
    projection.nextAction = { route = "preDibRequests", label = label("DASHBOARD_OPEN_PREDIBS", "Open Pre-Dibs"), explanation = label("DASHBOARD_REVIEW_PREDIBS_HELP", "Review pending Pre-Dibs. A request does not spend Dibs.") }
  else
    projection.nextAction = { route = "setup", label = label("DASHBOARD_OPEN_SETUP", "Review guild setup"), explanation = label("DASHBOARD_SETUP_ACTION_HELP", "Continue the existing guided setup and review its remaining prerequisites.") }
  end
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-projection-assembly", projectionAssemblyStartedAt)
    Dibs.UIRenderStats.Record("Officer data", "dashboard", renderStartedAt)
  end
  return projection
end

local function ledgerDisplayName(ledger)
  if not ledger then return "?" end
  if ledger.name and ledger.name ~= "" then return tostring(ledger.name) end
  return ledger.id == "guild-primary" and "Primary" or tostring(ledger.id)
end

local function renderDashboard(shell, parent, frame, dbOverride)
  local started = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
  local projection = Dibs.OfficerUI.GetDashboardProjection(dbOverride)
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "dashboard-ui-projection", started)
  end
  return Dibs.OfficerDashboard.Render(shell, parent, frame, projection, started)
end

function Dibs.OfficerUI.BuildDashboardDetails(season)
  if not canViewOfficerData() then
    return { "Officer access required." }
  end
  local seasonId = season and season.id or nil
  local statistics = Dibs.OfficerUI.BuildSeasonStatistics(seasonId)
  local actions = Dibs.OfficerUI.GetPagedView("actions", seasonId, 1, 1)
  return {
    "Season: " .. tostring(season and season.name or "None"),
    "Pre-Dib mode: " .. tostring(Dibs.PreDibs and Dibs.PreDibs.GetModePolicy and Dibs.PreDibs.GetModePolicy(seasonId).mode or "WILD_OPEN"),
    "Players active: " .. tostring(statistics.players),
    "Active pre-Dibs: " .. tostring(statistics.activePreDibs),
    "Actions this season: " .. tostring(statistics.transactions),
    "Latest action: " .. tostring(actions.lines[1] or "None"),
  }
end

function Dibs.OfficerUI.SetPreDibMode(seasonId, mode)
  return Dibs.ProtectedActions.Execute("predib.mode.set", nil, { seasonId = seasonId, mode = mode, source = "officer-ui" })
end

function Dibs.OfficerUI.SavePreDibMode(seasonId, mode)
  return Dibs.ProtectedActions.Execute("predib.mode.set", nil, { seasonId = seasonId, mode = mode, source = "officer-ui" })
end

function Dibs.OfficerUI.SaveEligibilityPolicy(payload)
  return Dibs.ProtectedActions.Execute("eligibility.policy.set", nil, payload or {})
end

function Dibs.OfficerUI.ReviewEligibilityRelationship(relationshipId, status, reason)
  return Dibs.ProtectedActions.Execute("eligibility.relationship.review", nil, {
    relationshipId = relationshipId, status = status, reason = reason,
  })
end

function Dibs.OfficerUI.ReviewEligibilityMainChange(changeId, options)
  local payload = { changeId = changeId }
  for key, value in pairs(type(options) == "table" and options or {}) do
    if key ~= "changeId" then payload[key] = value end
  end
  return Dibs.ProtectedActions.Execute("eligibility.main.review", nil, payload)
end

function Dibs.OfficerUI.GetRankChangeDiagnostics()
  if not canViewOfficerData() then
    return { playersWithRankTransitions = 0, totalPlayersInLedger = 0, hidden = true }
  end
  if Dibs.Ledger and type(Dibs.Ledger.GetTransactionDiagnostics) == "function" then
    local summary = Dibs.Ledger.GetTransactionDiagnostics()
    return {
      playersWithRankTransitions = tonumber(summary.playersWithRankTransitions) or 0,
      totalPlayersInLedger = tonumber(summary.totalPlayersInLedger) or 0,
    }
  end
  local transactions = Dibs.Ledger and Dibs.Ledger.GetAllTransactions() or {}
  local playerRanks = {}

  for _, tx in ipairs(transactions) do
    local player = string.lower(tostring(tx.playerName or tx.playerId or tx.playerGuid or "unknown"))
    local rank = tonumber(tx.playerRankIndex or tx.playerRank)
    if rank ~= nil then
      playerRanks[player] = playerRanks[player] or {}
      playerRanks[player][rank] = true
    end
  end

  local changingPlayers = 0
  local totalPlayers = 0
  for _, ranks in pairs(playerRanks) do
    totalPlayers = totalPlayers + 1
    local count = 0
    for _ in pairs(ranks) do
      count = count + 1
    end
    if count > 1 then
      changingPlayers = changingPlayers + 1
    end
  end

  return {
    playersWithRankTransitions = changingPlayers,
    totalPlayersInLedger = totalPlayers,
  }
end

function Dibs.OfficerUI.BuildStatusText(selectedSeason)
  if not canViewOfficerData() then
    return "Officer access required."
  end
  local season = selectedSeason or (Dibs.Seasons and Dibs.Seasons.GetCurrent() or nil)
  local seasons = Dibs.Seasons and Dibs.Seasons.List() or {}
  local transactionDiagnostics = Dibs.Ledger and Dibs.Ledger.GetTransactionDiagnostics
    and Dibs.Ledger.GetTransactionDiagnostics() or nil
  local overview = transactionDiagnostics and { count = tonumber(transactionDiagnostics.transactionCount) or 0 }
    or Dibs.OfficerUI.GetLedgerOverview()
  local rankDiagnostics = Dibs.OfficerUI.GetRankChangeDiagnostics()
  local permissions = Dibs.GetDB().permissions or {}
  local adminCount = 0
  for _ in pairs(permissions.activeStandaloneAdmins or {}) do
    adminCount = adminCount + 1
  end
  local size = Dibs.ImportExport and Dibs.ImportExport.GetSizeDiagnostics and Dibs.ImportExport.GetSizeDiagnostics() or {}
  local formatSize = Dibs.ImportExport and Dibs.ImportExport.FormatSize or tostring

  return "Season selected: " .. tostring(season and season.name or "None") .. "\n" ..
    "Seasons: " .. tostring(#seasons) .. " | Ledger transactions (all seasons): " .. tostring(overview.count) .. "\n" ..
    "Rank transitions: " .. tostring(rankDiagnostics.playersWithRankTransitions) .. "/" .. tostring(rankDiagnostics.totalPlayersInLedger) .. " players\n" ..
    "Standalone admins: " .. tostring(adminCount) .. " (events: " .. tostring(#(permissions.adminEvents or {})) .. ")\n" ..
    "Dibs database: " .. formatSize(size.databaseBytes) .. " | Full backup package: " .. formatSize(size.fullPackageBytes) .. " / " .. formatSize(size.backupLimitBytes) .. "\n" ..
    "Role: " .. tostring(Dibs.Permissions and Dibs.Permissions.GetRole() or "player") .. "\n" ..
    "RCLootCouncil: " .. tostring(Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetAvailability and Dibs.RCLootCouncil.GetAvailability() or "absent")
end

function Dibs.OfficerUI.BuildSynchronizationStatus(dbOverride)
  local status = Dibs.Sync and Dibs.Sync.GetSynchronizationStatus and Dibs.Sync.GetSynchronizationStatus(dbOverride) or {}
  local messages = {}
  if status.operationalPolicyAdopted ~= true then table.insert(messages, (Dibs.L and Dibs.L.SYNC_POLICY_NOT_ADOPTED) or "Guild-wide rules are not active.") end
  if status.lastProtocolMismatch then
    table.insert(messages, string.format((Dibs.L and Dibs.L.SYNC_PROTOCOL_MISMATCH) or "Protocol mismatch with %s.", tostring(status.lastProtocolMismatch.sender or "unknown")))
  end
  if status.lastAddonVersionMismatch then
    local key = status.lastAddonVersionMismatch.reasonCode == "REMOTE_ADDON_VERSION_UNKNOWN" and "SYNC_ADDON_VERSION_UNKNOWN" or "SYNC_ADDON_VERSION_MISMATCH"
    table.insert(messages, string.format((Dibs.L and Dibs.L[key]) or "Addon update required for %s.", tostring(status.lastAddonVersionMismatch.sender or "unknown")))
  end
  return table.concat(messages, "\n")
end

function Dibs.OfficerUI.BuildRankCatalogStatus()
  local catalog = Dibs.Seasons and Dibs.Seasons.GetCatalogSummary and Dibs.Seasons.GetCatalogSummary()
    or (Dibs.Seasons and Dibs.Seasons.GetCatalogState and Dibs.Seasons.GetCatalogState()) or {}
  local revision = tonumber(catalog.catalogRevision) or 0
  if revision < 1 or type(catalog.hash) ~= "string" or catalog.hash == "GENESIS" then
    return "Guild configuration: Not published to SEASON_CATALOG."
  end
  local record = Dibs.Seasons and Dibs.Seasons.GetCatalogRecord and Dibs.Seasons.GetCatalogRecord(revision)
  if not record then return "Guild configuration: Catalog revision unavailable." end
  if Dibs.Sync and Dibs.Sync.IsSyncBehind and Dibs.Sync.IsSyncBehind() then
    return "Guild configuration: Synchronization behind.\nCatalog revision: " .. tostring(revision)
  end
  return "Guild configuration: Synchronized.\nCatalog revision: " .. tostring(revision)
end

function Dibs.OfficerUI.GetSynchronizationPeerPresentation(peer)
  peer = peer or {}
  local strings = Dibs.L or {}
  if peer.online ~= true then
    return {
      label = strings.SYNC_PEER_WAITING_LOGIN or "Waiting for login",
      nextAction = strings.SYNC_PEER_ACTION_LOGIN or "Log in on this character, then retry synchronization.",
      tone = "warning",
    }
  end
  if peer.addonDetected ~= true then
    return {
      label = strings.SYNC_PEER_NO_RESPONSE or "No addon response",
      nextAction = strings.SYNC_PEER_ACTION_RELOAD or "Enable DIBS, reload the UI, then announce presence.",
      tone = "warning",
    }
  end
  if peer.compatibility == "Update required" then
    return {
      label = strings.SYNC_PEER_UPDATE_REQUIRED or "Update required",
      nextAction = strings.SYNC_PEER_ACTION_UPDATE or "Install the current DIBS version on this character.",
      tone = "danger",
    }
  end
  if peer.syncStatus == "Behind" then
    return {
      label = strings.SYNC_PEER_REMOTE_BEHIND or "Remote client behind",
      nextAction = strings.SYNC_PEER_ACTION_RETRY or "Keep both clients online and retry synchronization.",
      tone = "warning",
    }
  end
  if peer.syncStatus == "Local behind" then
    return {
      label = strings.SYNC_PEER_LOCAL_BEHIND or "This client behind",
      nextAction = strings.SYNC_PEER_ACTION_RETRY or "Keep both clients online and retry synchronization.",
      tone = "warning",
    }
  end
  if tostring(peer.baselineStatus or ""):find("^Rejected/") then
    return {
      label = strings.SYNC_PEER_BASELINE_REJECTED or "Baseline rejected",
      nextAction = strings.SYNC_PEER_ACTION_REVIEW_BASELINE or "Review Guild Configuration before retrying synchronization.",
      tone = "danger",
    }
  end
  if peer.syncStatus == "Up to date" then
    return {
      label = strings.SYNC_PEER_SYNCHRONIZED or "Synchronized",
      nextAction = strings.SYNC_PEER_ACTION_NONE or "No action required.",
      tone = "success",
    }
  end
  return {
    label = strings.SYNC_PEER_WAITING_STATUS or "Waiting for status",
    nextAction = strings.SYNC_PEER_ACTION_ANNOUNCE or "Announce presence while both clients are online.",
    tone = "warning",
  }
end

function Dibs.OfficerUI.BuildSynchronizationProjection(rosterScope, options)
  options = type(options) == "table" and options or {}
  local status = Dibs.Sync and Dibs.Sync.GetSynchronizationStatus and Dibs.Sync.GetSynchronizationStatus(options.db) or {}
  local peers, pagination = {}, nil
  if Dibs.Sync and Dibs.Sync.GetPeerStatuses then peers, pagination = Dibs.Sync.GetPeerStatuses(rosterScope, options) end
  local syncState
  if Dibs.Sync and Dibs.Sync.GetStatusSummary then
    syncState = Dibs.Sync.GetStatusSummary() or {}
    syncState.reasons = syncState.state == "SYNC_BEHIND" and Dibs.Sync.GetSyncBehindReasons
      and Dibs.Sync.GetSyncBehindReasons() or {}
  else
    syncState = Dibs.Sync and Dibs.Sync.GetStatus and Dibs.Sync.GetStatus() or {}
  end
  local baselineHash
  if Dibs.HistoricalBaseline and Dibs.HistoricalBaseline.GetBaselineHash then
    baselineHash = Dibs.HistoricalBaseline.GetBaselineHash(options and options.db)
  elseif Dibs.HistoricalBaseline and Dibs.HistoricalBaseline.GetBaseline then
    local baseline = Dibs.HistoricalBaseline.GetBaseline() or {}
    baselineHash = baseline.legacyBaselineHash
  end
  for _, peer in ipairs(peers) do
    peer.presentation = Dibs.OfficerUI.GetSynchronizationPeerPresentation(peer)
  end
  return {
    state = syncState,
    protocolState = Dibs.Sync and Dibs.Sync.GetProtocolState and Dibs.Sync.GetProtocolState() or "Unknown",
    policy = status.operationalPolicyAdopted == true and "Adopted" or "Not adopted",
    seasonCatalogRevision = tonumber(status.seasonCatalogRevision) or 0,
    pendingAwardProposals = tonumber(status.pendingAwardProposals) or 0,
    localBaselineStatus = baselineHash and "Present" or "Missing",
    peers = peers,
    peerCount = pagination and pagination.totalMatches or #peers,
    pagination = pagination,
  }
end

local function formatSyncReasonCodes(codes)
  local labels = {}
  for _, code in ipairs(codes or {}) do labels[#labels + 1] = tostring(code) end
  return #labels > 0 and table.concat(labels, ", ") or "-"
end

-- mode: "VERIFY" rechecks local data, "AUTO" rechecks then re-requests what is
-- still missing, "FORCE" (GM/Officer) resets the local behind flag only.
function Dibs.OfficerUI.FixSynchronization(mode, reason)
  local strings = Dibs.L or {}
  local sync = Dibs.Sync
  if not (sync and sync.RecheckSyncBehind) then
    return { ok = false, message = strings.SYNC_FIX_UNAVAILABLE or "Synchronization repair is unavailable." }
  end
  if mode == "FORCE" then
    local ok, result = sync.ForceClearSyncBehind(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil, reason)
    if not ok then
      return { ok = false, reasonCode = result,
        message = strings.SYNC_FIX_FORCE_DENIED or "Only a Guild Master or Officer can force-clear the synchronization state." }
    end
    return { ok = true, cleared = result, remaining = {},
      message = strings.SYNC_FIX_FORCE_DONE or "Synchronization state cleared locally. Peers will mark this client behind again if data is still missing." }
  end
  local recheck = sync.RecheckSyncBehind()
  if #recheck.remaining == 0 then
    return { ok = true, cleared = recheck.cleared, remaining = {},
      message = strings.SYNC_FIX_RESOLVED or "Synchronization is up to date." }
  end
  if mode == "AUTO" and sync.RequestResync then
    local requested = sync.RequestResync()
    local after = sync.RecheckSyncBehind()
    local cleared = recheck.cleared
    for _, code in ipairs(after.cleared) do cleared[#cleared + 1] = code end
    if #after.remaining == 0 then
      return { ok = true, cleared = cleared, remaining = {}, requested = requested,
        message = strings.SYNC_FIX_RESOLVED or "Synchronization is up to date." }
    end
    return { ok = false, cleared = cleared, remaining = after.remaining, requested = requested,
      message = string.format(strings.SYNC_FIX_REQUESTED or "Missing data requested from online peers (%d request(s)). Still waiting for: %s. Keep an up-to-date Officer online, then verify again.",
        tonumber(requested) or 0, formatSyncReasonCodes(after.remaining)) }
  end
  return { ok = false, cleared = recheck.cleared, remaining = recheck.remaining,
    message = string.format(strings.SYNC_FIX_STILL_BEHIND or "Still waiting for: %s.", formatSyncReasonCodes(recheck.remaining)) }
end

function Dibs.OfficerUI.GetPendingAwardProposals()
  if not canViewOfficerData() or not (Dibs.Governance and Dibs.Governance.GetPendingCoordinatorProposals) then return {} end
  local rows = {}
  for _, proposal in ipairs(Dibs.Governance.GetPendingCoordinatorProposals()) do
    rows[#rows + 1] = {
      proposalId = proposal.proposalId,
      playerName = proposal.playerSnapshot and proposal.playerSnapshot.displayName or "Unknown",
      itemID = proposal.itemID,
      itemLink = proposal.itemLink,
      awardRef = proposal.awardRef,
      submittedBy = proposal.actorSnapshot and proposal.actorSnapshot.displayName,
    }
  end
  return rows
end

function Dibs.OfficerUI.ConfirmPendingAwardProposal(proposalId)
  if not canViewOfficerData() then return { accepted = false, reasonCode = "OFFICER_ACCESS_REQUIRED" } end
  if not (Dibs.Ledger and Dibs.Ledger.CommitAwardProposal) then return { accepted = false, reasonCode = "LEDGER_UNAVAILABLE" } end
  return Dibs.Ledger.CommitAwardProposal({ actor = Dibs.GetPlayerName and Dibs.GetPlayerName() or nil, action = "ledger.use" }, proposalId, {})
end

local function splitPipeLine(line, expected)
  local cells = {}
  for cell in (tostring(line or "") .. "|"):gmatch("(.-)|") do
    table.insert(cells, cell:match("^%s*(.-)%s*$"))
  end
  while #cells < (expected or 1) do table.insert(cells, "") end
  return cells
end

local INSTALLATION_STATE_LABEL = {
  NOT_INITIALIZED = "Not initialized",
  RECONCILIATION_REQUIRED = "Existing data needs review",
  READY_TO_INITIALIZE = "Ready to initialize",
  READY = "Guild ledger active",
  COORDINATOR_UNAVAILABLE = "Coordinator unreachable",
  RECOVERY_REQUIRED = "Recovery required",
  BLOCKED = "Blocked",
}

local function runInstallationAction(frame, action)
  local result = action()
  if result and result.status then
    frame:SetStatus(result.ok and "Guild configuration updated." or ("Setup: " .. tostring(result.reasonCode or "blocked")))
  end
  frame:Refresh()
end

local function ledgerActionFailed(result)
  return type(result) ~= "table" or result.ok ~= true
end

local function renderLedgerManagement(shell, parent, frame, dbOverride)
  if not (Dibs.MultiLedger and type(Dibs.MultiLedger.GetLedgers) == "function") then return end
  local L = Dibs.L or {}
  local ledgers = Dibs.MultiLedger.GetLedgers(nil, dbOverride)
  local isGM = Dibs.Permissions and Dibs.Permissions.IsGM and Dibs.Permissions.IsGM() == true
  local activeLedgerId = Dibs.MultiLedger.GetActiveLedgerId(dbOverride)
  local guildStatus = Dibs.MultiLedger.GetGuildLedgerStatus and Dibs.MultiLedger.GetGuildLedgerStatus(dbOverride) or {}

  Dibs.AceGUI.AddHeader(shell, parent, L.GUILD_LEDGER_LABEL or "Guild active ledger",
    L.GUILD_LEDGER_TOOLTIP or "GM/Officers only. The selected ledger is imposed on every guild member through sync; Pre-Dibs and awards use it.")
  local activeRow = Dibs.AceGUI.AddInlineGroup(shell, parent)
  -- Reuse the ledger metadata already loaded for the management rows. The
  -- dropdown only needs this catalog plus the IDs already resolved above.
  local ledgerValues = Dibs.AceGUI.GetLedgerDropdownValues(ledgers, activeLedgerId, guildStatus.viewLedgerId)
  Dibs.AceGUI.AddLabel(shell, activeRow, string.format(L.SHELL_STATUS_LEDGER_GUILD or "Guild ledger: %s",
    tostring(ledgerValues[activeLedgerId] or activeLedgerId)), false)
  local canSet = Dibs.MultiLedger.CanSetGuildActiveLedger and Dibs.MultiLedger.CanSetGuildActiveLedger() == true
  if canSet then
    local selectedId = frame.ledgerActivationId or activeLedgerId
    local dropdown = Dibs.AceGUI.AddDropdown(shell, activeRow, L.LEDGERS_ACTIVATION_TARGET or "Ledger to activate", ledgerValues, function(value)
      frame.ledgerActivationId = value
      frame.ledgerActivationConfirmId = nil
      frame:Refresh()
    end, 220)
    Dibs.AceGUI.SetValue(dropdown, selectedId)
    local armed = frame.ledgerActivationConfirmId == selectedId
    if armed then
      Dibs.AceGUI.AddLabel(shell, parent, string.format(L.LEDGERS_ACTIVATION_CONFIRM_HELP
        or "Activate %s for the whole guild? Pre-Dibs and awards will use it. Confirmation publishes the choice through guild sync.",
        tostring(ledgerValues[selectedId] or selectedId)), true)
    end
    local activate = Dibs.AceGUI.AddButton(shell, activeRow, armed
      and (L.LEDGERS_ACTIVATION_CONFIRM or "Confirm activation and guild sync")
      or (L.LEDGERS_ACTIVATION_PREPARE or "Activate for guild..."), function()
      if frame.activeTab ~= "installation" then return end
      if not armed then
        frame.ledgerActivationConfirmId = selectedId
        frame.ledgerActivationPreviousId = activeLedgerId
      else
        local ok, reason, sent, syncReason
        if type(InCombatLockdown) == "function" and InCombatLockdown() then
          ok, reason = false, "IN_COMBAT"
        elseif Dibs.MultiLedger.CanSetGuildActiveLedger() ~= true then
          ok, reason = false, "GUILD_ADMIN_REQUIRED"
        elseif frame.ledgerActivationConfirmId ~= selectedId
          or frame.ledgerActivationPreviousId ~= Dibs.MultiLedger.GetActiveLedgerId() then
          ok, reason = false, "STALE_CONFIRMATION"
        else
          ok, reason, sent, syncReason = Dibs.MultiLedger.SetGuildActiveLedger(selectedId)
        end
        frame.ledgerActivationConfirmId = nil
        local message
        if not ok then
          message = string.format(L.GUILD_LEDGER_SET_FAILED or "Unable to set the guild active ledger: %s", tostring(reason))
        elseif sent ~= true then
          message = string.format(L.LEDGERS_ACTIVATION_SYNC_FAILED
            or "Ledger activated locally, but guild sync could not be sent: %s. Confirm activation again to retry.", tostring(syncReason or "SYNC_UNAVAILABLE"))
        else
          message = string.format(L.LEDGERS_ACTIVATION_SENT
            or "Guild active ledger set to %s. Guild sync sent; members will apply it when received.", tostring(ledgerValues[selectedId] or selectedId))
        end
        frame:SetStatus(message)
        Dibs.Message(message)
      end
      frame:Refresh()
    end, 280)
    Dibs.AceGUI.SetDisabled(activate, ledgerValues[selectedId] == nil
      or (type(InCombatLockdown) == "function" and InCombatLockdown()))
    if armed then
      Dibs.AceGUI.AddButton(shell, activeRow, L.LEDGERS_ACTIVATION_CANCEL or "Cancel activation", function()
        frame.ledgerActivationConfirmId = nil
        frame:Refresh()
      end, 150)
    end
  end
  if guildStatus.state == "UNAVAILABLE" then
    Dibs.Midnight.AddStatusBadge(shell, activeRow, "warning", L.SHELL_STATUS_LEDGER_UNAVAILABLE or "Guild ledger unavailable")
  elseif guildStatus.state == "NOT_IMPOSED" then
    Dibs.AceGUI.AddLabel(shell, parent, L.LEDGERS_NOT_IMPOSED
      or "No guild ledger is imposed yet. Select one, then confirm activation and guild sync.", true)
  end

  local approved, pending, archived = {}, {}, {}
  for _, l in ipairs(ledgers) do
    if l.status == "APPROVED" then approved[#approved + 1] = l
    elseif l.status == "PROPOSED" then pending[#pending + 1] = l
    elseif l.status == "ARCHIVED" and not l.isDefault then archived[#archived + 1] = l end
  end

  Dibs.AceGUI.AddHeader(shell, parent, L.LEDGERS_APPROVED_HEADER or "Approved Ledgers",
    L.LEDGERS_APPROVED_HELP or "Archive a ledger before permanently deleting it. The default ledger and the guild active ledger cannot be archived.")
  for _, l in ipairs(approved) do
    local approvedGroup = Dibs.AceGUI.AddInlineGroup(shell, parent)
    local tags = {}
    if l.id == activeLedgerId then tags[#tags + 1] = L.LEDGERS_TAG_ACTIVE or "Active" end
    if l.isDefault then tags[#tags + 1] = L.LEDGERS_TAG_DEFAULT or "Default" end
    Dibs.AceGUI.AddLabel(shell, approvedGroup, string.format("%s%s - %s",
      ledgerDisplayName(l), #tags > 0 and (" [" .. table.concat(tags, ", ") .. "]") or "",
      string.format(L.LEDGERS_TRANSACTION_COUNT or "%d transactions", tonumber(l.transactionCount) or 0)), false)
    if isGM and not l.isDefault and l.id ~= guildStatus.imposedLedgerId then
      local armed = frame.ledgerArchiveConfirmId == l.id
      Dibs.AceGUI.AddButton(shell, approvedGroup,
        armed and (L.LEDGERS_CONFIRM_ARCHIVE or "Confirm archive") or (L.LEDGERS_ARCHIVE or "Archive"), function()
          if frame.ledgerArchiveConfirmId ~= l.id then
            frame.ledgerArchiveConfirmId = l.id
            frame.ledgerDeleteConfirmId = nil
            frame:SetStatus("Confirm archiving " .. ledgerDisplayName(l) .. ".")
          else
            local result = Dibs.MultiLedger.ArchiveLedger(nil, l.id)
            frame.ledgerArchiveConfirmId = nil
            frame:SetStatus(result.ok and ("Archived ledger " .. ledgerDisplayName(l))
              or ("Archive failed: " .. tostring(result.reasonCode)))
          end
          frame:Refresh()
        end, 130)
    end
  end

  if #pending > 0 then
    Dibs.AceGUI.AddHeader(shell, parent, L.LEDGERS_PENDING_HEADER or "Pending Ledger Approvals",
      L.LEDGERS_PENDING_HELP or "Proposed ledgers awaiting Guild Master approval.")
    for _, l in ipairs(pending) do
      local pGroup = Dibs.AceGUI.AddInlineGroup(shell, parent)
      Dibs.AceGUI.AddLabel(shell, pGroup, string.format(L.LEDGERS_PROPOSED_BY or "%s (proposed by %s)",
        ledgerDisplayName(l), tostring(l.proposedBy or l.createdBy or "Unknown")), false)
      if isGM then
        Dibs.AceGUI.AddButton(shell, pGroup, L.LEDGERS_APPROVE or "Approve", function()
          local result = Dibs.MultiLedger.ApproveLedger(nil, l.id)
          frame:SetStatus(ledgerActionFailed(result)
            and ("Approve failed: " .. tostring(type(result) == "table" and result.reasonCode or result))
            or ("Approved ledger " .. ledgerDisplayName(l)))
          frame:Refresh()
        end, 80)
      else
        Dibs.AceGUI.AddLabel(shell, pGroup, L.LEDGERS_AWAITING_GM or "(Awaiting GM approval)", false)
      end
    end
  end

  if #archived > 0 then
    Dibs.AceGUI.AddHeader(shell, parent, L.LEDGERS_ARCHIVED_HEADER or "Archived Ledgers",
      L.LEDGERS_ARCHIVED_HELP or "Archived ledgers are retained unless a GM explicitly confirms permanent deletion.")
    for _, l in ipairs(archived) do
      local archivedGroup = Dibs.AceGUI.AddInlineGroup(shell, parent)
      Dibs.AceGUI.AddLabel(shell, archivedGroup, string.format("%s - %s", ledgerDisplayName(l),
        string.format(L.LEDGERS_TRANSACTION_COUNT or "%d transactions", tonumber(l.transactionCount) or 0)), false)
      if isGM then
        local armed = frame.ledgerDeleteConfirmId == l.id
        Dibs.AceGUI.AddButton(shell, archivedGroup,
          armed and (L.LEDGERS_CONFIRM_DELETE or "Confirm permanent deletion") or (L.LEDGERS_DELETE or "Delete permanently"), function()
            if frame.ledgerDeleteConfirmId ~= l.id then
              frame.ledgerDeleteConfirmId = l.id
              frame.ledgerArchiveConfirmId = nil
              frame:SetStatus("Confirm permanent deletion of " .. ledgerDisplayName(l) .. ".")
            else
              local result = Dibs.MultiLedger.DeleteLedger(nil, l.id, { confirmed = true })
              frame.ledgerDeleteConfirmId = nil
              frame:SetStatus(result.ok and ("Deleted ledger " .. ledgerDisplayName(l)) or ("Delete failed: " .. tostring(result.reasonCode)))
            end
            frame:Refresh()
          end, 170)
      end
    end
  end

  Dibs.AceGUI.AddHeader(shell, parent, L.LEDGERS_PROPOSE_HEADER or "Propose a ledger",
    L.LEDGERS_PROPOSE_HELP or "Officers can propose a ledger for another raid team or split run. The Guild Master approves it before use.")
  local proposeGroup = Dibs.AceGUI.AddInlineGroup(shell, parent)
  local nameBox = Dibs.AceGUI.AddEditBox(shell, proposeGroup, L.LEDGERS_NEW_NAME or "New ledger name", function(val)
    frame.newLedgerProposedName = val
  end, 200)
  setControlText(nameBox, frame.newLedgerProposedName or "")
  Dibs.AceGUI.AddButton(shell, proposeGroup, L.LEDGERS_PROPOSE or "Propose Ledger", function()
    local name = trimText(frame.newLedgerProposedName or "")
    if name == "" then return end
    local result = Dibs.MultiLedger.ProposeLedger(nil, name)
    if ledgerActionFailed(result) then
      frame:SetStatus("Failed to propose: " .. tostring(type(result) == "table" and result.reasonCode or result))
    else
      frame.newLedgerProposedName = ""
      frame:SetStatus("Proposed ledger: " .. name)
    end
    frame:Refresh()
  end, 120)
end

local function renderGuildActivation(shell, parent, frame, status)
  local helpText = Dibs.L or {}
  Dibs.AceGUI.AddHeader(shell, parent, helpText.LEDGERS_ACTIVATION_HEADER or "Guild activation", helpText.UI_HELP_GUILD_SETUP)
  if not status.actor.isGM then
    Dibs.AceGUI.AddLabel(shell, parent,
      "Officer setup: you can prepare the guild configuration. Guild-wide governance stays pending until the Guild Master confirms.", true)
  end

  Dibs.AceGUI.AddLabel(shell, parent, "Status: " .. tostring(INSTALLATION_STATE_LABEL[status.state] or status.state), true)
  local summaryRows = {
    { "Guild Governance", status.governance.ready and "Ready" or "Needs initialization" },
    { "Existing DIBS Data", status.legacy.hasUncollectedEvidence and "Not yet scanned"
        or (status.legacy.reconciliationRequired and (tostring(status.legacy.openFindings) .. " item(s) need review"))
        or (status.legacy.evidenceCount > 0 and "Reviewed" or "None detected") },
    { "Coordinator", status.coordinator.candidate
        and (tostring(status.coordinator.candidate) .. (status.coordinator.ready and " (Ready)" or " (Pending)"))
        or "Unavailable" },
    { "Guild Compatibility", status.compatibility.ready and "Ready" or ("Blocked: " .. tostring(status.compatibility.reasonCode or "unknown")) },
    { "Synchronization", status.sync.ready and "Ready" or "Behind" },
    { "Guild Ledger", status.protocol.active and "Active" or "Not enabled" },
  }
  local lines = {}
  for _, row in ipairs(summaryRows) do lines[#lines + 1] = row[1] .. ": " .. row[2] end
  Dibs.AceGUI.AddLabel(shell, parent, table.concat(lines, "\n"), true)

  if status.state == "RECONCILIATION_REQUIRED" then
    Dibs.AceGUI.AddHeading(shell, parent, "Existing data requires review", helpText.UI_HELP_RECONCILIATION)
    if status.legacy.hasUncollectedEvidence then
      local scan = Dibs.AceGUI.AddButton(shell, parent, "Scan existing Dibs data", function()
        runInstallationAction(frame, function() return Dibs.Installation.Initialize(nil) end)
      end, 190)
      Dibs.AceGUI.AddTooltip(scan, "Scan existing Dibs data", helpText.UI_HELP_RECONCILIATION_SCAN)
    else
      for _, row in ipairs(Dibs.Installation.GetReconciliationView()) do
        local group = Dibs.AceGUI.AddInlineGroup(shell, parent)
        Dibs.AceGUI.AddLabel(shell, group, string.format("%s | %s | %s | %s",
          tostring(row.identity), tostring(row.action), tostring(row.amount or ""), tostring(row.decision or "UNRESOLVED")), false)
        if not row.decision then
          local include = Dibs.AceGUI.AddButton(shell, group, "Include", function()
            local recorded, reason = Dibs.HistoricalBaseline.RecordDecision(
              nil, row.evidenceId, "INCLUDE", { reason = "Reviewed via Guild Configuration" })
            frame:SetStatus(recorded and "Existing data included."
              or ("Include failed: " .. tostring(reason or "unknown error")))
            frame:Refresh()
          end, 70)
          Dibs.AceGUI.AddTooltip(include, "Include", helpText.UI_HELP_RECONCILIATION_INCLUDE)
          local exclude = Dibs.AceGUI.AddButton(shell, group, "Exclude", function()
            local recorded, reason = Dibs.HistoricalBaseline.RecordDecision(
              nil, row.evidenceId, "EXCLUDE", { reason = "Reviewed via Guild Configuration" })
            frame:SetStatus(recorded and "Existing data excluded."
              or ("Exclude failed: " .. tostring(reason or "unknown error")))
            frame:Refresh()
          end, 70)
          Dibs.AceGUI.AddTooltip(exclude, "Exclude", helpText.UI_HELP_RECONCILIATION_EXCLUDE)
        end
      end
      local continueSetup = Dibs.AceGUI.AddButton(shell, parent, "Continue setup", function()
        runInstallationAction(frame, function() return Dibs.Installation.Initialize(nil) end)
      end, 160)
      Dibs.AceGUI.AddTooltip(continueSetup, "Continue setup", helpText.UI_HELP_CONTINUE_SETUP)
    end
  elseif status.state == "NOT_INITIALIZED" or status.state == "READY_TO_INITIALIZE" then
    for _, warning in ipairs(status.warnings or {}) do
      Dibs.AceGUI.AddLabel(shell, parent, "Warning: " .. tostring(warning), true)
    end
    local initialize = Dibs.AceGUI.AddButton(shell, parent, "Initialize DIBS", function()
      runInstallationAction(frame, function() return Dibs.Installation.Initialize(nil) end)
    end, 160)
    Dibs.AceGUI.AddTooltip(initialize, "Initialize DIBS", helpText.UI_HELP_INITIALIZE_DIBS)
  elseif status.state == "COORDINATOR_UNAVAILABLE" or status.state == "RECOVERY_REQUIRED" or status.state == "BLOCKED" then
    Dibs.AceGUI.AddLabel(shell, parent, "Open Synchronization to review coordinator recovery.", true)
  elseif status.state == "READY" then
    -- Detailed remediation lives on Guild Setup Checks; only summarize it here.
    local report = Dibs.SetupAssistant and Dibs.SetupAssistant.Evaluate and Dibs.SetupAssistant.Evaluate({ scope = "guild" }) or { checks = {} }
    local outstanding = 0
    for _, item in ipairs(report.checks or {}) do
      if item.required and item.state ~= "ready" and item.state ~= "skipped" then outstanding = outstanding + 1 end
    end
    Dibs.AceGUI.AddLabel(shell, parent, outstanding > 0
      and string.format(helpText.LEDGERS_SETUP_OUTSTANDING or "%d guild setup item(s) need attention.", outstanding)
      or (helpText.LEDGERS_SETUP_COMPLETE or "Guild setup is complete."), true)
  end

  local actions = Dibs.AceGUI.AddInlineGroup(shell, parent)
  if status.state == "READY" then
    Dibs.AceGUI.AddButton(shell, actions, helpText.LEDGERS_OPEN_SETUP_CHECKS or "Open Guild Setup Checks", function()
      frame:ActivateRoute("guildSetup")
    end, 190)
    Dibs.AceGUI.AddButton(shell, actions, "Open Raid Readiness", function()
      frame:ActivateRoute("setup")
    end, 170)
  end
  local technical = Dibs.AceGUI.AddButton(shell, actions, frame.installationShowTechnical and "Hide technical details" or "Show technical details", function()
    frame.installationShowTechnical = not frame.installationShowTechnical
    frame:Refresh()
  end, 180)
  Dibs.AceGUI.AddTooltip(technical, "Technical details", helpText.UI_HELP_TECHNICAL_DETAILS)
  if frame.installationShowTechnical then
    Dibs.AceGUI.AddLabel(shell, parent,
      "Protocol State: " .. tostring(status.technical.protocolState) ..
      "\nAuthority State: " .. tostring(status.technical.authorityState) ..
      "\nLedger Epoch: " .. tostring(status.technical.ledgerEpoch) ..
      "\nBaseline Hash: " .. tostring(status.technical.baselineHash) ..
      "\nCoordinator: " .. tostring(status.technical.coordinatorMemberKey), true)
  end
end

local function renderInstallationPage(shell, parent, frame, dbOverride)
  local helpText = Dibs.L or {}
  local status = Dibs.Installation and Dibs.Installation.GetStatus and Dibs.Installation.GetStatus(nil, dbOverride) or {
    state = "NOT_INITIALIZED", actor = {}, governance = {}, legacy = {}, baseline = {},
    coordinator = {}, compatibility = {}, sync = {}, protocol = {}, blockers = {}, warnings = {}, technical = {},
  }
  Dibs.AceGUI.AddHeading(shell, parent, helpText.OFFICER_NAV_GUILD_LEDGERS_LABEL or "Guild Ledgers", helpText.UI_HELP_GUILD_LEDGERS)
  if not status.actor.isGM and not status.actor.isOfficer then
    if status.protocol.active then
      Dibs.AceGUI.AddLabel(shell, parent, "Guild Ledger: Active | Coordinator: " .. tostring(status.coordinator.candidate or "Unknown"), true)
    else
      Dibs.AceGUI.AddLabel(shell, parent, "DIBS has not yet been initialized for this guild.\nThe Guild Master must complete the initial setup.", true)
    end
    return
  end

  -- Until the guild is activated, activation is the blocking task and comes first.
  if status.state == "READY" then
    local compositionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local ledgerManagementStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    renderLedgerManagement(shell, parent, frame, dbOverride)
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "installation-ledger-management-ui", ledgerManagementStartedAt)
    end
    local activationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    renderGuildActivation(shell, parent, frame, status)
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "installation-guild-activation-ui", activationStartedAt)
      Dibs.UIRenderStats.Record("Officer data", "installation-page-composition", compositionStartedAt)
    end
  else
    local compositionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local activationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    renderGuildActivation(shell, parent, frame, status)
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "installation-guild-activation-ui", activationStartedAt)
    end
    local ledgerManagementStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    renderLedgerManagement(shell, parent, frame, dbOverride)
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "installation-ledger-management-ui", ledgerManagementStartedAt)
      Dibs.UIRenderStats.Record("Officer data", "installation-page-composition", compositionStartedAt)
    end
  end
end

local WIZARD_STEP_ROUTE = {
  installation = "installation", guild = "settings", administration = "settings",
  seasons = "seasons", rankRules = "ranks", allocationReconciliation = "automaticDibs",
  dibsRules = "lootTypes", preDibs = "preDibs",
  ledger = "installation", rclootcouncil = "integration", sync = "sync", readiness = "guildSetup",
}

local WIZARD_OVERALL_LABEL = {
  NEW_INSTALLATION = "New installation", MIGRATION_REQUIRED = "Existing data requires review",
  BLOCKED = "Blocked", PARTIALLY_CONFIGURED = "Partially configured", READY_FOR_RAID = "Ready for raid",
}

local function wizardStepMarker(status)
  if status == "READY" or status == "OPTIONAL" then return "OK" end
  if status == "BLOCKED" then return "BLOCKED" end
  return "!"
end

local function setupIssueHelp(issue)
  local strings = Dibs.L or {}
  local lines = { tostring(issue.explanation or "") }
  if issue.impact then
    lines[#lines + 1] = (strings.WIZARD_IMPACT or "Impact") .. ": " .. issue.impact
  end
  lines[#lines + 1] = (strings.WIZARD_NEXT or "Next") .. ": "
    .. tostring(issue.nextAction or strings.SETUP_ASSISTANT_NO_ACTION or "No action required.")
  if issue.reasonCode then
    lines[#lines + 1] = (strings.WIZARD_FAILURE_REASON or "Reason") .. ": " .. issue.reasonCode
  end
  return table.concat(lines, "\n\n")
end

local SETUP_HELP_ROUTES = {
  installation = true, settings = true, seasons = true, ranks = true, integration = true,
  announcements = true, sync = true, lootTypes = true, preDibs = true, automaticDibs = true,
}
local SETUP_ISSUE_ALIASES = {
  seasons = "season", policy = "rank_rules", rankRules = "rank_rules",
  sync = "sync_state", sync_context = "channels", dibsRules = "loot_types",
}
local SETUP_ACTION_GUIDANCE = {
  initialize = "ledger", lootRules = "loot_types", policy = "operationalPolicy",
}
local function renderSetupPageHelp(shell, parent, frame, dbOverride)
  local route = frame.activeTab
  if not SETUP_HELP_ROUTES[route] then return end
  local setupHelpStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  local strings = Dibs.L or {}
  local issues, seen = {}, {}
  local function add(issue)
    local id = SETUP_ISSUE_ALIASES[issue.id] or issue.id
    if issue.route ~= route or seen[id] then return end
    seen[id] = true
    issues[#issues + 1] = issue
  end
  local setupEvaluationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
  -- This compatibility page only links to the approved seasonal workflow. It
  -- must not recompute full readiness or infer missing guild-wide allocations.
  local report = route == "automaticDibs" and { checks = {} } or frame.setupGuidanceReport
  if type(report) ~= "table" then
    report = Dibs.SetupAssistant.Evaluate({ scope = "all", db = dbOverride })
    frame.setupGuidanceReport = report
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "setup-page-help-evaluation", setupEvaluationStartedAt)
    end
  elseif Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "setup-page-help-evaluation-cache-hit", setupEvaluationStartedAt)
  end
  for _, item in ipairs(report.checks or {}) do
    if item.state ~= "ready" and item.state ~= "skipped" then
      local presentation = Dibs.SetupAssistant.GetCheckPresentation(item.id)
      add({
        id = item.id, title = strings[presentation.labelKey] or item.id,
        severity = item.state == "blocked" and "BLOCKING" or "WARNING",
        explanation = item.impact, reasonCode = item.reasonCode, route = presentation.route,
        nextAction = Dibs.SetupAssistant.GetGuidance(item.id, item.reasonCode, item.remediation),
      })
    end
  end
  if route == "automaticDibs" then
    local configured = Dibs.SeasonalRoster and Dibs.SeasonalRoster.HasConfiguredSeason
      and Dibs.SeasonalRoster.HasConfiguredSeason(dbOverride) == true
    local guidance = configured and strings.SEASONAL_ROSTER_RECONCILE_HELP
      or strings.SEASONAL_ROSTER_RECONCILIATION_DEFERRED
    add({ id = "allocationReconciliation", route = route,
      title = strings.SEASONAL_ROSTER_RECONCILIATION or "Season allocation reconciliation",
      severity = configured and "INFO" or "WARNING", nextAction = guidance,
      correctionRoute = "seasonalRoster",
    })
  end
  table.sort(issues, function(a, b)
    if a.severity ~= b.severity then return a.severity == "BLOCKING" end
    return tostring(a.id) < tostring(b.id)
  end)
  frame.setupGuidanceIssues = issues
  if #issues == 0 then
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "setup-page-help", setupHelpStartedAt)
    end
    return
  end
  local section = Dibs.AceGUI.AddSection(shell, parent,
    strings.SETUP_HELP_TITLE or "What needs attention on this page",
    strings.SETUP_HELP_HOVER or "Hover over a result for its cause and the steps to follow.")
  local inScroll = parent.type == "ScrollFrame" or parent.kind == "ScrollFrame"
  local list = #issues > 2 and not inScroll and Dibs.AceGUI.AddScrollableList(shell, section, 140) or section
  for _, issue in ipairs(issues) do
    local blocked = issue.severity == "BLOCKING"
    local information = issue.severity == "INFO"
    local label = information and issue.title or ((blocked and (strings.SETUP_ASSISTANT_STATE_BLOCKED or "Blocked")
        or (strings.SETUP_ASSISTANT_STATE_WARNING or "Needs attention"))
      .. " - " .. issue.title)
    local badge = Dibs.Midnight.AddStatusBadge(shell, list,
      blocked and "danger" or information and "info" or "warning", label)
    Dibs.AceGUI.AddTooltip(badge, issue.title, setupIssueHelp(issue))
    local nextStep = Dibs.AceGUI.AddLabel(shell, list,
      (strings.WIZARD_NEXT or "Next") .. ": " .. tostring(issue.nextAction), true)
    Dibs.AceGUI.AddTooltip(nextStep, issue.title, setupIssueHelp(issue))
    if issue.correctionRoute and officerRouteVisible(issue.correctionRoute, dbOverride) then
      local correctionRoute = issue.correctionRoute
      Dibs.AceGUI.AddButton(shell, list, strings.OFFICER_NAV_SEASONAL_ROSTER_LABEL or "Seasonal Roster",
        function() frame:ActivateRoute(correctionRoute) end, 200)
    end
  end
  Dibs.AceGUI.AddButton(shell, section, strings.SETUP_HELP_REFRESH or "Verify again",
    function() frame:Refresh() end, 160)
  if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
    Dibs.UIRenderStats.Record("Officer data", "setup-page-help", setupHelpStartedAt)
  end
end

function Dibs.OfficerUI.SaveWizardDraft(frame)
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

function Dibs.OfficerUI.OpenWizardCorrection(frame, step)
  Dibs.OfficerUI.SaveWizardDraft(frame)
  local route = step.route or "wizard"
  if step.id == "rankRules" and route == "ranks" then route = seasonalRankRoute(frame) or route end
  Dibs.Wizard.SaveSetupProgress({ correctionRoute = route, issueId = step.id })
  if step.stage then Dibs.Wizard.SetCurrentStage(step.stage) end
  if step.prepareSeason then
    frame.turnkeySeasonDraft = frame.turnkeySeasonDraft or { categories = "MYTHIC, HEROIC" }
    frame.turnkeySeasonDraft.enabled = true
    Dibs.OfficerUI.SaveWizardDraft(frame)
  end
  frame:ActivateRoute(route)
end

function Dibs.OfficerUI.BuildWizardSeasonOptions(frame, previewOnly)
  local draft = frame.turnkeySeasonDraft
  if not draft or not draft.enabled then return nil end
  local previousSections = Dibs.DeepCopy(draft.sections or {})
  local input, reason = Dibs.OfficerUI.BuildSeasonFormInput(draft)
  if previewOnly then draft.sections = previousSections end
  if not input then return nil, reason end
  input.registrationState, input.lifecycleState = "DRAFT", "DRAFT"
  -- Reuse this ID across retries. The domain service owns replay and conflicts.
  draft.operationId = draft.operationId or Dibs.NewId("wizard-season")
  Dibs.OfficerUI.SaveWizardDraft(frame)
  return { seasonDraft = input, seasonOperationId = draft.operationId }
end

function Dibs.OfficerUI.RenderWizardSeasonDraft(shell, parent, frame)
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
  draft.onDraftChanged = function() Dibs.OfficerUI.SaveWizardDraft(frame) end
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

local function renderWizardPage(shell, parent, frame, dbOverride)
  local strings = Dibs.L or {}
  if not canViewOfficerData() then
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
      Dibs.OfficerUI.RenderWizardSeasonDraft(shell, configurationList, frame)
    end
    local seasonOptions, seasonInputReason
    if selectedProfileId ~= "custom" then
      seasonOptions, seasonInputReason = Dibs.OfficerUI.BuildWizardSeasonOptions(frame, true)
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
      Dibs.AceGUI.AddTooltip(badge, action.title, setupIssueHelp({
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
        renderInstallationPage(shell, configurationList, frame, dbOverride)
      else
        Dibs.AceGUI.AddButton(shell, actions, strings.WIZARD_OPEN_ADVANCED or "Open advanced settings", function()
          frame:ActivateRoute("settings")
        end, 200)
      end
    else
      Dibs.AceGUI.AddButton(shell, actions, strings.WIZARD_APPLY or "Apply this setup", function()
        local options, inputReason = Dibs.OfficerUI.BuildWizardSeasonOptions(frame)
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
        Dibs.OfficerUI.OpenWizardCorrection(frame, nextStep)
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
        local help = setupIssueHelp({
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
            Dibs.OfficerUI.OpenWizardCorrection(frame, { id = "seasonDraft", route = "seasonalRoster" })
          end, 220)
        end
        if action.outcome == "FAILED" and actionRoute then
          Dibs.AceGUI.AddLabel(shell, attempt, nextAction, true)
          local correction = Dibs.AceGUI.AddButton(shell, attempt,
            (strings.WIZARD_OPEN or "Open") .. " "
              .. (actionRoute == "sync" and "Synchronization" or tostring(action.title or action.id)),
            function() Dibs.OfficerUI.OpenWizardCorrection(frame, { id = action.id, route = actionRoute }) end, 220)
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
      Dibs.AceGUI.AddTooltip(badge, result.title, setupIssueHelp(result))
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
          Dibs.OfficerUI.OpenWizardCorrection(frame, { id = result.id, route = correctionRoute })
        end, 200)
        Dibs.AceGUI.AddTooltip(correction, result.title, setupIssueHelp(result))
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
        Dibs.OfficerUI.OpenWizardCorrection(frame, { id = primary.id, route = primaryRoute })
      end, 190)
      Dibs.AceGUI.AddTooltip(correction, primary.title, setupIssueHelp(primary))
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

local function renderIndependentRaidPage(shell, parent, frame)
  Dibs.AceGUI.AddHeading(shell, parent, "Independent Raid Sessions", "Manage ephemeral standalone raid sessions with local accounting and zero guild network synchronization.")

  local active = Dibs.IndependentRaid and Dibs.IndependentRaid.IsSessionActive and Dibs.IndependentRaid.IsSessionActive()
  if active then
    local session = Dibs.IndependentRaid.GetActiveSession()
    Dibs.AceGUI.AddLabel(shell, parent, "Status: ACTIVE SESSION IN PROGRESS", true)
    Dibs.AceGUI.AddLabel(shell, parent, "Session Title: " .. tostring(session and session.name or "Unknown"), true)
    Dibs.AceGUI.AddLabel(shell, parent, "Starting Points: " .. tostring(session and session.startingPoints or 1), true)
    Dibs.AceGUI.AddLabel(shell, parent, "Network Sync: INHIBITED (Zero guild traffic)", true)

    Dibs.AceGUI.AddButton(shell, parent, "Conclude Session", function()
      local res = Dibs.IndependentRaid.ConcludeSession()
      if res.ok then
        frame:SetStatus("Independent raid session concluded.")
      else
        frame:SetStatus("Error: " .. tostring(res.reasonCode))
      end
      frame:Refresh()
    end, 180)
  else
    Dibs.AceGUI.AddLabel(shell, parent, "Status: No active independent raid session.", true)
    Dibs.AceGUI.AddLabel(shell, parent, "Start an independent session when running with PUGs or non-guild raids. Members receive ephemeral dibs balances and guild synchronization is completely paused.", true)

    local titleBox = Dibs.AceGUI.AddEditBox(shell, parent, "Session Title", function() end, 220)
    if titleBox then Dibs.AceGUI.SetText(titleBox, "PUG Raid") end
    local pointsBox = Dibs.AceGUI.AddEditBox(shell, parent, "Starting Points", function() end, 100)
    if pointsBox then Dibs.AceGUI.SetText(pointsBox, "1") end

    Dibs.AceGUI.AddButton(shell, parent, "Start Independent Session", function()
      local title = titleBox and getControlText(titleBox) or "PUG Raid"
      local points = tonumber(getControlText(pointsBox)) or 1
      local res = Dibs.IndependentRaid.StartSession(title, points)
      if res.ok then
        frame:SetStatus("Independent raid session started.")
      else
        frame:SetStatus("Error: " .. tostring(res.reasonCode))
      end
      frame:Refresh()
    end, 200)
  end

  Dibs.AceGUI.AddHeading(shell, parent, "Past Sessions History", "Review previous independent raid sessions, export results, or reconcile awards into guild ledgers.")
  local sessions = Dibs.IndependentRaid and Dibs.IndependentRaid.GetPastSessions and Dibs.IndependentRaid.GetPastSessions() or {}
  if #sessions == 0 then
    Dibs.AceGUI.AddLabel(shell, parent, "No past independent sessions recorded.", true)
  else
    for _, s in ipairs(sessions) do
      local awardCount = #(s.awards or {})
      local headerText = string.format("%s (%s) - %d award(s)", tostring(s.name or s.id), tostring(s.status), awardCount)
      Dibs.AceGUI.AddLabel(shell, parent, headerText, true)
      for _, awd in ipairs(s.awards or {}) do
        local awdText = string.format("  - %s: %s (Spent: %d)%s", tostring(awd.recipient), tostring(awd.itemLink or awd.itemID or "Item"), tonumber(awd.dibsSpent) or 0, awd.reconciled and " [Reconciled]" or "")
        Dibs.AceGUI.AddLabel(shell, parent, awdText, true)
        if not awd.reconciled and awd.isDib then
          Dibs.AceGUI.AddButton(shell, parent, "Reconcile into Guild Ledger", function()
            local actor = Dibs.GetPlayerName and Dibs.GetPlayerName() or "Officer"
            local rec = Dibs.IndependentRaid.ReconcileAward(actor, s.id, awd.awardId, "guild-primary")
            if rec.ok then
              frame:SetStatus("Award reconciled into guild ledger.")
            else
              frame:SetStatus("Reconcile failed: " .. tostring(rec.reasonCode))
            end
            frame:Refresh()
          end, 200)
        end
      end
    end
  end
end

local OFFICER_TREE_WIDTH = 190
local OFFICER_CONTENT_GUTTER = 48
local LOOT_RULES_WIDE_MIN_WIDTH = 640
local LOOT_RULES_MEDIUM_MIN_WIDTH = 390

local function getOfficerContentWidth(frame, shell, outerWidth)
  local contentFrame = frame.contentHost and frame.contentHost.frame
  local contentWidth = contentFrame and contentFrame.GetWidth and tonumber(contentFrame:GetWidth()) or nil
  if contentWidth and contentWidth > 0 then return contentWidth end
  local windowWidth = tonumber(outerWidth)
    or (shell.frame and shell.frame.GetWidth and tonumber(shell.frame:GetWidth()))
    or (shell.layout and tonumber(shell.layout.width))
    or 0
  return math.max(0, windowWidth - OFFICER_TREE_WIDTH - OFFICER_CONTENT_GUTTER)
end

local function lootRulesLayoutMode(contentWidth)
  if contentWidth >= LOOT_RULES_WIDE_MIN_WIDTH then return "WIDE" end
  if contentWidth >= LOOT_RULES_MEDIUM_MIN_WIDTH then return "MEDIUM" end
  return "NARROW"
end

-- Immutable file-scope helpers shared by the officer window. Closures capture this
-- single table instead of each helper individually, keeping createAceWindow and
-- renderRoute within WoW Lua 5.1's 60-upvalue compile limit. Values never change
-- after file load, so per-function aliases below are exact lexical equivalents.
local officerRouteDeps = {
  ensureAutomaticReconciliationSnapshot = ensureAutomaticReconciliationSnapshot,
  automaticDibsTableRows = automaticDibsTableRows,
  normalizeOfficerTab = normalizeOfficerTab,
  setControlText = setControlText,
  formatHistoryDate = formatHistoryDate,
  renderSeasonDateTimePicker = renderSeasonDateTimePicker,
  officerHistoryFilterErrorText = officerHistoryFilterErrorText,
  hasOfficerHistoryFilters = hasOfficerHistoryFilters,
  splitPipeLine = splitPipeLine,
  historyReviewLabel = historyReviewLabel,
  trimText = trimText,
  buildGuildMemberChoices = buildGuildMemberChoices,
  itemCandidateContext = itemCandidateContext,
  buildAdventureGuideItemChoices = buildAdventureGuideItemChoices,
  getCurrentExpansionID = getCurrentExpansionID,
  buildAdventureGuideFilterChoices = buildAdventureGuideFilterChoices,
  filterValue = filterValue,
  requestEvidencePresentation = requestEvidencePresentation,
  getSeasonList = getSeasonList,
  findSeasonById = findSeasonById,
  getSelectedSeason = getSelectedSeason,
  buildOfficerTree = buildOfficerTree,
  getOfficerNavigationTree = getOfficerNavigationTree,
  OFFICER_TREE_WIDTH = OFFICER_TREE_WIDTH,
  getOfficerContentWidth = getOfficerContentWidth,
  renderDashboard = renderDashboard,
  renderIndependentRaidPage = renderIndependentRaidPage,
  renderWizardPage = renderWizardPage,
  moduleEnabled = moduleEnabled,
  renderSetupPageHelp = renderSetupPageHelp,
  seasonRegistrationSelection = seasonRegistrationSelection,
  hasSeasonWorkspace = hasSeasonWorkspace,
  officerRouteVisible = officerRouteVisible,
  renderInstallationPage = renderInstallationPage,
  focusControlAtEnd = focusControlAtEnd,
  formatSyncReasonCodes = formatSyncReasonCodes,
  setupIssueHelp = setupIssueHelp,
  moduleUiDebug = moduleUiDebug,
  getControlText = getControlText,
  uiDebug = uiDebug,
  widgetIdentity = widgetIdentity,
  buildOfficerRequestRow = buildOfficerRequestRow,
  requestPlayerPresentation = requestPlayerPresentation,
  parseHistoryDate = parseHistoryDate,
  historyCalendarWeekday = historyCalendarWeekday,
  historyCalendarDate = historyCalendarDate,
  historyDateTimestamp = historyDateTimestamp,
  DEFAULT_PREDIB_TEMPLATE = DEFAULT_PREDIB_TEMPLATE,
  DEFAULT_REMINDER_TEMPLATE = DEFAULT_REMINDER_TEMPLATE,
  ANNOUNCEMENT_CHANNEL_VALUES = ANNOUNCEMENT_CHANNEL_VALUES,
  lootRulesLayoutMode = lootRulesLayoutMode,
  getDefaultSeasonName = getDefaultSeasonName,
  makeUniqueSeasonName = makeUniqueSeasonName,
  findSeasonByName = findSeasonByName,
  renderRankAllocationRows = renderRankAllocationRows,
  officerTreeSelectionValue = officerTreeSelectionValue,
}

local function createAceWindow(initialRoute, deferInitialRender)
  -- Lexical aliases: identical values, resolved as function locals instead of
  -- 56 individual upvalue captures (see officerRouteDeps above).
  local ensureAutomaticReconciliationSnapshot, automaticDibsTableRows, normalizeOfficerTab, setControlText =
    officerRouteDeps.ensureAutomaticReconciliationSnapshot, officerRouteDeps.automaticDibsTableRows, officerRouteDeps.normalizeOfficerTab, officerRouteDeps.setControlText
  local formatHistoryDate, renderSeasonDateTimePicker, officerHistoryFilterErrorText, hasOfficerHistoryFilters =
    officerRouteDeps.formatHistoryDate, officerRouteDeps.renderSeasonDateTimePicker, officerRouteDeps.officerHistoryFilterErrorText, officerRouteDeps.hasOfficerHistoryFilters
  local splitPipeLine, historyReviewLabel, trimText, buildGuildMemberChoices =
    officerRouteDeps.splitPipeLine, officerRouteDeps.historyReviewLabel, officerRouteDeps.trimText, officerRouteDeps.buildGuildMemberChoices
  local itemCandidateContext, buildAdventureGuideItemChoices, getCurrentExpansionID, buildAdventureGuideFilterChoices =
    officerRouteDeps.itemCandidateContext, officerRouteDeps.buildAdventureGuideItemChoices, officerRouteDeps.getCurrentExpansionID, officerRouteDeps.buildAdventureGuideFilterChoices
  local filterValue, requestEvidencePresentation, getSeasonList, findSeasonById =
    officerRouteDeps.filterValue, officerRouteDeps.requestEvidencePresentation, officerRouteDeps.getSeasonList, officerRouteDeps.findSeasonById
  local getSelectedSeason, buildOfficerTree, getOfficerNavigationTree, OFFICER_TREE_WIDTH =
    officerRouteDeps.getSelectedSeason, officerRouteDeps.buildOfficerTree, officerRouteDeps.getOfficerNavigationTree, officerRouteDeps.OFFICER_TREE_WIDTH
  local getOfficerContentWidth, renderDashboard, renderIndependentRaidPage, renderWizardPage =
    officerRouteDeps.getOfficerContentWidth, officerRouteDeps.renderDashboard, officerRouteDeps.renderIndependentRaidPage, officerRouteDeps.renderWizardPage
  local moduleEnabled, renderSetupPageHelp, seasonRegistrationSelection, hasSeasonWorkspace =
    officerRouteDeps.moduleEnabled, officerRouteDeps.renderSetupPageHelp, officerRouteDeps.seasonRegistrationSelection, officerRouteDeps.hasSeasonWorkspace
  local officerRouteVisible, renderInstallationPage, focusControlAtEnd, formatSyncReasonCodes =
    officerRouteDeps.officerRouteVisible, officerRouteDeps.renderInstallationPage, officerRouteDeps.focusControlAtEnd, officerRouteDeps.formatSyncReasonCodes
  local setupIssueHelp, moduleUiDebug, getControlText, uiDebug =
    officerRouteDeps.setupIssueHelp, officerRouteDeps.moduleUiDebug, officerRouteDeps.getControlText, officerRouteDeps.uiDebug
  local widgetIdentity, buildOfficerRequestRow, requestPlayerPresentation, parseHistoryDate =
    officerRouteDeps.widgetIdentity, officerRouteDeps.buildOfficerRequestRow, officerRouteDeps.requestPlayerPresentation, officerRouteDeps.parseHistoryDate
  local historyCalendarWeekday, historyCalendarDate, historyDateTimestamp, DEFAULT_PREDIB_TEMPLATE =
    officerRouteDeps.historyCalendarWeekday, officerRouteDeps.historyCalendarDate, officerRouteDeps.historyDateTimestamp, officerRouteDeps.DEFAULT_PREDIB_TEMPLATE
  local DEFAULT_REMINDER_TEMPLATE, ANNOUNCEMENT_CHANNEL_VALUES, lootRulesLayoutMode, getDefaultSeasonName =
    officerRouteDeps.DEFAULT_REMINDER_TEMPLATE, officerRouteDeps.ANNOUNCEMENT_CHANNEL_VALUES, officerRouteDeps.lootRulesLayoutMode, officerRouteDeps.getDefaultSeasonName
  local makeUniqueSeasonName, findSeasonByName, renderRankAllocationRows, officerTreeSelectionValue =
    officerRouteDeps.makeUniqueSeasonName, officerRouteDeps.findSeasonByName, officerRouteDeps.renderRankAllocationRows, officerRouteDeps.officerTreeSelectionValue
  local shell = Dibs.AceGUI.CreateWindow("RCLootCouncil - Dibs | Officer", 980, 760, { "CENTER", 280, 0 }, "OfficerWindowPosition")
  if not shell then return nil end
  local frame = shell.frame
  -- Keep these route helpers on the frame so the large renderRoute closure
  -- stays within WoW Lua 5.1's upvalue limit.
  frame._ensureAutomaticReconciliationSnapshot = ensureAutomaticReconciliationSnapshot
  frame._automaticDibsTableRows = automaticDibsTableRows
  if frame and frame.SetUserPlaced then frame:SetUserPlaced(true) end
  frame.dibsAceGUIShell = shell
  frame._dibsUiShell = shell
  frame.activeTab = normalizeOfficerTab(initialRoute or "overview")
  frame._renderRouteFns = {
    normalizeOfficerTab = normalizeOfficerTab,
    setControlText = setControlText,
    formatHistoryDate = formatHistoryDate,
    renderSeasonDateTimePicker = renderSeasonDateTimePicker,
    officerHistoryFilterErrorText = officerHistoryFilterErrorText,
    hasOfficerHistoryFilters = hasOfficerHistoryFilters,
    splitPipeLine = splitPipeLine,
  }
  frame.selectedRoute = frame.activeTab
  frame.routeDispatchCount = 0
  frame.ledgerPage = 1
  frame.rankRows = {}
  frame.rankDrafts = {}
  frame.rankRowCount = 3
  frame.inputBoundSeasonId = nil

  local historyTransferShell
  local historyTransferRoot
  local closeHistoryTransfer

  local function historyTransferDetails(candidate)
    return {
      { "Classification", tostring(candidate.classification or "Unavailable") },
      { "History reference", tostring(candidate.historyRef or "Unavailable") },
      { "Winner", tostring(candidate.playerName or "Unavailable") },
      { "Original owner", tostring(candidate.originalOwner or "Unavailable") },
      { "Item", tostring(candidate.itemLink or candidate.itemID or "Unavailable") },
      { "Original award time", formatHistoryDate(candidate.originalAwardTime, candidate.originalAwardTimeText) },
      { "Difficulty", tostring(candidate.difficultyText or candidate.difficulty or "Unavailable") },
      { "Instance / encounter", tostring(candidate.instanceName or "Unavailable") .. " / " .. tostring(candidate.encounterName or "Unavailable") },
      { "Votes recorded", tostring(candidate.voteCount or "Unavailable") },
      { "Related rows for this item", tostring(candidate.relatedHistoryCount or 0) },
      { "Related winners", tostring(candidate.relatedWinners or "None") },
      { "Difficulty variants", tostring(candidate.relatedDifficulties or candidate.difficultyText or candidate.difficulty or "Unavailable") },
      { "Original response", tostring(candidate.responseText or "Unavailable") },
      { "Final status", tostring(candidate.sourceStatus or "Unavailable") },
      { "RCLootCouncil award reason", tostring(candidate.awardReason or "Unavailable") },
      { "Review result", historyReviewLabel(candidate) .. " (" .. tostring(candidate.reasonCode or "ready") .. ")" },
      { "Evidence", tostring(candidate.evidenceId or "Unavailable") },
    }
  end

  local function createHistoryTransferShell()
    if historyTransferShell and historyTransferShell.frame and historyTransferShell.window then
      return historyTransferShell
    end
    historyTransferShell = Dibs.AceGUI.CreateWindow("RCLootCouncil - Dibs | Transfer", 720, 620, { "CENTER", 0, 0 })
    if not historyTransferShell then return nil end
    historyTransferRoot = Dibs.AceGUI.Create(historyTransferShell, "ScrollFrame", historyTransferShell.window)
      or Dibs.AceGUI.Create(historyTransferShell, "SimpleGroup", historyTransferShell.window)
    if not historyTransferRoot then return nil end
    if historyTransferRoot.SetFullWidth then historyTransferRoot:SetFullWidth(true) end
    if historyTransferRoot.SetFullHeight then historyTransferRoot:SetFullHeight(true) end
    if historyTransferRoot.SetLayout then historyTransferRoot:SetLayout("List") end
    return historyTransferShell
  end

  closeHistoryTransfer = function()
    if historyTransferRoot then Dibs.AceGUI.Clear(historyTransferRoot) end
    if historyTransferShell and historyTransferShell.window then historyTransferShell.window:Hide() end
    frame.transferTechnicalExpanded = false
    frame.historyTransferOpen = false
  end

  local function openHistoryTransfer(session, candidate)
    if not session or not candidate then return false end
    local transferShell = createHistoryTransferShell()
    if not transferShell or not historyTransferRoot then return false end
    Dibs.AceGUI.Clear(historyTransferRoot)
    frame.reconSelectedCandidate = candidate.candidateId
    frame.reconReason = ""
    frame.historyTransferOpen = true

    local page = historyTransferRoot
    Dibs.AceGUI.AddHeading(transferShell, page, "Historical DIB transfer")
    Dibs.AceGUI.AddHeader(transferShell, page, "Review before recording", "The values below come from read-only RCLootCouncil evidence. Technical details stay in this secondary review window.")
    local summary = Dibs.AceGUI.AddSection(transferShell, page, "Award summary", "Human-readable evidence for the normal review path.")
    for _, entry in ipairs({
      { "Item", candidate.itemLink or candidate.itemID or "Unavailable" },
      { "Winner", candidate.playerName or "Unavailable" },
      { "Difficulty", candidate.difficultyText or candidate.difficulty or "Unavailable" },
      { "Encounter", (candidate.instanceName or "Unavailable") .. " - " .. (candidate.encounterName or "Unavailable") },
      { "Award date", formatHistoryDate(candidate.originalAwardTime, candidate.originalAwardTimeText) },
      { "Evidence", historyReviewLabel(candidate) },
    }) do
      Dibs.AceGUI.AddLabel(transferShell, summary, entry[1] .. ": " .. tostring(entry[2]), true)
    end
    Dibs.AceGUI.AddButton(transferShell, page, frame.transferTechnicalExpanded and "Hide technical evidence" or "Show technical evidence", function()
      frame.transferTechnicalExpanded = not frame.transferTechnicalExpanded
      openHistoryTransfer(session, candidate)
    end, 210)
    if frame.transferTechnicalExpanded then
      Dibs.AceGUI.AddHeader(transferShell, page, "Technical evidence", "Raw field/value evidence is available when needed for an audit review.")
      Dibs.AceGUI.AddPropertyTable(transferShell, page, historyTransferDetails(candidate), 250)
    end
    if Dibs.EncounterJournal and type(Dibs.EncounterJournal.OpenLootItem) == "function" then
      Dibs.AceGUI.AddButton(transferShell, page, "Open in Adventure Guide", function()
        Dibs.EncounterJournal.OpenLootItem(candidate)
      end, 210)
    end
    Dibs.AceGUI.AddLabel(transferShell, page, "Add the accounting note, verify it below, then confirm the transfer.", true)
    local confirm
    local note = Dibs.AceGUI.AddEditBox(transferShell, page, "Transfer note (required)", function(value)
      frame.reconReason = value or ""
      if confirm then
        Dibs.AceGUI.SetDisabled(confirm, candidate.classification ~= "eligible" or trimText(frame.reconReason) == "")
      end
    end, 580)
    setControlText(note, frame.reconReason)
    local actions = Dibs.AceGUI.AddInlineGroup(transferShell, page)
    confirm = Dibs.AceGUI.AddButton(transferShell, actions, "Confirm as DIB", function()
      local noteText = trimText(frame.reconReason)
      if noteText == "" then return end
      local outcome = Dibs.LogsUI and Dibs.LogsUI.ConfirmCandidate and Dibs.LogsUI.ConfirmCandidate(session.sessionId, candidate.candidateId, noteText, {
        mode = "manual", confirmation = true, manualAcknowledgement = true,
      }) or { ok = false, reasonCode = "PROTECTED_ACTION_UNAVAILABLE" }
      local result, decision = outcome.result, outcome.decision
      frame.reconStatus = outcome.ok and (result and result.duplicate and "Already accounted; no second debit was appended." or "Historical Dibs recorded.")
        or ("Unable to confirm: " .. tostring(outcome.reasonCode or decision and decision.reasonCode or result and result.reasonCode or "unknown"))
      if historyTransferShell and historyTransferShell.window then historyTransferShell.window:Hide() end
      frame.historyTransferOpen = false
      frame:Refresh()
    end, 170)
    local reject = Dibs.AceGUI.AddButton(transferShell, actions, "Reject row", function()
      local outcome = Dibs.LogsUI and Dibs.LogsUI.RejectCandidate and Dibs.LogsUI.RejectCandidate(session.sessionId, candidate.candidateId, frame.reconReason)
        or { ok = false, reasonCode = "PROTECTED_ACTION_UNAVAILABLE" }
      frame.reconStatus = outcome.ok and "History row rejected; no ledger change was made." or ("Unable to reject history row: " .. tostring(outcome.reasonCode or "unknown"))
      if historyTransferShell and historyTransferShell.window then historyTransferShell.window:Hide() end
      frame.historyTransferOpen = false
      frame:Refresh()
    end, 120)
    Dibs.AceGUI.SetDisabled(confirm, candidate.classification ~= "eligible" or trimText(frame.reconReason) == "")
    Dibs.AceGUI.AddLabel(transferShell, page, "The note is stored in the audit trail with the exact date, time, response, difficulty and vote evidence.", true)
    transferShell.window:Show()
    if transferShell.window.DoLayout then transferShell.window:DoLayout() end
    if historyTransferRoot.DoLayout then historyTransferRoot:DoLayout() end
    if transferShell.window.DoLayout then transferShell.window:DoLayout() end
    return true
  end

  frame.SetStatus = function(self, message, tone)
    self.statusMessage = tostring(message or "")
    local progress = Dibs.Wizard.GetSetupProgress and Dibs.Wizard.GetSetupProgress() or {}
    if self.activeTab == "wizard" or progress.correctionRoute == self.activeTab then
      self.setupFeedback = { text = self.statusMessage, tone = tone or "warning" }
      return
    end
    Dibs.Message(self.statusMessage)
  end

  frame.CloseHistoryTransfer = function()
    if closeHistoryTransfer then closeHistoryTransfer() end
  end

  local requestDetailShell
  local requestDetailRoot
  local requestDetailFooter
  local requestChildDialog
  local activeConfirmationDialog
  local openRequestDetail

  local function closeRequestChildren()
    if Dibs.AceGUI and Dibs.AceGUI.HideContextMenu then Dibs.AceGUI.HideContextMenu() end
    if requestChildDialog and requestChildDialog.window then requestChildDialog.window:Hide() end
    requestChildDialog = nil
  end

  local function closeReasonConfirmation()
    if activeConfirmationDialog and activeConfirmationDialog.window then activeConfirmationDialog.window:Hide() end
    activeConfirmationDialog = nil
  end

  local function openReasonConfirmation(config)
    closeReasonConfirmation()
    activeConfirmationDialog = Dibs.AceGUI.CreateWindow(config.title, config.width or 520,
      config.height or 460, { "CENTER", 0, 0 }, config.positionId)
    if not activeConfirmationDialog then return false end
    local dialogShell = activeConfirmationDialog
    if dialogShell.frame and dialogShell.frame.HookScript then
      dialogShell.frame:HookScript("OnHide", function()
        if activeConfirmationDialog == dialogShell then activeConfirmationDialog = nil end
      end)
    end
    local root = Dibs.AceGUI.Create(activeConfirmationDialog, "SimpleGroup", activeConfirmationDialog.window)
    if not root then closeReasonConfirmation(); return false end
    root:SetFullWidth(true)
    root:SetFullHeight(true)
    root:SetLayout("List")
    Dibs.AceGUI.AddHeading(activeConfirmationDialog, root, config.heading, config.help)
    for _, detail in ipairs(config.summary or {}) do
      Dibs.AceGUI.AddSummaryRow(activeConfirmationDialog, root, detail[1], detail[2], 28)
    end
    if config.notice then Dibs.AceGUI.AddLabel(activeConfirmationDialog, root, config.notice, true) end
    local selectedReason = config.defaultReason
    local detailsText = ""
    local reasonControl = Dibs.AceGUI.AddDropdown(activeConfirmationDialog, root, "Reason", config.reasons, function(value)
      selectedReason = value
    end, 440)
    Dibs.AceGUI.SetValue(reasonControl, selectedReason)
    Dibs.AceGUI.SetText(reasonControl, config.reasons[selectedReason])
    local details = Dibs.AceGUI.AddMultilineEditBox(activeConfirmationDialog, root,
      "Details (optional)", function(value) detailsText = value or "" end, 440, 64)
    Dibs.AceGUI.AddTooltip(details, "Details (optional)", (Dibs.L or {}).UI_HELP_DIBS_REASON)
    local message = Dibs.AceGUI.AddLabel(activeConfirmationDialog, root, "", true)
    local footer = Dibs.AceGUI.AddInlineGroup(activeConfirmationDialog, root)
    Dibs.AceGUI.AddButton(activeConfirmationDialog, footer, "Cancel", closeReasonConfirmation, 100)
    Dibs.AceGUI.AddButton(activeConfirmationDialog, footer, config.confirmLabel, function()
      local reasonLabel = config.reasons[selectedReason]
      local meaningfulDetails = trimText(detailsText)
      if selectedReason == "OTHER" and #meaningfulDetails < 3 then
        Dibs.AceGUI.SetText(message, "Enter meaningful details for Other.")
        return
      end
      if not reasonLabel then
        Dibs.AceGUI.SetText(message, "Select a reason.")
        return
      end
      local finalReason = selectedReason == "OTHER" and meaningfulDetails
        or (meaningfulDetails ~= "" and (reasonLabel .. ": " .. meaningfulDetails) or reasonLabel)
      local succeeded, result = config.onConfirm(finalReason, message)
      if succeeded then
        closeReasonConfirmation()
        frame:Refresh()
      elseif result then
        Dibs.AceGUI.SetText(message, tostring(result))
      end
    end, 150)
    if details then setControlText(details, "") end
    activeConfirmationDialog.window:Show()
    if activeConfirmationDialog.window.DoLayout then activeConfirmationDialog.window:DoLayout() end
    return true
  end

  local function openDibsAdminAdjustment(row, delta, seasonId)
    if not row or row.identityAvailable ~= true then
      frame:SetStatus("This roster identity is ambiguous; no adjustment can be made.")
      return false
    end
    local previousBalance = tonumber(row.balance) or 0
    local resultBalance = previousBalance + delta
    local adding = delta > 0
    local reasonId = adding and "MANUAL_ADMIN_ADDITION" or "MANUAL_ADMIN_REMOVAL"
    local reasonLabel = adding and "Manual administrative addition" or "Manual administrative removal"
    return openReasonConfirmation({
      title = "Dibs | Confirm Dibs change", width = 500, height = 460,
      positionId = "DibsManualAdministration",
      heading = adding and "Add 1 DIB" or "Remove 1 DIB",
      help = adding and (Dibs.L or {}).UI_HELP_DIBS_ADD or (Dibs.L or {}).UI_HELP_DIBS_REMOVE,
      summary = {
        { "Player", row.playerName },
        { "Current balance", tostring(previousBalance) },
        { "Adjustment", (adding and "+" or "") .. tostring(delta) },
        { "New balance", tostring(resultBalance) },
      },
      defaultReason = reasonId,
      reasons = {
        [reasonId] = reasonLabel,
        OTHER = "Other",
      },
      confirmLabel = adding and "Add Dib" or "Remove Dib",
      onConfirm = function(reason)
        local currentBalance = Dibs.Ledger.GetBalance(row.playerName, seasonId)
        if tonumber(currentBalance) ~= previousBalance then
          return false, "The balance changed. Close this dialog and review the current balance."
        end
        local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
          and Dibs.ProtectedActions.Execute("ledger.adjust", nil, {
            playerName = row.playerName,
            playerGuid = row.guid,
            amount = delta,
            reason = reason,
            source = "MANUAL_ADMIN",
            seasonId = seasonId,
            confirmation = true,
          })
          or { ok = false, diagnostic = "Protected actions unavailable." }
        if not result.ok then return false, result.diagnostic or result.reasonCode or "Unable to adjust Dibs." end
        frame.dibsAdminStatus = "Dibs adjustment recorded."
        return true
      end,
    })
  end

  local function openAutomaticDibsConfirmation(options)
    local row = options.row
    local isBatch = row == nil
    local summary = {}
    if isBatch then
      summary = {
        { "Players", tostring(options.players) },
        { "Missing allocation", "+" .. tostring(options.total) .. " Dibs" },
      }
    else
      summary = {
        { "Player", row.plainPlayerName },
        { "Rank", tostring(row.rankName or "Guild Member") },
        { "Expected allocation", tostring(row.expected or 0) },
        { "Assigned allocation", tostring(row.assigned or 0) },
        { "Adjustment", "+" .. tostring(row.difference) .. " Dibs" },
      }
    end
    return openReasonConfirmation({
      title = "Dibs | Confirm reconciliation", width = 520, height = 500,
      positionId = "DibsAutomaticReconciliation",
      heading = isBatch and "Confirm Reconcile All" or "Confirm rank reconciliation",
      summary = summary,
      notice = isBatch and "Each player is reconciled independently; partial success is possible." or nil,
      defaultReason = "RANK_RECONCILIATION",
      reasons = {
        RANK_RECONCILIATION = "Rank allocation reconciliation",
        OTHER = "Other",
      },
      confirmLabel = isBatch and "Reconcile All" or "Reconcile",
      onConfirm = function(reason)
        if isBatch then
          local report = Dibs.OfficerUI.ReconcileAllAllocations(options.seasonId, reason, options.rows)
          frame.reconciliationBatchReport = { seasonId = options.seasonId, report = report }
          frame:SetStatus(string.format("Succeeded %d | Stale %d | Skipped %d | Failed %d | Pending %d",
            report.succeeded, report.stale, report.skipped, report.failed, report.pending))
        else
          local result = Dibs.OfficerUI.ReconcileRankAllocation(row, reason)
          local state = result.outcome == "PENDING" and "Proposal sent; awaiting canonical commit."
            or (result.outcome == "COMMITTED" and "Allocation reconciled."
              or tostring(result.diagnostic or result.reasonCode))
          frame:SetStatus(row.plainPlayerName .. ": " .. state)
        end
        return true
      end,
    })
  end

  local function closeRequestDetail()
    closeRequestChildren()
    if requestDetailRoot then Dibs.AceGUI.Clear(requestDetailRoot) end
    if requestDetailShell and requestDetailShell.window then requestDetailShell.window:Hide() end
    frame.disputeDetailOpen = false
  end

  local function openDibsAccountingWorkflow(request)
    closeRequestChildren()
    local playerDisplayName = request.player and request.player.name or request.playerName or ""
    local playerName = playerDisplayName
    if Dibs.Identity and type(Dibs.Identity.ResolveRosterMember) == "function" and playerName ~= "" then
      local ok, resolved = pcall(Dibs.Identity.ResolveRosterMember, playerName)
      if ok and type(resolved) == "table" and resolved.status == "RESOLVED" then playerName = resolved.displayName or playerName end
    end
    local draft = frame.requestAccountingDraft
    if type(draft) ~= "table" or draft.requestID ~= request.requestId then
      draft = { requestID = request.requestId, playerIdentity = playerName, playerDisplayName = playerDisplayName, action = "add", amount = "", reason = "", acknowledged = false }
      frame.requestAccountingDraft = draft
    end
    local function traceAccounting(event, details)
      local developerEnabled = Dibs.DeveloperMode and type(Dibs.DeveloperMode.IsEnabled) == "function"
        and Dibs.DeveloperMode.IsEnabled()
      local debugLogger = _G.Dibs and _G.Dibs.Debug
      if developerEnabled and type(debugLogger) == "function" then
        debugLogger("AdjustDibs " .. tostring(event), details)
      end
    end
    local isReview = frame.requestAccountingReview == true
    requestChildDialog = Dibs.AceGUI.CreateWindow("Dibs | Adjust Dibs", 540, 460, { "CENTER", 0, 0 }, "DibsAccountingWorkflow")
    if not requestChildDialog then return false end
    local host = Dibs.AceGUI.Create(requestChildDialog, "SimpleGroup", requestChildDialog.window)
    if not host then requestChildDialog.window:Hide(); requestChildDialog = nil; return false end
    host:SetFullWidth(true); host:SetFullHeight(true); host:SetLayout("List")
    local body = Dibs.AceGUI.Create(requestChildDialog, "SimpleGroup", host)
    local footer = Dibs.AceGUI.Create(requestChildDialog, "SimpleGroup", host)
    if not body or not footer then requestChildDialog.window:Hide(); requestChildDialog = nil; return false end
    body:SetFullWidth(true); body:SetHeight(408); body:SetLayout("List")
    footer:SetFullWidth(true); footer:SetHeight(42); footer:SetLayout("Flow")
    local panel = Dibs.Midnight and Dibs.Midnight.CreatePanel and Dibs.Midnight.CreatePanel(requestChildDialog, body, "Dibs | Adjust Dibs") or body
    local actionLabels = { add = "Add / Bonus", refund = "Refund", revoke = "Revoke", manual = "Manual correction" }
    local actionValues = { add = "Add / Bonus", refund = "Refund", revoke = "Revoke", manual = "Manual correction" }
    local balanceState = Dibs.Ledger and Dibs.Ledger.GetPlayerState and Dibs.Ledger.GetPlayerState(playerName) or nil
    local before = balanceState and tonumber(balanceState.balance or balanceState.currentBalance)
    local limit = balanceState and tonumber(balanceState.limit or balanceState.maxBalance)
    local reviewBefore = isReview and tonumber(draft.reviewBefore) or before
    if isReview then before = reviewBefore end
    local magnitude = tonumber(draft.amount)
    local delta = magnitude and math.abs(magnitude) or 0
    if draft.action == "revoke" then delta = -delta elseif draft.action == "manual" then delta = magnitude or 0 end
    local after = before and before + delta or nil
    local message
    local function setMessage(text) if message then message:SetText(text or "") end end
    local function validate()
      local currentMagnitude = tonumber(draft.amount)
      local currentDelta = currentMagnitude and math.abs(currentMagnitude) or 0
      if draft.action == "revoke" then currentDelta = -currentDelta elseif draft.action == "manual" then currentDelta = currentMagnitude or 0 end
      local currentAfter = before and before + currentDelta or nil
      if trimText(draft.playerIdentity) == "" then return false, "Player identity could not be resolved." end
      if not currentMagnitude or currentMagnitude == 0 then return false, "Amount must be greater than zero." end
      if draft.action == "manual" and currentMagnitude == 0 then return false, "Enter a signed amount." end
      if trimText(draft.reason) == "" then return false, "Reason is required." end
      if draft.acknowledged ~= true then return false, "Acknowledge the recorded Dibs change first." end
      if not before then return false, "Canonical Dibs state is unavailable." end
      if limit and currentAfter and currentAfter > limit then return false, "The resulting balance exceeds the current policy limit." end
      return true
    end
    if isReview then
      Dibs.AceGUI.AddHeading(requestChildDialog, panel, "Adjust Dibs", "Review the append-only accounting change before confirmation.")
      for _, row in ipairs({
        { "Player", draft.playerIdentity }, { "Action", actionLabels[draft.action] or actionLabels.add },
        { "Before", before and tostring(before) or "Unavailable" }, { "Change", (delta >= 0 and "+" or "") .. tostring(delta) },
        { "After", after and tostring(after) or "Unavailable" }, { "Reason", draft.reason },
      }) do Dibs.AceGUI.AddLabel(requestChildDialog, panel, row[1] .. "\n" .. tostring(row[2] or "Unavailable"), true) end
      Dibs.AceGUI.AddLabel(requestChildDialog, panel, "This correction will be permanently logged. Original history will not be deleted.", true)
    else
      Dibs.AceGUI.AddHeading(requestChildDialog, panel, "Adjust Dibs", "Use one accounting workflow for bonuses, refunds, revokes, and manual corrections.")
      Dibs.AceGUI.AddSummaryRow(requestChildDialog, panel, "Player", playerName, 30)
      local dropdown = Dibs.AceGUI.AddFormRow(requestChildDialog, panel, "Action", function(row)
        return Dibs.AceGUI.AddDropdown(requestChildDialog, row, "", actionValues, function(value)
          draft.action = value or "add"
          openDibsAccountingWorkflow(request)
        end, 300)
      end, 56)
      Dibs.AceGUI.SetValue(dropdown, draft.action)
      Dibs.AceGUI.AddSummaryRow(requestChildDialog, panel, "Current balance", (before and tostring(before) or "Unavailable") .. (limit and (" / " .. tostring(limit)) or ""), 28)
      local changeLabel
      local resultLabel
      local function refreshPreview(value)
        draft.amount = value or ""
        local currentMagnitude = tonumber(draft.amount)
        local currentDelta = currentMagnitude and math.abs(currentMagnitude) or 0
        if draft.action == "revoke" then currentDelta = -currentDelta elseif draft.action == "manual" then currentDelta = currentMagnitude or 0 end
        local currentAfter = before and before + currentDelta or nil
        if changeLabel and changeLabel.SetText then changeLabel:SetText((currentDelta >= 0 and "+" or "") .. tostring(currentDelta)) end
        if resultLabel and resultLabel.SetText then resultLabel:SetText((currentAfter and tostring(currentAfter) or "Unavailable") .. (limit and (" / " .. tostring(limit)) or "")) end
      end
      local amount = Dibs.AceGUI.AddFormRow(requestChildDialog, panel, "Amount", function(row)
        return Dibs.AceGUI.AddEditBox(requestChildDialog, row, "", refreshPreview, 160)
      end, 54)
      setControlText(amount, draft.amount)
      changeLabel = Dibs.AceGUI.AddSummaryRow(requestChildDialog, panel, "Change", (delta >= 0 and "+" or "") .. tostring(delta), 28)
      resultLabel = Dibs.AceGUI.AddSummaryRow(requestChildDialog, panel, "Result", (after and tostring(after) or "Unavailable") .. (limit and (" / " .. tostring(limit)) or ""), 28)
      local reason = Dibs.AceGUI.AddFormRow(requestChildDialog, panel, "Reason", function(row)
        local edit = Dibs.AceGUI.AddMultilineEditBox(requestChildDialog, row, "", function(value) draft.reason = value or "" end, 460, 76)
        setControlText(edit, draft.reason)
        return edit
      end, 106)
      Dibs.AceGUI.AddFormRow(requestChildDialog, panel, "", function(row)
        return Dibs.AceGUI.AddCheckBox(requestChildDialog, row, "I understand this changes recorded Dibs data", draft.acknowledged, function(value) draft.acknowledged = value == true end, 460)
      end, 34)
      message = Dibs.AceGUI.AddLabel(requestChildDialog, panel, "", true)
      if before and magnitude and limit and after > limit then setMessage("The resulting balance exceeds the current policy limit.") end
    end
    Dibs.AceGUI.AddButton(requestChildDialog, footer, isReview and "Back" or "Cancel", function()
      if isReview then frame.requestAccountingReview = false; openDibsAccountingWorkflow(request) else closeRequestChildren() end
    end, 100)
    local primary = Dibs.AceGUI.AddButton(requestChildDialog, footer, isReview and "Confirm action" or "Review", function()
      traceAccounting("Confirm clicked", {
        requestID = draft.requestID, player = draft.playerIdentity, action = draft.action,
        amount = draft.amount, reason = draft.reason, acknowledged = draft.acknowledged,
      })
      if isReview and draft.committing == true then
        setMessage("Adjustment is already being applied.")
        return
      end
      if not isReview then
        local valid, reason = validate()
        if not valid then
          traceAccounting("Review rejected", reason)
          setMessage(reason)
          return
        end
        draft.reviewBefore = before
        frame.requestAccountingReview = true
        openDibsAccountingWorkflow(request)
        return
      end
      local valid, reason = validate()
      if not valid then setMessage(reason); return end
      local currentState = Dibs.Ledger and Dibs.Ledger.GetPlayerState and Dibs.Ledger.GetPlayerState(playerName) or nil
      local currentBefore = currentState and tonumber(currentState.balance or currentState.currentBalance)
      if not currentBefore then setMessage("Canonical Dibs state is unavailable."); return end
      if currentBefore ~= reviewBefore then setMessage("Balance changed since Review. Please review again."); return end
      local actionPermission = draft.action == "refund" and "ledger.refund" or "ledger.adjust"
      local permissionDecision = Dibs.Permissions and Dibs.Permissions.Evaluate and Dibs.Permissions.Evaluate(actionPermission, nil)
      if not permissionDecision or permissionDecision.allowed ~= true then
        traceAccounting("Permission rejected", permissionDecision)
        setMessage(permissionDecision and permissionDecision.diagnostic or "You do not have permission.")
        return
      end
      local action = draft.action == "refund" and "refund" or draft.action == "revoke" and "revoke" or "adjustment"
      local options = { amount = draft.action == "manual" and tonumber(draft.amount) or math.abs(tonumber(draft.amount)), reason = draft.reason, confirmed = true,
        expectedRevision = request.revision }
      draft.committing = true
      local callOK, result, reasonCode = pcall(Dibs.Disputes.Resolve, request.requestId, action, options, Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
      if not callOK then
        draft.committing = false
        traceAccounting("Resolve error", result)
        setMessage("Unable to apply Dibs adjustment: " .. tostring(result))
        return
      end
      traceAccounting("Resolve returned", { ok = result and result.ok, reasonCode = reasonCode, transaction = result and result.transaction and result.transaction.transactionId })
      if not result or result.ok == false then
        draft.committing = false
        setMessage("Unable to apply Dibs adjustment: " .. tostring(reasonCode or result and (result.reasonCode or result.diagnostic) or "unknown error"))
        return
      end
      local refreshed = Dibs.Ledger and Dibs.Ledger.GetPlayerState and Dibs.Ledger.GetPlayerState(playerName) or nil
      local canonicalAfter = refreshed and tonumber(refreshed.balance or refreshed.currentBalance)
      if not canonicalAfter or canonicalAfter ~= reviewBefore + delta then
        draft.committing = false
        traceAccounting("Canonical verification failed", { expected = reviewBefore + delta, actual = canonicalAfter })
        setMessage("The canonical balance could not be verified after the adjustment.")
        return
      end
      local reference = result.transaction and result.transaction.transactionId or result.value and result.value.transactionId or result.correctionTransactionId
      frame.requestAccountingSuccess = { requestID = request.requestId, player = playerName, before = reviewBefore, delta = delta, after = canonicalAfter, reference = reference, reason = draft.reason, outcome = result.outcome or "ACCEPTED_IN_SESSION" }
      frame.requestAccountingReview = false
      closeRequestChildren()
      frame:Refresh()
      local updated = Dibs.Disputes.GetRequest(request.requestId, nil)
      if updated then openRequestDetail(updated) end
    end, 150)
    if not isReview and before and magnitude and limit and after > limit then Dibs.AceGUI.SetDisabled(primary, true) end
    requestChildDialog.window:Show()
    return true
  end

  local function openRequestActionDialog(request, action, title)
    if request and (request.unavailable == true or request.status == "Unavailable") then return false end
    if action == "correct_balance" or action == "refund" or action == "revoke" or action == "adjustment" then
      return openDibsAccountingWorkflow(request)
    end
    closeRequestChildren()
    if action == "historical_import" and not frame.requestHistoricalCandidate then
      local candidate = request.reconciliationCandidate or request.historicalCandidate or request.candidate
      if type(candidate) == "table" and candidate.candidateId then frame.requestHistoricalCandidate = candidate end
    end
    requestChildDialog = Dibs.AceGUI.CreateWindow("Dibs | " .. title, 540, 460, { "CENTER", 0, 0 })
    if not requestChildDialog then return false end
    local root = Dibs.AceGUI.Create(requestChildDialog, "SimpleGroup", requestChildDialog.window)
    if not root then requestChildDialog.window:Hide(); requestChildDialog = nil; return false end
    root:SetFullWidth(true); root:SetFullHeight(true); root:SetLayout("List")
    local body = Dibs.AceGUI.Create(requestChildDialog, "SimpleGroup", root)
    local footer = Dibs.AceGUI.Create(requestChildDialog, "SimpleGroup", root)
    if not body or not footer then requestChildDialog.window:Hide(); requestChildDialog = nil; return false end
    body:SetFullWidth(true); body:SetHeight(408); body:SetLayout("List")
    footer:SetFullWidth(true); footer:SetHeight(42); footer:SetLayout("Flow")
    local workflowPanel = Dibs.Midnight and Dibs.Midnight.CreatePanel and Dibs.Midnight.CreatePanel(requestChildDialog, body, title) or body
    if workflowPanel and workflowPanel ~= root then root = workflowPanel end
    local isReview = frame.requestActionReview == action
    local applyCorrection
    local function updateCorrectionButton()
      if applyCorrection then
        Dibs.AceGUI.SetDisabled(applyCorrection, trimText(frame.disputeCorrectPlayer) == ""
          and (frame.disputeCorrectItemKey == nil or trimText(frame.disputeCorrectItem) == ""))
      end
    end
    Dibs.AceGUI.AddHeading(requestChildDialog, root, title, "This action records through the existing protected request service.")

    local actionPermission = {
      correct_target = "ledger.adjust", correct_balance = "ledger.adjust", refund = "ledger.refund", revoke = "ledger.adjust",
      historical_import = "history.confirm",
    }
    local function permissionDecision()
      local actionId = actionPermission[action]
      if not actionId or not Dibs.Permissions or type(Dibs.Permissions.Evaluate) ~= "function" then return true, nil end
      local ok, decision = pcall(Dibs.Permissions.Evaluate, actionId, nil)
      if not ok or not decision or decision.allowed ~= true then
        return false, decision and (decision.diagnostic or decision.reasonCode) or "Required permission is unavailable."
      end
      return true, nil
    end
    local function errorText(reasonCode)
      local messages = {
        CANONICAL_OPERATION_WRITES_DISABLED = (Dibs.L or {}).REQUEST_CANONICAL_UNAVAILABLE or "Canonical review is not enabled in this candidate. No accounting change was applied.",
        CANONICAL_DISPUTE_OPERATIONS_DISABLED = (Dibs.L or {}).REQUEST_CANONICAL_UNAVAILABLE or "Canonical review is not enabled in this candidate. No accounting change was applied.",
        QUESTION_REQUIRED = "A question is required.", REASON_REQUIRED = "A reason is required.",
        AMOUNT_REQUIRED = "Enter a non-zero numeric amount.", CONFIRMATION_REQUIRED = "Explicit confirmation is required.",
        GUILD_ADMIN_REQUIRED = "Officer permission is required for this action.",
        PROTECTED_ACTION_UNAVAILABLE = "The protected action service is unavailable.",
        CORRECTION_TARGET_REQUIRED = "Select a replacement player or item first.",
        HISTORY_CANDIDATE_REQUIRED = "Select a valid historical candidate first.",
      }
      return messages[tostring(reasonCode)] or ("Action failed: " .. tostring(reasonCode or "unknown error"))
    end
    local function addMultiline(label, stateKey, height)
      return Dibs.AceGUI.AddFormRow(requestChildDialog, root, label, function(row)
        local edit = Dibs.AceGUI.AddMultilineEditBox(requestChildDialog, row, "", function(value) frame[stateKey] = value or "" end, 460, height or 64)
        setControlText(edit, frame[stateKey] or "")
        return edit
      end, (height or 64) + 36)
    end
    local function executeRequestAction(options, validate, successText, service)
      options.expectedRevision = request.revision
      local allowed, permissionReason = permissionDecision()
      if not allowed then return false, permissionReason end
      if validate then
        local valid, validationReason = validate(options)
        if not valid then return false, validationReason end
      end
      local result, reasonCode
      if service then result, reasonCode = service(options) else result, reasonCode = Dibs.Disputes.Resolve(request.requestId, action, options, nil) end
      if not result or result.ok == false then return false, reasonCode or result and (result.reasonCode or result.diagnostic) or "SERVICE_FAILED" end
      frame.disputeStatusMessage = successText
      frame.requestActionReview = nil
      frame.requestSuccess = {
        requestId = request.requestId, action = successText,
        outcome = result.outcome or (result.changedBalance == true and "ACCEPTED_IN_SESSION" or nil),
        transaction = result.transaction or result.value, reference = result.transaction and result.transaction.transactionId or result.value and result.value.transactionId,
      }
      if requestChildDialog and requestChildDialog.window then requestChildDialog.window:Hide() end
      requestChildDialog = nil
      frame:Refresh()
      local updated = Dibs.Disputes.GetRequest(request.requestId, nil)
      if updated then openRequestDetail(updated) end
      return true
    end

    if action ~= "correct_target" then
      if action == "no_correction" then
        Dibs.AceGUI.AddLabel(requestChildDialog, root, (Dibs.L or {}).REQUEST_NO_CORRECTION_HELP
          or "Close this review without changing Dibs balances or ledger transactions.", true)
      end
      local stateKey = action == "ask_information" and "requestQuestion"
        or action == "no_correction" and "requestResolutionNote"
        or action == "reject" and "requestRejectReason"
        or "requestActionReason"
      local label = action == "ask_information" and "Message / question"
        or action == "no_correction" and "Resolution note"
        or action == "reject" and "Reason" or "Reason / note"
      local playerName = request.player and request.player.name or request.playerName or "Unavailable"
      if action == "correct_balance" or action == "refund" or action == "revoke" then
        Dibs.AceGUI.AddSummaryRow(requestChildDialog, root, "Player", playerName, 30)
        local balance = Dibs.Ledger and Dibs.Ledger.GetPlayerState and Dibs.Ledger.GetPlayerState(playerName) or {}
        if action == "correct_balance" then
          Dibs.AceGUI.AddLabel(requestChildDialog, root, "Adjust Dibs for " .. tostring(request.categoryLabel or request.category or "this request"), true)
          Dibs.AceGUI.AddSummaryRow(requestChildDialog, root, "Current balance", balance.balance or "Unavailable", 28)
          Dibs.AceGUI.AddLabel(requestChildDialog, root, "The request category determines whether the adjustment adds or refunds Dibs.", true)
        elseif action == "refund" then
          Dibs.AceGUI.AddLabel(requestChildDialog, root, "Refund the recorded Dib for this request.", true)
        else
          Dibs.AceGUI.AddLabel(requestChildDialog, root, "Revoke a Dib by appending a negative ledger adjustment.", true)
        end
        if not isReview then
          frame.requestActionAmount = frame.requestActionAmount or ""
          Dibs.AceGUI.AddFormRow(requestChildDialog, root, action == "correct_balance" and "Dib adjustment amount" or "Dib amount", function(row)
            return Dibs.AceGUI.AddEditBox(requestChildDialog, row, "", function(value) frame.requestActionAmount = value or "" end, 180)
          end, 54)
          local amount = Dibs.AceGUI.AddLabel(requestChildDialog, root, "Enter a positive integer amount; the service applies the authoritative sign.", true)
          Dibs.AceGUI.AddTooltip(amount, "Amount", "This value is sent to the existing ledger correction service.")
          addMultiline("Reason", stateKey, 54)
          if frame.requestActionConfirmed == nil then frame.requestActionConfirmed = false end
          Dibs.AceGUI.AddFormRow(requestChildDialog, root, "", function(row)
            return Dibs.AceGUI.AddCheckBox(requestChildDialog, row, "I understand this changes recorded Dibs data", frame.requestActionConfirmed, function(value) frame.requestActionConfirmed = value == true end, 460)
          end, 34)
        end
      elseif action == "historical_import" then
        local candidate = frame.requestHistoricalCandidate
        if candidate then
          for _, entry in ipairs({ { "Item", candidate.itemLink or candidate.itemID }, { "Winner", candidate.playerName }, { "Encounter", tostring(candidate.instanceName or "Unavailable") .. " / " .. tostring(candidate.encounterName or "Unavailable") }, { "Difficulty", candidate.difficultyText or candidate.difficulty }, { "Award date", candidate.originalAwardTimeText or candidate.originalAwardTime }, { "Evidence", candidate.classification } }) do
            Dibs.AceGUI.AddLabel(requestChildDialog, root, entry[1] .. ": " .. tostring(entry[2] or "Unavailable"), true)
          end
        else
          Dibs.AceGUI.AddLabel(requestChildDialog, root, "No valid historical candidate is selected.", true)
        end
        if not isReview then addMultiline("Reason / note", stateKey, 54) end
      else
        if not isReview then addMultiline(label, stateKey, 64) end
      end
      if isReview then
        Dibs.AceGUI.AddHeading(requestChildDialog, root, "Review", "Confirm the exact action below. Original history is preserved.")
        Dibs.AceGUI.AddSummaryRow(requestChildDialog, root, "Request", request.requestId or "Unavailable", 28)
        Dibs.AceGUI.AddSummaryRow(requestChildDialog, root, "Action", title, 28)
        if action == "refund" or action == "revoke" or action == "correct_balance" or action == "adjustment" then
          Dibs.AceGUI.AddSummaryRow(requestChildDialog, root, "Amount", frame.requestActionAmount or "Unavailable", 28)
        end
        Dibs.AceGUI.AddSummaryRow(requestChildDialog, root, "Reason", frame[stateKey] or "Unavailable", 34)
        Dibs.AceGUI.AddLabel(requestChildDialog, root, action == "no_correction"
          and ((Dibs.L or {}).REQUEST_NO_CORRECTION_HELP or "Close this review without changing Dibs balances or ledger transactions.")
          or ((Dibs.L or {}).REQUEST_DECISION_LOGGED or "This decision will be logged. Original history will not be deleted."), true)
      end
      local message = Dibs.AceGUI.AddLabel(requestChildDialog, root, "", true)
      local cancel = Dibs.AceGUI.AddButton(requestChildDialog, footer, isReview and "Back" or "Cancel", function()
        if isReview then frame.requestActionReview = nil; openRequestActionDialog(request, action, title) else closeRequestChildren() end
      end, 90)
      local actionText = isReview and (action == "ask_information" and "Confirm question" or action == "no_correction" and ((Dibs.L or {}).REQUEST_CONFIRM_NO_CORRECTION or "Confirm closure without correction") or action == "reject" and "Confirm reject" or action == "refund" and "Confirm refund" or action == "revoke" and "Confirm revoke" or action == "historical_import" and "Confirm import" or action == "adjustment" and "Confirm adjustment" or "Confirm action") or "Review"
      local confirm = Dibs.AceGUI.AddButton(requestChildDialog, footer, actionText, function()
        if not isReview then frame.requestActionReview = action; openRequestActionDialog(request, action, title); return end
        local options = { reason = frame[stateKey] or "", question = frame[stateKey] or "" }
        local amount = tonumber(frame.requestActionAmount)
        if action == "correct_balance" or action == "refund" or action == "revoke" then options.amount = amount; options.confirmed = frame.requestActionConfirmed == true end
        local candidate = frame.requestHistoricalCandidate
        if action == "historical_import" then
          if not candidate then message:SetText(errorText("HISTORY_CANDIDATE_REQUIRED")); return end
          options = { reason = frame[stateKey] or "", mode = "manual", confirmation = true, manualAcknowledgement = true, candidate = candidate }
        end
        local ok, failure = executeRequestAction(options, function(payload)
          if action == "historical_import" then
            return frame.requestHistoricalCandidate and frame.requestHistoricalCandidate.candidateId ~= nil, "HISTORY_CANDIDATE_REQUIRED"
          end
          if action == "ask_information" and trimText(payload.question) == "" then return false, "QUESTION_REQUIRED" end
          if action ~= "under_review" and action ~= "reopen" and trimText(payload.reason) == "" then return false, "REASON_REQUIRED" end
          if action == "correct_balance" or action == "refund" or action == "revoke" then
            if payload.amount == nil or payload.amount == 0 then return false, "AMOUNT_REQUIRED" end
            if payload.confirmed ~= true then return false, "CONFIRMATION_REQUIRED" end
          end
          return true
        end, action == "ask_information" and "Information requested." or action == "no_correction" and ((Dibs.L or {}).REQUEST_RESOLVED_NO_CORRECTION or "Review closed without changing Dibs balances.") or action == "reject" and "Request rejected." or action == "historical_import" and "Historical record imported." or "Request updated.", action == "historical_import" and function(payload)
          local candidate = payload.candidate
          return Dibs.RCLootCouncil.ConfirmReconciliationCandidate(candidate.reconciliationSessionId or candidate.sessionId, candidate.candidateId, payload, nil)
        end or nil)
        if not ok then message:SetText(errorText(failure)) end
      end, 150)
      local allowed, permissionReason = permissionDecision()
      if not allowed then Dibs.AceGUI.SetDisabled(confirm, true); message:SetText(errorText(permissionReason)) end
      requestChildDialog.window:Show()
      return true
    end

    if action == "correct_target" then
      if not isReview then
        local evidence = request.evidence and request.evidence[1] or {}
      Dibs.AceGUI.AddLabel(requestChildDialog, root, "Reassign loot: select the replacement player, item, or both from authoritative guild and Adventure Guide data.", true)
      if frame.disputeTargetRequestId ~= request.requestId then
        frame.disputeTargetRequestId = request.requestId
        frame.disputeCorrectPlayer, frame.disputeCorrectItem = nil, nil
        frame.disputeCorrectItemKey = nil
      end
      local playerChoices = buildGuildMemberChoices("", frame.disputeCorrectPlayer)
      local playerDropdown = Dibs.AceGUI.AddDropdown(requestChildDialog, root, "Correct player", playerChoices, function(value)
        frame.disputeCorrectPlayer = value and tostring(value) ~= "" and tostring(value) or nil
        frame.disputeTargetRequestId = request.requestId
        updateCorrectionButton()
      end, 320)
      if playerDropdown then
        if frame.disputeCorrectPlayer then Dibs.AceGUI.SetValue(playerDropdown, frame.disputeCorrectPlayer)
        else Dibs.AceGUI.SetText(playerDropdown, "Select a guild player...") end
      end
      local itemCatalog = {}
      if Dibs.EncounterJournal and type(Dibs.EncounterJournal.GetLootCatalog) == "function" then
        itemCatalog = Dibs.EncounterJournal.GetLootCatalog("", { limit = 3500 }) or {}
      end
      frame.disputeCorrectPlayer = frame.disputeCorrectPlayer
      frame.disputeCorrectItemQuery = frame.disputeCorrectItemQuery or ""
      frame.disputeItemCatalogByKey = {}
      for _, candidate in ipairs(itemCatalog) do frame.disputeItemCatalogByKey[tostring(candidate.key)] = candidate end
      local itemChoices, itemMeta = {}, {}
      local function openLootRules()
        closeRequestChildren()
        frame:SelectTab("lootTypes")
      end
      local function showItemSearchState(filteredByRules)
        if filteredByRules then
          Dibs.AceGUI.AddLabel(requestChildDialog, root, "No eligible items match the current Loot Rules.", true)
          Dibs.AceGUI.AddButton(requestChildDialog, root, "Open Loot Rules", openLootRules, 150)
        elseif next(itemChoices or {}) == nil then
          Dibs.AceGUI.AddLabel(requestChildDialog, root, "No eligible raid items found.", true)
        end
      end
      local itemDropdown
      local search = Dibs.AceGUI.AddEditBox(requestChildDialog, root, "Search Adventure Guide", function(value)
        frame.disputeCorrectItemQuery = value or ""
        local context = itemCandidateContext(request, evidence)
        context.expansionID, context.seasonID = frame.disputeCorrectExpansionID, frame.disputeCorrectSeasonID
        context.raidID, context.bossID = frame.disputeCorrectRaidID, frame.disputeCorrectBossID
        local choices, _, filteredByRules = buildAdventureGuideItemChoices(itemCatalog, frame.disputeCorrectItemQuery, frame.disputeCorrectItemKey, 200, context)
        if itemDropdown and itemDropdown.SetList then itemDropdown:SetList(choices) end
        itemChoices = choices or {}
        showItemSearchState(filteredByRules)
      end, 360)
      setControlText(search, frame.disputeCorrectItemQuery)
      local function refreshCorrectionItems()
        local context = itemCandidateContext(request, evidence)
        context.expansionID, context.seasonID = frame.disputeCorrectExpansionID, frame.disputeCorrectSeasonID
        context.raidID, context.bossID = frame.disputeCorrectRaidID, frame.disputeCorrectBossID
        local filteredByRules
        itemChoices, _, filteredByRules = buildAdventureGuideItemChoices(itemCatalog, frame.disputeCorrectItemQuery, frame.disputeCorrectItemKey, 200, context)
        if itemDropdown and itemDropdown.SetList then itemDropdown:SetList(itemChoices) end
        showItemSearchState(filteredByRules)
      end
      refreshCorrectionItems()
      itemDropdown = Dibs.AceGUI.AddDropdown(requestChildDialog, root, "Correct item", itemChoices, function(value)
        local item = itemCatalog and frame.disputeItemCatalogByKey and frame.disputeItemCatalogByKey[tostring(value)]
        if not item then
          for _, candidate in ipairs(itemCatalog or {}) do if tostring(candidate.key) == tostring(value) then item = candidate break end end
        end
        frame.disputeCorrectItemKey = item and tostring(item.key) or nil
        frame.disputeCorrectItem = item and (item.itemLink or ("item:" .. tostring(item.itemID))) or nil
        frame.disputeTargetRequestId = request.requestId
        updateCorrectionButton()
      end, 360)
      if itemDropdown then
        if frame.disputeCorrectItemKey and itemChoices[frame.disputeCorrectItemKey] then Dibs.AceGUI.SetValue(itemDropdown, frame.disputeCorrectItemKey)
        else Dibs.AceGUI.SetText(itemDropdown, "Select an Adventure Guide item...") end
      end
      local filterState = {
        expansionID = frame.disputeCorrectExpansionID,
        seasonID = frame.disputeCorrectSeasonID,
        raidID = frame.disputeCorrectRaidID,
        bossID = frame.disputeCorrectBossID,
      }
      if not filterState.expansionID then filterState.expansionID = getCurrentExpansionID() and tostring(getCurrentExpansionID()) or nil end
      if not filterState.seasonID and filterState.expansionID and Dibs.EncounterJournal and Dibs.EncounterJournal.GetCurrentGameSeason then
        local currentSeason = select(1, Dibs.EncounterJournal.GetCurrentGameSeason())
        filterState.seasonID = currentSeason and tostring(currentSeason) or nil
      end
      frame.disputeCorrectExpansionID, frame.disputeCorrectSeasonID = filterState.expansionID, filterState.seasonID
      local expansionChoices, seasonChoices, raidChoices, bossChoices = buildAdventureGuideFilterChoices(itemCatalog, filterState)
      local expansionDropdown, seasonDropdown, raidDropdown, bossDropdown
      local function filterChanged(field, value)
        local previous = frame[field]
        frame[field] = filterValue(value)
        if field == "disputeCorrectExpansionID" and previous ~= frame[field] then
          frame.disputeCorrectSeasonID, frame.disputeCorrectRaidID, frame.disputeCorrectBossID = nil, nil, nil
        elseif field == "disputeCorrectSeasonID" and previous ~= frame[field] then
          frame.disputeCorrectRaidID, frame.disputeCorrectBossID = nil, nil
        elseif field == "disputeCorrectRaidID" and previous ~= frame[field] then
          frame.disputeCorrectBossID = nil
        end
        if previous ~= frame[field] then
          frame.disputeCorrectItemKey, frame.disputeCorrectItem = nil, nil
        end
        refreshCorrectionItems()
        local state = {
          expansionID = frame.disputeCorrectExpansionID,
          seasonID = frame.disputeCorrectSeasonID,
          raidID = frame.disputeCorrectRaidID,
          bossID = frame.disputeCorrectBossID,
        }
        local nextExpansion, nextSeason, nextRaid, nextBoss = buildAdventureGuideFilterChoices(itemCatalog, state)
        if expansionDropdown then expansionDropdown:SetList(nextExpansion) end
        if seasonDropdown then seasonDropdown:SetList(nextSeason) end
        if raidDropdown then raidDropdown:SetList(nextRaid) end
        if bossDropdown then bossDropdown:SetList(nextBoss) end
      end
      expansionDropdown = Dibs.AceGUI.AddDropdown(requestChildDialog, root, "Expansion", expansionChoices, function(value) filterChanged("disputeCorrectExpansionID", value) end, 180)
      seasonDropdown = Dibs.AceGUI.AddDropdown(requestChildDialog, root, "Season", seasonChoices, function(value) filterChanged("disputeCorrectSeasonID", value) end, 180)
      raidDropdown = Dibs.AceGUI.AddDropdown(requestChildDialog, root, "Raid", raidChoices, function(value) filterChanged("disputeCorrectRaidID", value) end, 180)
      bossDropdown = Dibs.AceGUI.AddDropdown(requestChildDialog, root, "Boss", bossChoices, function(value) filterChanged("disputeCorrectBossID", value) end, 180)
        frame.disputeCorrectPlayer = frame.disputeCorrectPlayer
      end
    end
    local actionMessage = Dibs.AceGUI.AddLabel(requestChildDialog, root, "", true)
    if not isReview then
      local reason = Dibs.AceGUI.AddFormRow(requestChildDialog, root, "Reason", function(row)
        return Dibs.AceGUI.AddEditBox(requestChildDialog, row, "", function(value) frame.requestDetailReason = value or "" end, 360)
      end, 54)
      setControlText(reason, frame.requestDetailReason or "")
      if frame.requestActionConfirmed == nil then frame.requestActionConfirmed = false end
      Dibs.AceGUI.AddFormRow(requestChildDialog, root, "", function(row)
        return Dibs.AceGUI.AddCheckBox(requestChildDialog, row, "I understand this changes recorded Dibs data", frame.requestActionConfirmed, function(value)
          frame.requestActionConfirmed = value == true
        end, 360)
      end, 34)
    end
    local actions = Dibs.AceGUI.AddInlineGroup(requestChildDialog, footer)
    Dibs.AceGUI.AddButton(requestChildDialog, actions, isReview and "Back" or "Cancel", function()
      if isReview then frame.requestActionReview = nil; openRequestActionDialog(request, action, title) else requestChildDialog.window:Hide(); requestChildDialog = nil end
    end, 90)
    if isReview then
      Dibs.AceGUI.AddHeading(requestChildDialog, root, "Review", "Confirm the exact target correction. Original evidence remains immutable.")
      Dibs.AceGUI.AddLabel(requestChildDialog, root, "Player: " .. tostring(frame.disputeCorrectPlayer or "Unchanged"), true)
      Dibs.AceGUI.AddLabel(requestChildDialog, root, "Item: " .. tostring(frame.disputeCorrectItem or "Unchanged"), true)
      Dibs.AceGUI.AddLabel(requestChildDialog, root, "Reason: " .. tostring(frame.requestDetailReason or "Unavailable"), true)
      Dibs.AceGUI.AddLabel(requestChildDialog, root, "This correction creates an append-only audited record.", true)
    end
    applyCorrection = Dibs.AceGUI.AddButton(requestChildDialog, actions, isReview and "Confirm reassign" or "Review", function()
      if not isReview then frame.requestActionReview = action; openRequestActionDialog(request, action, title); return end
      if action == "correct_target" and trimText(frame.disputeCorrectPlayer) == ""
        and (frame.disputeCorrectItemKey == nil or trimText(frame.disputeCorrectItem) == "") then return end
      local options = { reason = frame.requestDetailReason or "", confirmed = frame.requestActionConfirmed == true, expectedRevision = request.revision }
      if action == "correct_target" then
        options.playerName = frame.disputeCorrectPlayer
        options.itemLink = frame.disputeCorrectItem
        local item = frame.disputeItemCatalogByKey and frame.disputeItemCatalogByKey[frame.disputeCorrectItemKey]
        options.itemID = item and item.itemID or nil
      end
      local result, reasonCode = Dibs.Disputes.Resolve(request.requestId, action, options, nil)
      frame.disputeStatusMessage = result and "Request updated." or ("Unable to update request: " .. tostring(reasonCode or "unknown"))
      if not result then actionMessage:SetText(errorText(reasonCode)); return end
      frame.requestActionReview = nil
      frame.requestSuccess = { requestId = request.requestId, action = "Reassign loot applied", reference = result.correctionTransactionId or result.transaction and result.transaction.transactionId, outcome = result.outcome or (result.changedBalance and "ACCEPTED_IN_SESSION" or "ATTRIBUTION_ONLY") }
      if requestChildDialog and requestChildDialog.window then requestChildDialog.window:Hide() end
      requestChildDialog = nil
      closeRequestDetail(); frame:Refresh()
    end, 150)
    if action == "correct_target" then Dibs.AceGUI.SetDisabled(applyCorrection, true) end
    updateCorrectionButton()
    requestChildDialog.window:Show()
    return true
  end

  openRequestDetail = function(request)
    if not request then return false end
    if not requestDetailShell or not requestDetailShell.window then
      requestDetailShell = Dibs.AceGUI.CreateWindow("RCLootCouncil - Dibs | Request", 600, 430, { "CENTER", 0, 0 }, "OfficerRequestDetail")
      if not requestDetailShell then return false end
      frame.requestDetailShell = requestDetailShell
      requestDetailRoot = Dibs.AceGUI.AddScrollableList(requestDetailShell, requestDetailShell.window, 320, 110)
      requestDetailFooter = Dibs.AceGUI.Create(requestDetailShell, "SimpleGroup", requestDetailShell.window)
      if requestDetailFooter then
        requestDetailFooter:SetFullWidth(true); requestDetailFooter:SetHeight(38); requestDetailFooter:SetLayout("Flow")
      end
    end
    if not requestDetailRoot then return false end
    frame.requestDetailRoot = requestDetailRoot
    Dibs.AceGUI.Clear(requestDetailRoot)
    requestDetailRoot:SetFullWidth(true); requestDetailRoot:SetFullHeight(false); requestDetailRoot:SetLayout("List")
    if requestDetailFooter then Dibs.AceGUI.Clear(requestDetailFooter) end
    frame.disputeDetailOpen = true
    frame.disputeSelectedId = request.requestId
    local evidence = request.evidence and request.evidence[1] or {}
    local summary = requestEvidencePresentation(request, evidence)
    Dibs.AceGUI.AddHeading(requestDetailShell, requestDetailRoot, "Request #" .. tostring(request.requestId or "Unavailable"), "Review this request and choose a normal support action.")
    if frame.requestAccountingSuccess and frame.requestAccountingSuccess.requestID == request.requestId then
      local success = frame.requestAccountingSuccess
      local outcomeLabel, outcomeHelp = Dibs.OfficerUI.DescribeCorrectionOutcome(success.outcome)
      Dibs.AceGUI.AddHeader(requestDetailShell, requestDetailRoot, outcomeLabel)
      Dibs.AceGUI.AddLabel(requestDetailShell, requestDetailRoot, outcomeHelp, true)
      local successSection = Dibs.Midnight and Dibs.Midnight.CreatePanel and Dibs.Midnight.CreatePanel(requestDetailShell, requestDetailRoot, "Dibs adjustment applied") or requestDetailRoot
      for _, row in ipairs({
        { "Player", success.player }, { "Before", success.before },
        { "Change", (tonumber(success.delta) or 0) >= 0 and "+" .. tostring(success.delta) or tostring(success.delta) },
        { "After", success.after }, { "Reference", success.reference or "audit event recorded" }, { "Reason", success.reason },
      }) do Dibs.AceGUI.AddLabel(requestDetailShell, successSection, row[1] .. "\n" .. tostring(row[2] or "Unavailable"), true) end
      Dibs.AceGUI.AddButton(requestDetailShell, successSection, "Back to Request", function()
        frame.requestAccountingSuccess = nil
        frame.requestAccountingDraft = nil
        openRequestDetail(request)
      end, 150)
    end
    if frame.requestSuccess and frame.requestSuccess.requestId == request.requestId then
      local successSection = Dibs.Midnight and Dibs.Midnight.CreatePanel and Dibs.Midnight.CreatePanel(requestDetailShell, requestDetailRoot, "Action applied") or requestDetailRoot
      local outcomeLabel, outcomeHelp = Dibs.OfficerUI.DescribeCorrectionOutcome(frame.requestSuccess.outcome)
      Dibs.AceGUI.AddHeading(requestDetailShell, successSection,
        frame.requestSuccess.outcome and outcomeLabel or tostring(frame.requestSuccess.action))
      if frame.requestSuccess.outcome then Dibs.AceGUI.AddLabel(requestDetailShell, successSection, outcomeHelp, true) end
      Dibs.AceGUI.AddLabel(requestDetailShell, successSection, "Player: " .. tostring(request.player and request.player.name or request.playerName or "Unavailable"), true)
      Dibs.AceGUI.AddLabel(requestDetailShell, successSection, "Reference: " .. tostring(frame.requestSuccess.reference or "audit event recorded"), true)
      Dibs.AceGUI.AddLabel(requestDetailShell, successSection, "Original history was preserved; the change was appended to the audit trail.", true)
      Dibs.AceGUI.AddButton(requestDetailShell, successSection, "Back to Request", function() frame.requestSuccess = nil; openRequestDetail(request) end, 150)
    end
    local summarySection = Dibs.Midnight and Dibs.Midnight.CreatePanel and Dibs.Midnight.CreatePanel(requestDetailShell, requestDetailRoot, "Request summary") or requestDetailRoot
    local function addRequestField(label, value)
      Dibs.AceGUI.AddLabel(requestDetailShell, summarySection, label, true)
      Dibs.AceGUI.AddLabel(requestDetailShell, summarySection, tostring(value or "Unavailable"), true)
    end
    addRequestField("Player", summary.player ~= "" and summary.player or "Unavailable")
    addRequestField("Issue", summary.issue ~= "" and summary.issue or "Other")
    addRequestField("Item", summary.item ~= "" and summary.item or "Unavailable")
    addRequestField("Status", tostring(request.status or "Open"))
    local operationState, operationReason = Dibs.OfficerUI.GetRequestOperationState(request)
    if operationState then
      local label, help = Dibs.OfficerUI.DescribeOperationState(operationState)
      addRequestField(label, help)
      if operationReason then addRequestField((Dibs.L or {}).DISPUTE_REPORT_DIAGNOSTIC, operationReason) end
    end
    addRequestField("Description", summary.note ~= "" and summary.note or "No note provided")
    addRequestField("Evidence", summary.evidence)
    local strings = Dibs.L or {}
    addRequestField(strings.REQUEST_ASSIGNED or "Responsible officer", request.assignedTo or (strings.REQUEST_UNASSIGNED or "Unassigned"))
    addRequestField(strings.REQUEST_ACTIVITY or "Last activity", formatHistoryDate(request.lastUpdatedAt or request.createdAt))
    addRequestField(strings.REQUEST_FOLLOWUP or "Next follow-up", request.followUpAt and formatHistoryDate(request.followUpAt) or (strings.REQUEST_NO_DUE or "Not scheduled"))
    if request.delivery then
      local labels = { queued = strings.REQUEST_QUEUED or "Queued", sent = strings.REQUEST_SENT or "Sent; awaiting receipt",
        received = strings.REQUEST_RECEIVED or "Received", error = strings.REQUEST_ERROR or "Delivery error" }
      addRequestField(strings.REQUEST_DELIVERY or "Delivery",
        tostring(labels[request.delivery.state] or request.delivery.state)
          .. (request.delivery.reason and (" — " .. request.delivery.reason) or ""))
    end
    local sharedWritable = not request.deliveryAuthority or Dibs.RequestDelivery and Dibs.RequestDelivery.CanMutate(request)
    if not sharedWritable then
      Dibs.AceGUI.AddLabel(requestDetailShell, summarySection, strings.REQUEST_COORDINATOR_ONLY or "Shared request: review is read-only here. Use the current coordinator client for changes.", true)
    end
    local replyRows = {}
    for _, reply in ipairs(request.replies or {}) do
      replyRows[#replyRows + 1] = { tostring(reply.author), formatHistoryDate(reply.createdAt), tostring(reply.boundedText or "") }
    end
    if #replyRows > 0 then
      Dibs.AceGUI.AddTable(requestDetailShell, summarySection, {
        { title = strings.REQUEST_REPLY_AUTHOR or "Author", width = 85 },
        { title = strings.REQUEST_REPLY_DATE or "Date", width = 125 },
        { title = strings.REQUEST_PUBLIC_REPLY or "Public reply", width = 300 },
      }, replyRows, 150)
    end
    Dibs.AceGUI.AddButton(requestDetailShell, summarySection, frame.disputeTechnicalExpanded and "Hide technical details" or "Show technical details", function()
      frame.disputeTechnicalExpanded = not frame.disputeTechnicalExpanded
      openRequestDetail(request)
    end, 180)
    if frame.disputeTechnicalExpanded then
      local technicalSection = Dibs.Midnight and Dibs.Midnight.CreatePanel and Dibs.Midnight.CreatePanel(requestDetailShell, requestDetailRoot, "Technical details") or requestDetailRoot
      for _, field in ipairs({
        { "Evidence source", evidence.source }, { "Integration", evidence.integrationStatus },
        { "Transaction", evidence.transactionRef }, { "Award/history reference", evidence.awardRef or evidence.historyRef },
      }) do
        Dibs.AceGUI.AddLabel(requestDetailShell, technicalSection, field[1] .. ": " .. tostring(field[2] or "Unavailable"), true)
      end
    end
    local actionSection = Dibs.Midnight and Dibs.Midnight.CreatePanel and Dibs.Midnight.CreatePanel(requestDetailShell, requestDetailRoot, "Officer actions") or requestDetailRoot
    local actions = Dibs.AceGUI.AddInlineGroup(requestDetailShell, actionSection)
    local terminal = request.status == "Resolved" or request.status == "Rejected" or request.status == "Closed" or request.status == "Archived"
    if sharedWritable and (request.status == "Open" or request.status == "Pending") then
      Dibs.AceGUI.AddButton(requestDetailShell, actions, (Dibs.L or {}).REQUEST_START_REVIEW or "Start review", function() openRequestActionDialog(request, "under_review", (Dibs.L or {}).REQUEST_START_REVIEW or "Start review") end, 150)
    end
    if sharedWritable and not terminal then
      Dibs.AceGUI.AddButton(requestDetailShell, actions, (Dibs.L or {}).REQUEST_ASK_INFORMATION or "Ask for information", function() openRequestActionDialog(request, "ask_information", (Dibs.L or {}).REQUEST_ASK_INFORMATION or "Ask for information") end, 210)
      Dibs.AceGUI.AddButton(requestDetailShell, actions, (Dibs.L or {}).REQUEST_RESOLVE_NO_CORRECTION or "Close without correction", function() openRequestActionDialog(request, "no_correction", (Dibs.L or {}).REQUEST_RESOLVE_NO_CORRECTION or "Close without correction") end, 210)
      Dibs.AceGUI.AddButton(requestDetailShell, actions, (Dibs.L or {}).REQUEST_REJECT_ACTION or "Reject", function() openRequestActionDialog(request, "reject", (Dibs.L or {}).REQUEST_REJECT_ACTION or "Reject") end, 100)
    elseif sharedWritable then
      if not request.correctionTransactionId then
        Dibs.AceGUI.AddButton(requestDetailShell, actions, (Dibs.L or {}).REQUEST_REOPEN_ACTION or "Reopen", function() openRequestActionDialog(request, "reopen", (Dibs.L or {}).REQUEST_REOPEN_ACTION or "Reopen") end, 100)
      end
      if request.status == "Resolved" or request.status == "Rejected" then
        Dibs.AceGUI.AddButton(requestDetailShell, actions, strings.REQUEST_CLOSE or "Close request", function()
          openRequestActionDialog(request, "close", strings.REQUEST_CLOSE or "Close request")
        end, 140)
      elseif request.status == "Closed" then
        Dibs.AceGUI.AddButton(requestDetailShell, actions, strings.REQUEST_ARCHIVE or "Archive request", function()
          openRequestActionDialog(request, "archive", strings.REQUEST_ARCHIVE or "Archive request")
        end, 140)
      end
    end
    if sharedWritable and not terminal then
      local followup = Dibs.AceGUI.AddSection(requestDetailShell, requestDetailRoot, strings.REQUEST_FOLLOWUP or "Next follow-up",
        strings.REQUEST_FOLLOWUP_HELP or "Public replies reach the owner. Assignment and internal audit remain officer-only.")
      local publicReply = ""
      Dibs.AceGUI.AddEditBox(requestDetailShell, followup, strings.REQUEST_PUBLIC_REPLY or "Public reply", function(value) publicReply = value or "" end, 380)
      local feedback = Dibs.AceGUI.AddLabel(requestDetailShell, followup, "", true)
      Dibs.AceGUI.AddButton(requestDetailShell, followup, strings.REQUEST_SEND_REPLY or "Send public reply", function()
        local result, reason = Dibs.Disputes.AddOfficerReply(request.requestId, publicReply, nil, request.revision)
        if not result then feedback:SetText(tostring(reason)); return end
        openRequestDetail(Dibs.Disputes.GetRequest(request.requestId, nil))
      end, 170)
      local choices = { [""] = strings.REQUEST_UNASSIGNED or "Unassigned" }
      local officers = Dibs.Permissions and Dibs.Permissions.GetAuthorizedOfficers
        and Dibs.Permissions.GetAuthorizedOfficers() or {}
      for _, officer in ipairs(officers) do
        choices[officer.playerName] = officer.playerName
      end
      local assignee = request.assignedTo or ""
      local assign = Dibs.AceGUI.AddDropdown(requestDetailShell, followup, strings.REQUEST_ASSIGNED or "Responsible officer", choices, function(value) assignee = value or "" end, 240)
      Dibs.AceGUI.SetValue(assign, assignee)
      local offset
      local due = Dibs.AceGUI.AddDropdown(requestDetailShell, followup, strings.REQUEST_RESCHEDULE or "Reschedule",
        { keep = strings.REQUEST_KEEP_DUE or "Keep current follow-up", ["0"] = strings.REQUEST_NO_DUE or "Not scheduled",
          ["3600"] = strings.REQUEST_ONE_HOUR or "In one hour", ["86400"] = strings.REQUEST_ONE_DAY or "In one day",
          ["259200"] = strings.REQUEST_THREE_DAYS or "In three days" }, function(value) offset = tonumber(value) end, 240)
      Dibs.AceGUI.SetValue(due, "keep")
      local function saveFollowUp(target)
        local result, reason = Dibs.Disputes.UpdateFollowUp(request.requestId, { assignedTo = target,
          followUpAt = offset and (offset == 0 and 0 or time() + offset) or nil, expectedRevision = request.revision }, nil)
        if not result then feedback:SetText(tostring(reason)); return end
        openRequestDetail(Dibs.Disputes.GetRequest(request.requestId, nil))
      end
      Dibs.AceGUI.AddButton(requestDetailShell, followup, strings.REQUEST_ASSIGN_ME or "Assign to me", function() saveFollowUp(Dibs.GetPlayerName()) end, 140)
      Dibs.AceGUI.AddButton(requestDetailShell, followup, strings.REQUEST_SAVE_FOLLOWUP or "Save follow-up", function() saveFollowUp(assignee) end, 150)
    end
    if Dibs.RequestDelivery and request.followUpAt then
      Dibs.AceGUI.AddButton(requestDetailShell, requestDetailRoot, strings.REQUEST_SNOOZE or "Snooze reminder for one hour", function()
        local ok, reason = Dibs.RequestDelivery.Snooze(request.requestId, time() + 3600)
        frame.disputeStatusMessage = ok and (strings.REQUEST_SNOOZED or "Reminder snoozed on this character.") or tostring(reason)
        openRequestDetail(request)
      end, 240)
    end
    local unavailable = request.unavailable == true or request.status == "Unavailable"
    if unavailable then frame.disputeAdvancedExpanded = false end
    if not unavailable and sharedWritable and not terminal then
      Dibs.AceGUI.AddButton(requestDetailShell, requestDetailRoot, frame.disputeAdvancedExpanded and "Hide advanced officer tools" or "Advanced Officer Tools", function()
        frame.disputeAdvancedExpanded = not frame.disputeAdvancedExpanded
        openRequestDetail(request)
      end, 190)
    end
    if not unavailable and sharedWritable and not terminal and frame.disputeAdvancedExpanded then
      local advancedSection = Dibs.AceGUI.AddSection(requestDetailShell, requestDetailRoot, "Advanced Officer Tools", "Secondary accounting and correction workflows.")
      local advancedPermissions = {
        correct_target = "ledger.adjust",
        correct_balance = "ledger.adjust",
        refund = "ledger.refund",
        revoke = "ledger.adjust",
        historical_import = "history.confirm",
      }
      local function advancedAllowed(action)
        local permission = advancedPermissions[action]
        if not permission or not Dibs.Permissions or type(Dibs.Permissions.Evaluate) ~= "function" then return false end
        local decision = Dibs.Permissions.Evaluate(permission, nil)
        return decision and decision.allowed == true
      end
      if advancedAllowed("correct_target") then
        Dibs.AceGUI.AddButton(requestDetailShell, advancedSection, "Correct player / item", function() openRequestActionDialog(request, "correct_target", "Correct player / item") end, 180)
      end
      if advancedAllowed("correct_balance") then
        Dibs.AceGUI.AddButton(requestDetailShell, advancedSection, "Correct balance", function() openRequestActionDialog(request, "correct_balance", "Correct balance") end, 150)
        Dibs.AceGUI.AddButton(requestDetailShell, advancedSection, "Adjust Dibs", function() openDibsAccountingWorkflow(request) end, 150)
      end
      if advancedAllowed("refund") then
        Dibs.AceGUI.AddButton(requestDetailShell, advancedSection, "Refund Dib", function() openRequestActionDialog(request, "refund", "Refund Dib") end, 130)
      end
      if advancedAllowed("revoke") then
        Dibs.AceGUI.AddButton(requestDetailShell, advancedSection, "Revoke Dib", function() openRequestActionDialog(request, "revoke", "Revoke Dib") end, 130)
      end
      if advancedAllowed("historical_import") then
        Dibs.AceGUI.AddButton(requestDetailShell, advancedSection, "Import historical", function() openRequestActionDialog(request, "historical_import", "Import historical") end, 150)
      end
      local adminDecision = Dibs.Permissions and Dibs.Permissions.Evaluate and Dibs.Permissions.Evaluate("ledger.adjust", nil)
      if adminDecision and adminDecision.allowed == true and adminDecision.role == "gm" then
        Dibs.AceGUI.AddButton(requestDetailShell, advancedSection, "Admin adjustment", function() openRequestActionDialog(request, "adjustment", "Admin adjustment") end, 150)
      end
    end
    Dibs.AceGUI.AddButton(requestDetailShell, requestDetailFooter or requestDetailRoot, "Close", closeRequestDetail, 90)
    requestDetailShell.window:Show()
    if requestDetailShell.window.DoLayout then requestDetailShell.window:DoLayout() end
    return true
  end

  frame.CloseRequestDetail = closeRequestDetail
  frame.OpenRequestDetail = openRequestDetail

  local function selectSeason(offset)
    local seasons = getSeasonList()
    if #seasons == 0 then return end
    local index = 1
    for i, season in ipairs(seasons) do
      if season.id == frame.selectedSeasonId then index = i break end
    end
    index = ((index - 1 + offset) % #seasons) + 1
    frame.selectedSeasonId = seasons[index].id
    frame.inputBoundSeasonId = nil
    frame:Refresh()
  end

  local function renderSeasonsPage(shell, parent)
    local allSeasons = Dibs.Seasons and Dibs.Seasons.List and Dibs.Seasons.List(true) or {}
    local activeSeasonId = Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId() or nil
    local selected = frame.selectedSeasonId and findSeasonById(frame.selectedSeasonId) or nil
    if not selected then
      selected = getSelectedSeason(frame) or allSeasons[#allSeasons]
      frame.selectedSeasonId = selected and selected.id or nil
    end

    Dibs.AceGUI.AddHeading(shell, parent, "Seasons", "Select a season to view details. Secondary actions are available from the row context menu.")
    local rows = {}
    for _, season in ipairs(allSeasons) do
      rows[#rows + 1] = {
        tostring(season.name or season.id),
        season.id == activeSeasonId and "ACTIVE" or (season.isArchived and "Archived" or "Available"),
        season.createdAt and date("%b %Y", season.createdAt) or "Unknown",
        season = season,
      }
    end
    if #rows == 0 then rows[1] = { "No seasons", "", "" } end

    local function selectRow(row)
      if row and row.season then
        frame.selectedSeasonId = row.season.id
        frame.seasonEditId = nil
        frame.seasonArchivePendingId = nil
        frame:Refresh()
      end
    end
    local function executeSeason(action, seasonId, payload)
      local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
        and Dibs.ProtectedActions.Execute(action, nil, payload or { seasonId = seasonId })
        or { ok = false, diagnostic = "Protected actions unavailable." }
      frame:SetStatus(result.ok and (action == "season.set" and "Active season updated." or "Season updated.")
        or (result.diagnostic or "Season action failed."))
      frame:Refresh()
    end
    local tableOptions = {
      onRowClick = function(row) selectRow(row) end,
      contextMenu = function(row)
        local season = row and row.season
        if not season then return {} end
        frame.selectedSeasonId = season.id
        local menu = {
          { text = "View details", callback = function() frame.seasonEditId = nil; frame:Refresh() end },
        }
        if not season.isArchived and season.id ~= activeSeasonId then
          menu[#menu + 1] = { text = "Set active", callback = function() executeSeason("season.set", season.id) end }
        end
        if not season.isArchived then
          menu[#menu + 1] = { text = "Rename", callback = function() frame.seasonEditId = season.id; frame:Refresh() end }
          if #allSeasons > 1 then
            menu[#menu + 1] = { text = "Archive", callback = function() frame.seasonArchivePendingId = season.id; frame:Refresh() end }
          end
        end
        return menu
      end,
    }
    Dibs.AceGUI.AddTable(shell, parent, {
      { title = "Season", width = 250, tooltip = "Season name." },
      { title = "State", width = 110, tooltip = "Active, available or archived." },
      { title = "Created", width = 120, tooltip = "Season creation month." },
    }, rows, 190, nil, tableOptions)

    if selected then
      Dibs.AceGUI.AddHeader(shell, parent, "Selected season", "Details and primary actions for the selected season.")
      Dibs.AceGUI.AddLabel(shell, parent, tostring(selected.name or selected.id) .. "  |  "
        .. (selected.id == activeSeasonId and "ACTIVE" or (selected.isArchived and "Archived" or "Available")), true)
      Dibs.AceGUI.AddLabel(shell, parent, (selected.createdAt and date("%b %Y", selected.createdAt) or "Unknown")
        .. " - " .. (selected.isArchived and "Archived" or "Current"), true)
      local actions = Dibs.AceGUI.AddInlineGroup(shell, parent)
      if not selected.isArchived and selected.id ~= activeSeasonId then
        Dibs.AceGUI.AddButton(shell, actions, "Set active", function() executeSeason("season.set", selected.id) end, 120)
      end
      if frame.seasonArchivePendingId == selected.id then
        Dibs.AceGUI.AddLabel(shell, actions, "Archive this season?", false)
        Dibs.AceGUI.AddButton(shell, actions, "Confirm archive", function()
          executeSeason("season.archive", selected.id)
          frame.seasonArchivePendingId = nil
        end, 130)
        Dibs.AceGUI.AddButton(shell, actions, "Cancel", function()
          frame.seasonArchivePendingId = nil
          frame:Refresh()
        end, 80)
      end
      if frame.seasonEditId == selected.id then
        local rename = Dibs.AceGUI.AddEditBox(shell, parent, "Rename season", function(value)
          frame.seasonRenameName = value or ""
        end, 300)
        setControlText(rename, frame.seasonRenameName or selected.name or "")
        Dibs.AceGUI.AddButton(shell, parent, "Save name", function()
          local name = trimText(frame.seasonRenameName or "")
          if name == "" then return end
          executeSeason("season.rename", selected.id, { seasonId = selected.id, name = name })
          frame.seasonEditId = nil
        end, 120)
      end
    end

    local createActions = Dibs.AceGUI.AddInlineGroup(shell, parent)
    local createInput = Dibs.AceGUI.AddEditBox(shell, createActions, "New season", function(value)
      frame.newSeasonName = value or ""
    end, 260)
    setControlText(createInput, frame.newSeasonName or "")
    Dibs.AceGUI.AddButton(shell, createActions, "Create", function()
      local name = trimText(frame.newSeasonName or "")
      local result = Dibs.ProtectedActions and Dibs.ProtectedActions.Execute
        and Dibs.ProtectedActions.Execute("season.create", nil, { name = name ~= "" and name or nil })
        or { ok = false, diagnostic = "Protected actions unavailable." }
      if result.ok and result.value then
        frame.selectedSeasonId = result.value.id
        frame.newSeasonName = ""
      end
      frame:SetStatus(result.ok and "Season created." or (result.diagnostic or "Unable to create season."))
      frame:Refresh()
    end, 90)
  end

  local activateRoute
  local navigation = Dibs.AceGUI.AddTree(shell, buildOfficerTree(getOfficerNavigationTree()), function(value)
    if frame._dibsRouteSyncing then return end
    if activateRoute then activateRoute(value, false) end
  end, OFFICER_TREE_WIDTH)
  local contentHost = Dibs.AceGUI.Create(shell, "SimpleGroup", navigation)
  if contentHost then
    if contentHost.SetFullWidth then contentHost:SetFullWidth(true) end
    if contentHost.SetFullHeight then contentHost:SetFullHeight(true) end
    if contentHost.SetLayout then contentHost:SetLayout("List") end
  end
  frame.aceTabs = navigation
  frame.contentHost = contentHost
  frame.SelectTab = function(tab)
    if activateRoute then activateRoute(tab, true) end
  end

  local function renderStatisticsPage(pageFrame, currentSeasonId, pageTabs, routeDatabase)
    local strings = Dibs.L or {}
    pageFrame.statisticsFromDate = pageFrame.statisticsFromDate or ""
    pageFrame.statisticsToDate = pageFrame.statisticsToDate or ""
    pageFrame.statisticsPage = pageFrame.statisticsPage or 1
    local playerStatistics = Dibs.OfficerUI.BuildPlayerPeriodStatistics(currentSeasonId, {
      fromDate = pageFrame.statisticsFromDate,
      toDate = pageFrame.statisticsToDate,
    }, routeDatabase)
    local summaryStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local hasPlayerStatistics = playerStatistics.status == "READY"
    local statistics = Dibs.OfficerUI.BuildSeasonStatistics(currentSeasonId,
      hasPlayerStatistics and playerStatistics.ledgerId or nil, false,
      hasPlayerStatistics and playerStatistics.ledgerId or nil, nil,
      hasPlayerStatistics and playerStatistics.database or nil,
      hasPlayerStatistics and playerStatistics.rosterAvailable and playerStatistics.seasonSummary or nil)
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "statistics-summary", summaryStartedAt)
    end
    local controlsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    Dibs.AceGUI.AddHeader(shell, pageTabs,
      strings.OFFICER_STATISTICS_TITLE or "Season statistics",
      strings.OFFICER_STATISTICS_INTRO or "Descriptive activity counts; not a score or award ranking.")
    Dibs.AceGUI.AddLabel(shell, pageTabs,
      "Active players: " .. tostring(statistics.players)
        .. " | Transactions: " .. tostring(statistics.transactions)
        .. " | Dibs used: " .. tostring(statistics.used)
        .. " | Active Pre-Dibs: " .. tostring(statistics.activePreDibs), true)

    local periodControls = Dibs.AceGUI.AddInlineGroup(shell, pageTabs)
    local fromControl = Dibs.AceGUI.AddEditBox(shell, periodControls,
      strings.OFFICER_STATISTICS_FROM_DATE or "From date (YYYY-MM-DD)", function(value)
        pageFrame.statisticsFromDate = value or ""
        pageFrame.statisticsPage = 1
      end, 165)
    setControlText(fromControl, pageFrame.statisticsFromDate)
    local toControl = Dibs.AceGUI.AddEditBox(shell, periodControls,
      strings.OFFICER_STATISTICS_TO_DATE or "To date (YYYY-MM-DD)", function(value)
        pageFrame.statisticsToDate = value or ""
        pageFrame.statisticsPage = 1
      end, 165)
    setControlText(toControl, pageFrame.statisticsToDate)
    Dibs.AceGUI.AddLabel(shell, periodControls,
      strings.OFFICER_STATISTICS_PERIOD_HELP or "Date bounds are inclusive; leave both blank for the full season.", true)
    Dibs.AceGUI.AddButton(shell, periodControls, strings.OFFICER_STATISTICS_APPLY or "Apply period", function()
      pageFrame.statisticsPage = 1
      pageFrame:Refresh()
    end, 130)
    if pageFrame.statisticsFromDate ~= "" or pageFrame.statisticsToDate ~= "" then
      Dibs.AceGUI.AddButton(shell, periodControls, strings.OFFICER_STATISTICS_CLEAR or "Clear dates", function()
        pageFrame.statisticsFromDate, pageFrame.statisticsToDate, pageFrame.statisticsPage = "", "", 1
        pageFrame:Refresh()
      end, 110)
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "statistics-static-controls", controlsStartedAt)
    end

    if playerStatistics.status == "INVALID_RANGE" then
      Dibs.AceGUI.AddLabel(shell, pageTabs,
        strings.OFFICER_STATISTICS_INVALID_RANGE or "Enter a valid inclusive date range.", true)
      return
    elseif playerStatistics.status ~= "READY" then
      local stateText = playerStatistics.status == "DENIED"
        and (strings.OFFICER_STATISTICS_DENIED or "Officer access is required.")
        or (strings.OFFICER_STATISTICS_UNAVAILABLE or "Player activity statistics are unavailable.")
      Dibs.AceGUI.AddLabel(shell, pageTabs, stateText, true)
      return
    end
    if playerStatistics.undatedExcluded > 0 then
      Dibs.AceGUI.AddLabel(shell, pageTabs, string.format(
        strings.OFFICER_STATISTICS_UNDATED or "%d undated transactions were excluded from this period.",
        playerStatistics.undatedExcluded), true)
    end
    if playerStatistics.unmatchedPlayers > 0 then
      Dibs.AceGUI.AddLabel(shell, pageTabs, strings.OFFICER_STATISTICS_UNMATCHED
        or "Some transactions could not be matched to the current guild roster.", true)
    end
    if not playerStatistics.rosterAvailable then
      Dibs.AceGUI.AddLabel(shell, pageTabs, strings.OFFICER_STATISTICS_ROSTER_UNAVAILABLE
        or "Guild roster unavailable; only players present in the ledger are shown.", true)
    end

    local pageSize = 25
    local totalPages = math.max(1, math.ceil(#playerStatistics.rows / pageSize))
    local page = math.max(1, math.min(tonumber(pageFrame.statisticsPage) or 1, totalPages))
    pageFrame.statisticsPage = page
    local projectionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local visibleRows = {}
    for index = ((page - 1) * pageSize) + 1, math.min(page * pageSize, #playerStatistics.rows) do
      local row = playerStatistics.rows[index]
      visibleRows[#visibleRows + 1] = {
        row.playerName,
        tostring(row.transactions),
        tostring(row.awards),
        tostring(row.grantedDibs),
        tostring(row.usedDibs),
        tostring(row.corrections),
        row.partial and (strings.OFFICER_STATISTICS_PARTIAL or "Partial")
          or (strings.OFFICER_STATISTICS_COMPLETE or "Complete"),
      }
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "statistics-visible-row-projection", projectionStartedAt)
    end
    local tableStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    if #visibleRows == 0 then
      Dibs.AceGUI.AddLabel(shell, pageTabs,
        strings.OFFICER_STATISTICS_EMPTY or "No players or transactions are available for this season and period.", true)
    else
      local metrics = Dibs.AceGUI.GetLayoutMetrics()
      Dibs.AceGUI.AddTable(shell, pageTabs, {
        { title = strings.OFFICER_STATISTICS_PLAYER or "Player", width = 170, minWidth = 130, weight = 2 },
        { title = strings.OFFICER_STATISTICS_TRANSACTIONS or "Transactions", width = 90, minWidth = 74, fixed = true, align = "RIGHT" },
        { title = strings.OFFICER_STATISTICS_AWARDS or "Awards", width = 75, minWidth = 60, fixed = true, align = "RIGHT" },
        { title = strings.OFFICER_STATISTICS_GRANTED or "Granted", width = 85, minWidth = 68, fixed = true, align = "RIGHT" },
        { title = strings.OFFICER_STATISTICS_USED or "Used", width = 75, minWidth = 60, fixed = true, align = "RIGHT" },
        { title = strings.OFFICER_STATISTICS_CORRECTIONS or "Corrections", width = 95, minWidth = 75, fixed = true, align = "RIGHT" },
        { title = strings.OFFICER_STATISTICS_COVERAGE or "Coverage", width = 100, minWidth = 82, fixed = true, align = "CENTER" },
      }, visibleRows, 360, nil, {
        fluidColumns = true, disableContextMenu = true,
        widthHint = getOfficerContentWidth(frame, shell),
        horizontalPadding = metrics.tableHorizontalPadding,
        columnGap = metrics.tableColumnGap, rowHeight = metrics.rowHeight,
        emptyText = strings.OFFICER_STATISTICS_EMPTY or "No players or transactions are available for this season and period.",
      })
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "statistics-table-render", tableStartedAt)
    end
    local footerStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local pageControls = Dibs.AceGUI.AddInlineGroup(shell, pageTabs)
    Dibs.AceGUI.AddButton(shell, pageControls, strings.OFFICER_STATISTICS_PREVIOUS or "Previous", function()
      pageFrame.statisticsPage = math.max(1, page - 1)
      pageFrame:Refresh()
    end, 100)
    Dibs.AceGUI.AddLabel(shell, pageControls,
      string.format(strings.OFFICER_STATISTICS_PAGE or "Page %d of %d", page, totalPages), true)
    Dibs.AceGUI.AddButton(shell, pageControls, strings.OFFICER_STATISTICS_NEXT or "Next", function()
      pageFrame.statisticsPage = math.min(totalPages, page + 1)
      pageFrame:Refresh()
    end, 100)
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "statistics-footer-controls", footerStartedAt)
    end
  end

  -- Common page setup boilerplate extracted from renderRoute to reduce upvalues
  local function setupRoutePage(self, shell, frame, contentHost, routeDB)
    local profileEligibility = self.activeTab == "eligibility" and Dibs.UIRenderStats
      and Dibs.UIRenderStats.IsEnabled and Dibs.UIRenderStats.IsEnabled()
    local previousStateStartedAt = profileEligibility and Dibs.UIRenderStats.Begin(false)
    local previousLootRulesScroll = frame.lootRulesScroll
    local previousOfficerRouteScroll = frame._officerRouteScroll
    if previousLootRulesScroll and shell._dibsResponsiveScrolls then
      for index = #shell._dibsResponsiveScrolls, 1, -1 do
        if shell._dibsResponsiveScrolls[index] == previousLootRulesScroll then
          table.remove(shell._dibsResponsiveScrolls, index)
        end
      end
    end
    if previousOfficerRouteScroll and previousOfficerRouteScroll ~= previousLootRulesScroll
      and shell._dibsResponsiveScrolls then
      for index = #shell._dibsResponsiveScrolls, 1, -1 do
        if shell._dibsResponsiveScrolls[index] == previousOfficerRouteScroll then
          table.remove(shell._dibsResponsiveScrolls, index)
        end
      end
    end
    frame.lootRulesScroll = nil
    frame.lootRulesResize = nil
    frame._officerRouteScroll = nil
    if self._dibsScrollMemoryRoute ~= self.activeTab then
      self._dibsScrollMemory, self._dibsScrollMemoryRoute = nil, self.activeTab
    end
    if self.activeTab ~= "history" and self.activeTab ~= "reconciliation" and closeHistoryTransfer then
      closeHistoryTransfer()
    end
    if profileEligibility then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-previous-state-cleanup", previousStateStartedAt)
    end
    if not contentHost then return end
    local contentClearStartedAt = profileEligibility and Dibs.UIRenderStats.Begin(false)
    local automaticDibsClearStartedAt = self.activeTab == "automaticDibs" and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    Dibs.AceGUI.Clear(contentHost)
    if profileEligibility then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-content-clear", contentClearStartedAt)
    end
    if self.activeTab == "automaticDibs" and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-content-clear", automaticDibsClearStartedAt)
    end
    local scaffoldStartedAt = profileEligibility and Dibs.UIRenderStats.Begin(false)
    local pageRoot = Dibs.AceGUI.Create(shell, "SimpleGroup", contentHost) or contentHost
    if pageRoot ~= contentHost then
      if pageRoot.SetFullWidth then pageRoot:SetFullWidth(true) end
      if pageRoot.SetFullHeight then pageRoot:SetFullHeight(true) end
      if pageRoot.SetLayout then pageRoot:SetLayout("List") end
    end
    self.mountedPage = self.activeTab
    self.setupGuidanceIssues = nil
    self.mountedPageHost = pageRoot
    self.primaryPageCount = 1
    pageRoot._dibsRoute = self.activeTab
    pageRoot._dibsOwner = self
    contentHost._dibsCurrentPageRoot = pageRoot
    local tabs = pageRoot
    if profileEligibility then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-scaffold", scaffoldStartedAt)
    end
    local seasonContextStartedAt = profileEligibility and Dibs.UIRenderStats.Begin(false)
    local seasonListStartedAt = profileEligibility and Dibs.UIRenderStats.Begin(false)
    local seasons = getSeasonList(routeDB)
    if profileEligibility then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-season-list", seasonListStartedAt)
    end
    local selectedSeasonStartedAt = profileEligibility and Dibs.UIRenderStats.Begin(false)
    local current = getSelectedSeason(self, routeDB)
    if profileEligibility then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-selected-season", selectedSeasonStartedAt)
    end
    if not current and #seasons > 0 then
      current = seasons[#seasons]
      self.selectedSeasonId = current.id
    end
    local currentId = current and current.id or nil
    if profileEligibility then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-season-context", seasonContextStartedAt)
    end
    return tabs, seasons, current, currentId
  end

  -- Simple delegate route handlers
  local simpleRouteHandlers = {
    overview = function(tabs, shell, self, routeContext)
      renderDashboard(shell, tabs, self, type(routeContext) == "table" and routeContext.db or nil)
    end,
    independentRaid = function(tabs, shell, self) renderIndependentRaidPage(shell, tabs, self) end,
    wizard = function(tabs, shell, self, routeContext)
      renderWizardPage(shell, tabs, self, type(routeContext) == "table" and routeContext.db or nil)
    end,
    seasons = function(tabs, shell, self) renderSeasonsPage(shell, tabs) end,
  }

  local function renderRoute(self, routeContext)
    local moduleEnabled, renderSetupPageHelp, seasonRegistrationSelection, hasSeasonWorkspace =
      officerRouteDeps.moduleEnabled, officerRouteDeps.renderSetupPageHelp, officerRouteDeps.seasonRegistrationSelection, officerRouteDeps.hasSeasonWorkspace
    local officerRouteVisible, getOfficerContentWidth, renderInstallationPage, trimText =
      officerRouteDeps.officerRouteVisible, officerRouteDeps.getOfficerContentWidth, officerRouteDeps.renderInstallationPage, officerRouteDeps.trimText
    local focusControlAtEnd, formatSyncReasonCodes, setupIssueHelp, moduleUiDebug =
      officerRouteDeps.focusControlAtEnd, officerRouteDeps.formatSyncReasonCodes, officerRouteDeps.setupIssueHelp, officerRouteDeps.moduleUiDebug
    local getControlText, uiDebug, widgetIdentity, buildOfficerRequestRow =
      officerRouteDeps.getControlText, officerRouteDeps.uiDebug, officerRouteDeps.widgetIdentity, officerRouteDeps.buildOfficerRequestRow
    local requestPlayerPresentation, requestEvidencePresentation, buildGuildMemberChoices, itemCandidateContext =
      officerRouteDeps.requestPlayerPresentation, officerRouteDeps.requestEvidencePresentation, officerRouteDeps.buildGuildMemberChoices, officerRouteDeps.itemCandidateContext
    local filterValue, getCurrentExpansionID, buildAdventureGuideFilterChoices, buildAdventureGuideItemChoices =
      officerRouteDeps.filterValue, officerRouteDeps.getCurrentExpansionID, officerRouteDeps.buildAdventureGuideFilterChoices, officerRouteDeps.buildAdventureGuideItemChoices
    local getSeasonList, parseHistoryDate, historyCalendarWeekday, historyCalendarDate =
      officerRouteDeps.getSeasonList, officerRouteDeps.parseHistoryDate, officerRouteDeps.historyCalendarWeekday, officerRouteDeps.historyCalendarDate
    local historyDateTimestamp, historyReviewLabel, DEFAULT_PREDIB_TEMPLATE, DEFAULT_REMINDER_TEMPLATE =
      officerRouteDeps.historyDateTimestamp, officerRouteDeps.historyReviewLabel, officerRouteDeps.DEFAULT_PREDIB_TEMPLATE, officerRouteDeps.DEFAULT_REMINDER_TEMPLATE
    local ANNOUNCEMENT_CHANNEL_VALUES, lootRulesLayoutMode, getSelectedSeason, getDefaultSeasonName =
      officerRouteDeps.ANNOUNCEMENT_CHANNEL_VALUES, officerRouteDeps.lootRulesLayoutMode, officerRouteDeps.getSelectedSeason, officerRouteDeps.getDefaultSeasonName
    local makeUniqueSeasonName, findSeasonByName, renderRankAllocationRows =
      officerRouteDeps.makeUniqueSeasonName, officerRouteDeps.findSeasonByName, officerRouteDeps.renderRankAllocationRows
    local routeFns = self._renderRouteFns
    self.activeTab = routeFns.normalizeOfficerTab(self.activeTab or "overview")
    self.selectedRoute = self.activeTab
    local routeDB = type(routeContext) == "table" and routeContext.db or nil
    local pageSetupStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local tabs, seasons, current, currentId = setupRoutePage(self, shell, frame, contentHost, routeDB)
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", self.activeTab .. "-route-page-setup", pageSetupStartedAt)
    end
    if not tabs then return end
    if self.activeTab ~= "wizard" then
      local progress = Dibs.Wizard.GetSetupProgress()
      if progress.correctionRoute == self.activeTab then
        local resume = Dibs.AceGUI.AddInlineGroup(shell, tabs)
        Dibs.AceGUI.AddLabel(shell, resume, (Dibs.L or {}).WIZARD_CORRECTION_HELP, true)
        Dibs.AceGUI.AddButton(shell, resume, (Dibs.L or {}).WIZARD_RETURN_SETUP, function()
          Dibs.Wizard.SaveSetupProgress({ correctionRoute = false, issueId = false })
          Dibs.Wizard.SetCurrentStage("verify")
          frame:ActivateRoute("wizard")
        end, 240)
        if self.setupFeedback then
          Dibs.Midnight.AddStatusBadge(shell, resume, self.setupFeedback.tone, self.setupFeedback.text)
        end
      end
    end
    local routeModules = {
      disputes = "requests", preDibs = "preDibs", preDibRequests = "preDibs", announcements = "announcements",
      integration = "rclootcouncil", eligibility = "lootEligibility", seasonalRoster = "seasonalRoster", seasonCalendar = "seasonalRoster",
    }
    local disabledModule = routeModules[self.activeTab]
    if disabledModule and not moduleEnabled(disabledModule, routeDB) then
      if disabledModule == "seasonalRoster" and self.activeTab == "seasonalRoster" then
        Dibs.OfficerUI.RenderPreservedSeasonHistory(shell, tabs, self)
        return
      end
      local status = Dibs.OperationalPolicy.GetModuleStatus(disabledModule)
      Dibs.AceGUI.AddHeader(shell, tabs, status.label or disabledModule, "Feature unavailable")
      Dibs.AceGUI.AddLabel(shell, tabs, (status.label or disabledModule) .. " is disabled by the Guild Master.", true)
      return
    end
    -- Keep long configuration pages inside the Officer content viewport.
    -- Table pages (such as Synchronization) manage their own bounded viewport.
    local routeNeedsScroll = self.activeTab == "ranks" or self.activeTab == "lootTypes"
      or self.activeTab == "preDibs" or self.activeTab == "settings"
      or self.activeTab == "modules" or self.activeTab == "diagnostics"
      or self.activeTab == "seasonCalendar"
    if routeNeedsScroll then
      local routeScroll = Dibs.AceGUI.AddScrollableList(shell, tabs, 680)
      if routeScroll then
        tabs = routeScroll
        self._officerRouteScroll = routeScroll
        if self.activeTab == "seasonCalendar" then
          Dibs.AceGUI.KeepScrollPosition(routeScroll, self, "seasonCalendar")
        end
      end
    end
    if self.activeTab ~= "wizard" and self.activeTab ~= "sync" and self.activeTab ~= "automaticDibs"
      and self.activeTab ~= "lootTypes" and self.activeTab ~= "integration"
      and self.activeTab ~= "eligibility" and self.activeTab ~= "announcements" then
      renderSetupPageHelp(shell, tabs, self, routeDB)
    end
    local routeTitles = {
      disputes = "Requests", preDibs = "Pre-Dibs Settings", preDibRequests = "Pre-Dib Requests", pendingAwards = "Pending Awards", history = "History", reconciliation = "History", seasons = "Seasons",
      ranks = "Rank Rules", lootTypes = "Loot Rules", announcements = "Announcements",
      seasonalRoster = (Dibs.L and Dibs.L.OFFICER_NAV_SEASONAL_ROSTER_LABEL) or "Seasonal Roster",
      integration = "RCLootCouncil", independentRaid = "Independent Raid", settings = "Settings", diagnostics = "Diagnostics", vault = "Vault Review",
      eligibility = "Loot Eligibility", modules = "Modules", developer = "Developer", debug = "Debug",
    }
    routeTitles.setup = (Dibs.L and Dibs.L.DOC_SETUP_ASSISTANT_LABEL) or "Raid Readiness"
    if self.activeTab == "statistics" then
      renderStatisticsPage(self, currentId, tabs, routeDB)
      return
    end
    if self.activeTab == "seasonCalendar" then
      Dibs.PlayerUI.RenderSeasonCalendar(shell, tabs, self, true)
      return
    end
    if self.activeTab == "seasonalRoster" then
      local labels = Dibs.L or {}
      self.seasonalRosterTabs, self.seasonalRosterCorrectButton = nil, nil
      self.seasonalRosterStateButton, self.seasonalRosterCompleteButton = nil, nil
      local access = Dibs.Permissions and Dibs.Permissions.Evaluate("season.draft.edit")
      if not access or not access.allowed then
        Dibs.AceGUI.AddLabel(shell, tabs, Dibs.OfficerUI.SeasonalText("GUILD_ADMIN_REQUIRED"), true)
        return
      end
      Dibs.AceGUI.AddHeader(shell, tabs, labels.SEASONAL_ROSTER_TITLE or "Seasonal Raid Roster",
        labels.SEASONAL_ROSTER_OFFICER_HELP or "Configure registration and review the season roster.")
      local seasons, seasonReason = Dibs.SeasonalRoster and Dibs.SeasonalRoster.ListSeasons
        and Dibs.SeasonalRoster.ListSeasons()
      if not seasons then
        Dibs.AceGUI.AddLabel(shell, tabs, labels.SEASONAL_ROSTER_UNAVAILABLE or
          ("Seasonal roster unavailable: " .. tostring(seasonReason)), true)
        return
      end
      local values, selected = {}, nil
      for _, season in ipairs(seasons) do
        local lifecycle = season.lifecycle or { registrationStatus = season.registrationState,
          seasonStatus = "ACTIVE" }
        values[season.seasonId] = string.format("%s — %s / %s (%d)", season.name,
          Dibs.OfficerUI.SeasonalText(lifecycle.registrationStatus), Dibs.OfficerUI.SeasonalText(lifecycle.seasonStatus), season.enrollmentCount or 0)
        if not selected then selected = season end
        if season.seasonId == self.seasonalRosterSeasonId then selected = season end
      end
      if #seasons == 0 then selected = nil end
      self.seasonalRosterSeasonId = selected and selected.seasonId or nil
      self.seasonalRosterNewSeasonButton = Dibs.AceGUI.AddButton(shell, tabs,
        self.seasonalRosterShowNewSeason and labels.SEASONAL_ROSTER_BACK_SELECTED or labels.SEASONAL_ROSTER_NEW_SEASON,
        function() self.seasonalRosterShowNewSeason = not self.seasonalRosterShowNewSeason; self:Refresh() end, 260)
      self.seasonalRosterCreateButton = nil
      if self.seasonalRosterShowNewSeason then
        local form = Dibs.AceGUI.AddScrollableList(shell, tabs, 680, 150) or tabs
        Dibs.AceGUI.KeepScrollPosition(form, self, "seasonalRoster|new")
        Dibs.OfficerUI.RenderNewSeasonForm(shell, form, self)
        if self.seasonalRosterMessage then Dibs.AceGUI.AddLabel(shell, form, self.seasonalRosterMessage, true) end
        return
      end
      if selected then
        local lifecycle = selected.lifecycle or { registrationStatus = selected.registrationState,
          seasonStatus = "ACTIVE", readOnly = false }
        local latestHistory = Dibs.SeasonalRoster.GetSeasonRevisionHistory(selected.seasonId, 1)
        local persistedLifecycle = selected.persistedLifecycleState
          or (latestHistory and latestHistory[1] and latestHistory[1].lifecycleState) or lifecycle.seasonStatus
        local select = Dibs.AceGUI.AddDropdown(shell, tabs, labels.SEASONAL_ROSTER_SEASON or "Season", values,
          function(value)
            self.seasonalRosterSeasonId = value
            self.seasonalRosterDraftLoadedSeasonId = nil
            self.seasonalRosterActivationPreview, self.seasonalRosterReconciliationPreview = nil, nil
            self.seasonActivateConfirmed, self.seasonReconcileConfirmed = false, false
            self.seasonalRosterCompleteConfirm = nil
            self.seasonalRosterArchiveConfirm = nil
            self:Refresh()
          end, 320)
        Dibs.AceGUI.SetValue(select, selected.seasonId)
        local reason = Dibs.AceGUI.AddEditBox(shell, tabs,
          labels.SEASONAL_ROSTER_CHANGE_REASON or "Reason for registration state change", function(value)
            self.seasonalRosterChangeReason = value or ""
          end, 360)
        routeFns.setControlText(reason, self.seasonalRosterChangeReason or "")
        local nextState = selected.registrationState == "OPEN" and "CLOSED" or "OPEN"
        Dibs.AceGUI.AddLabel(shell, tabs, string.format("%s — %s%s", Dibs.OfficerUI.SeasonalText(lifecycle.seasonStatus),
          Dibs.OfficerUI.SeasonalText(lifecycle.registrationStatus), lifecycle.archiveAt and (" — "
            .. routeFns.formatHistoryDate(lifecycle.archiveAt)) or ""), true)
        if self.seasonalRosterMessage then Dibs.AceGUI.AddLabel(shell, tabs, self.seasonalRosterMessage, true) end
        local category = self.seasonalRosterPage
        if category ~= "operations" and category ~= "configuration" and category ~= "roster"
          and category ~= "identity" and category ~= "history" then category = "operations" end
        self.seasonalRosterPage = category
        local categoryTabs = Dibs.AceGUI.AddTabs(shell, {
          { text = labels.UI_TAB_SEASON_OPERATIONS or "Season Operations", value = "operations",
            description = labels.UI_TAB_SEASON_OPERATIONS_HELP or "Review season operations." },
          { text = labels.UI_TAB_CONFIGURATION or "Configuration", value = "configuration",
            description = labels.UI_TAB_CONFIGURATION_HELP or "Review the season configuration." },
          { text = labels.UI_TAB_ROSTER or "Roster", value = "roster",
            description = labels.UI_TAB_ROSTER_HELP or "Review the season roster." },
          { text = labels.UI_TAB_IDENTITY_REVIEW or "Identity Review", value = "identity",
            description = labels.UI_TAB_IDENTITY_REVIEW_HELP or "Review character relationships." },
          { text = labels.UI_TAB_REVISION_HISTORY or "Revision History", value = "history",
            description = labels.UI_TAB_REVISION_HISTORY_HELP or "Browse season revisions." },
        }, function(value)
          if value ~= self.seasonalRosterPage then
            self.seasonalRosterPage = value
            self:Refresh()
          end
        end, tabs, category)
        if not categoryTabs then
          Dibs.AceGUI.AddLabel(shell, tabs, labels.SEASONAL_ROSTER_UNAVAILABLE or "Seasonal roster unavailable.", true)
          return
        end
        self.seasonalRosterTabs = categoryTabs
        tabs = Dibs.AceGUI.AddScrollableList(shell, categoryTabs, 680, 220) or categoryTabs
        self._officerRouteScroll = tabs
        Dibs.AceGUI.KeepScrollPosition(tabs, self,
          "seasonalRoster|" .. tostring(selected.seasonId) .. "|" .. category)
        if category == "operations" then
        Dibs.OfficerUI.RenderSeasonOverview(shell, tabs, self, selected)
        if not (selected.raidRules or ""):match("%S") and not lifecycle.readOnly then
          Dibs.AceGUI.AddLabel(shell, tabs, labels.SEASONAL_ROSTER_RULES_MISSING, true)
        end
        if not lifecycle.readOnly and lifecycle.seasonStatus ~= "COMPLETED" then
          self.seasonalRosterStateButton = Dibs.AceGUI.AddButton(shell, tabs, nextState == "OPEN"
            and (labels.SEASONAL_ROSTER_OPEN or "Open registration")
            or (labels.SEASONAL_ROSTER_CLOSE or "Close registration"), function()
          if lifecycle.seasonStatus == "DRAFT" then
            local config = self.seasonConfig and self.seasonConfig.id == selected.seasonId and self.seasonConfig
              or { categories = table.concat(selected.categories or {}, ", "), raidDifficulties = selected.raidDifficulties }
            local choices = seasonRegistrationSelection(config)
            local saved = table.concat(selected.categories or {}, ", ")
            if #choices == 0 or saved ~= table.concat(choices, ", ")
              or saved ~= table.concat(selected.raidDifficulties or {}, ", ") then
              self.seasonalRosterMessage = labels.SEASONAL_ROSTER_SAVE_CATEGORIES_FIRST
              self:Refresh()
              return
            end
          end
          local result = Dibs.SeasonalRoster.SetRegistrationState(selected.seasonId, nextState,
            selected.revision, Dibs.NewId("seasonal-state"), self.seasonalRosterChangeReason or "Officer registration update")
          self.seasonalRosterMessage = result.ok and (labels.SEASONAL_ROSTER_STATE_SAVED or "Registration state updated.")
            or (labels.SEASONAL_ROSTER_SAVE_FAILED or "Change rejected: ") .. Dibs.OfficerUI.SeasonalText(result.code)
          self:Refresh()
          end, 180)
        end
        if persistedLifecycle == "ACTIVE" then
          local completeToken = selected.seasonId .. ":" .. tostring(selected.revision)
          self.seasonalRosterCompleteButton = Dibs.AceGUI.AddButton(shell, tabs,
            self.seasonalRosterCompleteConfirm == completeToken and labels.SEASONAL_ROSTER_COMPLETE_CONFIRMED
              or labels.SEASONAL_ROSTER_COMPLETE or "End season", function()
              if self.seasonalRosterCompleteConfirm ~= completeToken then
                self.seasonalRosterCompleteConfirm = completeToken
                self.seasonalRosterMessage = labels.SEASONAL_ROSTER_CONFIRM_COMPLETE
                self:Refresh()
                return
              end
              self.seasonalRosterCompleteConfirm = nil
              local result = Dibs.SeasonalRoster.CompleteSeason(selected.seasonId, selected.revision,
                Dibs.NewId("seasonal-complete"), self.seasonalRosterChangeReason or "", nil)
              self.seasonalRosterMessage = result.ok and (labels.SEASONAL_ROSTER_COMPLETED or "Season ended.")
                or (labels.SEASONAL_ROSTER_SAVE_FAILED or "Season was not ended: ") .. Dibs.OfficerUI.SeasonalText(result.code)
              self:Refresh()
            end, 150)
        end
        if persistedLifecycle == "COMPLETED" and lifecycle.seasonStatus == "ARCHIVED" then
          local archiveToken = selected.seasonId .. ":" .. tostring(selected.revision)
          Dibs.AceGUI.AddButton(shell, tabs, self.seasonalRosterArchiveConfirm == archiveToken
            and labels.SEASONAL_ROSTER_CONFIRM_ARCHIVE or labels.SEASONAL_ROSTER_ARCHIVE, function()
            if self.seasonalRosterArchiveConfirm ~= archiveToken then
              self.seasonalRosterArchiveConfirm = archiveToken
              self.seasonalRosterMessage = labels.SEASONAL_ROSTER_ARCHIVE_HELP; self:Refresh(); return
            end
            self.seasonalRosterArchiveConfirm = nil
            local result = Dibs.SeasonalRoster.ArchiveSeason(selected.seasonId, selected.revision,
              Dibs.NewId("season-archive"), self.seasonalRosterChangeReason or "")
            self.seasonalRosterMessage = result.ok and labels.SEASONAL_ROSTER_ARCHIVED
              or Dibs.OfficerUI.SeasonalText(result.code)
            self:Refresh()
          end, 220)
        end
        if selected.registrationState == "CLOSED" and (lifecycle.seasonStatus == "REVIEW"
          or lifecycle.seasonStatus == "READY") then
          Dibs.AceGUI.AddHeader(shell, tabs, labels.SEASONAL_ROSTER_ACTIVATION_PREVIEW or "Activation preview")
          Dibs.AceGUI.AddLabel(shell, tabs,
            labels.SEASONAL_ROSTER_ALLOCATION_PUBLISH_HELP
              or "Rank Rules are local working values until published here. Activation uses the published season snapshot shared through guild sync.", true)
          local allocationPublishReason = Dibs.AceGUI.AddEditBox(shell, tabs,
            labels.SEASONAL_ROSTER_ALLOCATION_PUBLISH_REASON or "Reason for publishing rank allocations",
            function(value) self.seasonalRosterAllocationPublishReason = value or "" end, 400)
          routeFns.setControlText(allocationPublishReason, self.seasonalRosterAllocationPublishReason or "")
          Dibs.AceGUI.AddButton(shell, tabs,
            labels.SEASONAL_ROSTER_ALLOCATION_PUBLISH or "Publish this season's rank allocations", function()
              local result = Dibs.SeasonalRoster.PublishRankAllocations(selected.seasonId, selected.revision,
                Dibs.NewId("season-allocations"), self.seasonalRosterAllocationPublishReason or "", nil)
              self.seasonalRosterMessage = result.ok
                and (labels.SEASONAL_ROSTER_ALLOCATION_PUBLISHED or "Season rank allocations published.")
                or (labels.SEASONAL_ROSTER_SAVE_FAILED or "Change rejected: ") .. Dibs.OfficerUI.SeasonalText(result.code)
              self.seasonalRosterActivationPreview = nil
              self.seasonalRosterActivationPreviewSeasonId = nil
              self:Refresh()
            end, 320)
          Dibs.AceGUI.AddButton(shell, tabs, labels.SEASONAL_ROSTER_ACTIVATION_PREVIEW or "Preview season activation", function()
            local preview, previewReason = Dibs.SeasonalRoster.PreviewActivation(selected.seasonId)
            self.seasonalRosterActivationPreviewSeasonId = selected.seasonId
            self.seasonalRosterActivationPreviewRevision = selected.revision
            self.seasonalRosterActivationPreview = preview
            self.seasonalRosterActivationPreviewReason = previewReason
            self.seasonActivateConfirmed, self.seasonActivateToken = false, nil
            self:Refresh()
          end, 260)
          local preview = self.seasonalRosterActivationPreview
          if self.seasonalRosterActivationPreviewSeasonId == selected.seasonId
            and self.seasonalRosterActivationPreviewRevision == selected.revision and preview then
            if preview.ready then
              Dibs.AceGUI.AddLabel(shell, tabs, string.format(
                labels.SEASONAL_ROSTER_ACTIVATION_READY or "Preview ready: %d unique Main players, %d starting Dibs. This is not activated.",
                preview.participantCount, preview.totalAllocation), true)
              Dibs.OfficerUI.RenderSeasonCommit(shell, tabs, self, selected, preview, false)
            else
              Dibs.AceGUI.AddLabel(shell, tabs, string.format(
                labels.SEASONAL_ROSTER_ACTIVATION_BLOCKED or "Activation preview has %d blocker(s). This is not activated.",
                #preview.blockers), true)
              local blockerLimit = math.min(30, #preview.blockers)
              local activationBlockerLabels = {
                PERSON_BALANCE_RECONCILIATION_REQUIRED = "SEASONAL_ROSTER_BLOCK_PERSON_BALANCE_RECONCILIATION",
                PERSON_BALANCE_RESERVATIONS_PENDING = "SEASONAL_ROSTER_BLOCK_PERSON_BALANCE_RESERVATIONS",
                PERSON_BALANCE_SYNC_UNAVAILABLE = "SEASONAL_ROSTER_BLOCK_PERSON_BALANCE_UNAVAILABLE",
                RANK_ALLOCATION_NOT_PUBLISHED = "SEASONAL_ROSTER_BLOCK_ALLOCATION_NOT_PUBLISHED",
                RANK_ALLOCATION_SNAPSHOT_INVALID = "SEASONAL_ROSTER_BLOCK_ALLOCATION_INVALID",
              }
              for index = 1, blockerLimit do
                local blocker = preview.blockers[index]
                local messageKey = activationBlockerLabels[blocker.code]
                local message = messageKey and labels[messageKey] or Dibs.OfficerUI.SeasonalText(blocker.code)
                Dibs.AceGUI.AddLabel(shell, tabs, tostring(message)
                  .. (blocker.character and (" — " .. blocker.character) or ""), true)
              end
              if #preview.blockers > blockerLimit then
                Dibs.AceGUI.AddLabel(shell, tabs, string.format(labels.SEASONAL_ROSTER_PREVIEW_MORE or "…and %d more",
                  #preview.blockers - blockerLimit), true)
              end
            end
            if #preview.rows > 0 then
              local allocationRows = {}
              local previewPage = math.max(1, math.min(self.seasonalRosterActivationPage or 1, math.max(1, math.ceil(#preview.rows / 20))))
              for index = (previewPage - 1) * 20 + 1, math.min(previewPage * 20, #preview.rows) do
                local row = preview.rows[index]
                allocationRows[#allocationRows + 1] = { row.character, row.categoryId,
                  row.rankName or row.allocationSource, tostring(row.allocation) }
              end
              Dibs.AceGUI.AddHeader(shell, tabs, labels.SEASONAL_ROSTER_ACTIVATION_ROWS or "Activation allocation preview")
              Dibs.AceGUI.AddTable(shell, tabs, {
                { title = "Main", width = 180 }, { title = "Season category", width = 140 },
                { title = "Allocation source", width = 180 }, { title = "Starting Dibs", width = 100 },
              }, allocationRows, math.min(240, math.max(72, #allocationRows * 22)), nil,
                { fluidColumns = true, widthHint = 680, shrinkToFit = true })
              local pager = Dibs.AceGUI.AddPaginationFooter(shell,
                { footer = Dibs.AceGUI.AddInlineGroup(shell, tabs) }, { showPageSize = false,
                onPrevious = function() self.seasonalRosterActivationPage = previewPage - 1; self:Refresh() end,
                onNext = function() self.seasonalRosterActivationPage = previewPage + 1; self:Refresh() end })
              if pager then pager.UpdateState(previewPage, #preview.rows, 20) end
            end
            if #preview.excluded > 0 then
              Dibs.AceGUI.AddHeader(shell, tabs, labels.SEASONAL_ROSTER_ACTIVATION_EXCLUDED or "Not included in starting allocation")
              local excludedLimit = math.min(50, #preview.excluded)
              for index = 1, excludedLimit do
                local excluded = preview.excluded[index]
                Dibs.AceGUI.AddLabel(shell, tabs, excluded.character .. " — " .. Dibs.OfficerUI.SeasonalText(excluded.reason), true)
              end
              if #preview.excluded > excludedLimit then
                Dibs.AceGUI.AddLabel(shell, tabs, string.format(labels.SEASONAL_ROSTER_PREVIEW_MORE or "…and %d more",
                  #preview.excluded - excludedLimit), true)
              end
            end
          elseif self.seasonalRosterActivationPreviewReason then
            Dibs.AceGUI.AddLabel(shell, tabs, tostring(self.seasonalRosterActivationPreviewReason), true)
          end
        end
        if lifecycle.seasonStatus == "ACTIVE" then
          Dibs.OfficerUI.RenderSeasonReconciliation(shell, tabs, self, selected)
        end
        end
        if category == "configuration" then
        Dibs.OfficerUI.RenderSeasonConfiguration(shell, tabs, self, selected, seasons)
        if not lifecycle.readOnly and lifecycle.seasonStatus ~= "COMPLETED" and lifecycle.seasonStatus ~= "DRAFT" then
          Dibs.OfficerUI.RenderSeasonPublishedPolicy(shell, tabs, self, selected)
        elseif lifecycle.seasonStatus ~= "DRAFT" then
          Dibs.AceGUI.AddRichTextViewer(shell, tabs, labels.SEASONAL_ROSTER_RULES or "Season raid rules",
            selected.raidRules or "", 680, 160, 8000)
          Dibs.AceGUI.AddRichTextViewer(shell, tabs, labels.SEASONAL_ROSTER_CORE_POLICY or "Guild promotion criteria",
            selected.promotionPolicy or "", 680, 100, 4000)
        end
        if not lifecycle.readOnly and lifecycle.seasonStatus ~= "COMPLETED" and lifecycle.seasonStatus ~= "DRAFT" then
          self.seasonalRosterCatalogSections = self.seasonalRosterCatalogSections or {}
          local catalogParent = Dibs.OfficerUI.RenderSeasonDisclosure(shell, tabs, self,
            self.seasonalRosterCatalogSections, "catalog", labels.SEASONAL_ROSTER_TECHNICAL_CATALOG,
            labels.SEASONAL_ROSTER_TECHNICAL_CATALOG_HELP)
          if catalogParent then
          Dibs.OfficerUI.RenderSeasonCategoryCatalog(shell, catalogParent, self, selected)
          end
        end
        end
        if category == "identity" then
          Dibs.OfficerUI.RenderSeasonIdentity(shell, tabs, self, selected)
        end

        if category == "roster" then
        local rows, rowsReason = Dibs.SeasonalRoster.GetOfficerEnrollments(selected.seasonId)
        if not rows then
          Dibs.AceGUI.AddLabel(shell, tabs, tostring(rowsReason), true)
        else
          local classNames, classIds = Dibs.SeasonalRosterUI.GetClasses()
          local rosterClasses = {}
          local rosterSnapshot = Dibs.Identity and Dibs.Identity.GetRosterSnapshot
            and Dibs.Identity.GetRosterSnapshot() or {}
          for _, member in ipairs(type(rosterSnapshot) == "table" and rosterSnapshot or {}) do
            if type(member) == "table" and type(member.memberKey) == "string" then
              rosterClasses[member.memberKey] = {
                className = member.className, classFileName = member.classFileName,
              }
            end
          end
          local classFileNames, specNamesByClass = {}, {}
          local function enrollmentClassFileName(row)
            local classFileName = type(row.classFileName) == "string" and string.upper(row.classFileName) or nil
            if classFileName then return classFileName end
            local identity = Dibs.Identity
            local characterKey = identity and identity.CanonicalMemberKey
              and identity.CanonicalMemberKey(row.character)
            local rosterClass = characterKey and rosterClasses[characterKey]
            return rosterClass and type(rosterClass.classFileName) == "string"
              and string.upper(rosterClass.classFileName) or nil
          end
          local function specializationName(classFileName, value)
            if value == nil or value == "" then return "—" end
            local classId = classFileName and classIds[classFileName]
            if not classId then return tostring(value) end
            if not specNamesByClass[classFileName] then
              specNamesByClass[classFileName] = Dibs.SeasonalRosterUI.GetSpecializations(classId)
            end
            return specNamesByClass[classFileName][tostring(value)] or tostring(value)
          end
          local function requestedPathName(requestedPath, categoryId)
            if requestedPath == "STANDARD" then
              return labels.SEASONAL_ROSTER_PATH_STANDARD or "Raider"
            elseif requestedPath == "CORE_PROGRESSION" then
              if categoryId == "HEROIC" then
                return labels.SEASONAL_ROSTER_PATH_HEROIC_LEGACY or "Progression (existing request)"
              end
              if categoryId == "MYTHIC" then
                return labels.SEASONAL_ROSTER_PATH_CORE_MYTHIC or "Core Raider (request)"
              end
              return labels.SEASONAL_ROSTER_PATH_CORE or "Progression"
            elseif requestedPath == "CASUAL" then
              return labels.SEASONAL_ROSTER_PATH_CASUAL or "Casual"
            end
            return tostring(requestedPath or "—")
          end
          local display = {}
          local enrollmentChoices = {}
          for _, row in ipairs(rows) do
            local classFileName = enrollmentClassFileName(row)
            local characterKey = Dibs.Identity and Dibs.Identity.CanonicalMemberKey
              and Dibs.Identity.CanonicalMemberKey(row.character)
            local rosterClass = characterKey and rosterClasses[characterKey]
            local className = classFileName and classNames[classFileName]
              or rosterClass and rosterClass.className
              or row.className or labels.SEASONAL_ROSTER_UNKNOWN or "Unknown"
            local pathName = requestedPathName(row.requestedPath, row.categoryId)
            classFileNames[row.enrollmentId] = classFileName
            enrollmentChoices[row.enrollmentId] = string.format("%s — %s — %s — %s — %s",
              tostring(row.character or "—"), tostring(className),
              tostring(row.categoryId or "—"), pathName, tostring(row.status or "—"))
            display[#display + 1] = { row.character, className,
              pathName, row.categoryId,
              specializationName(classFileName, row.primarySpec),
              specializationName(classFileName, row.secondarySpec),
              table.concat(row.roles or {}, ", "), row.status }
          end
          local rosterPage = math.max(1, math.min(self.seasonalRosterOfficerPage or 1, math.max(1, math.ceil(#display / 20))))
          local visibleRows = {}
          for index = (rosterPage - 1) * 20 + 1, math.min(rosterPage * 20, #display) do visibleRows[#visibleRows + 1] = display[index] end
          Dibs.AceGUI.AddTable(shell, tabs, {
            { title = labels.SEASONAL_ROSTER_CHARACTER, width = 170, minWidth = 100, weight = 3 },
            { title = labels.SEASONAL_ROSTER_CLASS, width = 80, minWidth = 60, weight = 1 },
            { title = labels.SEASONAL_ROSTER_REQUESTED_PATH, width = 135, minWidth = 90, weight = 2 },
            { title = labels.SEASONAL_ROSTER_CATEGORY, width = 105, minWidth = 75, weight = 1 },
            { title = labels.SEASONAL_ROSTER_PRIMARY_SPEC, width = 110, minWidth = 75, weight = 1 },
            { title = labels.SEASONAL_ROSTER_SECONDARY_SPEC, width = 110, minWidth = 75, weight = 1 },
            { title = labels.SEASONAL_ROSTER_ROLES, width = 110, minWidth = 70, weight = 1 },
            { title = labels.SEASONAL_ROSTER_ENROLLMENT_STATUS, width = 95, minWidth = 70, weight = 1 },
          }, visibleRows, math.min(400, math.max(90, #visibleRows * 24)), nil, {
            fluidColumns = true, widthHint = 700, shrinkToFit = true,
            emptyText = labels.SEASONAL_ROSTER_EMPTY or "No players are enrolled for this season yet.",
          })
          local pager = Dibs.AceGUI.AddPaginationFooter(shell,
            { footer = Dibs.AceGUI.AddInlineGroup(shell, tabs) }, { showPageSize = false,
            onPrevious = function() self.seasonalRosterOfficerPage = rosterPage - 1; self:Refresh() end,
            onNext = function() self.seasonalRosterOfficerPage = rosterPage + 1; self:Refresh() end })
          if pager then pager.UpdateState(rosterPage, #display, 20) end
          if #rows > 0 and not lifecycle.readOnly and lifecycle.seasonStatus ~= "COMPLETED" then
            local selectedRow
            for _, row in ipairs(rows) do
              if row.enrollmentId == self.seasonalRosterEditEnrollmentId then selectedRow = row; break end
            end
            if not selectedRow then selectedRow = rows[1] end
            self.seasonalRosterEditEnrollmentId = selectedRow.enrollmentId
            local selectedEnrollment = Dibs.AceGUI.AddDropdown(shell, tabs,
              labels.SEASONAL_ROSTER_EDIT_ENROLLMENT or "Select enrollment to manage", enrollmentChoices,
              function(value)
                self.seasonalRosterEditEnrollmentId = value
                self.seasonalRosterEditLoadedId = nil
                self:Refresh()
              end, 420)
            Dibs.AceGUI.SetValue(selectedEnrollment, selectedRow.enrollmentId)
            if self.seasonalRosterEditLoadedId ~= selectedRow.enrollmentId
              or self.seasonalRosterEditLoadedRevision ~= selectedRow.revision then
              self.seasonalRosterEditLoadedId, self.seasonalRosterEditLoadedRevision = selectedRow.enrollmentId, selectedRow.revision
              self.seasonalRosterEditCategory = selectedRow.categoryId
              self.seasonalRosterEditRequestedPath = selectedRow.requestedPath or "STANDARD"
              self.seasonalRosterEditClassFileName = classFileNames[selectedRow.enrollmentId]
              self.seasonalRosterEditPrimarySpec = selectedRow.primarySpec
              self.seasonalRosterEditSecondarySpec = selectedRow.secondarySpec or ""
              self.seasonalRosterEditRoles = table.concat(selectedRow.roles or {}, ", ")
              self.seasonalRosterEditStatus = selectedRow.status
              self.seasonalRosterEditClassChanged = false
              self.seasonalRosterHeroicPathNotice = nil
            end
            local categories = {}
            for _, category in ipairs(selected.categories or {}) do categories[category] = category end
            local editCategory = Dibs.AceGUI.AddDropdown(shell, tabs,
              labels.SEASONAL_ROSTER_CATEGORY or "Roster category", categories,
              function(value)
                if value == "HEROIC" and value ~= self.seasonalRosterEditCategory
                  and self.seasonalRosterEditRequestedPath == "CORE_PROGRESSION" then
                  self.seasonalRosterEditRequestedPath = "STANDARD"
                  self.seasonalRosterHeroicPathNotice = true
                elseif value ~= "HEROIC" then
                  self.seasonalRosterHeroicPathNotice = nil
                end
                self.seasonalRosterEditCategory = value
                self:Refresh()
              end, 240)
            Dibs.AceGUI.SetValue(editCategory, self.seasonalRosterEditCategory)
            local classOptions = {
              __NONE__ = labels.SEASONAL_ROSTER_SELECT_CLASS or "Select a class",
            }
            for classFileName, className in pairs(classNames) do classOptions[classFileName] = className end
            local editClass = Dibs.AceGUI.AddDropdown(shell, tabs,
              labels.SEASONAL_ROSTER_CLASS or "Class", classOptions, function(value)
                self.seasonalRosterEditClassFileName = value == "__NONE__" and nil or value
                self.seasonalRosterEditPrimarySpec = ""
                self.seasonalRosterEditSecondarySpec = ""
                self.seasonalRosterEditClassChanged = true
                self:Refresh()
              end, 240)
            Dibs.AceGUI.SetValue(editClass, self.seasonalRosterEditClassFileName or "__NONE__")
            if self.seasonalRosterEditClassChanged then
              Dibs.AceGUI.AddLabel(shell, tabs, labels.SEASONAL_ROSTER_SPEC_CHOICES_CHANGED
                or "Class changes cleared the current specialization choices.", true)
            end
            local pathOptions = {
              STANDARD = requestedPathName("STANDARD", selectedRow.categoryId),
              CASUAL = requestedPathName("CASUAL", selectedRow.categoryId),
            }
            if self.seasonalRosterEditCategory ~= "HEROIC"
              or (selectedRow.categoryId == "HEROIC" and selectedRow.requestedPath == "CORE_PROGRESSION") then
              pathOptions.CORE_PROGRESSION = requestedPathName("CORE_PROGRESSION", self.seasonalRosterEditCategory)
            end
            local editPath = Dibs.AceGUI.AddDropdown(shell, tabs,
              labels.SEASONAL_ROSTER_REQUESTED_PATH or "Requested raid path", pathOptions,
              function(value)
                self.seasonalRosterEditRequestedPath = value
                self.seasonalRosterHeroicPathNotice = nil
              end, 300)
            Dibs.AceGUI.SetValue(editPath, self.seasonalRosterEditRequestedPath or "STANDARD")
            if self.seasonalRosterHeroicPathNotice then
              Dibs.AceGUI.AddLabel(shell, tabs, labels.SEASONAL_ROSTER_HEROIC_PATH_RESET
                or "Progression is not offered for Heroic; the unsaved request was changed to the standard path.", true)
            end
            local classId = classIds[self.seasonalRosterEditClassFileName]
            local specializationValues = Dibs.SeasonalRosterUI.GetSpecializations(classId)
            local primaryOptions = {
              __NONE__ = labels.SEASONAL_ROSTER_SELECT_PRIMARY_SPEC or "Select a primary specialization",
            }
            local secondaryOptions = {
              __NONE__ = labels.SEASONAL_ROSTER_NO_SECONDARY_SPEC or "No secondary specialization",
            }
            for specId, specName in pairs(specializationValues) do
              primaryOptions[specId], secondaryOptions[specId] = specName, specName
            end
            local function retainUnavailableSpec(options, value)
              if type(value) == "string" and value ~= "" and options[value] == nil then
                options[value] = (labels.SEASONAL_ROSTER_SPEC_UNAVAILABLE or "Unrecognized specialization (%s)")
                  :format(value)
              end
            end
            retainUnavailableSpec(primaryOptions, self.seasonalRosterEditPrimarySpec)
            retainUnavailableSpec(secondaryOptions, self.seasonalRosterEditSecondarySpec)
            local editPrimary = Dibs.AceGUI.AddDropdown(shell, tabs,
              labels.SEASONAL_ROSTER_PRIMARY_SPEC or "Primary specialization", primaryOptions, function(value)
                self.seasonalRosterEditPrimarySpec = value == "__NONE__" and "" or value
              end, 260)
            Dibs.AceGUI.SetValue(editPrimary, self.seasonalRosterEditPrimarySpec or "__NONE__")
            local editSecondary = Dibs.AceGUI.AddDropdown(shell, tabs,
              labels.SEASONAL_ROSTER_SECONDARY_SPEC or "Secondary specialization", secondaryOptions, function(value)
                self.seasonalRosterEditSecondarySpec = value == "__NONE__" and "" or value
              end, 260)
            Dibs.AceGUI.SetValue(editSecondary, self.seasonalRosterEditSecondarySpec or "__NONE__")
            local editRoles = Dibs.AceGUI.AddEditBox(shell, tabs,
              labels.SEASONAL_ROSTER_ROLES or "Roles (TANK, HEALER, DAMAGER)", function(value)
                self.seasonalRosterEditRoles = value or ""
              end, 300)
            routeFns.setControlText(editRoles, self.seasonalRosterEditRoles)
            local statusOptions = {
              PENDING_REVIEW = labels.SEASONAL_ROSTER_PENDING_REVIEW or "Pending review",
              ACTIVE = labels.SEASONAL_ROSTER_APPROVED or "Approved",
              REJECTED = labels.SEASONAL_ROSTER_REJECTED or "Rejected",
              WITHDRAWN = labels.SEASONAL_ROSTER_WITHDRAWN or "Withdrawn",
              REMOVED = labels.SEASONAL_ROSTER_REMOVED or "Removed",
            }
            local editStatus = Dibs.AceGUI.AddDropdown(shell, tabs,
              labels.SEASONAL_ROSTER_ENROLLMENT_STATUS or "Enrollment status", statusOptions,
              function(value) self.seasonalRosterEditStatus = value end, 240)
            Dibs.AceGUI.SetValue(editStatus, self.seasonalRosterEditStatus)
            local correctionReason = Dibs.AceGUI.AddEditBox(shell, tabs,
              labels.SEASONAL_ROSTER_ADMIN_REASON or "Required reason for this correction", function(value)
                self.seasonalRosterAdminReason = value or ""
              end, 420)
            routeFns.setControlText(correctionReason, self.seasonalRosterAdminReason or "")
            self.seasonalRosterCorrectButton = Dibs.AceGUI.AddButton(shell, tabs,
              labels.SEASONAL_ROSTER_SAVE_CORRECTION or "Save roster correction", function()
                local roles = {}
                for role in tostring(self.seasonalRosterEditRoles or ""):gmatch("[^,]+") do
                  role = role:match("^%s*(.-)%s*$")
                  if role ~= "" then roles[#roles + 1] = string.upper(role) end
                end
                local result = Dibs.SeasonalRoster.AdminUpdateEnrollment(selected.seasonId,
                  selectedRow.enrollmentId, { categoryId = self.seasonalRosterEditCategory,
                    requestedPath = self.seasonalRosterEditRequestedPath,
                    classFileName = self.seasonalRosterEditClassFileName,
                    primarySpec = self.seasonalRosterEditPrimarySpec,
                    secondarySpec = self.seasonalRosterEditSecondarySpec ~= "" and self.seasonalRosterEditSecondarySpec or nil,
                    keepSecondarySpec = false,
                    roles = roles, status = self.seasonalRosterEditStatus }, selectedRow.revision,
                  self.seasonalRosterAdminReason or "", Dibs.NewId("seasonal-admin-edit"))
                self.seasonalRosterMessage = result.ok
                  and (labels.SEASONAL_ROSTER_CORRECTION_SAVED or "Roster correction saved.")
                  or (labels.SEASONAL_ROSTER_SAVE_FAILED or "Correction rejected: ") .. Dibs.OfficerUI.SeasonalText(result.code)
                self.seasonalRosterEditLoadedId = nil
                self:Refresh()
              end, 190)
          end
        end
        end
        if category == "history" then
        local historyParent = tabs
        local access = Dibs.Wizard.GetNavigationAccess(nil, routeDB)
        if hasSeasonWorkspace(routeDB, access) then
          Dibs.AceGUI.AddLabel(shell, historyParent, labels.UI_LEGACY_SEASON_HELP, true)
          for _, entry in ipairs({
            { route = "seasons", label = labels.UI_LEGACY_SEASONS },
            { route = "ranks", label = labels.UI_LEGACY_RANKS },
          }) do
            if officerRouteVisible(entry.route, routeDB) then
              Dibs.AceGUI.AddButton(shell, historyParent, entry.label, function()
                self:ActivateRoute(entry.route)
              end, 260)
            end
          end
        end
        Dibs.AceGUI.AddHeader(shell, historyParent, labels.SEASONAL_ROSTER_REVISION_HISTORY or "Season revision history")
        local revisionHistory, historyReason = Dibs.SeasonalRoster.GetSeasonRevisionHistory(selected.seasonId, 10)
        if not revisionHistory then
          Dibs.AceGUI.AddLabel(shell, historyParent, tostring(historyReason), true)
        elseif #revisionHistory == 0 then
          Dibs.AceGUI.AddLabel(shell, historyParent, labels.SEASONAL_ROSTER_NO_REVISION_HISTORY or "No season revisions yet.", true)
        else
          local historyRows = {}
          for _, revision in ipairs(revisionHistory) do
            historyRows[#historyRows + 1] = {
              tostring(revision.revision), tostring(revision.action), tostring(revision.reason),
              tostring(revision.updatedBy), routeFns.formatHistoryDate(revision.updatedAt),
              "rules " .. tostring(revision.rulesRevision), tostring(revision.lifecycleState),
            }
          end
          Dibs.AceGUI.AddTable(shell, historyParent, {
            { title = "Revision", width = 65 }, { title = "Action", width = 145 },
            { title = "Reason", width = 220 }, { title = "Officer", width = 130 },
            { title = "Updated", width = 120 }, { title = "Rules", width = 75 },
            { title = "Lifecycle", width = 115 },
          }, historyRows, math.min(240, math.max(72, #historyRows * 22)), nil, {
            fluidColumns = true, widthHint = 700, shrinkToFit = true,
            onRowClick = function(row)
              self.seasonRevisionSelected = tonumber(row and row[1])
              self.seasonRevisionSelectedSeasonId = selected.seasonId
              self:Refresh()
            end,
          })
          Dibs.OfficerUI.RenderSeasonRevisionDetail(shell, historyParent, self, selected)
        end
        end
      else
        Dibs.AceGUI.AddLabel(shell, tabs, labels.SEASONAL_ROSTER_NO_SEASONS or "No raid seasons have been configured yet.", true)
        if self.seasonalRosterMessage then Dibs.AceGUI.AddLabel(shell, tabs, self.seasonalRosterMessage, true) end
      end
      return
    end
    if (self.activeTab == "ranks" or self.activeTab == "seasons")
      and hasSeasonWorkspace(routeDB, Dibs.Wizard.GetNavigationAccess(nil, routeDB)) then
      local labels = Dibs.L or {}
      Dibs.AceGUI.AddLabel(shell, tabs, labels.UI_LEGACY_SEASON_HELP, true)
      Dibs.AceGUI.AddButton(shell, tabs, labels.UI_BACK_TO_SEASONS, function()
        self.seasonalRosterPage = "history"
        self:ActivateRoute("seasonalRoster")
      end, 260)
    end
    if self.activeTab == "ranks" then
      local rankStatusStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
      Dibs.AceGUI.AddLabel(shell, tabs, Dibs.OfficerUI.BuildRankCatalogStatus(), true)
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "rank-catalog-status", rankStatusStartedAt)
      end
    elseif self.activeTab == "preDibs" or self.activeTab == "modules" or self.activeTab == "seasons" or self.activeTab == "announcements" then
      local syncStatus = Dibs.OfficerUI.BuildSynchronizationStatus(routeDB)
      if syncStatus ~= "" then Dibs.AceGUI.AddLabel(shell, tabs, syncStatus, true) end
    end
    if self.activeTab == "ranks" then
      Dibs.OfficerUI.RenderRankRulesPage(shell, tabs, self, currentId)
      return
    end
    local simpleHandler = simpleRouteHandlers[self.activeTab]
    if simpleHandler then
      simpleHandler(tabs, shell, self, routeContext)
      return
    end
    if self.activeTab == "developer" then
      if Dibs.DeveloperUI and Dibs.DeveloperUI.GetProjection then
        local projection = Dibs.DeveloperUI.GetProjection()
        if projection.visible then
          self.developerSandboxButton = Dibs.AceGUI.AddButton(shell, tabs, projection.active and "Refresh developer sandbox" or "Open developer sandbox", function()
            local sandbox = Dibs.DeveloperSandbox
            local ok, reason = true, nil
            if sandbox and not sandbox.IsActive() then
              ok, reason = sandbox.EnterSandbox({ clone = true })
            elseif sandbox and sandbox.RefreshSandbox then
              ok, reason = sandbox.RefreshSandbox()
            end
            if not ok then
              self:SetStatus("Unable to activate developer sandbox: " .. tostring(reason or "unknown error"))
            end
            self:Refresh()
          end, 210)
          if Dibs.Midnight and Dibs.Midnight.AddSandboxBanner then
            Dibs.Midnight.AddSandboxBanner(shell, tabs, projection)
          end
          Dibs.AceGUI.AddLabel(shell, tabs, "Provider: " .. tostring(projection.provider) .. " | Role: " .. tostring(projection.role or "none")
            .. " | Coordinator: " .. tostring(projection.coordinatorState), true)
        else
          Dibs.AceGUI.AddLabel(shell, tabs, "Developer Mode required.", true)
        end
      end
      return
    end
    if self.activeTab == "diagnostics" then
      local healthText = Dibs.L or {}
      local healthEvaluateStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
      local health = Dibs.HealthUI and Dibs.HealthUI.Evaluate
        and Dibs.HealthUI.Evaluate({ db = routeDB }) or nil
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "diagnostics-health-evaluate", healthEvaluateStartedAt)
      end
      Dibs.AceGUI.AddHeading(shell, tabs, healthText.HEALTH_DASHBOARD_TITLE or "Data health",
        healthText.HEALTH_DASHBOARD_INTRO or "Bounded operational health for the current guild and client.")
      local diagnosticActions = Dibs.AceGUI.AddInlineGroup(shell, tabs)
      Dibs.AceGUI.AddButton(shell, diagnosticActions, healthText.DISPUTE_OPERATION_STATE_HISTORY_REPORT, function()
        local report, reason = Dibs.OfficerUI.OpenHistoricalCorrectionReport(routeDB.activeLedgerId or "guild-primary")
        if not report then self:SetStatus(tostring(reason)) end
      end, 240)
      if health and health.status ~= "DENIED" then
        local healthSection = Dibs.AceGUI.AddSection(shell, tabs, "Current health",
          "Current status for the Dibs services used by this character.")
        local overallTone = health.status == "READY" and "success"
          or (health.status == "BLOCKED" and "danger" or "warning")
        Dibs.Midnight.AddStatusBadge(shell, healthSection, overallTone,
          tostring(health.status))
        Dibs.AceGUI.AddLabel(shell, healthSection, string.format(healthText.HEALTH_DASHBOARD_VERSION or "Addon version: %s | SavedVariables schema: %s",
          tostring(health.version), tostring(health.schemaVersion or "unknown")), true)
        Dibs.AceGUI.AddLabel(shell, healthSection, string.format(healthText.HEALTH_DASHBOARD_STATUS or "Overall status: %s | Blocking: %d | Warnings: %d",
          tostring(health.status), tonumber(health.blockingCount) or 0, tonumber(health.warningCount) or 0), true)
        local serviceSection = Dibs.AceGUI.AddSection(shell, tabs, "Service status",
          "A quick view of the services used by the addon.")
        local serviceNames = {
          persistence = "SavedVariables",
          readiness = "Raid readiness",
          rclootcouncil = "RCLootCouncil",
          sync = "Guild synchronization",
          backup = "Local backup",
        }
        local function readableReason(reason)
          if type(reason) == "table" then
            local codes = {}
            for key, enabled in pairs(reason) do
              if type(key) == "number" then
                codes[#codes + 1] = tostring(enabled)
              elseif enabled then
                codes[#codes + 1] = tostring(key)
              end
            end
            table.sort(codes)
            reason = table.concat(codes, ", ")
          end
          return tostring(reason or ""):gsub("_", " ")
        end
        local serviceRows = {}
        for _, item in ipairs(health.checks or {}) do
          local reason = readableReason(item.reason)
          local detail = tostring(item.detail or "No additional details.")
          if reason ~= "" then detail = reason .. "\n" .. detail end
          serviceRows[#serviceRows + 1] = {
            serviceNames[item.id] or tostring(item.id), tostring(item.state or "unavailable"):upper(), detail,
          }
        end
        local metrics = Dibs.AceGUI.GetLayoutMetrics()
        Dibs.AceGUI.AddTable(shell, serviceSection, {
          { title = healthText.HEALTH_DASHBOARD_SERVICE or "Service", width = 170, minWidth = 135, weight = 1 },
          { title = healthText.HEALTH_DASHBOARD_STATE or "State", width = 110, minWidth = 90, fixed = true, align = "CENTER" },
          { title = healthText.HEALTH_DASHBOARD_DETAILS_COLUMN or "Details", width = 500, minWidth = 180, weight = 4, wrap = true },
        }, serviceRows, nil, nil, {
          noScrolling = true, fluidColumns = true, disableContextMenu = true,
          widthHint = getOfficerContentWidth(frame, shell),
          horizontalPadding = metrics.tableHorizontalPadding,
          scrollbarReserve = 0, columnGap = metrics.tableColumnGap,
          rowHeight = 48,
          emptyText = healthText.HEALTH_DASHBOARD_NO_CHECKS or "No service checks are available.",
        })
        Dibs.AceGUI.AddButton(shell, diagnosticActions, self.showHealthTechnical
          and (healthText.HEALTH_DASHBOARD_HIDE_DETAILS or "Hide technical health details")
          or (healthText.HEALTH_DASHBOARD_DETAILS or "Show technical health details"), function()
          self.showHealthTechnical = not self.showHealthTechnical
          self:Refresh()
        end, 240)
        if self.showHealthTechnical then
          local technical = Dibs.AceGUI.AddSection(shell, tabs, "Technical details",
            "Detailed service state for troubleshooting.")
          local technicalBody = Dibs.AceGUI.Create(shell, "SimpleGroup", technical) or technical
          if technicalBody ~= technical then
            if technicalBody.SetFullWidth then technicalBody:SetFullWidth(true) end
            if technicalBody.SetLayout then technicalBody:SetLayout("List") end
          end
          Dibs.AceGUI.AddLabel(shell, technicalBody, "Persistence\n" .. tostring(health.persistence and health.persistence.state or "unknown"), true)
          Dibs.AceGUI.AddLabel(shell, technicalBody, "Synchronization\n" .. tostring(health.sync and health.sync.state or "unknown"), true)
          Dibs.AceGUI.AddLabel(shell, technicalBody, "RCLootCouncil\n" .. tostring(health.rclootcouncil and health.rclootcouncil.status or "unknown"), true)
        end
      else
        Dibs.AceGUI.AddLabel(shell, tabs, healthText.HEALTH_DASHBOARD_NO_REPORT or "Health report unavailable.", true)
      end
      local reviewText = Dibs.L or {}
      local anomalyScanStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
      local findingScan = Dibs.HealthUI and Dibs.HealthUI.ScanAnomalies
        and Dibs.HealthUI.ScanAnomalies() or { status = "UNAVAILABLE", anomalies = {}, count = 0, sources = {} }
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "diagnostics-anomaly-scan", anomalyScanStartedAt)
      end
      Dibs.AceGUI.AddHeader(shell, tabs,
        reviewText.HEALTH_REVIEW_TITLE or "Review findings",
        reviewText.HEALTH_REVIEW_INTRO or "Read-only review of guild data findings and Great Vault items.")
      if findingScan.status == "DENIED" then
        Dibs.AceGUI.AddLabel(shell, tabs, reviewText.HEALTH_REVIEW_DENIED or "Administrative review is unavailable.", true)
      else
        local unavailableSource = false
        for _, source in pairs(findingScan.sources or {}) do
          if source.status ~= "AVAILABLE" then unavailableSource = true; break end
        end
        if unavailableSource or findingScan.status == "UNAVAILABLE" then
          Dibs.AceGUI.AddLabel(shell, tabs,
            reviewText.HEALTH_REVIEW_UNAVAILABLE or "Some review sources are unavailable; this is not a clean scan.", true)
        end
        local findingRows = {}
        for _, finding in ipairs(findingScan.anomalies or {}) do
          local categoryKey = "HEALTH_REVIEW_CATEGORY_" .. tostring(finding.category or "")
          findingRows[#findingRows + 1] = {
            reviewText[categoryKey] or tostring(finding.category or "Unknown"),
            tostring(finding.status or "UNAVAILABLE"),
            tostring(finding.detail or ""),
            "",
            findingId = finding.id,
            nextAction = finding.action,
          }
        end
        if #findingRows == 0 and findingScan.status == "HEALTHY" then
          Dibs.AceGUI.AddLabel(shell, tabs,
            reviewText.HEALTH_REVIEW_EMPTY or "No data findings need review.", true)
        elseif #findingRows > 0 then
          Dibs.AceGUI.AddTable(shell, tabs, {
            { title = "Category", width = 190, minWidth = 145, weight = 1 },
            { title = "Status", width = 120, minWidth = 96, fixed = true, align = "CENTER" },
            { title = "Details", width = 460, minWidth = 180, weight = 3, wrap = true },
            { title = reviewText.HEALTH_REVIEW_ACTION or "Action", width = 140, minWidth = 115, action = true,
              actionLabels = { reviewText.HEALTH_REVIEW_PREVIEW or "Preview finding" } },
          }, findingRows, nil, function(row)
            return {
              text = reviewText.HEALTH_REVIEW_PREVIEW or "Preview finding",
              callback = function()
                local preview = Dibs.HealthUI.BuildCorrectionPreview(row.findingId)
                self.healthFindingPreview = preview
                if preview.status ~= "PREVIEW" then
                  self:SetStatus(reviewText.HEALTH_REVIEW_PREVIEW_FAILED or "Unable to preview this finding: "
                    .. tostring(preview.reason or preview.status))
                end
                self:Refresh()
              end,
            }
          end, {
            fluidColumns = true, disableContextMenu = true,
            widthHint = getOfficerContentWidth(frame, shell),
            rowHeight = 48,
          })
        end
        local preview = self.healthFindingPreview
        if preview then
          if preview.status == "PREVIEW" and preview.finding then
            Dibs.AceGUI.AddHeader(shell, tabs,
              reviewText.HEALTH_REVIEW_PREVIEW_TITLE or "Finding preview",
              reviewText.HEALTH_REVIEW_PREVIEW_INTRO or "This preview does not change saved data.")
            local categoryKey = "HEALTH_REVIEW_CATEGORY_" .. tostring(preview.finding.category or "")
            Dibs.AceGUI.AddLabel(shell, tabs,
              (reviewText[categoryKey] or tostring(preview.finding.category or "Unknown")) .. "\n"
                .. tostring(preview.finding.detail or ""), true)
            if preview.nextAction == "OPEN_VAULT_REVIEW" then
              Dibs.AceGUI.AddButton(shell, diagnosticActions,
                reviewText.HEALTH_REVIEW_OPEN_VAULT or "Open Vault review", function()
                  if type(self.SelectTab) == "function" then self.SelectTab("vault") end
                end, 190)
            else
              Dibs.AceGUI.AddLabel(shell, tabs,
                reviewText.HEALTH_REVIEW_INVESTIGATE_ONLY or "No automatic correction is available; investigate or export the report.", true)
            end
          else
            Dibs.AceGUI.AddLabel(shell, tabs,
              reviewText.HEALTH_REVIEW_PREVIEW_FAILED or "Unable to preview this finding.", true)
          end
        end
        Dibs.AceGUI.AddButton(shell, diagnosticActions,
          reviewText.HEALTH_REVIEW_EXPORT or "Export health report", function()
            local exported, reportOrReason = Dibs.HealthUI.ExportAnomalies()
            if not exported then
              self.healthFindingExport = nil
              self:SetStatus((reviewText.HEALTH_REVIEW_EXPORT_FAILED or "Health report export failed: ")
                .. tostring(reportOrReason or "UNKNOWN_ERROR"))
            else
              self.healthFindingExport = exported
              self:SetStatus(reviewText.HEALTH_REVIEW_EXPORTED or "Health report exported. Copy the complete text below.")
            end
            self:Refresh()
          end, 210)
        if self.healthFindingExport then
          Dibs.AceGUI.AddSelectableText(shell, tabs,
            reviewText.HEALTH_REVIEW_EXPORT_TEXT or "Health report (copy this text)",
            self.healthFindingExport, 700, 180)
        end
        Dibs.AceGUI.AddHeader(shell, tabs,
          reviewText.AUDIT_EXPORT_TITLE or "Anonymous audit export",
          reviewText.AUDIT_EXPORT_INTRO or "A bounded audit report without player identities or executable transactions.")
        Dibs.AceGUI.AddButton(shell, diagnosticActions,
          reviewText.AUDIT_EXPORT_BUTTON or "Export anonymized audit", function()
            local encoder = Dibs.AuditExport and Dibs.AuditExport.EncodeReport
            local exported, reportOrReason
            if type(encoder) == "function" then
              exported, reportOrReason = encoder()
            else
              reportOrReason = "EXPORT_UNAVAILABLE"
            end
            if type(exported) ~= "string" then
              self.anonymousAuditExport = nil
              self:SetStatus((reviewText.AUDIT_EXPORT_FAILED or "Anonymous audit export failed: ")
                .. tostring(reportOrReason or "UNKNOWN_ERROR"))
            else
              self.anonymousAuditExport = exported
              self:SetStatus(reviewText.AUDIT_EXPORT_SUCCESS or "Anonymous audit exported. Copy the complete text below.")
            end
            self:Refresh()
          end, 230)
        if self.anonymousAuditExport then
          Dibs.AceGUI.AddSelectableText(shell, tabs,
            reviewText.AUDIT_EXPORT_COPY or "Anonymous audit report (copy this text)",
            self.anonymousAuditExport, 700, 180)
        end
      end
      Dibs.AceGUI.AddButton(shell, diagnosticActions, self.showRuntimeDiagnostics
        and (healthText.HEALTH_DASHBOARD_HIDE_RUNTIME or "Hide runtime diagnostics")
        or (healthText.HEALTH_DASHBOARD_SHOW_RUNTIME or "Show runtime diagnostics"), function()
        self.showRuntimeDiagnostics = not self.showRuntimeDiagnostics
        self:Refresh()
      end, 240)
      if self.showRuntimeDiagnostics then
        Dibs.AceGUI.AddHeader(shell, tabs, "Runtime diagnostics", "Bounded diagnostic information for the local Officer session.")
        Dibs.AceGUI.AddSelectableText(shell, tabs, "Copyable report", Dibs.BuildDebugReport and Dibs.BuildDebugReport() or "Diagnostics unavailable.", 820, 220)
        local moduleDiagnostics = Dibs.OperationalPolicy and Dibs.OperationalPolicy.GetModuleManagementDiagnostics
          and Dibs.OperationalPolicy.GetModuleManagementDiagnostics(nil)
        if moduleDiagnostics then
          Dibs.AceGUI.AddHeader(shell, tabs, "Module management", "Bounded governance and authorization state.")
          Dibs.AceGUI.AddLabel(shell, tabs,
            "Governance initialized: " .. (moduleDiagnostics.governanceInitialized and "yes" or "no") .. "\n" ..
            "Governance active: " .. (moduleDiagnostics.governanceActive and "yes" or "no") .. "\n" ..
            "Governance revision: " .. tostring(moduleDiagnostics.governanceRevision) .. "\n" ..
            "Canonical player: " .. tostring(moduleDiagnostics.canonicalPlayer or "unavailable") .. "\n" ..
            "Governance GM: " .. tostring(moduleDiagnostics.governanceGM or "unavailable") .. "\n" ..
            "GM identity match: " .. (moduleDiagnostics.gmIdentityMatch and "yes" or "no") .. "\n" ..
            "Operational policy ready: " .. (moduleDiagnostics.operationalPolicyReady and "yes" or "no") .. "\n" ..
            "canManageModules: " .. (moduleDiagnostics.canManageModules and "yes" or "no") .. "\n" ..
            "Blocking reason: " .. tostring(moduleDiagnostics.blockingReason or "none"), true)
        end
      end
      return
    end
    if self.activeTab == "installation" then
      renderInstallationPage(shell, tabs, self, type(routeContext) == "table" and routeContext.db or nil)
      return
    end

    if self.activeTab == "sync" then
      local helpText = Dibs.L or {}
      local tablePage = Dibs.AceGUI.AddTablePage(shell, tabs, {
        footer = true, boundsFrame = navigation.content,
      })
      if not tablePage then return end
      self.syncTablePage = tablePage
      local pageHeader = tablePage.header
      renderSetupPageHelp(shell, pageHeader, self, routeDB)
      local groupCount = type(GetNumGroupMembers) == "function" and tonumber(GetNumGroupMembers()) or 0
      local inRaid = type(IsInRaid) == "function" and IsInRaid() == true
      local defaultRosterScope = inRaid and "RAID" or (groupCount > 0 and "PARTY" or "GUILD")
      self.syncRosterScope = self.syncRosterScope or defaultRosterScope
      local rosterScopeLabels = { GUILD = "Guild", PARTY = "Party", RAID = "Raid" }
      local pageSize = tonumber(self.syncRosterPageSize) or 20
      if pageSize ~= 10 and pageSize ~= 20 and pageSize ~= 30 and pageSize ~= 50 then pageSize = 20 end
      self.syncRosterPageSize = pageSize
      local query = string.lower(trimText(self.syncRosterQuery or ""))
      local projection = Dibs.OfficerUI.BuildSynchronizationProjection(self.syncRosterScope, {
        page = self.syncRosterPage, pageSize = pageSize, query = query,
        db = type(routeContext) == "table" and routeContext.db or nil,
      })
      local pagination = projection.pagination or { page = 1, pageSize = pageSize, totalMatches = #projection.peers, totalPages = 1 }
      local rosterScope = rosterScopeLabels[self.syncRosterScope] or "Guild"
      Dibs.AceGUI.AddHeading(shell, pageHeader, "Guild synchronization", helpText.UI_HELP_SYNC_STATUS)
      local rosterControls = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
      self.syncRosterSelector = Dibs.AceGUI.AddDropdown(shell, rosterControls, "Roster view", {
        GUILD = "Guild", PARTY = "Party", RAID = "Raid",
      }, function(value)
        self.syncRosterSearchGeneration = (self.syncRosterSearchGeneration or 0) + 1
        self.syncRosterScope = value
        self.syncRosterPage = 1
        self:Refresh()
      end, 180)
      Dibs.AceGUI.SetValue(self.syncRosterSelector, self.syncRosterScope)
      Dibs.AceGUI.AddLabel(shell, pageHeader, "Search matches character names and rank names. Roster details are prepared only for the visible page; synchronization remains guild-scoped.", true)
      local searchControls = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
      self.syncRosterSearch = Dibs.AceGUI.AddEditBox(shell, searchControls, "Search member", function(value)
        self.syncRosterQuery = value or ""
        self.syncRosterPage = 1
        self.syncRosterSearchGeneration = (self.syncRosterSearchGeneration or 0) + 1
        local generation = self.syncRosterSearchGeneration
        local refreshSearch = function()
          if self.activeTab ~= "sync" or generation ~= self.syncRosterSearchGeneration then return end
          self.syncRosterRestoreFocus = true
          self:Refresh()
        end
        if Dibs.Ace3 and Dibs.Ace3.ScheduleTimer then
          Dibs.Ace3.ScheduleTimer(refreshSearch, 0.2)
        else
          refreshSearch()
        end
      end, 240)
      routeFns.setControlText(self.syncRosterSearch, self.syncRosterQuery or "")
      if self.syncRosterRestoreFocus then
        self.syncRosterRestoreFocus = nil
        focusControlAtEnd(self.syncRosterSearch)
      end
      Dibs.AceGUI.AddButton(shell, searchControls, "Clear", function()
        self.syncRosterSearchGeneration = (self.syncRosterSearchGeneration or 0) + 1
        self.syncRosterRestoreFocus = nil
        self.syncRosterQuery, self.syncRosterPage = "", 1
        self:Refresh()
      end, 60)
      local syncSummary = Dibs.AceGUI.AddLabel(shell, pageHeader,
        "Transport: " .. tostring(projection.state.state or "unknown") ..
        " | Protocol: " .. tostring(projection.protocolState) ..
        " | Policy: " .. tostring(projection.policy) ..
        " | Season catalog revision: " .. tostring(projection.seasonCatalogRevision) ..
        " | Pending award proposals: " .. tostring(projection.pendingAwardProposals) ..
        "\nLocal baseline: " .. tostring(projection.localBaselineStatus or "Unknown") ..
        "\nRoster view: " .. rosterScope .. " (" .. tostring(projection.peerCount) .. " matching members)", true)
      Dibs.AceGUI.AddTooltip(syncSummary, "Synchronization status", helpText.UI_HELP_SYNC_STATUS)
      if projection.state.state == "SYNC_BEHIND" then
        Dibs.Midnight.AddStatusBadge(shell, pageHeader, "warning",
          helpText.SYNC_LOCAL_BEHIND_LABEL or "This client is behind")
        Dibs.AceGUI.AddLabel(shell, pageHeader,
          helpText.SYNC_LOCAL_BEHIND_ACTION
            or "Keep an up-to-date Officer client online, then retry synchronization.", true)
        local reasonLines = {}
        for _, row in ipairs(projection.state.reasons or {}) do
          reasonLines[#reasonLines + 1] = "- " .. tostring(row.description) .. " (" .. tostring(row.code) .. ")"
        end
        if #reasonLines > 0 then
          Dibs.AceGUI.AddLabel(shell, pageHeader, (helpText.SYNC_BEHIND_REASONS_LABEL or "Why this client is behind:")
            .. "\n" .. table.concat(reasonLines, "\n"), true)
        end
        local fixControls = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
        local fixButton = Dibs.AceGUI.AddButton(shell, fixControls, helpText.SYNC_FIX_AUTO_BUTTON or "Fix synchronization", function()
          local result = Dibs.OfficerUI.FixSynchronization("AUTO")
          self.syncFixStatus = result.message
          self:Refresh()
        end, 170)
        Dibs.AceGUI.AddTooltip(fixButton, helpText.SYNC_FIX_LABEL or "Fix synchronization", helpText.UI_HELP_SYNC_FIX)
        local verifyButton = Dibs.AceGUI.AddButton(shell, fixControls, helpText.SYNC_FIX_VERIFY_BUTTON or "Verify again", function()
          local result = Dibs.OfficerUI.FixSynchronization("VERIFY")
          self.syncFixStatus = result.message
          self:Refresh()
        end, 130)
        Dibs.AceGUI.AddTooltip(verifyButton, helpText.SYNC_FIX_VERIFY_BUTTON or "Verify again", helpText.UI_HELP_SYNC_FIX_VERIFY)
        local localGuildRole = Dibs.Permissions and Dibs.Permissions.GetGuildRole and Dibs.Permissions.GetGuildRole(nil) or "player"
        if localGuildRole == "gm" or localGuildRole == "officer" then
          local forceButton = Dibs.AceGUI.AddButton(shell, fixControls, helpText.SYNC_FIX_FORCE_BUTTON or "Force clear...", function()
            openReasonConfirmation({
              title = "Dibs | " .. (helpText.SYNC_FIX_FORCE_TITLE or "Force-clear synchronization state"),
              width = 520, height = 440, positionId = "DibsSyncForceClear",
              heading = helpText.SYNC_FIX_FORCE_TITLE or "Force-clear synchronization state",
              help = helpText.UI_HELP_SYNC_FIX_FORCE,
              summary = { { helpText.SYNC_FIX_REASONS_SUMMARY or "Recorded reasons", formatSyncReasonCodes((function()
                local codes = {}
                for _, row in ipairs(projection.state.reasons or {}) do codes[#codes + 1] = row.code end
                return codes
              end)()) } },
              notice = helpText.SYNC_FIX_FORCE_NOTICE
                or "Only the local behind flag is cleared. No ledger or Dibs data is changed. Peers will mark this client behind again if data is still missing.",
              defaultReason = "SYNC_STATE_STUCK",
              reasons = {
                SYNC_STATE_STUCK = helpText.SYNC_FIX_FORCE_REASON_STUCK or "Synchronization state is stuck",
                OTHER = "Other",
              },
              confirmLabel = helpText.SYNC_FIX_FORCE_CONFIRM or "Force clear",
              onConfirm = function(reason)
                local result = Dibs.OfficerUI.FixSynchronization("FORCE", reason)
                if not result.ok then return false, result.message end
                self.syncFixStatus = result.message
                return true
              end,
            })
          end, 130)
          Dibs.AceGUI.AddTooltip(forceButton, helpText.SYNC_FIX_FORCE_BUTTON or "Force clear...", helpText.UI_HELP_SYNC_FIX_FORCE)
        end
      end
      if self.syncFixStatus then
        Dibs.AceGUI.AddLabel(shell, pageHeader, self.syncFixStatus, true)
      end
      local localSyncRole = Dibs.Permissions and Dibs.Permissions.GetGuildRole and Dibs.Permissions.GetGuildRole(nil) or "player"
      if localSyncRole == "gm" or localSyncRole == "officer" then
        local peerControls = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
        local peerTarget = Dibs.AceGUI.AddEditBox(shell, peerControls, helpText.SYNC_PEER_TARGET_LABEL or "Peer character", function(value)
          self.syncPeerTarget = trimText(value or "")
        end, 200)
        routeFns.setControlText(peerTarget, self.syncPeerTarget or "")
        local probeButton = Dibs.AceGUI.AddButton(shell, peerControls, helpText.SYNC_PEER_PROBE_BUTTON or "Probe peer", function()
          local target = self.syncPeerTarget or ""
          local sent, reasonCode = false, "SYNC_UNAVAILABLE"
          if Dibs.Sync and Dibs.Sync.ProbePeer then sent, reasonCode = Dibs.Sync.ProbePeer(target) end
          self.syncFixStatus = sent and string.format(helpText.SYNC_PEER_PROBE_SENT or "Sync probe sent to %s. Use Show report after the reply.", target)
            or ((helpText.SYNC_PEER_ACTION_FAILED or "Peer action failed: ") .. tostring(reasonCode))
          self:Refresh()
        end, 110)
        Dibs.AceGUI.AddTooltip(probeButton, helpText.SYNC_PEER_PROBE_BUTTON or "Probe peer", helpText.UI_HELP_SYNC_PEER_PROBE)
        Dibs.AceGUI.AddButton(shell, peerControls, helpText.SYNC_PEER_REPORT_BUTTON or "Show report", function()
          local probe = Dibs.Sync and Dibs.Sync.GetPeerSyncProbe and Dibs.Sync.GetPeerSyncProbe(self.syncPeerTarget or "")
          self.syncFixStatus = Dibs.Sync and Dibs.Sync.FormatSyncProbeReport and Dibs.Sync.FormatSyncProbeReport(probe)
            or "Synchronization probe unavailable."
          self:Refresh()
        end, 110)
        local repairControls = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
        local repairButton = Dibs.AceGUI.AddButton(shell, repairControls, helpText.SYNC_PEER_REPAIR_BUTTON or "Repair peer", function()
          local target = self.syncPeerTarget or ""
          local sent, reasonCode = false, "SYNC_UNAVAILABLE"
          if Dibs.Sync and Dibs.Sync.RepairPeer then sent, reasonCode = Dibs.Sync.RepairPeer(target) end
          self.syncFixStatus = sent and string.format(helpText.SYNC_PEER_REPAIR_SENT or "Recovery requested for %s. Wait for its reply, then probe again to check progress.", target)
            or ((helpText.SYNC_PEER_ACTION_FAILED or "Peer action failed: ") .. tostring(reasonCode))
          self:Refresh()
        end, 110)
        Dibs.AceGUI.AddTooltip(repairButton, helpText.SYNC_PEER_REPAIR_BUTTON or "Repair peer", helpText.UI_HELP_SYNC_PEER_REPAIR)
        local guildRepair = Dibs.AceGUI.AddButton(shell, repairControls, helpText.SYNC_GUILD_REPAIR_BUTTON or "Resynchronize guild", function()
          local sent, reasonCode = false, "SYNC_UNAVAILABLE"
          if Dibs.Sync and Dibs.Sync.RepairGuild then sent, reasonCode = Dibs.Sync.RepairGuild() end
          self.syncFixStatus = sent and (helpText.SYNC_GUILD_REPAIR_SENT
            or "Recovery requested from online guild members. Replies confirm startup, not completion. Probe a member to check progress.")
            or ((helpText.SYNC_PEER_ACTION_FAILED or "Peer action failed: ") .. tostring(reasonCode))
          self:Refresh()
        end, 180)
        Dibs.AceGUI.AddTooltip(guildRepair, helpText.SYNC_GUILD_REPAIR_BUTTON or "Resynchronize guild", helpText.UI_HELP_SYNC_GUILD_REPAIR)
      end
      Dibs.AceGUI.AddLabel(shell, pageHeader, "Synchronized: Pre-Dibs requests, guild policy, season catalog, vault acquisition summaries, and ledger digests when V2 enforcement is active. Live loot candidates, votes, responses, and item transfers are never synchronized.", true)
      local announceLabel = projection.state.state == "SYNC_BEHIND"
        and (helpText.SYNC_RETRY_BUTTON or "Retry synchronization")
        or (helpText.SYNC_ANNOUNCE_BUTTON or "Announce presence")
      local announce = Dibs.AceGUI.AddButton(shell, rosterControls, announceLabel, function()
        local catalog = Dibs.Seasons and Dibs.Seasons.GetCatalogState and Dibs.Seasons.GetCatalogState() or {}
        if tonumber(catalog.catalogRevision) == 0 and Dibs.Seasons and Dibs.Seasons.PublishCatalog then
          Dibs.Seasons.PublishCatalog(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil, "SYNC_BOOTSTRAP")
        end
        if Dibs.Sync and Dibs.Sync.OnLifecycle then
          Dibs.Sync.OnLifecycle("OFFICER_SYNC_PAGE")
        elseif Dibs.Sync and Dibs.Sync.Send then
          Dibs.Sync.Send({ type = "HELLO", protocolState = Dibs.Sync.GetProtocolState and Dibs.Sync.GetProtocolState() or "LEGACY_LOCAL", lifecycle = "OFFICER_SYNC_PAGE" }, "GUILD")
        end
        self:Refresh()
      end, 130)
      Dibs.AceGUI.AddTooltip(announce, "Announce presence", helpText.UI_HELP_ANNOUNCE_PRESENCE)
      if not (Dibs.Governance and Dibs.Governance.IsV2Enforced and Dibs.Governance.IsV2Enforced()) then
        Dibs.AceGUI.AddLabel(shell, pageHeader, "Guild Ledger: Not enabled. Use Guild Ledgers to activate DIBS for this guild.", true)
        Dibs.AceGUI.AddButton(shell, pageHeader, helpText.SETUP_ASSISTANT_ACTION_GUILD_CONFIGURATION or "Open Guild Ledgers", function()
          self:ActivateRoute("installation")
        end, 150)
      end
      local rows = {}
      for _, peer in ipairs(projection.peers) do
        local presentation = peer.presentation or Dibs.OfficerUI.GetSynchronizationPeerPresentation(peer)
        rows[#rows + 1] = {
          peer.playerName,
          peer.online and "Online" or "Offline",
          tostring(peer.addonStatus or "Unknown") .. (peer.addonVersion and peer.addonVersion ~= "unknown" and (" " .. peer.addonVersion) or ""),
          peer.compatibility,
          presentation.label,
          peer.baselineStatus or "Unknown",
          presentation.nextAction,
          peer.lastSeenAt > 0 and date("%Y-%m-%d %H:%M", peer.lastSeenAt) or "Never",
          peerData = peer,
        }
      end
      self.syncRosterPage = pagination.page
      local metrics = Dibs.AceGUI.GetLayoutMetrics()
      self.syncRosterPagination = Dibs.AceGUI.AddPaginationFooter(shell, tablePage, {
        pageSize = pageSize,
        onPrevious = function()
          self.syncRosterPage = math.max(1, self.syncRosterPage - 1)
          self:Refresh()
        end,
        onNext = function()
          self.syncRosterPage = math.min(pagination.totalPages, self.syncRosterPage + 1)
          self:Refresh()
        end,
        pageSizes = { ["10"] = "10", ["20"] = "20", ["30"] = "30", ["50"] = "50" },
        onPageSizeChanged = function(value)
          local nextSize = tonumber(value)
          if nextSize == 10 or nextSize == 20 or nextSize == 30 or nextSize == 50 then
            self.syncRosterPageSize, self.syncRosterPage = nextSize, 1
            self:Refresh()
          end
        end,
      })
      self.syncRosterPagination.UpdateState(pagination.page, pagination.totalMatches, pageSize)
      local emptyText
      if #rows == 0 then
        if query ~= "" then
          emptyText = "No synchronization peers match this search."
        elseif self.syncRosterScope == "PARTY" then
          emptyText = "No Party roster is active."
        elseif self.syncRosterScope == "RAID" then
          emptyText = "No Raid roster is active."
        else
          emptyText = "No Guild roster is available."
        end
      end
      Dibs.AceGUI.AddTable(shell, tablePage.scroll, {
        { title = "Player", width = 180, minWidth = 130, weight = 3, align = "LEFT", wrap = true, tooltip = helpText.UI_HELP_SYNC_PEER },
        { title = "Online", width = 68, minWidth = 68, fixed = true, align = "LEFT", tooltip = helpText.UI_HELP_SYNC_ONLINE },
        { title = "Addon", width = 120, minWidth = 96, weight = 2, align = "LEFT", wrap = true, tooltip = "Detected status and addon version." },
        { title = "Compatibility", width = 120, minWidth = 100, weight = 2, align = "LEFT", wrap = true, tooltip = helpText.UI_HELP_SYNC_COMPATIBILITY },
        { title = "Status", width = 155, minWidth = 120, weight = 3, align = "LEFT", wrap = true, tooltip = helpText.UI_HELP_SYNC_PEER },
        { title = "Baseline", width = 95, minWidth = 80, weight = 1, align = "LEFT", wrap = true, tooltip = helpText.UI_HELP_EXISTING_DIBS_DATA },
        { title = "Next action", width = 220, minWidth = 160, weight = 4, align = "LEFT", wrap = true, tooltip = "The safest next step for this character." },
        { title = "Last response", width = 145, minWidth = 130, weight = 2, align = "LEFT", wrap = true, tooltip = helpText.UI_HELP_SYNC_LAST_RESPONSE },
      }, rows, nil, nil, {
        noScrolling = true, fluidColumns = true, headerParent = tablePage.columnHeader,
        widthHint = getOfficerContentWidth(frame, shell),
        horizontalPadding = metrics.tableHorizontalPadding,
        scrollbarReserve = metrics.tableScrollbarReserve, columnGap = metrics.tableColumnGap,
        rowHeight = math.max(metrics.rowHeight, metrics.buttonHeight + 8, 36), emptyText = emptyText,
        disableContextMenu = true,
        cellTooltip = function(row, index)
          if (index == 5 or index == 7) and row.peerData then
            local peer = row.peerData
            return string.format("Catalog %d | Policy %d | Governance %d | Requests %d | Vault %d | Ledger %d",
              tonumber(peer.seasonCatalogRevision) or 0, tonumber(peer.policyRevision) or 0,
              tonumber(peer.governanceRevision) or 0, tonumber(peer.predibRevision) or 0,
              tonumber(peer.vaultRevision) or 0, tonumber(peer.ledgerRevision) or 0)
          end
          return nil
        end,
      })
      Dibs.AceGUI.SetValue(self.syncRosterPagination.pageSize, tostring(pageSize))
      tablePage.UpdateViewportHeight()
      return
    end

    if self.activeTab == "setup" or self.activeTab == "guildSetup" then
      local setupText = Dibs.L or {}
      local guildScope = self.activeTab == "guildSetup"
      local report = Dibs.SetupAssistant and Dibs.SetupAssistant.Evaluate
        and Dibs.SetupAssistant.Evaluate({ scope = guildScope and "guild" or "raid", db = routeDB }) or {
        status = "UNAVAILABLE", checks = {}, blockingCount = 0,
      }
      if guildScope then
        Dibs.AceGUI.AddHeader(shell, tabs, setupText.GUILD_SETUP_CHECKS_TITLE or "Guild Setup Checks",
          setupText.GUILD_SETUP_CHECKS_INTRO or "Verify the one-time guild configuration and synchronization. Use Raid Readiness before each raid.")
      else
        Dibs.AceGUI.AddHeader(shell, tabs, setupText.SETUP_ASSISTANT_TITLE or "Raid Readiness",
          setupText.SETUP_ASSISTANT_INTRO or "Assess whether DIBS is ready for this raid.")
      end
      local sections = {
        { id = "core", labelKey = "SETUP_ASSISTANT_SECTION_CORE" },
        { id = "raid", labelKey = "SETUP_ASSISTANT_SECTION_RAID" },
        { id = "rclootcouncil", labelKey = "SETUP_ASSISTANT_SECTION_RC" },
        { id = "loot", labelKey = "SETUP_ASSISTANT_SECTION_LOOT" },
        { id = "sync", labelKey = "SETUP_ASSISTANT_SECTION_SYNC" },
      }
      local sectionChecks, sectionReadyCounts, attentionChecks = {}, {}, {}
      for _, section in ipairs(sections) do
        sectionChecks[section.id], sectionReadyCounts[section.id] = {}, { ready = 0, total = 0 }
      end
      local readyCount, attentionCount, checkCount = 0, 0, 0
      local statePresentation = {
        ready = { marker = "[OK]", tone = "success", labelKey = "SETUP_ASSISTANT_STATE_READY" },
        blocked = { marker = "[X]", tone = "danger", labelKey = "SETUP_ASSISTANT_STATE_BLOCKED" },
        degraded = { marker = "[!]", tone = "warning", labelKey = "SETUP_ASSISTANT_STATE_WARNING" },
        unavailable = { marker = "[ ]", tone = "info", labelKey = "SETUP_ASSISTANT_STATE_UNAVAILABLE" },
        skipped = { marker = "[i]", tone = "info", labelKey = "SETUP_ASSISTANT_STATE_SKIPPED" },
      }
      local function addSetupStatus(parent, state, fullWidth)
        local presentation = statePresentation[state] or {
          marker = "[?]", tone = "normal", labelKey = "SETUP_ASSISTANT_STATE_UNKNOWN",
        }
        local label = setupText[presentation.labelKey] or "Unknown"
        local badge = Dibs.AceGUI.AddLabel(shell, parent, presentation.marker .. " " .. label, fullWidth)
        if badge then
          badge.dibsMidnightStatus = presentation.tone
          if Dibs.AceGUI.AddTooltip then Dibs.AceGUI.AddTooltip(badge, label, label) end
        end
        return badge
      end
      local function priority(item)
        if item.state == "blocked" then return 1 end
        if item.state == "degraded" then return 2 end
        if item.state == "unavailable" then return 3 end
        if item.state == "ready" then return 4 end
        if item.state == "skipped" then return 5 end
        return 6
      end
      for index, item in ipairs(report.checks or {}) do
        local presentation = Dibs.SetupAssistant.GetCheckPresentation(item.id)
        local group = sectionChecks[presentation.section] and presentation.section or "core"
        if item.state ~= "skipped" then
          checkCount = checkCount + 1
          sectionReadyCounts[group].total = sectionReadyCounts[group].total + 1
          if item.state == "ready" then
            readyCount = readyCount + 1
            sectionReadyCounts[group].ready = sectionReadyCounts[group].ready + 1
          else
            attentionCount = attentionCount + 1
          end
        end
        local entry = { item = item, presentation = presentation, index = index }
        sectionChecks[group][#sectionChecks[group] + 1] = entry
        if item.state ~= "ready" and item.state ~= "skipped" then attentionChecks[#attentionChecks + 1] = entry end
      end
      table.sort(attentionChecks, function(first, second)
        local firstPriority, secondPriority = priority(first.item), priority(second.item)
        if firstPriority == secondPriority then return first.index < second.index end
        return firstPriority < secondPriority
      end)

      local overallState = report.status == "READY_FOR_RAID" and "ready"
        or (report.status == "NEEDS_ATTENTION" and "degraded"
          or (report.status == "UNAVAILABLE" and "unavailable" or "unknown"))
      local summary = Dibs.AceGUI.AddSection(shell, tabs, setupText.SETUP_ASSISTANT_SUMMARY or "At a glance")
      addSetupStatus(summary, overallState, true)
      Dibs.AceGUI.AddLabel(shell, summary, string.format(
        setupText.SETUP_ASSISTANT_ATTENTION_COUNT or "%d items need attention", attentionCount), true)
      Dibs.AceGUI.AddLabel(shell, summary, string.format(
        setupText.SETUP_ASSISTANT_READY_COUNT or "%d / %d checks ready", readyCount, checkCount), true)
      for _, item in ipairs(report.checks or {}) do
        if item.id == "guild_loot_rules" and item.statusCode then
          Dibs.AceGUI.AddLabel(shell, summary, string.format(
            setupText.SETUP_ASSISTANT_LOOT_AUTHORITY_STATUS or "Guild Loot Rules: %s", item.statusCode), true)
          break
        end
      end
      if not guildScope then
        for _, item in ipairs(report.checks or {}) do
          if item.id == "raid_context" and item.state == "unavailable" then
            Dibs.AceGUI.AddLabel(shell, summary,
              setupText.SETUP_ASSISTANT_OUTSIDE_RAID or "Outside a raid, some live checks are unavailable.", true)
            break
          end
        end
        Dibs.AceGUI.AddHeader(shell, summary,
          setupText.READINESS_ACTIONS or "Pre-raid checks",
          setupText.READINESS_ACTIONS_HELP or "Run the current check or open a bounded report.")
        local readinessStatus = Dibs.Readiness and Dibs.Readiness.GetStatusText
          and Dibs.Readiness.GetStatusText(true)
        if readinessStatus then Dibs.AceGUI.AddLabel(shell, summary, readinessStatus, true) end
        local readinessActions = Dibs.AceGUI.AddInlineGroup(shell, summary)
        Dibs.AceGUI.AddButton(shell, readinessActions,
          setupText.READINESS_RUN_CHECK or "Run readiness check", function()
            local result, reason
            if Dibs.Readiness and type(Dibs.Readiness.Run) == "function" then
              result, reason = Dibs.Readiness.Run()
            else
              reason = "UNAVAILABLE"
            end
            self:SetStatus(result and ("Readiness: " .. tostring(result.status))
              or ("Readiness unavailable: " .. tostring(reason or "unknown")))
            self:Refresh()
          end, 160)
        Dibs.AceGUI.AddButton(shell, readinessActions,
          setupText.READINESS_OPEN_SAFE_REPORT or "Open readiness report", function()
            local reportShell, report, reason
            if Dibs.Readiness and type(Dibs.Readiness.OpenReport) == "function" then
              reportShell, report, reason = Dibs.Readiness.OpenReport("safe")
            else
              reason = "UNAVAILABLE"
            end
            self:SetStatus(reportShell and "Safe readiness report opened."
              or (report and "Safe readiness report opened in chat fallback."
                or ("Report unavailable: " .. tostring(reason or "unknown"))))
            self:Refresh()
          end, 180)
      end

      if #attentionChecks > 0 then
        Dibs.AceGUI.AddHeader(shell, tabs, setupText.SETUP_ASSISTANT_NEEDS_ATTENTION_SECTION or "Needs attention")
        Dibs.AceGUI.AddLabel(shell, tabs, setupText.SETUP_HELP_HOVER, true)
        for _, entry in ipairs(attentionChecks) do
          local item, presentation = entry.item, entry.presentation
          local row = Dibs.AceGUI.AddInlineGroup(shell, tabs)
          local badge = addSetupStatus(row, item.state, false)
          local details = Dibs.AceGUI.Create(shell, "SimpleGroup", row)
          if details then
            if details.SetLayout then details:SetLayout("List") end
            if details.SetRelativeWidth then details:SetRelativeWidth(0.52) end
          end
          Dibs.AceGUI.AddLabel(shell, details or row,
            setupText[presentation.labelKey] or setupText.SETUP_ASSISTANT_CHECK_OTHER or "Additional check", true)
          local impact = item.impact and trimText(item.impact) or ""
          if impact ~= "" then Dibs.AceGUI.AddLabel(shell, details or row, impact, true) end
          local remediation = Dibs.SetupAssistant.GetGuidance(item.id, item.reasonCode, item.remediation)
          if remediation ~= "" and remediation ~= "No action required." then
            Dibs.AceGUI.AddLabel(shell, details or row,
              string.format(setupText.SETUP_ASSISTANT_NEXT_STEP or "Next: %s", remediation), true)
          end
          local actionText = setupText[presentation.actionKey] or setupText.SETUP_ASSISTANT_ACTION_REFRESH or "Refresh"
          local actionButton = Dibs.AceGUI.AddButton(shell, row, actionText, function()
            if presentation.route then self:ActivateRoute(presentation.route) else self:Refresh() end
          end, 170)
          local help = setupIssueHelp({
            explanation = item.impact, nextAction = remediation, reasonCode = item.reasonCode,
          })
          Dibs.AceGUI.AddTooltip(badge, setupText[presentation.labelKey], help)
          Dibs.AceGUI.AddTooltip(actionButton, actionText, help)
          if badge and badge.SetRelativeWidth then badge:SetRelativeWidth(0.20) end
          if actionButton then
            if actionButton.SetAutoWidth then actionButton:SetAutoWidth(false) end
            if actionButton.SetRelativeWidth then actionButton:SetRelativeWidth(0.28) end
          end
        end
      end

      local readySection = Dibs.AceGUI.AddSection(shell, tabs,
        setupText.SETUP_ASSISTANT_READY_SECTION or "Ready")
      local hasReadySummary = false
      for _, section in ipairs(sections) do
        local counts = sectionReadyCounts[section.id]
        if counts.ready > 0 then
          hasReadySummary = true
          local row = Dibs.AceGUI.AddInlineGroup(shell, readySection)
          local readyBadge = addSetupStatus(row, "ready", false)
          local label = Dibs.AceGUI.AddLabel(shell, row, setupText[section.labelKey] or section.id, false)
          local countLabel = Dibs.AceGUI.AddLabel(shell, row, string.format(
            setupText.SETUP_ASSISTANT_GROUP_READY_COUNT or "%d / %d checks ready",
            counts.ready, counts.total), false)
          if readyBadge and readyBadge.SetRelativeWidth then readyBadge:SetRelativeWidth(0.18) end
          if label and label.SetRelativeWidth then label:SetRelativeWidth(0.42) end
          if countLabel and countLabel.SetRelativeWidth then countLabel:SetRelativeWidth(0.40) end
          if self.setupShowAllChecks == true then
            for _, entry in ipairs(sectionChecks[section.id]) do
              if entry.item.state == "ready" and not (entry.item.id == "loot_types" and entry.item.scopeLabel) then
                local detailRow = Dibs.AceGUI.AddInlineGroup(shell, readySection)
                addSetupStatus(detailRow, "ready", false)
                Dibs.AceGUI.AddLabel(shell, detailRow,
                  setupText[entry.presentation.labelKey] or setupText.SETUP_ASSISTANT_CHECK_OTHER or "Additional check", false)
              end
            end
          end
          if section.id == "loot" then
            for _, entry in ipairs(sectionChecks[section.id]) do
              if entry.item.id == "loot_types" and entry.item.state == "ready" and entry.item.scopeLabel then
                local scopeRow = Dibs.AceGUI.AddInlineGroup(shell, readySection)
                addSetupStatus(scopeRow, "ready", false)
                Dibs.AceGUI.AddLabel(shell, scopeRow,
                  setupText[entry.presentation.labelKey] or setupText.SETUP_ASSISTANT_CHECK_LOOT or "Loot rules", false)
                Dibs.AceGUI.AddLabel(shell, scopeRow, entry.item.scopeLabel, false)
                Dibs.AceGUI.AddLabel(shell, readySection, entry.item.scopeExplanation or "", true)
              end
            end
          end
        end
      end
      if not hasReadySummary then
        Dibs.AceGUI.AddLabel(shell, readySection,
          setupText.SETUP_ASSISTANT_NO_READY_CHECKS or "No checks are ready yet.", true)
      end
      Dibs.AceGUI.AddButton(shell, readySection, self.setupShowAllChecks
        and (setupText.SETUP_ASSISTANT_HIDE_COMPLETED or "Hide completed checks")
        or (setupText.SETUP_ASSISTANT_SHOW_ALL_CHECKS or "Show all checks"), function()
        self.setupShowAllChecks = not self.setupShowAllChecks
        self:Refresh()
      end, 170)

      local tools = Dibs.AceGUI.AddSection(shell, tabs, setupText.SETUP_ASSISTANT_TOOLS or "Tools")
      local utilityRow = Dibs.AceGUI.AddInlineGroup(shell, tools)
      local refreshButton = Dibs.AceGUI.AddButton(shell, utilityRow,
        setupText.SETUP_ASSISTANT_REFRESH or "Refresh readiness", function()
          self:Refresh()
        end, 150)
      local dryRunButton = Dibs.AceGUI.AddButton(shell, utilityRow,
        setupText.SETUP_ASSISTANT_DRY_RUN or "Run local dry-run", function()
          local result, reason
          if Dibs.SetupAssistant and Dibs.SetupAssistant.RunDryRun then
            result, reason = Dibs.SetupAssistant.RunDryRun({
              item = 275658,
              winner = Dibs.GetPlayerName and Dibs.GetPlayerName() or "",
              response = "DIB",
              status = "finalized",
              sessionIdentity = "setup-assistant-ui",
            }, { allowPlayer = true })
          end
          self:SetStatus(result and string.format(setupText.SETUP_ASSISTANT_DRY_RUN_RESULT or "Local dry-run: %s", tostring(result.outcome))
            or string.format(setupText.SETUP_ASSISTANT_DRY_RUN_UNAVAILABLE or "Dry-run unavailable: %s", tostring(reason)))
          self:Refresh()
        end, 150)
      local technicalButton = Dibs.AceGUI.AddButton(shell, utilityRow,
        self.setupShowTechnicalDetails and (setupText.SETUP_ASSISTANT_HIDE_TECHNICAL or "Hide technical details")
          or (setupText.SETUP_ASSISTANT_SHOW_TECHNICAL or "Technical details"), function()
          self.setupShowTechnicalDetails = not self.setupShowTechnicalDetails
          self:Refresh()
        end, 190)
      for _, button in ipairs({ refreshButton, dryRunButton, technicalButton }) do
        if button then
          if button.SetAutoWidth then button:SetAutoWidth(false) end
          if button.SetRelativeWidth then button:SetRelativeWidth(0.33) end
        end
      end
      if technicalButton then
        Dibs.AceGUI.AddTooltip(technicalButton, setupText.SETUP_ASSISTANT_SHOW_TECHNICAL or "Technical details",
          setupText.SETUP_ASSISTANT_TECHNICAL_HELP)
      end
      if self.setupShowTechnicalDetails then
        Dibs.AceGUI.AddHeader(shell, tools, setupText.SETUP_ASSISTANT_TECHNICAL_TITLE or "Technical details",
          setupText.SETUP_ASSISTANT_TECHNICAL_HELP)
        for _, item in ipairs(report.checks or {}) do
          local required = item.required == true and (setupText.SETUP_ASSISTANT_REQUIRED_YES or "Yes")
            or (setupText.SETUP_ASSISTANT_REQUIRED_NO or "No")
          Dibs.AceGUI.AddLabel(shell, tools, string.format(
            setupText.SETUP_ASSISTANT_TECHNICAL_SUMMARY or "%s | State: %s | Required: %s | Reason: %s | Source: %s",
            tostring(item.id), tostring(item.state), required, tostring(item.reasonCode or item.statusCode or "none"), tostring(item.source or "unknown")), true)
          if item.impact then Dibs.AceGUI.AddLabel(shell, tools, string.format(
            setupText.SETUP_ASSISTANT_TECHNICAL_IMPACT or "Impact: %s", tostring(item.impact)), true) end
          if item.remediation then Dibs.AceGUI.AddLabel(shell, tools, string.format(
            setupText.SETUP_ASSISTANT_TECHNICAL_REMEDIATION or "Remediation: %s", tostring(item.remediation)), true) end
        end
      end
      if report.dryRun then
        Dibs.AceGUI.AddLabel(shell, tools, string.format(setupText.SETUP_ASSISTANT_LAST_DRY_RUN or "Last local dry-run: %s (%s)",
          tostring(report.dryRun.outcome or "unknown"), tostring(setupText.SETUP_ASSISTANT_NO_LIVE_CHANGES or "no live changes")), true)
      end
      return
    end

    if self.activeTab == "modules" then
      local policy = Dibs.OperationalPolicy
          local policyReadStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
          local registry = Dibs.FeatureRegistry
          local coreDefinitions = policy and policy.GetCoreModuleDefinitions and policy.GetCoreModuleDefinitions() or {}
          local definitions = policy and policy.GetModuleDefinitions and policy.GetModuleDefinitions() or {}
          local canonicalModules = policy and policy.GetModuleValues and policy.GetModuleValues(routeDB) or {}
          local effectiveStates = registry and registry.GetEffectiveStates
            and registry.GetEffectiveStates(canonicalModules, coreDefinitions, definitions) or {}
          local copyModules = function(value)
            return Dibs.DeepCopy and Dibs.DeepCopy(value or {}) or value or {}
          end
          if not self.moduleAuthoritativeModules then self.moduleAuthoritativeModules = copyModules(canonicalModules) end
          if not self.moduleDraft then self.moduleDraft = copyModules(self.moduleAuthoritativeModules) end
          local draft = self.moduleDraft
          local authoritativeModules = self.moduleAuthoritativeModules
          for _, definition in ipairs(definitions) do
            if draft[definition.key] == nil then draft[definition.key] = canonicalModules[definition.key] == true end
          end
          local dirty = false
          for _, definition in ipairs(definitions) do
            if draft[definition.key] ~= authoritativeModules[definition.key] then dirty = true; break end
          end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-policy-snapshot", policyReadStartedAt)
          end
          local authorizationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
          local moduleDiagnostics = policy and policy.GetModuleManagementDiagnostics and policy.GetModuleManagementDiagnostics(nil, routeDB) or {
            canManageModules = false, blockingReason = "POLICY_UNAVAILABLE", blockingMessage = "Module management unavailable.",
          }
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-authorization", authorizationStartedAt)
          end
          local canWrite = moduleDiagnostics.canManageModules == true
          if dirty then
            moduleUiDebug("MODULE_UI_DIRTY dirty=true")
          end
          -- Diagnostics already read the canonical governance state while
          -- checking module authority. Reuse that result for the heading.
          local governanceReady = moduleDiagnostics.governanceInitialized == true
          local modulesViewStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
          local modulesGovernanceUiStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
          local modulesGovernanceHeadingStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
          Dibs.AceGUI.AddHeading(shell, tabs, "Module Policy", "GM authority: " .. (canWrite and "Ready" or "Read-only")
            .. " | Governance: " .. (governanceReady and "Adopted" or "Not adopted"))
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-governance-heading", modulesGovernanceHeadingStartedAt)
          end
          local modulesGovernanceStatusStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
      if not governanceReady then
        Dibs.AceGUI.AddLabel(shell, tabs, "Module management unavailable", true)
        Dibs.AceGUI.AddLabel(shell, tabs, "Guild governance must be initialized first.", true)
        local canInitialize = Dibs.Governance and Dibs.Governance.CanAdoptInitial and Dibs.Governance.CanAdoptInitial(nil) == true
        if canInitialize then
          Dibs.AceGUI.AddLabel(shell, tabs, "Only the verified Guild Master can initialize module governance.", true)
          if self.governanceBootstrapPending then
            Dibs.AceGUI.AddHeader(shell, tabs, "Initialize Guild Governance", "Review this canonical guild bootstrap before confirming.")
            local guildName = type(GetGuildInfo) == "function" and GetGuildInfo("player") or "Unavailable"
            Dibs.AceGUI.AddLabel(shell, tabs, "Guild\n" .. tostring(guildName or "Unavailable")
              .. "\n\nGuild Master\n" .. tostring(Dibs.GetPlayerName and Dibs.GetPlayerName() or "Unavailable")
              .. "\n\nThis will initialize canonical Dibs governance for this guild.\nIt does not delete or modify existing Dibs history.", true)
            Dibs.AceGUI.AddButton(shell, tabs, "Cancel", function()
              self.governanceBootstrapPending = nil
              self:Refresh()
            end, 90)
            Dibs.AceGUI.AddButton(shell, tabs, "Initialize", function()
              local authorized, authorizationReason = Dibs.Governance.CanAdoptInitial(nil)
              if not authorized then
                self.governanceBootstrapError = authorizationReason or "GUILD_MASTER_REQUIRED"
                self.governanceBootstrapPending = nil
                self:Refresh()
                return
              end
              local ok, reason = Dibs.Governance.AdoptInitial(nil, {
                reason = "MODULE_MANAGEMENT_BOOTSTRAP",
                officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
                policyWriterRule = { kind = "GOVERNANCE_ONLY" },
              })
              if not ok then
                self.governanceBootstrapError = reason or "GOVERNANCE_BOOTSTRAP_FAILED"
              else
                self.governanceBootstrapError = nil
              end
              self.governanceBootstrapPending = nil
              self:Refresh()
            end, 100)
          else
            Dibs.AceGUI.AddButton(shell, tabs, "Initialize Guild Governance", function()
              self.governanceBootstrapPending = true
              self.governanceBootstrapError = nil
              self:Refresh()
            end, 210)
          end
        else
          Dibs.AceGUI.AddLabel(shell, tabs, "Only the Guild Master can initialize it.", true)
        end
        if self.governanceBootstrapError then
          Dibs.AceGUI.AddLabel(shell, tabs, "Initialization failed: " .. tostring(self.governanceBootstrapError), true)
        end
      elseif not canWrite then
        Dibs.AceGUI.AddLabel(shell, tabs, "Module management unavailable", true)
        Dibs.AceGUI.AddLabel(shell, tabs, moduleDiagnostics.blockingMessage or tostring(moduleDiagnostics.blockingReason or "Authorization could not be verified."), true)
      end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-governance-status-ui", modulesGovernanceStatusStartedAt)
          end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-governance-ui", modulesGovernanceUiStartedAt)
          end
          local featureCatalogStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
          -- Build complete feature list from FeatureRegistry for richer metadata
          local allFeatures = registry and registry.ListFeatures
            and registry.ListFeatures(coreDefinitions, definitions) or {}
          local featureByKey = {}
          for _, f in ipairs(allFeatures) do featureByKey[f.key] = f end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-feature-catalog", featureCatalogStartedAt)
          end
          -- Core Services section
          local coreFeaturesStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
          local coreSection = Dibs.AceGUI.AddSection(shell, tabs, "Core Services", "These services are always enabled and cannot be changed.")
          for _, definition in ipairs(coreDefinitions) do
            local f = featureByKey[definition.key]
            local desc = f and f.description and f.description ~= "" and (" - " .. f.description) or ""
            local dep = f and f.requires and (" [Requires: " .. f.requires .. "]") or ""
            Dibs.AceGUI.AddLabel(shell, coreSection, definition.label .. " - LOCKED (Always enabled)" .. desc .. dep, true)
          end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-core-features-ui", coreFeaturesStartedAt)
          end
          -- Optional Features section with full metadata and working controls
          local optionalFeaturesStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
          local optionalSection = Dibs.AceGUI.AddSection(shell, tabs, "Optional Features", "Guild-wide activation is stored in the operational policy. Changes require GM authority and adopted governance.")
          self.moduleControls = {}
          for _, definition in ipairs(definitions) do
            local f = featureByKey[definition.key]
            local effectiveState = effectiveStates[definition.key]
            local isEnabled = draft[definition.key] == true
            local depBlocked = definition.requires and draft[definition.requires] ~= true
            local label = f and f.label or definition.label
            local desc = f and f.description and f.description ~= "" and f.description or ""
            local category = f and f.category or "optional"
            local defaultEnabled = f and f.defaultEnabled ~= false
            local scope = f and f.scope or "guild"
            local canDisable = f and f.canDisable == true
            local depText = definition.requires and ("Requires: " .. definition.requires) or ""
            local statusText = ""
            if effectiveState then
              if effectiveState.enabled then
                statusText = " | Effective: ENABLED"
              else
                statusText = " | Effective: DISABLED"
                if effectiveState.reasonCode then
                  statusText = statusText .. " (" .. tostring(effectiveState.reasonCode) .. ")"
                end
              end
            end
            local featureSection = Dibs.AceGUI.AddSection(shell, optionalSection,
              label .. " [" .. category .. "]", (desc ~= "" and desc .. " " or "") .. depText)
            Dibs.AceGUI.AddLabel(shell, featureSection,
              statusText ~= "" and statusText:sub(4) or "Not evaluated", true)
            local control = Dibs.AceGUI.AddCheckBox(shell, featureSection, "Enable for guild", isEnabled, function(value)
              if value == isEnabled then return end
              -- Validate dependency: if enabling and dependency is disabled, auto-enable dependency
              if value and definition.requires and draft[definition.requires] ~= true then
                draft[definition.requires] = true
              end
              -- If disabling, check if any dependents are still enabled
              if not value and registry and registry.GetDependents then
                local dependents = registry.GetDependents(definition.key)
                local blockedDependents = {}
                for _, depId in ipairs(dependents) do
                  if draft[depId] == true then
                    table.insert(blockedDependents, depId)
                  end
                end
                if #blockedDependents > 0 then
                  self:SetStatus("Cannot disable " .. label .. ": dependent features active - " .. table.concat(blockedDependents, ", "))
                  return
                end
              end
              -- Special case: disabling rclootcouncil also disables historicalReconciliation
              if definition.key == "rclootcouncil" and value ~= true and self.moduleDraft.historicalReconciliation ~= false then
                self.moduleDraft.historicalReconciliation = false
              end
              draft[definition.key] = value
              moduleUiDebug("MODULE_UI_CLICK module=" .. tostring(definition.key)
                .. " oldDraft=" .. tostring(isEnabled)
                .. " newDraft=" .. tostring(value)
                .. " canManageModules=" .. tostring(canWrite))
              self:Refresh()
            end)
            -- Disable control if: no write permission, dependency blocked
            self.moduleControls[definition.key] = control
            Dibs.AceGUI.SetDisabled(control, not canWrite or depBlocked)
            if depBlocked then
              Dibs.AceGUI.AddLabel(shell, featureSection,
                "Blocked: requires " .. tostring(definition.requires) .. " to be enabled first.", true)
            end
          end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-optional-features-ui", optionalFeaturesStartedAt)
          end
          local moduleActionsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
          local moduleActions = Dibs.AceGUI.AddInlineGroup(shell, optionalSection)
          if dirty then
            Dibs.AceGUI.AddLabel(shell, moduleActions, "Unsaved changes", true)
            Dibs.AceGUI.AddButton(shell, moduleActions, "Reset", function()
              self.moduleDraft = copyModules(self.moduleAuthoritativeModules)
              self:Refresh()
            end, 80)
          end
          if dirty then
            local save = Dibs.AceGUI.AddButton(shell, moduleActions, "Save changes", function()
              local authorized, authorizationReason = policy.CanChangeModules(nil)
              if not authorized then self:SetStatus("Unable to save module settings: " .. tostring(authorizationReason or "authorization required")); return end
              local ok, reason = policy.ChangeModules(self.moduleDraft, nil, "MODULE_ENABLEMENT")
              self:SetStatus(ok and "Module settings saved." or (reason == "MODULE_DEPENDENCY_RCLootCouncil" and "Historical Reconciliation requires RCLootCouncil." or "Unable to save module settings: " .. tostring(reason or "unknown error")))
              if ok then
                self.moduleAuthoritativeModules = copyModules(policy.GetModuleValues and policy.GetModuleValues() or self.moduleDraft)
                self.moduleDraft = copyModules(self.moduleAuthoritativeModules)
              end
              self:Refresh()
            end, 140)
            Dibs.AceGUI.SetDisabled(save, not canWrite)
          end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-actions-ui", moduleActionsStartedAt)
          end
          if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
            Dibs.UIRenderStats.Record("Officer data", "modules-view-build", modulesViewStartedAt)
          end
          return
        end

    -- Render the canonical Officer options directly from the shared
    -- AceConfig table.  This keeps Seasons, Rank Rules, Settings, Pre-Dibs,
    -- Announcements, Developer, RCLootCouncil and Debug in lockstep with the
    -- options visible in RCLootCouncil's own panel.
    local optionGroup
    local optionsTable
    if Dibs.RCOptions and Dibs.RCOptions.GetOptionsTable then
      optionsTable = Dibs.RCOptions.GetOptionsTable()
      local groups = optionsTable and optionsTable.args and optionsTable.args.dibsSettings and optionsTable.args.dibsSettings.args
      if groups then
        optionGroup = self.activeTab == "overview" and groups.overview
          or (self.activeTab == "preDibs" and groups.preDibs)
          -- Review Requests is a custom OfficerUI page.  The options table
          -- also exposes a small entry point with the same key, but rendering
          -- that AceConfig group here hides the actual queue and its actions.
          or (self.activeTab ~= "disputes" and self.activeTab ~= "reconciliation" and self.activeTab ~= "eligibility" and self.activeTab ~= "debug" and groups.officer and groups.officer.args and groups.officer.args[self.activeTab])
      end
    end
    if self.activeTab == "lootTypes" then
      -- The AceConfig loot rules group renders its controls without the
      -- parent group title. Keep an explicit route heading so this page has
      -- the same clear entry point as the other long Officer pages.
      Dibs.AceGUI.AddHeading(shell, tabs, routeTitles.lootTypes or "Loot Rules",
        (Dibs.L or {}).LOOT_RULES_REVIEW_HELP or "Review the complete local draft. Opening this page does not publish guild rules.")
    elseif not optionGroup and self.activeTab ~= "overview" then
      Dibs.AceGUI.AddHeading(shell, tabs, routeTitles[self.activeTab] or "Officer", "Officer controls and current local projection.")
      if self.activeTab == "integration" then
        renderSetupPageHelp(shell, Dibs.AceGUI.AddScrollableList(shell, tabs, 680) or tabs, self, routeDB)
      end
    end
    if optionGroup and Dibs.AceGUI.RenderOptionsGroup then
      self.lootTypeControls = self.activeTab == "integration" and {} or nil
      local controlMap = self.lootTypeControls
      local optionsParent = tabs
      if self.activeTab == "announcements" then
        local labels = Dibs.L or {}
        local category = self.announcementPage
        if category ~= "templates" and category ~= "channels" and category ~= "preview" then category = "templates" end
        self.announcementPage = category
        Dibs.AceGUI.AddHeading(shell, tabs, routeTitles.announcements or "Announcements",
          labels.UI_HELP_ANNOUNCEMENT_CHANNELS)
        local categoryTabs = Dibs.AceGUI.AddTabs(shell, {
          { text = labels.UI_TAB_TEMPLATES or "Templates", value = "templates", description = labels.UI_TAB_TEMPLATES_HELP },
          { text = labels.UI_TAB_DELIVERY_CHANNELS or "Delivery Channels", value = "channels", description = labels.UI_TAB_DELIVERY_CHANNELS_HELP },
          { text = labels.UI_TAB_PREVIEW or "Preview", value = "preview", description = labels.UI_TAB_PREVIEW_HELP },
        }, function(value)
          if value ~= self.announcementPage then self.announcementPage = value; self:Refresh() end
        end, tabs, category)
        if not categoryTabs then
          Dibs.AceGUI.AddLabel(shell, tabs, labels.UI_TAB_UNAVAILABLE or "Categories unavailable.", true)
          return
        end
        self.announcementTabs = categoryTabs
        optionsParent = Dibs.AceGUI.AddScrollableList(shell, categoryTabs, 680, 100) or categoryTabs
        self._officerRouteScroll = optionsParent
        renderSetupPageHelp(shell, optionsParent, self, routeDB)
        local keys = {
          templates = { "variables", "preDibTemplate", "reminderTemplate", "reset" },
          channels = { "publicEnabled", "publicChannel", "officerEnabled", "officerChannel", "raidDibsStatus", "refresh" },
          preview = { "preview", "testpublicChannel", "testofficerChannel", "sendReminder" },
        }
        local filtered = {}
        for key, value in pairs(optionGroup) do filtered[key] = value end
        filtered.args = {}
        for _, key in ipairs(keys[category]) do filtered.args[key] = optionGroup.args[key] end
        optionGroup = filtered
      end
      -- Overview is intentionally short; render it directly in the TreeGroup
      -- content so a fixed 680px scroll frame does not push its launch actions
      -- to the bottom of a mostly empty page. Other canonical option pages keep
      -- their bounded scroll frame for long settings lists.
      local renderedTarget
      local function renderOptionsGroup()
        return Dibs.AceGUI.RenderOptionsGroup(shell, optionsParent, optionGroup, {
          db = routeDB,
          controlMap = controlMap,
          scroll = self.activeTab ~= "overview" and self.activeTab ~= "announcements" and not routeNeedsScroll,
          renderGroupTitle = true,
          flattenInlineGroups = not routeNeedsScroll,
          onBeforeRender = self.activeTab == "integration"
            and function(target) renderSetupPageHelp(shell, target, self, routeDB) end or nil,
          onRendered = function(target) renderedTarget = target end,
          onChanged = function()
            self:Refresh()
          end,
        })
      end
      if Dibs.RCOptions and Dibs.RCOptions.WithOptionsReadSnapshot then
        Dibs.RCOptions.WithOptionsReadSnapshot(renderOptionsGroup, routeDB)
      else
        renderOptionsGroup()
      end
      local actionParent = renderedTarget or tabs
      if self.activeTab == "overview" then
        local officerRoot = optionsTable and optionsTable.args and optionsTable.args.dibsSettings
          and optionsTable.args.dibsSettings.args and optionsTable.args.dibsSettings.args.officer
        local openLogs = officerRoot and officerRoot.args and officerRoot.args.openLogs
        if Dibs.RCOptions and Dibs.RCOptions.Open then
          Dibs.AceGUI.AddButton(shell, actionParent, "Open full options", function() Dibs.RCOptions.Open() end, 180)
        end
        if openLogs then
          Dibs.AceGUI.AddHeader(shell, actionParent, "Officer management", "Open the detailed player, Pre-Dib and history logs.")
          Dibs.AceGUI.AddButton(shell, actionParent, tostring(type(openLogs.name) == "function" and openLogs.name() or openLogs.name or "Open logs window"), function()
            if type(openLogs.func) == "function" then pcall(openLogs.func) end
          end, 220)
        end
      end
      if self.activeTab == "integration" and controlMap then
        self.enableLootTypes = controlMap.enable
        self.defaultLootTypes = controlMap.disable
      end
      return
    end

    if self.activeTab == "eligibility" then
      local labels = Dibs.L or {}
      local seasonId = currentId or (Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId() or nil)
      local sharedIdentity = moduleEnabled("seasonalRoster", routeDB)
        and officerRouteVisible("seasonalRoster", routeDB)
        and Dibs.SeasonalRoster and Dibs.SeasonalRoster.GetSeasonLifecycle
        and Dibs.SeasonalRoster.GetSeasonLifecycle(seasonId)
      local category = self.eligibilityPage
      if category ~= "policy" and category ~= "identity" and category ~= "balance" then category = "policy" end
      if sharedIdentity and category == "identity" then category = "policy" end
      self.eligibilityPage = category
      Dibs.AceGUI.AddHeading(shell, tabs, "Protected loot eligibility",
        labels.UI_HELP_LOOT_ELIGIBILITY or "Shows which loot categories may use Dibs under the active guild policy.")
      local categories = {
        { text = labels.UI_TAB_LOOT_POLICY or "Loot Policy", value = "policy", description = labels.UI_TAB_LOOT_POLICY_HELP },
      }
      if not sharedIdentity then
        categories[#categories + 1] = { text = labels.UI_TAB_MAIN_ALT_REVIEW or "Main/Alt Review",
          value = "identity", description = labels.UI_TAB_MAIN_ALT_REVIEW_HELP }
      end
      categories[#categories + 1] = { text = labels.UI_TAB_BALANCE_REVIEW or "Balance Review",
        value = "balance", description = labels.UI_TAB_BALANCE_REVIEW_HELP }
      local categoryTabs = Dibs.AceGUI.AddTabs(shell, categories, function(value)
        if value ~= self.eligibilityPage then
          self.eligibilityPage = value
          self:Refresh()
        end
      end, tabs, category)
      if not categoryTabs then
        Dibs.AceGUI.AddLabel(shell, tabs, labels.UI_TAB_UNAVAILABLE or "Categories unavailable.", true)
        return
      end
      self.eligibilityTabs = categoryTabs
      local scroll = Dibs.AceGUI.AddScrollableList(shell, categoryTabs, 700, 100) or categoryTabs
      self._officerRouteScroll = scroll
      renderSetupPageHelp(shell, scroll, self, routeDB)
      if sharedIdentity then
        Dibs.AceGUI.AddLabel(shell, scroll, labels.UI_IDENTITY_SHARED_HELP, true)
        Dibs.AceGUI.AddButton(shell, scroll, labels.UI_OPEN_SEASON_IDENTITY, function()
          Dibs.PlayerUI.OpenSeasonPage(self, seasonId, "identity", true)
        end, 260)
      end
      self.eligibilityAdvanced = self.eligibilityAdvanced == true
      local recommendedSection, eligibilityProjection
      if category == "policy" then
      local eligibilityProjectionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
      eligibilityProjection = Dibs.OfficerUI.GetEligibilityProjection(seasonId, {
        expanded = self.eligibilityAdvanced, db = routeDB,
      })
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "eligibility-policy-projection", eligibilityProjectionStartedAt)
      end
      recommendedSection = Dibs.AceGUI.AddSection(shell, scroll, "Recommended categories",
        "The active preset describes the default eligibility policy. Customize only when guild rules require it.")
      Dibs.AceGUI.AddLabel(shell, recommendedSection,
        eligibilityProjection.preset.label .. ": " .. eligibilityProjection.preset.description, true)
      local categoryRows = {}
      for _, category in ipairs(eligibilityProjection.categories or {}) do
        categoryRows[#categoryRows + 1] = {
          category.label,
          category.state == "allow" and "Allowed" or "Blocked",
          category.reason,
          category = category,
        }
      end
      Dibs.AceGUI.AddTable(shell, recommendedSection, {
        { title = "Category", width = 150, tooltip = "Semantic loot category." },
        { title = "Recommended", width = 100, tooltip = "Recommended presentation state." },
        { title = "Reason", width = 420, tooltip = "Safe explanation for the current state." },
      }, categoryRows, 220, nil, {
        noScrolling = true,
        contextMenu = function(row)
          local category = row and row.category
          if not category or not category.customizable then return {} end
          return { { text = "Customize category", callback = function()
            self.eligibilityCategoryKey = category.key
            self.eligibilityAdvanced = true
            self:Refresh()
          end } }
        end,
      })
      end
      local eligibility = Dibs.CharacterEligibility
      local relationships, relationshipError = {}, nil
      local mainChanges, mainChangeError = {}, nil
      if category ~= "policy" then
      local relationshipReadStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
      if eligibility and eligibility.ListRelationships then
        relationships, relationshipError = eligibility.ListRelationships(Dibs.GetPlayerName(), seasonId, routeDB)
      end
      if eligibility and eligibility.ListMainChanges then
        mainChanges, mainChangeError = eligibility.ListMainChanges(Dibs.GetPlayerName(), seasonId, routeDB)
      end
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "eligibility-relationship-reads", relationshipReadStartedAt)
      end
      relationships = type(relationships) == "table" and relationships or {}
      mainChanges = type(mainChanges) == "table" and mainChanges or {}
      end
      if category == "identity" then
      local relationshipSection = Dibs.AceGUI.AddSection(shell, scroll, "Main / alt declarations",
        "Review player declarations. Approved links affect protected-loot history; rejected or suspended links do not.")
      Dibs.AceGUI.AddHeader(shell, relationshipSection, "Main / alt declarations",
        "Review pending character links and inspect previously reviewed declarations.")
      local reasonControl = Dibs.AceGUI.AddEditBox(shell, relationshipSection, "Review reason", function(value)
        self.eligibilityReviewReason = value or ""
      end, 360)
      routeFns.setControlText(reasonControl, self.eligibilityReviewReason or "")
      local relationshipRows = {}
      for _, relationship in ipairs(relationships) do
        relationshipRows[#relationshipRows + 1] = {
          tostring(relationship.mainCharacterName or relationship.mainCharacterId or "?"),
          tostring(relationship.altCharacterName or relationship.altCharacterId or "?"),
          tostring(relationship.status or "unknown"),
          tostring(relationship.reviewReason or relationship.reason or ""),
          relationshipId = relationship.relationshipId,
        }
      end
      Dibs.AceGUI.AddTable(shell, relationshipSection, {
        { title = "Main", width = 150 },
        { title = "Alt", width = 150 },
        { title = "Status", width = 100 },
        { title = "Reason", width = 260 },
      }, relationshipRows, 180)
      if relationshipError then
        Dibs.AceGUI.AddLabel(shell, relationshipSection, "Could not load declarations: " .. tostring(relationshipError), true)
      elseif #relationshipRows == 0 then
        Dibs.AceGUI.AddLabel(shell, relationshipSection, "No Main / alt declarations for this season.", true)
      end
      for _, relationship in ipairs(relationships) do
        if relationship.status == "pending" then
          local relationshipId = relationship.relationshipId
          local altName = tostring(relationship.altCharacterName or relationship.altCharacterId or "alt")
          local actions = Dibs.AceGUI.AddInlineGroup(shell, relationshipSection)
          local function reviewRelationship(status)
            local result = Dibs.OfficerUI.ReviewEligibilityRelationship(
              relationshipId, status, self.eligibilityReviewReason)
            self:SetStatus(result and result.ok and ("Declaration " .. status .. ".")
              or (result and tostring(result.diagnostic or result.reasonCode) or "Review failed."))
            self:Refresh()
          end
          Dibs.AceGUI.AddButton(shell, actions, "Approve " .. altName, function()
            reviewRelationship("approved")
          end, 130)
          Dibs.AceGUI.AddButton(shell, actions, "Reject " .. altName, function()
            reviewRelationship("rejected")
          end, 130)
          Dibs.AceGUI.AddButton(shell, actions, "Suspend " .. altName, function()
            reviewRelationship("suspended")
          end, 130)
        end
      end
      local mainChangeSection = Dibs.AceGUI.AddSection(shell, scroll, "Main-change requests",
        "Approving a request starts the standard probation period (14 days by default).")
      local mainChangeRows = {}
      for _, change in ipairs(mainChanges) do
        mainChangeRows[#mainChangeRows + 1] = {
          tostring(change.oldMainName or change.oldMainId or "?"),
          tostring(change.newMainName or change.newMainId or "?"),
          tostring(change.status or "unknown"),
          tostring(change.reason or ""),
          changeId = change.changeId,
        }
      end
      Dibs.AceGUI.AddTable(shell, mainChangeSection, {
        { title = "Current main", width = 150 },
        { title = "Requested main", width = 150 },
        { title = "Status", width = 100 },
        { title = "Reason", width = 260 },
      }, mainChangeRows, 150)
      if mainChangeError then
        Dibs.AceGUI.AddLabel(shell, mainChangeSection, "Could not load main-change requests: " .. tostring(mainChangeError), true)
      elseif #mainChangeRows == 0 then
        Dibs.AceGUI.AddLabel(shell, mainChangeSection, "No Main-change requests for this season.", true)
      end
      for _, change in ipairs(mainChanges) do
        if change.status == "pending" then
          local changeId = change.changeId
          local newMainName = tostring(change.newMainName or change.newMainId or "main")
          Dibs.AceGUI.AddButton(shell, mainChangeSection,
            "Approve " .. newMainName .. " (14-day probation)", function()
              local result = Dibs.OfficerUI.ReviewEligibilityMainChange(changeId, {
                reason = self.eligibilityReviewReason,
              })
              self:SetStatus(result and result.ok and "Main change approved with probation."
                or (result and tostring(result.diagnostic or result.reasonCode) or "Review failed."))
              self:Refresh()
            end, 270)
        end
      end
      end
      if category == "balance" then
      local reconciliationCharacters, reconciliationChoices = {}, {}
      for _, relationship in ipairs(relationships) do
        if relationship.status == "approved" then
          local mainId, altId = relationship.mainCharacterId, relationship.altCharacterId
          local mainName = tostring(relationship.mainCharacterName or mainId or "")
          local altName = tostring(relationship.altCharacterName or altId or "")
          if mainId and not reconciliationChoices[mainId] then
            reconciliationCharacters[#reconciliationCharacters + 1] = mainId
            reconciliationChoices[mainId] = mainName
          end
          if altId and not reconciliationChoices[altId] then
            reconciliationCharacters[#reconciliationCharacters + 1] = altId
            reconciliationChoices[altId] = altName
          end
        end
      end
      if #reconciliationCharacters > 0 and Dibs.SeasonalRoster
        and Dibs.SeasonalRoster.GetBalanceReconciliationPreview then
        table.sort(reconciliationCharacters, function(a, b)
          return tostring(reconciliationChoices[a]) < tostring(reconciliationChoices[b])
        end)
        local reconciliationSection = Dibs.AceGUI.AddSection(shell, scroll,
          "Main/Alt Dibs balance review",
          "Review every linked balance. The selected Main balance is retained; other balances are not added.")
        local rosterSeasons, rosterSeasonReason = Dibs.SeasonalRoster.ListSeasons()
        rosterSeasons = type(rosterSeasons) == "table" and rosterSeasons or {}
        local rosterSeasonChoices, selectedRosterSeason = {}, nil
        for _, rosterSeason in ipairs(rosterSeasons) do
          rosterSeasonChoices[rosterSeason.seasonId] = rosterSeason.name
          if not selectedRosterSeason or rosterSeason.identitySeasonId == seasonId then selectedRosterSeason = rosterSeason end
          if rosterSeason.seasonId == self.eligibilityRosterSeasonId then selectedRosterSeason = rosterSeason end
        end
        if #rosterSeasons > 0 then
          if not selectedRosterSeason or not rosterSeasonChoices[self.eligibilityRosterSeasonId] then
            self.eligibilityRosterSeasonId = selectedRosterSeason.seasonId
          end
          local rosterSeasonSelector = Dibs.AceGUI.AddDropdown(shell, reconciliationSection,
            "Roster season", rosterSeasonChoices, function(value)
              self.eligibilityRosterSeasonId = value
              self:Refresh()
            end, 260)
          Dibs.AceGUI.SetValue(rosterSeasonSelector, self.eligibilityRosterSeasonId)
        end
        local previewCharacter = self.eligibilityReconciliationCharacter
        if not reconciliationChoices[previewCharacter] then previewCharacter = reconciliationCharacters[1] end
        self.eligibilityReconciliationCharacter = previewCharacter
        local characterSelector = Dibs.AceGUI.AddDropdown(shell, reconciliationSection,
          "Linked character", reconciliationChoices, function(value)
            self.eligibilityReconciliationCharacter = value
            self:Refresh()
          end, 280)
        Dibs.AceGUI.SetValue(characterSelector, previewCharacter)
        local preview, previewReason
        if #rosterSeasons > 0 then
          preview, previewReason = Dibs.SeasonalRoster.GetBalanceReconciliationPreview(
            self.eligibilityRosterSeasonId, previewCharacter, Dibs.GetPlayerName())
        else
          previewReason = rosterSeasonReason or "NO_ROSTER_SEASON"
        end
        if preview then
          local balanceRows = {}
          for _, source in ipairs(preview.sourceBalances or {}) do
            balanceRows[#balanceRows + 1] = { source.character,
              tostring(source.balance), tostring(source.pendingReservations or 0),
              source.characterKey == preview.mainCharacterKey and "Retain Main balance" or "Review / correction" }
          end
          Dibs.AceGUI.AddTable(shell, reconciliationSection, {
            { title = "Character", width = 180 }, { title = "Current balance", width = 120 },
            { title = "Pending Dibs", width = 110 }, { title = "Review", width = 180 },
          }, balanceRows, 140, nil, { noScrolling = true })
          Dibs.AceGUI.AddLabel(shell, reconciliationSection,
            "Proposed person balance: " .. tostring(preview.resultingPersonBalance), true)
          Dibs.AceGUI.AddLabel(shell, reconciliationSection,
            ((Dibs.L or {}).SEASONAL_ROSTER_BALANCE_ACTIVATION_BLOCKED
              or "Season activation remains blocked: %s."):format(tostring(preview.activationBlockReason)), true)
          local correctionReason = Dibs.AceGUI.AddEditBox(shell, reconciliationSection,
            (Dibs.L or {}).SEASONAL_ROSTER_BALANCE_CORRECTION_REASON or "Reason for this balance correction",
            function(value)
              self.eligibilityReconciliationReason = value or ""
              self.eligibilityBalanceConfirmed = false
              if self.eligibilityBalanceConfirmControl then Dibs.AceGUI.SetValue(self.eligibilityBalanceConfirmControl, false) end
            end, 360)
          if correctionReason and correctionReason.SetText then
            correctionReason:SetText(self.eligibilityReconciliationReason or "")
          end
          Dibs.AceGUI.AddLabel(shell, reconciliationSection,
            (Dibs.L or {}).SEASONAL_ROSTER_BALANCE_CORRECTION_HELP
              or "Each button appends one audited correction and sets that linked Alt balance to zero. The selected Main balance is retained.", true)
          if not preview.pendingReservations then
            local previewToken = tostring(self.eligibilityRosterSeasonId) .. ":" .. tostring(preview.previewId)
            if self.eligibilityBalancePreviewToken ~= previewToken then
              self.eligibilityBalancePreviewToken, self.eligibilityBalanceConfirmed = previewToken, false
            end
            self.eligibilityBalanceConfirmControl = Dibs.AceGUI.AddCheckBox(shell, reconciliationSection,
              (Dibs.L or {}).SEASONAL_ROSTER_BALANCE_CONFIRM, self.eligibilityBalanceConfirmed == true,
              function(value) self.eligibilityBalanceConfirmed = value == true end)
            for _, adjustment in ipairs(preview.adjustments or {}) do
              local targetName = adjustment.character
              local expectedPreview = {
                previewId = preview.previewId,
                sourceLedgerRevision = preview.sourceLedgerRevision,
                eligibilityRevision = preview.eligibilityRevision,
                mainCharacterKey = preview.mainCharacterKey,
                personGroupId = preview.personGroupId,
                ledgerId = preview.ledgerId,
              }
              Dibs.AceGUI.AddButton(shell, reconciliationSection,
                ((Dibs.L or {}).SEASONAL_ROSTER_BALANCE_CORRECT_ALT or "Set %s balance to 0"):format(targetName), function()
                  if not self.eligibilityBalanceConfirmed or self.eligibilityBalancePreviewToken ~= previewToken then
                    self:SetStatus(Dibs.OfficerUI.SeasonalText("CONFIRMATION_REQUIRED")); return
                  end
                  if not tostring(self.eligibilityReconciliationReason or ""):find("%S") then
                    self:SetStatus(Dibs.OfficerUI.SeasonalText("REASON_REQUIRED")); return
                  end
                  self.eligibilityBalanceConfirmed = false
                  local operationId = Dibs.NewId and Dibs.NewId("main-alt-reconciliation")
                  local result = Dibs.SeasonalRoster.ApplyLegacyBalanceCorrection(
                    self.eligibilityRosterSeasonId, targetName, expectedPreview,
                    self.eligibilityReconciliationReason, operationId, true, Dibs.GetPlayerName())
                  self:SetStatus(result and result.ok
                    and ((Dibs.L or {}).SEASONAL_ROSTER_BALANCE_CORRECTED or "Balance correction recorded.")
                    or ((Dibs.L or {}).SEASONAL_ROSTER_BALANCE_CORRECTION_FAILED or "Balance correction failed: ")
                      .. Dibs.OfficerUI.SeasonalText(result and (result.code or result.diagnostic) or "SERVICE_UNAVAILABLE"))
                  self:Refresh()
                end, 360)
            end
          end
        else
          Dibs.AceGUI.AddLabel(shell, reconciliationSection,
            "Balance preview unavailable: " .. tostring(previewReason), true)
        end
      elseif relationshipError then
        Dibs.AceGUI.AddLabel(shell, scroll, "Could not load declarations: " .. tostring(relationshipError), true)
      elseif not eligibility or not eligibility.ListRelationships or not Dibs.SeasonalRoster
        or not Dibs.SeasonalRoster.GetBalanceReconciliationPreview then
        Dibs.AceGUI.AddLabel(shell, scroll, labels.UI_ELIGIBILITY_BALANCE_UNAVAILABLE
          or "Balance review unavailable.", true)
      else
        Dibs.AceGUI.AddLabel(shell, scroll, labels.UI_ELIGIBILITY_NO_APPROVED
          or "No approved Main / alt declarations for this season.", true)
      end
      end
      if category ~= "policy" then return end
      Dibs.AceGUI.AddButton(shell, recommendedSection, self.eligibilityAdvanced and "Hide Customize" or "Customize", function()
        self.eligibilityAdvanced = not self.eligibilityAdvanced
        self:Refresh()
      end, 140)
      if not self.eligibilityAdvanced then
        return
      end
      local customSection = Dibs.AceGUI.AddSection(shell, scroll, "Custom eligibility",
        "Choose a category to review or adjust its protected-loot policy.")
      local customRows = {}
      for _, category in ipairs(eligibilityProjection.categories or {}) do
        local enabled = category.currentState and category.currentState.enabled
        customRows[#customRows + 1] = {
          category.label,
          enabled == false and "Blocked" or "Allowed",
          category = category,
        }
      end
      self.eligibilityCategoryKey = self.eligibilityCategoryKey or (eligibilityProjection.categories[1] and eligibilityProjection.categories[1].key)
      local selectedCategory
      for _, category in ipairs(eligibilityProjection.categories or {}) do
        if category.key == self.eligibilityCategoryKey then selectedCategory = category break end
      end
      Dibs.AceGUI.AddTable(shell, customSection, {
        { title = "Category", width = 220, tooltip = "Semantic loot category." },
        { title = "State", width = 110, tooltip = "Current policy state." },
      }, customRows, 190, nil, {
        onRowClick = function(row)
          if row and row.category then self.eligibilityCategoryKey = row.category.key; self:Refresh() end
        end,
        contextMenu = function(row)
          local category = row and row.category
          if not category then return {} end
          self.eligibilityCategoryKey = category.key
          if not category.editable then return { { text = "View reason", callback = function() self:Refresh() end } } end
          return {
            { text = "Allow", callback = function() self.eligibilityDraftState = "allow"; self:Refresh() end },
            { text = "Block", callback = function() self.eligibilityDraftState = "block"; self:Refresh() end },
            { text = "Reset to recommended", callback = function() self.eligibilityDraftState = nil; self:Refresh() end },
            { text = "View reason", callback = function() self:Refresh() end },
          }
        end,
      })
      if selectedCategory then
        local family = selectedCategory.semanticFamily
        local policy = Dibs.CharacterEligibility and Dibs.CharacterEligibility.GetPolicy
          and Dibs.CharacterEligibility.GetPolicy(seasonId, family) or nil
        local enabled = self.eligibilityDraftState == "allow"
          or (self.eligibilityDraftState ~= "block" and selectedCategory.currentState.enabled ~= false)
        local selectedSection = Dibs.AceGUI.AddSection(shell, customSection, selectedCategory.label,
          "Current state: " .. (enabled and "Allowed" or "Blocked") .. ". " .. tostring(selectedCategory.reason or "No additional reason available."))
        if selectedCategory.editable then
          self.eligibilityPolicyDrafts = self.eligibilityPolicyDrafts or {}
          local draftKey = tostring(seasonId) .. ":" .. tostring(family)
          local draft = self.eligibilityPolicyDrafts[draftKey] or {
            difficultyScope = policy and policy.difficultyScope or "ALL",
            enforcementOutcome = policy and policy.enforcementOutcome or "block",
            completionThreshold = tostring(policy and policy.completionThreshold or 4),
          }
          local detail = Dibs.AceGUI.AddInlineGroup(shell, selectedSection)
          local scope = Dibs.AceGUI.AddDropdown(shell, detail, "Difficulty scope", { ALL = "All difficulties", SAME = "Same difficulty" },
            function(value) draft.difficultyScope = value; self.eligibilityPolicyDrafts[draftKey] = draft end, 220)
          Dibs.AceGUI.SetValue(scope, draft.difficultyScope)
          local outcome = Dibs.AceGUI.AddDropdown(shell, detail, "Duplicate outcome", { block = "Block", downgrade = "Downgrade", review = "Officer review", warn = "Warn", allow = "Allow" },
            function(value) draft.enforcementOutcome = value; self.eligibilityPolicyDrafts[draftKey] = draft end, 220)
          Dibs.AceGUI.SetValue(outcome, draft.enforcementOutcome)
          local threshold
          if family == "TOKEN" then
            threshold = Dibs.AceGUI.AddEditBox(shell, detail, "Curio completion slots",
              function(value) draft.completionThreshold = value; self.eligibilityPolicyDrafts[draftKey] = draft end, 120)
            routeFns.setControlText(threshold, draft.completionThreshold)
          end
          Dibs.AceGUI.AddButton(shell, detail, "Save", function()
            local payload = {
              seasonId = seasonId, family = family, enabled = enabled,
              difficultyScope = policy and policy.difficultyScope or "ALL",
              enforcementOutcome = policy and policy.enforcementOutcome or "BLOCK",
            }
            if scope and scope.GetValue then payload.difficultyScope = scope:GetValue() end
            if outcome and outcome.GetValue then payload.enforcementOutcome = outcome:GetValue() end
            if threshold then payload.completionThreshold = tonumber(getControlText(threshold)) or 4 end
            local result = Dibs.OfficerUI.SaveEligibilityPolicy(payload)
            self.eligibilityDraftState = nil
            if result.ok then self.eligibilityPolicyDrafts[draftKey] = nil end
            self:SetStatus(result.ok and "Protected-loot policy saved." or (result.diagnostic or "Unable to save protected-loot policy."))
            self:Refresh()
          end, 90)
          Dibs.AceGUI.AddButton(shell, detail, "Cancel", function()
            self.eligibilityDraftState = nil
            self.eligibilityAdvanced = false
            self.eligibilityPolicyDrafts[draftKey] = nil
            self:Refresh()
          end, 90)
        end
      end
      return
    end

    if self.activeTab == "disputes" then
      -- The queue can contain evidence, controls and a full audit timeline;
      -- keep it inside its own scrollable content area instead of letting the
      -- TreeGroup clip the resolution actions below the fold.
      local requestPageRoot = tabs
      local helpText = Dibs.L or {}
      local requestChildrenBefore = #(requestPageRoot.children or {})
      local requestRenderComplete = false
      local function finishRequestRender(requestCount)
        if requestRenderComplete then return end
        requestRenderComplete = true
        uiDebug("ROUTE=requests RENDER_END PAGE_ROOT=" .. widgetIdentity(requestPageRoot)
          .. " CONTENT_HOST=" .. widgetIdentity(contentHost)
          .. " REQUEST_COUNT=" .. tostring(tonumber(requestCount) or 0)
          .. " SELECTED_REQUEST=" .. tostring(self.disputeSelectedId or "nil")
          .. " CHILD_COUNT_BEFORE=" .. tostring(requestChildrenBefore)
          .. " CHILD_COUNT_AFTER=" .. tostring(#(requestPageRoot.children or {})))
      end
      uiDebug("ROUTE=requests RENDER_BEGIN PAGE_ROOT=" .. widgetIdentity(requestPageRoot)
        .. " CONTENT_HOST=" .. widgetIdentity(contentHost)
        .. " REQUEST_COUNT=pending SELECTED_REQUEST=" .. tostring(self.disputeSelectedId or "nil")
        .. " CHILD_COUNT_BEFORE=" .. tostring(requestChildrenBefore))
      local tablePage = Dibs.AceGUI.AddTablePage(shell, tabs, {
        footer = true, boundsFrame = navigation.content,
      })
      if not tablePage then finishRequestRender(0); return end
      self.disputeTablePage = tablePage
      local pageHeader = tablePage.header
      Dibs.AceGUI.AddHeader(shell, pageHeader, "Officer review requests", helpText.UI_HELP_REVIEW_REQUESTS)
      local statusChoices = { [""] = "All statuses" }
      for key, value in pairs(Dibs.Disputes and Dibs.Disputes.GetStatuses and Dibs.Disputes.GetStatuses() or {}) do
        statusChoices[value] = value == "Closed" and (Dibs.L.REQUEST_CLOSED or "Closed")
          or value == "Archived" and (Dibs.L.REQUEST_ARCHIVED or "Archived") or value
      end
      self.disputeStatusFilter = self.disputeStatusFilter or ""
      self.disputeQuery = self.disputeQuery or ""
      local filterSection = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
      local filter = Dibs.AceGUI.AddDropdown(shell, filterSection, "Status", statusChoices, function(value)
        self.disputeStatusFilter = value or ""
        self.disputePage = 1
        self:Refresh()
      end, 190)
      Dibs.AceGUI.SetValue(filter, self.disputeStatusFilter)
      local strings = Dibs.L or {}
      local followUpFilter = Dibs.AceGUI.AddDropdown(shell, filterSection, strings.REQUEST_QUEUE_FILTER or "Follow-up",
        { all = strings.REQUEST_ALL or "All requests", due = strings.REQUEST_DUE or "Due",
          assigned = strings.REQUEST_ASSIGNED_ME or "Assigned to me", waiting = strings.REQUEST_WAITING or "Waiting for player",
          resolved = strings.REQUEST_CONCLUDED or "Concluded", archived = strings.REQUEST_ARCHIVED or "Archived" }, function(value)
          self.disputeFollowUpFilter, self.disputePage = value or "all", 1
          self:Refresh()
        end, 190)
      Dibs.AceGUI.SetValue(followUpFilter, self.disputeFollowUpFilter or "all")
      self.disputeSearchBox = Dibs.AceGUI.AddEditBox(shell, filterSection, "Search", function(value)
        self.disputeQuery = value or ""
        self.disputePage = 1
        self:Refresh()
      end, 300)
      routeFns.setControlText(self.disputeSearchBox, self.disputeQuery)
      Dibs.AceGUI.AddButton(shell, filterSection, "Clear", function()
        self.disputeQuery, self.disputeStatusFilter, self.disputeSelectedId = "", "", nil
        self.disputeFollowUpFilter = "all"
        self:Refresh()
      end, 70)

      local pageSize = tonumber(self.disputePageSize) or 10
      if pageSize ~= 5 and pageSize ~= 10 and pageSize ~= 15 and pageSize ~= 20 then pageSize = 10 end
      self.disputePageSize = pageSize
      local requests, queueReason, queueTotalCount, queuePage = {}, nil, nil, nil
      local queuePreflightPassed = false
      if Dibs.Disputes and Dibs.Disputes.ListForOfficer then
        requests, queueReason, queueTotalCount, queuePage = Dibs.Disputes.ListForOfficer(nil, {
          status = self.disputeStatusFilter ~= "" and self.disputeStatusFilter or nil,
          query = self.disputeQuery,
          filter = self.disputeFollowUpFilter,
          page = self.disputePage,
          pageSize = pageSize,
          db = routeDB,
        })
        queuePreflightPassed = queueReason == nil
      end
      if queueReason then
        self.disputeQueueError = "Officer access required: " .. tostring(queueReason)
        finishRequestRender(0)
        requests = {}
      else
        self.disputeQueueError = nil
        -- ListForOfficer has just verified that Requests is enabled and that
        -- this viewer is an Officer. Reuse that module check for this render;
        -- Pump still checks Developer Mode and Independent Raid isolation.
        -- Reminder scanning is handled by Sync lifecycle, so only flush delivery.
        local deliveryPumpStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
          and Dibs.UIRenderStats.Begin(false)
        if queuePreflightPassed and Dibs.RequestDelivery then Dibs.RequestDelivery.Pump(true, true, routeDB) end
        if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
          Dibs.UIRenderStats.Record("Officer data", "disputes-request-delivery-pump", deliveryPumpStartedAt)
        end
      end
      uiDebug("ROUTE=requests REQUEST_COUNT=" .. tostring(#(requests or {})))
      local displayRequests, pageNumber, totalPages, rowCount
      if type(queueTotalCount) == "number" then
        displayRequests = requests
        pageNumber = tonumber(queuePage) or 1
        totalPages = math.max(1, math.ceil(queueTotalCount / pageSize))
        rowCount = queueTotalCount
      else
        displayRequests, pageNumber, totalPages, rowCount = Dibs.AceGUI.GetPageSlice(requests,
          self.disputePage, pageSize)
      end
      self.disputePage = pageNumber
      local requestRows = {}
      local rowPresentationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      for _, request in ipairs(displayRequests) do
        local presentation = buildOfficerRequestRow(request)
        requestRows[#requestRows + 1] = {
          routeFns.formatHistoryDate(request.createdAt or request.updatedAt),
          presentation.details.player,
          presentation.details.item,
          presentation.status.label,
          request = request,
        }
      end
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "disputes-row-presentation", rowPresentationStartedAt)
      end
      self.disputePagination = Dibs.AceGUI.AddPaginationFooter(shell, tablePage, {
        pageSize = pageSize,
        onPrevious = function()
          self.disputePage = math.max(1, self.disputePage - 1)
          self:Refresh()
        end,
        onNext = function()
          self.disputePage = math.min(totalPages, self.disputePage + 1)
          self:Refresh()
        end,
        onPageSizeChanged = function(value)
          local nextSize = tonumber(value)
          if nextSize == 5 or nextSize == 10 or nextSize == 15 or nextSize == 20 then
            self.disputePageSize, self.disputePage = nextSize, 1
            self:Refresh()
          end
        end,
      })
      self.disputePagination.UpdateState(pageNumber, rowCount, pageSize)
      local metrics = Dibs.AceGUI.GetLayoutMetrics()
      local tableBuildStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      Dibs.AceGUI.AddTable(shell, tablePage.scroll, {
        { title = "Date", width = 145, minWidth = 112, weight = 2, tooltip = helpText.UI_HELP_REVIEW_REQUESTS },
        { title = "Player", width = 125, minWidth = 100, weight = 2, tooltip = helpText.UI_HELP_REVIEW_REQUESTS },
        { title = "Item / Request", width = 220, minWidth = 150, weight = 3, tooltip = helpText.UI_HELP_REVIEW_REQUESTS },
        { title = "Status", width = 135, minWidth = 100, weight = 2, tooltip = helpText.UI_HELP_REVIEW_REQUESTS },
      }, requestRows, nil, nil, {
        noScrolling = true, fluidColumns = true, headerParent = tablePage.columnHeader,
        widthHint = getOfficerContentWidth(frame, shell),
        horizontalPadding = metrics.tableHorizontalPadding,
        scrollbarReserve = metrics.tableScrollbarReserve, columnGap = metrics.tableColumnGap,
        rowHeight = math.max(metrics.rowHeight, metrics.buttonHeight + 8),
        emptyText = self.disputeQueueError or "No requests match the current filters.",
        allowTableSort = false,
        onRowClick = function(row)
          if row and row.request then
            openRequestDetail(row.request)
          end
        end,
        contextMenu = function(row)
          if not row.request then return nil end
          return {
            { text = "Open request", callback = function() openRequestDetail(row.request) end },
            { text = "View player Dibs", callback = function()
              local playerName = requestPlayerPresentation(row.request)
              if Dibs.PlayerUI and Dibs.PlayerUI.Show then Dibs.PlayerUI.Show(playerName ~= "" and playerName or nil) end
            end },
            { text = "View player history", callback = function()
              local playerName = requestPlayerPresentation(row.request)
              if Dibs.Message then Dibs.Message("Player history: " .. tostring(playerName ~= "" and playerName or "Unavailable")) end
            end },
            { text = "Copy Name-Realm", callback = function()
              local playerName = requestPlayerPresentation(row.request)
              if Dibs.Message then Dibs.Message("Name-Realm: " .. tostring(playerName ~= "" and playerName or "Unavailable")) end
            end },
            { text = "Copy item link", callback = function()
              local evidence = row.request.evidence and row.request.evidence[1] or {}
              local item = evidence.item or evidence.itemID or row.request.itemName or row.request.itemID or "Unavailable"
              if Dibs.Message then Dibs.Message("Item: " .. tostring(item)) end
            end },
          }
        end,
      })
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "disputes-table-build", tableBuildStartedAt)
      end
      Dibs.AceGUI.SetValue(self.disputePagination.pageSize, tostring(pageSize))
      tablePage.UpdateViewportHeight()

      finishRequestRender(#(requests or {}))

      if false and self.disputeSelectedId then
        local selected = Dibs.Disputes.GetRequest(self.disputeSelectedId, nil)
        if selected then
          local evidence = selected.evidence and selected.evidence[1] or {}
          local summary = requestEvidencePresentation(selected, evidence)
          local detailSection = Dibs.AceGUI.AddSection(shell, tabs, "Request", "Review the request in plain language before opening advanced officer tools.")
          Dibs.AceGUI.AddPropertyTable(shell, detailSection, {
            { "Player", summary.player ~= "" and summary.player or "Missing player information" },
            { "Item / request", summary.item ~= "" and summary.item or "Missing item information" },
            { "Status", tostring(selected.status or "Open") },
            { "Issue", summary.issue ~= "" and summary.issue or "Other" },
            { "Note", summary.note ~= "" and summary.note or "No note provided" },
            { "Evidence", summary.evidence },
          }, 260)
          self.disputeTechnicalExpanded = self.disputeTechnicalExpanded == true
          Dibs.AceGUI.AddButton(shell, tabs, self.disputeTechnicalExpanded and "Hide technical details" or "Show technical details", function()
            self.disputeTechnicalExpanded = not self.disputeTechnicalExpanded
            self:Refresh()
          end, 190)
          if self.disputeTechnicalExpanded then
            local technicalSection = Dibs.AceGUI.AddSection(shell, tabs, "Technical details", "Diagnostic evidence is available when an Officer needs to investigate the request.")
            local unavailable = evidence.unavailableFields and table.concat(evidence.unavailableFields, ", ") or "none"
            Dibs.AceGUI.AddPropertyTable(shell, technicalSection, {
              { "Evidence source", tostring(evidence.source or "Unavailable") },
              { "Integration", tostring(evidence.integrationStatus or "Unavailable") },
              { "Integration reason", tostring(evidence.integrationReason or "Unavailable") },
              { "Transaction", tostring(evidence.transactionRef or "Unavailable") },
              { "Award/history reference", tostring(evidence.awardRef or evidence.historyRef or "Unavailable") },
              { "Unavailable fields", unavailable },
            }, 260)
          end

          local resolutionSection = Dibs.AceGUI.AddSection(shell, tabs, "Review actions", "Choose the normal next step. Advanced officer tools are separate.")
          self.disputeReason = self.disputeReason or ""
          local dangerousButtons = {}
          local updateDangerousButtons
          local reason = Dibs.AceGUI.AddEditBox(shell, resolutionSection, "Reason or question", function(value)
            self.disputeReason = value or ""
            if updateDangerousButtons then updateDangerousButtons() end
          end, 540)
          routeFns.setControlText(reason, self.disputeReason)

          local function resolve(action, options)
            options = options or {}
            options.reason = self.disputeReason
            local result, resolveReason = Dibs.Disputes.Resolve(self.disputeSelectedId, action, options, nil)
            self.disputeStatusMessage = result and ("Request updated: " .. tostring(result.request and result.request.status or "done"))
              or ("Unable to update request: " .. tostring(resolveReason or "unknown error"))
            if result then
              self.disputeReason, self.disputeAmount = "", ""
              self.disputeCorrectPlayer, self.disputeCorrectItem = nil, nil
              self.disputeCorrectPlayerQuery, self.disputeCorrectItemQuery = "", ""
              self.disputeCorrectItemKey = nil
              self.disputeCorrectionFiltersInitialized = false
              self.disputeTargetRequestId = nil
              self.disputeConfirmed = false
            end
            self:Refresh()
          end

          local function protectedActionDecision(actionId)
            if not Dibs.Permissions or type(Dibs.Permissions.Evaluate) ~= "function" then return nil end
            local ok, decision = pcall(Dibs.Permissions.Evaluate, actionId, nil)
            return ok and decision or nil
          end
          local function protectedActionAllowed(actionId)
            local decision = protectedActionDecision(actionId)
            return decision and decision.allowed == true
          end
          local function hasTargetCorrectionSelection()
            return trimText(self.disputeCorrectPlayer) ~= ""
              or (self.disputeCorrectItemKey ~= nil and trimText(self.disputeCorrectItem) ~= "")
          end
          local terminal = selected.status == "Resolved" or selected.status == "Rejected"
          updateDangerousButtons = function()
            local authorized = trimText(self.disputeReason) ~= "" and self.disputeConfirmed == true and not terminal
            local adjustmentDecision = protectedActionDecision("ledger.adjust")
            local allowed = {
              authorized and protectedActionAllowed("ledger.adjust"),
              authorized and protectedActionAllowed("ledger.refund"),
              authorized and protectedActionAllowed("ledger.adjust"),
              authorized and protectedActionAllowed("ledger.adjust"),
              authorized and adjustmentDecision and adjustmentDecision.allowed and adjustmentDecision.role == "gm",
              authorized and hasTargetCorrectionSelection(),
            }
            for index, control in ipairs(dangerousButtons) do
              Dibs.AceGUI.SetDisabled(control, not allowed[index])
            end
          end
          local actionGroup = Dibs.AceGUI.AddInlineGroup(shell, resolutionSection)
          local reviewButton = Dibs.AceGUI.AddButton(shell, actionGroup, "Start review", function() resolve("under_review") end, 110)
          local questionButton = Dibs.AceGUI.AddButton(shell, actionGroup, "Ask for information", function() resolve("ask_information", { question = self.disputeReason }) end, 150)
          local noCorrection = Dibs.AceGUI.AddButton(shell, actionGroup, (Dibs.L or {}).REQUEST_RESOLVE_NO_CORRECTION or "Close without correction", function() resolve("no_correction") end, 210)
          local duplicate = Dibs.AceGUI.AddButton(shell, actionGroup, "Mark duplicate", function() resolve("duplicate", { duplicateOf = self.disputeDuplicateId }) end, 110)
          local reject = Dibs.AceGUI.AddButton(shell, actionGroup, "Reject", function() resolve("reject") end, 80)
          local reopen = Dibs.AceGUI.AddButton(shell, actionGroup, "Reopen", function() resolve("reopen") end, 80)
          Dibs.AceGUI.SetDisabled(reviewButton, terminal)
          Dibs.AceGUI.SetDisabled(questionButton, terminal)
          Dibs.AceGUI.SetDisabled(noCorrection, terminal or trimText(self.disputeReason) == "")
          Dibs.AceGUI.SetDisabled(duplicate, terminal)
          Dibs.AceGUI.SetDisabled(reject, terminal or trimText(self.disputeReason) == "")
          Dibs.AceGUI.SetDisabled(reopen, not terminal)
          Dibs.AceGUI.AddLabel(shell, resolutionSection, self.disputeStatusMessage or "Choose an action. Advanced officer tools require authorization, a reason, and explicit confirmation.", true)

          self.disputeAdvancedExpanded = self.disputeAdvancedExpanded == true
          Dibs.AceGUI.AddButton(shell, tabs, self.disputeAdvancedExpanded and "Hide advanced officer tools" or "Show advanced officer tools", function()
            self.disputeAdvancedExpanded = not self.disputeAdvancedExpanded
            self:Refresh()
          end, 230)

          local targetButton
          local correction, refund, revoke, import, adjustment
          if self.disputeAdvancedExpanded then
            local advancedSection = Dibs.AceGUI.AddSection(shell, tabs, "Advanced officer tools", "Administrative corrections are separate from the normal review workflow.")
            self.disputeAmount = self.disputeAmount or ""
            local amount = Dibs.AceGUI.AddEditBox(shell, advancedSection, "Balance change", function(value) self.disputeAmount = value or "" end, 180)
            routeFns.setControlText(amount, self.disputeAmount)
            self.disputeConfirmed = self.disputeConfirmed == true
            Dibs.AceGUI.AddCheckBox(shell, advancedSection, "I understand this changes recorded Dibs data", self.disputeConfirmed, function(value)
              self.disputeConfirmed = value == true
              if updateDangerousButtons then updateDangerousButtons() end
            end, 360)

            if selected.category == "wrong_item_player" then
              local targetSection = Dibs.AceGUI.AddSection(shell, advancedSection, "Correct item or player", "Use this only when the request target is wrong. The existing correction service keeps original evidence immutable.")
            Dibs.AceGUI.AddPropertyTable(shell, targetSection, {
              { "Current player", tostring(evidence.winner or selected.player and selected.player.name or "Unavailable") },
              { "Current item", tostring(evidence.item or evidence.itemID or "Unavailable") },
            }, 90)
            if self.disputeTargetRequestId ~= selected.requestId then
              self.disputeTargetRequestId = selected.requestId
              self.disputeCorrectPlayer, self.disputeCorrectItem = nil, nil
              self.disputeCorrectPlayerQuery, self.disputeCorrectItemQuery = "", ""
              self.disputeCorrectItemKey = nil
            end
            self.disputeCorrectPlayerQuery = self.disputeCorrectPlayerQuery or ""
            self.disputeCorrectItemQuery = self.disputeCorrectItemQuery or ""

            local playerGroup = Dibs.AceGUI.AddInlineGroup(shell, targetSection)
            local playerChoices, playerCount = buildGuildMemberChoices("", self.disputeCorrectPlayer)
            local correctedPlayerDropdown
            local correctedPlayerSearch = Dibs.AceGUI.AddEditBox(shell, playerGroup, "Search guild players", function(value)
              self.disputeCorrectPlayerQuery = value or ""
              local choices = buildGuildMemberChoices(self.disputeCorrectPlayerQuery, self.disputeCorrectPlayer)
              if self.disputeCorrectPlayer and choices[self.disputeCorrectPlayer] == nil then
                self.disputeCorrectPlayer = nil
              end
              if correctedPlayerDropdown and correctedPlayerDropdown.SetList then correctedPlayerDropdown:SetList(choices) end
              if correctedPlayerDropdown then
                if self.disputeCorrectPlayer then Dibs.AceGUI.SetValue(correctedPlayerDropdown, self.disputeCorrectPlayer)
                else Dibs.AceGUI.SetText(correctedPlayerDropdown, "Select a guild player...") end
              end
            end, 250)
            routeFns.setControlText(correctedPlayerSearch, self.disputeCorrectPlayerQuery)
            correctedPlayerDropdown = Dibs.AceGUI.AddDropdown(shell, playerGroup, "Correct player", playerChoices, function(value)
              self.disputeCorrectPlayer = value and tostring(value) ~= "" and tostring(value) or nil
            end, 270)
            if correctedPlayerDropdown then
              if self.disputeCorrectPlayer and playerChoices[self.disputeCorrectPlayer] then
                Dibs.AceGUI.SetValue(correctedPlayerDropdown, self.disputeCorrectPlayer)
                Dibs.AceGUI.SetText(correctedPlayerDropdown, playerChoices[self.disputeCorrectPlayer])
              else
                self.disputeCorrectPlayer = nil
                Dibs.AceGUI.SetText(correctedPlayerDropdown, "Select a guild player...")
              end
            end
            if playerCount == 0 then
              Dibs.AceGUI.AddLabel(shell, targetSection, "No guild roster is available. Refresh the guild roster before correcting a player.", true)
              Dibs.AceGUI.AddButton(shell, targetSection, "Refresh guild roster", function()
                if type(_G.GuildRoster) == "function" then pcall(_G.GuildRoster) end
                self:Refresh()
              end, 150)
            end

            local itemCatalog, itemMeta = {}, {}
            if Dibs.EncounterJournal and type(Dibs.EncounterJournal.GetLootCatalog) == "function" then
              itemCatalog, itemMeta = Dibs.EncounterJournal.GetLootCatalog("", { limit = 3500 })
            end
                    local candidateContext = itemCandidateContext(selected, evidence)
            self.disputeItemCatalogByKey = {}
            for _, item in ipairs(itemCatalog or {}) do self.disputeItemCatalogByKey[tostring(item.key)] = item end

            self.disputeCorrectExpansionID = filterValue(self.disputeCorrectExpansionID)
            self.disputeCorrectSeasonID = filterValue(self.disputeCorrectSeasonID)
            self.disputeCorrectRaidID = filterValue(self.disputeCorrectRaidID)
            self.disputeCorrectBossID = filterValue(self.disputeCorrectBossID)
            local initialFilterRender = not self.disputeCorrectionFiltersInitialized
            local currentExpansion = getCurrentExpansionID()
            if initialFilterRender and self.disputeCorrectExpansionID == nil and currentExpansion ~= nil then
              self.disputeCorrectExpansionID = tostring(currentExpansion)
            end
            local function normalizeCorrectionFilters()
              local state = {
                expansionID = self.disputeCorrectExpansionID,
                seasonID = self.disputeCorrectSeasonID,
                raidID = self.disputeCorrectRaidID,
                bossID = self.disputeCorrectBossID,
              }
              local expansionChoices, seasonChoices, raidChoices, bossChoices, filterMeta
              for _ = 1, 4 do
                expansionChoices, seasonChoices, raidChoices, bossChoices, filterMeta = buildAdventureGuideFilterChoices(itemCatalog, state)
                local changed = false
                if not state.expansionID and state.seasonID then state.seasonID = nil; changed = true end
                if state.expansionID and not expansionChoices[state.expansionID] then state.expansionID = nil; changed = true end
                if state.seasonID and not seasonChoices[state.seasonID] then state.seasonID = nil; changed = true end
                if state.raidID and not raidChoices[state.raidID] then state.raidID = nil; changed = true end
                if state.bossID and not bossChoices[state.bossID] then state.bossID = nil; changed = true end
                if not changed then break end
              end
              self.disputeCorrectExpansionID = state.expansionID
              self.disputeCorrectSeasonID = state.seasonID
              self.disputeCorrectRaidID = state.raidID
              self.disputeCorrectBossID = state.bossID
              return expansionChoices, seasonChoices, raidChoices, bossChoices, filterMeta
            end
            local expansionChoices, seasonChoices, raidChoices, bossChoices, filterMeta = normalizeCorrectionFilters()
            if initialFilterRender and not self.disputeCorrectSeasonID and self.disputeCorrectExpansionID then
              local currentSeasonID = Dibs.EncounterJournal and Dibs.EncounterJournal.GetCurrentGameSeason
                and select(1, Dibs.EncounterJournal.GetCurrentGameSeason()) or nil
              if currentSeasonID and seasonChoices[tostring(currentSeasonID)] then
                self.disputeCorrectSeasonID = tostring(currentSeasonID)
                expansionChoices, seasonChoices, raidChoices, bossChoices, filterMeta = normalizeCorrectionFilters()
              end
            end
            self.disputeCorrectionFiltersInitialized = true
            local filterGroup = Dibs.AceGUI.AddInlineGroup(shell, targetSection)
            local function refreshCorrectionFilters()
              self:Refresh()
            end
            local expansionDropdown = Dibs.AceGUI.AddDropdown(shell, filterGroup, "Expansion", expansionChoices, function(value)
              self.disputeCorrectExpansionID = filterValue(value)
              refreshCorrectionFilters()
            end, 180)
            local seasonDropdown = Dibs.AceGUI.AddDropdown(shell, filterGroup, "Season", seasonChoices, function(value)
              self.disputeCorrectSeasonID = filterValue(value)
              refreshCorrectionFilters()
            end, 180)
            local raidDropdown = Dibs.AceGUI.AddDropdown(shell, filterGroup, "Raid", raidChoices, function(value)
              self.disputeCorrectRaidID = filterValue(value)
              refreshCorrectionFilters()
            end, 220)
            local bossDropdown = Dibs.AceGUI.AddDropdown(shell, filterGroup, "Boss", bossChoices, function(value)
              self.disputeCorrectBossID = filterValue(value)
              refreshCorrectionFilters()
            end, 220)
            Dibs.AceGUI.SetValue(expansionDropdown, self.disputeCorrectExpansionID or "")
            Dibs.AceGUI.SetValue(seasonDropdown, self.disputeCorrectSeasonID or "")
            Dibs.AceGUI.SetValue(raidDropdown, self.disputeCorrectRaidID or "")
            Dibs.AceGUI.SetValue(bossDropdown, self.disputeCorrectBossID or "")
            Dibs.AceGUI.SetDisabled(seasonDropdown, not self.disputeCorrectExpansionID or not filterMeta.hasSeasonMetadata)

            local itemGroup = Dibs.AceGUI.AddInlineGroup(shell, targetSection)
            local searchGroup = Dibs.AceGUI.AddInlineGroup(shell, targetSection)
            local correctedItemDropdown
            local itemSearchState
            local openLootRules = function()
              self:SelectTab("lootTypes")
            end
            local correctedItemSearch = Dibs.AceGUI.AddEditBox(shell, searchGroup, "Search Adventure Guide", function(value)
              self.disputeCorrectItemQuery = value or ""
              local searchContext = itemCandidateContext(selected, evidence)
              searchContext.expansionID = self.disputeCorrectExpansionID
              searchContext.seasonID = self.disputeCorrectSeasonID
              searchContext.raidID = self.disputeCorrectRaidID
              searchContext.bossID = self.disputeCorrectBossID
              local choices, _, filteredByRules = buildAdventureGuideItemChoices(itemCatalog, self.disputeCorrectItemQuery, self.disputeCorrectItemKey, 200, searchContext)
              if self.disputeCorrectItemKey and choices[self.disputeCorrectItemKey] == nil then
                self.disputeCorrectItemKey, self.disputeCorrectItem = nil, nil
              end
              if correctedItemDropdown and correctedItemDropdown.SetList then correctedItemDropdown:SetList(choices) end
              if correctedItemDropdown then
                if self.disputeCorrectItemKey then Dibs.AceGUI.SetValue(correctedItemDropdown, self.disputeCorrectItemKey)
                else Dibs.AceGUI.SetText(correctedItemDropdown, "Select an Adventure Guide item...") end
              end
              if itemSearchState then
                itemSearchState:SetText(filteredByRules and "No eligible items match the current Loot Rules." or (next(choices or {}) == nil and "No eligible raid items found." or ""))
              end
            end, 360)
            routeFns.setControlText(correctedItemSearch, self.disputeCorrectItemQuery)
            local filteredContext = itemCandidateContext(selected, evidence)
            filteredContext.expansionID = self.disputeCorrectExpansionID
            filteredContext.seasonID = self.disputeCorrectSeasonID
            filteredContext.raidID = self.disputeCorrectRaidID
            filteredContext.bossID = self.disputeCorrectBossID
            local itemChoices, itemCount, filteredByRules = buildAdventureGuideItemChoices(itemCatalog, self.disputeCorrectItemQuery, self.disputeCorrectItemKey, 200, filteredContext)
            correctedItemDropdown = Dibs.AceGUI.AddDropdown(shell, itemGroup, "Correct item", itemChoices, function(value)
              local item = value and self.disputeItemCatalogByKey and self.disputeItemCatalogByKey[tostring(value)] or nil
              if item then
                self.disputeCorrectItemKey = tostring(item.key)
                self.disputeCorrectItem = item.itemLink or ("item:" .. tostring(item.itemID))
              else
                self.disputeCorrectItemKey, self.disputeCorrectItem = nil, nil
              end
            end, 430)
            if correctedItemDropdown then
              if self.disputeCorrectItemKey and itemChoices[self.disputeCorrectItemKey] then
                Dibs.AceGUI.SetValue(correctedItemDropdown, self.disputeCorrectItemKey)
                Dibs.AceGUI.SetText(correctedItemDropdown, itemChoices[self.disputeCorrectItemKey])
              else
                self.disputeCorrectItemKey, self.disputeCorrectItem = nil, nil
                Dibs.AceGUI.SetText(correctedItemDropdown, "Select an Adventure Guide item...")
              end
            end
            if not itemMeta.available then
              local reason = tostring(itemMeta.reason or "ADVENTURE_GUIDE_UNAVAILABLE")
              Dibs.AceGUI.AddLabel(shell, targetSection, "Adventure Guide items are unavailable (" .. reason .. "). Open the Adventure Guide once, then reopen this request.", true)
              Dibs.AceGUI.AddButton(shell, targetSection, "Refresh Adventure Guide items", function()
                if Dibs.EncounterJournal and type(Dibs.EncounterJournal.InvalidateLootCatalog) == "function" then
                  Dibs.EncounterJournal.InvalidateLootCatalog()
                end
                self:Refresh()
              end, 210)
            else
              itemSearchState = Dibs.AceGUI.AddLabel(shell, targetSection, filteredByRules
                and "No eligible items match the current Loot Rules."
                or (itemCount > 0
                and (tostring(itemCount) .. " eligible raid item candidates loaded. Search matches boss, item name, and ID.")
                or "No eligible raid items found."), true)
              if filteredByRules then Dibs.AceGUI.AddButton(shell, targetSection, "Open Loot Rules", openLootRules, 150) end
            end
            targetButton = Dibs.AceGUI.AddButton(shell, targetSection, "Apply target correction", function()
              if not hasTargetCorrectionSelection() then
                self.disputeStatusMessage = "Select a replacement player or item before applying the correction."
                self:Refresh()
                return
              end
              resolve("correct_target", {
                confirmed = self.disputeConfirmed,
                playerName = trimText(self.disputeCorrectPlayer) ~= "" and trimText(self.disputeCorrectPlayer) or nil,
                itemID = self.disputeCorrectItemKey and self.disputeItemCatalogByKey and self.disputeItemCatalogByKey[self.disputeCorrectItemKey] and self.disputeItemCatalogByKey[self.disputeCorrectItemKey].itemID or nil,
                itemLink = trimText(self.disputeCorrectItem) ~= "" and trimText(self.disputeCorrectItem) or nil,
              })
            end, 180)
            end

            local administrativeGroup = Dibs.AceGUI.AddSection(shell, advancedSection, "Administrative correction", "These actions write auditable corrections through the existing request service.")
            local adjustmentDecision = protectedActionDecision("ledger.adjust")
            correction = Dibs.AceGUI.AddButton(shell, administrativeGroup, "Adjust Dibs", function()
              local options = { confirmed = self.disputeConfirmed }
              local parsed = tonumber(trimText(self.disputeAmount))
              if parsed then options.amount = parsed end
              resolve("correct_balance", options)
            end, 120)
            import = Dibs.AceGUI.AddButton(shell, administrativeGroup, "Import historical", function()
              local options = { confirmed = self.disputeConfirmed }
              local parsed = tonumber(trimText(self.disputeAmount))
              if parsed then options.amount = parsed end
              resolve("historical_import", options)
            end, 125)
            if adjustmentDecision and adjustmentDecision.allowed and adjustmentDecision.role == "gm" then
              adjustment = Dibs.AceGUI.AddButton(shell, administrativeGroup, "Admin adjustment", function()
                local options = { confirmed = self.disputeConfirmed }
                local parsed = tonumber(trimText(self.disputeAmount))
                if parsed then options.amount = parsed end
                resolve("adjustment", options)
              end, 120)
            end

            local dibAccountingGroup = Dibs.AceGUI.AddSection(shell, advancedSection, "Dib accounting", "Use only when the evidence supports a balance correction.")
            refund = Dibs.AceGUI.AddButton(shell, dibAccountingGroup, "Refund Dib", function()
              local options = { confirmed = self.disputeConfirmed }
              local parsed = tonumber(trimText(self.disputeAmount))
              if parsed then options.amount = parsed end
              resolve("refund", options)
            end, 95)
            revoke = Dibs.AceGUI.AddButton(shell, dibAccountingGroup, "Revoke Dib", function()
              local options = { confirmed = self.disputeConfirmed }
              local parsed = tonumber(trimText(self.disputeAmount))
              if parsed then options.amount = parsed end
              resolve("revoke", options)
            end, 95)

            dangerousButtons = { correction, refund, revoke, import, adjustment, targetButton }
            updateDangerousButtons()
          end

          local timelineRows = {}
          for _, event in ipairs(Dibs.Disputes.GetTimeline(self.disputeSelectedId, nil) or {}) do
            timelineRows[#timelineRows + 1] = { tostring(event.timestamp or ""), tostring(event.action or ""), tostring(event.actorName or ""), tostring(event.reason or "") }
          end
          if #timelineRows > 0 then
            self.disputeHistoryExpanded = self.disputeHistoryExpanded == true
            Dibs.AceGUI.AddButton(shell, tabs, self.disputeHistoryExpanded and "Hide history (" .. tostring(#timelineRows) .. " events)" or "Show history (" .. tostring(#timelineRows) .. " events)", function()
              self.disputeHistoryExpanded = not self.disputeHistoryExpanded
              self:Refresh()
            end, 190)
            if self.disputeHistoryExpanded then
              Dibs.AceGUI.AddTable(shell, tabs, {
                { title = "Date", width = 130, tooltip = helpText.UI_HELP_AUDIT_HISTORY },
                { title = "Actor", width = 140, tooltip = helpText.UI_HELP_AUDIT_HISTORY },
                { title = "Action", width = 150, tooltip = helpText.UI_HELP_AUDIT_HISTORY },
                { title = "Reason", width = 300, tooltip = helpText.UI_HELP_AUDIT_HISTORY },
              }, timelineRows, 190)
            end
          end
        end
      end
      finishRequestRender(#(requests or {}))
      return
    end

    if self.activeTab == "history" or self.activeTab == "reconciliation" then
      local helpText = Dibs.L or {}
      local rcStatus = Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetLocalStatus and Dibs.RCLootCouncil.GetLocalStatus() or {}
      local hasHistoryApi = Dibs.RCLootCouncil and type(Dibs.RCLootCouncil.GetHistoryRows) == "function"
      local session = hasHistoryApi and self.reconSessionId
        and Dibs.RCLootCouncil.GetReconciliationSession(self.reconSessionId, nil) or nil
      local tablePage, pageHeader
      if session then
        tablePage = Dibs.AceGUI.AddTablePage(shell, tabs, {
          footer = true, boundsFrame = navigation.content,
        })
        if not tablePage then return end
        self.reconciliationTablePage = tablePage
        pageHeader = tablePage.header
        Dibs.AceGUI.AddHeading(shell, pageHeader, "RCLootCouncil History", helpText.UI_HELP_RC_HISTORY)
      else
        self.reconciliationTablePage = nil
        pageHeader = Dibs.AceGUI.AddScrollableList(shell, tabs, 660) or tabs
        Dibs.AceGUI.AddHeader(shell, pageHeader, "RCLootCouncil History", helpText.UI_HELP_RC_HISTORY)
      end
      if not hasHistoryApi then
        Dibs.AceGUI.AddLabel(shell, pageHeader, "History reconciliation is unavailable until RCLootCouncil exposes its read-only history.", true)
        return
      end
      local seasons = getSeasonList()
      local seasonChoices = {}
      for _, season in ipairs(seasons) do seasonChoices[season.id] = tostring(season.name or season.id) end
      self.reconSeasonId = self.reconSeasonId or currentId
      if not self.reconAliasesText then
        local savedAliases = Dibs.RCLootCouncil.GetReconciliationAliases(self.reconSeasonId) or {}
        self.reconAliasesText = #savedAliases > 0 and table.concat(savedAliases, ", ") or "DIB"
      end
      -- Historical DIB confirmation is deliberately one manual decision:
      -- the Officer adds an annotation and confirms the row as a DIB.
      self.reconMode = "manual"
      self.reconInferFinalStatus = self.reconInferFinalStatus ~= false
      self.reconLimit = self.reconLimit or "200"
      self.reconFromDate = self.reconFromDate or ""
      self.reconToDate = self.reconToDate or ""
      self.reconQuery = self.reconQuery or ""
      self.reconSource = self.reconSource or ""
      local form = Dibs.AceGUI.AddSection(shell, pageHeader, "Search History",
        helpText.UI_HELP_RC_HISTORY_SEARCH_INTRO or "Use exact response labels. Matching trims whitespace and ignores case; it never performs fuzzy matching.")
      local seasonControl = Dibs.AceGUI.AddDibsSelect(shell, form, "Target season", seasonChoices, function(value)
        self.reconSeasonId = value
        local savedAliases = Dibs.RCLootCouncil.GetReconciliationAliases(value) or {}
        self.reconAliasesText = #savedAliases > 0 and table.concat(savedAliases, ", ") or "DIB"
      end, 240, { tooltip = helpText.UI_HELP_RC_HISTORY_SEASON })
      if self.reconSeasonId then Dibs.AceGUI.SetValue(seasonControl, self.reconSeasonId) end
      local aliases = Dibs.AceGUI.AddEditBox(shell, form, "DIB response aliases (comma separated)", function(value) self.reconAliasesText = value or "" end, 500)
      routeFns.setControlText(aliases, self.reconAliasesText)
      Dibs.AceGUI.AttachHelp(aliases, "DIB response aliases", helpText.UI_HELP_RC_HISTORY_ALIASES)
      local historySearch = Dibs.AceGUI.AddEditBox(shell, form,
        helpText.HISTORY_FILTER_SEARCH or "Search history", function(value)
          self.reconQuery = value or ""
        end, 360)
      routeFns.setControlText(historySearch, self.reconQuery)
      Dibs.AceGUI.AttachHelp(historySearch, helpText.HISTORY_FILTER_SEARCH or "Search history",
        helpText.HISTORY_FILTER_SEARCH_HELP or "Search recorded item, player, raid, boss, source, or status details.")
      local historySource = Dibs.AceGUI.AddEditBox(shell, form,
        helpText.HISTORY_FILTER_SOURCE or "Source", function(value)
          self.reconSource = value or ""
        end, 220)
      routeFns.setControlText(historySource, self.reconSource)
      Dibs.AceGUI.AttachHelp(historySource, helpText.HISTORY_FILTER_SOURCE or "Source",
        helpText.HISTORY_FILTER_SEARCH_HELP or "Only recorded source values are searchable.")
      local inferStatus = Dibs.AceGUI.AddCheckBox(shell, form, "Infer missing award status from RC history", self.reconInferFinalStatus, function(value)
        self.reconInferFinalStatus = value == true
      end, 500)
      Dibs.AceGUI.AttachHelp(inferStatus, "Infer missing award status", helpText.UI_HELP_RC_HISTORY_INFER_STATUS)
      local limit = Dibs.AceGUI.AddEditBox(shell, form, "Maximum rows (1-500)", function(value) self.reconLimit = value or "200" end, 150)
      routeFns.setControlText(limit, self.reconLimit)
      Dibs.AceGUI.AttachHelp(limit, "Maximum rows", helpText.UI_HELP_RC_HISTORY_LIMIT)
      local dateRange = Dibs.AceGUI.AddSection(shell, form, "Date range", helpText.UI_HELP_RC_HISTORY_DATE_RANGE)
      local fromDateButton = Dibs.AceGUI.AddButton(shell, dateRange,
        "Start: " .. (self.reconFromDate ~= "" and self.reconFromDate or "Choose date"), function()
          self.reconCalendarTarget = self.reconCalendarTarget == "from" and nil or "from"
          if self.reconCalendarTarget then
            local year, month = parseHistoryDate(self.reconFromDate)
            if not year then local today = date("*t"); year, month = tonumber(today.year), tonumber(today.month) end
            self.reconCalendarYear, self.reconCalendarMonth = year, month
          end
          self:Refresh()
        end, 170)
      local toDateButton = Dibs.AceGUI.AddButton(shell, dateRange,
        "End: " .. (self.reconToDate ~= "" and self.reconToDate or "Choose date"), function()
          self.reconCalendarTarget = self.reconCalendarTarget == "to" and nil or "to"
          if self.reconCalendarTarget then
            local year, month = parseHistoryDate(self.reconToDate)
            if not year then local today = date("*t"); year, month = tonumber(today.year), tonumber(today.month) end
            self.reconCalendarYear, self.reconCalendarMonth = year, month
          end
          self:Refresh()
        end, 170)
      if self.reconFromDate ~= "" or self.reconToDate ~= "" then
        local clearDates = Dibs.AceGUI.AddButton(shell, dateRange, "Clear dates", function()
          self.reconFromDate, self.reconToDate, self.reconCalendarTarget = "", "", nil
          self:Refresh()
        end, 100)
        Dibs.AceGUI.AttachHelp(clearDates, "Clear dates", helpText.UI_HELP_RC_HISTORY_DATE_RANGE)
      end
      Dibs.AceGUI.AddButton(shell, form, helpText.HISTORY_FILTER_CLEAR or "Clear filters", function()
        self.reconQuery, self.reconSource = "", ""
        self.reconFromDate, self.reconToDate, self.reconCalendarTarget = "", "", nil
        self.reconSessionId = nil
        self.reconPage = 1
        self:Refresh()
      end, 140)
      local reconClearFields = {}
      self.reconFilterClearFields = reconClearFields
      local clearableFields = {
        { field = "query", value = self.reconQuery, label = helpText.HISTORY_FILTER_SEARCH or "Search history" },
        { field = "source", value = self.reconSource, label = helpText.HISTORY_FILTER_SOURCE or "Source" },
        { field = "fromDate", value = self.reconFromDate, label = helpText.HISTORY_FILTER_FROM_DATE or "From date" },
        { field = "toDate", value = self.reconToDate, label = helpText.HISTORY_FILTER_TO_DATE or "To date" },
      }
      local activeClearFields = {}
      for _, definition in ipairs(clearableFields) do
        if trimText(definition.value) ~= "" then activeClearFields[#activeClearFields + 1] = definition end
      end
      if #activeClearFields > 0 then
        local clearGroup = Dibs.AceGUI.AddInlineGroup(shell, form)
        for _, definition in ipairs(activeClearFields) do
          local label = string.format(helpText.HISTORY_FILTER_CLEAR_FIELD or "Clear %s", definition.label)
          local button = Dibs.AceGUI.AddButton(shell, clearGroup, label, function()
            if definition.field == "query" then self.reconQuery = ""
            elseif definition.field == "source" then self.reconSource = ""
            elseif definition.field == "fromDate" then
              self.reconFromDate = ""
              if self.reconCalendarTarget == "from" then self.reconCalendarTarget = nil end
            else
              self.reconToDate = ""
              if self.reconCalendarTarget == "to" then self.reconCalendarTarget = nil end
            end
            self.reconSessionId = nil
            self.reconPage = 1
            self.reconSelectedCandidate = nil
            self:Refresh()
          end, 180)
          reconClearFields[definition.field] = button
          Dibs.AceGUI.AddTooltip(button, definition.label, helpText.HISTORY_FILTER_CLEAR_FIELD_HELP)
        end
      end
      Dibs.AceGUI.AttachHelp(fromDateButton, "Start date", helpText.UI_HELP_RC_HISTORY_DATE_RANGE)
      Dibs.AceGUI.AttachHelp(toDateButton, "End date", helpText.UI_HELP_RC_HISTORY_DATE_RANGE)
      if self.reconCalendarTarget then
        local today = date("*t")
        local year = tonumber(self.reconCalendarYear) or tonumber(today.year) or 2026
        local month = tonumber(self.reconCalendarMonth) or tonumber(today.month) or 1
        local weekdayNames = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
        local monthNames = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" }
        local calendar = Dibs.AceGUI.AddSection(shell, dateRange,
          self.reconCalendarTarget == "from" and "Choose start date" or "Choose end date")
        local monthControls = Dibs.AceGUI.AddInlineGroup(shell, calendar)
        Dibs.AceGUI.AddButton(shell, monthControls, "Previous month", function()
          month = month - 1
          if month < 1 then month, year = 12, year - 1 end
          self.reconCalendarYear, self.reconCalendarMonth = year, month
          self:Refresh()
        end, 110)
        Dibs.AceGUI.AddLabel(shell, monthControls, monthNames[month] .. " " .. tostring(year), false)
        Dibs.AceGUI.AddButton(shell, monthControls, "Next month", function()
          month = month + 1
          if month > 12 then month, year = 1, year + 1 end
          self.reconCalendarYear, self.reconCalendarMonth = year, month
          self:Refresh()
        end, 110)
        local weekdayRow = Dibs.AceGUI.AddInlineGroup(shell, calendar)
        for _, weekdayName in ipairs(weekdayNames) do
          local label = Dibs.AceGUI.AddLabel(shell, weekdayRow, weekdayName, false)
          if label and label.SetWidth then label:SetWidth(48) end
          if label and label.SetJustifyH then label:SetJustifyH("CENTER") end
        end
        local monthLengths = { 31, (year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)) and 29 or 28,
          31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
        local firstWeekday = historyCalendarWeekday(year, month, 1)
        local weekCount = math.ceil((firstWeekday + monthLengths[month]) / 7)
        for weekIndex = 0, weekCount - 1 do
          local week = Dibs.AceGUI.AddInlineGroup(shell, calendar)
          for weekdayIndex = 0, 6 do
            local day = weekIndex * 7 + weekdayIndex - firstWeekday + 1
            if day >= 1 and day <= monthLengths[month] then
              local selectedDate = historyCalendarDate(year, month, day)
              Dibs.AceGUI.AddButton(shell, week, tostring(day), function()
                if self.reconCalendarTarget == "from" then self.reconFromDate = selectedDate
                else self.reconToDate = selectedDate end
                self.reconCalendarTarget = nil
                self:Refresh()
              end, 48)
            else
              local blank = Dibs.AceGUI.AddLabel(shell, week, "", false)
              if blank and blank.SetWidth then blank:SetWidth(48) end
            end
          end
        end
      end
      local saveAliases = Dibs.AceGUI.AddButton(shell, form, "Save aliases", function()
        local saved, saveReason = Dibs.RCLootCouncil.SetReconciliationAliases(self.reconSeasonId, self.reconAliasesText, nil)
        self.reconStatus = saved and "Aliases saved." or ("Unable to save aliases: " .. tostring(saveReason or "unknown"))
        self:Refresh()
      end, 120)
      Dibs.AceGUI.AttachHelp(saveAliases, "Save aliases", helpText.UI_HELP_RC_HISTORY_SAVE_ALIASES)
      local searchButton = Dibs.AceGUI.AddButton(shell, form, "Search history (preview)", function()
        local search = Dibs.LogsUI and Dibs.LogsUI.SearchHistory and Dibs.LogsUI.SearchHistory({
          seasonId = self.reconSeasonId, aliases = self.reconAliasesText, mode = self.reconMode, limit = tonumber(self.reconLimit) or 200,
          fromTime = historyDateTimestamp(self.reconFromDate, false),
          toTime = historyDateTimestamp(self.reconToDate, true),
          fromDate = self.reconFromDate, toDate = self.reconToDate,
          query = self.reconQuery, source = self.reconSource,
          inferFinalStatus = self.reconInferFinalStatus,
        }) or { ok = false, reasonCode = "HISTORY_UNAVAILABLE" }
        local session = search.session
        self.reconSessionId = session and session.sessionId or nil
        self.reconStage = search.ok and "review" or "search"
        self.reconSelectedCandidate = nil
        self.reconReason = ""
        self.reconPage = 1
        local filterErrors = {
          HISTORY_INVALID_FROM_DATE = helpText.HISTORY_FILTER_INVALID_FROM_DATE,
          HISTORY_INVALID_TO_DATE = helpText.HISTORY_FILTER_INVALID_TO_DATE,
          HISTORY_INVALID_DATE_RANGE = helpText.HISTORY_FILTER_INVALID_DATE_RANGE,
          HISTORY_DATE_UNAVAILABLE = helpText.HISTORY_FILTER_DATE_UNAVAILABLE,
        }
        self.reconStatus = search.ok and "History scan complete. No ledger or RCLootCouncil history was changed."
          or (filterErrors[search.reasonCode] or ("Unable to search history: " .. tostring(search.reasonCode or "unknown")))
        self:Refresh()
      end, 190)
      Dibs.AceGUI.AttachHelp(searchButton, "Search history (preview)", helpText.UI_HELP_RC_HISTORY_PREVIEW)
      if rcStatus.availability ~= "operational" then
        local availability = Dibs.LogsUI and Dibs.LogsUI.GetReconciliationAvailability and Dibs.LogsUI.GetReconciliationAvailability() or {}
        Dibs.AceGUI.AddLabel(shell, pageHeader, tostring(availability.label or "Unavailable") .. ": " .. tostring(availability.explanation or "History reconciliation is unavailable."), true)
      end
      if self.reconStatus then Dibs.AceGUI.AddLabel(shell, pageHeader, self.reconStatus, true) end
      if not session then return end
      local workflow = Dibs.LogsUI and Dibs.LogsUI.BuildReconciliationView and Dibs.LogsUI.BuildReconciliationView(session.sessionId) or {}
      local summary = workflow.summary or {}
      if workflow.stage == "complete" then
        Dibs.AceGUI.AddHeading(shell, pageHeader, "Reconciliation complete", "Every candidate in this bounded review has a recorded disposition.")
        Dibs.AceGUI.AddLabel(shell, pageHeader, "Confirmed as DIB: " .. tostring(summary.confirmed or 0) .. " | Rejected: " .. tostring(summary.rejected or 0) .. " | Unresolved: " .. tostring(summary.unresolved or 0), true)
      else
        Dibs.AceGUI.AddHeading(shell, pageHeader, "History scan complete", "Review candidates individually. Ambiguous or incomplete evidence cannot be confirmed as a DIB.")
        Dibs.AceGUI.AddLabel(shell, pageHeader, "Rows scanned: " .. tostring(summary.rowsScanned or 0) .. " | Possible Dibs: " .. tostring(summary.possibleDibs or 0) .. " | Ignored: " .. tostring(summary.ignored or 0) .. " | Ambiguous: " .. tostring(summary.ambiguous or 0), true)
      end
      local reviewActions = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
      local editSearch = Dibs.AceGUI.AddButton(shell, reviewActions, "Edit Search", function()
        self.reconSessionId = nil
        self:Refresh()
      end, 120)
      Dibs.AceGUI.AttachHelp(editSearch, "Edit Search", helpText.UI_HELP_RC_HISTORY_SEARCH_INTRO)
      local reviewCandidates = Dibs.AceGUI.AddButton(shell, reviewActions, "Review Candidates", function()
        self.reconStage = "review"
        self:Refresh()
      end, 160)
      Dibs.AceGUI.AttachHelp(reviewCandidates, "History results", helpText.UI_HELP_RC_HISTORY_RESULTS)
      local pageSize = 40
      local candidateCount = #(session.candidates or {})
      local candidateRecords = {}
      local projectedById = {}
      for _, projected in ipairs(workflow.candidates or {}) do projectedById[projected.candidateId] = projected end
      for index = 1, candidateCount do
        local candidate = session.candidates[index]
        local projected = projectedById[candidate.candidateId] or {}
        candidateRecords[#candidateRecords + 1] = {
          date = projected.date or routeFns.formatHistoryDate(candidate.originalAwardTime, candidate.originalAwardTimeText),
          status = projected.status and projected.status.label or "Needs review",
          winner = projected.winner or "Unknown",
          item = projected.item or "Unavailable",
          difficulty = projected.difficulty or "Unavailable",
          encounter = projected.encounter or "Unavailable",
          classification = projected.classification or "unsupported",
          evidence = projected.evidenceSummary or historyReviewLabel(candidate),
          candidate = candidate,
        }
      end
      self.reconPage = math.max(1, tonumber(self.reconPage) or 1)
      self.reconciliationPagination = Dibs.AceGUI.AddPaginationFooter(shell, tablePage, {
        pageSize = pageSize, showPageSize = false,
        onPrevious = function()
          self.reconPage = math.max(1, self.reconPage - 1)
          self:Refresh()
        end,
        onNext = function()
          local _, currentPage, totalPages = Dibs.AceGUI.GetPageSlice(candidateRecords, self.reconPage, pageSize)
          self.reconPage = math.min(totalPages, currentPage + 1)
          self:Refresh()
        end,
      })
      local tableHost = Dibs.AceGUI.Create(shell, "SimpleGroup", tablePage.scroll) or tablePage.scroll
      if tableHost ~= tablePage.scroll then
        if tableHost.SetFullWidth then tableHost:SetFullWidth(true) end
        if tableHost.SetLayout then tableHost:SetLayout("List") end
      end
      local fieldDefinitions = {
        date = { title = "Date / time", width = 150, minWidth = 62, weight = 2,
          tooltip = "Original RCLootCouncil award date and time." },
        status = { title = "Status", width = 100, minWidth = 58, weight = 1,
          tooltip = helpText.UI_HELP_RC_HISTORY_STATUS },
        winner = { title = "Winner", width = 120, minWidth = 68, weight = 2,
          tooltip = helpText.UI_HELP_RC_HISTORY_WINNER },
        item = { title = "Item", width = 170, minWidth = 88, weight = 3,
          tooltip = "Read-only RCLootCouncil item evidence." },
        difficulty = { title = "Difficulty", width = 95, minWidth = 62, weight = 1,
          tooltip = "Recorded raid difficulty." },
        encounter = { title = "Encounter", width = 150, minWidth = 72, weight = 2,
          tooltip = (Dibs.L and Dibs.L.UI_HELP_ENCOUNTER_EVIDENCE) or "Raid instance and boss recorded for this award." },
        location = { title = "Difficulty / encounter", width = 150, minWidth = 92, weight = 2,
          tooltip = "Recorded raid difficulty and encounter." },
        classification = { title = "Classification", width = 125, minWidth = 82, weight = 2,
          tooltip = helpText.UI_HELP_RC_HISTORY_CLASSIFICATION },
        evidence = { title = "Evidence", width = 180, minWidth = 92, weight = 3,
          tooltip = helpText.UI_HELP_RC_HISTORY_EVIDENCE },
        winnerItem = { title = "Winner / item", width = 220, minWidth = 128, weight = 4,
          tooltip = helpText.UI_HELP_RC_HISTORY_WINNER .. " " .. helpText.UI_HELP_RC_HISTORY_EVIDENCE },
        candidate = { title = "Candidate", width = 240, minWidth = 120, weight = 4,
          tooltip = helpText.UI_HELP_RC_HISTORY_WINNER .. " " .. helpText.UI_HELP_RC_HISTORY_EVIDENCE },
        statusClassification = { title = "Status / classification", width = 170, minWidth = 100, weight = 3,
          tooltip = helpText.UI_HELP_RC_HISTORY_STATUS .. " " .. helpText.UI_HELP_RC_HISTORY_CLASSIFICATION },
        review = { title = "Review", width = 90, minWidth = 76, fixed = true, action = true,
          tooltip = helpText.UI_HELP_RC_HISTORY_REVIEW },
      }
      local visibleFieldsByMode = {
        WIDE = { "date", "status", "winner", "item", "difficulty", "encounter", "classification", "evidence", "review" },
        MEDIUM = { "date", "status", "winner", "item", "location", "classification", "evidence", "review" },
        COMPACT = { "date", "winnerItem", "status", "classification", "evidence", "review" },
        NARROW = { "candidate", "statusClassification", "review" },
      }
      local metrics = Dibs.AceGUI.GetLayoutMetrics()
      local renderedMode
      self.ReflowHistoryTable = function(_, force, widthOverride)
        local currentWidth = force ~= false and tonumber(widthOverride) or nil
        if not currentWidth or currentWidth <= 0 then
          currentWidth = tonumber(tablePage.root.frame and tablePage.root.frame.GetWidth
            and tablePage.root.frame:GetWidth()) or 0
        end
        if currentWidth <= 0 then currentWidth = getOfficerContentWidth(frame, shell, frame._historyResizeWidth) end
        if currentWidth <= 0 then currentWidth = getOfficerContentWidth(frame, shell, widthOverride) end
        if currentWidth <= 0 then currentWidth = 760 end
        local currentMode = currentWidth >= 900 and "WIDE"
          or (currentWidth >= 700 and "MEDIUM" or (currentWidth >= 500 and "COMPACT" or "NARROW"))
        if force == false and renderedMode == currentMode then
          tablePage.UpdateViewportHeight()
          return
        end
        local visibleKeys = visibleFieldsByMode[currentMode]
        local columns = {}
        for _, key in ipairs(visibleKeys) do columns[#columns + 1] = fieldDefinitions[key] end
        local pageRows, currentPage, totalPages, rowCount = Dibs.AceGUI.GetPageSlice(
          candidateRecords, self.reconPage, pageSize)
        self.reconPage = currentPage
        if self.reconciliationPagination then
          self.reconPage, totalPages = self.reconciliationPagination.UpdateState(currentPage, rowCount, pageSize)
        end
        Dibs.AceGUI.Clear(tablePage.columnHeader)
        Dibs.AceGUI.Clear(tableHost)
        if #pageRows == 0 then
          Dibs.AceGUI.AddLabel(shell, tableHost,
            helpText.UI_EMPTY_RC_HISTORY_CANDIDATES or "No matching history candidates.", true)
        else
          local displayRows = {}
          for _, record in ipairs(pageRows) do
            local values = {}
            for index, key in ipairs(visibleKeys) do
              if key == "location" then
                values[index] = record.difficulty .. " / " .. record.encounter
              elseif key == "winnerItem" then
                values[index] = record.winner .. " / " .. record.item
              elseif key == "candidate" then
                values[index] = record.date .. " | " .. record.winner .. " | " .. record.item
              elseif key == "statusClassification" then
                values[index] = record.status .. " / " .. record.classification
              elseif key == "review" then
                values[index] = ""
              else
                values[index] = record[key]
              end
            end
            values.candidate = record.candidate
            values.historyDetails = record
            displayRows[#displayRows + 1] = values
          end
          Dibs.AceGUI.AddTable(shell, tableHost, columns, displayRows, 430, function(row)
            if not row.candidate then return nil end
            return { text = "Review", callback = function()
              self.reconSelectedCandidate = row.candidate.candidateId
              self.transferTechnicalExpanded = false
              openHistoryTransfer(session, row.candidate)
            end }
          end, {
            widthHint = currentWidth, allowTableSort = false, hideScrollbarWhenFits = true,
            noScrolling = true, fluidColumns = true, flatBackground = true,
            headerParent = tablePage.columnHeader,
            horizontalPadding = metrics.tableHorizontalPadding,
            scrollbarReserve = metrics.tableScrollbarReserve, columnGap = metrics.tableColumnGap,
            rowHeight = math.max(metrics.rowHeight, metrics.buttonHeight + 8),
            cellTooltip = function(row, index)
              local key = visibleKeys[index]
              local record = row.historyDetails
              if record and (key == "candidate" or key == "winnerItem" or key == "location" or key == "statusClassification") then
                return table.concat({
                  "Date: " .. record.date, "Winner: " .. record.winner, "Item: " .. record.item,
                  "Difficulty: " .. record.difficulty, "Encounter: " .. record.encounter,
                  "Status: " .. record.status, "Classification: " .. record.classification,
                  "Evidence: " .. record.evidence,
                }, "\n")
              end
              return fieldDefinitions[key] and fieldDefinitions[key].tooltip
            end,
            emptyText = helpText.UI_EMPTY_RC_HISTORY_CANDIDATES or "No matching history candidates.",
            contextMenu = function(row)
              if not row or not row.candidate then return nil end
              local candidate = row.candidate
              local entries = {
                { text = "Review transfer", callback = function()
                  self.transferTechnicalExpanded = false
                  openHistoryTransfer(session, candidate)
                end },
                { text = "Show technical evidence", callback = function()
                  self.transferTechnicalExpanded = true
                  openHistoryTransfer(session, candidate)
                end },
              }
              if Dibs.EncounterJournal and type(Dibs.EncounterJournal.OpenLootItem) == "function" then
                entries[#entries + 1] = { text = "Open Adventure Guide", callback = function() Dibs.EncounterJournal.OpenLootItem(candidate) end }
              end
              return entries
            end,
          })
        end
        self.historyVisibleFields = visibleKeys
        self.historyTableColumns = columns
        self.historyLayoutMode = currentMode
        tablePage.UpdateViewportHeight()
        renderedMode = currentMode
      end
      self:ReflowHistoryTable(true)
      if shell.AddResizeHandler and not self._historyResizeHandlerInstalled then
        self._historyResizeHandlerInstalled = true
        shell:AddResizeHandler(function(_, width)
          if self.activeTab ~= "history" and self.activeTab ~= "reconciliation" then return end
          if type(self.ReflowHistoryTable) == "function" then self:ReflowHistoryTable(false, width) end
        end)
      end
      return
    end

    if self.activeTab == "announcements" then
      local helpText = Dibs.L or {}
      local templates = Dibs.PreDibs.GetAnnouncementTemplates()
      local announcementSettings = Dibs.PreDibs.GetAnnouncementSettings()
      Dibs.AceGUI.AddHeading(shell, tabs, "Announcements", helpText.UI_HELP_ANNOUNCEMENT_CHANNELS)
      self.announcementPreview, self.preDibTemplateInput, self.reminderTemplateInput = nil, nil, nil
      local category = self.announcementPage
      if category ~= "templates" and category ~= "channels" and category ~= "preview" then category = "templates" end
      self.announcementPage = category
      local categoryTabs = Dibs.AceGUI.AddTabs(shell, {
        { text = helpText.UI_TAB_TEMPLATES or "Templates", value = "templates", description = helpText.UI_TAB_TEMPLATES_HELP },
        { text = helpText.UI_TAB_DELIVERY_CHANNELS or "Delivery Channels", value = "channels", description = helpText.UI_TAB_DELIVERY_CHANNELS_HELP },
        { text = helpText.UI_TAB_PREVIEW or "Preview", value = "preview", description = helpText.UI_TAB_PREVIEW_HELP },
      }, function(value)
        if value ~= self.announcementPage then
          self.announcementPage = value
          self:Refresh()
        end
      end, tabs, category)
      if not categoryTabs then
        Dibs.AceGUI.AddLabel(shell, tabs, helpText.UI_TAB_UNAVAILABLE or "Categories unavailable.", true)
        return
      end
      self.announcementTabs = categoryTabs
      local page = Dibs.AceGUI.AddScrollableList(shell, categoryTabs, 700, 100) or categoryTabs
      renderSetupPageHelp(shell, page, self, routeDB)
      if category == "templates" then
      local templateSection = Dibs.AceGUI.AddSection(shell, page, "Message templates",
        "Edit the messages used for Pre-Dibs and raid reminders.")
      Dibs.AceGUI.AddLabel(shell, templateSection,
        "Variables: %player %item %itemID %difficulty %mode %status %season %date %time %requestID %source %channel", true)
      self.preDibTemplateInput = Dibs.AceGUI.AddEditBox(shell, templateSection, "Pre-Dib announcement", function(value)
        local currentTemplates = Dibs.PreDibs.GetAnnouncementTemplates()
        Dibs.PreDibs.SetAnnouncementTemplates(value, currentTemplates.reminder)
      end, 520)
      routeFns.setControlText(self.preDibTemplateInput, templates.preDib)
      self.reminderTemplateInput = Dibs.AceGUI.AddEditBox(shell, templateSection, "Raid reminder", function(value)
        local currentTemplates = Dibs.PreDibs.GetAnnouncementTemplates()
        Dibs.PreDibs.SetAnnouncementTemplates(currentTemplates.preDib, value)
      end, 520)
      routeFns.setControlText(self.reminderTemplateInput, templates.reminder)
      Dibs.AceGUI.AddButton(shell, templateSection, "Reset templates", function()
        Dibs.PreDibs.SetAnnouncementTemplates(DEFAULT_PREDIB_TEMPLATE, DEFAULT_REMINDER_TEMPLATE)
        self:Refresh()
      end, 120)
      elseif category == "channels" then
      local channelSection = Dibs.AceGUI.AddSection(shell, page, "Delivery channels",
        helpText.UI_HELP_ANNOUNCEMENT_CHANNELS)
      local channelRow = Dibs.AceGUI.AddInlineGroup(shell, channelSection)
      self.publicAnnouncementChannel = Dibs.AceGUI.AddDropdown(shell, channelRow, "Public pre-dib announce channel", ANNOUNCEMENT_CHANNEL_VALUES, function(value)
        local announcementState = Dibs.PreDibs.GetAnnouncementSettings()
        Dibs.PreDibs.SetAnnouncementChannels(value, announcementState.officerChannel)
      end, 180)
      Dibs.AceGUI.SetValue(self.publicAnnouncementChannel, announcementSettings.publicChannel)
      Dibs.AceGUI.AddTooltip(self.publicAnnouncementChannel, "Public announcement channel", helpText.UI_HELP_ANNOUNCEMENT_CHANNELS)
      self.officerAnnouncementChannel = Dibs.AceGUI.AddDropdown(shell, channelRow, "Officer pre-dib announce channel", ANNOUNCEMENT_CHANNEL_VALUES, function(value)
        local announcementState = Dibs.PreDibs.GetAnnouncementSettings()
        Dibs.PreDibs.SetAnnouncementChannels(announcementState.publicChannel, value)
      end, 180)
      Dibs.AceGUI.SetValue(self.officerAnnouncementChannel, announcementSettings.officerChannel)
      Dibs.AceGUI.AddTooltip(self.officerAnnouncementChannel, "Officer announcement channel", helpText.UI_HELP_ANNOUNCEMENT_CHANNELS)
      else
      local previewSection = Dibs.AceGUI.AddSection(shell, page, "Preview",
        "Check how the current templates will appear in chat.")
      local sample = {
        playerName = Dibs.GetPlayerName and Dibs.GetPlayerName() or "Player-Realm",
        itemName = "Example item", itemID = 12345, difficulty = "Mythic", modeAtCreation = "WILD_OPEN",
        status = "confirmed", seasonId = currentId or "Current season", requestId = "example-request",
        source = "Officer UI preview",
      }
      local preDib = Dibs.PreDibs.FormatAnnouncement(templates.preDib, sample)
      local reminder = Dibs.PreDibs.FormatAnnouncement(templates.reminder, { source = "Raid reminder" })
      self.announcementPreview = Dibs.AceGUI.AddLabel(shell, previewSection, "Pre-Dib: " .. preDib .. "\nReminder: " .. reminder, true)
      local channelActions = Dibs.AceGUI.AddInlineGroup(shell, previewSection)
      Dibs.AceGUI.AddButton(shell, channelActions, "Test public channel", function()
        local settings = Dibs.PreDibs.GetAnnouncementSettings()
        local ok, reason = Dibs.PreDibs.SendTestAnnouncement(settings.publicChannel, "Public")
        if ok then
          Dibs.Message("Public announcement test sent.", { chat = false })
        else
          Dibs.Message((reason == "RAID_DIBS_NOT_JOINED" or reason == "RAID_DIBS_UNAVAILABLE")
            and "Raid Dibs is not joined on this character."
            or ("Public announcement channel is unavailable (" .. tostring(reason) .. ")."))
        end
      end, 150)
      Dibs.AceGUI.AddButton(shell, channelActions, "Test officer channel", function()
        local settings = Dibs.PreDibs.GetAnnouncementSettings()
        local ok, reason = Dibs.PreDibs.SendTestAnnouncement(settings.officerChannel, "Officer")
        if ok then
          Dibs.Message("Officer announcement test sent.", { chat = false })
        else
          Dibs.Message((reason == "RAID_DIBS_NOT_JOINED" or reason == "RAID_DIBS_UNAVAILABLE")
            and "Raid Dibs is not joined on this character."
            or ("Officer announcement channel is unavailable (" .. tostring(reason) .. ")."))
        end
      end, 150)
      end
      return
    end

    if self.activeTab == "lootTypes" then
      local contextStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      local optionsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      local options = Dibs.RCOptions.GetLootTypeOptions()
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "loot-rules-option-tree", optionsStartedAt)
      end
      local policy = options and options.types
      local lootRules = Dibs.LootRules
      local authority, authorityStatus, authorityDetail
      local draft, draftReason
      local ruleStateStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      if lootRules then
        local getAuthorityRules = lootRules.GetAuthorityRulesSnapshot or lootRules.GetAuthoritySnapshot
        authority, authorityStatus, authorityDetail = getAuthorityRules(routeDB)
        draft, draftReason = lootRules.GetDraftSnapshot(routeDB)
      end
      local status = { status = "UNAVAILABLE" }
      if lootRules and lootRules.GetStatusWithAuthoritySnapshot then
        status = lootRules.GetStatusWithAuthoritySnapshot(authority, authorityStatus, authorityDetail, routeDB)
      elseif lootRules and lootRules.GetStatus then
        status = lootRules.GetStatus()
      end
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "loot-rules-state-snapshot", ruleStateStartedAt)
      end
      local permissionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      local isGM = Dibs.Permissions and Dibs.Permissions.IsGM and Dibs.Permissions.IsGM() == true
      local canEditDraft = Dibs.RCOptions and Dibs.RCOptions.CanEditDibsSettings
        and Dibs.RCOptions.CanEditDibsSettings() == true
      local buttonTemplateValues = Dibs.RCOptions and Dibs.RCOptions.GetButtonTemplateValues
        and Dibs.RCOptions.SetButtonTemplateAssignment and Dibs.RCOptions.GetButtonTemplateValues(routeDB) or nil
      local buttonTemplateLabels = {}
      for _, label in pairs(buttonTemplateValues or {}) do
        buttonTemplateLabels[#buttonTemplateLabels + 1] = tostring(label)
      end
      local buttonTemplateWidth = Dibs.AceGUI.GetContentSizedActionWidth(buttonTemplateLabels, 110)
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "loot-rules-permission-and-template", permissionStartedAt)
      end
      local strings = Dibs.L or {}
      local statusText = {
        GUILD_LOOT_RULES_READY = strings.LOOT_RULES_STATUS_READY or "Guild Loot Rules are active.",
        GUILD_LOOT_RULES_NOT_CONFIGURED = strings.LOOT_RULES_STATUS_NOT_CONFIGURED or "Guild Loot Rules have not been adopted.",
        LOCAL_LEGACY_ONLY = strings.LOOT_RULES_STATUS_LOCAL_ONLY or "Only local pre-existing Loot Rules are available.",
        GUILD_LOOT_RULES_SYNC_BEHIND = strings.LOOT_RULES_STATUS_SYNC_BEHIND or "Guild Loot Rules are not synchronized yet.",
        GUILD_LOOT_RULES_INCOMPATIBLE = strings.LOOT_RULES_STATUS_INCOMPATIBLE or "Guild Loot Rules cannot be read by this client.",
        UNAVAILABLE = strings.LOOT_RULES_STATUS_UNAVAILABLE or "Loot Rules are unavailable.",
      }
      local failureText = {
        CURRENT_GUILD_MASTER_REQUIRED = strings.LOOT_RULES_GM_ONLY or "Only the Guild Master can change guild Loot Rules.",
        SYNC_UNAVAILABLE = strings.LOOT_RULES_SYNC_ERROR or "Synchronization is unavailable. The previous guild rules remain active.",
        GUILD_LOOT_RULES_ALREADY_ADOPTED = strings.LOOT_RULES_ALREADY_ADOPTED or "Guild Loot Rules are already adopted.",
        GUILD_LOOT_RULES_NOT_CONFIGURED = strings.LOOT_RULES_NOT_ADOPTED or "Adopt guild Loot Rules before publishing changes.",
        GUILD_LOOT_RULES_UNAVAILABLE = strings.LOOT_RULES_STATUS_UNAVAILABLE or "Loot Rules are unavailable.",
      }
      local function failureMessage(reason)
        return failureText[reason] or (strings.LOOT_RULES_GENERIC_ERROR or "Review the Loot Rules and try again.")
      end
      local tone = status.status == "GUILD_LOOT_RULES_READY" and "success" or "warning"
      Dibs.Midnight.AddStatusBadge(shell, tabs, tone, statusText[status.status] or statusText.UNAVAILABLE)
      if authority then
        Dibs.AceGUI.AddLabel(shell, tabs,
          strings.LOOT_RULES_MANAGED_READ_ONLY or "Managed by guild Loot Rules", true)
      elseif status.status == "LOCAL_LEGACY_ONLY" then
        Dibs.AceGUI.AddLabel(shell, tabs,
          strings.LOOT_RULES_LOCAL_HELP or "These values remain local until the Guild Master reviews and adopts them.", true)
      else
        Dibs.AceGUI.AddLabel(shell, tabs,
          strings.LOOT_RULES_REVIEW_HELP or "Review the complete local draft before the Guild Master adopts it.", true)
      end
      local projection = Dibs.RCLootCouncil and Dibs.RCLootCouncil.GetConfigProjectionStatus
        and Dibs.RCLootCouncil.GetConfigProjectionStatus() or { addonFound = false, additional = {} }
      if projection.addonFound ~= true then
        Dibs.AceGUI.AddLabel(shell, tabs,
          strings.LOOT_RULES_RC_UNAVAILABLE or "RCLootCouncil is not loaded. Standalone Dibs remains available.", true)
      else
        Dibs.AceGUI.AddLabel(shell, tabs,
          strings.LOOT_RULES_RC_PROJECTION or "The Dibs response button follows the active guild rule for each supported type.", true)
        local default = projection.default
        Dibs.AceGUI.AddLabel(shell, tabs,
          (strings.LOOT_RULES_RC_STATUS or "Default response set:") .. " "
            .. ((default and default.buttonDibIndex and default.responseDibIndex)
              and (strings.LOOT_RULES_RC_READY or "Dibs ready")
              or (strings.LOOT_RULES_RC_WAITING or "Waiting for RCLootCouncil")), true)
      end

      Dibs.AceGUI.AddHeading(shell, tabs,
        strings.LOOT_RULES_SECTION_TITLE or "Loot type rules",
        strings.LOOT_RULES_SECTION_HELP or "Guild policy controls both Dibs response buttons and Adventure Guide eligibility.")
      if canEditDraft then
        Dibs.AceGUI.AddHeader(shell, tabs,
          strings.LOOT_RULES_PRESET_TITLE or "Quick presets",
          strings.LOOT_RULES_PRESET_HELP or "These actions update the draft only; adopt or publish below to activate them.")
        local presets = Dibs.AceGUI.AddInlineGroup(shell, tabs)
        local function applyPreset(option)
          if option and type(option.func) == "function" then
            option.func()
            self:Refresh()
          end
        end
        Dibs.AceGUI.AddButton(shell, presets,
          strings.LOOT_RULES_ENABLE_ALL or "Enable all loot types", function()
            applyPreset(options and options.enable)
          end, 180)
        Dibs.AceGUI.AddButton(shell, presets,
          strings.LOOT_RULES_DEFAULT_ONLY or "Default loot type only", function()
            applyPreset(options and options.disable)
          end, 190)
      end
      self.lootTypeControls = {}
      self.rcLootTypeControls = {}
      self.rcLootTemplateControls = {}
      local values = policy and policy.values and policy.values() or {}
      local supportedKeys = lootRules and lootRules.GetSupportedTypes and lootRules.GetSupportedTypes() or {}
      local keys = {}
      for _, typeKey in ipairs(supportedKeys) do
        local label = tostring(values[typeKey] or typeKey)
        if string.upper(tostring(typeKey)) ~= "COSMETIC" and not label:match("%(RCLC slot%)$") then
          keys[#keys + 1] = typeKey
        end
      end
      local templateAssignments = {}
      if Dibs.RCOptions and Dibs.RCOptions.GetButtonTemplateAssignments then
        local assignmentsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
          and Dibs.UIRenderStats.Begin(false)
        templateAssignments = Dibs.RCOptions.GetButtonTemplateAssignments(keys, routeDB) or {}
        if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
          Dibs.UIRenderStats.Record("Officer data", "loot-rules-template-assignment-snapshot", assignmentsStartedAt)
        end
      end
      local visibleRules = authority and authority.types
        or (status.status == "LOCAL_LEGACY_ONLY" or status.status == "GUILD_LOOT_RULES_NOT_CONFIGURED")
          and draft and draft.types or nil
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "loot-rules-context", contextStartedAt)
      end
      local scroll = (tabs and (tabs.type == "ScrollFrame" or tabs.kind == "ScrollFrame")) and tabs
        or Dibs.AceGUI.AddScrollableList(shell, tabs, 540) or tabs
      self.lootRulesScroll = scroll
      self.lootRulesMinimumWindowWidth = shell.layout and shell.layout.minWidth
      self.lootRulesCards = {}
      local layoutState = { mode = lootRulesLayoutMode(getOfficerContentWidth(frame, shell)) }
      local responsiveTargets = {}
      local enabledText = strings.LOOT_RULES_ENABLED or "Enabled"
      local disabledText = strings.LOOT_RULES_DISABLED or "Disabled"
      local guildTitle = strings.LOOT_RULES_GROUP_GUILD or "Guild"
      local draftTitle = strings.LOOT_RULES_GROUP_DRAFT or "Draft"
      local localTitle = strings.LOOT_RULES_GROUP_LOCAL or "Local"
      local rcTitle = strings.LOOT_RULES_FIELD_RC or "RC"
      local guideTitle = strings.LOOT_RULES_COLUMN_GUIDE or "Adventure Guide"
      local templateTitle = strings.LOOT_RULES_TEMPLATE_LABEL or "Button template"
      local templateHelp = strings.LOOT_RULES_TEMPLATE_HELP
        or "Selects the RCLootCouncil response buttons for this loot type."

      local function decision(value)
        return value == true and enabledText or disabledText
      end

      local function readOnlyValue(parent, label, value, wideColumnIndex)
        if not parent then return nil end
        local control = Dibs.AceGUI.AddLabel(shell, parent, label .. ": " .. decision(value), not wideColumnIndex)
        if control and wideColumnIndex then
          responsiveTargets[#responsiveTargets + 1] = {
            widget = control, kind = "field", index = wideColumnIndex,
          }
        end
        return control
      end

      local function lootTypeDescription(typeKey)
        if Dibs.RCOptions and Dibs.RCOptions.GetLootTypeDescription then
          return Dibs.RCOptions.GetLootTypeDescription(typeKey)
        end
        return strings.LOOT_TYPE_HELP_OTHER or "Other eligible loot that does not match a more specific type."
      end

      local function addLootTypeLabel(parent, typeKey, wideColumnIndex)
        local labelText = tostring(values[typeKey] or typeKey)
        local label = Dibs.AceGUI.AddLabel(shell, parent, labelText, not wideColumnIndex)
        if label then Dibs.AceGUI.AddTooltip(label, labelText, lootTypeDescription(typeKey)) end
        if label and wideColumnIndex then
          responsiveTargets[#responsiveTargets + 1] = {
            widget = label, kind = "field", index = wideColumnIndex,
          }
        end
        return label
      end

      local function addDraftCheckbox(parent, typeKey, field, label, wideColumnIndex)
        if not parent then return nil end
        local draftRule = draft and draft.types[typeKey] or (visibleRules and visibleRules[typeKey])
        local control = Dibs.AceGUI.AddCheckBox(shell, parent, label,
          draftRule and draftRule[field] == true, function(value)
            local changed, reason = lootRules.SetDraftValue(typeKey, field, value == true)
            if not changed then self:SetStatus(tostring(reason)); return end
            self:Refresh()
          end, wideColumnIndex and 120 or nil)
        if control and wideColumnIndex then
          responsiveTargets[#responsiveTargets + 1] = {
            widget = control, kind = "field", index = wideColumnIndex,
          }
        end
        if field == "rclootcouncil" then
          self.rcLootTypeControls[typeKey] = control
        else
          self.lootTypeControls[typeKey] = control
        end
        return control
      end

      local function addDraftTemplateAssignment(parent, typeKey, showLabel, wideColumnIndex)
        if not parent or not Dibs.RCOptions or not buttonTemplateValues
          or not Dibs.RCOptions.SetButtonTemplateAssignment then return nil end
        local values = buttonTemplateValues
        local selected = templateAssignments[typeKey]
          or Dibs.RCOptions.GetButtonTemplateAssignment(typeKey)
        local wideLayout = layoutState.mode == "WIDE"
        local control = Dibs.AceGUI.AddDropdown(shell, parent,
          showLabel and templateTitle or (wideLayout and "" or templateTitle), values, function(templateId)
          local assigned, reason = Dibs.RCOptions.SetButtonTemplateAssignment(typeKey, templateId)
          if not assigned then self:SetStatus(tostring(reason)); return end
          self:Refresh()
        end, wideLayout and buttonTemplateWidth or (wideColumnIndex and 120 or 220))
        if control then
          Dibs.AceGUI.SetValue(control, selected)
          if type(control.SetText) == "function" then control:SetText(values[selected] or selected) end
          Dibs.AceGUI.SetDisabled(control,
            not canEditDraft)
          Dibs.AceGUI.AddTooltip(control, templateTitle, templateHelp)
          self.rcLootTemplateControls[typeKey] = control
          if wideColumnIndex then
            responsiveTargets[#responsiveTargets + 1] = {
              widget = control, kind = "contentField", index = wideColumnIndex,
              preferredWidth = buttonTemplateWidth,
            }
          end
        end
        return control
      end

      local function addMediumBlock(parent, title, split)
        local block = Dibs.AceGUI.Create(shell, "InlineGroup", parent)
        if block then
          if block.SetLayout then block:SetLayout("List") end
          if block.SetTitle then block:SetTitle(title) end
          if split then
            responsiveTargets[#responsiveTargets + 1] = { widget = block, kind = "split" }
          elseif block.SetFullWidth then
            block:SetFullWidth(true)
          end
        end
        return block
      end

      local function addGuildFields(parent, rule)
        readOnlyValue(parent, rcTitle, rule and rule.rclootcouncil)
        readOnlyValue(parent, guideTitle, rule and rule.adventureGuide)
      end

      local function addDraftFields(parent, typeKey)
        addDraftCheckbox(parent, typeKey, "rclootcouncil", rcTitle)
        addDraftTemplateAssignment(parent, typeKey)
        addDraftCheckbox(parent, typeKey, "adventureGuide", guideTitle)
      end

      local function addLocalFields(parent, rule)
        if not rule then return end
        readOnlyValue(parent, rcTitle, rule.rclootcouncil)
        readOnlyValue(parent, guideTitle, rule.adventureGuide)
      end

      local function addMediumType(typeKey)
        local row = Dibs.AceGUI.AddInlineGroup(shell, scroll)
        addLootTypeLabel(row, typeKey)
        local blocks = Dibs.AceGUI.AddInlineGroup(shell, row)
        local rule = visibleRules and visibleRules[typeKey]
        if authority then
          local guildBlock = addMediumBlock(blocks, guildTitle, canEditDraft)
          addGuildFields(guildBlock, rule)
        elseif not canEditDraft then
          addLocalFields(addMediumBlock(blocks, localTitle, false), rule)
        end
        if canEditDraft then
          local draftBlock = addMediumBlock(blocks, draftTitle, authority ~= nil)
          addDraftFields(draftBlock, typeKey)
        else
          local templateBlock = addMediumBlock(blocks, templateTitle, false)
          addDraftTemplateAssignment(templateBlock, typeKey)
        end
      end

      local function addNarrowType(typeKey)
        local card = Dibs.AceGUI.AddSection(shell, scroll,
          tostring(values[typeKey] or typeKey), lootTypeDescription(typeKey))
        if not card then return end
        self.lootRulesCards[typeKey] = card
        local rule = visibleRules and visibleRules[typeKey]
        if authority then
          addGuildFields(Dibs.AceGUI.AddSection(shell, card, guildTitle), rule)
        end
        if canEditDraft then
          addDraftFields(Dibs.AceGUI.AddSection(shell, card, draftTitle), typeKey)
        elseif not authority then
          addLocalFields(Dibs.AceGUI.AddSection(shell, card, localTitle), rule)
        end
        if not canEditDraft then
          addDraftTemplateAssignment(Dibs.AceGUI.AddSection(shell, card, templateTitle), typeKey)
        end
      end

      local function wideHeaders()
        -- The loot-type name sits above each outlined row, like Rank Rules.
        layoutState.columnCount = authority and canEditDraft and 5 or 3
      end

      local function addWideType(typeKey)
        local rule = visibleRules and visibleRules[typeKey]
        local title = tostring(values[typeKey] or typeKey)
        -- Match Rank Rules: the loot type titles the bordered section, while
        -- its controls stay together in one compact horizontal row.
        local card = Dibs.AceGUI.AddSection(shell, scroll, title, lootTypeDescription(typeKey))
        local row = Dibs.AceGUI.AddInlineGroup(shell, card)
        self.lootRulesCards[typeKey] = card
        if authority and canEditDraft then
          readOnlyValue(row, strings.LOOT_RULES_COLUMN_GUILD_RC or (guildTitle .. " " .. rcTitle), rule and rule.rclootcouncil, 1)
          addDraftCheckbox(row, typeKey, "rclootcouncil", strings.LOOT_RULES_COLUMN_DRAFT_RC or (draftTitle .. " " .. rcTitle), 2)
          addDraftTemplateAssignment(row, typeKey, false, 3)
          readOnlyValue(row, strings.LOOT_RULES_COLUMN_GUILD_GUIDE or (guildTitle .. " " .. guideTitle), rule and rule.adventureGuide, 4)
          addDraftCheckbox(row, typeKey, "adventureGuide", strings.LOOT_RULES_COLUMN_DRAFT_GUIDE or (draftTitle .. " " .. guideTitle), 5)
        elseif authority then
          readOnlyValue(row, guildTitle .. " " .. rcTitle, rule and rule.rclootcouncil, 1)
          addDraftTemplateAssignment(row, typeKey, false, 2)
          readOnlyValue(row, guildTitle .. " " .. guideTitle, rule and rule.adventureGuide, 3)
        elseif canEditDraft then
          addDraftCheckbox(row, typeKey, "rclootcouncil", draftTitle .. " " .. rcTitle, 1)
          addDraftTemplateAssignment(row, typeKey, false, 2)
          addDraftCheckbox(row, typeKey, "adventureGuide", draftTitle .. " " .. guideTitle, 3)
        else
          readOnlyValue(row, rcTitle, rule and rule.rclootcouncil, 1)
          addDraftTemplateAssignment(row, typeKey, false, 2)
          readOnlyValue(row, guideTitle, rule and rule.adventureGuide, 3)
        end
      end

      local function updateWidths(contentWidth)
        local widths = {}
        local count = layoutState.columnCount or 0
        if count > 0 then
          -- The width comes from the Officer content host, while these cells
          -- live inside both the scroll frame and an InlineGroup card. Reserve
          -- space for those insets and Flow gaps so the final column does not
          -- wrap under the first column on Retail.
          local usable = math.max(1, contentWidth - count * 12 - 32)
          local proportions = count == 5 and { 0.17, 0.19, 0.25, 0.18, 0.21 }
            or count == 3 and { 0.30, 0.38, 0.32 }
            or nil
          if proportions then
            for index, proportion in ipairs(proportions) do widths[index] = usable * proportion end
          else
            local first = 0.40
            widths[1] = usable * first
            for index = 2, count do widths[index] = usable * ((1 - first) / (count - 1)) end
          end
        end
        for _, target in ipairs(responsiveTargets) do
          local width = target.kind == "field" and widths[target.index] and math.max(96, widths[target.index] - 12)
            or target.kind == "contentField" and widths[target.index]
              and math.max(96, math.min(widths[target.index] - 12, target.preferredWidth or 96))
            or target.kind == "split" and math.max(1, (contentWidth - 16) / 2)
            or nil
          if width and target.widget and target.widget.SetWidth then target.widget:SetWidth(width) end
        end
        self.lootRulesColumnWidths = widths
        self.lootRulesColumnCount = count
        self.lootRulesAvailableWidth = contentWidth
      end

      local function buildRows()
        local rowsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
          and Dibs.UIRenderStats.Begin(false)
        local resetStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
          and Dibs.UIRenderStats.Begin(false)
        local resizeOffset = scroll._dibsResizeOffset
        Dibs.AceGUI.Clear(scroll)
        if resizeOffset then
          scroll._dibsShell = shell
          scroll._dibsResizeOffset = resizeOffset
          shell._dibsResponsiveScrolls = shell._dibsResponsiveScrolls or {}
          local registered = false
          for _, registeredScroll in ipairs(shell._dibsResponsiveScrolls) do
            if registeredScroll == scroll then registered = true end
          end
          if not registered then
            shell._dibsResponsiveScrolls[#shell._dibsResponsiveScrolls + 1] = scroll
          end
        end
        responsiveTargets = {}
        layoutState.columnCount = 0
        self.lootRulesCards = {}
        self.lootTypeControls = {}
        self.rcLootTypeControls = {}
        if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
          Dibs.UIRenderStats.Record("Officer data", "loot-rules-content-reset", resetStartedAt)
        end
        -- Responsive rebuilds release every child of this viewport. Compose
        -- guidance after that reset so it survives both mount and resize.
        renderSetupPageHelp(shell, scroll, self, routeDB)
        local cardsStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
          and Dibs.UIRenderStats.Begin(false)
        if layoutState.mode == "WIDE" then wideHeaders() end
        for _, typeKey in ipairs(keys) do
          if layoutState.mode == "WIDE" then
            addWideType(typeKey)
          elseif layoutState.mode == "MEDIUM" then
            addMediumType(typeKey)
          else
            addNarrowType(typeKey)
          end
        end
        if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
          Dibs.UIRenderStats.Record("Officer data",
            "loot-rules-card-loop-" .. string.lower(layoutState.mode or "unknown"), cardsStartedAt)
          Dibs.UIRenderStats.Record("Officer data", "loot-rules-row-build", rowsStartedAt)
        end
      end

      local function reflow(contentWidth)
        contentWidth = math.max(1, tonumber(contentWidth) or self.lootRulesAvailableWidth or 1)
        local nextMode = lootRulesLayoutMode(contentWidth)
        if nextMode ~= layoutState.mode then
          local scrollStatus = scroll.status or scroll.localstatus
          local scrollValue = tonumber(scrollStatus and scrollStatus.scrollvalue) or 0
          layoutState.mode = nextMode
          self.lootRulesLayoutMode = nextMode
          buildRows()
          if scroll.DoLayout then scroll:DoLayout() end
          if scroll.SetScroll then
            pcall(scroll.SetScroll, scroll, scrollValue)
          else
            scroll.localstatus = scroll.localstatus or {}
            scroll.localstatus.scrollvalue = scrollValue
          end
        end
        updateWidths(contentWidth)
        if scroll.DoLayout then scroll:DoLayout() end
        if scroll.FixScroll then scroll:FixScroll() end
        self.lootRulesLayoutMode = nextMode
      end

      self.lootRulesResize = reflow
      self.lootRulesLayoutMode = layoutState.mode
      buildRows()
      local layoutStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      reflow(getOfficerContentWidth(frame, shell))
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "loot-rules-initial-layout", layoutStartedAt)
      end

      local footer = Dibs.AceGUI.AddInlineGroup(shell, self.mountedPageHost or tabs)
      self.lootRulesFooter = footer
      if isGM and not authority and status.status ~= "GUILD_LOOT_RULES_INCOMPATIBLE"
        and status.status ~= "UNAVAILABLE" then
        Dibs.AceGUI.AddButton(shell, footer,
          strings.LOOT_RULES_ADOPT or "Adopt reviewed Loot Rules", function()
            local adopted, reason = lootRules.Adopt()
            self:SetStatus(adopted and (strings.LOOT_RULES_ADOPTED or "Guild Loot Rules adopted.")
              or ((strings.LOOT_RULES_ACTION_FAILED or "Guild Loot Rules action failed. ") .. failureMessage(reason)),
              adopted and "success" or "danger")
            self:Refresh()
          end, 240)
      elseif isGM and authority and lootRules.HasDraftChanges() then
            Dibs.AceGUI.AddButton(shell, footer,
          strings.LOOT_RULES_PUBLISH or "Publish Loot Rules changes", function()
            local published, reason = lootRules.PublishDraft()
            self:SetStatus(published and (strings.LOOT_RULES_PUBLISHED or "Guild Loot Rules published.")
              or ((strings.LOOT_RULES_PUBLISH_FAILED or "GUILD PUBLISH FAILED. ") .. failureMessage(reason)))
            self:Refresh()
          end, 240)
      elseif not authority and not isGM then
            Dibs.AceGUI.AddLabel(shell, footer,
          strings.LOOT_RULES_GM_ADOPTION_ONLY or "Only the Guild Master can adopt guild Loot Rules.", true)
      end
      return
    end
    if self.activeTab == "debug" then
      self.debugControls = {}
      Dibs.AceGUI.AddHeading(shell, tabs, "Debug", "Adjust module verbosity and open diagnostic logs.")
      self.guildScopeLabel = Dibs.AceGUI.AddLabel(shell, tabs,
        "Guild sync scope: " .. tostring(Dibs.GetGuildKey and Dibs.GetGuildKey() or "unknown"), true)
      local channelTest = Dibs.AceGUI.AddSection(shell, tabs, "Transport channel test",
        "An accepted send is only queued. Replying clients must have Developer Mode enabled; a matching remote ACK confirms probe receipt, not data sync. A timeout cannot distinguish offline, incompatible, or game-filtered traffic.")
      local testChannel = self.channelTestChannel or "GUILD"
      local channelOptions = {
        GUILD = "Guild", OFFICER = "Guild officers", RAID = "Raid", PARTY = "Party",
        INSTANCE_CHAT = "Instance group", WHISPER = "Whisper", CHANNEL = "Custom joined channel",
      }
      self.channelTestSelector = Dibs.AceGUI.AddDropdown(shell, channelTest, "Channel", channelOptions, function(value)
        self.channelTestChannel = value
        self:Refresh()
      end, 220)
      Dibs.AceGUI.SetValue(self.channelTestSelector, testChannel)
      if testChannel == "WHISPER" then
        self.channelTestTargetInput = Dibs.AceGUI.AddEditBox(shell, channelTest, "Guild member target", function(value)
          self.channelTestTarget = value or ""
        end, 260)
        Dibs.AceGUI.SetValue(self.channelTestTargetInput, self.channelTestTarget or "")
      elseif testChannel == "CHANNEL" then
        self.channelTestCustomChannelInput = Dibs.AceGUI.AddEditBox(shell, channelTest, "Joined channel name", function(value)
          self.channelTestCustomChannelName = value or ""
        end, 260)
        Dibs.AceGUI.SetValue(self.channelTestCustomChannelInput, self.channelTestCustomChannelName or "")
      end
      self.channelTestRunButton = Dibs.AceGUI.AddButton(shell, channelTest, "Test selected channel", function()
        local target = self.channelTestChannel == "CHANNEL" and self.channelTestCustomChannelName or self.channelTestTarget
        local sent, result
        if Dibs.Sync and Dibs.Sync.StartChannelTest then
          sent, result = Dibs.Sync.StartChannelTest(self.channelTestChannel or "GUILD", target)
        end
        self:SetStatus(sent and ("Probe queued: " .. tostring(self.channelTestChannel or "GUILD") .. " / " .. tostring(result))
          or ("Probe not sent: " .. tostring(result or "SYNC_UNAVAILABLE")))
        self:Refresh()
      end, 190)
      self.channelTestAllButton = Dibs.AceGUI.AddButton(shell, channelTest, "Test all available channels", function()
        local results = Dibs.Sync and Dibs.Sync.RunAllChannelTests
          and Dibs.Sync.RunAllChannelTests(self.channelTestTarget, self.channelTestCustomChannelName) or {}
        local queued = 0
        for _, result in ipairs(results) do if result.sent then queued = queued + 1 end end
        self:SetStatus(string.format("Queued %d channel probe(s); waiting up to 20s for replies. Enable Developer Mode on clients expected to reply.", queued))
        self:Refresh()
      end, 220)
      self.channelTestRefreshButton = Dibs.AceGUI.AddButton(shell, channelTest, "Refresh results", function()
        self:Refresh()
      end, 130)
      local resultRows = {}
      for _, result in ipairs(Dibs.Sync and Dibs.Sync.GetChannelTestResults and Dibs.Sync.GetChannelTestResults() or {}) do
        resultRows[#resultRows + 1] = string.format("%s | %s | %s:%s%s | peer=%s | reason=%s",
          date("%H:%M:%S", tonumber(result.startedAt) or time()), tostring(result.direction or "TEST"),
          tostring(result.channel or "unknown"), tostring(result.status or "unknown"),
          result.channelName and (" (" .. tostring(result.channelName) .. ")") or "",
          tostring(result.peer or result.target or "-"), tostring(result.reasonCode or "none"))
        for _, responder in ipairs(result.responders or {}) do
          resultRows[#resultRows + 1] = string.format("  ACK from %s: %s / %s", tostring(responder.player),
            tostring(responder.result), tostring(responder.reasonCode))
        end
      end
      if #resultRows == 0 then resultRows[1] = "No channel tests recorded on this client." end
      self.channelTestResults = Dibs.AceGUI.AddSelectableText(shell, channelTest, "Local send and receive results",
        table.concat(resultRows, "\n"), 820, 170)
      local verbosity = Dibs.AceGUI.AddSection(shell, tabs, "Module verbosity", "0 disables diagnostics, 1 is normal, and 5 is maximum diagnostics.")
      for _, entry in ipairs({ { "All", "all" }, { "Announcements", "announce" }, { "Sync", "sync" }, { "UI", "ui" }, { "Adventure Guide", "encounter_journal" } }) do
        local key, label = entry[2], entry[1]
        local debugLevel = tonumber(Dibs.GetDebugLevels()[key]) or tonumber(Dibs.GetDebugLevels().all) or 1
        local control = Dibs.AceGUI.AddDropdown(shell, verbosity, label .. " level", { [0]="0 - disabled", [1]="1 - normal", [2]="2", [3]="3", [4]="4", [5]="5 - maximum" }, function(value)
          Dibs.SetDebugLevel(key, tonumber(value) or 0); self:Refresh()
        end, 220)
        Dibs.AceGUI.SetValue(control, debugLevel)
        self.debugControls[key] = control
      end
      local logs = Dibs.AceGUI.AddSection(shell, tabs, "Logs", "Open the separate diagnostic log window when detailed events are needed.")
      self.debugLogsButton = Dibs.AceGUI.AddButton(shell, logs, "Open debug logs", function()
        if Dibs.DebugLogs and Dibs.DebugLogs.Open then
          local opened, reason = Dibs.DebugLogs.Open(Dibs.GetPlayerName and Dibs.GetPlayerName() or nil)
          if not opened then self:SetStatus("Unable to open debug logs: " .. tostring(reason or "UI_UNAVAILABLE")) end
        end
      end, 160)
      self.debugReportExpanded = self.debugReportExpanded == true
      self.debugReportButton = Dibs.AceGUI.AddButton(shell, tabs, self.debugReportExpanded and "Hide debug report" or "Show debug report", function()
        self.debugReportExpanded = not self.debugReportExpanded
        self:Refresh()
      end, 170)
      if self.debugReportExpanded then
        local report = Dibs.AceGUI.AddSection(shell, tabs, "Diagnostic report", "Technical runtime details are available on demand.")
        Dibs.AceGUI.AddSelectableText(shell, report, "Report", Dibs.BuildDebugReport and Dibs.BuildDebugReport() or "Diagnostics unavailable.", 820, 220)
        Dibs.AceGUI.AddButton(shell, report, "Copy report to chat", function() Dibs.Message(Dibs.BuildDebugReport()) end, 180)
      end
      local catalogDiagnostics = Dibs.EncounterJournal and Dibs.EncounterJournal.GetLootCatalogDiagnostics
        and Dibs.EncounterJournal.GetLootCatalogDiagnostics() or {}
      Dibs.AceGUI.AddPropertyTable(shell, tabs, {
        { "Adventure Guide expansions", tostring(catalogDiagnostics.expansionCount or 0) },
        { "Adventure Guide game seasons", tostring(catalogDiagnostics.seasonCount or 0) },
        { "Adventure Guide raids", tostring(catalogDiagnostics.raidCount or 0) },
        { "Adventure Guide encounters", tostring(catalogDiagnostics.encounterCount or 0) },
        { "Adventure Guide items", tostring(catalogDiagnostics.eligibleItemCount or 0) },
        { "Current expansion", tostring(catalogDiagnostics.currentExpansionID or "unresolved") .. " / " .. tostring(catalogDiagnostics.currentExpansionName or "unresolved") },
        { "Current game season", tostring(catalogDiagnostics.currentGameSeasonID or "unresolved") .. " / " .. tostring(catalogDiagnostics.currentGameSeasonName or "unresolved") },
        { "Selected expansion", tostring(self.disputeCorrectExpansionID or "All expansions") },
        { "Selected game season", tostring(self.disputeCorrectSeasonID or "All seasons") },
      }, 300)
      return
    end

    if self.activeTab == "settings" then
      local helpText = Dibs.L or {}
      local seasonValues = {}
      for _, season in ipairs(seasons) do seasonValues[season.id] = season.name end
      self.seasonDropdown = Dibs.AceGUI.AddDropdown(shell, tabs, "Selected season", seasonValues, function(value)
        self.selectedSeasonId, self.inputBoundSeasonId = value, nil
        self:Refresh()
      end, 240)
      Dibs.AceGUI.AddTooltip(self.seasonDropdown, "Selected season", helpText.UI_HELP_SEASON)
      Dibs.AceGUI.SetValue(self.seasonDropdown, currentId)
      Dibs.AceGUI.AddButton(shell, tabs, "Previous", function() selectSeason(-1) end, 80)
      Dibs.AceGUI.AddButton(shell, tabs, "Next", function() selectSeason(1) end, 60)
      Dibs.AceGUI.AddButton(shell, tabs, "Activate", function()
        local selected = getSelectedSeason(self)
        local result = selected and Dibs.ProtectedActions.Execute("season.set", nil, { seasonId = selected.id })
        self:SetStatus(result and result.ok and ("Active season: " .. selected.name) or (result and result.diagnostic) or "No season selected.")
        self:Refresh()
      end, 80)
      self.seasonLabel = Dibs.AceGUI.AddLabel(shell, tabs, "Season: " .. tostring(current and current.name or "None"), true)
      self.seasonNameInput = Dibs.AceGUI.AddEditBox(shell, tabs, "Season name", nil, 260)
      routeFns.setControlText(self.seasonNameInput, current and current.name or getDefaultSeasonName())
      Dibs.AceGUI.AddButton(shell, tabs, "Create", function()
        local name = makeUniqueSeasonName(trimText(getControlText(self.seasonNameInput)))
        local result = Dibs.ProtectedActions.Execute("season.create", nil, { name = name })
        if result.ok and result.value then self.selectedSeasonId = result.value.id end
        self:SetStatus(result.ok and ("Created season: " .. tostring(result.value.name)) or result.diagnostic)
        self:Refresh()
      end, 70)
      Dibs.AceGUI.AddButton(shell, tabs, "Rename", function()
        local typed = trimText(getControlText(self.seasonNameInput))
        local duplicate = current and findSeasonByName(typed, current.id)
         local result = current and typed ~= "" and not duplicate and Dibs.ProtectedActions.Execute("season.rename", nil, { seasonId = current.id, name = typed })
         self:SetStatus(result and result.ok and result.value and ("Season renamed: " .. result.value.name) or (result and result.diagnostic) or "Unable to rename the selected season.")
        self:Refresh()
      end, 70)
      Dibs.AceGUI.AddButton(shell, tabs, "Delete", function()
         local result = current and #seasons > 1 and Dibs.ProtectedActions.Execute("season.archive", nil, { seasonId = current.id })
         if result and result.ok then self.selectedSeasonId = nil end
         self:SetStatus(result and result.ok and result.value and ("Season archived: " .. result.value.name) or (result and result.diagnostic) or "At least one season must remain.")
        self:Refresh()
      end, 70)
      self.summaryText = Dibs.AceGUI.AddLabel(shell, tabs, Dibs.OfficerUI.BuildStatusText(current), true)
      self.statusText = Dibs.AceGUI.AddLabel(shell, tabs, self.statusMessage or "Ready", true)
      local rankPageReconciliationStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
      local reconciliationRows = Dibs.RankRules and Dibs.RankRules.GetAllocationReconciliation
        and Dibs.RankRules.GetAllocationReconciliation(currentId, nil, { includeBalance = false }) or {}
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "rank-page-reconciliation", rankPageReconciliationStartedAt)
      end
      local needsReconciliation = 0
      for _, row in ipairs(reconciliationRows) do
        if (tonumber(row.difference) or 0) > 0 then needsReconciliation = needsReconciliation + 1 end
      end
      if needsReconciliation > 0 then
        Dibs.AceGUI.AddLabel(shell, tabs, tostring(needsReconciliation) .. " members need allocation reconciliation.", true)
        Dibs.AceGUI.AddButton(shell, tabs, "Open Automatic Dibs", function() self:ActivateRoute("automaticDibs") end, 170)
      end
      Dibs.AceGUI.AddHeading(shell, tabs, "Rank allocations", helpText.UI_HELP_RANK_ALLOCATION)
      Dibs.AceGUI.AddLabel(shell, tabs,
        "Each guild rank has its own starting allocation. Changes are saved per rank.", true)
      renderRankAllocationRows(shell, tabs, self, currentId)
      return
    end

    if self.activeTab == "dashboard" then
      self.ledgerTitle = Dibs.AceGUI.AddLabel(shell, tabs, "Dashboard", true)
      self.ledgerText = Dibs.AceGUI.AddLabel(shell, tabs, table.concat(Dibs.OfficerUI.BuildDashboardDetails(current), "\n"), true)
      return
    end
    if self.activeTab == "dibsAdmin" then
      local helpText = Dibs.L or {}
      local tablePage = Dibs.AceGUI.AddTablePage(shell, tabs, {
        footer = true, boundsFrame = navigation.content,
      })
      if not tablePage then return end
      self.dibsAdminTablePage = tablePage
      Dibs.AceGUI.AddHeading(shell, tablePage.header, "Dibs Administration", helpText.UI_HELP_DIBS_ADMIN)
      local controls = Dibs.AceGUI.AddInlineGroup(shell, tablePage.header)
      self.dibsAdminSearch = Dibs.AceGUI.AddEditBox(shell, controls, "Search player", function(value)
        self.dibsAdminQuery = value or ""
        self.dibsAdminPage = 1
        self:Refresh()
      end, 250)
      Dibs.AceGUI.AddTooltip(self.dibsAdminSearch, "Search player", helpText.UI_HELP_DIBS_ADMIN)
      routeFns.setControlText(self.dibsAdminSearch, self.dibsAdminQuery or "")
      Dibs.AceGUI.AddButton(shell, controls, "Clear", function()
        self.dibsAdminQuery = ""
        self.dibsAdminPage = 1
        self:Refresh()
      end, 60)
      local refreshRoster = Dibs.AceGUI.AddButton(shell, controls, "Refresh guild roster", function()
        if type(_G.GuildRoster) ~= "function" then
          self.dibsAdminStatus = "Guild roster refresh is unavailable."
          self:Refresh()
          return
        end
        local refreshed = pcall(_G.GuildRoster)
        if refreshed then
          self.dibsAdminRosterLoading = true
          self.dibsAdminStatus = "Waiting for guild roster update..."
        else
          self.dibsAdminStatus = "Unable to request a guild roster refresh."
        end
        self:Refresh()
      end, 150)
      Dibs.AceGUI.AddTooltip(refreshRoster, "Refresh guild roster", helpText.UI_HELP_DIBS_ADMIN)
      if self.dibsAdminStatus and self.dibsAdminStatus ~= "" then
        Dibs.AceGUI.AddLabel(shell, tablePage.header, self.dibsAdminStatus, true)
      end
      local roster = Dibs.OfficerUI.BuildDibsAdministrationRoster(currentId, self.dibsAdminQuery,
        self.dibsAdminSortKey or "name", self.dibsAdminSortDescending,
        { deferBalances = true })
      local emptyText
      if self.dibsAdminRosterLoading then
        emptyText = "Loading guild roster..."
      elseif roster.state == "loading" then
        emptyText = "Guild roster is loading or unavailable. Use Refresh guild roster to request an update."
      elseif roster.state == "empty" then
        emptyText = self.dibsAdminQuery and self.dibsAdminQuery ~= ""
          and "No guild characters match this search." or "No guild characters are available in the roster."
      end
      local metrics = Dibs.AceGUI.GetLayoutMetrics()
      local addLabel = helpText.UI_ACTION_DIBS_ADD or "ADD"
      local removeLabel = helpText.UI_ACTION_DIBS_REMOVE or "REMOVE"
      local addWidth = Dibs.AceGUI.GetContentSizedActionWidth({ addLabel }, 48)
      local removeWidth = Dibs.AceGUI.GetContentSizedActionWidth({ removeLabel }, 48)
      local columns = {
        { title = "Player Name" .. (self.dibsAdminSortKey == "name" and (self.dibsAdminSortDescending and " v" or " ^") or ""),
          width = 250, minWidth = 130, weight = 2, sortKey = "name", tooltip = "Guild member name." },
        { title = "Guild Rank" .. (self.dibsAdminSortKey == "rank" and (self.dibsAdminSortDescending and " v" or " ^") or ""),
          width = 170, minWidth = 90, weight = 2, align = "CENTER", sortKey = "rank", tooltip = "Current guild rank." },
        { title = "DIBS Balance" .. (self.dibsAdminSortKey == "balance" and (self.dibsAdminSortDescending and " v" or " ^") or ""),
          width = 96, minWidth = 76, fixed = true, sortKey = "balance", align = "CENTER", tooltip = "Available DIBS balance." },
        { title = addLabel, width = addWidth, minWidth = addWidth, fixed = true, action = true,
          actionLabels = { addLabel }, sortable = false },
        { title = removeLabel, width = removeWidth, minWidth = removeWidth, fixed = true, action = true,
          actionLabels = { removeLabel }, sortable = false },
      }
      self.dibsAdminPageSize = tonumber(self.dibsAdminPageSize) or 10
      if self.dibsAdminPageSize ~= 5 and self.dibsAdminPageSize ~= 10
        and self.dibsAdminPageSize ~= 15 and self.dibsAdminPageSize ~= 20 then
        self.dibsAdminPageSize = 10
      end
      self.dibsAdminPage = math.max(1, tonumber(self.dibsAdminPage) or 1)
      self.dibsAdminCachedRoster = roster
      self.dibsAdminTableHost = Dibs.AceGUI.Create(shell, "SimpleGroup", tablePage.scroll) or tablePage.scroll
      if self.dibsAdminTableHost ~= tablePage.scroll then
        if self.dibsAdminTableHost.SetFullWidth then self.dibsAdminTableHost:SetFullWidth(true) end
        if self.dibsAdminTableHost.SetLayout then self.dibsAdminTableHost:SetLayout("List") end
      end
      self.dibsAdminPagination = Dibs.AceGUI.AddPaginationFooter(shell, tablePage, {
        pageSize = self.dibsAdminPageSize,
        onPrevious = function()
          self.dibsAdminPage = math.max(1, self.dibsAdminPage - 1)
          if self.ReflowDibsAdminTable then self:ReflowDibsAdminTable() end
        end,
        onNext = function()
          local rows = self.dibsAdminCachedRoster and self.dibsAdminCachedRoster.rows or {}
          local _, currentPage, totalPages = Dibs.AceGUI.GetPageSlice(rows,
            self.dibsAdminPage, self.dibsAdminPageSize)
          self.dibsAdminPage = math.min(totalPages, currentPage + 1)
          if self.ReflowDibsAdminTable then self:ReflowDibsAdminTable() end
        end,
        onPageSizeChanged = function(value)
          local pageSize = tonumber(value)
          if pageSize == 5 or pageSize == 10 or pageSize == 15 or pageSize == 20 then
            local firstVisible = ((self.dibsAdminPage - 1) * self.dibsAdminPageSize) + 1
            self.dibsAdminPageSize = pageSize
            self.dibsAdminPage = math.floor((firstVisible - 1) / pageSize) + 1
            if self.ReflowDibsAdminTable then self:ReflowDibsAdminTable() end
          end
        end,
      })
      self.dibsAdminPreviousPage = self.dibsAdminPagination and self.dibsAdminPagination.previous
      self.dibsAdminPageIndicator = self.dibsAdminPagination and self.dibsAdminPagination.page
      self.dibsAdminNextPage = self.dibsAdminPagination and self.dibsAdminPagination.next
      self.dibsAdminPageSizeDropdown = self.dibsAdminPagination and self.dibsAdminPagination.pageSize
      self.ReflowDibsAdminTable = function()
        local currentRoster = self.dibsAdminCachedRoster
        if not currentRoster then return end
        local rosterRows = currentRoster.rows or {}
        local displayRows, pageNumber, totalPages, rowCount = Dibs.AceGUI.GetPageSlice(
          rosterRows, self.dibsAdminPage, self.dibsAdminPageSize)
        self.dibsAdminPage = pageNumber
        self.dibsAdminPage, totalPages = self.dibsAdminPagination.UpdateState(
          pageNumber, rowCount, self.dibsAdminPageSize)
        local visibleBalancesStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
        local missingBalanceRows, balancePlayers = {}, {}
        for _, row in ipairs(displayRows) do
          if row.balance == nil then
            missingBalanceRows[#missingBalanceRows + 1] = row
            balancePlayers[#balancePlayers + 1] = { playerName = row.playerName, memberKey = row.memberKey }
          end
        end
        if #balancePlayers > 0 and Dibs.Ledger and Dibs.Ledger.GetPlayerHistorySummaries then
          local summariesOK, summaries = pcall(Dibs.Ledger.GetPlayerHistorySummaries, balancePlayers, currentId)
          if summariesOK and type(summaries) == "table" then
            for index, row in ipairs(missingBalanceRows) do
              local summary = summaries[index]
              if type(summary) == "table" then row.balance = tonumber(summary.balance) end
            end
          end
        end
        local tableRows = {}
        for _, row in ipairs(displayRows) do
          if row.balance == nil then
            if Dibs.Ledger and Dibs.Ledger.GetPlayerHistorySummary then
              local summaryOK, summary = pcall(Dibs.Ledger.GetPlayerHistorySummary, row.playerName, currentId)
              if summaryOK and type(summary) == "table" then row.balance = tonumber(summary.balance) end
            end
            if row.balance == nil and Dibs.Ledger and Dibs.Ledger.GetBalance then
              local balanceOK, value = pcall(Dibs.Ledger.GetBalance, row.playerName, currentId)
              if balanceOK then row.balance = tonumber(value) end
            end
            row.balance = row.balance or 0
          end
          tableRows[#tableRows + 1] = {
            row.playerName, row.rankName, tostring(row.balance), "", "", adminRosterRow = row,
          }
        end
        if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
          Dibs.UIRenderStats.Record("Officer data", "dibs-admin-visible-balances", visibleBalancesStartedAt)
        end
        Dibs.AceGUI.Clear(tablePage.columnHeader)
        if self.dibsAdminTableHost ~= tablePage.scroll then Dibs.AceGUI.Clear(self.dibsAdminTableHost) end
        Dibs.AceGUI.AddTable(shell, self.dibsAdminTableHost, columns, tableRows, nil, nil, {
          noScrolling = true, fluidColumns = true, headerParent = tablePage.columnHeader,
          widthHint = getOfficerContentWidth(frame, shell),
          horizontalPadding = metrics.tableHorizontalPadding,
          scrollbarReserve = metrics.tableScrollbarReserve, columnGap = metrics.tableColumnGap,
          rowHeight = math.max(metrics.rowHeight, metrics.buttonHeight + 8), emptyText = emptyText,
          onHeaderClick = function(column)
            local key = column.sortKey
            if not key then return end
            if self.dibsAdminSortKey == key then
              self.dibsAdminSortDescending = not self.dibsAdminSortDescending
            else
              self.dibsAdminSortKey, self.dibsAdminSortDescending = key, false
            end
            self.dibsAdminPage = 1
            self:Refresh()
          end,
          cellAction = function(displayRow, index)
            local row = displayRow and displayRow.adminRosterRow
            if not row then return nil end
            if index == 4 then
              return { text = addLabel, tooltip = helpText.UI_HELP_DIBS_ADD, callback = function()
                openDibsAdminAdjustment(row, 1, currentId)
              end, disabled = not row.identityAvailable }
            elseif index == 5 then
              return { text = removeLabel, tooltip = helpText.UI_HELP_DIBS_REMOVE, callback = function()
                openDibsAdminAdjustment(row, -1, currentId)
              end, disabled = not row.identityAvailable }
            end
          end,
          contextMenu = function(displayRow)
            local row = displayRow and displayRow.adminRosterRow
            if not row or not row.identityAvailable then return {} end
            return {
              { text = addLabel, callback = function() openDibsAdminAdjustment(row, 1, currentId) end },
              { text = removeLabel, callback = function() openDibsAdminAdjustment(row, -1, currentId) end },
            }
          end,
          allowTableSort = false,
        })
        tablePage.UpdateViewportHeight()
      end
      self:ReflowDibsAdminTable()
      if self.dibsAdminPagination and self.dibsAdminPagination.pageSize then
        Dibs.AceGUI.SetValue(self.dibsAdminPagination.pageSize, tostring(self.dibsAdminPageSize))
      end
      return
    end
    if self.activeTab == "pendingAwards" then
      local proposals = Dibs.OfficerUI.GetPendingAwardProposals()
      local tablePage = Dibs.AceGUI.AddTablePage(shell, tabs, {
        footer = true, boundsFrame = navigation.content,
      })
      if not tablePage then return end
      self.pendingAwardsTablePage = tablePage
      local pageHeader = tablePage.header
      Dibs.AceGUI.AddHeading(shell, pageHeader,
        ((Dibs.L and Dibs.L.PENDING_AWARDS_TITLE) or "Pending awards") .. " (" .. tostring(#proposals) .. ")",
        (Dibs.L and Dibs.L.PENDING_AWARDS_DESCRIPTION) or "Confirm awards received from another raid before they consume Dibs.")
      local pageSize = tonumber(self.pendingAwardsPageSize) or 10
      if pageSize ~= 5 and pageSize ~= 10 and pageSize ~= 15 and pageSize ~= 20 then pageSize = 10 end
      self.pendingAwardsPageSize = pageSize
      local displayRows, pageNumber, totalPages, rowCount = Dibs.AceGUI.GetPageSlice(proposals,
        self.pendingAwardsPage, pageSize)
      self.pendingAwardsPage = pageNumber
      self.pendingAwardsPagination = Dibs.AceGUI.AddPaginationFooter(shell, tablePage, {
        pageSize = pageSize,
        onPrevious = function()
          self.pendingAwardsPage = math.max(1, self.pendingAwardsPage - 1)
          self:Refresh()
        end,
        onNext = function()
          self.pendingAwardsPage = math.min(totalPages, self.pendingAwardsPage + 1)
          self:Refresh()
        end,
        onPageSizeChanged = function(value)
          local nextSize = tonumber(value)
          if nextSize == 5 or nextSize == 10 or nextSize == 15 or nextSize == 20 then
            self.pendingAwardsPageSize, self.pendingAwardsPage = nextSize, 1
            self:Refresh()
          end
        end,
      })
      self.pendingAwardsPagination.UpdateState(pageNumber, rowCount, pageSize)
      local tableRows = {}
      for _, proposal in ipairs(displayRows) do
        tableRows[#tableRows + 1] = {
          tostring(proposal.playerName or "Unknown"),
          tostring(proposal.itemLink or proposal.itemID or "Unknown item"),
          tostring(proposal.awardRef or "Unavailable"),
          tostring(proposal.submittedBy or "Unknown"),
          proposal = proposal,
        }
      end
      local metrics = Dibs.AceGUI.GetLayoutMetrics()
      Dibs.AceGUI.AddTable(shell, tablePage.scroll, {
        { title = "Player", width = 145, minWidth = 105, weight = 2, tooltip = "Player named in the award proposal." },
        { title = "Item", width = 190, minWidth = 135, weight = 3, tooltip = "Item associated with the proposed award." },
        { title = "Award reference", width = 160, minWidth = 105, weight = 2, tooltip = "RCLootCouncil award reference." },
        { title = "Submitted by", width = 130, minWidth = 95, weight = 2, tooltip = "Officer who submitted the proposal." },
        { title = "Confirm", width = 90, minWidth = 90, fixed = true, action = true, actionLabels = { "Confirm" } },
      }, tableRows, nil, function(row)
        if not row or not row.proposal then return nil end
        return {
          text = (Dibs.L and Dibs.L.PENDING_AWARDS_CONFIRM) or "Confirm",
          callback = function()
            local result = Dibs.OfficerUI.ConfirmPendingAwardProposal(row.proposal.proposalId)
            self:SetStatus(result.accepted and ((Dibs.L and Dibs.L.PENDING_AWARDS_CONFIRMED) or "Award confirmed.") or tostring(result.reasonCode or "Unable to confirm award."))
            self:Refresh()
          end,
        }
      end, {
        noScrolling = true, fluidColumns = true, headerParent = tablePage.columnHeader,
        widthHint = getOfficerContentWidth(frame, shell),
        horizontalPadding = metrics.tableHorizontalPadding,
        scrollbarReserve = metrics.tableScrollbarReserve, columnGap = metrics.tableColumnGap,
        rowHeight = math.max(metrics.rowHeight, metrics.buttonHeight + 8),
        emptyText = (Dibs.L and Dibs.L.PENDING_AWARDS_EMPTY) or "No awards are awaiting coordinator confirmation.",
      })
      Dibs.AceGUI.SetValue(self.pendingAwardsPagination.pageSize, tostring(pageSize))
      tablePage.UpdateViewportHeight()
      return
    end
    if self.activeTab == "automaticDibs" then
      local tablePage = Dibs.AceGUI.AddTablePage(shell, tabs, {
        footer = false, boundsFrame = navigation.content,
      })
      if not tablePage then return end
      local header = tablePage.header
      Dibs.AceGUI.AddHeading(shell, header, "Automatic Dibs", "Season-scoped member allocation.")
      renderSetupPageHelp(shell, header, self, routeDB)
      tablePage.UpdateViewportHeight()
      self.automaticDibsTablePage = tablePage
      self.automaticDibsCachedDetails = nil
      self.automaticDibsCachedPresentation = nil
      self.RefreshAutomaticDibsTable = nil
      self.ReflowAutomaticDibsTable = nil
      return
    end

    local tablePage = Dibs.AceGUI.AddTablePage(shell, tabs, {
      footer = true, boundsFrame = navigation.content,
    })
    if not tablePage then return end
    self.ledgerTablePage = tablePage
    local pageHeader = tablePage.header
    local isPreDibRequestRoute = self.activeTab == "preDibRequests" or self.activeTab == "predibs"
    local preDibControlsStartedAt = isPreDibRequestRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    local searchControls = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
    local strings = Dibs.L or {}
    local historyCriteria = {}
    for key, value in pairs(type(self.historyFilters) == "table" and self.historyFilters or {}) do
      historyCriteria[key] = value
    end
    if trimText(historyCriteria.query) == "" then historyCriteria.query = self.ledgerQuery or "" end
    local filterDefinitions = {
      { field = "query", label = strings.HISTORY_FILTER_SEARCH or "Search history", width = math.max(220, math.min(340, getOfficerContentWidth(frame, shell) * 0.35)) },
      { field = "fromDate", label = strings.HISTORY_FILTER_FROM_DATE or "From date (YYYY-MM-DD)", width = 170 },
      { field = "toDate", label = strings.HISTORY_FILTER_TO_DATE or "To date (YYYY-MM-DD)", width = 170 },
      { field = "source", label = strings.HISTORY_FILTER_SOURCE or "Source", width = 150 },
    }
    if self.activeTab ~= "vault" then
      filterDefinitions[#filterDefinitions + 1] = {
        field = "status", label = strings.HISTORY_FILTER_STATUS or "Status", width = 150,
      }
    end
    local filterInputs = {}
    for _, definition in ipairs(filterDefinitions) do
      local input = Dibs.AceGUI.AddEditBox(shell, searchControls, definition.label, nil, definition.width)
      filterInputs[definition.field] = input
      if input then
        Dibs.AceGUI.AddTooltip(input, definition.label, strings.HISTORY_FILTER_SEARCH_HELP)
        local value = historyCriteria[definition.field]
        if definition.field == "query" and trimText(value) == "" then value = self.ledgerQuery end
        routeFns.setControlText(input, value or "")
      end
    end
    self.searchBox = filterInputs.query
    Dibs.AceGUI.AddButton(shell, searchControls, strings.HISTORY_FILTER_APPLY or "Apply filters", function()
      local criteria = {}
      for _, definition in ipairs(filterDefinitions) do
        criteria[definition.field] = getControlText(filterInputs[definition.field])
      end
      self.historyFilters = criteria
      self.ledgerQuery = criteria.query or ""
      self.ledgerPage = 1
      self:Refresh()
    end, 145)
    Dibs.AceGUI.AddButton(shell, searchControls, strings.HISTORY_FILTER_CLEAR or "Clear filters", function()
      self.historyFilters, self.ledgerQuery, self.vaultStatusFilter, self.ledgerPage = {}, "", nil, 1
      self:Refresh()
    end, 130)
    local clearFields = {}
    self.historyFilterClearFields = clearFields
    local activeFilters = {}
    for _, definition in ipairs(filterDefinitions) do
      if trimText(historyCriteria[definition.field]) ~= "" then
        activeFilters[#activeFilters + 1] = definition
      end
    end
    if #activeFilters > 0 then
      local clearGroup = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
      for _, definition in ipairs(activeFilters) do
        local label = string.format(strings.HISTORY_FILTER_CLEAR_FIELD or "Clear %s", definition.label)
        local button = Dibs.AceGUI.AddButton(shell, clearGroup, label, function()
          local updated = {}
          for key, value in pairs(historyCriteria) do
            if key ~= definition.field then updated[key] = value end
          end
          self.historyFilters = updated
          if definition.field == "query" then self.ledgerQuery = "" end
          self.ledgerPage = 1
          self:Refresh()
        end, 180)
        clearFields[definition.field] = button
        Dibs.AceGUI.AddTooltip(button, definition.label, strings.HISTORY_FILTER_CLEAR_FIELD_HELP)
      end
    end
    if Dibs.MultiLedger and type(Dibs.MultiLedger.GetLedgers) == "function" then
      local ledgerSelectorStartedAt = isPreDibRequestRoute and Dibs.UIRenderStats
        and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
      local selectorDB = type(routeContext) == "table" and routeContext.db or nil
      local ledgers = Dibs.MultiLedger.GetLedgers({ includeTransactionCount = false }, selectorDB)
      local activeLedgerId = Dibs.MultiLedger.GetActiveLedgerId(selectorDB)
      local viewLedgerId = Dibs.MultiLedger.GetViewLedgerId
        and Dibs.MultiLedger.GetViewLedgerId(selectorDB) or activeLedgerId
      local ledgerValues = Dibs.AceGUI.GetLedgerDropdownValues(ledgers, activeLedgerId, viewLedgerId)
      self.activeLedgerDropdown = Dibs.AceGUI.AddDropdown(shell, searchControls, strings.LEDGER_VIEW_LABEL or "View ledger", ledgerValues, function(value)
        if Dibs.MultiLedger.SetViewLedger then Dibs.MultiLedger.SetViewLedger(value) end
        self.ledgerPage = 1
        self:Refresh()
      end, 180)
      Dibs.AceGUI.SetValue(self.activeLedgerDropdown, viewLedgerId)
      Dibs.AceGUI.AddTooltip(self.activeLedgerDropdown, strings.LEDGER_VIEW_LABEL or "View ledger",
        strings.LEDGER_VIEW_TOOLTIP or "Consult another ledger in read-only mode. Pre-Dibs and awards always use the guild active ledger set by GM/Officers.")
      if isPreDibRequestRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "preDibRequests-ledger-selector", ledgerSelectorStartedAt)
      end
    end
    local requestCriteria = {}
    for key, value in pairs(historyCriteria) do requestCriteria[key] = value end
    requestCriteria.kind, requestCriteria.limit = "predibs", 50
    local preDibRows, preDibFilterError = {}, nil
    local preDibViewStartedAt = isPreDibRequestRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    if isPreDibRequestRoute then
      preDibRows, preDibFilterError = Dibs.OfficerUI.BuildRequestView("officer", requestCriteria)
    end
    if isPreDibRequestRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "preDibRequests-filter-controls", preDibControlsStartedAt)
      Dibs.UIRenderStats.Record("Officer data", "preDibRequests-view-build", preDibViewStartedAt)
    end
    local viewName = self.activeTab == "history" and "actions" or (isPreDibRequestRoute and "predibs" or self.activeTab)
    self.ledgerPageSize = tonumber(self.ledgerPageSize) or 10
    local view
    if isPreDibRequestRoute then
      local emptyText = preDibFilterError and routeFns.officerHistoryFilterErrorText(preDibFilterError)
        or (routeFns.hasOfficerHistoryFilters(requestCriteria)
          and (((Dibs.L or {}).HISTORY_FILTER_NO_RESULTS) or "No history records match these filters.")
          or "No pre-Dibs for this season.")
      view = { title = "Pre-Dibs", lines = { emptyText }, filterError = preDibFilterError }
    else
      view = Dibs.OfficerUI.GetPagedView(viewName, currentId, self.ledgerPage, self.ledgerPageSize, historyCriteria, self.vaultStatusFilter,
        Dibs.MultiLedger and Dibs.MultiLedger.GetViewLedgerId and Dibs.MultiLedger.GetViewLedgerId() or nil)
    end
    view.filterError = view.filterError or preDibFilterError
    local totalCount, totalPages, pageNumber = view.totalCount, view.totalPages, view.page
    local pagedPreDibRows = preDibRows
    local preDibPagingStartedAt = isPreDibRequestRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    if isPreDibRequestRoute then
      pagedPreDibRows, pageNumber, totalPages, totalCount = Dibs.AceGUI.GetPageSlice(
        preDibRows, self.ledgerPage, self.ledgerPageSize)
      self.ledgerPage = pageNumber
    else
      self.ledgerPage = view.page
    end
    if isPreDibRequestRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "preDibRequests-page-slice", preDibPagingStartedAt)
    end
    local pageTitle = self.activeTab == "preDibRequests" and "Pre-Dib Requests" or view.title
    if preDibFilterError then
      Dibs.AceGUI.AddLabel(shell, pageHeader, routeFns.officerHistoryFilterErrorText(preDibFilterError), true)
    end
    self.ledgerTitle = Dibs.AceGUI.AddHeading(shell, pageHeader, pageTitle .. " (" .. totalCount .. ")")
    local headerText, headerTooltip
    if self.activeTab == "history" or self.activeTab == "actions" then
      headerText = "Date | Player | Action | Amount | Reason"
      headerTooltip = "Date: when the ledger entry was recorded. Player: who it affected. Action: the ledger operation. Amount: Dibs gained or spent. Reason: audit context."
    elseif self.activeTab == "automaticDibs" then
      headerText = "Date | Player | Rank | Expected | Assigned | Action | Reason"
      headerTooltip = "Date: assignment time. Player: guild member. Rank: rank used for the rule. Expected: Dibs expected for the rank. Assigned: Dibs delta. Action: Auto, roster reconciliation, or GM/Officer adjustment. Reason: audit context."
    elseif isPreDibRequestRoute then
      headerText = "Date | Player | Status | Item | Difficulty | Mode | Sync"
      headerTooltip = "Date: request time. Player: requester. Status: lifecycle state. Item: reserved loot. Difficulty: requested difficulty. Mode: Wild Open or Encounter. Sync: delivery acknowledgement."
    elseif self.activeTab == "vault" then
      headerText = "Date | Player | Status | Item | Source | Reset | Sync | Review"
      headerTooltip = "Date: acquisition time. Player: guild member. Status: verification state. Item: acquired item. Source: detection source. Reset: weekly context. Sync: guild state. Review: recorded Officer reason."
    else
      headerText = "Player | Balance | Actions"
      headerTooltip = "Player: guild member. Balance: current Dibs allocation after ledger activity. Actions: number of ledger entries."
    end
    local expectedColumns = (self.activeTab == "history" or self.activeTab == "actions") and 5 or (self.activeTab == "automaticDibs" and 7 or (isPreDibRequestRoute and 7 or (self.activeTab == "vault" and 8 or 3)))
    local tableRows = {}
    local preDibRowsStartedAt = isPreDibRequestRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    if isPreDibRequestRoute then
      for _, row in ipairs(pagedPreDibRows) do
        local values = {
          routeFns.formatHistoryDate(row.createdAt), row.details.player,
          row.status.label, row.details.item, row.details.difficulty,
          row.details.mode, row.details.delivery ~= "" and row.details.delivery or row.explanation,
        }
        values.preDibRequest = row
        table.insert(tableRows, values)
      end
    elseif self.activeTab == "automaticDibs" then
      for _, row in ipairs(view.rows or {}) do
        table.insert(tableRows, {
          row.dateText or "",
          row.playerName or row.plainPlayerName or "",
          row.rankName or "Unknown",
          tostring(row.expected or 0),
          (tonumber(row.amount) or 0) >= 0 and ("+" .. tostring(row.amount or 0)) or tostring(row.amount or 0),
          row.action or "Auto",
          row.reason or "",
        })
      end
    else
      for _, line in ipairs(view.lines) do table.insert(tableRows, routeFns.splitPipeLine(line, expectedColumns)) end
    end
    local columns = {}
    if expectedColumns == 7 and self.activeTab == "automaticDibs" then
      columns = {
        { title = "Date", width = 90, minWidth = 58, priority = 2, tooltip = "When the automatic assignment was recorded." },
        { title = "Player", width = 150, minWidth = 112, priority = 5, tooltip = "Guild member affected by the assignment." },
        { title = "Rank", width = 110, minWidth = 78, priority = 4, tooltip = "Guild rank used to calculate the assignment." },
        { title = "Expected", width = 72, minWidth = 62, priority = 1, tooltip = "Dibs expected for the current guild rank." },
        { title = "Assigned", width = 72, minWidth = 62, priority = 1, tooltip = "Dibs added or removed by this entry." },
        { title = "Action", width = 105, minWidth = 88, priority = 3, tooltip = "Automatic, roster reconciliation, or GM/Officer adjustment." },
        { title = "Reason", width = 190, minWidth = 120, priority = 6, tooltip = "Assignment or adjustment audit context." },
      }
    elseif expectedColumns == 5 then
      columns = {
        { title = "Date", width = 145, tooltip = "When the ledger entry was recorded." },
        { title = "Player", width = 135, tooltip = "Guild member affected by the entry." },
        { title = "Action", width = 135, tooltip = "Ledger operation." },
        { title = "Amount", width = 70, tooltip = "Dibs gained or spent." },
        { title = "Reason", width = 220, tooltip = "Audit context." },
      }
    elseif expectedColumns == 8 then
      columns = {
        { title = "Date", width = 135, align = "CENTER", tooltip = "Acquisition time." },
        { title = "Player", width = 130, tooltip = "Guild member." },
        { title = "Status", width = 150, align = "CENTER", tooltip = "Verification state." },
        { title = "Item", width = 170, tooltip = "Acquired item." },
        { title = "Source", width = 130, align = "CENTER", tooltip = "Detection source." },
        { title = "Reset", width = 110, align = "CENTER", tooltip = "Weekly reset context." },
        { title = "Sync", width = 90, align = "CENTER", tooltip = "Guild synchronization state." },
        { title = "Review", width = 220, tooltip = "Officer review reason." },
      }
    elseif expectedColumns == 7 then
      columns = {
        { title = "Date", width = 135, align = "CENTER", tooltip = "Request creation time." },
        { title = "Player", width = 130, tooltip = "Player who requested the item." },
        { title = "Status", width = 80, align = "CENTER", tooltip = "Current request lifecycle status." },
        { title = "Item", width = 180, tooltip = "Reserved item." },
        { title = "Difficulty", width = 80, align = "CENTER", tooltip = "Normal, Heroic, or Mythic." },
        { title = "Mode", width = 100, align = "CENTER", tooltip = "Wild Open or Encounter." },
        { title = "Sync", width = 100, align = "CENTER", tooltip = "Officer delivery acknowledgement." },
      }
    else
      columns = {
        { title = "Player", width = 220, tooltip = "Guild member." },
        { title = "Balance", width = 100, tooltip = "Current Dibs balance." },
        { title = "Actions", width = 100, tooltip = "Number of ledger entries." },
      }
    end
    if isPreDibRequestRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "preDibRequests-table-rows", preDibRowsStartedAt)
    end
    local compactVault = false
    if self.activeTab == "vault" then
      compactVault = getOfficerContentWidth(frame, shell) < 1200
      if compactVault then
        columns = {
          { title = "Date", width = 125, minWidth = 95, weight = 1, align = "CENTER", tooltip = "Acquisition time." },
          { title = "Player", width = 140, minWidth = 100, weight = 2, tooltip = "Guild member." },
          { title = "Status", width = 145, minWidth = 110, weight = 1, align = "CENTER", tooltip = "Verification state." },
          { title = "Item", width = 250, minWidth = 145, weight = 3, tooltip = "Acquired item. Hover for source, reset, sync, and review details." },
        }
        for _, row in ipairs(tableRows) do
          row.vaultDetails = table.concat({
            "Source: " .. tostring(row[5] or "Unknown"),
            "Reset: " .. tostring(row[6] or "Unknown"),
            "Sync: " .. tostring(row[7] or "Unknown"),
            "Review: " .. tostring(row[8] or "None"),
          }, "\n")
          row[5], row[6], row[7], row[8] = nil, nil, nil, nil
        end
      end
      local vaultCriteria = {}
      for key, value in pairs(historyCriteria) do vaultCriteria[key] = value end
      vaultCriteria.seasonId = currentId
      vaultCriteria.verificationState = self.vaultStatusFilter
      local vaultRows = view.sourceRows or Dibs.OfficerUI.BuildVaultAcquisitionReview(vaultCriteria).rows
      local acquisitionValues, decisionValues = {}, { CONFIRM = "Confirm", REJECT = "Reject", REFERENCE = "Keep as reference" }
      for _, row in ipairs(vaultRows) do acquisitionValues[row.acquisitionId] = row.playerName .. " | " .. tostring(row.projection.verificationState or "UNVERIFIED") .. " | " .. tostring(row.projection.itemID) end
      local reviewControls = Dibs.AceGUI.AddInlineGroup(shell, pageHeader)
      self.vaultAcquisition = Dibs.AceGUI.AddDropdown(shell, reviewControls, "Record", acquisitionValues, function(value) self.vaultAcquisitionId = value end, 360, false)
      self.vaultDecision = Dibs.AceGUI.AddDropdown(shell, reviewControls, "Decision", decisionValues, function(value) self.vaultDecisionValue = value end, 180, false)
      self.vaultReason = Dibs.AceGUI.AddEditBox(shell, reviewControls, "Reason", function(value) self.vaultReasonValue = value end, 360)
      Dibs.AceGUI.AddButton(shell, reviewControls, "Apply review", function()
        local result, reason = Dibs.OfficerUI.ReviewVaultAcquisition(self.vaultAcquisitionId, self.vaultDecisionValue or "CONFIRM", self.vaultReasonValue, nil)
        self:SetStatus(result and "Great Vault review recorded." or ("Unable to review Great Vault record: " .. tostring(reason or "unknown error")))
        if result then self:Refresh() end
      end, 120)
      local statusValues = { ALL = "All statuses", UNVERIFIED = "Unverified", MANUAL_RECORDED = "Manual", LEGACY_RECORDED = "Earlier record", AUTOMATIC_CONFIRMED = "Automatic", OFFICER_CONFIRMED = "Officer confirmed", REJECTED = "Rejected", REFERENCE_ONLY = "Reference only" }
      self.vaultStatusControl = Dibs.AceGUI.AddDropdown(shell, pageHeader, "Status filter", statusValues, function(value) self.vaultStatusFilter = value == "ALL" and nil or value; self.ledgerPage = 1; self:Refresh() end, 220, false)
      Dibs.AceGUI.SetValue(self.vaultStatusControl, self.vaultStatusFilter or "ALL")
    end
    local metrics = Dibs.AceGUI.GetLayoutMetrics()
    local preDibPaginationStartedAt = isPreDibRequestRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    self.ledgerPagination = Dibs.AceGUI.AddPaginationFooter(shell, tablePage, {
      pageSize = self.ledgerPageSize,
      onPrevious = function()
        self.ledgerPage = math.max(1, self.ledgerPage - 1)
        self:Refresh()
      end,
      onNext = function()
        self.ledgerPage = math.min(totalPages, self.ledgerPage + 1)
        self:Refresh()
      end,
      onPageSizeChanged = function(value)
        local pageSize = tonumber(value)
        if pageSize == 5 or pageSize == 10 or pageSize == 15 or pageSize == 20 then
          self.ledgerPageSize, self.ledgerPage = pageSize, 1
          self:Refresh()
        end
      end,
    })
    if isPreDibRequestRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "preDibRequests-pagination-controls", preDibPaginationStartedAt)
    end
    if not self.ledgerPagination then return end
    self.pageText = self.ledgerPagination.page
    local preDibTableStartedAt = isPreDibRequestRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    self.aceLedgerScroll = Dibs.AceGUI.AddTable(shell, tablePage.scroll, columns, tableRows, nil, nil, {
      noScrolling = true, fluidColumns = true, headerParent = tablePage.columnHeader,
      widthHint = getOfficerContentWidth(frame, shell),
      horizontalPadding = metrics.tableHorizontalPadding,
      scrollbarReserve = metrics.tableScrollbarReserve, columnGap = metrics.tableColumnGap,
      rowHeight = math.max(metrics.rowHeight, metrics.buttonHeight + 8),
      emptyText = totalCount == 0 and view.lines[1] or nil,
      cellTooltip = compactVault and function(row, index)
        if index == 4 and row.vaultDetails then return row.vaultDetails end
        return nil
      end or nil,
      contextMenu = isPreDibRequestRoute and function(row)
        local request = row and row.preDibRequest
        if not request or request.requestId == nil then return {} end
        return { { text = "View details", callback = function()
          self.preDibRequestDetailsId = request.requestId
          self:Refresh()
        end } }
      end or nil,
    })
    if isPreDibRequestRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "preDibRequests-table-build", preDibTableStartedAt)
    end
    if isPreDibRequestRoute and self.preDibRequestDetailsId ~= nil then
      local selectedRequest
      for _, request in ipairs(preDibRows) do
        if tostring(request.requestId) == tostring(self.preDibRequestDetailsId) then
          selectedRequest = request
          break
        end
      end
      if selectedRequest then
        local details = selectedRequest.details or {}
        Dibs.AceGUI.AddHeader(shell, tablePage.scroll, "Pre-Dib details", selectedRequest.explanation)
        Dibs.AceGUI.AddLabel(shell, tablePage.scroll,
          "Request: " .. tostring(selectedRequest.requestId) ..
          "\nPlayer: " .. tostring(details.player or "Unavailable") ..
          "\nItem: " .. tostring(details.item or "Unavailable") ..
          "\nStatus: " .. tostring(selectedRequest.status and selectedRequest.status.label or "Unknown") ..
          "\nDifficulty: " .. tostring(details.difficulty or "Unknown") ..
          " | Mode: " .. tostring(details.mode or "Unknown") ..
          " | Sync: " .. tostring(details.delivery or "Unknown") ..
          "\nNext action: " .. tostring(selectedRequest.nextAction or "None"), true)
        Dibs.AceGUI.AddButton(shell, tablePage.scroll, "Close details", function()
          self.preDibRequestDetailsId = nil
          self:Refresh()
        end, 120)
      else
        self.preDibRequestDetailsId = nil
      end
    end
    self.ledgerPagination.UpdateState(pageNumber, totalCount, self.ledgerPageSize)
    Dibs.AceGUI.SetValue(self.ledgerPagination.pageSize, tostring(self.ledgerPageSize))
    tablePage.UpdateViewportHeight()
  end
  activateRoute = function(route, syncTree)
    local renderStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin()
    local routePreflightStartedAt
    if Dibs.UIRenderStats and Dibs.UIRenderStats.IsEnabled and Dibs.UIRenderStats.IsEnabled()
      and Dibs.UIRenderStats.Begin then
      routePreflightStartedAt = Dibs.UIRenderStats.Begin(false)
    end
    local shellStatusStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local statusDatabase
    if Dibs.AceGUI.SetShellStatus then
      local _, resolvedDB = Dibs.AceGUI.SetShellStatus(shell)
      statusDatabase = resolvedDB
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "route-shell-status", shellStatusStartedAt)
    end
    local routeResolutionStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.IsEnabled
      and Dibs.UIRenderStats.IsEnabled() and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    local profileEligibilityRoute = (route == "eligibility" or frame.activeTab == "eligibility")
      and Dibs.UIRenderStats and Dibs.UIRenderStats.IsEnabled and Dibs.UIRenderStats.IsEnabled()
    local routeNormalizeStartedAt = profileEligibilityRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    local normalized = normalizeOfficerTab(route or frame.activeTab or "overview")
    if profileEligibilityRoute and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-normalization", routeNormalizeStartedAt)
    end
    local routeVisibilityStartedAt = profileEligibilityRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    local navigationAccess = Dibs.Wizard and Dibs.Wizard.GetNavigationAccess
      and Dibs.Wizard.GetNavigationAccess(nil, statusDatabase) or { routes = { wizard = true } }
    local routeVisible = officerRouteVisible(normalized, statusDatabase, navigationAccess)
    if profileEligibilityRoute and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "eligibility-route-visibility-check", routeVisibilityStartedAt)
    end
    if not routeVisible then
      local role = Dibs.OfficerUI.GetPresentationRole()
      normalized = (role == "gm" or role == "officer") and "wizard" or "overview"
      if normalized == "wizard" and navigationAccess.firstInstall and Dibs.Wizard
        and Dibs.Wizard.GetCurrentStage() == "verify" then Dibs.Wizard.SetCurrentStage("configure") end
    end
    local entries, routeKeys = getOfficerNavigationTree(statusDatabase, navigationAccess), {}
    for _, entry in ipairs(entries) do routeKeys[#routeKeys + 1] = entry.value end
    local treeKey = table.concat(routeKeys, ":")
    if frame._dibsSetupTreeKey ~= treeKey and navigation and navigation.SetTree then
      navigation:SetTree(buildOfficerTree(entries))
      frame._dibsSetupTreeKey = treeKey
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "route-preflight", routePreflightStartedAt)
      Dibs.UIRenderStats.Record("Officer data", normalized .. "-route-resolution", routeResolutionStartedAt)
    end
    local automaticDibsRoute = normalized == "automaticDibs"
    if automaticDibsRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-route-preflight", routePreflightStartedAt)
      Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-route-resolution", routeResolutionStartedAt)
    end
    -- Only reset pagination on an actual tab switch; a same-tab refresh (e.g. Next/Previous) must keep it.
    if normalized ~= frame.activeTab then
      frame.ledgerPage = 1
      frame.ledgerActivationConfirmId = nil
    end
    frame.activeTab, frame.selectedRoute = normalized, normalized
    shell._dibsPerfRoute = "Officer/" .. normalized
    frame.routeDispatchCount = (frame.routeDispatchCount or 0) + 1
    local treeSelectionStartedAt = automaticDibsRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    if syncTree ~= false and navigation and frame._dibsTreeRoute ~= normalized then
      frame._dibsRouteSyncing = true
      Dibs.AceGUI.SelectTree(navigation, officerTreeSelectionValue(normalized, statusDatabase, entries))
      frame._dibsRouteSyncing = false
    end
    if automaticDibsRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-route-tree-selection", treeSelectionStartedAt)
    end
    frame._dibsTreeRoute = normalized
    frame._dibsRenderingRoute = true
    local layoutBatchStartedAt = automaticDibsRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    local layoutBatch = Dibs.AceGUI.BeginLayoutBatch and Dibs.AceGUI.BeginLayoutBatch(contentHost) or nil
    if automaticDibsRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-route-batch-start", layoutBatchStartedAt)
    end
    local routeBodyStartedAt = automaticDibsRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    local routeRenderStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local presentationContext = Dibs.AceGUI.BeginPresentationContext
      and Dibs.AceGUI.BeginPresentationContext() or nil
    local ok, reason = pcall(renderRoute, frame, { db = statusDatabase })
    if presentationContext and Dibs.AceGUI.EndPresentationContext then
      Dibs.AceGUI.EndPresentationContext(presentationContext)
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", normalized .. "-route-render-body", routeRenderStartedAt)
    end
    if automaticDibsRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-route-body", routeBodyStartedAt)
    end
    local routeLayoutFlushStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    local layoutFlushStartedAt = automaticDibsRoute and Dibs.UIRenderStats
      and Dibs.UIRenderStats.Begin and Dibs.UIRenderStats.Begin(false)
    if layoutBatch and Dibs.AceGUI.EndLayoutBatch then Dibs.AceGUI.EndLayoutBatch(layoutBatch) end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", normalized .. "-route-layout-flush", routeLayoutFlushStartedAt)
    end
    if automaticDibsRoute and Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-route-layout-flush", layoutFlushStartedAt)
    end
    frame._dibsRenderingRoute = false
    if not ok then
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer", normalized, renderStartedAt)
      end
      error(reason, 0)
    end
    local routeContentLayoutStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
      and Dibs.UIRenderStats.Begin(false)
    -- The TreeGroup's full layout also reflows every navigation row. Its
    -- selection callback already refreshes that tree, and page rendering only
    -- needs the mounted content host laid out after the batch is resumed.
    if contentHost and contentHost.DoLayout then contentHost:DoLayout() end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer data", normalized .. "-route-content-layout", routeContentLayoutStartedAt)
    end
    if automaticDibsRoute and type(frame.RefreshAutomaticDibsTable) == "function" then
      local tableRefreshStartedAt = Dibs.UIRenderStats and Dibs.UIRenderStats.Begin
        and Dibs.UIRenderStats.Begin(false)
      local tableLayoutBatch = Dibs.AceGUI.BeginLayoutBatch
        and Dibs.AceGUI.BeginLayoutBatch(contentHost) or nil
      local tableRefreshOK, tableRefreshReason = pcall(frame.RefreshAutomaticDibsTable, frame)
      if tableLayoutBatch and Dibs.AceGUI.EndLayoutBatch then
        Dibs.AceGUI.EndLayoutBatch(tableLayoutBatch)
      end
      if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
        Dibs.UIRenderStats.Record("Officer data", "automatic-dibs-post-layout-table-refresh", tableRefreshStartedAt)
      end
      if not tableRefreshOK then
        if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
          Dibs.UIRenderStats.Record("Officer", normalized, renderStartedAt)
        end
        error(tableRefreshReason, 0)
      end
    end
    if Dibs.UIRenderStats and Dibs.UIRenderStats.Record then
      Dibs.UIRenderStats.Record("Officer", normalized, renderStartedAt)
    end
  end
  frame.ActivateRoute = function(self, route)
    activateRoute(route, true)
  end
  frame.Refresh = function(self)
    if self._dibsRenderingRoute then return end
    self.setupGuidanceReport = nil
    activateRoute(self.activeTab, true)
    self._dibsRenderRevision = (self._dibsRenderRevision or 0) + 1
  end

  frame.officerNavigationWidth = OFFICER_TREE_WIDTH
  if shell.AddResizeHandler then
    shell:AddResizeHandler(function(activeShell, width)
      if frame.activeTab ~= "lootTypes" or type(frame.lootRulesResize) ~= "function" then return end
      frame.lootRulesResize(getOfficerContentWidth(frame, activeShell, width))
    end)
  end

  shell.onRelease = function()
    Dibs.OfficerUI.SaveWizardDraft(frame)
    closeRequestDetail()
    closeReasonConfirmation()
    for _, key in ipairs({
      "aceTabs", "contentHost", "mountedPage", "mountedPageHost", "developerSandboxButton", "lootTypeControls",
      "lootRulesScroll", "lootRulesResize", "lootRulesCards", "lootRulesFooter", "lootRulesColumnWidths",
      "lootRulesAvailableWidth", "lootRulesLayoutMode", "lootRulesMinimumWindowWidth", "officerNavigationWidth",
      "enableLootTypes", "defaultLootTypes", "eligibilityAdvanced", "eligibilityFamily", "eligibilitySearchBox",
      "eligibilityTabs", "eligibilityPage", "eligibilityPolicyDrafts", "eligibilityReviewReason",
      "eligibilityReconciliationReason", "eligibilityBalanceConfirmed", "eligibilityBalancePreviewToken",
      "eligibilityBalanceConfirmControl", "eligibilityReconciliationCharacter", "eligibilityRosterSeasonId",
      "announcementTabs", "announcementPage", "announcementPreview", "preDibTemplateInput",
      "reminderTemplateInput", "publicAnnouncementChannel", "officerAnnouncementChannel",
      "disputeStatusFilter", "disputeQuery", "disputeSearchBox", "disputeSelectedId", "disputeReason",
      "disputeStatusMessage", "disputeTechnicalExpanded", "disputeAdvancedExpanded", "disputeHistoryExpanded", "disputeDetailOpen", "requestDetailShell", "requestDetailRoot",
      "disputeAmount", "disputeConfirmed", "disputeTargetRequestId", "disputeCorrectPlayer", "disputeCorrectItem",
      "disputeCorrectPlayerQuery", "disputeCorrectItemQuery", "disputeCorrectItemKey", "disputeItemCatalogByKey",
      "rankRows", "rankDrafts", "rankRowCount", "seasonRankGuildKey", "seasonRankDrafts", "selectedSeasonId", "inputBoundSeasonId", "ledgerPage", "ledgerQuery",
      "preDibRequestDetailsId", "statisticsFromDate", "statisticsToDate", "statisticsPage",
      "seasonalRosterTabs", "seasonalRosterPage", "seasonalRosterCorrectButton",
      "seasonalRosterStateButton", "seasonalRosterCompleteButton",
      "healthFindingPreview", "healthFindingExport", "anonymousAuditExport", "setupGuidanceReport",
      "ledgerTitle", "ledgerText", "aceLedgerScroll", "pageText", "summaryText", "statusText", "activeTab",
      "selectedRoute", "Refresh", "RefreshAutomaticDibsTable", "ReflowAutomaticDibsTable", "automaticDibsTablePage", "dibsAdminTablePage", "automaticDibsCachedDetails", "automaticDibsCachedPresentation", "automaticDibsSearch", "automaticDibsStatusFilter", "automaticDibsPage", "automaticDibsPageSize", "automaticDibsPageIndicator", "automaticDibsPageSizeDropdown", "automaticDibsPreviousPage", "automaticDibsNextPage", "automaticDibsLayoutMode", "automaticDibsStructureMode", "_automaticDibsResizeHandlerInstalled", "_automaticDibsResizeWidth", "_automaticDibsReflowQueued", "_ensureAutomaticReconciliationSnapshot", "_automaticDibsTableRows", "SelectTab", "ActivateRoute", "routeDispatchCount", "_dibsRouteSyncing", "_dibsTreeRoute", "_dibsRenderingRoute", "SetStatus", "CloseHistoryTransfer", "dibsAceGUIShell", "_dibsUiShell",
      "_dibsSkipNextShowRefresh",
    }) do
      frame[key] = nil
    end
  end
  if not frame._dibsOnShowHookInstalled then
    frame._dibsOnShowHookInstalled = true
    frame:HookScript("OnShow", function(self)
      local activeShell = self._dibsUiShell
      if not activeShell or not activeShell._dibsActive then return end
      if self._dibsSkipNextShowRefresh then
        self._dibsSkipNextShowRefresh = nil
        return
      end
      self:Refresh()
    end)
  end
  _G.DibsOfficerFrame = frame
  return frame
end

function Dibs.OfficerUI.CreateWindow(initialRoute, deferInitialRender)
  if _G.DibsOfficerFrame then
    local existingFrame = _G.DibsOfficerFrame
    local existingShell = existingFrame.dibsAceGUIShell
    if existingShell and existingShell.window and type(existingFrame.ActivateRoute) == "function" then
      existingShell.window:SetWidth(980)
      existingShell.window:SetHeight(760)
      if initialRoute then
        existingFrame:ActivateRoute(initialRoute)
      elseif deferInitialRender ~= true and not existingFrame.mountedPage and existingFrame.Refresh then
        existingFrame:Refresh()
      end
      return existingFrame
    end
    -- AceGUI releases route closures when its window closes. Recreate a released
    -- frame instead of returning a stale shell with no navigation callbacks.
    _G.DibsOfficerFrame = nil
  end

  if Dibs.AceGUI and Dibs.AceGUI.IsAvailable and Dibs.AceGUI.IsAvailable() then
    local frame = createAceWindow(initialRoute, deferInitialRender)
    if frame and deferInitialRender ~= true then frame:Refresh() end
    return frame
  end

  local aceShell = nil
  local frame = CreateFrame("Frame", "DibsOfficerFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(640, 650)
  frame:SetPoint("CENTER", 280, 0)
  frame:Hide()
  frame:SetClampedToScreen(true)
  frame:SetToplevel(true)
  frame:SetFrameStrata("DIALOG")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOP", 0, -12)
   title:SetText("RCLootCouncil - Dibs | Officer")

  local closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  closeButton:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)

  if Dibs.Wizard and Dibs.Wizard.GetNavigationAccess
    and not Dibs.Wizard.GetNavigationAccess().routes.overview then
    -- The native fallback cannot host the guided AceGUI workflow. Do not expose
    -- legacy operational controls as a way around its setup prerequisites.
    local setupMessage = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    setupMessage:SetPoint("TOPLEFT", 20, -60)
    setupMessage:SetWidth(580)
    setupMessage:SetJustifyH("LEFT")
    setupMessage:SetText((Dibs.L and Dibs.L.WIZARD_UI_LIBRARY_REQUIRED)
      or "Guided Setup requires the bundled UI libraries. Redeploy the addon and restart WoW to continue.")
    frame.activeTab = "wizard"
    frame.Refresh = function(self) self.activeTab = "wizard" end
    frame.SelectTab = function() frame.activeTab = "wizard" end
    return frame
  end

  local seasonLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  seasonLabel:SetPoint("TOPLEFT", 16, -92)
  seasonLabel:SetWidth(610)
  seasonLabel:SetJustifyH("LEFT")

  local seasonDropdown = nil
  if HAS_DROPDOWN then
    seasonDropdown = CreateFrame("Frame", "DibsOfficerSeasonDropdown", frame, "UIDropDownMenuTemplate")
    seasonDropdown:SetPoint("TOPLEFT", 8, -20)
  end

  local previousSeasonButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  previousSeasonButton:SetSize(32, 22)
  previousSeasonButton:SetPoint("TOPLEFT", 242, -34)
  previousSeasonButton:SetText("<")

  local nextSeasonButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  nextSeasonButton:SetSize(32, 22)
  nextSeasonButton:SetPoint("LEFT", previousSeasonButton, "RIGHT", 4, 0)
  nextSeasonButton:SetText(">")

  local activateSeasonButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  activateSeasonButton:SetSize(84, 22)
  activateSeasonButton:SetPoint("LEFT", nextSeasonButton, "RIGHT", 6, 0)
  activateSeasonButton:SetText("Activate")

  local seasonNameInput = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  seasonNameInput:SetSize(260, 20)
  seasonNameInput:SetPoint("TOPLEFT", 16, -148)
  if seasonNameInput.SetAutoFocus then
    seasonNameInput:SetAutoFocus(false)
  end

  local newSeasonButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  newSeasonButton:SetSize(76, 22)
  newSeasonButton:SetPoint("LEFT", seasonNameInput, "RIGHT", 8, 0)
  newSeasonButton:SetText("Create")

  local renameSeasonButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  renameSeasonButton:SetSize(68, 22)
  renameSeasonButton:SetPoint("LEFT", newSeasonButton, "RIGHT", 4, 0)
  renameSeasonButton:SetText("Rename")

  local deleteSeasonButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  deleteSeasonButton:SetSize(62, 22)
  deleteSeasonButton:SetPoint("LEFT", renameSeasonButton, "RIGHT", 4, 0)
  deleteSeasonButton:SetText("Delete")

  local summaryText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  summaryText:SetPoint("TOPLEFT", 16, -178)
  summaryText:SetWidth(610)
  summaryText:SetJustifyH("LEFT")

  local statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  statusText:SetPoint("TOPLEFT", 16, -256)
  statusText:SetWidth(610)
  statusText:SetJustifyH("LEFT")
  statusText:SetText("Ready")

  local sectionTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  sectionTitle:SetPoint("TOPLEFT", 16, -282)
  sectionTitle:SetText("Rank allocations (choose rank + dibs, then Set)")

  local addRowButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  addRowButton:SetSize(28, 22)
  addRowButton:SetPoint("LEFT", sectionTitle, "RIGHT", 10, 0)
  addRowButton:SetText("+")

  local refreshButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  refreshButton:SetSize(90, 24)
  refreshButton:SetPoint("BOTTOMLEFT", 16, 14)
  refreshButton:SetText("Refresh")

  local dashboardButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  dashboardButton:SetSize(90, 22)
  dashboardButton:SetPoint("TOPLEFT", 16, -116)
  dashboardButton:SetText("Dashboard")

  local playersButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  playersButton:SetSize(76, 22)
  playersButton:SetPoint("LEFT", dashboardButton, "RIGHT", 4, 0)
  playersButton:SetText("Players")

  local preDibsButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  preDibsButton:SetSize(76, 22)
  preDibsButton:SetPoint("LEFT", playersButton, "RIGHT", 4, 0)
  preDibsButton:SetText("Pre-Dibs")

  local historyButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  historyButton:SetSize(76, 22)
  historyButton:SetPoint("LEFT", preDibsButton, "RIGHT", 4, 0)
  historyButton:SetText("History")

  local statisticsButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  statisticsButton:SetSize(72, 22)
  statisticsButton:SetPoint("LEFT", historyButton, "RIGHT", 4, 0)
  statisticsButton:SetText((Dibs.L or {}).OFFICER_NAV_STATISTICS_LABEL or "Stats")

  local settingsButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  settingsButton:SetSize(76, 22)
  settingsButton:SetPoint("LEFT", statisticsButton, "RIGHT", 4, 0)
  settingsButton:SetText("Settings")

  local statisticsFromLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  statisticsFromLabel:SetPoint("TOPLEFT", 16, -145)
  statisticsFromLabel:SetText((Dibs.L or {}).OFFICER_STATISTICS_FROM_SHORT or "From")
  local statisticsFromDateInput = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  statisticsFromDateInput:SetSize(104, 20)
  statisticsFromDateInput:SetPoint("TOPLEFT", frame, "TOPLEFT", 58, -145)
  setControlText(statisticsFromDateInput, "")
  local statisticsToLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  statisticsToLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 174, -145)
  statisticsToLabel:SetText((Dibs.L or {}).OFFICER_STATISTICS_TO_SHORT or "To")
  local statisticsToDateInput = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  statisticsToDateInput:SetSize(104, 20)
  statisticsToDateInput:SetPoint("TOPLEFT", frame, "TOPLEFT", 196, -145)
  setControlText(statisticsToDateInput, "")
  local statisticsApplyButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  statisticsApplyButton:SetSize(70, 22)
  statisticsApplyButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 310, -145)
  statisticsApplyButton:SetText((Dibs.L or {}).OFFICER_STATISTICS_APPLY or "Apply")
  local statisticsClearButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  statisticsClearButton:SetSize(68, 22)
  statisticsClearButton:SetPoint("TOPLEFT", frame, "TOPLEFT", 384, -145)
  statisticsClearButton:SetText((Dibs.L or {}).OFFICER_STATISTICS_CLEAR or "Clear")

  local ledgerTitle = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ledgerTitle:SetPoint("TOPLEFT", 16, -174)
  ledgerTitle:SetText("Dashboard")

  local searchLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  searchLabel:SetPoint("TOPLEFT", 310, -174)
  searchLabel:SetText("Search:")

  local searchBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
  searchBox:SetSize(150, 20)
  searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 6, 0)
  if searchBox.SetAutoFocus then
    searchBox:SetAutoFocus(false)
  end
  setControlText(searchBox, "")

  local clearSearchButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  clearSearchButton:SetSize(52, 22)
  clearSearchButton:SetPoint("LEFT", searchBox, "RIGHT", 6, 0)
  clearSearchButton:SetText("Clear")

  local ledgerText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  ledgerText:SetPoint("TOPLEFT", 16, -198)
  ledgerText:SetWidth(610)
  ledgerText:SetJustifyH("LEFT")

  local previousPageButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  previousPageButton:SetSize(28, 22)
  previousPageButton:SetPoint("BOTTOMLEFT", refreshButton, "RIGHT", 8, 0)
  previousPageButton:SetText("<")

  local pageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  pageText:SetPoint("LEFT", previousPageButton, "RIGHT", 6, 0)
  pageText:SetWidth(100)
  pageText:SetJustifyH("LEFT")

  local nextPageButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  nextPageButton:SetSize(28, 22)
  nextPageButton:SetPoint("LEFT", pageText, "RIGHT", 6, 0)
  nextPageButton:SetText(">")

  frame.summaryText = summaryText
  frame.statusText = statusText
  frame.seasonLabel = seasonLabel
  frame.seasonDropdown = seasonDropdown
  frame.seasonNameInput = seasonNameInput
  frame.ledgerText = ledgerText
  frame.ledgerTitle = ledgerTitle
  frame.pageText = pageText
  frame.searchBox = searchBox
  frame.statisticsFromDateInput = statisticsFromDateInput
  frame.statisticsToDateInput = statisticsToDateInput
  frame.statisticsApplyButton = statisticsApplyButton
  frame.statisticsClearButton = statisticsClearButton
  frame.activeTab = "dashboard"
  frame.ledgerPage = 1
  frame.inputBoundSeasonId = nil
  frame.rankRows = {}
  frame.dibsAceGUIShell = aceShell
  frame.settingsControls = {
    seasonNameInput, newSeasonButton, renameSeasonButton, deleteSeasonButton,
    summaryText, statusText, sectionTitle, addRowButton,
  }

  frame.SetStatus = function(self, msg)
    local text = tostring(msg or "")
    if self.statusText and self.statusText.SetText then
      self.statusText:SetText(text)
    end
    Dibs.Message(text)
  end

  local function ensureRows(count)
    while #frame.rankRows < count do
      table.insert(frame.rankRows, createRankRow(frame, #frame.rankRows + 1))
    end
  end

  ensureRows(3)

  local function refreshSeasonDropdown(self, seasons)
    if not self.seasonDropdown or not HAS_DROPDOWN then
      return
    end

    configureDropdown(self.seasonDropdown, 210, function(_, level)
      if level ~= 1 then
        return
      end
      for _, season in ipairs(seasons) do
        local info = _G.UIDropDownMenu_CreateInfo()
        info.text = tostring(season.name)
        info.func = function()
          self.selectedSeasonId = season.id
          self.inputBoundSeasonId = nil
          setDropdownText(self.seasonDropdown, tostring(season.name))
          self:Refresh()
        end
        info.checked = season.id == self.selectedSeasonId
        _G.UIDropDownMenu_AddButton(info, level)
      end
    end)
  end

  frame.Refresh = function(self)
    self._dibsRenderRevision = (self._dibsRenderRevision or 0) + 1
    local seasons = getSeasonList()
    local current = getSelectedSeason(self)
    if not current and #seasons > 0 then
      current = seasons[#seasons]
      self.selectedSeasonId = current.id
    end

    local activeSeasonId = Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId() or nil
    local selectedName = current and current.name or "None"
    local activeName = (activeSeasonId and findSeasonById(activeSeasonId) and findSeasonById(activeSeasonId).name) or "None"

    self.seasonLabel:SetText("Season: " .. selectedName .. " (active: " .. activeName .. ")")

    if self.seasonNameInput and self.inputBoundSeasonId ~= (current and current.id or nil) then
      setControlText(self.seasonNameInput, selectedName ~= "None" and selectedName or getDefaultSeasonName())
      self.inputBoundSeasonId = current and current.id or nil
    end

    refreshSeasonDropdown(self, seasons)
    if self.seasonDropdown and current then
      setDropdownText(self.seasonDropdown, tostring(current.name))
    end

    self.summaryText:SetText(Dibs.OfficerUI.BuildStatusText(current))

    ensureRows(math.max(3, #seasons > 0 and 3 or 2))
    syncRowsToSeason(self, current)

    local isSettings = self.activeTab == "settings"
    local isStatistics = self.activeTab == "statistics"
    local isSearchable = self.activeTab == "players" or self.activeTab == "predibs" or self.activeTab == "preDibRequests" or self.activeTab == "history"
    setControlsVisible(self.settingsControls, isSettings)
    setControlsVisible(self.rankRows, isSettings)
    setControlsVisible({ self.ledgerTitle, self.ledgerText }, not isSettings)
    setControlsVisible({ searchLabel, searchBox, clearSearchButton }, isSearchable)
    setControlsVisible({
      statisticsFromLabel, statisticsFromDateInput, statisticsToLabel, statisticsToDateInput,
      statisticsApplyButton, statisticsClearButton,
    }, isStatistics)

    if isSettings then
      setControlsVisible({ previousPageButton, pageText, nextPageButton }, false)
      return
    end

    if self.activeTab == "dashboard" then
      self.ledgerTitle:SetText("Dashboard")
      self.ledgerText:SetText(table.concat(Dibs.OfficerUI.BuildDashboardDetails(current), "\n"))
      setControlsVisible({ previousPageButton, pageText, nextPageButton }, false)
      return
    end

    if self.activeTab == "statistics" then
      local statistics = Dibs.OfficerUI.BuildSeasonStatistics(current and current.id or nil)
      local fromDate = self.statisticsFromDate or ""
      local toDate = self.statisticsToDate or ""
      local playerStatistics = Dibs.OfficerUI.BuildPlayerPeriodStatistics(current and current.id or nil, {
        fromDate = fromDate,
        toDate = toDate,
      })
      self.ledgerTitle:SetText((Dibs.L or {}).OFFICER_STATISTICS_TITLE or "Season statistics")
      local lines = {
        "Active players: " .. tostring(statistics.players) .. "\n" ..
        "Transactions: " .. tostring(statistics.transactions) .. "\n" ..
        "Dibs used: " .. tostring(statistics.used) .. "\n" ..
        "Active pre-Dibs: " .. tostring(statistics.activePreDibs),
      }
      if playerStatistics.status == "INVALID_RANGE" then
        lines[#lines + 1] = (Dibs.L or {}).OFFICER_STATISTICS_INVALID_RANGE or "Enter a valid inclusive date range."
      elseif playerStatistics.status == "READY" then
        lines[#lines + 1] = (Dibs.L or {}).OFFICER_STATISTICS_FALLBACK_TITLE
          or "Player activity for the selected period:"
        lines[#lines + 1] = (Dibs.L or {}).OFFICER_STATISTICS_PERIOD_HELP
          or "Date bounds are inclusive; leave both blank for the full season."
        for _, row in ipairs(playerStatistics.rows) do
          local summary = string.format((Dibs.L or {}).OFFICER_STATISTICS_ROW_SUMMARY
            or "%s: %s awards, %s Dibs granted, %s used, %s corrections",
            row.playerName, tostring(row.awards), tostring(row.grantedDibs), tostring(row.usedDibs), tostring(row.corrections))
          if row.partial then
            summary = summary .. " (" .. ((Dibs.L or {}).OFFICER_STATISTICS_PARTIAL or "Partial") .. ")"
          end
          lines[#lines + 1] = summary
        end
        if playerStatistics.unmatchedPlayers > 0 then
          lines[#lines + 1] = (Dibs.L or {}).OFFICER_STATISTICS_UNMATCHED
            or "Some transactions could not be matched to the current guild roster."
        end
        if not playerStatistics.rosterAvailable then
          lines[#lines + 1] = (Dibs.L or {}).OFFICER_STATISTICS_ROSTER_UNAVAILABLE
            or "Guild roster unavailable; only players present in the ledger are shown."
        end
        if playerStatistics.undatedExcluded > 0 then
          lines[#lines + 1] = string.format((Dibs.L or {}).OFFICER_STATISTICS_UNDATED
            or "%d undated transactions were excluded from this period.", playerStatistics.undatedExcluded)
        end
      else
        lines[#lines + 1] = (Dibs.L or {}).OFFICER_STATISTICS_UNAVAILABLE or "Player activity statistics are unavailable."
      end
      self.ledgerText:SetText(table.concat(lines, "\n\n"))
      setControlsVisible({ previousPageButton, pageText, nextPageButton }, false)
      return
    end

    local viewName = self.activeTab == "history" and "actions" or (self.activeTab == "preDibRequests" and "predibs" or self.activeTab)
    local view = Dibs.OfficerUI.GetPagedView(viewName, current and current.id or nil, self.ledgerPage, 8, getControlText(self.searchBox))
    self.ledgerPage = view.page
    self.ledgerTitle:SetText(view.title .. " (" .. tostring(view.totalCount) .. ")")
    self.pageText:SetText("Page " .. tostring(view.page) .. "/" .. tostring(view.totalPages))
    self.ledgerText:SetText(table.concat(view.lines, "\n"))
    setControlsVisible({ previousPageButton, pageText, nextPageButton }, true)
  end

  local function shiftSeason(offset)
    local seasons = getSeasonList()
    if #seasons == 0 then
      return
    end
    local selected = frame.selectedSeasonId
    local idx = 1
    for i, season in ipairs(seasons) do
      if season.id == selected then
        idx = i
        break
      end
    end
    idx = idx + offset
    if idx < 1 then
      idx = #seasons
    elseif idx > #seasons then
      idx = 1
    end
    frame.selectedSeasonId = seasons[idx].id
    frame.inputBoundSeasonId = nil
    frame:Refresh()
  end

  previousSeasonButton:SetScript("OnClick", function()
    shiftSeason(-1)
  end)

  nextSeasonButton:SetScript("OnClick", function()
    shiftSeason(1)
  end)

  activateSeasonButton:SetScript("OnClick", function()
    local selected = getSelectedSeason(frame)
    if not selected then
      frame:SetStatus("No season selected.")
      return
    end
    local result = Dibs.ProtectedActions.Execute("season.set", nil, { seasonId = selected.id })
    frame:SetStatus(result.ok and ("Active season: " .. tostring(selected.name)) or result.diagnostic)
    frame:Refresh()
  end)

  newSeasonButton:SetScript("OnClick", function()
    local typed = trimText(getControlText(frame.seasonNameInput))
    local name = makeUniqueSeasonName(typed ~= "" and typed or getDefaultSeasonName())
    local result = Dibs.ProtectedActions.Execute("season.create", nil, { name = name })
    if result.ok and result.value then
      frame.selectedSeasonId = result.value.id
      frame.inputBoundSeasonId = nil
      frame:SetStatus("Created season: " .. tostring(result.value.name))
      setControlText(frame.seasonNameInput, getDefaultSeasonName())
    else
      frame:SetStatus(result.diagnostic or "Failed to create season.")
    end
    frame:Refresh()
  end)

  renameSeasonButton:SetScript("OnClick", function()
    local selected = getSelectedSeason(frame)
    if not selected then
      frame:SetStatus("No season selected.")
      return
    end

    local typed = trimText(getControlText(frame.seasonNameInput))
    if typed == "" then
      frame:SetStatus("Enter a season name first.")
      return
    end

    local duplicate = findSeasonByName(typed, selected.id)
    if duplicate then
      frame:SetStatus("A season with this name already exists.")
      return
    end

    local result = Dibs.ProtectedActions.Execute("season.rename", nil, { seasonId = selected.id, name = typed })
    if result.ok and result.value then
      frame.inputBoundSeasonId = nil
      frame:SetStatus("Season renamed: " .. tostring(result.value.name))
    else
      frame:SetStatus(result.diagnostic or "Unable to rename the selected season.")
    end
    frame:Refresh()
  end)

  deleteSeasonButton:SetScript("OnClick", function()
    local selected = getSelectedSeason(frame)
    if not selected then
      frame:SetStatus("No season selected.")
      return
    end

    local seasons = getSeasonList()
    if #seasons <= 1 then
      frame:SetStatus("At least one season must remain.")
      return
    end

    local result = Dibs.ProtectedActions.Execute("season.archive", nil, { seasonId = selected.id })
    if result.ok and result.value then
      frame.selectedSeasonId = nil
      frame.inputBoundSeasonId = nil
      frame:SetStatus("Season archived: " .. tostring(result.value.name))
    else
      frame:SetStatus(result.diagnostic or "Unable to delete the selected season.")
    end
    frame:Refresh()
  end)

  addRowButton:SetScript("OnClick", function()
    ensureRows(#frame.rankRows + 1)
    frame:Refresh()
  end)

  refreshButton:SetScript("OnClick", function()
    frame:Refresh()
  end)

  local function selectTab(tab)
    frame.activeTab = tab
    frame.ledgerPage = 1
    frame:Refresh()
  end

  frame.SelectTab = selectTab
  if aceShell then
    frame.aceTabs = Dibs.AceGUI.AddTabs(aceShell, {
      { text = "Dashboard", value = "dashboard" },
      { text = "Players", value = "players" },
      { text = "Pre-Dibs", value = "predibs" },
      { text = "History", value = "history" },
      { text = "Statistics", value = "statistics" },
      { text = "Settings", value = "settings" },
    }, selectTab)
    frame.aceLedgerScroll = Dibs.AceGUI.AddScrollableList(aceShell)
    frame.aceLedgerSearch = Dibs.AceGUI.AddSearch(aceShell, function(value)
      setControlText(frame.searchBox, value)
      frame.ledgerPage = 1
      frame:Refresh()
    end)
    frame.aceLedgerPagination = Dibs.AceGUI.AddPagination(aceShell, function()
      frame.ledgerPage = math.max(1, (frame.ledgerPage or 1) - 1)
      frame:Refresh()
    end, function()
      frame.ledgerPage = (frame.ledgerPage or 1) + 1
      frame:Refresh()
    end)
  end

  dashboardButton:SetScript("OnClick", function() selectTab("dashboard") end)
  playersButton:SetScript("OnClick", function() selectTab("players") end)
  preDibsButton:SetScript("OnClick", function() selectTab("predibs") end)
  historyButton:SetScript("OnClick", function() selectTab("history") end)
  statisticsButton:SetScript("OnClick", function() selectTab("statistics") end)
  statisticsApplyButton:SetScript("OnClick", function()
    frame.statisticsFromDate = getControlText(statisticsFromDateInput)
    frame.statisticsToDate = getControlText(statisticsToDateInput)
    frame:Refresh()
  end)
  statisticsClearButton:SetScript("OnClick", function()
    setControlText(statisticsFromDateInput, "")
    setControlText(statisticsToDateInput, "")
    frame.statisticsFromDate, frame.statisticsToDate = "", ""
    frame:Refresh()
  end)
  settingsButton:SetScript("OnClick", function() selectTab("settings") end)
  searchBox:SetScript("OnTextChanged", function()
    frame.ledgerPage = 1
    frame:Refresh()
  end)
  clearSearchButton:SetScript("OnClick", function()
    setControlText(searchBox, "")
    frame.ledgerPage = 1
    frame:Refresh()
  end)
  previousPageButton:SetScript("OnClick", function()
    frame.ledgerPage = math.max(1, (frame.ledgerPage or 1) - 1)
    frame:Refresh()
  end)
  nextPageButton:SetScript("OnClick", function()
    frame.ledgerPage = (frame.ledgerPage or 1) + 1
    frame:Refresh()
  end)

  frame:HookScript("OnShow", function(self)
    if self._dibsSkipNextShowRefresh then
      self._dibsSkipNextShowRefresh = nil
      return
    end
    self:Refresh()
  end)

  _G.DibsOfficerFrame = frame
  if deferInitialRender ~= true and frame.Refresh then frame:Refresh() end
  return frame
end

function Dibs.OfficerUI.ManageStandaloneAdmin(target, appoint)
  return Dibs.ProtectedActions.Execute(appoint and "admin.appoint" or "admin.revoke", nil, { target = target, reason = "Officer UI" })
end

function Dibs.OfficerUI.GetCandidateFallback(playerName, itemID)
  if not Dibs.RCLootCouncil or not Dibs.RCLootCouncil.GetStatusForCandidate then
    return nil, (Dibs.L and Dibs.L.RC_STATUS_UNAVAILABLE) or "RCLootCouncil status is unavailable."
  end
  local status = Dibs.RCLootCouncil.GetStatusForCandidate(playerName, itemID)
  local availability = Dibs.RCLootCouncil.GetAvailability and Dibs.RCLootCouncil.GetAvailability() or "absent"
  if availability ~= "operational" then
    status.diagnostic = (Dibs.L and Dibs.L.RC_COMPATIBILITY_FALLBACK) or "RCLootCouncil candidate integration is unavailable; using the local Dibs display."
  end
  return status, status.diagnostic
end

---@return table|nil frame Officer window when UI is available.
-- Side effects: Creates/shows the permission-filtered officer control center.
function Dibs.OfficerUI.Show()
  if not canViewOfficerData() then
    Dibs.Message("Only the guild master or an officer may open the officer view.")
    return nil
  end
  local previousFrame = _G.DibsOfficerFrame
  local previousRenderRevision = previousFrame and tonumber(previousFrame._dibsRenderRevision) or 0
  local frame = Dibs.OfficerUI.CreateWindow()
  local shell = frame.dibsAceGUIShell
  if shell and shell.window then
    shell.window:SetWidth(800)
    shell.window:SetHeight(720)
  else
    frame:SetSize(800, 720)
  end
  local wasShown = frame:IsShown()
  local renderedBeforeShow = frame ~= previousFrame
    or (tonumber(frame._dibsRenderRevision) or 0) > previousRenderRevision
  if not wasShown and renderedBeforeShow then
    frame._dibsSkipNextShowRefresh = true
  end
  frame:Show()
  frame:Raise()
  if wasShown and frame.Refresh then
    frame:Refresh()
  end

  return frame
end

---@param forceShow boolean|nil Force visible state when true.
---@return boolean visible Whether the officer window is visible after the toggle.
function Dibs.OfficerUI.Toggle(forceShow)
  if not canViewOfficerData() then
    Dibs.Message("Only the guild master or an officer may open the officer view.")
    return false
  end
  if type(InCombatLockdown) == "function" and InCombatLockdown() then
    Dibs.OfficerUI.pendingToggle = forceShow ~= false
    Dibs.Message((Dibs.L and Dibs.L.UI_DEFERRED_COMBAT) or "Officer UI will open after combat.")
    return false
  end

  local frame = Dibs.OfficerUI.CreateWindow()
  local wasShown = frame:IsShown()
  if forceShow then
    frame:Show()
    frame:Raise()
  elseif frame:IsShown() then
    frame:Hide()
  else
    frame:Show()
    frame:Raise()
  end

  if frame:IsShown() and wasShown and frame.Refresh then
    frame:Refresh()
  end

  return frame:IsShown()
end

function Dibs.OfficerUI.CreateSeason(name)
  if not Dibs.ProtectedActions then
    return nil
  end
  local result = Dibs.ProtectedActions.Execute("season.create", nil, { name = name })
  return result.ok and result.value or nil, result
end

local combatFrame = CreateFrame("Frame")
combatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
combatFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
combatFrame:SetScript("OnEvent", function(_, event)
  if event == "GUILD_ROSTER_UPDATE" then
    local frame = _G.DibsOfficerFrame
    if frame then frame.dibsAdminRosterLoading = nil end
    if frame then frame.automaticDibsRosterLoading = nil end
    if frame and (frame.activeTab == "dibsAdmin" or frame.activeTab == "automaticDibs") and frame.IsShown and frame:IsShown() then
      if type(InCombatLockdown) == "function" and InCombatLockdown() then
        frame.dibsAdminRosterRefreshPending = true
      elseif frame.Refresh then
        frame.dibsAdminStatus = ""
        frame.automaticDibsStatus = ""
        frame:Refresh()
      end
    end
    return
  end
  local frame = _G.DibsOfficerFrame
  if frame and frame.dibsAdminRosterRefreshPending then
    frame.dibsAdminRosterRefreshPending = nil
    frame.dibsAdminStatus = ""
    frame.automaticDibsStatus = ""
    if (frame.activeTab == "dibsAdmin" or frame.activeTab == "automaticDibs") and frame.Refresh then frame:Refresh() end
  end
  if Dibs.OfficerUI.pendingToggle then
    Dibs.OfficerUI.pendingToggle = nil
    Dibs.OfficerUI.Toggle(true)
  end
end)
