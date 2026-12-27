local wow = require("helpers.wow_api")

local M = {}

local TOC_FILES = {
  "Core.lua",
  "locales/enUS.lua",
  "locales/frFR.lua",
  "modules/Identity.lua",
  "modules/Governance.lua",
  "modules/OperationalPolicy.lua",
  "modules/FeatureRegistry.lua",
  "modules/Seasons.lua",
  "modules/LootRules.lua",
  "modules/RankRules.lua",
  "modules/Ledger.lua",
  "modules/MultiLedger.lua",
  "modules/Permissions.lua",
  "modules/ProtectedActions.lua",
  "modules/Notifications.lua",
  "modules/BackupTransport.lua",
  "modules/ImportExport.lua",
  "modules/AuditExport.lua",
  "modules/Profiles.lua",
  "modules/Backup.lua",
  "modules/Disputes.lua",
  "modules/PreDibs.lua",
  "integrations/GreatVault.lua",
  "modules/CharacterEligibility.lua",
  "modules/LootPipeline.lua",
  "modules/Sync.lua",
  "modules/SyncV2.lua",
  "modules/SeasonalRoster.lua",
  "modules/RaidCalendar.lua",
  "modules/SeasonCalendar.lua",
  "modules/SeasonCalendarLegacy.lua",
  "modules/SeasonCalendarGrants.lua",
  "modules/RequestDelivery.lua",
  "modules/HistoricalBaseline.lua",
  "modules/Installation.lua",
  "modules/Wizard.lua",
  "modules/RaidRelay.lua",
  "modules/RaidPrompts.lua",
  "modules/Readiness.lua",
  "modules/DryRun.lua",
  "modules/Capabilities.lua",
  "modules/IndependentRaid.lua",
  "integrations/Ace3.lua",
  "integrations/DeveloperSandboxStore.lua",
  "integrations/DeveloperSandbox.lua",
  "integrations/DeveloperSandboxScenarios.lua",
  "integrations/DeveloperMode.lua",
  "integrations/EncounterJournal.lua",
  "integrations/RCLootCouncil.lua",
  "LibRichTextEditor-1.0/LibRichTextEditor-1.0.lua",
  "LibRichTextEditor-1.0/Locales/enUS.lua",
  "LibRichTextEditor-1.0/Locales/frFR.lua",
  "LibRichTextEditor-1.0/Core/Document.lua",
  "LibRichTextEditor-1.0/Core/Parser.lua",
  "LibRichTextEditor-1.0/Core/Serializer.lua",
  "LibRichTextEditor-1.0/Core/Sanitizer.lua",
  "LibRichTextEditor-1.0/Core/History.lua",
  "LibRichTextEditor-1.0/Editor/Selection.lua",
  "LibRichTextEditor-1.0/Editor/Commands.lua",
  "LibRichTextEditor-1.0/Renderer/SimpleHTML.lua",
  "LibRichTextEditor-1.0/Renderer/FontString.lua",
  "LibRichTextEditor-1.0/Widgets/WidgetSupport.lua",
  "LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextEditor.lua",
  "LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextViewer.lua",
  "LibRichTextEditor-1.0/LibRichTextEditor-Finalize.lua",
  "ui/Midnight.lua",
  "ui/EnvironmentAdapters.lua",
  "ui/WindowState.lua",
  "ui/AceGUI.lua",
  "ui/PerfUI.lua",
  "ui/SetupAssistant.lua",
  "ui/HealthUI.lua",
  "ui/DeveloperUI.lua",
  "ui/HistoryFilters.lua",
  "ui/LogsUI.lua",
  "ui/DataUI.lua",
  "ui/DebugLogsUI.lua",
  "ui/SeasonCalendar.lua",
  "ui/SeasonCalendarWeekView.lua",
  "ui/SeasonCalendarEditor.lua",
  "ui/SeasonCalendarRSVP.lua",
  "ui/SeasonCalendarController.lua",
  "ui/SeasonCalendarAssignments.lua",
  "ui/SeasonalRosterUI.lua",
  "ui/PlayerUI.lua",
  "ui/OfficerDashboard.lua",
  "ui/OfficerUI.lua",
  "ui/SetupWizardUI.lua",
  "ui/MinimapButton.lua",
  "integrations/RCLootCouncilOptions.lua",
}
M.tocFiles = TOC_FILES

