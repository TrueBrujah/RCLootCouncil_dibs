local loader = require("helpers.load_addon")

local function load(saved, localSaved)
  local _, dibs = loader.load({ withAce3 = true, savedVariables = saved, localVariables = localSaved,
    wow = { guildLeader = true } })
  return dibs
end

local function applyFoundation(dibs)
  assert_true(dibs.Wizard.ApplyProfile("progression").ok)
end

describe("Guided Setup standalone window (FR-038 to FR-041)", function()
  it("renders Guided Setup in its own window independent of the Officer window", function()
    local dibs = load()
    dibs.Wizard.SetCurrentStage("verify")
    local wizardWindow = dibs.SetupWizardUI.CreateWindow()
    assert_not_nil(wizardWindow)
    assert_true(dibs.SetupWizardUI.IsOpen())
    assert_equal("wizard", wizardWindow.activeTab)
    assert_not_nil(wizardWindow.turnkeyNextStep)
    -- The wizard surface is its own window, not the Officer singleton.
    assert_true(wizardWindow ~= _G.DibsOfficerFrame)
  end)

  it("opens and focuses the standalone window from the Officer launcher route", function()
    local dibs = load()
    dibs.Wizard.SetCurrentStage("verify")
    local officer = dibs.OfficerUI.CreateWindow("wizard")
    assert_equal("wizard", officer.activeTab)
    assert_true(dibs.SetupWizardUI.IsOpen())
    -- Reopening focuses the same singleton window rather than duplicating it.
    local first = dibs.SetupWizardUI.CreateWindow()
    local second = dibs.SetupWizardUI.CreateWindow()
    assert_equal(first, second)
  end)

  it("closes the wizard and opens the Officer window on the correction page", function()
    local dibs = load()
    applyFoundation(dibs)
    dibs.Wizard.SetCurrentStage("verify")
    local wizardWindow = dibs.SetupWizardUI.CreateWindow()
    assert_true(dibs.SetupWizardUI.IsOpen())
    dibs.SetupWizardUI.OpenCorrection(wizardWindow, { id = "dibsRules", route = "lootTypes" })
    assert_false(dibs.SetupWizardUI.IsOpen())
    local officer = dibs.OfficerUI.CreateWindow()
    assert_equal("lootTypes", officer.activeTab)
    assert_equal("lootTypes", dibs.Wizard.GetSetupProgress().correctionRoute)
  end)

  it("keeps stage-only navigation inside the wizard without opening the Officer window", function()
    local dibs = load()
    dibs.Wizard.SetCurrentStage("verify")
    local wizardWindow = dibs.SetupWizardUI.CreateWindow()
    wizardWindow:ActivateRoute("wizard")
    assert_true(dibs.SetupWizardUI.IsOpen())
  end)

  it("saves the season draft when the window is closed", function()
    local dibs = load()
    dibs.Wizard.SetCurrentStage("configure")
    local wizardWindow = dibs.SetupWizardUI.CreateWindow()
    local control = wizardWindow.turnkeySeasonDraft.enabledControl
    control.callbacks.OnValueChanged(control, "OnValueChanged", true)
    local name = wizardWindow.turnkeySeasonDraft.nameControl
    name.callbacks.OnTextChanged(name, "OnTextChanged", "Draft kept on close")
    dibs.SetupWizardUI.Close()
    assert_false(dibs.SetupWizardUI.IsOpen())
    local reopened = dibs.SetupWizardUI.CreateWindow()
    assert_equal("Draft kept on close", reopened.turnkeySeasonDraft.nameControl.text)
  end)

  it("auto-opens once for a genuinely fresh guild installation", function()
    local dibs = load()
    assert_false(dibs.Wizard.GetNavigationAccess().foundationReady)
    local opened = dibs.SetupWizardUI.MaybeAutoOpen()
    assert_true(opened)
    assert_true(dibs.SetupWizardUI.IsOpen())
    -- A second evaluation does not reopen it.
    local again, reason = dibs.SetupWizardUI.MaybeAutoOpen()
    assert_false(again)
    assert_equal("ALREADY_OPENED", reason)
    -- The persisted flag survives a reload.
    local saved, localSaved = dibs.DeepCopy(_G.RCLootCouncil_dibsDB), dibs.DeepCopy(dibs.GetLocalDB())
    local restored = load(saved, localSaved)
    local reopenedAfterReload, reloadReason = restored.SetupWizardUI.MaybeAutoOpen()
    assert_false(reopenedAfterReload)
    assert_equal("ALREADY_OPENED", reloadReason)
  end)

  it("does not auto-open for a configured guild or mark dismissal as completion", function()
    local dibs = load()
    applyFoundation(dibs)
    assert_true(dibs.Wizard.GetNavigationAccess().foundationReady)
    local opened, reason = dibs.SetupWizardUI.MaybeAutoOpen()
    assert_false(opened)
    assert_equal("NOT_A_FRESH_INSTALL", reason)
    -- Closing the window never writes completion state.
    local fresh = load()
    fresh.SetupWizardUI.CreateWindow()
    fresh.SetupWizardUI.Close()
    assert_nil(fresh.Wizard.GetSetupProgress().completed)
    assert_false(fresh.Wizard.GetNavigationAccess().foundationReady)
  end)

  it("rebuilds a working window after the user closes it with the chrome Close button", function()
    local dibs = load()
    dibs.Wizard.SetCurrentStage("configure")
    local wizardWindow = dibs.SetupWizardUI.CreateWindow()
    local control = wizardWindow.turnkeySeasonDraft.enabledControl
    control.callbacks.OnValueChanged(control, "OnValueChanged", true)
    local name = wizardWindow.turnkeySeasonDraft.nameControl
    name.callbacks.OnTextChanged(name, "OnTextChanged", "Survives chrome close")
    -- The window chrome Close button releases the AceGUI widget entirely.
    local shell = wizardWindow.dibsAceGUIShell
    shell.window.callbacks.OnClose(shell.window, "OnClose")
    assert_false(dibs.SetupWizardUI.IsOpen())
    local reopened = dibs.SetupWizardUI.CreateWindow()
    assert_not_nil(reopened)
    assert_true(reopened ~= wizardWindow or reopened.dibsAceGUIShell ~= shell)
    assert_not_nil(reopened.turnkeySeasonDraft)
    assert_equal("Survives chrome close", reopened.turnkeySeasonDraft.nameControl.text)
  end)

  it("does not auto-open for regular players", function()
    local dibs = load()
    dibs.OfficerUI.GetPresentationRole = function() return "player" end
    local opened, reason = dibs.SetupWizardUI.MaybeAutoOpen()
    assert_false(opened)
    assert_equal("NOT_AN_ADMIN", reason)
  end)
end)
