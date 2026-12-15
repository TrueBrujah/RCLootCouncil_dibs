local loader = require("helpers.load_addon")

describe("Ready Check notification profile precedence", function()
  it("uses a matching raid-group profile as a whole before the season profile", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local notifications = dibs.Notifications

    assert_true(notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visual = true, sound = true,
    }))
    assert_true(notifications.SetReadyCheckProfile("season", "season-one", {
      enabled = false, sound = false,
    }))
    assert_true(notifications.SetReadyCheckProfile("raidGroup", "group-one", {
      enabled = true, visual = false,
    }))

    local profile, source = notifications.GetReadyCheckProfile({
      seasonId = "season-one", raidGroupId = "group-one",
    })
    assert_equal("raidGroup", source.type)
    assert_equal("group-one", source.id)
    assert_true(profile.enabled)
    assert_false(profile.visual)
    assert_nil(profile.sound)
  end)

  it("uses a matching season profile as a whole before character default", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local notifications = dibs.Notifications

    assert_true(notifications.SetReadyCheckProfile("character", nil, {
      enabled = false, visual = true, sound = false,
    }))
    assert_true(notifications.SetReadyCheckProfile("season", "season-two", {
      visual = false,
    }))

    local profile, source = notifications.GetReadyCheckProfile({ seasonId = "season-two" })
    assert_equal("season", source.type)
    assert_false(profile.visual)
    assert_nil(profile.enabled)
    assert_nil(profile.sound)
  end)

  it("uses character default when no scoped profile matches", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local notifications = dibs.Notifications

    assert_true(notifications.SetReadyCheckProfile("character", nil, {
      enabled = false, visual = true, sound = false,
    }))
    assert_true(notifications.SetReadyCheckProfile("season", "another-season", {
      enabled = true,
    }))
    assert_true(notifications.SetReadyCheckProfile("raidGroup", "another-group", {
      visual = false,
    }))

    local profile, source = notifications.GetReadyCheckProfile({
      seasonId = "current-season", raidGroupId = "current-group",
    })
    assert_equal("character", source.type)
    assert_true(profile.visual)
    assert_false(profile.enabled)
    assert_false(profile.sound)
  end)

  it("isolates scoped profiles by local character and guild identity", function()
    local firstCharacterLocalDB = {}
    local _, firstCharacter = loader.load({
      wow = { playerName = "First-Realm", guildName = "FirstGuild" },
      localVariables = firstCharacterLocalDB,
    })
    assert_true(firstCharacter.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = false,
    }))
    assert_true(firstCharacter.Notifications.SetReadyCheckProfile("season", "season-one", {
      enabled = false,
    }))

    local secondCharacterLocalDB = {}
    local _, secondCharacter = loader.load({
      wow = { playerName = "Second-Realm", guildName = "FirstGuild" },
      localVariables = secondCharacterLocalDB,
    })
    local secondCharacterProfile = secondCharacter.Notifications.GetReadyCheckProfile({
      seasonId = "season-one",
    })
    assert_nil(secondCharacterProfile.enabled)

    local sameCharacterLocalDB = {}
    local _, firstGuildCharacter = loader.load({
      wow = { playerName = "First-Realm", guildName = "FirstGuild" },
      localVariables = sameCharacterLocalDB,
    })
    assert_true(firstGuildCharacter.Notifications.SetReadyCheckProfile("season", "season-one", {
      enabled = false,
    }))
    assert_true(firstGuildCharacter.Notifications.SetReadyCheckProfile("raidGroup", "group-one", {
      enabled = false,
    }))

    local _, secondGuildCharacter = loader.load({
      wow = { playerName = "First-Realm", guildName = "SecondGuild" },
      localVariables = sameCharacterLocalDB,
    })
    local secondGuildProfile = secondGuildCharacter.Notifications.GetReadyCheckProfile({
      seasonId = "season-one",
    })
    assert_nil(secondGuildProfile.enabled)
    local secondGuildGroupProfile = secondGuildCharacter.Notifications.GetReadyCheckProfile({
      raidGroupId = "group-one",
    })
    assert_nil(secondGuildGroupProfile.enabled)
  end)
end)
