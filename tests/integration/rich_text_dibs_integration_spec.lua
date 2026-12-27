local loader = require("helpers.load_addon")

local function container()
  local value = { frame = _G.CreateFrame("Frame"), children = {} }
  function value:AddChild(child)
    self.children[#self.children + 1] = child
    child.parent = self
  end
  return value
end

describe("LibRichTextEditor Dibs integration", function()
  it("relayouts the plain-text preview after its update button adds content without saving", function()
    local _, dibs = loader.load()
    local parent = container()
    local layouts = 0
    function parent:DoLayout() layouts = layouts + 1 end
    local shell = { window = parent }
    local buttons, fields = {}, {}
    dibs.AceGUI.AddMultilineEditBox = function(_, _, label, callback)
      local field = { label = label, callback = callback }
      function field:SetText(text) self.text = text end
      function field:SetFullWidth() end
      fields[#fields + 1] = field
      return field
    end
    dibs.AceGUI.AddLabel = function() end
    dibs.AceGUI.AddInlineGroup = function()
      return { ReleaseChildren = function() end, DoLayout = function() layouts = layouts + 1 end }
    end
    dibs.AceGUI.AddButton = function(_, _, label, callback) buttons[label] = callback end
    local before = loader.snapshotProductionState(dibs)
    local editor = dibs.AceGUI.AddPlainTextEditor(shell, parent, "Criteria", "Old criteria", nil, 680, 80)
    editor.callback("Updated criteria")
    buttons[dibs.L.UI_TEXT_EDITOR_PREVIEW]()
    assert_equal("Updated criteria", fields[2].text)
    assert_true(layouts > 0)
    assert_true(loader.productionStateEquals(dibs, before))
  end)

  it("uses the AceGUI adapter without writing Dibs state", function()
    local _, dibs = loader.load({ withAce3 = true })
    local shell = { gui = _G.LibStub("AceGUI-3.0"), window = container() }
    local changed
    local before = loader.snapshotProductionState(dibs)

    local editor = dibs.AceGUI.AddRichTextEditor(shell, shell.window,
      dibs.L.SEASONAL_ROSTER_RULES, "Existing rules", function(value) changed = value end, 600, 180, 8000)
    assert_equal(8000, editor.maxCharacters)
    editor.editBox:SetText("Updated **rules**")
    editor.editBox:GetScript("OnTextChanged")(editor.editBox, true)
    assert_equal("Updated **rules**", changed)
    assert_equal("Updated **rules**", editor:GetText())

    local viewer = dibs.AceGUI.AddRichTextViewer(shell, shell.window,
      dibs.L.SEASONAL_ROSTER_DESCRIPTION, "A **portable** description", 600, 100, 500)
    assert_equal(500, viewer.maxCharacters)
    assert_equal("A **portable** description", viewer:GetText())
    assert_true(viewer.html._richTextMarkup:find("portable", 1, true) ~= nil)
    assert_false(viewer.notice._shown)
    assert_true(loader.productionStateEquals(dibs, before))
  end)

  it("binds season draft fields to bounded rich-text editors without saving", function()
    local _, dibs = loader.load()
    local editors, changedCalls = {}, 0
    dibs.AceGUI.AddHeader = function() end
    dibs.AceGUI.AddLabel = function() end
    dibs.AceGUI.AddInlineGroup = function() return {} end
    dibs.AceGUI.AddButton = function() end
    dibs.AceGUI.AddEditBox = function()
      return { SetText = function() end, SetFullWidth = function() end }
    end
    dibs.AceGUI.AddRichTextEditor = function(_, _, label, value, callback, width, height, maxCharacters)
      editors[label] = { value = value, callback = callback, width = width, height = height, limit = maxCharacters }
      return { SetText = function() end, SetFullWidth = function() end }
    end
    dibs.OfficerUI.RenderSeasonDisclosure = function(_, _, _, _, key)
      if key == "rules" or key == "extra" then return {} end
    end
    local state = {
      seasonStep = 3,
      raidRules = "Current raid rules",
      description = "Current season description",
      timeZone = "",
      scheduleRows = {},
      onDraftChanged = function() changedCalls = changedCalls + 1 end,
    }
    local before = loader.snapshotProductionState(dibs)
    dibs.OfficerUI.RenderSeasonForm({}, {}, { Refresh = function() end }, state, nil, true)

    local rules = assert_not_nil(editors[dibs.L.SEASONAL_ROSTER_RULES])
    local description = assert_not_nil(editors[dibs.L.SEASONAL_ROSTER_DESCRIPTION])
    assert_equal("Current raid rules", rules.value)
    assert_equal(8000, rules.limit)
    assert_equal("Current season description", description.value)
    assert_equal(500, description.limit)
    rules.callback("Updated raid rules")
    description.callback("Updated season description")
    assert_equal("Updated raid rules", state.raidRules)
    assert_equal("Updated season description", state.description)
    assert_equal(2, changedCalls)
    assert_true(loader.productionStateEquals(dibs, before))
  end)

  it("renders preserved season descriptions and rules through the safe viewer adapter", function()
    local _, dibs = loader.load()
    local viewers = {}
    dibs.SeasonalRoster.GetPreservedHistory = function()
      return { seasons = { {
        seasonId = "history-season",
        name = "Archived season",
        revision = 2,
        description = "Archived **description**",
        raidRules = "Archived *rules*",
        promotionPolicy = "",
        revisionHistory = {},
      } } }
    end
    dibs.AceGUI.AddHeader = function() end
    dibs.AceGUI.AddLabel = function() end
    dibs.AceGUI.AddDropdown = function() return {} end
    dibs.AceGUI.SetValue = function() end
    dibs.AceGUI.AddRichTextViewer = function(_, _, label, text, _, _, maxCharacters)
      viewers[label] = { text = text, maxCharacters = maxCharacters }
    end
    dibs.AceGUI.AddTable = function() end
    dibs.AceGUI.AddInlineGroup = function() return {} end
    dibs.AceGUI.AddPaginationFooter = function() return { UpdateState = function() end } end

    dibs.OfficerUI.RenderPreservedSeasonHistory({}, {}, { Refresh = function() end })
    local description = assert_not_nil(viewers[dibs.L.SEASONAL_ROSTER_DESCRIPTION])
    local rules = assert_not_nil(viewers[dibs.L.SEASONAL_ROSTER_RULES])
    assert_equal("Archived **description**", description.text)
    assert_equal(500, description.maxCharacters)
    assert_equal("Archived *rules*", rules.text)
    assert_equal(8000, rules.maxCharacters)
  end)
end)