local function installLibStub(rc, ace3, asCallableTable)
  local aceAddon = {
    GetAddon = function(_, name)
      if name == "RCLootCouncil" then
        return rc
      end
      return nil
    end,
  }

  local function resolveLibrary(name, silent)
    if name == "AceAddon-3.0" then
      return aceAddon
    end
    if ace3 and ace3[name] then return ace3[name] end
    if not silent then error("unknown lib: " .. tostring(name)) end
    return nil
  end
  local stub = { libs = {}, minors = {} }
  function stub:NewLibrary(name, minor)
    minor = tonumber(minor)
    if not minor or type(name) ~= "string" then error("invalid library registration") end
    if self.minors[name] and self.minors[name] >= minor then return nil end
    self.minors[name] = minor
    self.libs[name] = self.libs[name] or {}
    return self.libs[name], self.minors[name]
  end
  function stub:GetLibrary(name, silent)
    return self.libs[name] or resolveLibrary(name, silent)
  end
  setmetatable(stub, { __call = function(_, name, silent) return stub:GetLibrary(name, silent) end })
  _G.LibStub = stub
end

local function makeAce3()
  local encoded = {}
  local nextId = 0
  local comm = { handlers = {}, sent = {} }
  function comm:Embed(target)
    target.RegisterComm = function(owner, prefix, callback) comm.handlers[prefix] = callback return true end
    target.SendCommMessage = function(owner, prefix, payload, channel, targetName)
      table.insert(comm.sent, { prefix = prefix, payload = payload, channel = channel, target = targetName })
      return true
    end
  end
  local serializer = {}
  function serializer:Serialize(value)
    nextId = nextId + 1
    encoded[nextId] = value
    return true, "ACE:" .. tostring(nextId)
  end
  function serializer:Deserialize(payload)
    local value = encoded[tonumber(tostring(payload):match("^ACE:(%d+)$"))]
    return value ~= nil, value
  end
  local event = { handlers = {} }
  function event:Embed(target)
    target.RegisterEvent = function(owner, eventName, callback) event.handlers[eventName] = callback return true end
  end
  local timer = { scheduled = {} }
  function timer:Embed(target)
    target.ScheduleTimer = function(owner, callback, delay)
      table.insert(timer.scheduled, { callback = callback, delay = delay })
      return #timer.scheduled
    end
  end
  local config = { tables = {} }
  function config:RegisterOptionsTable(name, options) config.tables[name] = options return true end
  local dialog = { added = {} }
  function dialog:AddToBlizOptions(name, displayName, parent, group)
    table.insert(dialog.added, { name = name, displayName = displayName, parent = parent, group = group })
    return dialog.added[#dialog.added]
  end
  local gui = { widgetTypes = {}, widgetVersions = {}, widgetPools = {}, layouts = {} }
  function gui:RegisterLayout(name, layoutFunc) self.layouts[name] = layoutFunc end
  function gui:GetWidgetVersion(kind) return self.widgetVersions[kind] end
  function gui:RegisterWidgetType(kind, constructor, version)
    if (self.widgetVersions[kind] or 0) < version then
      self.widgetVersions[kind], self.widgetTypes[kind] = version, constructor
    end
  end
  function gui:RegisterAsWidget(widget)
    widget.events = {}
    function widget:SetWidth(value)
      self.width = value
      if self.frame and self.frame.SetWidth then self.frame:SetWidth(value) end
      if self.OnWidthSet then self:OnWidthSet(value) end
    end
    function widget:SetHeight(value)
      self.height = value
      if self.frame and self.frame.SetHeight then self.frame:SetHeight(value) end
      if self.OnHeightSet then self:OnHeightSet(value) end
    end
    function widget:SetFullWidth(value) self.fullWidth = value == true end
    function widget:SetFullHeight(value) self.fullHeight = value == true end
    function widget:SetCallback(name, callback) self.events[name] = callback end
    function widget:Fire(name, ...)
      local callback = self.events[name]
      if callback then return callback(self, name, ...) end
      return false
    end
    function widget:Release() return gui:Release(self) end
    return widget
  end
  function gui:Create(kind)
    local constructor = self.widgetTypes[kind]
    if constructor then
      self.widgetPools[kind] = self.widgetPools[kind] or {}
      local widget = table.remove(self.widgetPools[kind]) or constructor()
      if widget then
        widget.kind = kind
        if widget.OnAcquire then widget:OnAcquire() end
        if widget.frame and widget.frame.Show then widget.frame:Show() end
        table.insert(_G.__dibsAceWidgets, widget)
      end
      return widget
    end
    local frame = _G.CreateFrame("Frame")
    local widget = { frame = frame, kind = kind, children = {}, callbacks = {} }
    if kind == "Button" then
      frame._fontString = {
        _text = "",
        SetText = function(self, value) self._text = tostring(value or "") end,
        GetStringWidth = function(self) return #(self._text or "") * 8 end,
      }
      frame.GetFontString = function(self) return self._fontString end
    end
    if kind == "EditBox" then
      widget.editbox = {
        SetFocus = function(self) self.focused = true end,
        SetCursorPosition = function(self, position) self.cursorPosition = position end,
      }
    end
    if kind == "Frame" then
      widget.closebutton = _G.CreateFrame("Button", nil, frame)
      widget.closebutton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -27, 17)
    end
    table.insert(_G.__dibsAceWidgets, widget)
    function widget:SetTitle(value) self.title = value end
    function widget:SetWidth(value) self.width = value; self.frame:SetWidth(value) end
    function widget:SetJustifyH(value) self.justifyH = value end
    function widget:SetRelativeWidth(value) self.relWidth = value; self.width = "relative" end
    function widget:SetHeight(value) self.height = value; self.frame:SetHeight(value) end
    function widget:SetAutoWidth(value) self.autoWidth = value end
    function widget:SetLayout(value) self.layout = value end
    function widget:SetFullWidth(value) self.fullWidth = value end
    function widget:SetFullHeight(value) self.fullHeight = value end
    function widget:SetTabs(value) self.tabs = value end
    function widget:SetList(value) self.list = value end
    function widget:SetLabel(value) self.label = value end
    function widget:SetText(value)
      self.text = value
      if self.frame._fontString then self.frame._fontString:SetText(value) end
    end
    function widget:GetText() return self.text or "" end
    function widget:SetValue(value) self.value = value end
    function widget:SetDisabled(value) self.disabled = value == true end
    function widget:SetPulloutWidth(value) self.pulloutWidth = value end
    function widget:DisableButton(value) self.buttonDisabled = value == true end
    function widget:SetCallback(name, callback) self.callbacks[name] = callback end
    function widget:AddChild(child) table.insert(self.children, child); child.parent = self end
    function widget:ReleaseChildren() self.children = {} end
    function widget:Hide() self.frame:Hide() end
    function widget:Show() self.frame:Show() end
    if kind == "TabGroup" then
      function widget:SelectTab(value)
        for _, tab in ipairs(self.tabs or {}) do
          if tab.value == value then
            self.selected = value
            if self.callbacks.OnGroupSelected then self.callbacks.OnGroupSelected(self, "OnGroupSelected", value) end
            return
          end
        end
      end
    end
    if kind == "Dropdown" then
      widget.pullout = {
        Open = function(self, point, relativeFrame, relativePoint, x, y)
          self.open = true
          self.anchor = { point, relativeFrame, relativePoint, x, y }
          widget.open = true
        end,
        Close = function(self)
          self.open = false
          widget.open = nil
        end,
      }
    end
    return widget
  end
  function gui:Release(widget)
    if widget.OnRelease then widget:OnRelease() end
    widget.events = {}
    if widget.frame and widget.frame.Hide then widget.frame:Hide() end
    local kind = widget.type or widget.kind
    if kind == nil then return end
    self.widgetPools[kind] = self.widgetPools[kind] or {}
    self.widgetPools[kind][#self.widgetPools[kind] + 1] = widget
  end
  return {
    ["AceComm-3.0"] = comm,
    ["AceSerializer-3.0"] = serializer,
    ["AceEvent-3.0"] = event,
    ["AceTimer-3.0"] = timer,
    ["AceGUI-3.0"] = gui,
    ["AceConfig-3.0"] = config,
    ["AceConfigDialog-3.0"] = dialog,
  }
end

local function makeRC(opts)
  opts = opts or {}
  local currentSessionId = opts.currentSessionId
  if currentSessionId == nil then
    currentSessionId = "test-session-1"
  end
  return {
    enabled = opts.enabled ~= false,
    optionsFrame = opts.optionsFrame,
    masterLooter = opts.masterLooter or { guid = "Player-1-TESTER", name = "Tester-Realm" },
    version = opts.version,
    dibsAdapterProfile = opts.dibsAdapterProfile,
    currentSessionId = currentSessionId,
    sessionID = opts.sessionID,
    lootSessionId = opts.lootSessionId,
    historyDB = opts.historyDB,
    _handlers = {},
    RegisterMessage = function(self, event, fn)
      self._handlers[event] = fn
    end,
    Emit = function(self, event, ...)
      local fn = self._handlers[event]
      if fn then fn(self, ...) end
    end,
    GetHistoryDB = opts.historyDB and function(self) return self.historyDB end or nil,
  }
end

local function loadInEnvironment(path, environment)
  local chunk, err
  if _VERSION == "Lua 5.1" then
    chunk, err = loadfile(path)
    if chunk and type(setfenv) == "function" then setfenv(chunk, environment) end
  else
    chunk, err = loadfile(path, "t", environment)
  end
  return chunk, err
end

function M.makeRCLootCouncil(opts)
  return makeRC(opts)
end

function M.load(opts)
  opts = opts or {}
  wow.resetGlobals()
  wow.install(opts.wow)

  if opts.savedVariables ~= nil then
    _G.RCLootCouncil_dibsDB = opts.savedVariables
  end
  if opts.sandboxVariables ~= nil then
    _G.RCLootCouncil_dibsSandboxDB = opts.sandboxVariables
  end
  if opts.localVariables ~= nil then
    _G.RCLootCouncil_dibsLocalDB = opts.localVariables
  end

  local rc = opts.rclootcouncil
  if rc then
    _G.RCLootCouncil = rc
  end

  if opts.libStub then
    _G.LibStub = opts.libStub
  elseif opts.withLibStub ~= false then
    installLibStub(rc, opts.withAce3 and makeAce3() or nil, opts.libStubAsCallableTable == true)
  end

  local tocFiles = TOC_FILES
  for _, relative in ipairs(tocFiles) do
    local sourcePath = "src/" .. relative
    local chunk, err = loadInEnvironment(sourcePath, _G)
    if not chunk then
      error("failed to load " .. sourcePath .. ": " .. tostring(err))
    end
    local addonTable = _G.RCLootCouncil_dibs or {}
    local ok, runErr = pcall(chunk, "RCLootCouncil_dibs", addonTable)
    if not ok then
      error("failed to execute " .. sourcePath .. ": " .. tostring(runErr))
    end
  end

  local dibs = _G.Dibs
  if dibs and dibs.Initialize and opts.skipInitialize ~= true then
    dibs.Initialize()
  end

  return rc, dibs
end

local function sameValue(first, second, seen)
  if type(first) ~= type(second) then return false end
  if type(first) ~= "table" then return first == second end
  seen = seen or {}
  if seen[first] == second then return true end
  seen[first] = second
  for key, value in pairs(first) do
    if not sameValue(value, second[key], seen) then return false end
  end
  for key in pairs(second) do
    if first[key] == nil then return false end
  end
  return true
end

function M.snapshotProductionState(dibs)
  return dibs.DeepCopy(dibs.GetDB())
end

function M.productionStateEquals(dibs, snapshot)
  return sameValue(snapshot, dibs.GetDB())
end

register_reset(function()
  wow.resetGlobals()
end)

return M
