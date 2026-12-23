local loader = require("helpers.load_addon")
local fixtures = require("helpers.rclootcouncil_fixtures")

describe("Raid readiness", function()
  local function setup(wow, rc)
    rc = rc or loader.makeRCLootCouncil({ optionsFrame = {} })
    local _, dibs = loader.load({
      wow = wow or { guildLeader = true },
      rclootcouncil = rc,
      withAce3 = true,
    })
    return dibs, rc
  end

  local function makeRetailRC(version)
    local profile = {
      maxButtons = 10,
      enabledButtons = {},
      buttons = { default = { numButtons = 1, [1] = { text = "Need", whisperKey = "need" } } },
      responses = { default = { [1] = { text = "Need", color = { 1, 1, 1, 1 }, sort = 1 } } },
    }
    local rc = loader.makeRCLootCouncil({ enabled = true, version = version or "3.23.3" })
    rc.GetModule = function(_, name)
      if name == "RCLootCouncilML" then return {} end
    end
    rc.Getdb = function() return profile end
    return rc
  end

  it("reuses the validated active guild database for readiness season and mode reads", function()
    local dibs = setup({ guildLeader = true })
    dibs.GetDB()
    local previousRC = dibs.RCLootCouncil
    dibs.RCLootCouncil = nil
    local expected = dibs.Readiness.ComputeFingerprint()
    local originalSeason = dibs.Seasons.GetCurrent
    local originalMode = dibs.Permissions.GetInstallationMode
    dibs.Seasons.GetCurrent = function() error("validated current season should use the resolved DB") end
    dibs.Permissions.GetInstallationMode = function() error("validated installation mode should use the resolved DB") end

    local ok, actual = pcall(dibs.Readiness.ComputeFingerprint)

    dibs.Seasons.GetCurrent = originalSeason
    dibs.Permissions.GetInstallationMode = originalMode
    dibs.RCLootCouncil = previousRC
    assert_true(ok, tostring(actual))
    assert_equal(expected, actual)

    local resolvedGuildKey = dibs.currentGuildKey
    dibs.currentGuildKey = "different-guild"
    dibs.RCLootCouncil = nil
    dibs.Seasons.GetCurrent = function() return { id = "fallback-season", isArchived = false } end
    dibs.Permissions.GetInstallationMode = function() return "STANDALONE" end
    local fallbackFingerprint = dibs.Readiness.ComputeFingerprint()
    dibs.currentGuildKey = resolvedGuildKey
    dibs.Seasons.GetCurrent = originalSeason
    dibs.Permissions.GetInstallationMode = originalMode
    dibs.RCLootCouncil = previousRC
    assert_true(fallbackFingerprint:find("fallback-season|active|STANDALONE|", 1, true) == 1,
      "unresolved guild identity should use the existing public accessors")
  end)

  it("reuses an explicit guild DB for readiness evaluation rule lookups", function()
    local dibs = setup({ guildLeader = true })
    local db = dibs.GetDB()
    local originalSeason = dibs.Seasons.GetCurrent
    local originalMode = dibs.Permissions.GetInstallationMode
    local originalGetRules = dibs.RankRules.GetRulesForSeason
    local observedRulesDB
    dibs.Seasons.GetCurrent = function() error("explicit DB should supply the active season") end
    dibs.Permissions.GetInstallationMode = function() error("explicit DB should supply installation mode") end
    dibs.RankRules.GetRulesForSeason = function(seasonId, dbOverride)
      observedRulesDB = dbOverride
      return originalGetRules(seasonId, dbOverride)
    end

    local ok, report = pcall(dibs.Readiness.Evaluate, { allowPlayer = true, db = db })

    dibs.Seasons.GetCurrent = originalSeason
    dibs.Permissions.GetInstallationMode = originalMode
    dibs.RankRules.GetRulesForSeason = originalGetRules
    assert_true(ok, tostring(report))
    assert_not_nil(report)
    assert_equal(db, observedRulesDB)
  end)

  it("keeps standalone administration ready and marks no-group integration unavailable", function()
    local dibs = setup({ guildLeader = true, inRaid = false })
    local result = dibs.Readiness.Run()
    assert_not_nil(result)
    assert_equal("Ready", result.standaloneStatus)
    assert_equal("Unavailable", result.integrationStatus)
    assert_equal("Unavailable", result.status)
    assert_true(result.freshnessMarker ~= nil)
    assert_true(#(result.probes or {}) >= 5)
    for _, probe in ipairs(result.probes) do
      if probe.state == "ready" then assert_nil(probe.reasonCode) end
    end
    assert_true(dibs.Readiness.CanProcessLiveAward())
  end)

  it("reports a blocked live integration when the Master Looter is unverifiable", function()
    local rc = loader.makeRCLootCouncil(fixtures.degraded())
    local dibs = setup({ guildLeader = true, inRaid = true, instanceType = "raid" }, rc)
    local result = dibs.Readiness.Run()
    assert_equal("Ready", result.standaloneStatus)
    assert_equal("Blocked", result.integrationStatus)
    assert_equal("Blocked", result.status)
    assert_true(result.reasonCodes.RC_MASTER_LOOTER_UNVERIFIABLE == true)
    assert_false(dibs.Readiness.CanProcessLiveAward())
  end)

  it("keeps live readiness available for the exact validated adapter profile", function()
    local rc = makeRetailRC()
    local dibs = setup({ guildLeader = true, inRaid = true, instanceType = "raid" }, rc)
    local capabilities = dibs.RCLootCouncil.GetCapabilities()
    assert_equal("AVAILABLE", capabilities.adapter.state)
    assert_true(capabilities.capabilities.awardEvidence)

    local result = dibs.Readiness.Run()
    assert_equal("Ready", result.standaloneStatus)
    assert_equal("Ready", result.integrationStatus)
    assert_true(result.liveConsumptionAllowed)
    assert_true(dibs.Readiness.CanProcessLiveAward())
  end)

  it("blocks live readiness when the award adapter is unsupported", function()
    local rc = makeRetailRC("unverified-retail")
    local dibs = setup({ guildLeader = true, inRaid = true, instanceType = "raid" }, rc)
    local capabilities = dibs.RCLootCouncil.GetCapabilities()
    assert_equal("operational", capabilities.state)
    assert_equal("UNSUPPORTED", capabilities.adapter.state)
    assert_false(capabilities.capabilities.awardEvidence)

    local result = dibs.Readiness.Run()
    assert_equal("Ready", result.standaloneStatus)
    assert_equal("Blocked", result.integrationStatus)
    assert_equal("Blocked", result.status)
    assert_false(result.liveConsumptionAllowed)
    assert_true(result.reasonCodes.RC_VERSION_UNSUPPORTED == true)
    assert_false(dibs.Readiness.CanProcessLiveAward())
  end)

  it("invalidates a previous result after roster or zone changes", function()
    local dibs = setup({ guildLeader = true, inRaid = false })
    local result = dibs.Readiness.Run()
    assert_false(result.stale == true)
    dibs.Readiness.Invalidate("GROUP_ROSTER_UPDATE")
    assert_true(dibs.Readiness.GetLast().stale == true)
    assert_equal("GROUP_ROSTER_UPDATE", dibs.Readiness.GetLast().staleReason)
  end)

  it("produces safe reports without live loot state", function()
    local dibs = setup({ guildLeader = true, inRaid = false })
    local result = dibs.Readiness.Run()
    local safe = dibs.Readiness.BuildReport(result, "safe")
    assert_true(safe:find("Raid Readiness", 1, true) ~= nil)
    assert_true(safe:find("Addon version: " .. dibs.VERSION, 1, true) ~= nil)
    assert_true(safe:find("Candidates", 1, true) == nil)
    assert_true(safe:find("votes", 1, true) == nil)
    assert_true(safe:find(dibs.GetPlayerName(), 1, true) == nil)
  end)

  it("exposes officer readiness controls and a player-safe summary", function()
    local dibs = setup({ guildLeader = true })
    assert_true(dibs.RCOptions.EnsureRegistered(1))
    local args = dibs.RCOptions.GetOptionsTable().args.dibsSettings.args
    assert_not_nil(args.player.args.readiness)
    assert_not_nil(args.officer.args.integration.args.readiness)
    assert_not_nil(args.officer.args.integration.args.readiness.args.runDryRun)
  end)

  it("opens a selectable report window without dumping the report into chat", function()
    local dibs = setup({ guildLeader = true, inRaid = false })
    local before = #(_G.__dibsMessages or {})
    local shell, report = dibs.Readiness.OpenReport("detailed")
    assert_not_nil(shell)
    assert_true(report:find("Addon version: " .. dibs.VERSION, 1, true) ~= nil)
    assert_equal(before, #(_G.__dibsMessages or {}))
    assert_equal(report, shell.reportText)
    assert_not_nil(shell.reportEditor)
  end)

  it("supports the authorized readiness slash command", function()
    local dibs = setup({ guildLeader = true })
    local before = #(_G.__dibsMessages or {})
    dibs.HandleSlashCommand("readiness")
    assert_not_nil(dibs.Readiness.state.reportShell)
    assert_equal(before, #(_G.__dibsMessages or {}))
  end)
end)
