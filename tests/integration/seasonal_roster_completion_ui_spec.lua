local loader = require("helpers.load_addon")

local function load(locale)
  local _, dibs = loader.load({ withAce3 = true, wow = { locale = locale or "enUS", guildLeader = true,
    guildMembers = { "Tester-Realm", "Player-Realm" }, guildRankIndices = { [1] = 0, [2] = 3 } } })
  -- These service-boundary UI cases exercise an already configured guild.
  -- Fresh/partial route gating has its own real-state navigation suites.
  dibs.Wizard.GetNavigationAccess = function()
    return { foundationReady = true, preservedHistory = true,
      routes = { wizard = true, seasonalRoster = true, vault = true, history = true },
      dependencies = { seasonConfigured = true, rosterConfigured = true, ranksPublished = true, ledgerReady = true } }
  end
  return dibs
end

-- Capture the shared adapter's controls, preserving callback semantics without
-- coupling service-boundary checks to native frame geometry.
local function capture(dibs)
  local controls = { buttons = {}, dropdowns = {}, edits = {}, checks = {}, labels = {}, tables = {} }
  dibs.AceGUI.AddButton = function(_, _, text, callback)
    controls.buttons[text] = callback; return {}
  end
  dibs.AceGUI.AddDropdown = function(_, _, text, values, callback)
    controls.dropdowns[text] = { values = values, callback = callback }; return {}
  end
  dibs.AceGUI.AddEditBox = function(_, _, text, callback)
    controls.edits[text] = callback; return { SetText = function() end }
  end
  dibs.AceGUI.AddMultilineEditBox = dibs.AceGUI.AddEditBox
  dibs.AceGUI.AddCheckBox = function(_, _, text, value, callback)
    controls.checks[text] = callback; return {}
  end
  dibs.AceGUI.AddLabel = function(_, _, text) controls.labels[#controls.labels + 1] = text end
  dibs.AceGUI.AddHeader = function() end
  dibs.AceGUI.AddInlineGroup = function() return {} end
  dibs.AceGUI.AddTable = function(_, _, columns, rows, height, actions, options)
    controls.tables[#controls.tables + 1] = { rows = rows, columns = columns, options = options }
  end
  dibs.AceGUI.AddPaginationFooter = function(_, _, options)
    controls.pager = options; return { UpdateState = function() end }
  end
  dibs.AceGUI.SetValue = function() end
  dibs.Permissions.Evaluate = function() return { allowed = true } end
  return controls
end

local function hasText(values, expected)
  for _, value in ipairs(values) do
    if type(value) == "string" and value:find(expected, 1, true) then return true end
  end
  return false
end

local function frame()
  return { Refresh = function(self) self.refreshes = (self.refreshes or 0) + 1 end }
end

local function advanceSeasonFormToReview(dibs, controls, render)
  for _ = 1, 3 do
    local nextStep = controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT]
    assert_not_nil(nextStep)
    nextStep()
    render()
  end
end

describe("Seasonal roster completion UI", function()
  it("restores pre-activation dates and nights with reason, preview and explicit confirmation", function()
    local dibs = load("frFR")
    local originalDate, originalTime = _G.date, _G.time
    register_reset(function() _G.date, _G.time = originalDate, originalTime end)
    _G.date, _G.time = os.date, os.time
    assert_true(dibs.Governance.AdoptInitial(nil, { reason = "Timing UI",
      officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
      policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
    assert_true(dibs.OperationalPolicy.AdoptInitial(nil, { allowPublicPreDibs = true, preDibModes = {} }))
    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = true }, nil, "Timing UI"))
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Timing UI", startAt = dibs.GetTimestamp() + 10000,
      registrationStartAt = dibs.GetTimestamp() - 100, raidRules = "Published rules", promotionPolicy = "Manual review",
      raidSchedule = { { weekday = 3, startTime = "19:00", durationMinutes = 150,
        timeZone = "America/Toronto", difficulty = "HEROIC" } } }, "timing-ui-create")
    assert_true(created.ok, tostring(created.code))
    assert_true(dibs.SeasonalRoster.SetRegistrationState(created.value, "OPEN", 1,
      "timing-ui-open", "Open registration").ok)
    local controls, view = capture(dibs), frame()
    local function render()
      local seasons = dibs.SeasonalRoster.ListSeasons()
      dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, seasons[1], seasons)
    end
    render()
    assert_nil(view.seasonConfig)
    assert_not_nil(view.seasonTiming)
    local before = loader.snapshotProductionState(dibs)
    controls.buttons[dibs.L.SEASONAL_ROSTER_PREVIEW_TIMING]()
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_REASON_REQUIRED, view.seasonalRosterMessage)
    controls.edits[dibs.L.SEASONAL_ROSTER_TIMING_REASON]("Reviewed evenings")
    view.seasonTiming.sections = { schedule = true }
    render()
    controls.edits[dibs.L.SEASONAL_ROSTER_SCHEDULE_TIME]("21:15")
    controls.buttons[dibs.L.SEASONAL_ROSTER_PREVIEW_TIMING]()
    assert_not_nil(view.seasonTiming.confirmation)
    assert_true(loader.productionStateEquals(dibs, before))
    render()
    controls.edits[dibs.L.SEASONAL_ROSTER_TIMING_REASON]("Reviewed evenings again")
    assert_nil(view.seasonTiming.confirmation)
    controls.buttons[dibs.L.SEASONAL_ROSTER_CONFIRM_TIMING]()
    assert_true(loader.productionStateEquals(dibs, before))
    render()
    controls.buttons[dibs.L.SEASONAL_ROSTER_CONFIRM_TIMING]()
    assert_equal(dibs.L.SEASONAL_ROSTER_TIMING_SAVED, view.seasonalRosterMessage)
    assert_nil(view.seasonTiming)
    local saved = dibs.SeasonalRoster.ListSeasons()[1]
    assert_equal("21:15", saved.raidSchedule[1].startTime)
    assert_equal(150, saved.raidSchedule[1].durationMinutes)
    assert_equal("America/Toronto", saved.raidSchedule[1].timeZone)
    assert_equal("HEROIC", saved.raidSchedule[1].difficulty)
    assert_equal("Published rules", saved.raidRules)
  end)

  it("retains stale timing inputs, reloads explicitly and rejects a callback from another guild", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    local guild = "timing-guild"
    dibs.GetGuildKey = function() return guild end
    local season = { seasonId = "S", revision = 2, raidSchedule = {},
      lifecycle = { seasonStatus = "REVIEW" } }
    dibs.OfficerUI.RenderSeasonTimingConfiguration({}, {}, view, season)
    view.seasonTiming.reason = "Keep local edits"
    view.seasonTiming.confirmation = "Old preview"
    local state = view.seasonTiming
    season.revision = 3
    dibs.OfficerUI.RenderSeasonTimingConfiguration({}, {}, view, season)
    assert_equal(state, view.seasonTiming)
    assert_equal(2, state.revision)
    assert_nil(state.confirmation)
    assert_equal("Keep local edits", state.reason)
    local writes = 0
    dibs.SeasonalRoster.PreviewSeasonTiming = function() writes = writes + 1; error("wrong guild") end
    guild = "another-guild"
    controls.buttons[dibs.L.SEASONAL_ROSTER_PREVIEW_TIMING]()
    assert_equal(0, writes)
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_GUILD_CONTEXT_CHANGED, view.seasonalRosterMessage)
    controls.buttons[dibs.L.SEASONAL_ROSTER_RELOAD_CONFIGURATION]()
    assert_nil(view.seasonTiming)
    dibs.OfficerUI.RenderSeasonTimingConfiguration({}, {}, view, {
      seasonId = "active", revision = 1, lifecycle = { seasonStatus = "ACTIVE" } })
    assert_nil(view.seasonTiming)
  end)

  it("shows only published rich-text revisions to players and retains stale officer drafts", function()
    local dibs = load()
    assert_true(dibs.Governance.AdoptInitial(nil, { reason = "Published policy UI",
      officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
      policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
    assert_true(dibs.OperationalPolicy.AdoptInitial(nil, { allowPublicPreDibs = true, preDibModes = {} }))
    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = true }, nil, "Policy UI"))
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Policy UI", startAt = dibs.GetTimestamp() + 10000,
      registrationStartAt = dibs.GetTimestamp() - 100, raidRules = "Original **rules**",
      promotionPolicy = "Manual review" }, "policy-ui-create")
    assert_true(created.ok, tostring(created.code))
    assert_true(dibs.SeasonalRoster.SetRegistrationState(created.value, "OPEN", 1,
      "policy-ui-open", "Open registration").ok)
    local controls, view = capture(dibs), frame()
    local editorCallback, viewers, order = nil, {}, {}
    local addButton = dibs.AceGUI.AddButton
    dibs.AceGUI.AddButton = function(shell, parent, label, callback)
      order[#order + 1] = label; return addButton(shell, parent, label, callback)
    end
    dibs.AceGUI.AddRichTextEditor = function(_, _, label, _, callback)
      order[#order + 1] = label
      if label == dibs.L.SEASONAL_ROSTER_RULES then editorCallback = callback end
      return { SetText = function() end }
    end
    dibs.AceGUI.AddPlainTextEditor = function() return { SetText = function() end } end
    dibs.AceGUI.AddRichTextViewer = function(_, _, label, source)
      viewers[#viewers + 1] = { label = label, source = source }; return {}
    end
    local function rulesViewer()
      for index = #viewers, 1, -1 do
        if viewers[index].label:find(dibs.L.SEASONAL_ROSTER_RULES, 1, true) == 1 then return viewers[index] end
      end
    end
    view.seasonalRosterPublishedSections = { sections = { rules = true } }
    dibs.OfficerUI.RenderSeasonPublishedPolicy({}, {}, view, dibs.SeasonalRoster.ListSeasons()[1])
    local publishIndex, editorIndex
    for index, label in ipairs(order) do
      if label == dibs.L.SEASONAL_ROSTER_PUBLISH_POLICY then publishIndex = index end
      if label == dibs.L.SEASONAL_ROSTER_RULES then editorIndex = index end
    end
    assert_true(publishIndex < editorIndex)
    editorCallback("Updated **rules**\n[[color=#FFFFFF|detail]]")
    local player = dibs.PlayerUI.CreateWindow()
    player.SelectTab("seasonal-roster")
    assert_equal("Original **rules**", rulesViewer().source)
    assert_true(rulesViewer().label:find(string.format(dibs.L.SEASONAL_ROSTER_PUBLISHED_REVISION, 1), 1, true) ~= nil)
    controls.buttons[dibs.L.SEASONAL_ROSTER_PUBLISH_POLICY]()
    assert_equal(dibs.L.SEASONAL_ROSTER_POLICY_PUBLISH_FAILED .. dibs.L.SEASONAL_ROSTER_CODE_REASON_REQUIRED,
      view.seasonalRosterPolicyMessage)
    assert_equal(1, dibs.SeasonalRoster.ListSeasons()[1].rulesRevision or 1)
    local labelCount = #controls.labels
    dibs.OfficerUI.RenderSeasonPublishedPolicy({}, {}, view, dibs.SeasonalRoster.ListSeasons()[1])
    local shownBesidePublish = false
    for index = labelCount + 1, #controls.labels do
      if controls.labels[index] == view.seasonalRosterPolicyMessage then shownBesidePublish = true end
    end
    assert_true(shownBesidePublish)
    controls.edits[dibs.L.SEASONAL_ROSTER_POLICY_REASON]("Reviewed publication")
    controls.buttons[dibs.L.SEASONAL_ROSTER_PUBLISH_POLICY]()
    assert_equal(dibs.L.SEASONAL_ROSTER_POLICY_PUBLISHED, view.seasonalRosterMessage)
    player:Refresh()
    assert_equal("Updated **rules**\n[[color=#FFFFFF|detail]]", rulesViewer().source)
    assert_true(rulesViewer().label:find(string.format(dibs.L.SEASONAL_ROSTER_PUBLISHED_REVISION, 2), 1, true) ~= nil)
    dibs.OfficerUI.RenderSeasonPublishedPolicy({}, {}, view, dibs.SeasonalRoster.ListSeasons()[1])
    editorCallback("Unsaved local policy")
    local season = dibs.SeasonalRoster.ListSeasons()[1]
    assert_true(dibs.SeasonalRoster.PublishSeasonPolicy(created.value, { raidRules = "Remote policy" }, season.revision,
      "policy-ui-remote", "Another reviewed publication").ok)
    dibs.OfficerUI.RenderSeasonPublishedPolicy({}, {}, view, dibs.SeasonalRoster.ListSeasons()[1])
    controls.edits[dibs.L.SEASONAL_ROSTER_POLICY_REASON]("Stale publication")
    controls.buttons[dibs.L.SEASONAL_ROSTER_PUBLISH_POLICY]()
    assert_equal("Unsaved local policy", view.seasonalRosterPublishedRules)
    assert_true(view.seasonalRosterMessage:find(dibs.L.SEASONAL_ROSTER_CODE_STALE_REVISION, 1, true) ~= nil)
    player:Refresh()
    assert_equal("Remote policy", rulesViewer().source)
  end)

  it("publishes a shared draft and restores an earlier revision through preview-bound confirmation", function()
    local dibs = load()
    assert_true(dibs.Governance.AdoptInitial(nil, { reason = "Draft UI",
      officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
      policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
    assert_true(dibs.OperationalPolicy.AdoptInitial(nil, { allowPublicPreDibs = true, preDibModes = {} }))
    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = true }, nil, "Draft UI"))
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Draft UI", startAt = dibs.GetTimestamp() + 10000,
      registrationStartAt = dibs.GetTimestamp() - 100, raidRules = "Original rules",
      promotionPolicy = "Manual review" }, "draft-ui-create")
    assert_true(created.ok, tostring(created.code))
    local controls, view = capture(dibs), frame()
    dibs.AceGUI.AddRichTextEditor = function() return { SetText = function() end } end
    dibs.AceGUI.AddPlainTextEditor = function() return { SetText = function() end } end
    dibs.AceGUI.AddRichTextViewer = function() return {} end
    view.seasonalRosterPublishedSections = { sections = { rules = true } }
    local function render()
      dibs.OfficerUI.RenderSeasonPublishedPolicy({}, {}, view, dibs.SeasonalRoster.ListSeasons()[1])
    end
    render()
    view.seasonalRosterPublishedRules = "Draft rules"
    controls.buttons[dibs.L.SEASONAL_ROSTER_DRAFT_SAVE]()
    assert_equal(dibs.L.SEASONAL_ROSTER_POLICY_DRAFT_SAVED, view.seasonalRosterMessage)
    assert_equal("Original rules", dibs.SeasonalRoster.ListSeasons()[1].raidRules)
    render()
    controls.buttons[dibs.L.SEASONAL_ROSTER_DRAFT_REVIEW_PUBLISH]()
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_REASON_REQUIRED, view.seasonalRosterMessage)
    controls.edits[dibs.L.SEASONAL_ROSTER_POLICY_DRAFT_REASON]("Reviewed draft")
    controls.buttons[dibs.L.SEASONAL_ROSTER_DRAFT_REVIEW_PUBLISH]()
    assert_not_nil(view.seasonPolicyDraft.confirmation)
    assert_equal("Original rules", dibs.SeasonalRoster.ListSeasons()[1].raidRules)
    render()
    controls.buttons[dibs.L.SEASONAL_ROSTER_DRAFT_CONFIRM_PUBLISH]()
    assert_equal(dibs.L.SEASONAL_ROSTER_DRAFT_PUBLISHED, view.seasonalRosterMessage)
    local season = dibs.SeasonalRoster.ListSeasons()[1]
    assert_equal("Draft rules", season.raidRules)
    assert_equal("PUBLISHED", dibs.SeasonalRoster.GetPolicyDraft(created.value).current.status)

    view.seasonRevisionSelected, view.seasonRevisionSelectedSeasonId = 1, created.value
    dibs.OfficerUI.RenderSeasonRevisionDetail({}, {}, view, season)
    assert_nil(controls.buttons[dibs.L.SEASONAL_ROSTER_RESTORE_TIMING])
    controls.edits[dibs.L.SEASONAL_ROSTER_RESTORE_REASON]("Back to original")
    controls.buttons[dibs.L.SEASONAL_ROSTER_RESTORE_RULES]()
    assert_not_nil(view.seasonRevisionRestore.confirmation)
    assert_equal("Draft rules", dibs.SeasonalRoster.ListSeasons()[1].raidRules)
    dibs.OfficerUI.RenderSeasonRevisionDetail({}, {}, view, season)
    controls.buttons[dibs.L.SEASONAL_ROSTER_CONFIRM_RESTORE_RULES]()
    assert_equal(dibs.L.SEASONAL_ROSTER_RESTORED, view.seasonalRosterMessage)
    local restored = dibs.SeasonalRoster.ListSeasons()[1]
    assert_equal("Original rules", restored.raidRules)
    assert_equal(season.revision + 1, restored.revision)
  end)

  it("edits named catalog fields without dropping history or rebasing stale drafts", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    local names, descriptions, active, writes = {}, {}, {}, {}
    dibs.AceGUI.AddEditBox = function(_, _, label, callback)
      if label == dibs.L.SEASONAL_ROSTER_CATEGORY_NAME then names[#names + 1] = callback end
      return { SetText = function() end }
    end
    dibs.AceGUI.AddMultilineEditBox = function(_, _, _, callback)
      descriptions[#descriptions + 1] = callback
      return { SetText = function() end }
    end
    dibs.AceGUI.AddCheckBox = function(_, _, _, _, callback)
      active[#active + 1] = callback
      return {}
    end
    dibs.SeasonalRoster.UpdateCategoryCatalog = function(id, entries, revision, reason)
      writes[#writes + 1] = { id = id, entries = entries, revision = revision, reason = reason }
      return { ok = false, code = "STALE_REVISION" }
    end
    local season = { seasonId = "S", revision = 2, categoryCatalog = {
      { id = "MYTHIC", name = "Mythic", description = "Original", active = true, version = 3, order = 1 },
      { id = "OLD", name = "Historical", description = "Retained", active = false, version = 1, order = 2 },
    } }
    view.seasonalRosterChangeReason = "Rename synthetic category"
    dibs.OfficerUI.RenderSeasonCategoryCatalog({}, {}, view, season)
    names[1]("Progression team")
    descriptions[1]("A named explanation without pipe syntax")
    active[2](false)
    assert_equal("Mythic", season.categoryCatalog[1].name)
    assert_equal(0, #writes)
    local snapshot = view.seasonCategoryDrafts.S
    season.revision = 3
    dibs.OfficerUI.RenderSeasonCategoryCatalog({}, {}, view, season)
    assert_equal(snapshot, view.seasonCategoryDrafts.S)
    assert_equal("Progression team", snapshot.entries[1].name)
    controls.buttons[dibs.L.SEASONAL_ROSTER_SAVE_STATUS_CATALOG]()
    assert_equal("S", writes[1].id)
    assert_equal(2, writes[1].revision)
    assert_equal(2, #writes[1].entries)
    assert_equal("MYTHIC", writes[1].entries[1].id)
    assert_equal("OLD", writes[1].entries[2].id)
    assert_false(writes[1].entries[2].active)
    assert_equal("Retained", writes[1].entries[2].description)
    assert_equal("Rename synthetic category", writes[1].reason)
    assert_equal(snapshot, view.seasonCategoryDrafts.S)
    assert_true(view.seasonalRosterMessage:find(dibs.L.SEASONAL_ROSTER_CODE_STALE_REVISION, 1, true) ~= nil)
    controls.buttons[dibs.L.SEASONAL_ROSTER_RELOAD_CATALOG]()
    assert_nil(view.seasonCategoryDrafts.S)
  end)

  it("keeps catalog drafts by season and blocks a saved callback after changing guild", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    local guild, writes = "guild-one", 0
    dibs.GetGuildKey = function() return guild end
    dibs.SeasonalRoster.UpdateCategoryCatalog = function() writes = writes + 1; return { ok = true } end
    local season = { seasonId = "A", revision = 1,
      categoryCatalog = { { id = "MYTHIC", name = "Mythic", active = true } } }
    dibs.OfficerUI.RenderSeasonCategoryCatalog({}, {}, view, season)
    controls.buttons[dibs.L.SEASONAL_ROSTER_ADD_CATEGORY]()
    local state = view.seasonCategoryDrafts.A
    assert_equal(2, #state.entries)
    state.entries[2].id, state.entries[2].name = "CUSTOM", "Guild team"
    local save = controls.buttons[dibs.L.SEASONAL_ROSTER_SAVE_STATUS_CATALOG]
    dibs.OfficerUI.RenderSeasonCategoryCatalog({}, {}, view, { seasonId = "B", revision = 1, categoryCatalog = {} })
    dibs.OfficerUI.RenderSeasonCategoryCatalog({}, {}, view, season)
    assert_equal(state, view.seasonCategoryDrafts.A)
    assert_equal("CUSTOM", state.entries[2].id)
    guild = "guild-two"
    save()
    assert_equal(0, writes)
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_GUILD_CONTEXT_CHANGED, view.seasonalRosterMessage)
  end)

  it("shows Operations dates and approved count without loading the roster or writing", function()
    local dibs = load("frFR")
    local controls, view = capture(dibs), frame()
    local rows = {}
    dibs.AceGUI.AddSummaryRow = function(_, _, label, value) rows[label] = value end
    dibs.SeasonalRoster.GetOfficerEnrollments = function()
      error("Operations must use the existing season summary, not load the roster")
    end
    local before = #dibs.Ledger.GetAllTransactions()
    dibs.OfficerUI.RenderSeasonOverview({}, {}, view, { seasonId = "S", name = "Synthetic",
      startAt = dibs.GetTimestamp(), registrationStartAt = dibs.GetTimestamp(),
      enrollmentCount = 1, lifecycle = { registrationStatus = "OPEN" } })
    assert_equal("1", rows[dibs.L.SEASONAL_ROSTER_APPROVED])
    assert_equal(dibs.L.SEASONAL_ROSTER_NOT_SET, rows[dibs.L.SEASONAL_ROSTER_END_DATE])
    assert_not_nil(rows[dibs.L.SEASONAL_ROSTER_START_DATE])
    controls.buttons[dibs.L.UI_TAB_ROSTER]()
    assert_equal("roster", view.seasonalRosterPage)
    assert_equal(before, #dibs.Ledger.GetAllTransactions())
  end)

  it("edits rank rows for the selected season without borrowing another season's drafts", function()
    local dibs = load("frFR")
    local controls, view = capture(dibs), frame()
    local sections, writes, guild = {}, {}, "guild-a"
    local rules = {
      A = { ["0"] = { rankIndex = 0, allocation = 4, enabled = true } },
      B = { ["0"] = { rankIndex = 0, allocation = 8, enabled = true } },
    }
    dibs.GetGuildKey = function() return guild end
    dibs.RankRules.GetRulesForSeason = function(id) return rules[id] or {} end
    dibs.OperationalPolicy.IsModuleEnabled = function() return true end
    dibs.ProtectedActions.Execute = function(action, _, payload)
      assert_equal("rank.set", action)
      writes[#writes + 1] = payload
      return { ok = true }
    end
    dibs.AceGUI.AddSection = function(_, _, label)
      local section = { label = label, buttons = {}, checks = {} }
      sections[#sections + 1] = section
      return section
    end
    dibs.AceGUI.AddInlineGroup = function(_, parent) return parent end
    dibs.AceGUI.AddTooltip = function() end
    dibs.AceGUI.AddButton = function(_, parent, label, callback)
      parent.buttons[label] = callback
      return {}
    end
    dibs.AceGUI.AddCheckBox = function(_, parent, label, _, callback)
      parent.checks[label] = callback
      return {}
    end
    local function render(id)
      sections = {}
      dibs.OfficerUI.RenderSeasonRankConfiguration({}, {}, view, { seasonId = id })
    end

    view.selectedSeasonId = "active-not-selected"
    render("A")
    assert_equal(0, #writes)
    rules.A["0"].allocation = 6
    render("A")
    sections[1].buttons["+"]()
    render("B")
    sections[1].checks[dibs.L.RANK_DIBS_ENABLED](false)
    sections[1].buttons[dibs.L.SEASONAL_ROSTER_SAVE_RANK]()
    assert_equal("B", writes[1].seasonId)
    assert_equal(8, writes[1].allocation)
    assert_false(writes[1].enabled)
    render("A")
    sections[1].buttons[dibs.L.SEASONAL_ROSTER_SAVE_RANK]()
    assert_equal("A", writes[2].seasonId)
    assert_equal(7, writes[2].allocation)
    assert_true(writes[2].enabled)
    guild = "guild-b"
    sections[1].buttons[dibs.L.SEASONAL_ROSTER_SAVE_RANK]()
    assert_equal(2, #writes)
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_GUILD_CONTEXT_CHANGED, view.seasonalRosterMessage)
    render("A")
    assert_nil(view.seasonRankDrafts.A[0])
    sections[1].buttons[dibs.L.SEASONAL_ROSTER_SAVE_RANK]()
    assert_equal(6, writes[3].allocation)
  end)

  it("keeps an unconfigured rank unsaved and surfaces protected-action failure", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    local sections, writes = {}, 0
    dibs.RankRules.GetRulesForSeason = function() return {} end
    dibs.OperationalPolicy.IsModuleEnabled = function() return true end
    dibs.ProtectedActions.Execute = function(_, _, payload)
      writes = writes + 1
      assert_equal(0, payload.allocation)
      assert_false(payload.enabled)
      return { ok = false, code = "GUILD_ADMIN_REQUIRED" }
    end
    dibs.AceGUI.AddSection = function(_, _, label)
      local section = { label = label, buttons = {} }
      sections[#sections + 1] = section
      return section
    end
    dibs.AceGUI.AddInlineGroup = function(_, parent) return parent end
    dibs.AceGUI.AddTooltip = function() end
    dibs.AceGUI.AddButton = function(_, parent, label, callback)
      parent.buttons[label] = callback
      return {}
    end
    dibs.OfficerUI.RenderSeasonRankConfiguration({}, {}, view, { seasonId = "A" })
    assert_equal(0, writes)
    local found = false
    for _, label in ipairs(controls.labels) do
      if label == dibs.L.SEASONAL_ROSTER_RANK_UNCONFIGURED then found = true end
    end
    assert_true(found)
    sections[1].buttons[dibs.L.SEASONAL_ROSTER_SAVE_RANK]()
    assert_equal(1, writes)
    assert_equal(dibs.OfficerUI.SeasonalText("GUILD_ADMIN_REQUIRED"), view.seasonalRosterMessage)
    dibs.OperationalPolicy.IsModuleEnabled = function() return false end
    sections[1].buttons[dibs.L.SEASONAL_ROSTER_SAVE_RANK]()
    assert_equal(1, writes)
    assert_equal(dibs.OfficerUI.SeasonalText("MODULE_DISABLED"), view.seasonalRosterMessage)
  end)

  it("saves a rank to the selected season through the real protected action", function()
    local dibs = load()
    local first = dibs.ProtectedActions.Execute("season.create", nil, { name = "First" })
    local second = dibs.ProtectedActions.Execute("season.create", nil, { name = "Second" })
    assert_true(first.ok)
    assert_true(second.ok)
    local activeBefore = dibs.GetCurrentSeasonId()
    local controls, view = capture(dibs), frame()
    local sections = {}
    dibs.AceGUI.AddSection = function()
      local section = { buttons = {} }
      sections[#sections + 1] = section
      return section
    end
    dibs.AceGUI.AddInlineGroup = function(_, parent) return parent end
    dibs.AceGUI.AddTooltip = function() end
    dibs.AceGUI.AddButton = function(_, parent, label, callback)
      parent.buttons[label] = callback
      return {}
    end
    view.selectedSeasonId = first.value.id
    dibs.OfficerUI.RenderSeasonRankConfiguration({}, {}, view, { seasonId = second.value.id })
    sections[1].buttons["+"]()
    sections[1].buttons[dibs.L.SEASONAL_ROSTER_SAVE_RANK]()
    local saved = dibs.RankRules.GetRankAllocation(second.value.id, 0)
    assert_not_nil(saved)
    assert_equal(1, saved.allocation)
    assert_false(saved.enabled)
    assert_nil(dibs.RankRules.GetRankAllocation(first.value.id, 0))
    assert_equal(activeBefore, dibs.GetCurrentSeasonId())
  end)

  it("requires reason and explicit preview-bound confirmation before activation", function()
    local dibs = load()
    local controls, view, calls = capture(dibs), frame(), 0
    local season = { seasonId = "season-ui", revision = 4 }
    local preview = { previewId = "preview-1", ready = true }
    dibs.SeasonalRoster.ActivateSeason = function(id, previewId, revision, operation, reason, actor, confirmed)
      calls = calls + 1
      assert_equal(season.seasonId, id); assert_equal("preview-1", previewId); assert_equal(4, revision)
      assert_true(#operation > 0); assert_equal("Reviewed cohort", reason); assert_true(confirmed)
      return { ok = true }
    end
    local function render() dibs.OfficerUI.RenderSeasonCommit({}, {}, view, season, preview, false) end
    render()
    controls.buttons[dibs.L.SEASONAL_ROSTER_ACTIVATE]()
    assert_equal(0, calls)
    assert_equal(dibs.OfficerUI.SeasonalText("CONFIRMATION_REQUIRED"), view.seasonalRosterMessage)
    render()
    controls.checks[dibs.L.SEASONAL_ROSTER_CONFIRM_ACTIVATE](true)
    controls.buttons[dibs.L.SEASONAL_ROSTER_ACTIVATE]()
    assert_equal(0, calls)
    assert_equal(dibs.OfficerUI.SeasonalText("REASON_REQUIRED"), view.seasonalRosterMessage)
    render()
    controls.edits[dibs.L.SEASONAL_ROSTER_ADMIN_REASON]("Reviewed cohort")
    controls.checks[dibs.L.SEASONAL_ROSTER_CONFIRM_ACTIVATE](true)
    controls.buttons[dibs.L.SEASONAL_ROSTER_ACTIVATE]()
    assert_equal(1, calls)
    assert_false(view.seasonActivateConfirmed)
    assert_equal(dibs.L.SEASONAL_ROSTER_ACTIVATED, view.seasonalRosterMessage)
  end)

  it("invalidates confirmation when preview or reason changes and hides unauthorized commits", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    local season = { seasonId = "season-ui", revision = 1 }
    dibs.OfficerUI.RenderSeasonCommit({}, {}, view, season, { previewId = "old", ready = true }, false)
    controls.checks[dibs.L.SEASONAL_ROSTER_CONFIRM_ACTIVATE](true)
    dibs.OfficerUI.RenderSeasonCommit({}, {}, view, season, { previewId = "new", ready = true }, false)
    assert_false(view.seasonActivateConfirmed)
    controls.checks[dibs.L.SEASONAL_ROSTER_CONFIRM_ACTIVATE](true)
    controls.edits[dibs.L.SEASONAL_ROSTER_ADMIN_REASON]("changed reason")
    assert_false(view.seasonActivateConfirmed)
    controls.buttons = {}
    dibs.Permissions.Evaluate = function() return { allowed = false } end
    dibs.OfficerUI.RenderSeasonCommit({}, {}, view, season, { previewId = "new", ready = true }, false)
    assert_nil(controls.buttons[dibs.L.SEASONAL_ROSTER_ACTIVATE])
  end)

  it("sends reconciliation dependencies, preserves conflict messages and never retries a stale preview", function()
    local dibs = load("frFR")
    local controls, view, calls = capture(dibs), frame(), 0
    local preview = { seasonId = "season-ui", previewId = "drift", ready = true, seasonRevision = 5,
      rosterRevision = 9, sourceLedgerRevision = "ledger-7" }
    dibs.SeasonalRoster.ApplySeasonReconciliation = function(actor, id, revisions, operation, reason, confirmed)
      calls = calls + 1
      assert_equal("drift", id); assert_equal(5, revisions.seasonRevision); assert_equal(9, revisions.rosterRevision)
      assert_equal("ledger-7", revisions.sourceLedgerRevision); assert_equal("season-ui", revisions.seasonId)
      assert_equal("Rang vérifié", reason); assert_true(confirmed)
      return { ok = false, code = "STALE_REVISION" }
    end
    dibs.OfficerUI.RenderSeasonCommit({}, {}, view, { seasonId = "season-ui", revision = 5 }, preview, true)
    controls.edits[dibs.L.SEASONAL_ROSTER_ADMIN_REASON]("Rang vérifié")
    controls.checks[dibs.L.SEASONAL_ROSTER_CONFIRM_RECONCILE](true)
    controls.buttons[dibs.L.SEASONAL_ROSTER_APPLY_RECONCILE]()
    assert_equal(1, calls); assert_nil(view.seasonalRosterReconciliationPreview)
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_STALE_REVISION, view.seasonalRosterMessage)
    controls.buttons[dibs.L.SEASONAL_ROSTER_APPLY_RECONCILE]()
    assert_equal(1, calls)
  end)

  it("bounds reconciliation rows, reports affected people and blocks unready application", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    local preview = { seasonId = "season-ui", previewId = "drift", ready = false, rows = {},
      blockers = { { code = "GUILD_ADMIN_REQUIRED" } } }
    for index = 1, 61 do preview.rows[index] = { character = "Player" .. index, assignedAllocation = 3, allocation = 5, delta = 2 } end
    dibs.SeasonalRoster.PreviewSeasonReconciliation = function() return preview end
    view.seasonalRosterReconciliationPreview = preview
    dibs.OfficerUI.RenderSeasonReconciliation({}, {}, view, { seasonId = "season-ui", revision = 5 })
    assert_equal(20, #controls.tables[1].rows)
    assert_not_nil(controls.pager)
    assert_nil(controls.buttons[dibs.L.SEASONAL_ROSTER_APPLY_RECONCILE])
    assert_equal(string.format(dibs.L.SEASONAL_ROSTER_RECONCILE_COUNTS, 61, 61), controls.labels[1])
    controls.pager.onNext(); assert_equal(2, view.seasonalRosterReconciliationPage)
  end)

  it("delegates preserved history reads and exposes no write action while disabled", function()
    local dibs = load()
    local controls = capture(dibs)
    dibs.SeasonalRoster.GetPreservedHistory = function()
      return { { seasonId = "old", name = "Old season", revision = 3, lifecycleState = "ARCHIVED" } }
    end
    dibs.OfficerUI.RenderPreservedSeasonHistory({}, {}, frame())
    assert_equal("Old season", controls.tables[1].rows[1][2])
    assert_nil(next(controls.buttons))
    local found = false
    for _, entry in ipairs(dibs.OfficerUI.GetNavigationTree()) do if entry.value == "seasonalRoster" then found = true end end
    assert_true(found)
  end)

  it("binds player declarations to authenticated identity and selected season", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    dibs.SeasonalRoster.GetSeasonIdentityReview = function() return { revision = 7, relationships = {}, mainChanges = {} } end
    dibs.SeasonalRoster.DeclareRelationship = function(id, input, revision)
      assert_equal("selected-season", id); assert_equal(7, revision)
      assert_equal(dibs.GetPlayerName(), input.mainCharacter); assert_equal("Alt-Realm", input.altCharacter)
      return { ok = true }
    end
    dibs.SeasonalRoster.RequestMainChange = function() return { ok = false, code = "OWNER_MISMATCH" } end
    dibs.PlayerUI.RenderSeasonIdentity({}, {}, view, { seasonId = "selected-season", revision = 7 })
    controls.edits[dibs.L.SEASONAL_ROSTER_ALT_CHARACTER]("Alt-Realm")
    controls.buttons[dibs.L.SEASONAL_ROSTER_DECLARE_ALT]()
    assert_equal(dibs.L.SEASONAL_ROSTER_IDENTITY_SUBMITTED, view.seasonalRosterMessage)
    controls.buttons[dibs.L.SEASONAL_ROSTER_REQUEST_MAIN]()
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_OWNER_MISMATCH, view.seasonalRosterMessage)
  end)

  it("validates calendar dates and fractional time before submitting a draft", function()
    local dibs = load()
    local value, failure = dibs.OfficerUI.ParseSeasonDateTime("2026-02-30", "12", "00", true)
    assert_nil(value); assert_equal("INVALID_DATE", failure)
    value, failure = dibs.OfficerUI.ParseSeasonDateTime("2026-11-14", "12.5", "00", true)
    assert_nil(value); assert_equal("INVALID_TIME", failure)
    value, failure = dibs.OfficerUI.ParseSeasonDateTime("", "00", "00", false)
    assert_nil(value); assert_nil(failure)
  end)

  it("loads the second season's own form and revision before saving after a season switch", function()
    local dibs = load()
    local selectSeason, save, saved
    local dropdown, button = dibs.AceGUI.AddDropdown, dibs.AceGUI.AddButton
    dibs.AceGUI.AddDropdown = function(shell, parent, label, values, callback, ...)
      if label == dibs.L.SEASONAL_ROSTER_SEASON then selectSeason = callback end
      return dropdown(shell, parent, label, values, callback, ...)
    end
    dibs.AceGUI.AddButton = function(shell, parent, label, callback, ...)
      if label == dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT then save = callback end
      return button(shell, parent, label, callback, ...)
    end
    dibs.SeasonalRoster.ListSeasons = function()
      return {
        { seasonId = "A", name = "A", revision = 1, categories = { "RAIDER" },
          lifecycle = { registrationStatus = "OPEN" } },
        { seasonId = "B", name = "B", revision = 2, categories = { "RAIDER" },
          lifecycle = { registrationStatus = "OPEN" } },
      }
    end
    dibs.SeasonalRoster.GetOwnEnrollments = function(id)
      return { { enrollmentId = "own-" .. id, character = "Character" .. id .. "-Realm", revision = id == "A" and 3 or 8,
        classFileName = "DRUID", primarySpec = id == "A" and "102" or "105",
        roles = { id == "A" and "DAMAGER" or "HEALER" },
        categoryId = "RAIDER", requestedPath = "STANDARD", status = "ACTIVE" } }
    end
    dibs.SeasonalRoster.GetSeasonIdentityReview = function() return { revision = 0, relationships = {}, mainChanges = {} } end
    dibs.SeasonalRoster.GetPublicRosterPage = function()
      return { rows = {}, page = 1, pages = 1, total = 0 }
    end
    dibs.SeasonalRoster.UpsertOwnEnrollment = function(id, input, revision)
      saved = { id = id, input = input, revision = revision }; return { ok = false, code = "STALE_REVISION" }
    end
    local window = dibs.PlayerUI.CreateWindow()
    window.SelectTab("seasonal-roster")
    assert_equal("CharacterA-Realm", window.seasonalRosterCharacter)
    window.seasonalRosterPrimarySpec = "unsaved-A-edit"
    selectSeason("B")
    assert_equal("CharacterB-Realm", window.seasonalRosterCharacter)
    assert_equal("105", window.seasonalRosterPrimarySpec)
    save()
    assert_equal("B", saved.id); assert_equal(8, saved.revision)
    assert_equal("CharacterB-Realm", saved.input.character)
    assert_equal("HEALER", saved.input.roles[1])
    assert_equal("DRUID", saved.input.classFileName)
    assert_equal("own-B", saved.input.enrollmentId)
  end)

  it("separates player season tasks without submitting or losing enrollment drafts", function()
    local dibs = load()
    local identityRenders, rosterReads, writes = 0, 0, 0
    local dropdowns, addDropdown = {}, dibs.AceGUI.AddDropdown
    local messages, addLabel, unavailable = {}, dibs.AceGUI.AddLabel, false
    local rosterEmptyText, addTable = nil, dibs.AceGUI.AddTable
    dibs.AceGUI.AddLabel = function(shell, parent, text, ...)
      messages[#messages + 1] = text
      return addLabel(shell, parent, text, ...)
    end
    dibs.AceGUI.AddTable = function(shell, parent, columns, rows, height, actions, options)
      rosterEmptyText = options and options.emptyText
      return addTable(shell, parent, columns, rows, height, actions, options)
    end
    dibs.AceGUI.AddDropdown = function(shell, parent, label, values, callback, ...)
      local control = addDropdown(shell, parent, label, values, callback, ...)
      dropdowns[label] = control
      return control
    end
    dibs.SeasonalRoster.ListSeasons = function()
      return { { seasonId = "A", name = "Season A", revision = 1, categories = { "RAIDER" },
        lifecycle = { registrationStatus = "OPEN" } } }
    end
    dibs.SeasonalRoster.GetOwnEnrollments = function() return {} end
    dibs.SeasonalRoster.GetPublicRosterPage = function()
      rosterReads = rosterReads + 1
      if unavailable then return nil, "ROSTER_UNAVAILABLE" end
      return { rows = {}, page = 1, pages = 1, total = 0, status = "CATCHING_UP" }
    end
    dibs.PlayerUI.RenderSeasonIdentity = function() identityRenders = identityRenders + 1 end
    dibs.SeasonalRoster.UpsertOwnEnrollment = function() writes = writes + 1 end
    local window = dibs.PlayerUI.CreateWindow()
    window.SelectTab("seasonal-roster")
    assert_equal("enrollment", window.seasonalRosterTabs.selected)
    assert_not_nil(window.seasonalRosterCharacterInput)
    assert_equal(0, identityRenders)
    assert_equal(0, rosterReads)
    window.seasonalRosterCharacterInput.callbacks.OnTextChanged(nil, nil, "Draft-Realm")
    window.seasonalRosterTabs:SelectTab("characters")
    assert_nil(window.seasonalRosterCharacterInput)
    assert_equal(1, identityRenders)
    assert_equal(0, rosterReads)
    window.seasonalRosterTabs:SelectTab("roster")
    assert_equal(1, rosterReads)
    assert_equal(1, identityRenders)
    local function hasMessage(expected)
      for _, message in ipairs(messages) do
        if type(message) == "string" and message:find(expected, 1, true) then return true end
      end
      return false
    end
    assert_true(hasMessage(dibs.L.SEASONAL_ROSTER_CATCHING_UP))
    assert_equal(dibs.L.SEASONAL_ROSTER_EMPTY, rosterEmptyText)
    local categoryFilter = dibs.L.SEASONAL_ROSTER_CATEGORY_FILTER or "Category filter"
    dropdowns[categoryFilter].callbacks.OnValueChanged(nil, nil, "RAIDER")
    dropdowns[dibs.L.SEASONAL_ROSTER_SORT].callbacks.OnValueChanged(nil, nil, "class")
    window.seasonalRosterTabs:SelectTab("enrollment")
    assert_equal("Draft-Realm", window.seasonalRosterCharacter)
    assert_equal("A", window.seasonalRosterSeasonId)
    assert_equal(0, writes)
    window.seasonalRosterTabs:SelectTab("roster")
    assert_equal("RAIDER", dropdowns[categoryFilter].value)
    assert_equal("class", dropdowns[dibs.L.SEASONAL_ROSTER_SORT].value)
    assert_equal(0, writes)
    unavailable, messages = true, {}
    window:Refresh()
    assert_true(hasMessage("ROSTER_UNAVAILABLE"))
    assert_equal(0, writes)
  end)

  it("renders a bounded officer review list inside the real shared window", function()
    local dibs = load()
    local rowCount, widths
    local addTable = dibs.AceGUI.AddTable
    dibs.AceGUI.AddTable = function(shell, parent, columns, rows, height, actions, options)
      if columns[1].title == dibs.L.SEASONAL_ROSTER_CHARACTER then rowCount, widths = #rows, columns end
      return addTable(shell, parent, columns, rows, height, actions, options)
    end
    dibs.SeasonalRoster.ListSeasons = function()
      return { { seasonId = "officer-ui", revision = 2, name = "Reviewed season", registrationState = "CLOSED",
        categories = { "MYTHIC" }, lifecycle = { seasonStatus = "REVIEW", registrationStatus = "CLOSED" } } }
    end
    dibs.SeasonalRoster.GetSeasonIdentityReview = function() return { revision = 2, relationships = {}, mainChanges = {} } end
    dibs.SeasonalRoster.GetOfficerEnrollments = function()
      local rows = {}
      for index = 1, 65 do rows[index] = { enrollmentId = "row" .. index, character = "Character" .. index,
        categoryId = "RAIDER", status = "PENDING_REVIEW", primarySpec = "balance", roles = { "DAMAGER" }, revision = 1 } end
      return rows
    end
    dibs.SeasonalRoster.GetSeasonRevisionHistory = function() return {} end
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    window:ActivateRoute("seasonalRoster")
    window.seasonalRosterTabs:SelectTab("roster")
    assert_equal(20, rowCount)
    assert_equal(3, widths[1].weight)
    assert_true(widths[1].minWidth > 0)
    assert_not_nil(window.seasonalRosterCorrectButton)
    assert_equal("seasonalRoster", window.activeTab)
  end)

  it("shows localized class and specialization names in the Officer roster and correction form", function()
    local dibs = load()
    local enrollment = { enrollmentId = "shaman-enrollment", character = "Player-Realm",
      classFileName = "SHAMAN", categoryId = "MYTHIC", requestedPath = "CORE_PROGRESSION",
      status = "PENDING_REVIEW", primarySpec = "264", secondarySpec = "262",
      roles = { "HEALER", "DAMAGER" }, revision = 2 }
    dibs.SeasonalRoster.ListSeasons = function()
      return { { seasonId = "officer-class-ui", revision = 2, name = "Class UI",
        registrationState = "CLOSED", categories = { "RAIDER" },
        lifecycle = { seasonStatus = "REVIEW", registrationStatus = "CLOSED" } } }
    end
    dibs.SeasonalRoster.GetSeasonIdentityReview = function()
      return { revision = 2, relationships = {}, mainChanges = {} }
    end
    dibs.SeasonalRoster.GetOfficerEnrollments = function() return { enrollment } end
    dibs.SeasonalRoster.GetSeasonRevisionHistory = function() return {} end
    local savedPatch
    dibs.SeasonalRoster.AdminUpdateEnrollment = function(_, _, patch)
      savedPatch = patch
      return { ok = true }
    end
    local controls = capture(dibs)
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    window:ActivateRoute("seasonalRoster")
    window.seasonalRosterTabs:SelectTab("roster")

    local rosterTable
    for _, captured in ipairs(controls.tables) do
      if captured.columns[1] and captured.columns[1].title == dibs.L.SEASONAL_ROSTER_CHARACTER then
        rosterTable = captured
        break
      end
    end
    assert_not_nil(rosterTable)
    local classColumn
    for index, column in ipairs(rosterTable.columns) do
      if column.title == dibs.L.SEASONAL_ROSTER_CLASS then classColumn = index; break end
    end
    assert_not_nil(classColumn)
    assert_equal("Shaman", rosterTable.rows[1][classColumn])
    assert_equal(dibs.L.SEASONAL_ROSTER_PATH_CORE_MYTHIC, rosterTable.rows[1][3])
    local pathControl = controls.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
    assert_not_nil(pathControl)
    assert_equal(dibs.L.SEASONAL_ROSTER_PATH_CORE_MYTHIC, pathControl.values.CORE_PROGRESSION)
    local enrollmentChoice = controls.dropdowns[dibs.L.SEASONAL_ROSTER_EDIT_ENROLLMENT].values[enrollment.enrollmentId]
    assert_true(enrollmentChoice:find(dibs.L.SEASONAL_ROSTER_PATH_CORE_MYTHIC, 1, true) ~= nil)
    assert_equal("Restoration", rosterTable.rows[1][5])
    assert_equal("Elemental", rosterTable.rows[1][6])

    local classControl = controls.dropdowns[dibs.L.SEASONAL_ROSTER_CLASS]
    assert_not_nil(classControl)
    assert_equal("Shaman", classControl.values.SHAMAN)
    local primaryControl = controls.dropdowns[dibs.L.SEASONAL_ROSTER_PRIMARY_SPEC]
    local secondaryControl = controls.dropdowns[dibs.L.SEASONAL_ROSTER_SECONDARY_SPEC]
    assert_not_nil(primaryControl)
    assert_not_nil(secondaryControl)
    assert_equal("Restoration", primaryControl.values["264"])
    assert_equal("Elemental", secondaryControl.values["262"])

    controls.edits[dibs.L.SEASONAL_ROSTER_ADMIN_REASON]("Verified specialization")
    controls.buttons[dibs.L.SEASONAL_ROSTER_SAVE_CORRECTION]()
    assert_equal("SHAMAN", savedPatch.classFileName)
    assert_equal("MYTHIC", savedPatch.categoryId)
    assert_equal("CORE_PROGRESSION", savedPatch.requestedPath)
    assert_equal("PENDING_REVIEW", savedPatch.status)
    assert_equal("264", savedPatch.primarySpec)
    assert_equal("262", savedPatch.secondarySpec)
  end)

  it("hides new Progression choices for Heroic while retaining a legacy request label", function()
    local dibs = load()
    local enrollment = { enrollmentId = "heroic-enrollment", character = "Player-Realm",
      categoryId = "MYTHIC", requestedPath = "CORE_PROGRESSION", status = "PENDING_REVIEW",
      primarySpec = "264", roles = { "HEALER" }, revision = 1 }
    dibs.SeasonalRoster.ListSeasons = function()
      return { { seasonId = "heroic-path-ui", revision = 1, name = "Heroic",
        registrationState = "CLOSED", categories = { "MYTHIC", "HEROIC" },
        lifecycle = { seasonStatus = "REVIEW", registrationStatus = "CLOSED" } } }
    end
    dibs.SeasonalRoster.GetSeasonIdentityReview = function()
      return { revision = 1, relationships = {}, mainChanges = {} }
    end
    dibs.SeasonalRoster.GetOfficerEnrollments = function() return { enrollment } end
    dibs.SeasonalRoster.GetSeasonRevisionHistory = function() return {} end
    local controls = capture(dibs)
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    window:ActivateRoute("seasonalRoster")
    window.seasonalRosterTabs:SelectTab("roster")

    local pathControl = controls.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
    assert_not_nil(pathControl)
    assert_equal(dibs.L.SEASONAL_ROSTER_PATH_CORE_MYTHIC, pathControl.values.CORE_PROGRESSION)
    controls.dropdowns[dibs.L.SEASONAL_ROSTER_CATEGORY].callback("HEROIC")
    pathControl = controls.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
    assert_nil(pathControl.values.CORE_PROGRESSION)
    assert_equal("STANDARD", window.seasonalRosterEditRequestedPath)
    assert_true(hasText(controls.labels, dibs.L.SEASONAL_ROSTER_HEROIC_PATH_RESET))

    enrollment.categoryId, enrollment.requestedPath, enrollment.revision = "HEROIC", "CORE_PROGRESSION", 2
    window:Refresh()
    pathControl = controls.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
    assert_equal(dibs.L.SEASONAL_ROSTER_PATH_HEROIC_LEGACY, pathControl.values.CORE_PROGRESSION)
  end)

  it("separates officer season tasks while preserving selected season and unsaved reason", function()
    local dibs = load()
    local configRenders, identityRenders, rosterReads, writes = 0, 0, 0, 0
    dibs.SeasonalRoster.ListSeasons = function()
      return { { seasonId = "A", name = "Season A", revision = 2, registrationState = "CLOSED",
        categories = { "RAIDER" }, lifecycle = { seasonStatus = "REVIEW", registrationStatus = "CLOSED" } } }
    end
    dibs.SeasonalRoster.GetSeasonRevisionHistory = function() return {} end
    dibs.SeasonalRoster.GetOfficerEnrollments = function() rosterReads = rosterReads + 1; return {} end
    dibs.SeasonalRoster.SetRegistrationState = function() writes = writes + 1 end
    dibs.OfficerUI.RenderSeasonConfiguration = function() configRenders = configRenders + 1 end
    dibs.OfficerUI.RenderSeasonIdentity = function() identityRenders = identityRenders + 1 end
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    assert_equal("operations", window.seasonalRosterTabs.selected)
    assert_equal(0, configRenders)
    assert_equal(0, identityRenders)
    assert_equal(0, rosterReads)
    window.seasonalRosterChangeReason = "Draft reason"
    window.seasonalRosterTabs:SelectTab("configuration")
    assert_equal(1, configRenders)
    window.seasonalRosterTabs:SelectTab("identity")
    assert_equal(1, identityRenders)
    window.seasonalRosterTabs:SelectTab("roster")
    assert_equal(1, rosterReads)
    window.seasonalRosterTabs:SelectTab("history")
    assert_equal("A", window.seasonalRosterSeasonId)
    assert_equal("Draft reason", window.seasonalRosterChangeReason)
    assert_equal(0, writes)
  end)

  it("localizes permissions, confirmation and stale revision recovery in both languages", function()
    local english = load("enUS").L.SEASONAL_ROSTER_CODE_STALE_REVISION
    local dibs = load("frFR")
    assert_true(english ~= dibs.L.SEASONAL_ROSTER_CODE_STALE_REVISION)
    for _, code in ipairs({ "PERMISSION_DENIED", "GUILD_ADMIN_REQUIRED", "MODULE_DISABLED", "REASON_REQUIRED",
      "STALE_REVISION", "STALE_PREVIEW", "OPERATION_CONFLICT", "CONFIRMATION_REQUIRED" }) do
      assert_true(dibs.OfficerUI.SeasonalText(code) ~= code, code)
    end
  end)

  it("declares and reviews Main / Alt through real seasonal services and rejects a stale review", function()
    local dibs = load()
    assert_true(dibs.Governance.AdoptInitial(nil, { reason = "identity UI test",
      officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
      policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
    assert_true(dibs.OperationalPolicy.AdoptInitial(nil, { allowPublicPreDibs = true, preDibModes = {} }))
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Identity season", startAt = dibs.GetTimestamp() + 100,
      registrationStartAt = dibs.GetTimestamp() }, "identity-ui-create")
    assert_true(created.ok, tostring(created.code))
    local season = dibs.SeasonalRoster.ListSeasons()[1]
    local controls, view = capture(dibs), frame()
    dibs.PlayerUI.RenderSeasonIdentity({}, {}, view, season)
    controls.edits[dibs.L.SEASONAL_ROSTER_ALT_CHARACTER]("Alt-Realm")
    controls.buttons[dibs.L.SEASONAL_ROSTER_DECLARE_ALT]()
    assert_equal(dibs.L.SEASONAL_ROSTER_IDENTITY_SUBMITTED, view.seasonalRosterMessage)
    local review = dibs.SeasonalRoster.GetSeasonIdentityReview(season.seasonId)
    assert_equal(1, #review.relationships)
    assert_equal("pending", review.relationships[1].status)
    dibs.OfficerUI.RenderSeasonIdentity({}, {}, view, season)
    controls.edits[dibs.L.SEASONAL_ROSTER_REVIEW_REASON]("Explicit identity review")
    local approve = controls.buttons[dibs.L.SEASONAL_ROSTER_APPROVE .. " — Alt-Realm"]
    assert_not_nil(approve)
    approve()
    review = dibs.SeasonalRoster.GetSeasonIdentityReview(season.seasonId)
    assert_equal("approved", review.relationships[1].status)
    assert_equal(dibs.L.SEASONAL_ROSTER_IDENTITY_REVIEWED, view.seasonalRosterMessage)
    approve()
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_STALE_REVISION, view.seasonalRosterMessage)
    dibs.PlayerUI.RenderSeasonIdentity({}, {}, view, season)
    controls.edits[dibs.L.SEASONAL_ROSTER_ALT_CHARACTER]("Alt-Realm")
    controls.buttons[dibs.L.SEASONAL_ROSTER_REQUEST_MAIN]()
    assert_equal(dibs.L.SEASONAL_ROSTER_IDENTITY_SUBMITTED, view.seasonalRosterMessage)
    dibs.OfficerUI.RenderSeasonIdentity({}, {}, view, season)
    local identityTable = controls.tables[#controls.tables]
    for _, row in ipairs(identityTable.rows) do
      if row.kind == "main" then identityTable.options.onRowClick(row) end
    end
    dibs.OfficerUI.RenderSeasonIdentity({}, {}, view, season)
    controls.buttons[dibs.L.SEASONAL_ROSTER_APPROVE .. " — Alt-Realm"]()
    review = dibs.SeasonalRoster.GetSeasonIdentityReview(season.seasonId)
    assert_equal("approved", review.mainChanges[1].status)
    assert_equal(14 * 86400, review.mainChanges[1].probationEndsAt - review.mainChanges[1].effectiveAt)
    assert_not_nil(review.mainChanges[1].approverId)
  end)

  it("preserves suspension through the canonical seasonal review with reason and stale guards", function()
    local dibs = load()
    require("helpers.configured_addon").foundation(dibs)
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Suspension review",
      startAt = dibs.GetTimestamp() + 100, registrationStartAt = dibs.GetTimestamp() }, "suspension-review")
    assert_true(created.ok, tostring(created.code))
    local season = dibs.SeasonalRoster.ListSeasons()[1]
    local controls, view = capture(dibs), frame()
    dibs.PlayerUI.RenderSeasonIdentity({}, {}, view, season)
    controls.edits[dibs.L.SEASONAL_ROSTER_ALT_CHARACTER]("Player-Realm")
    controls.buttons[dibs.L.SEASONAL_ROSTER_DECLARE_ALT]()
    dibs.OfficerUI.RenderSeasonIdentity({}, {}, view, season)
    local suspend = assert(controls.buttons[dibs.L.UI_IDENTITY_SUSPEND .. " — Player-Realm"])
    suspend()
    assert_equal("pending", dibs.SeasonalRoster.GetSeasonIdentityReview(season.seasonId).relationships[1].status)
    controls.edits[dibs.L.SEASONAL_ROSTER_REVIEW_REASON]("Explicit suspension")
    suspend()
    assert_equal("suspended", dibs.SeasonalRoster.GetSeasonIdentityReview(season.seasonId).relationships[1].status)
    suspend()
    assert_equal(dibs.L.SEASONAL_ROSTER_CODE_STALE_REVISION, view.seasonalRosterMessage)
  end)

  it("edits draft dates through the real service without activating the season", function()
    local dibs = load()
    local originalDate, originalTime = _G.date, _G.time
    _G.date = os.date
    _G.time = function(value) if type(value) == "table" then return os.time(value) end return originalTime() end
    assert_true(dibs.Governance.AdoptInitial(nil, { reason = "date UI test",
      officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
      policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
    assert_true(dibs.OperationalPolicy.AdoptInitial(nil, { allowPublicPreDibs = true, preDibModes = {} }))
    local active = dibs.GetCurrentSeasonId()
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Date season", startAt = dibs.GetTimestamp() + 100,
      registrationStartAt = dibs.GetTimestamp() }, "date-ui-create")
    assert_true(created.ok, tostring(created.code))
    local seasons = dibs.SeasonalRoster.ListSeasons()
    local controls, view = capture(dibs), frame()
    local function render()
      dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, seasons[1], seasons)
    end
    render()
    view.seasonalRosterChangeReason = "Reviewed calendar"
    controls.edits[dibs.L.SEASONAL_ROSTER_NAME]("Edited season")
    controls.checks[dibs.L.SEASONAL_ROSTER_DIFFICULTY_NORMAL](true)
    assert_nil(controls.buttons[dibs.L.SEASONAL_ROSTER_SAVE_CONFIGURATION])
    advanceSeasonFormToReview(dibs, controls, render)
    controls.buttons[dibs.L.SEASONAL_ROSTER_SAVE_CONFIGURATION]()
    assert_equal(dibs.L.SEASONAL_ROSTER_DRAFT_SAVED, view.seasonalRosterMessage)
    assert_equal(active, dibs.GetCurrentSeasonId())
    local updated = dibs.SeasonalRoster.ListSeasons()[1]
    assert_equal("Edited season", updated.name)
    assert_equal("NORMAL", updated.categories[1])
    assert_equal("NORMAL", updated.raidDifficulties[1])
    _G.date, _G.time = originalDate, originalTime
  end)

  it("requires a reason and confirmation for each historical Alt correction", function()
    local dibs = load()
    local controls, view, calls = capture(dibs), frame(), 0
    local preview = { seasonId = "legacy-season", previewId = "legacy-preview", mainCharacterKey = "tester-realm",
      resultingPersonBalance = 5, pendingReservations = false,
      sourceBalances = { { character = "Tester-Realm", characterKey = "tester-realm", balance = 5, pendingReservations = 0 },
        { character = "Alt-Realm", characterKey = "alt-realm", balance = 3, pendingReservations = 0 } },
      adjustments = { { character = "Alt-Realm", amount = -3 } } }
    view.seasonLegacyPreview = preview
    dibs.SeasonalRoster.ApplyLegacyBalanceCorrection = function(id, character, expected, reason, operation, confirmation)
      calls = calls + 1
      assert_equal("legacy-season", id); assert_equal("Alt-Realm", character)
      assert_equal("legacy-preview", expected.previewId); assert_equal("Reviewed legacy balances", reason)
      assert_true(confirmation); return { ok = true }
    end
    local season = { seasonId = "legacy-season" }
    local label = string.format(dibs.L.SEASONAL_ROSTER_BALANCE_CORRECT_ALT, "Alt-Realm")
    dibs.OfficerUI.RenderSeasonLegacyBalance({}, {}, view, season)
    controls.buttons[label]()
    assert_equal(0, calls)
    view.seasonLegacyPreview = preview
    dibs.OfficerUI.RenderSeasonLegacyBalance({}, {}, view, season)
    controls.edits[dibs.L.SEASONAL_ROSTER_BALANCE_CORRECTION_REASON]("Reviewed legacy balances")
    controls.checks[dibs.L.SEASONAL_ROSTER_BALANCE_CONFIRM](true)
    controls.buttons[label]()
    assert_equal(1, calls)
    assert_nil(view.seasonLegacyPreview)
    assert_false(view.seasonLegacyConfirmed)
    assert_equal(5, preview.resultingPersonBalance)
  end)
  it("preserves a local form across remote revisions and requires explicit reload", function()
    local dibs = load()
    local originalDate, originalTime = _G.date, _G.time
    register_reset(function() _G.date, _G.time = originalDate, originalTime end)
    _G.date, _G.time = os.date, os.time
    local controls, view = capture(dibs), frame()
    local season = { seasonId = "local-edit", revision = 1, name = "Saved name", categories = { "RAIDER" },
      categoryCatalog = { { id = "RAIDER", name = "Veteran", description = "Retained identity", active = true,
        order = 3, version = 2 } }, raidRules = "Saved rules", raidSchedule = {}, raidDifficulties = {},
      lifecycle = { seasonStatus = "DRAFT" } }
    dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, season)
    view.seasonConfig.name = "Unsaved local name"
    view.seasonConfig.raidRules = "Unsaved local rules"
    season.revision, season.name = 2, "Remote name"
    dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, season)
    assert_equal("Unsaved local name", view.seasonConfig.name)
    assert_equal("Unsaved local rules", view.seasonConfig.raidRules)
    assert_equal(1, view.seasonConfig.revision)
    view.seasonConfig.seasonalRosterNewStartDate = "2026-05-10"
    view.seasonConfig.seasonalRosterNewRegistrationStartDate = "2026-05-01"
    view.seasonalRosterChangeReason = "Local review"
    controls.checks[dibs.L.SEASONAL_ROSTER_DIFFICULTY_NORMAL](true)
    local saves = 0
    dibs.SeasonalRoster.UpdateDraft = function(id, patch, expectedRevision)
      saves = saves + 1
      assert_equal("local-edit", id)
      assert_equal("Unsaved local name", patch.name)
      assert_equal(1, expectedRevision)
      return { ok = false, code = "STALE_REVISION" }
    end
    advanceSeasonFormToReview(dibs, controls, function()
      dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, season)
    end)
    controls.buttons[dibs.L.SEASONAL_ROSTER_SAVE_CONFIGURATION]()
    assert_equal(1, saves)
    assert_equal("Unsaved local rules", view.seasonConfig.raidRules)
    assert_equal(1, view.seasonConfig.revision)

    controls.buttons[dibs.L.SEASONAL_ROSTER_RELOAD_CONFIGURATION]()
    dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, season)
    assert_equal("Remote name", view.seasonConfig.name)
    assert_equal(2, view.seasonConfig.revision)
  end)

  it("retains catalog metadata and inactive historical identities in the shared form", function()
    local dibs = load()
    local originalDate, originalTime = _G.date, _G.time
    register_reset(function() _G.date, _G.time = originalDate, originalTime end)
    _G.date, _G.time = os.date, os.time
    local state = { name = "Configured season", categories = "MYTHIC", raidRules = "Rules", scheduleRows = {},
      raidDifficulties = {}, timeZone = "UTC", seasonalRosterNewStartDate = "2026-05-10",
      seasonalRosterNewRegistrationStartDate = "2026-05-01", categoryCatalog = {
        { id = "MYTHIC", name = "Veteran", description = "Retained identity", active = true, order = 3, version = 2 },
        { id = "CASUAL", name = "Social", active = true, order = 4, version = 1 } } }
    local input = dibs.OfficerUI.BuildSeasonFormInput(state)
    assert_not_nil(input)
    assert_equal("MYTHIC", input.categories[1])
    assert_equal("MYTHIC", input.raidDifficulties[1])
    assert_equal("Veteran", input.categoryCatalog[1].name)
    assert_equal("Retained identity", input.categoryCatalog[1].description)
    assert_equal(2, input.categoryCatalog[1].version)
    assert_false(input.categoryCatalog[2].active)
    assert_true(state.categoryCatalog[2].active)
  end)

  it("requires an explicit supported choice when editing a legacy custom draft", function()
    local dibs = load()
    local controls, view = capture(dibs), frame()
    local season = { seasonId = "legacy-draft", revision = 1, name = "Legacy draft", categories = { "RAIDER" },
      categoryCatalog = { { id = "RAIDER", name = "Raid Team", active = true, version = 2 } },
      raidDifficulties = {}, lifecycle = { seasonStatus = "DRAFT" } }
    dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, season)
    assert_nil(controls.edits[dibs.L.SEASONAL_ROSTER_CATEGORIES])
    local input, reason = dibs.OfficerUI.BuildSeasonFormInput(view.seasonConfig)
    assert_nil(input)
    assert_equal(dibs.L.SEASONAL_ROSTER_CATEGORY_REQUIRED, reason)
    assert_equal("RAIDER", season.categories[1])
    assert_true(season.categoryCatalog[1].active)
    controls.checks[dibs.L.SEASONAL_ROSTER_DIFFICULTY_HEROIC](true)
    local originalDate, originalTime = _G.date, _G.time
    register_reset(function() _G.date, _G.time = originalDate, originalTime end)
    _G.date, _G.time = os.date, os.time
    view.seasonConfig.seasonalRosterNewStartDate = "2026-05-10"
    view.seasonConfig.seasonalRosterNewRegistrationStartDate = "2026-05-01"
    local saved
    dibs.SeasonalRoster.UpdateDraft = function(id, patch, revision)
      saved = patch
      assert_equal(season.seasonId, id); assert_equal(1, revision)
      return { ok = true }
    end
    advanceSeasonFormToReview(dibs, controls, function()
      dibs.OfficerUI.RenderSeasonConfiguration({}, {}, view, season)
    end)
    controls.buttons[dibs.L.SEASONAL_ROSTER_SAVE_CONFIGURATION]()
    assert_not_nil(saved)
    assert_equal("HEROIC", saved.categories[1])
    assert_equal("HEROIC", saved.raidDifficulties[1])
    assert_equal("RAIDER", saved.categoryCatalog[2].id)
    assert_equal(2, saved.categoryCatalog[2].version)
    assert_false(saved.categoryCatalog[2].active)
    assert_true(season.categoryCatalog[1].active)
  end)

  it("creates a direct draft with the same signup categories and difficulties", function()
    local dibs = load()
    local originalDate, originalTime = _G.date, _G.time
    register_reset(function() _G.date, _G.time = originalDate, originalTime end)
    _G.date, _G.time = os.date, os.time
    local controls, view = capture(dibs), frame()
    local function render()
      dibs.OfficerUI.RenderNewSeasonForm({}, {}, view)
    end
    render()
    assert_nil(controls.edits[dibs.L.SEASONAL_ROSTER_CATEGORIES])
    assert_equal(1, view.seasonalRosterNewForm.seasonStep)
    view.seasonalRosterNewForm.name = "Direct draft"
    view.seasonalRosterNewForm.seasonalRosterNewStartDate = "2026-05-10"
    view.seasonalRosterNewForm.seasonalRosterNewRegistrationStartDate = "2026-05-01"
    controls.checks[dibs.L.SEASONAL_ROSTER_DIFFICULTY_MYTHIC](false)
    local created, createCalls = nil, 0
    dibs.SeasonalRoster.CreateSeason = function(input)
      createCalls = createCalls + 1
      created = input; return { ok = true, value = "direct-draft" }
    end
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT]()
    render()
    assert_equal("Direct draft", view.seasonalRosterNewForm.name)
    assert_equal(0, createCalls)
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT]()
    render()
    assert_equal(0, createCalls)
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT]()
    render()
    assert_equal(4, view.seasonalRosterNewForm.seasonStep)
    assert_not_nil(controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE])
    assert_equal(0, createCalls)
    controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE]()
    assert_equal(1, createCalls)
    assert_equal("DRAFT", created.registrationState)
    assert_equal(1, #created.categories)
    assert_equal("HEROIC", created.categories[1])
    assert_equal("HEROIC", created.raidDifficulties[1])
    assert_equal(dibs.L.SEASONAL_ROSTER_DIFFICULTY_HEROIC, created.categoryCatalog[1].name)
  end)

  it("preserves direct draft fields while navigating and returns validation errors to their stages", function()
    local dibs = load()
    local originalDate, originalTime = _G.date, _G.time
    register_reset(function() _G.date, _G.time = originalDate, originalTime end)
    _G.date, _G.time = os.date, os.time
    local controls, view = capture(dibs), frame()
    local function render()
      controls.buttons, controls.edits = {}, {}
      dibs.OfficerUI.RenderNewSeasonForm({}, {}, view)
    end
    local calls = 0
    dibs.SeasonalRoster.CreateSeason = function() calls = calls + 1; return { ok = true } end
    render()
    local draft = view.seasonalRosterNewForm
    controls.edits[dibs.L.SEASONAL_ROSTER_NAME]("Retained name")
    draft.seasonalRosterNewStartDate = "2026-05-10"
    draft.seasonalRosterNewRegistrationStartDate = "2026-05-01"
    assert_nil(controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE])
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT](); render()
    draft.scheduleRows = { { weekday = 3, startTime = "20:00" } }
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT](); render()
    controls.edits[dibs.L.SEASONAL_ROSTER_RULES]("Retained rules")
    controls.buttons[dibs.L.SEASONAL_ROSTER_PREVIOUS](); render()
    assert_equal(2, draft.seasonStep)
    assert_equal("20:00", draft.scheduleRows[1].startTime)
    controls.buttons[dibs.L.SEASONAL_ROSTER_PREVIOUS](); render()
    assert_equal("Retained name", draft.name)
    assert_equal("Retained rules", draft.raidRules)
    advanceSeasonFormToReview(dibs, controls, render)
    assert_equal(0, calls)

    draft.name, draft.raidRules = string.rep("a", 81), string.rep("r", 8001)
    controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE](); render()
    assert_equal(1, draft.seasonStep)
    assert_equal(0, calls)
    draft.name = "Retained name"
    advanceSeasonFormToReview(dibs, controls, render)

    controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE](); render()
    assert_equal(3, draft.seasonStep)
    assert_true(draft.sections.rules)
    draft.raidRules = "Retained rules"
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT](); render()

    draft.seasonalRosterNewEndDate = "2026-02-30"
    controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE](); render()
    assert_equal(2, draft.seasonStep)
    assert_true(draft.sections.optionalDates)
    draft.seasonalRosterNewEndDate = ""
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT](); render()
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT](); render()

    draft.scheduleRows[1].durationMinutes = 10
    controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE](); render()
    assert_equal(2, draft.seasonStep)
    assert_true(draft.sections.schedule)
    draft.scheduleRows[1].durationMinutes = nil
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT](); render()
    controls.edits[dibs.L.SEASONAL_ROSTER_TIME_ZONE](string.rep("z", 65))
    controls.buttons[dibs.L.SEASONAL_ROSTER_NEXT](); render()
    controls.buttons[dibs.L.SEASONAL_ROSTER_CREATE](); render()
    assert_equal(3, draft.seasonStep)
    assert_true(draft.sections.extra)
    assert_equal(0, calls)
  end)

  it("blocks draft publication until its displayed choices are saved and hides the competing catalog", function()
    local dibs = load()
    local season = { seasonId = "publish-draft", revision = 1, name = "Draft", categories = { "RAIDER" },
      categoryCatalog = { { id = "RAIDER", name = "Raid Team", active = true } },
      raidDifficulties = {}, registrationState = "DRAFT", raidRules = "Rules",
      lifecycle = { seasonStatus = "DRAFT", registrationStatus = "DRAFT" } }
    dibs.SeasonalRoster.ListSeasons = function() return { season } end
    local controls = capture(dibs)
    local calls = 0
    dibs.SeasonalRoster.SetRegistrationState = function() calls = calls + 1; return { ok = true } end
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    assert_nil(controls.buttons[(dibs.L.SEASONAL_ROSTER_SHOW_SECTION or "Edit") .. " — "
      .. dibs.L.SEASONAL_ROSTER_TECHNICAL_CATALOG])
    controls.buttons[dibs.L.SEASONAL_ROSTER_OPEN]()
    assert_equal(0, calls)
    assert_equal(dibs.L.SEASONAL_ROSTER_SAVE_CATEGORIES_FIRST, window.seasonalRosterMessage)
    season.categories, season.raidDifficulties = { "HEROIC" }, { "HEROIC" }
    window.seasonConfig = nil
    window.seasonalRosterTabs:SelectTab("configuration")
    controls.checks[dibs.L.SEASONAL_ROSTER_DIFFICULTY_NORMAL](true)
    window.seasonalRosterTabs:SelectTab("operations")
    controls.buttons[dibs.L.SEASONAL_ROSTER_OPEN]()
    assert_equal(0, calls)
    window.seasonalRosterTabs:SelectTab("configuration")
    controls.checks[dibs.L.SEASONAL_ROSTER_DIFFICULTY_NORMAL](false)
    window.seasonalRosterTabs:SelectTab("operations")
    controls.buttons[dibs.L.SEASONAL_ROSTER_OPEN]()
    assert_equal(1, calls)
  end)

  it("preserves published custom categories and existing registrations when viewing management", function()
    local dibs = load()
    local season = { seasonId = "published", revision = 3, name = "Published", categories = { "RAIDER" },
      categoryCatalog = { { id = "RAIDER", name = "Raid Team", active = true, version = 2 } },
      raidDifficulties = { "MYTHIC" }, registrationState = "OPEN", raidRules = "Rules",
      lifecycle = { seasonStatus = "REGISTRATION_OPEN", registrationStatus = "OPEN" } }
    local enrollment = { enrollmentId = "existing", character = "Player-Realm", categoryId = "RAIDER",
      categoryName = "Raid Team", categoryVersion = 2, revision = 4, primarySpec = "balance", roles = {} }
    dibs.SeasonalRoster.ListSeasons = function() return { season } end
    dibs.SeasonalRoster.GetOfficerEnrollments = function() return { enrollment } end
    local controls = capture(dibs)
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    window.seasonalRosterTabs:SelectTab("configuration")
    assert_nil(window.seasonConfig)
    assert_nil(controls.checks[dibs.L.SEASONAL_ROSTER_DIFFICULTY_MYTHIC])
    assert_not_nil(controls.buttons[(dibs.L.SEASONAL_ROSTER_SHOW_SECTION or "Edit") .. " — "
      .. dibs.L.SEASONAL_ROSTER_TECHNICAL_CATALOG])
    assert_equal("RAIDER", season.categories[1])
    assert_equal("MYTHIC", season.raidDifficulties[1])
    assert_equal("Raid Team", season.categoryCatalog[1].name)
    assert_true(season.categoryCatalog[1].active)
    assert_equal(3, season.revision)
    assert_equal("RAIDER", enrollment.categoryId)
    assert_equal(2, enrollment.categoryVersion)
    assert_equal(4, enrollment.revision)
  end)

  it("opens creation only by explicit navigation and retains its unfinished input", function()
    local dibs = load()
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    window:ActivateRoute("seasonalRoster")
    assert_nil(window.seasonalRosterCreateButton)
    local toggle = window.seasonalRosterNewSeasonButton
    toggle.callbacks.OnClick(toggle, "OnClick")
    assert_nil(window.seasonalRosterCreateButton)
    local draft = window.seasonalRosterNewForm
    draft.nameControl.callbacks.OnTextChanged(draft.nameControl, "OnTextChanged", "Unfinished local season")
    toggle = window.seasonalRosterNewSeasonButton
    toggle.callbacks.OnClick(toggle, "OnClick")
    assert_nil(window.seasonalRosterCreateButton)
    toggle = window.seasonalRosterNewSeasonButton
    toggle.callbacks.OnClick(toggle, "OnClick")
    assert_equal("Unfinished local season", window.seasonalRosterNewForm.name)
    assert_equal(0, #dibs.SeasonalRoster.ListSeasons())
  end)

end)
