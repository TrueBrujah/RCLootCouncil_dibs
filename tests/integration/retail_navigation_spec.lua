local loader = require("helpers.load_addon")

local function setup(options)
  options = options or {}
  local freshInstallation = options.freshInstallation == true
  options.freshInstallation = nil
  options.withAce3 = true
  options.wow = options.wow or { guildLeader = true }
  local _, dibs = loader.load(options)
  if not freshInstallation then
    -- This suite isolates mounting, layout and role checks with setup already
    -- complete. Real first-install/dependency transitions are exercised by
    -- guided_setup_navigation_access_spec and guided_setup_officer_navigation_spec.
    -- Mock only this read-only dependency projection, never Officer authority
    -- or module enforcement, and explicitly enumerate the supported routes.
    dibs.Wizard.GetNavigationAccess = function()
      local routes = {}
      for _, route in ipairs({ "wizard", "overview", "setup", "guildSetup", "installation", "seasonalRoster",
        "automaticDibs", "dibsAdmin", "history", "statistics", "disputes", "preDibRequests", "pendingAwards",
        "vault", "seasons", "ranks", "lootTypes", "eligibility", "preDibs", "announcements", "integration",
        "independentRaid", "settings", "modules", "sync", "diagnostics", "developer", "debug", "reconciliation" }) do
        routes[route] = true
      end
      return { firstInstall = false, foundationReady = true, preservedHistory = false,
        routes = routes, sections = {}, dependencies = {
          seasonConfigured = true, ranksPublished = true, ledgerReady = true, rosterConfigured = false,
        } }
    end
  end
  return dibs
end

local function containsText(widget, text)
  if type(widget) ~= "table" then return false end
  if tostring(widget.text or ""):find(text, 1, true)
    or tostring(widget.label or ""):find(text, 1, true)
    or tostring(widget._dibsSelectLabel or ""):find(text, 1, true) then return true end
  for _, child in ipairs(widget.children or {}) do
    if containsText(child, text) then return true end
  end
  return false
end

local function findText(widget, text)
  if type(widget) ~= "table" then return nil end
  if tostring(widget.text or "") == text then return widget end
  for _, child in ipairs(widget.children or {}) do
    local found = findText(child, text)
    if found then return found end
  end
  return nil
end

local function navigationSections(dibs)
  local sections = {}
  for _, entry in ipairs(dibs.OfficerUI.GetNavigationTree()) do
    sections[entry.value] = entry.section
  end
  return sections
end

local function createOfficerWindowWithTree(dibs, route)
  local tree
  local addTree = dibs.AceGUI.AddTree
  _G.DibsOfficerFrame = nil
  dibs.AceGUI.AddTree = function(shell, entries, callback, width)
    tree = entries
    return addTree(shell, entries, callback, width)
  end
  local window = dibs.OfficerUI.CreateWindow(route)
  dibs.AceGUI.AddTree = addTree
  return window, tree
end

