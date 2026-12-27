describe("TOC load integrity", function()
  it("loads every required source listed in addon load order", function()
    local required = {
      "Core.lua",
      "locales/enUS.lua",
      "locales/frFR.lua",
      "modules/Seasons.lua",
      "modules/RankRules.lua",
      "modules/Ledger.lua",
      "modules/Permissions.lua",
      "modules/ProtectedActions.lua",
      "modules/ImportExport.lua",
      "modules/Profiles.lua",
      "modules/Backup.lua",
      "modules/PreDibs.lua",
      "modules/LootPipeline.lua",
      "modules/Sync.lua",
      "modules/RaidCalendar.lua",
      "modules/SeasonCalendar.lua",
      "modules/SeasonCalendarLegacy.lua",
      "modules/SeasonCalendarGrants.lua",
      "modules/RaidRelay.lua",
      "integrations/Ace3.lua",
      "integrations/DeveloperMode.lua",
      "integrations/EncounterJournal.lua",
      "integrations/RCLootCouncil.lua",
      "ui/AceGUI.lua",
      "ui/HistoryFilters.lua",
      "ui/LogsUI.lua",
      "ui/DataUI.lua",
      "ui/SeasonCalendar.lua",
      "ui/SeasonCalendarEditor.lua",
      "ui/SeasonCalendarController.lua",
      "ui/SeasonCalendarAssignments.lua",
      "ui/PlayerUI.lua",
      "ui/OfficerUI.lua",
    }

    for _, relative in ipairs(required) do
      local chunk, err = loadfile("src/" .. relative)
      assert_not_nil(chunk, "unloadable source: src/" .. relative .. " :: " .. tostring(err))
    end
  end)

  it("loads calendar dependencies before their consumers", function()
    local loaded = require("helpers.load_addon").tocFiles
    local positions = {}
    for index, path in ipairs(loaded) do positions[path] = index end
    local order = { "modules/SeasonalRoster.lua", "modules/RaidCalendar.lua", "modules/SeasonCalendar.lua",
      "modules/SeasonCalendarLegacy.lua", "modules/SeasonCalendarGrants.lua", "ui/AceGUI.lua",
      "ui/SeasonCalendar.lua", "ui/SeasonCalendarEditor.lua", "ui/SeasonCalendarController.lua",
      "ui/SeasonCalendarAssignments.lua", "ui/PlayerUI.lua", "ui/OfficerUI.lua" }
    for index = 2, #order do assert_true(positions[order[index - 1]] < positions[order[index]]) end
  end)

  it("registers the Dibs slash handler after initialization", function()
    local loader = require("helpers.load_addon")
    loader.load({ wow = { guildLeader = true } })

    assert_not_nil(_G.SlashCmdList.DIBS)
    assert_equal("/dibs", _G.SLASH_DIBS1)
    assert_equal("DIBS", _G.hash_SlashCmdList["/DIBS"])
    assert_equal("DIBS", _G.hash_SlashCmdList["/DIB"])
    assert_equal("DIBS", _G.hash_SlashCmdList["/DIDS"])
    assert_true((_G.__slashImports or 0) >= 1)
  end)

  it("keeps slash command output visible when diagnostic logging is disabled", function()
    local loader = require("helpers.load_addon")
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    dibs.GetLocalSettings().debugLevels.all = 0

    assert_not_nil(_G.SlashCmdList.DIBS)
    _G.SlashCmdList.DIBS("")
    assert_true(#(_G.__dibsMessages or {}) >= 1)
    local found = false
    for _, message in ipairs(_G.__dibsMessages or {}) do
      if string.find(message, "Dibs commands", 1, true) then found = true break end
    end
    assert_true(found)
  end)

  it("reports embedded Ace3 service availability", function()
    local loader = require("helpers.load_addon")
    local _, dibs = loader.load({ wow = { guildLeader = true }, withAce3 = true })

    local status = dibs.GetFrameworkStatus()

    assert_true(string.find(status, "GUI=yes", 1, true) ~= nil)
    assert_true(string.find(status, "Comm=yes", 1, true) ~= nil)
    assert_true(string.find(status, "Config=yes", 1, true) ~= nil)
  end)

end)
