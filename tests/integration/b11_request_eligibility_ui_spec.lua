local loader = require("helpers.load_addon")

local function setup()
  local addon, dibs = loader.load({
    wow = { guildLeader = true, guildMembers = { "Tester-Realm", "Player-1", "Player-2" } },
    withAce3 = true,
  })
  assert_true(dibs.Installation.Initialize(nil).ok)
  return addon, dibs
end

local function findCategory(categories, key)
  for _, category in ipairs(categories or {}) do
    if category.key == key then return category end
  end
  return nil
end

local function findMenuEntry(entries, text)
  for _, entry in ipairs(entries or {}) do
    if entry.text == text then return entry end
  end
end

describe("B11e request and eligibility UI", function()
  it("separates eligibility workspaces without applying changes or losing review reasons", function()
    local _, dibs = setup()
    local before = #dibs.Ledger.GetAllTransactions()
    local sections, original = {}, dibs.AceGUI.AddSection
    dibs.AceGUI.AddSection = function(shell, parent, title, ...)
      sections[title] = true
      return original(shell, parent, title, ...)
    end
    local frame = dibs.OfficerUI.CreateWindow("eligibility")
    assert_equal("policy", frame.eligibilityTabs.selected)
    assert_true(sections["Recommended categories"])
    assert_nil(sections["Main / alt declarations"])
    sections = {}
    frame.eligibilityTabs:SelectTab("identity")
    assert_true(sections["Main / alt declarations"])
    assert_nil(sections["Recommended categories"])
    frame.eligibilityReviewReason = "Draft reason"
    sections = {}
    frame.eligibilityTabs:SelectTab("balance")
    assert_nil(sections["Main / alt declarations"])
    assert_nil(sections["Recommended categories"])
    frame.eligibilityTabs:SelectTab("identity")
    assert_equal("Draft reason", frame.eligibilityReviewReason)
    assert_equal(before, #dibs.Ledger.GetAllTransactions())
  end)

  it("labels non-accounting closure explicitly in English and French without changing balances", function()
    for _, locale in ipairs({ "enUS", "frFR" }) do
      local _, dibs = loader.load({ withAce3 = true, wow = { guildLeader = true, locale = locale } })
      local request = assert(dibs.Disputes.CreateReport({ category = "other", note = "Synthetic review" }))
      local before = #dibs.Ledger.GetAllTransactions()
      local frame = dibs.OfficerUI.CreateWindow()
      assert_true(frame.OpenRequestDetail(request))
      local close
      for _, widget in ipairs(_G.__dibsAceWidgets or {}) do
        if widget.kind == "Button" and widget.text == dibs.L.REQUEST_RESOLVE_NO_CORRECTION then close = widget end
      end
      assert_not_nil(close)
      close.callbacks.OnClick(close, "OnClick")
      local explanation
      for _, widget in ipairs(_G.__dibsAceWidgets or {}) do
        if widget.kind == "Label" and widget.text == dibs.L.REQUEST_NO_CORRECTION_HELP then explanation = widget end
      end
      assert_not_nil(explanation)
      assert_equal(before, #dibs.Ledger.GetAllTransactions())
      assert_equal("Open", dibs.Disputes.GetRequest(request.requestId).status)
    end
  end)

  it("projects bounded officer request rows with readable status and next action", function()
    local _, dibs = setup()
    dibs.Disputes.ListForOfficer = function()
      return {
        {
          requestId = "review-1",
          player = { name = "Player-1" },
          category = "missing_debit",
          categoryLabel = "Missing debit",
          status = "Open",
          note = string.rep("x", 500),
          createdAt = 100,
          evidence = {
            { evidenceId = "evidence-1", item = "Midnight Blade", itemID = 123, source = "Dibs ledger", winner = "Player-1", response = "DIB" },
          },
          timeline = { { action = "created", actorName = "secret", reason = "private" } },
        },
      }
    end

    local rows = dibs.OfficerUI.BuildRequestView("officer", { limit = 10 })
    assert_equal(1, #rows)
    assert_equal("review-1", rows[1].requestId)
    assert_equal("Open", rows[1].status.label)
    assert_equal("Review request", rows[1].nextAction)
    assert_true(rows[1].explanation ~= "")
    assert_true(#rows[1].details.note <= 240)
    assert_nil(rows[1].details.timeline)
    assert_nil(rows[1].details.votes)
    assert_nil(rows[1].details.candidates)
  end)

  it("keeps player request projections private and explains unavailable states", function()
    local _, dibs = setup()
    dibs.Disputes.ListForPlayer = function()
      return {
        { requestId = "review-2", status = "Need information", categoryLabel = "Other", note = "Please reply", evidence = { { item = "Private item", winner = "Tester-Realm" } } },
      }
    end

    local rows = dibs.PlayerUI.BuildRequestView({ limit = 10 })
    assert_equal(1, #rows)
    assert_equal("review-2", rows[1].requestId)
    assert_equal("Need information", rows[1].status.label)
    assert_equal("Reply to Officer", rows[1].nextAction)
    assert_true(rows[1].explanation:find("information", 1, true) ~= nil)
    assert_nil(rows[1].details.winner)

    local unavailable = dibs.PlayerUI.BuildRequestView({ unavailable = "SYNC_BEHIND" })
    assert_equal(1, #unavailable)
    assert_equal("Syncing guild data", unavailable[1].status.label)
    assert_equal("Try again shortly", unavailable[1].nextAction)
  end)

  it("shows the Recommended eligibility preset before advanced details", function()
    local _, dibs = setup()
    local projection = dibs.OfficerUI.GetEligibilityProjection(dibs.GetCurrentSeasonId())
    assert_equal("recommended", projection.preset.key)
    assert_true(projection.customize.visible)
    assert_false(projection.advanced.expanded)
    assert_equal("allow", findCategory(projection.categories, "curio").state)
    assert_equal("allow", findCategory(projection.categories, "tier_set").state)
    assert_equal("allow", findCategory(projection.categories, "token").state)
    assert_equal("block", findCategory(projection.categories, "mount").state)
    assert_equal("block", findCategory(projection.categories, "pet").state)
    assert_equal("block", findCategory(projection.categories, "cosmetic").state)
    assert_equal("block", findCategory(projection.categories, "catalyst").state)
    assert_equal("CATALYST_PERSONAL", findCategory(projection.categories, "catalyst").reasonCode)
    assert_true(findCategory(projection.categories, "catalyst").customizable == false)
  end)

  it("exposes semantic reason and current state only when advanced details are expanded", function()
    local _, dibs = setup()
    local projection = dibs.OfficerUI.GetEligibilityProjection(dibs.GetCurrentSeasonId(), { expanded = true })
    local curio = findCategory(projection.categories, "curio")
    assert_true(projection.advanced.expanded)
    assert_equal("TOKEN", curio.semanticFamily)
    assert_true(curio.reason ~= "")
    assert_not_nil(curio.currentState)
    assert_true(curio.editable == true)
  end)

  it("opens category customization from the summary row and keeps custom actions contextual", function()
    local _, dibs = setup()
    local originalAddTable = dibs.AceGUI.AddTable
    local tables = {}
    dibs.AceGUI.AddTable = function(shell, parent, columns, rows, height, rowActions, options)
      tables[#tables + 1] = { rows = rows, options = options }
      return originalAddTable(shell, parent, columns, rows, height, rowActions, options)
    end
    local frame = dibs.OfficerUI.CreateWindow("eligibility")
    local summaryTable = tables[1]
    assert_not_nil(summaryTable.options.contextMenu)
    local customize = findMenuEntry(summaryTable.options.contextMenu(summaryTable.rows[1]), "Customize category")
    assert_not_nil(customize)
    customize.callback()
    assert_true(frame.eligibilityAdvanced)

    local customTable = tables[#tables]
    local actions = customTable.options.contextMenu(customTable.rows[1])
    assert_not_nil(findMenuEntry(actions, "Allow"))
    assert_not_nil(findMenuEntry(actions, "Block"))
    assert_not_nil(findMenuEntry(actions, "Reset to recommended"))
    assert_not_nil(findMenuEntry(actions, "View reason"))
  end)

  it("preserves unsaved eligibility policy fields across workspace navigation", function()
    local _, dibs = setup()
    local controls, writes = {}, 0
    local originalDropdown = dibs.AceGUI.AddDropdown
    dibs.AceGUI.AddDropdown = function(shell, parent, label, ...)
      local control = originalDropdown(shell, parent, label, ...)
      controls[label] = control
      return control
    end
    dibs.OfficerUI.SaveEligibilityPolicy = function() writes = writes + 1; return { ok = true } end
    local frame = dibs.OfficerUI.CreateWindow("eligibility")
    frame.eligibilityAdvanced = true
    frame:Refresh()
    local scope = assert_not_nil(controls["Difficulty scope"])
    scope.callbacks.OnValueChanged(scope, "OnValueChanged", "SAME")
    local outcome = assert_not_nil(controls["Duplicate outcome"])
    outcome.callbacks.OnValueChanged(outcome, "OnValueChanged", "warn")
    frame.eligibilityTabs:SelectTab("identity")
    frame.eligibilityTabs:SelectTab("policy")
    assert_equal("SAME", controls["Difficulty scope"].value)
    assert_equal("warn", controls["Duplicate outcome"].value)
    assert_equal(0, writes)
  end)

  it("requires a reason and confirmation before requesting a balance correction", function()
    local _, dibs = setup()
    dibs.CharacterEligibility.ListRelationships = function()
      return { { status = "approved", mainCharacterId = "main", altCharacterId = "alt",
        mainCharacterName = "Main-Realm", altCharacterName = "Alt-Realm" } }
    end
    dibs.SeasonalRoster.ListSeasons = function() return { { seasonId = "s1", name = "Season" } } end
    dibs.SeasonalRoster.GetBalanceReconciliationPreview = function()
      return { previewId = "preview", sourceLedgerRevision = 1, eligibilityRevision = 1,
        mainCharacterKey = "main", personGroupId = "person", ledgerId = "ledger",
        resultingPersonBalance = 1, sourceBalances = {}, adjustments = { { character = "Alt-Realm" } } }
    end
    local calls = 0
    dibs.SeasonalRoster.ApplyLegacyBalanceCorrection = function()
      calls = calls + 1
      return { ok = true }
    end
    local button, originalButton = nil, dibs.AceGUI.AddButton
    dibs.AceGUI.AddButton = function(shell, parent, text, ...)
      local control = originalButton(shell, parent, text, ...)
      if text == dibs.L.SEASONAL_ROSTER_BALANCE_CORRECT_ALT:format("Alt-Realm") then button = control end
      return control
    end
    local frame = dibs.OfficerUI.CreateWindow("eligibility")
    frame.eligibilityTabs:SelectTab("balance")
    assert_not_nil(button)
    button.callbacks.OnClick(button, "OnClick")
    assert_equal(0, calls)
    frame.eligibilityBalanceConfirmed = true
    button.callbacks.OnClick(button, "OnClick")
    assert_equal(0, calls)
    frame.eligibilityReconciliationReason = "Verified correction"
    button.callbacks.OnClick(button, "OnClick")
    assert_equal(1, calls)
  end)

  it("does not expose eligibility workspaces when the module is disabled", function()
    local _, dibs = setup()
    local originalStatus = dibs.OperationalPolicy.GetModuleStatus
    dibs.OperationalPolicy.GetModuleStatus = function(key, ...)
      if key == "lootEligibility" then return { enabled = false, label = "Loot Eligibility" } end
      return originalStatus(key, ...)
    end
    local frame = dibs.OfficerUI.CreateWindow("eligibility")
    assert_nil(frame.eligibilityTabs)
  end)
end)
