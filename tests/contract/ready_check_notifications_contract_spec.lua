local loader = require("helpers.load_addon")

describe("Ready Check notification settings contract", function()
  it("stores season and raid-group settings in the character-local notification state", function()
    local characterLocalDB = {}
    local _, dibs = loader.load({
      wow = { guildLeader = true },
      localVariables = characterLocalDB,
    })
    local notifications = dibs.Notifications

    assert_true(notifications.SetReadyCheckProfile("season", "season-contract", {
      enabled = true, visual = true, sound = false,
    }))
    assert_true(notifications.SetReadyCheckProfile("raidGroup", "group-contract", {
      enabled = false, visual = false, sound = true,
    }))

    local season, seasonSource = notifications.GetReadyCheckProfile({
      seasonId = "season-contract",
    })
    assert_equal("season", seasonSource.type)
    assert_true(season.enabled)
    assert_true(season.visual)
    assert_false(season.sound)

    local group, groupSource = notifications.GetReadyCheckProfile({
      seasonId = "season-contract", raidGroupId = "group-contract",
    })
    assert_equal("raidGroup", groupSource.type)
    assert_false(group.enabled)
    assert_false(group.visual)
    assert_true(group.sound)

    assert_not_nil(characterLocalDB.notifications.readyCheck)
    assert_nil(dibs.GetDB().notifications)
  end)

  it("allows local reminder disablement and keeps visual and Dibs-specific sound independent", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local notifications = dibs.Notifications

    assert_true(notifications.SetReadyCheckProfile("character", nil, {
      enabled = false, visual = true, sound = false,
    }))
    local profile = notifications.GetReadyCheckProfile({})
    assert_false(profile.enabled)
    assert_true(profile.visual)
    assert_false(profile.sound)

    assert_true(notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visual = false, sound = true,
    }))
    profile = notifications.GetReadyCheckProfile({})
    assert_true(profile.enabled)
    assert_false(profile.visual)
    assert_true(profile.sound)
  end)

  it("does not expose a setting that controls Blizzard's native Ready Check sound", function()
    local _, dibs = loader.load({ wow = { guildLeader = true } })
    local nativeSoundCalls = 0
    local previousPlaySound = _G.PlaySound
    _G.PlaySound = function() nativeSoundCalls = nativeSoundCalls + 1 end

    local accepted, reason = dibs.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visual = true, sound = false, blizzardSound = false,
    })

    _G.PlaySound = previousPlaySound
    assert_false(accepted)
    assert_equal("INVALID_PROFILE", reason)
    assert_equal(0, nativeSoundCalls)
    assert_nil(dibs.GetLocalDB().notifications)
  end)
end)
