local loader = require("helpers.load_addon")
local Fixtures = require("helpers.seasonal_roster_fixtures")

local GM = "GameMaster-Realm"
local PLAYER = "Player-Realm"
local guild = { GM, "Officer-Realm", PLAYER }
local ranks = { [1] = 0, [2] = 1, [3] = 3 }

local function adoptPolicy(dibs)
  assert_true(dibs.Governance.AdoptInitial(nil, { reason = "season status test",
    officerAuthorityRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 },
    policyWriterRule = { kind = "CURRENT_ROSTER_RANK", maxRankIndex = 1 } }))
  assert_true(dibs.OperationalPolicy.AdoptInitial(nil,
    { allowPublicPreDibs = true, preDibModes = {} }, "season status test"))
  assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = true }, nil,
    "enable seasonal roster for this test"))
end

local function createOpenSeason(dibs)
  local now = dibs.GetTimestamp()
  local created = dibs.SeasonalRoster.CreateSeason({ name = "Status season", startAt = now + 10000,
    registrationStartAt = now - 10, raidRules = "Current rules", promotionPolicy = "Manual review.",
    raidDifficulties = { "NORMAL", "MYTHIC" },
    raidSchedule = { { weekday = 3, startTime = "19:00", durationMinutes = 150,
      timeZone = "America/Toronto", difficulty = "HEROIC" } } },
    "status-season-create", GM)
  assert_true(created.ok, tostring(created.code))
  local opened = dibs.SeasonalRoster.SetRegistrationState(created.value, "OPEN", created.revision,
    "status-season-open", "Open registration", GM)
  assert_true(opened.ok, tostring(opened.code))
  return created.value, opened.revision
end

