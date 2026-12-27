local loader = require("helpers.load_addon")

describe("Pre-Dib announcements", function()
  it("separates announcement workspaces without saving or sending on navigation", function()
    local _, dibs = loader.load({ wow = { guildLeader = true }, withAce3 = true })
    assert_true(dibs.Installation.Initialize(nil).ok)
    local writes, sends, rendered, covered = 0, 0, nil, {}
    local originalSet = dibs.PreDibs.SetAnnouncementTemplates
    local originalChannels = dibs.PreDibs.SetAnnouncementChannels
    local originalSend = dibs.PreDibs.SendTestAnnouncement
    local originalRender = dibs.AceGUI.RenderOptionsGroup
    dibs.PreDibs.SetAnnouncementTemplates = function(...) writes = writes + 1; return originalSet(...) end
    dibs.PreDibs.SetAnnouncementChannels = function(...) writes = writes + 1; return originalChannels(...) end
    dibs.PreDibs.SendTestAnnouncement = function(...) sends = sends + 1; return originalSend(...) end
    dibs.AceGUI.RenderOptionsGroup = function(shell, parent, group, ...)
      rendered = group.args
      for key in pairs(group.args or {}) do covered[key] = true end
      return originalRender(shell, parent, group, ...)
    end
    local frame = dibs.OfficerUI.CreateWindow("announcements")
    assert_equal("templates", frame.announcementTabs.selected)
    assert_not_nil(rendered.preDibTemplate)
    assert_nil(rendered.publicChannel)
    frame.announcementTabs:SelectTab("channels")
    assert_not_nil(rendered.publicChannel)
    assert_not_nil(rendered.publicEnabled)
    assert_nil(rendered.preDibTemplate)
    frame.announcementTabs:SelectTab("preview")
    assert_not_nil(rendered.preview)
    assert_not_nil(rendered.testpublicChannel)
    assert_not_nil(rendered.sendReminder)
    assert_nil(rendered.publicChannel)
    frame.announcementTabs:SelectTab("templates")
    local options = dibs.RCOptions.GetOptionsTable().args.dibsSettings.args.officer.args.announcements.args
    for key in pairs(options) do assert_true(covered[key], "announcement option missing: " .. key) end
    assert_equal(0, writes)
    assert_equal(0, sends)
  end)

  it("keeps the saved announcement template and channel when changing categories", function()
    local _, dibs = loader.load({ wow = { guildLeader = true }, withAce3 = true })
    assert_true(dibs.Installation.Initialize(nil).ok)
    local inputs, dropdowns = {}, {}
    local addInput, addDropdown = dibs.AceGUI.AddEditBox, dibs.AceGUI.AddDropdown
    dibs.AceGUI.AddEditBox = function(shell, parent, label, ...)
      local control = addInput(shell, parent, label, ...)
      inputs[label] = control
      return control
    end
    dibs.AceGUI.AddDropdown = function(shell, parent, label, ...)
      local control = addDropdown(shell, parent, label, ...)
      dropdowns[label] = control
      return control
    end
    local frame = dibs.OfficerUI.CreateWindow("announcements")
    local input = assert_not_nil(inputs["Pre-Dib announcement"])
    input.callbacks.OnTextChanged(input, "OnTextChanged", "Hello %player")
    frame.announcementTabs:SelectTab("channels")
    local channel = assert_not_nil(dropdowns["Public pre-dib announce channel"])
    channel.callbacks.OnValueChanged(channel, "OnValueChanged", "GUILD")
    frame.announcementTabs:SelectTab("preview")
    frame.announcementTabs:SelectTab("templates")
    assert_equal("Hello %player", dibs.PreDibs.GetAnnouncementTemplates().preDib)
    assert_equal("Hello %player", inputs["Pre-Dib announcement"].text)
    frame.announcementTabs:SelectTab("channels")
    assert_equal("GUILD", dibs.PreDibs.GetAnnouncementSettings().publicChannel)
    assert_equal("GUILD", dropdowns["Public pre-dib announce channel"].value)
    assert_equal(0, #_G.__sentChatMessages)
  end)

  it("sends one announcement when public and officer channels match", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    dibs.PreDibs.SetAnnouncementChannels("GUILD", "GUILD")

    local request = dibs.PreDibs.CreatePublic("Tester-Realm", 21041, "Item 21041", dibs.GetCurrentSeasonId(), "test")

    assert_not_nil(request)
    assert_equal(1, #_G.__sentChatMessages)
    assert_equal("GUILD", _G.__sentChatMessages[1].channel)
  end)

  it("sends announcements to the joined Raid Dibs channel", function()
    local _, dibs = loader.load({ wow = { guildLeader = true, raidDibsChannel = true } })
    dibs.PreDibs.SetAnnouncementChannels("RAID_DIBS", "NONE")

    local request = dibs.PreDibs.CreatePublic("Tester-Realm", 21043, "Item 21043", dibs.GetCurrentSeasonId(), "test")

    assert_not_nil(request)
    assert_equal(1, #_G.__sentChatMessages)
    assert_equal("CLUB", _G.__sentChatMessages[1].channel)
    assert_equal(2044801, _G.__sentChatMessages[1].clubId)
    assert_equal(3, _G.__sentChatMessages[1].streamId)
  end)

  it("sends a test announcement without creating a request", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local before = #dibs.PreDibs.GetHistory()

    local ok = dibs.PreDibs.SendTestAnnouncement("GUILD", "Public")

    assert_true(ok)
    assert_equal(1, #_G.__sentChatMessages)
    assert_equal("GUILD", _G.__sentChatMessages[1].channel)
    assert_equal(before, #dibs.PreDibs.GetHistory())
  end)

  it("does not announce Developer Mode requests", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local request = dibs.PreDibs.CreateTest("Tester-Realm", 21042, "Item 21042", dibs.GetCurrentSeasonId(), "DEV", { isTest = true })

    assert_not_nil(request)
    assert_equal(0, #_G.__sentChatMessages)
  end)

  it("sends authorized in-raid reminders without creating a request", function()
    local _, dibs = loader.load({ wow = { guildLeader = true, inRaid = true, raidLeader = true } })
    local before = #dibs.PreDibs.GetHistory()
    local ok = dibs.RaidRelay.SendReminder()
    assert_true(ok)
    assert_equal("RAID", _G.__sentChatMessages[1].channel)
    assert_equal(before, #dibs.PreDibs.GetHistory())
  end)
end)