describe("Retail Officer navigation lifecycle", function()
  it("consolidates season menus while keeping historical routes and disabled fallbacks", function()
    local dibs = setup()
    require("helpers.configured_addon").foundation(dibs)
    local function routes()
      local result = {}
      for _, entry in ipairs(dibs.OfficerUI.GetNavigationTree()) do result[entry.value] = entry.text end
      return result
    end
    assert_not_nil(routes().seasons)
    assert_not_nil(routes().ranks)
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Navigation season",
      startAt = dibs.GetTimestamp() + 100, registrationStartAt = dibs.GetTimestamp() }, "navigation-season")
    assert_true(created.ok, tostring(created.code))
    local currentId = dibs.GetCurrentSeasonId()
    local before = dibs.Sync.CalculateContentHash(dibs.GetDB().seasonalRoster)
    local entries = routes()
    assert_equal(dibs.L.UI_SEASON_WORKSPACE, entries.seasonalRoster)
    assert_nil(entries.seasons)
    assert_nil(entries.ranks)
    local window = dibs.OfficerUI.CreateWindow("seasonalRoster")
    window.seasonalRosterPage = "history"
    window:Refresh()
    local selectedPath, selectTree = nil, dibs.AceGUI.SelectTree
    dibs.AceGUI.SelectTree = function(tree, path)
      selectedPath = path
      return selectTree(tree, path)
    end
    local legacy = assert(findText(window.contentHost, dibs.L.UI_LEGACY_SEASONS))
    legacy.callbacks.OnClick(legacy, "OnClick")
    assert_equal("seasons", window.activeTab)
    assert_equal("section_guild_rules" .. string.char(1) .. "seasonalRoster", selectedPath)
    local back = assert(findText(window.contentHost, dibs.L.UI_BACK_TO_SEASONS))
    back.callbacks.OnClick(back, "OnClick")
    assert_equal("seasonalRoster", window.activeTab)
    assert_equal("history", window.seasonalRosterPage)
    legacy = assert(findText(window.contentHost, dibs.L.UI_LEGACY_RANKS))
    legacy.callbacks.OnClick(legacy, "OnClick")
    assert_equal("ranks", window.activeTab)
    assert_not_nil(findText(window.contentHost, dibs.L.UI_BACK_TO_SEASONS))
    assert_equal(currentId, dibs.GetCurrentSeasonId())
    assert_equal(before, dibs.Sync.CalculateContentHash(dibs.GetDB().seasonalRoster))
    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = false }, nil, "Navigation fallback"))
    assert_not_nil(routes().seasons)
    assert_not_nil(routes().ranks)
    assert_equal(before, dibs.Sync.CalculateContentHash(dibs.GetDB().seasonalRoster))
    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = true }, nil, "Navigation restored"))
    local access = dibs.Wizard.GetNavigationAccess()
    access.routes.seasonalRoster = false
    dibs.Wizard.GetNavigationAccess = function() return access end
    assert_not_nil(routes().seasons)
    assert_not_nil(routes().ranks)
    access.routes.seasonalRoster = true
    local db, stored = dibs.GetDB(), dibs.GetDB().seasonalRoster
    db.seasonalRoster = 17
    assert_not_nil(routes().seasons)
    assert_not_nil(routes().ranks)
    db.seasonalRoster = { schema = dibs.SeasonalRoster.SCHEMA_VERSION + 1, seasons = stored.seasons }
    assert_not_nil(routes().seasons)
    assert_not_nil(routes().ranks)
    db.seasonalRoster = stored
  end)

  it("keeps seasonal and setup routes in their approved Officer navigation sections", function()
    local dibs = setup()
    require("helpers.configured_addon").foundation(dibs)
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Navigation category season",
      startAt = dibs.GetTimestamp() + 100, registrationStartAt = dibs.GetTimestamp() }, "navigation-category-season")
    assert_true(created.ok, tostring(created.code))

    local sections = navigationSections(dibs)
    assert_equal("GUILD RULES", sections.seasonalRoster)
    assert_equal("GUILD RULES", sections.seasonCalendar)
    assert_equal("GUILD SETUP", sections.wizard)
    assert_equal("GUILD SETUP", sections.guildSetup)
    assert_equal("GUILD SETUP", sections.installation)

    dibs.GetDB().seasonalRoster.seasons = {}
    sections = navigationSections(dibs)
    assert_equal("GUILD RULES", sections.seasonalRoster)
    assert_equal("GUILD RULES", sections.seasonCalendar)
    assert_equal("GUILD RULES", sections.seasons)
    assert_equal("GUILD RULES", sections.ranks)

    assert_true(dibs.OperationalPolicy.ChangeModules({ seasonalRoster = false }, nil, "Navigation fallback"))
    sections = navigationSections(dibs)
    assert_equal("GUILD RULES", sections.seasonalRoster)
    assert_nil(sections.seasonCalendar)
    assert_equal("GUILD RULES", sections.seasons)
    assert_equal("GUILD RULES", sections.ranks)
  end)

  it("localizes Officer navigation headings without changing internal section or route values", function()
    local english = {
      OFFICER_NAV_SECTION_OVERVIEW = "Overview",
      OFFICER_NAV_SECTION_GUILD_SETUP = "Guild Setup",
      OFFICER_NAV_SECTION_DIBS = "Dibs",
      OFFICER_NAV_SECTION_REQUESTS = "Requests",
      OFFICER_NAV_SECTION_GUILD_RULES = "Guild Rules",
      OFFICER_NAV_SECTION_INTEGRATIONS = "Integrations",
      OFFICER_NAV_SECTION_SYSTEM = "System",
      OFFICER_NAV_SECTION_DEVELOPER = "Developer",
    }
    local french = {
      OFFICER_NAV_SECTION_OVERVIEW = "Aperçu",
      OFFICER_NAV_SECTION_GUILD_SETUP = "Configuration de la guilde",
      OFFICER_NAV_SECTION_DIBS = "Dibs",
      OFFICER_NAV_SECTION_REQUESTS = "Demandes",
      OFFICER_NAV_SECTION_GUILD_RULES = "Règles de guilde",
      OFFICER_NAV_SECTION_INTEGRATIONS = "Intégrations",
      OFFICER_NAV_SECTION_SYSTEM = "Système",
      OFFICER_NAV_SECTION_DEVELOPER = "Développeur",
    }

    for _, locale in ipairs({ "enUS", "frFR" }) do
      local dibs = setup({ wow = { locale = locale, guildLeader = true } })
      local expected = locale == "frFR" and french or english
      for key, label in pairs(expected) do
        assert_equal(label, dibs.L[key], locale .. ": " .. key)
      end

      assert_true(#dibs.OfficerUI.GetNavigationTree() > 0, locale .. " has no Officer routes")
      dibs.DeveloperMode.SetEnabled(true)
      local frame, tree = createOfficerWindowWithTree(dibs, "seasons")
      local labels, values = {}, {}
      for _, section in ipairs(tree or {}) do
        labels[section.value] = section.text
        values[#values + 1] = tostring(section.value) .. ":" .. tostring(section.text)
      end
      local treeDescription = locale .. " tree groups: " .. table.concat(values, ", ")
      assert_equal(expected.OFFICER_NAV_SECTION_GUILD_SETUP, labels.section_guild_setup, treeDescription)
      assert_equal(expected.OFFICER_NAV_SECTION_GUILD_RULES, labels.section_guild_rules, treeDescription)
      assert_equal("GUILD SETUP", navigationSections(dibs).wizard, locale)
      assert_equal("GUILD RULES", navigationSections(dibs).seasons, locale)
      assert_equal("seasons", frame.activeTab, locale)
    end

    local dibs = setup()
    local originalStrings = dibs.L
    dibs.L = {}
    local frame, tree = createOfficerWindowWithTree(dibs, "seasons")
    local labels = {}
    for _, section in ipairs(tree or {}) do labels[section.value] = section.text end
    assert_equal("Guild Setup", labels.section_guild_setup)
    assert_equal("Guild Rules", labels.section_guild_rules)
    dibs.L = originalStrings
  end)

  it("replaces the same-season Officer identity form with an exact seasonal link", function()
    local dibs = setup()
    require("helpers.configured_addon").foundation(dibs)
    local created = dibs.SeasonalRoster.CreateSeason({ name = "Identity navigation",
      startAt = dibs.GetTimestamp() + 100, registrationStartAt = dibs.GetTimestamp() }, "identity-navigation")
    assert_true(created.ok, tostring(created.code))
    local window = dibs.OfficerUI.CreateWindow("eligibility")
    window.selectedSeasonId = created.value
    window.eligibilityReviewReason = "Unsubmitted reason"
    window:Refresh()
    for _, tab in ipairs(window.eligibilityTabs.tabs) do assert_true(tab.value ~= "identity") end
    local before = dibs.Sync.CalculateContentHash(dibs.GetDB().characterEligibility)
    local currentId = dibs.GetCurrentSeasonId()
    local link = assert(findText(window.contentHost, dibs.L.UI_OPEN_SEASON_IDENTITY))
    link.callbacks.OnClick(link, "OnClick")
    assert_equal("seasonalRoster", window.activeTab)
    assert_equal(created.value, window.seasonalRosterSeasonId)
    assert_equal("identity", window.seasonalRosterPage)
    assert_equal("Unsubmitted reason", window.eligibilityReviewReason)
    assert_equal(currentId, dibs.GetCurrentSeasonId())
    assert_equal(before, dibs.Sync.CalculateContentHash(dibs.GetDB().characterEligibility))
    window.selectedSeasonId = currentId
    window:ActivateRoute("eligibility")
    local found
    for _, tab in ipairs(window.eligibilityTabs.tabs) do if tab.value == "identity" then found = true end end
    assert_true(found, "a distinct native season must retain its review controls")
  end)

  it("inserts plain list and URL text and previews without publishing or losing input", function()
    local dibs = setup()
    local shell = dibs.AceGUI.CreateWindow("Text editor", 900, 600)
    local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
    local saved, changes = nil, 0
    local before = #dibs.Ledger.GetAllTransactions()
    local editor = dibs.AceGUI.AddPlainTextEditor(shell, parent, "Rules", "Original", function(value)
      saved, changes = value, changes + 1
    end, 600, 100)
    local function click(text)
      local control = assert(findText(parent, text))
      control.callbacks.OnClick(control, "OnClick")
    end
    click(dibs.L.UI_TEXT_EDITOR_LIST)
    assert_equal("Original\n- ", saved)
    assert_equal(1, changes)
    editor.callbacks.OnTextChanged(editor, "OnTextChanged", "Original\n- Keep this item")
    click(dibs.L.UI_TEXT_EDITOR_NUMBERED)
    click("URL")
    assert_equal("Original\n- Keep this item\n1. https://", saved)
    local lastChanges = changes
    click(dibs.L.UI_TEXT_EDITOR_PREVIEW)
    assert_not_nil(findText(parent, saved))
    assert_equal(lastChanges, changes)
    assert_equal(before, #dibs.Ledger.GetAllTransactions())
  end)

  it("uses native insertion at the cursor and receives the resulting text once", function()
    local dibs = setup()
    local shell = dibs.AceGUI.CreateWindow("Native text editor", 900, 600)
    local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
    local saved, changes
    changes = 0
    local editor = dibs.AceGUI.AddPlainTextEditor(shell, parent, "Rules", "Start End", function(value)
      saved, changes = value, changes + 1
    end, 600, 100)
    editor.editbox = {
      SetFocus = function() end,
      Insert = function(_, value)
        editor.callbacks.OnTextChanged(editor, "OnTextChanged", "Start " .. value .. "End")
      end,
    }
    local url = assert(findText(parent, "URL"))
    url.callbacks.OnClick(url, "OnClick")
    assert_equal("Start https://End", saved)
    assert_equal(1, changes)
    local preview = assert(findText(parent, dibs.L.UI_TEXT_EDITOR_PREVIEW))
    preview.callbacks.OnClick(preview, "OnClick")
    assert_not_nil(findText(parent, saved))
    assert_equal(1, changes)
  end)

  it("mounts nested tabs in the requested parent and preserves window defaults", function()
    local dibs = setup()
    local shell = dibs.AceGUI.CreateWindow("Tabs", 900, 600)
    local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
    local selected
    local tabs = {
      { text = "First", value = "first", description = "First help" },
      { text = "Second", value = "second", description = "Second help" },
    }
    local group = dibs.AceGUI.AddTabs(shell, tabs, function(value) selected = value end, parent, "first")
    assert_equal(parent, group.parent)
    assert_equal("first", group.selected)
    assert_nil(selected)
    group:SelectTab("second")
    assert_equal("second", selected)

    local previousTooltip = GameTooltip
    local tooltip = {}
    function tooltip:SetOwner(owner) self.owner = owner end
    function tooltip:SetText(text) self.title = text end
    function tooltip:AddLine(text) self.description = text end
    function tooltip:Show() self.visible = true end
    function tooltip:Hide() self.visible = false end
    GameTooltip = tooltip
    local tabFrame = CreateFrame("Frame")
    group.callbacks.OnTabEnter(group, "OnTabEnter", "second", tabFrame)
    assert_equal(tabFrame, tooltip.owner)
    assert_equal("Second", tooltip.title)
    assert_equal("Second help", tooltip.description)
    assert_true(tooltip.visible)
    group.callbacks.OnTabLeave(group, "OnTabLeave", "second", tabFrame)
    assert_false(tooltip.visible)
    GameTooltip = previousTooltip

    local legacy = dibs.AceGUI.AddTabs(shell, tabs, function(value) selected = value end)
    assert_equal(shell.window, legacy.parent)
    legacy:SelectTab("first")
    assert_equal("first", selected)
    assert_true(legacy.fullHeight)
    assert_nil(group.fullHeight)
  end)

  it("fits a nested category viewport between its measured top and the window footer", function()
    local dibs = setup()
    local shell = dibs.AceGUI.CreateWindow("Fit", 900, 600)
    local parent = dibs.AceGUI.Create(shell, "SimpleGroup", shell.window)
    local group = dibs.AceGUI.AddTabs(shell, { { text = "One", value = "one" } }, function() end, parent, "one")
    local scroll = dibs.AceGUI.AddScrollableList(shell, group, 600, 320)
    assert_equal("function", type(scroll._dibsViewportUpdater))
    -- Unmeasurable frames keep the estimated height.
    local estimated = scroll.height
    assert_false(dibs.AceGUI.FitScrollToWindow(shell, scroll))
    assert_equal(estimated, scroll.height)
    local top, bottom = 480, 40
    scroll.frame.GetTop = function() return top end
    shell.frame.GetBottom = function() return bottom end
    assert_true(dibs.AceGUI.FitScrollToWindow(shell, scroll))
    assert_equal(380, scroll.height)
    top = 120
    scroll._dibsViewportUpdater()
    assert_equal(120, scroll.height)
    shell._dibsActive = false
    top = 480
    assert_false(dibs.AceGUI.FitScrollToWindow(shell, scroll))
    assert_equal(120, scroll.height)
  end)

  it("keeps a rebuilt page scroll position only for the same page key", function()
    local dibs = setup()
    local function scrollFrame()
      return { type = "ScrollFrame", SetStatusTable = function(self, status) self.status = status end }
    end
    local owner = {}
    local first = scrollFrame()
    assert_true(dibs.AceGUI.KeepScrollPosition(first, owner, "season|1|configuration"))
    first.status.offset, first.status.scrollvalue = 240, 400
    local rebuilt = scrollFrame()
    assert_true(dibs.AceGUI.KeepScrollPosition(rebuilt, owner, "season|1|configuration"))
    assert_true(rebuilt.status == first.status)
    assert_equal(240, rebuilt.status.offset)
    local otherTab = scrollFrame()
    assert_true(dibs.AceGUI.KeepScrollPosition(otherTab, owner, "season|1|calendar"))
    assert_false(otherTab.status == first.status)
    assert_nil(otherTab.status.offset)
    assert_false(dibs.AceGUI.KeepScrollPosition({ type = "SimpleGroup" }, owner, "plain-group"))
  end)

  it("mounts Dashboard immediately when opened directly", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("overview")
    assert_equal("overview", frame.selectedRoute)
    assert_equal("overview", frame.mountedPage)
    assert_true(#(frame.contentHost.children[1].children or {}) > 0)
  end)

  it("shows every guild rank with a compact editable allocation row", function()
    local dibs = setup({ wow = {
      guildLeader = true,
      guildMembers = { "Tester-Realm", "Officer-Realm", "Member-Realm" },
      guildRankIndices = { [1] = 0, [2] = 2, [3] = 7 },
    } })
    GuildControlGetNumRanks = function() return 8 end
    GuildControlGetRankName = function(rankOrder)
      return ({ "Guild Master", "Officer", "Veteran", "Raider", "Member", "Trial", "Alt", "Recruit" })[rankOrder]
    end

    local frame = dibs.OfficerUI.CreateWindow("ranks")

    assert_equal(8, #frame.rankRows)
    assert_equal(0, frame.rankRows[1].rankIndex)
    assert_equal(7, frame.rankRows[8].rankIndex)
    assert_equal("Recruit", frame.rankRows[8].rankName)
    assert_equal("7 - Recruit", frame.rankRows[8].displayLabel)
    assert_not_nil(frame._officerRouteScroll)
    assert_equal("ScrollFrame", frame._officerRouteScroll.kind)
  end)

  it("bounds long Officer configuration pages to a resizable scroll viewport", function()
    for _, route in ipairs({ "lootTypes", "eligibility", "preDibs", "announcements", "settings", "modules", "diagnostics" }) do
      local dibs = setup()
      local frame = dibs.OfficerUI.CreateWindow(route)
      assert_equal(route, frame.selectedRoute)
      assert_not_nil(frame._officerRouteScroll)
      assert_equal("ScrollFrame", frame._officerRouteScroll.kind)
    end

    local lootDibs = setup()
    local lootFrame = lootDibs.OfficerUI.CreateWindow("lootTypes")
    assert_equal(lootFrame._officerRouteScroll, lootFrame.lootRulesScroll)
    assert_equal(100, lootFrame._officerRouteScroll._dibsResizeOffset)

    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("sync")
    assert_not_nil(frame.syncTablePage)
    assert_not_nil(frame.syncTablePage.scroll)
    assert_equal("ScrollFrame", frame.syncTablePage.scroll.kind)
  end)

  it("mounts Requests immediately through its public route alias", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("requests")
    assert_equal("disputes", frame.selectedRoute)
    assert_equal("disputes", frame.mountedPage)
    assert_true(containsText(frame.contentHost, "Officer review requests"))
    assert_true(#(frame.contentHost.children[1].children or {}) > 0)
  end)

  it("mounts Pre-Dibs immediately when opened directly", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("preDibs")
    assert_equal("preDibs", frame.selectedRoute)
    assert_equal("preDibs", frame.mountedPage)
    assert_true(#(frame.contentHost.children[1].children or {}) > 0)
  end)

  it("mounts the Pre-Dib Requests list separately from its settings", function()
    local dibs = setup()
    local originalAddTable = dibs.AceGUI.AddTable
    local requestTable
    dibs.AceGUI.AddTable = function(shell, parent, columns, rows, height, rowActions, options)
      if options and options.contextMenu then requestTable = { rows = rows, options = options } end
      return originalAddTable(shell, parent, columns, rows, height, rowActions, options)
    end
    local request = dibs.PreDibs.CreatePublic("Tester-Realm", 23001, "Pre-Dib Test Token",
      dibs.GetCurrentSeasonId(), "test")
    assert_not_nil(request)
    local frame = dibs.OfficerUI.CreateWindow("preDibRequests")
    assert_equal("preDibRequests", frame.selectedRoute)
    assert_equal("preDibRequests", frame.mountedPage)
    assert_true(containsText(frame.contentHost, "Pre-Dib Requests"))
    assert_true(containsText(frame.contentHost, "Pre-Dib Requests (1)"))
    assert_true(containsText(frame.contentHost, "Date"))
    assert_true(containsText(frame.contentHost, "Pre-Dib Test Token"))
    assert_false(containsText(frame.contentHost, "Public pre-dib announce channel"))
    assert_not_nil(requestTable)
    assert_true(requestTable.rows[1][1] ~= "No pre-Dibs for this season.")
    assert_true(requestTable.rows[1][1] ~= "")
    assert_equal("Tester-Realm", requestTable.rows[1][2])
    assert_equal("Confirmed", requestTable.rows[1][3])
    assert_nil(requestTable.options.emptyText)
    assert_equal("Page 1 / 1", frame.pageText.text)
    local menu = requestTable.options.contextMenu(requestTable.rows[1])
    assert_equal(1, #menu)
    assert_equal("View details", menu[1].text)
    menu[1].callback()
    assert_true(containsText(frame.contentHost, "Pre-Dib details"))
    assert_true(containsText(frame.contentHost, "Status:"))
    assert_true(containsText(frame.contentHost, "Close details"))
  end)

  it("keeps season row menus focused on season actions", function()
    local dibs = setup()
    local originalAddTable = dibs.AceGUI.AddTable
    local seasonTable
    dibs.AceGUI.AddTable = function(shell, parent, columns, rows, height, rowActions, options)
      if options and options.contextMenu then seasonTable = { rows = rows, options = options } end
      return originalAddTable(shell, parent, columns, rows, height, rowActions, options)
    end
    dibs.OfficerUI.CreateWindow("seasons")
    assert_not_nil(seasonTable)
    local menu = seasonTable.options.contextMenu(seasonTable.rows[1])
    local hasDetails, hasRename, hasSort = false, false, false
    for _, entry in ipairs(menu) do
      if entry.text == "View details" then hasDetails = true end
      if entry.text == "Rename" then hasRename = true end
      if entry.text:find("(A-Z)", 1, true) or entry.text:find("(Z-A)", 1, true) then hasSort = true end
    end
    assert_true(hasDetails)
    assert_true(hasRename)
    assert_false(hasSort)
  end)

  it("renders pending awards in the shared table and confirms the selected proposal", function()
    local dibs = setup()
    local proposal = {
      proposalId = "proposal-1", playerName = "Tester-Realm", itemLink = "Test Item",
      awardRef = "award-1", submittedBy = "Officer-Realm",
    }
    dibs.OfficerUI.GetPendingAwardProposals = function() return { proposal } end
    local confirmedId
    dibs.OfficerUI.ConfirmPendingAwardProposal = function(proposalId)
      confirmedId = proposalId
      return { accepted = true }
    end

    local frame = dibs.OfficerUI.CreateWindow("pendingAwards")
    assert_not_nil(frame.pendingAwardsTablePage)
    assert_not_nil(frame.pendingAwardsPagination)
    assert_true(containsText(frame.contentHost, "Tester-Realm"))
    assert_true(containsText(frame.contentHost, "Test Item"))
    local confirm
    for _, widget in ipairs(_G.__dibsAceWidgets or {}) do
      if widget.kind == "Button" and widget.text == "Confirm" then confirm = widget break end
    end
    assert_not_nil(confirm)
    confirm.callbacks.OnClick(confirm, "OnClick")
    assert_equal("proposal-1", confirmedId)
  end)

  it("switches the synchronization roster view without changing guild sync scope", function()
    local dibs = setup()
    local originalAddTable = dibs.AceGUI.AddTable
    local syncTableColumns, syncTableOptions
    dibs.AceGUI.AddTable = function(shell, parent, columns, rows, height, rowActions, options)
      if options and options.disableContextMenu then
        syncTableColumns, syncTableOptions = columns, options
      end
      return originalAddTable(shell, parent, columns, rows, height, rowActions, options)
    end
    local frame = dibs.OfficerUI.CreateWindow("sync")
    local selector
    for _, widget in ipairs(_G.__dibsAceWidgets or {}) do
      if widget.kind == "Dropdown" and widget.label == "Roster view" then selector = widget break end
    end
    assert_not_nil(selector)

    local requestedScope
    dibs.Sync.GetPeerStatuses = function(scope)
      requestedScope = scope
      return {}
    end
    selector.callbacks.OnValueChanged(selector, "OnValueChanged", "PARTY")

    assert_equal("PARTY", frame.syncRosterScope)
    assert_equal("PARTY", requestedScope)
    assert_not_nil(frame.syncTablePage)
    assert_not_nil(frame.syncRosterPagination)
    assert_true(syncTableOptions and syncTableOptions.disableContextMenu)
    assert_equal(8, #syncTableColumns)
    for _, column in ipairs(syncTableColumns) do assert_equal("LEFT", column.align) end
    assert_true(syncTableColumns[1].wrap)
    assert_true(syncTableColumns[7].wrap)
    assert_true(syncTableColumns[1].width > syncTableColumns[2].width)
    assert_true(syncTableColumns[7].width > syncTableColumns[5].width)
    assert_true(containsText(frame.contentHost, "No Party roster is active."))
    assert_true(containsText(frame.contentHost, "Party"))
  end)

  it("debounces member search and restores focus after filtering", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("sync")
    local search = frame.syncRosterSearch
    assert_not_nil(search)
    local timerCount = #dibs.Ace3.libs.timer.scheduled

    search.callbacks.OnTextChanged(search, "OnTextChanged", "n")
    local staleRefresh = dibs.Ace3.libs.timer.scheduled[timerCount + 1]
    search.callbacks.OnTextChanged(search, "OnTextChanged", "na")
    local activeRefresh = dibs.Ace3.libs.timer.scheduled[timerCount + 2]

    assert_equal("na", frame.syncRosterQuery)
    assert_equal(0.2, staleRefresh.delay)
    assert_equal(0.2, activeRefresh.delay)
    local dispatchCount = frame.routeDispatchCount
    staleRefresh.callback()
    assert_equal(dispatchCount, frame.routeDispatchCount)

    activeRefresh.callback()
    assert_true(frame.routeDispatchCount > dispatchCount)
    assert_true(frame.syncRosterSearch.editbox.focused)
    assert_equal(2, frame.syncRosterSearch.editbox.cursorPosition)
  end)

  it("keeps the RCLootCouncil page focused on integration status and mapping", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("integration")
    assert_true(containsText(frame.contentHost, "Button-set mapping details"))
    assert_false(containsText(frame.contentHost, "Run readiness check"))
    assert_false(containsText(frame.contentHost, "Enable all loot types"))
    assert_false(containsText(frame.contentHost, "Default loot type only"))
  end)

  it("keeps the initial TreeGroup selection aligned with the mounted page", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("requests")
    assert_equal("disputes", frame._dibsTreeRoute)
    assert_equal(frame.selectedRoute, frame.mountedPage)
    assert_true(frame.routeDispatchCount >= 1)
  end)

  it("does not require a second navigation event for the initial route", function()
    local dibs = setup()
    local before = dibs.OfficerUI.CreateWindow().routeDispatchCount
    local frame = dibs.OfficerUI.CreateWindow("requests")
    assert_equal(before + 1, frame.routeDispatchCount)
    assert_true(containsText(frame.contentHost, "Officer review requests"))
  end)

  it("keeps Requests and Pre-Dibs mounted across direct route transitions", function()
    local dibs = setup()
    local before = dibs.OfficerUI.CreateWindow().routeDispatchCount
    local frame = dibs.OfficerUI.CreateWindow("requests")
    frame.SelectTab("preDibs")
    assert_equal("preDibs", frame.mountedPage)
    frame.SelectTab("requests")
    assert_equal("disputes", frame.mountedPage)
    assert_true(containsText(frame.contentHost, "Officer review requests"))
    assert_equal(before + 3, frame.routeDispatchCount)
  end)

  it("does not leave Pre-Dibs announcement controls in Requests", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("preDibs")
    assert_true(containsText(frame.contentHost, "Officer pre-dib announce channel"))
    frame.SelectTab("requests")
    assert_true(containsText(frame.contentHost, "Officer review requests"))
    assert_false(containsText(frame.contentHost, "Officer pre-dib announce channel"))
  end)

  it("mounts the first page after leaving Announcements without stale route controls", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("announcements")
    frame.announcementTabs:SelectTab("channels")
    assert_true(containsText(frame.contentHost, "Public pre-dib announce channel"))
    frame.SelectTab("history")
    assert_true(containsText(frame.contentHost, "Target season"))
    assert_false(containsText(frame.contentHost, "Officer pre-dib announce channel"))
    frame.SelectTab("requests")
    assert_true(containsText(frame.contentHost, "Officer review requests"))
    assert_false(containsText(frame.contentHost, "Target season"))
    frame.SelectTab("preDibs")
    assert_true(containsText(frame.contentHost, "Active season request mode"))
    assert_false(containsText(frame.contentHost, "Target season"))
  end)

  it("lays out Requests and History in the content host during their first TreeGroup selection", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("overview")
    local layoutCalls = 0
    -- The mounted content host is the layout boundary; the navigation tree is
    -- deliberately not reflowed for every page selection.
    local originalDoLayout = frame.contentHost.DoLayout
    frame.contentHost.DoLayout = function(self)
      layoutCalls = layoutCalls + 1
      if originalDoLayout then originalDoLayout(self) end
    end
    local callback = frame.aceTabs.callbacks.OnGroupSelected
    local separator = string.char(1)

    callback(frame.aceTabs, "OnGroupSelected", "section_requests" .. separator .. "disputes")
    assert_true(containsText(frame.contentHost, "Officer review requests"))
    assert_true(layoutCalls > 0)

    local callsAfterRequests = layoutCalls
    callback(frame.aceTabs, "OnGroupSelected", "section_dibs" .. separator .. "history")
    assert_true(containsText(frame.contentHost, "RCLootCouncil History"))
    assert_true(layoutCalls > callsAfterRequests)
  end)

  it("reopens directly on Requests without a blank page", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("requests")
    frame.dibsAceGUIShell.window.callbacks.OnClose(frame.dibsAceGUIShell.window, "OnClose")
    local reopened = dibs.OfficerUI.CreateWindow("requests")
    assert_equal("disputes", reopened.selectedRoute)
    assert_equal("disputes", reopened.mountedPage)
    assert_true(containsText(reopened.contentHost, "Officer review requests"))
  end)

  it("redirects Requests to Guided Setup immediately after a fresh addon load", function()
    local dibs = setup({ freshInstallation = true })
    local frame = dibs.OfficerUI.CreateWindow("requests")
    assert_equal("wizard", frame.mountedPage)
    assert_true(#(frame.contentHost.children[1].children or {}) > 0)
  end)

  it("does not double-dispatch when synchronizing the TreeGroup selection", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow()
    local before = frame.routeDispatchCount
    frame.SelectTab("requests")
    assert_equal(before + 1, frame.routeDispatchCount)
    assert_equal("disputes", frame.mountedPage)
  end)

  it("selects grouped Officer routes by value so the REQUESTS section opens", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow()
    local selectedByValue
    local selectedDirectly
    frame.aceTabs.SelectByValue = function(_, value)
      selectedByValue = value
    end
    frame.aceTabs.Select = function(_, value)
      selectedDirectly = value
    end

    frame.SelectTab("requests")

    assert_equal("section_requests" .. string.char(1) .. "disputes", selectedByValue)
    assert_nil(selectedDirectly)
  end)

  it("never leaves a blank page root for a valid initial route", function()
    local dibs = setup()
    for _, route in ipairs({ "overview", "requests", "preDibs", "history", "seasons", "ranks", "lootTypes", "announcements", "integration", "settings", "diagnostics", "eligibility" }) do
      local frame = dibs.OfficerUI.CreateWindow(route)
      assert_equal(1, #(frame.contentHost.children or {}), route)
      assert_true(#(frame.contentHost.children[1].children or {}) > 0, route)
      frame.dibsAceGUIShell.window.callbacks.OnClose(frame.dibsAceGUIShell.window, "OnClose")
    end
  end)

  it("keeps the selected route, mounted page, and single content host in sync", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow()
    local sequence = { "overview", "disputes", "preDibs", "history", "seasons", "integration", "settings", "diagnostics", "overview" }

    for _, route in ipairs(sequence) do
      frame.SelectTab(route)
      assert_equal(route, frame.selectedRoute)
      assert_equal(route, frame.activeTab)
      assert_equal(route, frame.mountedPage)
      assert_equal(1, #(frame.contentHost.children or {}))
      assert_true(#(frame.contentHost.children[1].children or {}) > 0)
    end
  end)

  it("routes the real AceGUI TreeGroup unique value to the selected renderer", function()
    local dibs = setup()
    dibs.DeveloperMode.SetEnabled(true)
    local frame = dibs.OfficerUI.CreateWindow()
    local callback = frame.aceTabs.callbacks.OnGroupSelected
    local sections = {}
    for _, entry in ipairs(dibs.OfficerUI.GetNavigationTree()) do sections[entry.value] = entry.section end
    local routes = { "overview", "disputes", "preDibs", "history", "seasons", "ranks", "lootTypes", "announcements", "integration", "settings", "diagnostics", "eligibility", "developer", "debug" }

    for _ = 1, 2 do
      for _, route in ipairs(routes) do
        local section = "section_" .. string.lower((sections[route] or ""):gsub("%s+", "_"))
        callback(frame.aceTabs, "OnGroupSelected", section .. string.char(1) .. route)

        assert_equal(route, frame.selectedRoute)
        assert_equal(route, frame.mountedPage)
        assert_equal(1, frame.primaryPageCount)
        assert_true(#(frame.contentHost.children[1].children or {}) > 0)
        assert_true(not tostring(frame.contentHost.children[1].children[1].text or ""):find("Dashboard", 1, true), route)
      end
    end
  end)

  it("does not duplicate page roots across repeated route transitions or reopen", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow()
    local firstHost = frame.contentHost
    for _ = 1, 2 do
      for _, route in ipairs({ "overview", "disputes", "preDibs", "history", "settings", "overview" }) do
        frame.SelectTab(route)
        assert_equal(1, #(frame.contentHost.children or {}))
      end
    end
    assert_equal(firstHost, frame.contentHost)
    frame.dibsAceGUIShell.window:Hide()
    local reopened = dibs.OfficerUI.CreateWindow()
    assert_equal("overview", reopened.activeTab)
    assert_equal("overview", reopened.selectedRoute)
    assert_equal("overview", reopened.mountedPage)
    assert_equal(1, #(reopened.contentHost.children or {}))
  end)

  it("drops route viewport references when the Officer page changes", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow("lootTypes")
    local previousScroll = frame._officerRouteScroll
    assert_not_nil(previousScroll)
    frame.SelectTab("overview")
    assert_nil(frame._officerRouteScroll)
    for _, scroll in ipairs(frame.dibsAceGUIShell._dibsResponsiveScrolls or {}) do
      assert_false(scroll == previousScroll)
    end
  end)

  it("releases the previous page before mounting the next page", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow()
    frame.SelectTab("history")
    assert_true(containsText(frame.contentHost, "History reconciliation"))
    local previousPage = frame.contentHost.children[1]
    frame.SelectTab("debug")
    assert_false(containsText(frame.contentHost, "History reconciliation"))
    assert_false(previousPage.frame._shown)
    assert_equal(1, #(frame.contentHost.children or {}))
  end)

  it("keeps History-owned content out of Settings, Eligibility, and Debug", function()
    local dibs = setup()
    dibs.DeveloperMode.SetEnabled(true)
    local frame = dibs.OfficerUI.CreateWindow()
    frame.SelectTab("history")
    assert_true(containsText(frame.contentHost, "History reconciliation"))
    for _, route in ipairs({ "settings", "eligibility", "debug" }) do
      frame.SelectTab(route)
      assert_false(containsText(frame.contentHost, "History reconciliation"), route)
      assert_false(containsText(frame.contentHost, "Historical DIB transfer"), route)
    end
  end)

  it("fully releases Seasons-owned content across the Retail route sequence", function()
    local dibs = setup()
    local frame = dibs.OfficerUI.CreateWindow()
    local sequence = { "overview", "preDibs", "seasons", "ranks", "lootTypes", "settings", "eligibility", "overview" }
    for cycle = 1, 10 do
      for _, route in ipairs(sequence) do
        frame.SelectTab(route)
        assert_equal(1, #(frame.contentHost.children or {}), route)
        local pageRoot = frame.contentHost.children[1]
        assert_equal(route, pageRoot._dibsRoute, route)
        assert_equal(route, frame.mountedPage, route)
        assert_equal(pageRoot, frame.contentHost._dibsCurrentPageRoot)
        for _, child in ipairs(frame.contentHost.children or {}) do
          assert_equal(route, child._dibsRoute, "unexpected routed page survived: " .. route)
        end
        if route ~= "seasons" then
          assert_false(containsText(frame.contentHost, "New season name"), route)
          assert_false(containsText(frame.contentHost, "Rename selected to"), route)
        end
      end
    end
  end)

  it("activates the sandbox through the Developer page button without granting a role", function()
    local dibs = setup()
    dibs.DeveloperMode.SetEnabled(true)
    local frame = dibs.OfficerUI.CreateWindow()
    frame.SelectTab("developer")
    local button = findText(frame.contentHost, "Open developer sandbox")
    assert_true(button ~= nil)
    button.callbacks.OnClick(button, "OnClick")
    local status = dibs.DeveloperSandbox.GetStatus()
    assert_true(status.active)
    assert_equal("sandbox", status.provider)
    assert_equal(nil, status.role)
    assert_true(containsText(frame.contentHost, "DEVELOPER SANDBOX ACTIVE"))
    assert_true(containsText(frame.contentHost, "Simulated authority: none"))
    dibs.DeveloperSandbox.ExitSandbox()
  end)

  it("keeps Officer routes unavailable to a production player", function()
    local dibs = setup({ wow = {
      guildLeader = false,
      playerName = "Tester-Realm",
      guildMembers = { "GM-Realm", "Tester-Realm" },
      guildRankIndices = { 0, 3 },
    } })
    assert_equal("player", dibs.OfficerUI.GetPresentationRole())
    assert_equal(0, #dibs.OfficerUI.GetNavigationTree())
    assert_false(dibs.OfficerUI.Toggle(true))
  end)

  it("keeps sandbox role authority separate from production routing", function()
    local dibs = setup({ wow = { guildLeader = true } })
    dibs.DeveloperMode.SetEnabled(true)
    local production = dibs.OfficerUI.CreateWindow()
    assert_equal("overview", production.mountedPage)
    assert_true(dibs.DeveloperSandbox.EnterSandbox({ clone = true, role = "guild_master" }))
    local sandbox = dibs.OfficerUI.CreateWindow()
    assert_equal("gm", dibs.OfficerUI.GetPresentationRole())
    sandbox.SelectTab("settings")
    assert_equal("settings", sandbox.mountedPage)
    assert_equal("settings", sandbox.selectedRoute)
    assert_true(dibs.DeveloperSandbox.ExitSandbox())
  end)
end)
