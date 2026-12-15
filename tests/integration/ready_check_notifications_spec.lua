local loader = require("helpers.load_addon")
local wow = require("helpers.wow_api")

local function startFixture(wow)
  local _, dibs = loader.load({
    withAce3 = true,
    wow = wow or { guildLeader = true },
  })
  local seasonId = dibs.GetCurrentSeasonId()
  assert_not_nil(seasonId)

  local ownRequest = dibs.PreDibs.CreatePublic(
    dibs.GetPlayerName(), 31001, "Local Ready Check Choice", seasonId, "test")
  local otherRequest = dibs.PreDibs.CreatePublic(
    "Other-Realm", 31002, "Other Ready Check Choice", seasonId, "test")
  assert_not_nil(ownRequest)
  assert_not_nil(otherRequest)

  local fixture = {
    dibs = dibs,
    ownRequest = ownRequest,
    otherRequest = otherRequest,
    messages = {},
  }
  dibs.Message = function(message)
    fixture.messages[#fixture.messages + 1] = tostring(message or "")
  end
  return fixture
end

local function triggerReadyCheck(dibs)
  local handler = dibs.Notifications and dibs.Notifications.HandleReadyCheck
  assert_equal("function", type(handler),
    "T013/T014 should expose Notifications.HandleReadyCheck() as an argument-free trigger seam")
  return handler()
end

local function messageText(fixture)
  return table.concat(fixture.messages, "\n")
end

local function assertHasMessage(fixture)
  assert_true(#fixture.messages > 0, "the Ready Check must still present a local reminder")
end

local function assertContains(text, value, message)
  assert_true(string.find(text, value, 1, true) ~= nil, message)
end

local function assertNotContains(text, value, message)
  assert_false(string.find(text, value, 1, true) ~= nil, message)
end

local function aceCommMessageCount(dibs)
  local comm = dibs.Ace3 and dibs.Ace3.libs and dibs.Ace3.libs.comm
  return comm and type(comm.sent) == "table" and #comm.sent or 0
end

describe("Ready Check notifications integration", function()
  it("defaults to Personal and presents only this character's active Pre-Dibs", function()
    local fixture = startFixture()
    local text = ""
    triggerReadyCheck(fixture.dibs)
    assertHasMessage(fixture)
    text = messageText(fixture)

    assertContains(text, fixture.ownRequest.itemName,
      "Personal mode should include the local character's active Pre-Dib")
    assertNotContains(text, fixture.otherRequest.itemName,
      "Personal mode must not include another player's Pre-Dib")
    assertNotContains(text, fixture.otherRequest.playerName,
      "Personal mode must not include another player's identity")
  end)

  it("shows authorized details only after the existing permission and current-data checks pass", function()
    local fixture = startFixture()
    local dibs = fixture.dibs
    assert_true(dibs.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visibility = "AUTHORIZED_DETAILS", visual = true, sound = false,
    }))

    local permissionCalls, permissionAllowed = 0, false
    local originalCan = dibs.Permissions.Can
    dibs.Permissions.Can = function(actionId, actor)
      permissionCalls = permissionCalls + 1
      permissionAllowed = originalCan(actionId, actor)
      return permissionAllowed
    end

    local currentDataReads = 0
    local originalGetHistory = dibs.PreDibs.GetHistory
    dibs.PreDibs.GetHistory = function(...)
      currentDataReads = currentDataReads + 1
      return originalGetHistory(...)
    end

    triggerReadyCheck(dibs)
    local text = messageText(fixture)

    assert_true(permissionCalls > 0, "authorized details must use the existing permission service")
    assert_true(permissionAllowed, "the current guild master should pass its verified permission check")
    assert_true(currentDataReads > 0,
      "authorized details must independently read current Pre-Dib data")
    assertContains(text, fixture.ownRequest.itemName,
      "authorized details should include current local Pre-Dib data")
    assertContains(text, fixture.otherRequest.itemName,
      "authorized details may include another player's Pre-Dib only after both checks pass")
  end)

  it("falls back to Personal while keeping the local reminder when permission is denied", function()
    local fixture = startFixture({
      guildLeader = false,
      guildMembers = { "Tester-Realm" },
      guildRankIndices = { [1] = 3 },
    })
    local dibs = fixture.dibs
    assert_true(dibs.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visibility = "AUTHORIZED_DETAILS", visual = true, sound = false,
    }))

    local permissionCalls, permissionAllowed = 0, true
    local originalCan = dibs.Permissions.Can
    dibs.Permissions.Can = function(actionId, actor)
      permissionCalls = permissionCalls + 1
      permissionAllowed = originalCan(actionId, actor)
      return permissionAllowed
    end

    triggerReadyCheck(dibs)
    local text = messageText(fixture)

    assert_true(permissionCalls > 0, "details must be checked against existing permission")
    assert_false(permissionAllowed, "the ordinary guild member must not pass the permission check")
    assertHasMessage(fixture)
    assertContains(text, fixture.ownRequest.itemName,
      "permission denial should retain the local Personal Pre-Dib")
    assertNotContains(text, fixture.otherRequest.itemName,
      "permission denial must fall back without another player's details")
  end)

  it("fails closed to Personal and still reminds locally when permission is unavailable", function()
    local fixture = startFixture()
    local dibs = fixture.dibs
    assert_true(dibs.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visibility = "AUTHORIZED_DETAILS", visual = true, sound = false,
    }))
    dibs.Permissions = nil

    triggerReadyCheck(dibs)
    local text = messageText(fixture)

    assertHasMessage(fixture)
    assertContains(text, fixture.ownRequest.itemName,
      "unavailable permission must retain the local Personal Pre-Dib")
    assertNotContains(text, fixture.otherRequest.itemName,
      "unavailable permission must not expose another player's Pre-Dib")
  end)

  it("falls back to Personal when current Pre-Dib data is unavailable", function()
    local fixture = startFixture()
    local dibs = fixture.dibs
    assert_true(dibs.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visibility = "AUTHORIZED_DETAILS", visual = true, sound = false,
    }))

    local permissionCalls = 0
    local originalCan = dibs.Permissions.Can
    dibs.Permissions.Can = function(actionId, actor)
      permissionCalls = permissionCalls + 1
      return originalCan(actionId, actor)
    end

    local currentDataReads = 0
    dibs.PreDibs.GetHistory = function()
      currentDataReads = currentDataReads + 1
      return nil, "LEDGER_NOT_APPROVED"
    end

    triggerReadyCheck(dibs)
    local text = messageText(fixture)

    assert_true(permissionCalls > 0, "the permission gate should be evaluated independently")
    assert_true(currentDataReads > 0, "authorized details must independently validate current data")
    assertHasMessage(fixture)
    assertContains(text, fixture.ownRequest.itemName,
      "unavailable authorized data should retain the locally readable Personal Pre-Dib")
    assertNotContains(text, fixture.otherRequest.itemName,
      "unavailable current data must fall back without another player's details")
  end)

  it("keeps Raid mode generic and local, with no outbound message or domain mutation", function()
    local fixture = startFixture()
    local dibs = fixture.dibs
    assert_true(dibs.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visibility = "RAID_GENERIC", visual = true, sound = false,
    }))

    local productionStateBefore = loader.snapshotProductionState(dibs)
    local chatMessagesBefore = #(_G.__sentChatMessages or {})
    local addonMessagesBefore = #(_G.__sentAddonMessages or {})
    local aceCommMessagesBefore = aceCommMessageCount(dibs)

    triggerReadyCheck(dibs)
    local text = messageText(fixture)

    assertHasMessage(fixture)
    assertNotContains(text, fixture.ownRequest.playerName,
      "Raid mode must not present any player's identity")
    assertNotContains(text, fixture.otherRequest.playerName,
      "Raid mode must not present any player's identity")
    assertNotContains(text, fixture.ownRequest.itemName,
      "Raid mode must not present individual item details")
    assertNotContains(text, fixture.otherRequest.itemName,
      "Raid mode must not present individual item details")
    assert_equal(chatMessagesBefore, #(_G.__sentChatMessages or {}),
      "Raid mode must not send chat messages")
    assert_equal(addonMessagesBefore, #(_G.__sentAddonMessages or {}),
      "Raid mode must not send addon messages")
    assert_equal(aceCommMessagesBefore, aceCommMessageCount(dibs),
      "Raid mode must not send AceComm messages")
    assert_true(loader.productionStateEquals(dibs, productionStateBefore),
      "a Ready Check reminder must not mutate production domain state")
  end)

  it("registers the Retail event and ignores all event payload fields", function()
    local fixture = startFixture()
    local secretInitiator = setmetatable({}, {
      __tostring = function() error("Ready Check initiator was stringified") end,
      __eq = function() error("Ready Check initiator was compared") end,
    })

    wow.dispatch("READY_CHECK", secretInitiator, 30)

    assertHasMessage(fixture)
    assertContains(messageText(fixture), fixture.ownRequest.itemName,
      "the real event path should show the same local-only reminder")
  end)

  it("fails closed to Personal for a malformed stored visibility mode", function()
    local fixture = startFixture()
    fixture.dibs.Notifications.GetReadyCheckProfile()
    local readyCheck = fixture.dibs.GetLocalDB().notifications.readyCheck
    readyCheck.characterDefault.visibility = "UNRECOGNIZED"

    fixture.dibs.Notifications.HandleReadyCheck()

    local text = messageText(fixture)
    assertContains(text, fixture.ownRequest.itemName,
      "an invalid stored mode should preserve the local reminder")
    assertNotContains(text, fixture.otherRequest.itemName,
      "an invalid stored mode must not expose another player's Pre-Dib")
  end)

  it("keeps the Dibs sound independent from visual output", function()
    local fixture = startFixture()
    local dibs = fixture.dibs
    assert_true(dibs.Notifications.SetReadyCheckProfile("character", nil, {
      enabled = true, visibility = "PERSONAL", visual = false, sound = true,
    }))
    local oldSoundKit, oldPlaySound = _G.SOUNDKIT, _G.PlaySound
    local played, channel
    _G.SOUNDKIT = { IG_MAINMENU_OPTION = 321 }
    _G.PlaySound = function(sound, soundChannel)
      played, channel = sound, soundChannel
    end

    local ok, reason = dibs.Notifications.HandleReadyCheck()

    _G.SOUNDKIT, _G.PlaySound = oldSoundKit, oldPlaySound
    assert_true(ok)
    assert_equal("PERSONAL", reason)
    assert_equal(321, played)
    assert_equal("Master", channel)
    assert_equal(0, #fixture.messages,
      "sound-only settings must not emit the visual reminder")
  end)
end)
