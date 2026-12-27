local loader = require("helpers.load_addon")

local function render(options)
  options = options or {}
  local _, dibs = loader.load({ withAce3 = true, wow = {
    locale = options.locale or "enUS", guildLeader = true,
    guildMembers = { "Tester-Realm", "Player-Realm" }, guildRankIndices = { [1] = 0, [2] = 3 },
    playerClassFileName = options.playerClassFileName == nil and "DRUID" or options.playerClassFileName,
    guildClasses = options.guildClasses,
  } })
  local captured = { labels = {}, dropdowns = {}, checkboxes = {}, rows = {}, buttons = {}, edits = {}, viewers = {} }
  dibs.Wizard.GetNavigationAccess = function()
    return options.access or { foundationReady = true, firstInstall = false,
      dependencies = { seasonConfigured = true, rosterConfigured = true, ranksPublished = true, ledgerReady = true },
      routes = { seasonalRoster = true, disputes = true, vault = true } }
  end
  for _, method in ipairs({ "AddLabel", "AddDropdown", "AddCheckBox", "AddTable", "AddButton", "AddEditBox", "AddRichTextViewer" }) do
    local original = dibs.AceGUI[method]
    dibs.AceGUI[method] = function(shell, parent, label, value, callback, ...)
      if method == "AddLabel" then captured.labels[#captured.labels + 1] = label
      elseif method == "AddRichTextViewer" then captured.viewers[#captured.viewers + 1] = value
      elseif method == "AddDropdown" then captured.dropdowns[label] = { values = value, select = callback }
      elseif method == "AddCheckBox" then captured.checkboxes[label] = { value = value, select = callback }
      elseif method == "AddTable" then
        if label[1].title == dibs.L.SEASONAL_ROSTER_CHARACTER then captured.rows = value end
      elseif method == "AddButton" then captured.buttons[label] = value end
      if method == "AddEditBox" then captured.edits[label] = value end
      return original(shell, parent, label, value, callback, ...)
    end
  end
  local catalog = options.catalog or {
    { id = "RAIDER", name = "Raid Team", description = "Our guild raids on Tuesday.", active = true },
    { id = "CORE_RAIDER", name = "Vanguard", description = "Our guild progression group.", active = true },
  }
  local season = { seasonId = "guild-season", name = "Guild season", revision = 2,
    rulesRevision = options.rulesRevision or 1, raidRules = options.raidRules,
    categories = options.categories or { "RAIDER", "CORE_RAIDER" }, categoryCatalog = catalog,
    raidDifficulties = options.raidDifficulties or {},
    promotionPolicy = options.promotionPolicy,
    lifecycle = { registrationStatus = options.registrationStatus or "OPEN" } }
  dibs.SeasonalRoster.ListSeasons = function() return { season } end
  dibs.SeasonalRoster.GetOwnEnrollments = function()
    return options.enrollment and { options.enrollment } or {}
  end
  dibs.SeasonalRoster.GetPublicRosterPage = function()
    return { rows = { { character = "Player-Realm", requestedPath = "CORE_PROGRESSION",
      categoryId = "CORE_RAIDER", categoryName = "Approved Vanguard", primarySpec = "balance", roles = {},
      className = options.publicClassName, classFileName = options.publicClassFileName } },
      classes = options.publicClassCounts or {},
      page = 1, pages = 1, total = 1 }
  end
  dibs.PlayerUI.RenderSeasonIdentity = function() end
  local window = dibs.PlayerUI.CreateWindow()
  window.SelectTab("seasonal-roster")
  return dibs, captured, window, season
end

local function hasText(labels, expected)
  for _, text in ipairs(labels) do
    if type(text) == "string" and text:find(expected, 1, true) then return true end
  end
  return false
end

local function chooseSpecialization(dibs, captured, role, specId)
  captured.checkboxes[dibs.L["SEASONAL_ROSTER_ROLE_" .. role]].select(true)
  local primary = captured.dropdowns[dibs.L.SEASONAL_ROSTER_PRIMARY_SPEC]
  assert_not_nil(primary.values[tostring(specId)])
  primary.select(tostring(specId))
end

describe("Seasonal roster guild-specific language", function()
  it("filters Priest and Shaman specialization choices from WoW class and role data", function()
    for _, classCase in ipairs({
      { file = "PRIEST", healer = { "256", "257" }, damage = { "258" } },
      { file = "SHAMAN", healer = { "264" }, damage = { "262", "263" } },
    }) do
      local dibs, captured, window = render({ playerClassFileName = classCase.file })
      assert_nil(captured.checkboxes[dibs.L.SEASONAL_ROSTER_ROLE_TANK])
      captured.checkboxes[dibs.L.SEASONAL_ROSTER_ROLE_HEALER].select(true)
      local primary = captured.dropdowns[dibs.L.SEASONAL_ROSTER_PRIMARY_SPEC]
      for _, specId in ipairs(classCase.healer) do assert_not_nil(primary.values[specId]) end
      for _, specId in ipairs(classCase.damage) do assert_nil(primary.values[specId]) end

      captured.checkboxes[dibs.L.SEASONAL_ROSTER_ROLE_DAMAGER].select(true)
      primary = captured.dropdowns[dibs.L.SEASONAL_ROSTER_PRIMARY_SPEC]
      for _, specId in ipairs(classCase.healer) do assert_not_nil(primary.values[specId]) end
      for _, specId in ipairs(classCase.damage) do assert_not_nil(primary.values[specId]) end
      assert_equal("", window.seasonalRosterSecondarySpec or "")
    end
  end)

  it("clears only specializations made incompatible by a role change and blocks an empty primary", function()
    for _, enrollment in ipairs({
      { primarySpec = "258", secondarySpec = "256", expectedPrimary = "", expectedSecondary = "256" },
      { primarySpec = "257", secondarySpec = "258", expectedPrimary = "257", expectedSecondary = "" },
    }) do
      enrollment.enrollmentId, enrollment.character, enrollment.revision = "own", "Tester-Realm", 2
      enrollment.status, enrollment.categoryId, enrollment.roles = "ACTIVE", "RAIDER", { "HEALER", "DAMAGER" }
      local dibs, captured, window = render({ playerClassFileName = "PRIEST", enrollment = enrollment })
      local writes = 0
      dibs.SeasonalRoster.UpsertOwnEnrollment = function() writes = writes + 1; return { ok = true } end

      captured.checkboxes[dibs.L.SEASONAL_ROSTER_ROLE_DAMAGER].select(false)

      assert_equal(enrollment.expectedPrimary, window.seasonalRosterPrimarySpec)
      assert_equal(enrollment.expectedSecondary, window.seasonalRosterSecondarySpec)
      assert_true(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_SPEC_CHOICES_CHANGED))
      if enrollment.expectedPrimary == "" then
        captured.buttons[dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT]()
        assert_equal(0, writes)
        assert_true(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_PRIMARY_SPEC_REQUIRED))
      end
    end
  end)

  it("offers a class selector when WoW cannot identify an off-guild character", function()
    local dibs, captured = render({ playerClassFileName = false })
    local submitted
    dibs.SeasonalRoster.UpsertOwnEnrollment = function(_, input)
      submitted = input
      return { ok = true, value = "manual-class-enrollment" }
    end
    local classes = captured.dropdowns[dibs.L.SEASONAL_ROSTER_CLASS]
    assert_not_nil(classes)
    assert_equal("Priest", classes.values.PRIEST)
    classes.select("PRIEST")
    captured.checkboxes[dibs.L.SEASONAL_ROSTER_ROLE_HEALER].select(true)
    local primary = captured.dropdowns[dibs.L.SEASONAL_ROSTER_PRIMARY_SPEC]
    assert_equal("Discipline", primary.values["256"])
    assert_equal("Holy", primary.values["257"])
    assert_nil(primary.values["258"])
    primary.select("256")
    captured.buttons[dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT]()
    assert_equal("PRIEST", submitted.classFileName)
    assert_equal("256", submitted.primarySpec)
  end)

  it("renders a manually selected class with WoW's localized name in the public roster", function()
    local _, captured, window = render({ publicClassName = "PRIEST", publicClassFileName = "PRIEST",
      publicClassCounts = { PRIEST = 1 } })
    window.seasonalRosterPage = "roster"
    window:Refresh()
    assert_equal("Priest", captured.rows[1][7])
    assert_true(hasText(captured.labels, "Class: Priest: 1"))
  end)

  it("offers a Mythic Core Raider request with officer-only promotion and no automatic grant", function()
    for _, locale in ipairs({ "enUS", "frFR" }) do
      local dibs, captured, window = render({ locale = locale, categories = { "MYTHIC", "HEROIC" },
        raidDifficulties = { "MYTHIC", "HEROIC" }, catalog = {
          { id = "MYTHIC", name = "Mythic", active = true }, { id = "HEROIC", name = "Heroic", active = true },
        } })
      local paths = captured.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
      assert_equal(dibs.L.SEASONAL_ROSTER_PATH_CORE_MYTHIC, paths.values.CORE_PROGRESSION)
      paths.select("CORE_PROGRESSION")
      captured.dropdowns[dibs.L.SEASONAL_ROSTER_CATEGORY].select("HEROIC")
      paths = captured.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
      assert_nil(paths.values.CORE_PROGRESSION)
      assert_equal("STANDARD", window.seasonalRosterRequestedPath)
      assert_true(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_HEROIC_PATH_RESET))
      captured.dropdowns[dibs.L.SEASONAL_ROSTER_CATEGORY].select("MYTHIC")
      paths = captured.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
      assert_equal(dibs.L.SEASONAL_ROSTER_PATH_CORE_MYTHIC, paths.values.CORE_PROGRESSION)
      assert_true(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_CORE_REQUEST_HELP))
      assert_true(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_CORE_CRITERIA_MISSING))
      local submitted
      dibs.SeasonalRoster.UpsertOwnEnrollment = function(_, input)
        submitted = input
        return { ok = false, code = "STALE_REVISION" }
      end
      paths.select("CORE_PROGRESSION")
      chooseSpecialization(dibs, captured, "DAMAGER", "102")
      captured.buttons[dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT]()
      assert_equal("CORE_PROGRESSION", submitted.requestedPath)
      assert_equal("MYTHIC", submitted.categoryId)
      assert_nil(submitted.status); assert_nil(submitted.approvedBy)
    end
  end)

  it("displays the guild's published Core criteria instead of inventing attendance requirements", function()
    local dibs, captured = render({ categories = { "MYTHIC" }, catalog = {
      { id = "MYTHIC", name = "Mythic", active = true },
    }, promotionPolicy = "Synthetic guild criteria: manual review of progression readiness." })
    assert_true(hasText(captured.viewers, "Synthetic guild criteria: manual review of progression readiness."))
    assert_false(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_CORE_CRITERIA_MISSING))
  end)

  it("refreshes an open Player rules view and shows the adopted revision notice", function()
    for _, locale in ipairs({ "enUS", "frFR" }) do
      for _, route in ipairs({ "seasonal-roster", "season-calendar" }) do
        local dibs, captured, window, season = render({ locale = locale,
          raidRules = "Original published rules" })
        if route ~= "seasonal-roster" then window.SelectTab(route) end
        window:Show()
        if route == "seasonal-roster" then
          captured.edits[dibs.L.SEASONAL_ROSTER_CHARACTER]("Unsaved-Entry")
          captured.dropdowns[dibs.L.SEASONAL_ROSTER_CLASS].select("DRUID")
          chooseSpecialization(dibs, captured, "DAMAGER", "102")
          captured.checkboxes[dibs.L.SEASONAL_ROSTER_ROLE_HEALER].select(true)
          captured.dropdowns[dibs.L.SEASONAL_ROSTER_SECONDARY_SPEC].select("105")
        end
        season.raidRules, season.rulesRevision = "Updated published rules", 2
        local originalRequestRefresh, refreshCount = dibs.AceGUI.RequestRefresh, 0
        dibs.AceGUI.RequestRefresh = function(reason, callback)
          assert_equal("SEASON_POLICY_PUBLISHED", reason)
          refreshCount = refreshCount + 1
          callback()
          return true
        end

        local refreshed, code = dibs.PlayerUI.RefreshPublishedSeasonRules("guild-season", 2)
        dibs.AceGUI.RequestRefresh = originalRequestRefresh

        assert_true(refreshed, tostring(code))
        assert_equal(1, refreshCount)
        assert_true(hasText(captured.labels, string.format(dibs.L.SEASONAL_ROSTER_RULES_UPDATED, 2)))
        assert_true(hasText(captured.viewers, "Updated published rules"))
        if route == "seasonal-roster" then
          assert_equal("Unsaved-Entry", window.seasonalRosterCharacterInput._dibsText)
          assert_equal("102", window.seasonalRosterPrimarySpec)
          assert_equal("105", window.seasonalRosterSecondarySpec)
        end
      end
    end
  end)

  it("does not rebuild unrelated Player pages for a season policy update", function()
    local dibs, _, window = render()
    window:Show()
    window.playerTab = "history"
    local originalRequestRefresh, refreshCount = dibs.AceGUI.RequestRefresh, 0
    dibs.AceGUI.RequestRefresh = function()
      refreshCount = refreshCount + 1
      return true
    end
    local refreshed = dibs.PlayerUI.RefreshPublishedSeasonRules("guild-season", 2)
    dibs.AceGUI.RequestRefresh = originalRequestRefresh
    assert_false(refreshed)
    assert_equal(0, refreshCount)
  end)

  it("uses published guild names and descriptions without changing path identifiers", function()
    local dibs, captured, window = render()
    assert_nil(captured.dropdowns[dibs.L.SEASONAL_ROSTER_CATEGORY])
    local paths = captured.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH]
    assert_equal("Raid Team", paths.values.STANDARD)
    assert_equal("Vanguard", paths.values.CORE_PROGRESSION)
    assert_true(hasText(captured.labels, "Our guild raids on Tuesday."))
    window.seasonalRosterTabs:SelectTab("roster")
    assert_equal("Vanguard", captured.dropdowns[dibs.L.SEASONAL_ROSTER_CATEGORY_FILTER or "Category filter"].values.CORE_RAIDER)
    assert_equal("Vanguard", captured.rows[1][2])
    assert_equal("Approved Vanguard", captured.rows[1][3])
  end)

  it("does not impose an Officer/Core rule or a fixed raid weekday in either locale", function()
    for _, locale in ipairs({ "enUS", "frFR" }) do
      local dibs, captured = render({ locale = locale, catalog = {}, categories = {} })
      assert_false(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_OFFICER_NOT_CORE))
      local core = captured.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH].values.CORE_PROGRESSION
      assert_nil(core:lower():find("thursday", 1, true))
      assert_nil(core:lower():find("jeudi", 1, true))
      assert_true(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_PATH_HELP))
    end
  end)

  it("shows an approved enrollment as approved instead of pending review", function()
    local dibs, captured = render({ enrollment = { enrollmentId = "approved", character = "Tester-Realm",
      revision = 4, status = "ACTIVE", categoryId = "CORE_RAIDER", requestedPath = "CORE_PROGRESSION",
      primarySpec = "balance", roles = { "DAMAGER" } } })
    assert_true(hasText(captured.labels, "Vanguard (" .. dibs.L.SEASONAL_ROSTER_APPROVED .. ")"))
    assert_false(hasText(captured.labels, dibs.L.SEASONAL_ROSTER_PENDING_REVIEW))
    assert_true(hasText(captured.labels, "Our guild progression group."))
  end)

  it("offers only unified raid categories and submits the player's explicit selection", function()
    for _, locale in ipairs({ "enUS", "frFR" }) do
      local dibs, captured, window = render({ locale = locale, categories = { "HEROIC", "MYTHIC" },
        raidDifficulties = { "HEROIC", "MYTHIC" }, catalog = {
          { id = "HEROIC", name = "Heroic", active = true },
          { id = "MYTHIC", name = "Mythic", active = true },
          { id = "RAIDER", name = "Retained historical team", active = false },
        } })
      local choices = captured.dropdowns[dibs.L.SEASONAL_ROSTER_CATEGORY]
      assert_equal("Heroic", choices.values.HEROIC)
      assert_equal("Mythic", choices.values.MYTHIC)
      assert_nil(choices.values.NORMAL)
      assert_nil(choices.values.RAIDER)
      assert_nil(captured.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH].values.CORE_PROGRESSION)
      local submitted
      dibs.SeasonalRoster.UpsertOwnEnrollment = function(seasonId, input, revision)
        submitted = input
        assert_equal("guild-season", seasonId); assert_equal(0, revision)
        return { ok = false, code = "STALE_REVISION" }
      end
      choices.select("MYTHIC")
      chooseSpecialization(dibs, captured, "DAMAGER", "102")
      captured.buttons[dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT]()
      assert_equal("MYTHIC", submitted.categoryId)
      assert_equal("STANDARD", submitted.requestedPath)
      assert_nil(submitted.status)
      assert_nil(submitted.approvedBy)
    end
  end)

  it("does not expose a raid-category change for closed or incompatible published catalogs", function()
    for _, options in ipairs({
      { registrationStatus = "CLOSED", categories = { "NORMAL", "MYTHIC" },
        raidDifficulties = { "NORMAL", "MYTHIC" } },
      { categories = { "NORMAL", "MYTHIC" }, raidDifficulties = { "MYTHIC" } },
    }) do
      local dibs, captured = render(options)
      assert_nil(captured.dropdowns[dibs.L.SEASONAL_ROSTER_CATEGORY])
    end
  end)

  it("retains the reviewed submission contract when a guild uses custom names", function()
    local dibs, captured, window = render()
    local submitted
    dibs.SeasonalRoster.UpsertOwnEnrollment = function(seasonId, input, revision)
      submitted = { seasonId = seasonId, input = input, revision = revision }
      return { ok = false, code = "STALE_REVISION" }
    end
    captured.dropdowns[dibs.L.SEASONAL_ROSTER_REQUESTED_PATH].select("CORE_PROGRESSION")
    chooseSpecialization(dibs, captured, "DAMAGER", "102")
    captured.buttons[dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT]()
    assert_equal("guild-season", submitted.seasonId)
    assert_equal("CORE_PROGRESSION", submitted.input.requestedPath)
    assert_equal("RAIDER", submitted.input.categoryId)
    assert_equal(0, submitted.revision)
    assert_nil(submitted.input.status)
    assert_nil(submitted.input.approvedBy)
  end)
