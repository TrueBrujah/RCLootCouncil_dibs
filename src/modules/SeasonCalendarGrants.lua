--[[
Pure comparison of one already-authenticated grant with one resolved
affected scope. A match is NOT authorization. The caller must independently
verify current GM issuance, revocation/freshness, actual sender identity,
guild membership, operation contents, references, replay and GM attestation.
In particular, no payload field proves any of those facts.

MatchesAuthenticatedGrantScope(grant, facts) returns true or nil, reason.
grant: guildKey, seasonId, memberKey, revision, state ("ACTIVE"/"REVOKED"),
and scope with exact groupId and/or instanceId. facts: guildKey, seasonId,
senderKey, grantRevision, entityType, expectedRevision, currentRevision,
and scope. For an assignment the scope is group-only; an instance-restricted
grant cannot authorize it. Calendar scopes require both identities. Caller
must resolve every affected old and new scope independently, including series
and occurrence references, and require a match for each. This function cannot
establish that a supplied scope list is complete or that a revision is current.
]]
local Dibs = _G.Dibs
Dibs.SeasonCalendarGrants = Dibs.SeasonCalendarGrants or {}
local Grants = Dibs.SeasonCalendarGrants

local MAX_REVISION = 2147483646
local GRANT_FIELDS = { guildKey = true, seasonId = true, memberKey = true,
  revision = true, state = true, scope = true }
local FACT_FIELDS = { guildKey = true, seasonId = true, senderKey = true,
  grantRevision = true, entityType = true, expectedRevision = true,
  currentRevision = true, scope = true }
local SCOPE_FIELDS = { groupId = true, instanceId = true }
local CALENDAR_OPERATIONS = { EVENT = true, EVENT_CANCEL = true, SERIES = true,
  SERIES_FUTURE = true, OCCURRENCE = true }

local function fieldsOnly(value, allowed)
  if type(value) ~= "table" or getmetatable(value) ~= nil then return false end
  for key in pairs(value) do
    if not allowed[key] then return false end
  end
  return true
end

local function identifier(value)
  return type(value) == "string" and #value >= 1 and #value <= 96
    and value:match("^[%w_%.%-:]+$") ~= nil
end

local function canonicalText(value, maximum)
  return type(value) == "string" and #value >= 1 and #value <= maximum
    and value == string.lower(value) and not value:find("[%c%s]")
end

local function memberKey(value)
  if not canonicalText(value, 96) or value:match("^player%-%d+%-") then return false end
  local name, realm = value:match("^([^%-]+)%-(.+)$")
  return name ~= nil and realm ~= nil and not realm:match("%-$")
end

local function guildKey(value)
  if not canonicalText(value, 256) or value:find(":no%-guild:") then return false end
  local realm, guild = value:match("^([^:]+):([^:]+)$")
  return realm ~= nil and guild ~= nil and realm ~= "unknown-realm" and guild ~= "unknown"
end

local function revision(value, minimum)
  return type(value) == "number" and value >= minimum and value <= MAX_REVISION
    and value == math.floor(value)
end

local function grantScope(scope)
  return fieldsOnly(scope, SCOPE_FIELDS)
    and (scope.groupId ~= nil or scope.instanceId ~= nil)
    and (scope.groupId == nil or identifier(scope.groupId))
    and (scope.instanceId == nil or identifier(scope.instanceId))
end

function Grants.MatchesAuthenticatedGrantScope(grant, facts)
  if not fieldsOnly(grant, GRANT_FIELDS)
    or not guildKey(grant.guildKey) or not identifier(grant.seasonId)
    or not memberKey(grant.memberKey) or not revision(grant.revision, 1)
    or (grant.state ~= "ACTIVE" and grant.state ~= "REVOKED")
    or not grantScope(grant.scope) then return nil, "INVALID_GRANT" end
  if grant.state == "REVOKED" then return nil, "GRANT_REVOKED" end
  if not fieldsOnly(facts, FACT_FIELDS)
    or not guildKey(facts.guildKey) or not identifier(facts.seasonId)
    or not memberKey(facts.senderKey) or not revision(facts.grantRevision, 1)
    or not revision(facts.expectedRevision, 0) or not revision(facts.currentRevision, 0)
    or not fieldsOnly(facts.scope, SCOPE_FIELDS) then return nil, "INVALID_FACTS" end
  if facts.entityType ~= "ASSIGNMENT" and not CALENDAR_OPERATIONS[facts.entityType] then
    return nil, "OPERATION_FORBIDDEN"
  end
  if not identifier(facts.scope.groupId)
    or (facts.entityType == "ASSIGNMENT" and facts.scope.instanceId ~= nil)
    or (facts.entityType ~= "ASSIGNMENT" and not identifier(facts.scope.instanceId)) then
    return nil, "INVALID_SCOPE"
  end
  if grant.guildKey ~= facts.guildKey or grant.seasonId ~= facts.seasonId
    or grant.memberKey ~= facts.senderKey then return nil, "IDENTITY_SCOPE_MISMATCH" end
  if grant.revision ~= facts.grantRevision then return nil, "GRANT_REVISION_MISMATCH" end
  if facts.expectedRevision ~= facts.currentRevision then return nil, "ENTITY_REVISION_MISMATCH" end
  if (grant.scope.groupId ~= nil and grant.scope.groupId ~= facts.scope.groupId)
    or (grant.scope.instanceId ~= nil and grant.scope.instanceId ~= facts.scope.instanceId) then
    return nil, "SCOPE_MISMATCH"
  end
  return true
end