describe("seasonal roster statuses and policy", function()
  it("previews and confirms timing edits without rewriting rules, enrollments or the ledger", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId, revision = createOpenSeason(dibs)
    local signup = dibs.SeasonalRoster.UpsertOwnEnrollment(seasonId,
      Fixtures.enrollment({ character = GM }), 0, "timing-signup")
    assert_true(signup.ok, tostring(signup.code))
    local before = loader.snapshotProductionState(dibs)
    local ledgerHash = dibs.Sync.CalculateContentHash(dibs.Ledger.GetAllTransactions())
    local now = dibs.GetTimestamp()
    local patch = { startAt = now + 20000, registrationStartAt = now + 500,
      endAt = false, registrationEndAt = false, raidSchedule = {
        { weekday = 6, startTime = "21:15", durationMinutes = 120,
          timeZone = "America/Toronto", difficulty = "MYTHIC" } } }
    local preview = dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, patch, revision, "Adjust raid nights", GM)
    assert_true(preview.ok, tostring(preview.code))
    assert_equal("SCHEDULED", preview.value.registrationStatus)
    assert_true(loader.productionStateEquals(dibs, before))
    local updated = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision,
      "timing-save", "Adjust raid nights", GM, preview.value.confirmation)
    assert_true(updated.ok, tostring(updated.code))
    local season = dibs.GetDB().seasonalRoster.seasons[seasonId]
    local old, current = season.revisions[tostring(revision)], season.revisions[tostring(updated.revision)]
    assert_equal("SEASON_TIMING_UPDATED", current.action)
    assert_equal("REGISTRATION_OPEN", current.lifecycleState)
    assert_equal("OPEN", current.registrationState)
    assert_equal(old.raidRules, current.raidRules)
    assert_equal(old.rulesRevision, current.rulesRevision)
    assert_equal("19:00", old.raidSchedule[1].startTime)
    assert_equal("21:15", current.raidSchedule[1].startTime)
    assert_equal(signup.revision, season.enrollments[signup.value].revision)
    assert_equal("SCHEDULED", dibs.SeasonalRoster.ListSeasons()[1].lifecycle.registrationStatus)
    assert_equal(ledgerHash, dibs.Sync.CalculateContentHash(dibs.Ledger.GetAllTransactions()))
    local replay = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision,
      "timing-save", "Adjust raid nights", GM, preview.value.confirmation)
    assert_true(replay.ok, tostring(replay.code))
    assert_equal(updated.revision, replay.revision)
  end)

  it("rejects unconfirmed, changed, stale, non-timing, unauthorized and activated timing edits", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId, revision = createOpenSeason(dibs)
    local patch, reason = { startAt = dibs.GetTimestamp() + 20000 }, "Adjust timing"
    local preview = dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, patch, revision, reason, GM)
    assert_true(preview.ok, tostring(preview.code))
    local before = loader.snapshotProductionState(dibs)
    local unconfirmed = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision,
      "timing-unconfirmed", reason, GM)
    assert_false(unconfirmed.ok)
    assert_equal("CONFIRMATION_REQUIRED", unconfirmed.code)
    local changed = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, { startAt = patch.startAt + 1 }, revision,
      "timing-changed", reason, GM, preview.value.confirmation)
    assert_false(changed.ok)
    assert_equal("CONFIRMATION_REQUIRED", changed.code)
    for _, case in ipairs({
      { { raidRules = "Forbidden" }, revision, reason, "PATCH_FIELD_FORBIDDEN" },
      { patch, revision - 1, reason, "STALE_REVISION" },
      { patch, revision, "", "REASON_REQUIRED" },
      { { registrationStartAt = patch.startAt + 1 }, revision, reason, "REGISTRATION_MUST_PRECEDE_SEASON" },
    }) do
      local result = dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, case[1], case[2], case[3], GM)
      assert_false(result.ok)
      assert_equal(case[4], result.code)
    end
    assert_true(loader.productionStateEquals(dibs, before))
    for _, attempt in ipairs({
      dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, patch, revision, reason, PLAYER),
      dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision,
        "timing-player", reason, PLAYER, preview.value.confirmation),
    }) do
      assert_false(attempt.ok)
      assert_true(attempt.code == "GUILD_ADMIN_REQUIRED" or attempt.code == "PERMISSION_DENIED",
        tostring(attempt.code))
    end
    assert_true(loader.productionStateEquals(dibs, before))
    dibs.GetDB().seasonalRoster.seasons[seasonId].activationAdopted = true
    local active = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision,
      "timing-active", reason, GM, preview.value.confirmation)
    assert_false(active.ok)
    assert_equal("SEASON_READ_ONLY", active.code)
  end)

  it("allows review and ready timing changes but rejects draft, active, completed and archived seasons", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId, revision = createOpenSeason(dibs)
    local closed = dibs.SeasonalRoster.SetRegistrationState(seasonId, "CLOSED", revision,
      "timing-close", "Review registrations", GM)
    assert_true(closed.ok, tostring(closed.code))
    local patch = { endAt = dibs.GetTimestamp() + 30000, registrationEndAt = dibs.GetTimestamp() + 20000 }
    local preview = dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, patch, closed.revision, "Review timing", GM)
    assert_true(preview.ok, tostring(preview.code))
    assert_equal("CLOSED", preview.value.registrationStatus)
    local saved = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, closed.revision,
      "timing-review", "Review timing", GM, preview.value.confirmation)
    assert_true(saved.ok, tostring(saved.code))
    local current = dibs.GetDB().seasonalRoster.seasons[seasonId].revisions[tostring(saved.revision)]
    for _, lifecycle in ipairs({ "READY", "DRAFT", "ACTIVE", "COMPLETED", "ARCHIVED" }) do
      current.lifecycleState = lifecycle
      local before = loader.snapshotProductionState(dibs)
      local result = dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, patch, saved.revision, "Preview timing", GM)
      assert_equal(lifecycle == "READY", result.ok)
      if not result.ok then assert_equal("SEASON_READ_ONLY", result.code) end
      assert_true(loader.productionStateEquals(dibs, before))
    end
  end)

  it("invalidates confirmation when time changes status and keeps receipt replay stable", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId, revision = createOpenSeason(dibs)
    local now = dibs.GetTimestamp()
    local patch = { startAt = now + 20000 }
    local preview = dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, patch, revision, "Adjust dates", GM)
    assert_true(preview.ok)
    dibs.GetTimestamp = function() return now + 11000 end
    local stale = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision, "timing-clock",
      "Adjust dates", GM, preview.value.confirmation)
    assert_false(stale.ok)
    assert_equal("CONFIRMATION_REQUIRED", stale.code)
    preview = dibs.SeasonalRoster.PreviewSeasonTiming(seasonId, patch, revision, "Adjust dates", GM)
    assert_true(preview.ok)
    local saved = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision, "timing-clock",
      "Adjust dates", GM, preview.value.confirmation)
    assert_true(saved.ok, tostring(saved.code))
    dibs.GetDB().seasonalRoster.seasons[seasonId].activationAdopted = true
    local before = loader.snapshotProductionState(dibs)
    local replay = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision, "timing-clock",
      "Adjust dates", GM, preview.value.confirmation)
    assert_true(replay.ok)
    assert_equal(saved.revision, replay.revision)
    assert_true(loader.productionStateEquals(dibs, before))
    local conflict = dibs.SeasonalRoster.UpdateSeasonTiming(seasonId, patch, revision, "timing-clock",
      "Different reason", GM, preview.value.confirmation)
    assert_false(conflict.ok)
    assert_equal("OPERATION_CONFLICT", conflict.code)
  end)

  it("maps the legacy AotC signup label to the current Raider category", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    local valid, normalized = dibs.SeasonalRoster.ValidateSeasonInput({ name = "Alias season",
      startAt = 1800000000, registrationStartAt = 1799990000, categories = { "AOTC" } })
    assert_true(valid)
    assert_equal(1, #normalized.categories)
    assert_equal("RAIDER", normalized.categories[1])
    assert_equal("Raider", normalized.categoryCatalog[1].name)
  end)

  it("publishes versioned rules and promotion policy without changing prior revisions", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId, revision = createOpenSeason(dibs)
    local edited = dibs.SeasonalRoster.PublishSeasonPolicy(seasonId, {
      raidRules = "Updated raid rules", promotionPolicy = "Three reviewed progression nights." },
      revision, "publish-policy-v2", "Clarify the Core promotion criteria", GM)
    assert_true(edited.ok, tostring(edited.code))
    local season = dibs.GetDB().seasonalRoster.seasons[seasonId]
    assert_equal(revision + 1, season.currentRevision)
    assert_equal("Current rules", season.revisions[tostring(revision)].raidRules)
    assert_equal("Manual review.", season.revisions[tostring(revision)].promotionPolicy)
    assert_equal("NORMAL", season.revisions[tostring(revision)].raidDifficulties[1])
    assert_equal("MYTHIC", season.revisions[tostring(revision)].raidDifficulties[2])
    assert_equal("HEROIC", season.revisions[tostring(revision)].raidSchedule[1].difficulty)
    assert_equal("Updated raid rules", season.revisions[tostring(edited.revision)].raidRules)
    assert_equal("NORMAL", season.revisions[tostring(edited.revision)].raidDifficulties[1])
    assert_equal("MYTHIC", season.revisions[tostring(edited.revision)].raidDifficulties[2])
    assert_equal("HEROIC", season.revisions[tostring(edited.revision)].raidSchedule[1].difficulty)
    assert_equal("Three reviewed progression nights.", season.revisions[tostring(edited.revision)].promotionPolicy)
    assert_equal(2, season.revisions[tostring(edited.revision)].rulesRevision)
    local publicSeason = dibs.SeasonalRoster.ListSeasons()[1]
    assert_equal(2, publicSeason.rulesRevision)
    assert_equal("Updated raid rules", publicSeason.raidRules)
    assert_equal("NORMAL", publicSeason.raidDifficulties[1])
    assert_equal("MYTHIC", publicSeason.raidDifficulties[2])
    assert_equal("HEROIC", publicSeason.raidSchedule[1].difficulty)

    local stale = dibs.SeasonalRoster.PublishSeasonPolicy(seasonId, { raidRules = "Stale" }, revision,
      "publish-policy-stale", "Stale edit", GM)
    assert_false(stale.ok)
    assert_equal("STALE_REVISION", stale.code)
  end)

  it("shows revision detail and restores rules and timing as new revisions only", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId, revision = createOpenSeason(dibs)
    local Roster = dibs.SeasonalRoster
    local edited = Roster.PublishSeasonPolicy(seasonId, { raidRules = "New rules", promotionPolicy = "New core" },
      revision, "restore-edit", "Change rules", GM)
    assert_true(edited.ok, tostring(edited.code))
    local patch = { startAt = dibs.GetTimestamp() + 30000 }
    local timingPreview = Roster.PreviewSeasonTiming(seasonId, patch, edited.revision, "Move start", GM)
    local timed = Roster.UpdateSeasonTiming(seasonId, patch, edited.revision, "restore-timing", "Move start", GM,
      timingPreview.value.confirmation)
    assert_true(timed.ok, tostring(timed.code))

    local detail = Roster.GetSeasonRevisionDetail(seasonId, revision)
    assert_equal("Current rules", detail.raidRules)
    assert_equal(dibs.Identity.CanonicalMemberKey(GM), detail.updatedBy)
    assert_true(detail.changes.raidRules and detail.changes.promotionPolicy and detail.changes.timing)
    local season = dibs.GetDB().seasonalRoster.seasons[seasonId]
    local frozen = dibs.Sync.CalculateContentHash(season.revisions[tostring(revision)])

    local noReason = Roster.PreviewSeasonRevisionRestore(seasonId, revision, "RULES", timed.revision, "", GM)
    assert_equal("REASON_REQUIRED", noReason.code)
    local preview = Roster.PreviewSeasonRevisionRestore(seasonId, revision, "RULES", timed.revision,
      "Restore revision 2", GM)
    assert_true(preview.ok, tostring(preview.code))
    local unconfirmed = Roster.RestoreSeasonRevision(seasonId, revision, "RULES", timed.revision,
      "restore-rules", "Restore revision 2", GM)
    assert_equal("CONFIRMATION_REQUIRED", unconfirmed.code)
    local rules = Roster.RestoreSeasonRevision(seasonId, revision, "RULES", timed.revision,
      "restore-rules", "Restore revision 2", GM, preview.value.confirmation)
    assert_true(rules.ok, tostring(rules.code))
    season = dibs.GetDB().seasonalRoster.seasons[seasonId]
    local restored = season.revisions[tostring(rules.revision)]
    assert_equal(timed.revision + 1, rules.revision)
    assert_equal("SEASON_POLICY_PUBLISHED", restored.action)
    assert_equal("Current rules", restored.raidRules)
    assert_equal(3, restored.rulesRevision)
    assert_equal(patch.startAt, restored.startAt)
    assert_equal(frozen, dibs.Sync.CalculateContentHash(season.revisions[tostring(revision)]))

    local timingRestore = Roster.PreviewSeasonRevisionRestore(seasonId, revision, "TIMING", rules.revision,
      "Restore dates", GM)
    assert_true(timingRestore.ok, tostring(timingRestore.code))
    local dates = Roster.RestoreSeasonRevision(seasonId, revision, "TIMING", rules.revision, "restore-dates",
      "Restore dates", GM, timingRestore.value.confirmation)
    assert_true(dates.ok, tostring(dates.code))
    season = dibs.GetDB().seasonalRoster.seasons[seasonId]
    assert_equal("SEASON_TIMING_UPDATED", season.revisions[tostring(dates.revision)].action)
    assert_equal(season.revisions[tostring(revision)].startAt, season.revisions[tostring(dates.revision)].startAt)
    assert_equal("NO_CHANGES", Roster.PreviewSeasonRevisionRestore(seasonId, revision, "TIMING", dates.revision,
      "Again", GM).code)

    season.revisions[tostring(dates.revision)].startAt = patch.startAt
    season.activationAdopted = true
    assert_equal("SEASON_READ_ONLY", Roster.PreviewSeasonRevisionRestore(seasonId, revision, "TIMING",
      dates.revision, "After activation", GM).code)
  end)

  it("denies revision detail and restore to players", function()
    local _, gm = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(gm)
    local seasonId, revision = createOpenSeason(gm)
    local denied = gm.SeasonalRoster.PreviewSeasonRevisionRestore(seasonId, revision, "RULES", revision,
      "Player attempt", PLAYER)
    assert_false(denied.ok)
    assert_true(denied.code == "GUILD_ADMIN_REQUIRED" or denied.code == "PERMISSION_DENIED", tostring(denied.code))
    local evaluate = gm.Permissions.Evaluate
    gm.Permissions.Evaluate = function() return { allowed = false, reasonCode = "GUILD_ADMIN_REQUIRED" } end
    local detail, code = gm.SeasonalRoster.GetSeasonRevisionDetail(seasonId, revision)
    local draft, draftCode = gm.SeasonalRoster.GetPolicyDraft(seasonId)
    gm.Permissions.Evaluate = evaluate
    assert_nil(detail)
    assert_equal("GUILD_ADMIN_REQUIRED", code)
    assert_nil(draft)
    assert_equal("GUILD_ADMIN_REQUIRED", draftCode)
  end)

  it("keeps shared policy drafts separate from published rules and enforces revisions", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId, revision = createOpenSeason(dibs)
    local Roster = dibs.SeasonalRoster
    local rosterHash = dibs.Sync.CalculateContentHash(dibs.GetDB().seasonalRoster)
    local ledgerHash = dibs.Sync.CalculateContentHash(dibs.Ledger.GetAllTransactions())
    local content = { raidRules = "Draft rules", promotionPolicy = "Draft core" }
    local saved = Roster.SavePolicyDraft(seasonId, content, 0, GM)
    assert_true(saved.ok, tostring(saved.code))
    assert_equal(1, saved.draftRevision)
    local stale = Roster.SavePolicyDraft(seasonId, { raidRules = "Other", promotionPolicy = "x" }, 0, GM)
    assert_equal("DRAFT_STALE", stale.code)
    assert_equal("Draft rules", Roster.GetPolicyDraft(seasonId).current.content.raidRules)
    assert_false(Roster.SavePolicyDraft(seasonId, content, 1, PLAYER).ok)
    assert_equal("REASON_REQUIRED", Roster.DiscardPolicyDraft(seasonId, 1, "", GM).code)
    assert_equal(rosterHash, dibs.Sync.CalculateContentHash(dibs.GetDB().seasonalRoster))
    assert_equal(ledgerHash, dibs.Sync.CalculateContentHash(dibs.Ledger.GetAllTransactions()))
    assert_equal("Current rules", Roster.ListSeasons()[1].raidRules)

    local preview = Roster.PreviewPolicyDraftPublish(seasonId, 1, revision, "Publish draft", GM)
    assert_true(preview.ok, tostring(preview.code))
    local published = Roster.PublishPolicyDraft(seasonId, 1, revision, "draft-publish", "Publish draft", GM,
      preview.value.confirmation)
    assert_true(published.ok, tostring(published.code))
    assert_equal("Draft rules", Roster.ListSeasons()[1].raidRules)
    local draft = Roster.GetPolicyDraft(seasonId).current
    assert_equal("PUBLISHED", draft.status)
    assert_equal(published.revision, draft.publishedRevision)
    assert_equal(1, #Roster.GetPolicyDraftHistory(seasonId))
    assert_equal("DRAFT_NOT_OPEN", Roster.DiscardPolicyDraft(seasonId, 2, "Too late", GM).code)
    local reopened = Roster.SavePolicyDraft(seasonId, content, 2, GM)
    assert_true(reopened.ok, tostring(reopened.code))
    local discarded = Roster.DiscardPolicyDraft(seasonId, 3, "Not needed", GM)
    assert_true(discarded.ok, tostring(discarded.code))
    assert_equal("DISCARDED", Roster.GetPolicyDraft(seasonId).current.status)
  end)

  it("adopts received drafts only from verified officers and converges conflicts", function()
    local _, dibs = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(dibs)
    local seasonId = createOpenSeason(dibs)
    local Roster = dibs.SeasonalRoster
    local function record(revision, author, text)
      local value = { schema = 1, seasonId = seasonId, draftRevision = revision,
        parentDraftRevision = revision - 1, parentHash = "", status = "OPEN", baseSeasonRevision = 2,
        content = { raidRules = text, promotionPolicy = "" }, updatedAt = 1,
        updatedBy = dibs.Identity.CanonicalMemberKey(author) }
      value.contentHash = dibs.Sync.CalculateContentHash(value)
      return value
    end
    local fromPlayer = record(1, PLAYER, "player")
    local ok, code = Roster.ApplyPolicyDraftSyncPayload(fromPlayer, PLAYER)
    assert_false(ok)
    assert_equal("GUILD_ADMIN_REQUIRED", code)
    local forged = record(1, GM, "forged")
    ok, code = Roster.ApplyPolicyDraftSyncPayload(forged, "Officer-Realm")
    assert_false(ok)
    assert_equal("INVALID_POLICY_DRAFT", code)
    local tampered = record(1, "Officer-Realm", "a")
    tampered.content.raidRules = "changed"
    assert_false((Roster.ApplyPolicyDraftSyncPayload(tampered, "Officer-Realm")))
    assert_nil(Roster.GetPolicyDraft(seasonId).current)

    local a, b = record(1, "Officer-Realm", "alpha"), record(1, "Officer-Realm", "beta")
    assert_true((Roster.ApplyPolicyDraftSyncPayload(a, "Officer-Realm")))
    ok, code = Roster.ApplyPolicyDraftSyncPayload(b, "Officer-Realm")
    assert_true(ok)
    assert_equal("POLICY_DRAFT_CONFLICT", code)
    local winner = a.contentHash > b.contentHash and "alpha" or "beta"
    local state = Roster.GetPolicyDraft(seasonId)
    assert_equal(winner, state.current.content.raidRules)
    assert_equal(1, #state.conflicts)
    local second = record(2, "Officer-Realm", "gamma")
    assert_true((Roster.ApplyPolicyDraftSyncPayload(second, "Officer-Realm")))
    ok, code = Roster.ApplyPolicyDraftSyncPayload(a, "Officer-Realm")
    assert_false(ok)
    assert_equal("STALE_POLICY_DRAFT", code)
  end)

  it("keeps the Core request separate and requires a manual eligible promotion decision", function()
    local _, gm = loader.load({ withAce3 = true, wow = { playerName = GM, guildLeader = true,
      guildMembers = guild, guildRankIndices = ranks } })
    adoptPolicy(gm)
    local seasonId = createOpenSeason(gm)
    local saved = gm.DeepCopy(_G.RCLootCouncil_dibsDB)
    local _, player = loader.load({ withAce3 = true, savedVariables = saved, wow = {
      playerName = PLAYER, guildLeader = false, guildMembers = guild, guildRankIndices = ranks } })
    local signup = player.SeasonalRoster.UpsertOwnEnrollment(seasonId,
      Fixtures.enrollment({ character = PLAYER, requestedPath = "CORE_PROGRESSION", categoryId = "RAIDER" }),
      0, "core-status-signup")
    assert_true(signup.ok, tostring(signup.code))
    local before = player.SeasonalRoster.GetOwnEnrollment(seasonId)
    assert_equal("CORE_PROGRESSION", before.requestedPath)
    assert_equal("RAIDER", before.categoryId)
    assert_equal("PENDING_REVIEW", before.status)

    local gmSaved = player.DeepCopy(_G.RCLootCouncil_dibsDB)
    _, gm = loader.load({ withAce3 = true, savedVariables = gmSaved, wow = { playerName = GM,
      guildLeader = true, guildMembers = guild, guildRankIndices = ranks } })

    local notYetApproved = gm.SeasonalRoster.AdminUpdateEnrollment(seasonId, signup.value,
      { categoryId = "CORE_RAIDER" }, signup.revision, "Not approved yet", "core-status-too-early", GM)
    assert_false(notYetApproved.ok)
    assert_equal("CORE_PROMOTION_NOT_ELIGIBLE", notYetApproved.code)

    local approved = gm.SeasonalRoster.AdminUpdateEnrollment(seasonId, signup.value,
      { categoryId = "RAIDER", status = "ACTIVE" }, signup.revision,
      "Approve as Raider candidate", "core-status-approve", GM)
    assert_true(approved.ok, tostring(approved.code))
    local promoted = gm.SeasonalRoster.AdminUpdateEnrollment(seasonId, signup.value,
      { categoryId = "CORE_RAIDER" }, approved.revision,
      "Promote after officer review", "core-status-promote", GM)
    assert_true(promoted.ok, tostring(promoted.code))
    local record = gm.GetDB().seasonalRoster.seasons[seasonId].enrollments[signup.value]
    assert_equal("CORE_RAIDER", record.categoryId)
    assert_equal("CORE_PROGRESSION", record.requestedPath)
    assert_equal(1, record.corePromotionPolicyRevision)
    assert_equal("Promote after officer review", record.corePromotionReason)
    local auditIndex = gm.GetDB().seasonalRoster.auditOperationIndex["core-status-promote"]
    assert_equal("CORE_PROMOTION_APPROVED", gm.GetDB().seasonalRoster.auditLog[auditIndex].action)

    local casual = gm.SeasonalRoster.AdminUpdateEnrollment(seasonId, signup.value,
      { categoryId = "CORE_RAIDER", requestedPath = "CASUAL" }, promoted.revision,
      "Change request path", "core-status-path-mismatch", GM)
    assert_false(casual.ok)
    assert_equal("CORE_PROMOTION_NOT_ELIGIBLE", casual.code)
  end)
end)