end)

describe("Player progressive setup navigation", function()
  it("shows only safe setup status on fresh installation and refuses direct page access", function()
    local dibs, captured, window = render({ access = {
      firstInstall = true, foundationReady = false, dependencies = {}, routes = {}, preservedHistory = false } })
    local navigation = dibs.PlayerUI.GetNavigation()
    assert_equal(1, #navigation)
    assert_equal("setup-status", navigation[1].value)
    assert_equal("setup-status", window.playerTab)
    assert_true(hasText(captured.labels, dibs.L.PLAYER_SETUP_WAITING or "Your guild setup is not complete yet."))
    assert_nil(captured.buttons[dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT])
    window.SelectTab("my-dibs")
    assert_equal("setup-status", window.playerTab)
    window.playerTab = "requests"
    window:Refresh()
    assert_equal("setup-status", window.playerTab)
  end)

  it("reveals only configured pages and updates an already open navigation tree", function()
    local access = { firstInstall = false, foundationReady = true, dependencies = {}, routes = {} }
    local dibs, _, window = render({ access = access })
    local function visible()
      local result = {}
      for _, entry in ipairs(dibs.PlayerUI.GetNavigation()) do result[entry.value] = true end
      return result
    end
    assert_nil(visible()["my-dibs"])
    assert_nil(visible()["requests"])
    assert_nil(visible()["seasonal-roster"])
    access.dependencies = { seasonConfigured = true, rosterConfigured = true, ranksPublished = true, ledgerReady = true }
    access.routes = { seasonalRoster = true, disputes = true }
    window:Refresh()
    assert_true(visible()["my-dibs"])
    assert_true(visible()["requests"])
    assert_true(visible()["seasonal-roster"])
    window.SelectTab("seasonal-roster")
    assert_equal("seasonal-roster", window.playerTab)
    access.routes.seasonalRoster = false
    window:Refresh()
    assert_equal("my-dibs", window.playerTab)
  end)

  it("preserves safe history and preferences while an existing guild setup needs repair", function()
    local dibs = render({ access = { firstInstall = false, foundationReady = false,
      preservedHistory = true, dependencies = {}, routes = { vault = true } } })
    local visible = {}
    for _, entry in ipairs(dibs.PlayerUI.GetNavigation()) do visible[entry.value] = true end
    assert_true(visible["setup-status"])
    assert_true(visible.history)
    assert_true(visible.vault)
    assert_true(visible.preferences)
    assert_nil(visible["my-dibs"])
    assert_nil(visible.requests)
  end)

  it("opens published roster registrations before any accounting season is activated", function()
    local dibs, captured, window = render({ access = { firstInstall = false, foundationReady = true,
      dependencies = { rosterConfigured = true, seasonConfigured = false, ranksPublished = false, ledgerReady = true },
      routes = { seasonalRoster = true } } })
    assert_equal("seasonal-roster", window.playerTab)
    assert_not_nil(captured.buttons[dibs.L.SEASONAL_ROSTER_SAVE_ENROLLMENT])
    for _, entry in ipairs(dibs.PlayerUI.GetNavigation()) do assert_true(entry.value ~= "my-dibs") end
  end)
end)
