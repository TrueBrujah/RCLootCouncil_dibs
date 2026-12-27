describe("Season calendar authenticated grant scope comparison", function()
  local old, grants
  local function fixture()
    return {
      guildKey = "realm:guild", seasonId = "season-1", memberKey = "player-realm",
      revision = 2, state = "ACTIVE", scope = { groupId = "g1", instanceId = "i1" },
    }, {
      guildKey = "realm:guild", seasonId = "season-1", senderKey = "player-realm",
      grantRevision = 2, entityType = "EVENT", expectedRevision = 3, currentRevision = 3,
      scope = { groupId = "g1", instanceId = "i1" },
    }
  end
  local function reject(grant, facts, reason)
    local result, actual = grants.MatchesAuthenticatedGrantScope(grant, facts)
    assert_nil(result)
    assert_equal(reason, actual)
  end

  before_each(function()
    old = _G.Dibs
    _G.Dibs = {}
    assert(loadfile("src/modules/SeasonCalendarGrants.lua"))()
    grants = _G.Dibs.SeasonCalendarGrants
  end)

  after_each(function() _G.Dibs = old end)

  it("matches the permitted event variants and compares each exact affected scope", function()
    local grant, facts = fixture()
    for _, kind in ipairs({ "EVENT", "EVENT_CANCEL", "SERIES", "SERIES_FUTURE", "OCCURRENCE" }) do
      facts.entityType = kind
      assert_true(grants.MatchesAuthenticatedGrantScope(grant, facts))
    end
    -- Check both old and new resolved scopes when an edit moves an event.
    facts.scope.groupId = "g2"
    reject(grant, facts, "SCOPE_MISMATCH")
    facts.scope.groupId, facts.scope.instanceId = "g1", "i2"
    reject(grant, facts, "SCOPE_MISMATCH")
    facts.scope.instanceId = nil
    reject(grant, facts, "INVALID_SCOPE")
  end)

  it("restricts assignments to group grants, never instance-only grants", function()
    local grant, facts = fixture()
    facts.entityType, facts.scope.instanceId = "ASSIGNMENT", nil
    reject(grant, facts, "SCOPE_MISMATCH")
    grant.scope.instanceId = nil
    assert_true(grants.MatchesAuthenticatedGrantScope(grant, facts))
    grant.scope.groupId, grant.scope.instanceId = nil, "i1"
    reject(grant, facts, "SCOPE_MISMATCH")
    facts.scope.instanceId = "i1"
    reject(grant, facts, "INVALID_SCOPE")
  end)

  it("supports exact group-only and instance-only event grants", function()
    local grant, facts = fixture()
    grant.scope.instanceId = nil
    facts.scope.instanceId = "i2"
    assert_true(grants.MatchesAuthenticatedGrantScope(grant, facts))
    grant.scope.groupId, grant.scope.instanceId = nil, "i1"
    facts.scope.groupId, facts.scope.instanceId = "g2", "i1"
    assert_true(grants.MatchesAuthenticatedGrantScope(grant, facts))
    facts.scope.instanceId = "i2"
    reject(grant, facts, "SCOPE_MISMATCH")
  end)

  it("rejects revoked or unknown state and stale grant or entity revisions", function()
    local grant, facts = fixture()
    grant.state = "REVOKED"
    reject(grant, facts, "GRANT_REVOKED")
    grant.state = "revoked"
    reject(grant, facts, "INVALID_GRANT")
    grant.state, facts.grantRevision = "ACTIVE", 1
    reject(grant, facts, "GRANT_REVISION_MISMATCH")
    facts.grantRevision, facts.currentRevision = 2, 4
    reject(grant, facts, "ENTITY_REVISION_MISMATCH")
    facts.expectedRevision, facts.currentRevision = 0, 0
    assert_true(grants.MatchesAuthenticatedGrantScope(grant, facts))
  end)

  it("rejects crossed guild, season and sender even with identical group and raid ids", function()
    local grant, facts = fixture()
    facts.guildKey = "realm:other"
    reject(grant, facts, "IDENTITY_SCOPE_MISMATCH")
    facts.guildKey, facts.seasonId = "realm:guild", "season-2"
    reject(grant, facts, "IDENTITY_SCOPE_MISMATCH")
    facts.seasonId, facts.senderKey = "season-1", "other-realm"
    reject(grant, facts, "IDENTITY_SCOPE_MISMATCH")
  end)

  it("rejects lifecycle, enrollment, policy, balance, grant and group operations", function()
    local grant, facts = fixture()
    for _, kind in ipairs({ "GROUP", "INSTANCE", "ENROLLMENT", "SEASON", "LIFECYCLE",
      "POLICY", "LEDGER", "ALLOCATION", "GRANT", "REVOKE", "EVENT_DELETE" }) do
      facts.entityType = kind
      reject(grant, facts, "OPERATION_FORBIDDEN")
    end
  end)

  it("rejects absent, ambiguous and malformed records and revisions", function()
    local grant, facts = fixture()
    reject(nil, facts, "INVALID_GRANT")
    reject(grant, nil, "INVALID_FACTS")
    grant.scope = {}
    reject(grant, facts, "INVALID_GRANT")
    grant.scope = { groupId = "*" }
    reject(grant, facts, "INVALID_GRANT")
    grant.scope = { groupId = "g1" }
    for _, bad in ipairs({ "player", "Player-Realm", "player-",
      "player-1-abcdef", "player -realm" }) do
      grant.memberKey = bad
      reject(grant, facts, "INVALID_GRANT")
    end
    grant.memberKey = "player-realm"
    for _, bad in ipairs({ "realm:no-guild:player-realm", "unknown-realm:guild",
      "realm:unknown", "guild", "Realm:guild" }) do
      grant.guildKey = bad
      reject(grant, facts, "INVALID_GRANT")
    end
    grant.guildKey = "realm:guild"
    for _, bad in ipairs({ 0, -1, 1.5, math.huge, 2147483647, "2" }) do
      grant.revision = bad
      reject(grant, facts, "INVALID_GRANT")
    end
    grant.revision = 2
    facts.expectedRevision = 0 / 0
    reject(grant, facts, "INVALID_FACTS")
    facts.expectedRevision = 3
    facts.scope = setmetatable({ groupId = "g1", instanceId = "i1" }, {})
    reject(grant, facts, "INVALID_FACTS")
  end)

  it("does not accept payload claims as identity or freshness and never mutates inputs", function()
    local grant, facts = fixture()
    facts.senderKey = nil
    facts.authenticated = true
    facts.fresh = true
    reject(grant, facts, "INVALID_FACTS")
    facts.authenticated, facts.fresh, facts.senderKey = nil, nil, "player-realm"
    grant.verified = true
    reject(grant, facts, "INVALID_GRANT")
    grant.verified = nil
    assert_true(grants.MatchesAuthenticatedGrantScope(grant, facts))
    assert_equal("ACTIVE", grant.state)
    assert_equal(2, grant.revision)
    assert_equal("g1", grant.scope.groupId)
    assert_equal("i1", grant.scope.instanceId)
    assert_equal("EVENT", facts.entityType)
    assert_equal(3, facts.expectedRevision)
    assert_equal(3, facts.currentRevision)
    assert_equal("g1", facts.scope.groupId)
    assert_equal("i1", facts.scope.instanceId)
  end)
end)
