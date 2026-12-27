local Dibs = _G.Dibs
Dibs.SeasonalRosterUI = Dibs.SeasonalRosterUI or {}

function Dibs.SeasonalRosterUI.GetClasses()
  local values, classIds = {}, {}
  if type(GetNumClasses) ~= "function" or type(GetClassInfo) ~= "function" then
    return values, classIds
  end
  for index = 1, tonumber(GetNumClasses()) or 0 do
    local name, file, classId = GetClassInfo(index)
    if type(name) == "string" and type(file) == "string" and file ~= "" then
      file = string.upper(file)
      values[file], classIds[file] = name, tonumber(classId) or index
    end
  end
  return values, classIds
end

function Dibs.SeasonalRosterUI.GetSpecializations(classId, selectedRoles)
  local specializations, rolesById = {}, {}
  local specializationInfo = C_SpecializationInfo
  if not classId or type(specializationInfo) ~= "table"
    or type(specializationInfo.GetNumSpecializationsForClassID) ~= "function"
    or type(GetSpecializationInfoForClassID) ~= "function" then
    return specializations, rolesById
  end
  local count = tonumber(specializationInfo.GetNumSpecializationsForClassID(classId)) or 0
  for index = 1, count do
    local id, name, _, _, role = GetSpecializationInfoForClassID(classId, index)
    if id ~= nil and type(name) == "string" then
      local key = tostring(id)
      rolesById[key] = role
      if not selectedRoles or selectedRoles[role] then specializations[key] = name end
    end
  end
  return specializations, rolesById
end
