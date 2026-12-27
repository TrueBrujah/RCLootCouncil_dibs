local loader = require("helpers.load_addon")

describe("Ledger seasonal activation identity resolution", function()
  it("resolves member keys to the activation main and reuses the index", function()
    local _, dibs = loader.load({ wow = { guildLeader = true,
      guildMembers = { "Main-Realm", "Alt-Realm" } } })
    local db = dibs.GetDB()
    local identities = {
      ["identity:s-ident:person1"] = { mainCharacterKey = "main-realm",
        memberKeys = { "main-realm", "alt-realm" } },
    }
    db.seasonalRoster.seasons["s-ident"] = { activationAdopted = true, activationIdentities = identities }
    db.ledger.playerStates["s-ident"] = {
      ["main-realm"] = { allocation = 4, balance = 4, transactions = {} },
    }

    local originalPairs = pairs
    local scans = 0
    pairs = function(target)
      if target == identities then scans = scans + 1 end
      return originalPairs(target)
    end
    local ok, mainBalance, altBalance, repeatBalance = pcall(function()
      return dibs.Ledger.GetBalance("Main-Realm", "s-ident"),
        dibs.Ledger.GetBalance("Alt-Realm", "s-ident"),
        dibs.Ledger.GetBalance("Alt-Realm", "s-ident")
    end)
    pairs = originalPairs

    assert_true(ok, tostring(mainBalance))
    assert_equal(4, mainBalance)
    assert_equal(4, altBalance, "the alt must resolve to the activation main accounting owner")
    assert_equal(4, repeatBalance)
    assert_equal(1, scans, "the identity index must be built once and reused")
  end)

  it("observes identities adopted after the first indexed read", function()
    local _, dibs = loader.load({ wow = { guildLeader = true,
      guildMembers = { "Main-Realm", "Alt-Realm", "Second-Realm" } } })
    local db = dibs.GetDB()
    db.seasonalRoster.seasons["s-ident"] = {
      activationAdopted = true,
      activationIdentities = {
        ["identity:s-ident:person1"] = { mainCharacterKey = "main-realm",
          memberKeys = { "main-realm", "alt-realm" } },
      },
    }
    db.ledger.playerStates["s-ident"] = {
      ["main-realm"] = { allocation = 4, balance = 4, transactions = {} },
      ["second-realm"] = { allocation = 7, balance = 7, transactions = {} },
    }
    assert_equal(4, dibs.Ledger.GetBalance("Alt-Realm", "s-ident"))

    -- Roster writes persist through staged copies: every adopted change yields
    -- a new activationIdentities table rather than mutating the previous one.
    local season = db.seasonalRoster.seasons["s-ident"]
    season.activationIdentities = {
      ["identity:s-ident:person1"] = { mainCharacterKey = "second-realm",
        memberKeys = { "second-realm", "alt-realm" } },
    }

    assert_equal(7, dibs.Ledger.GetBalance("Alt-Realm", "s-ident"),
      "a superseded identity index must not freeze the previous owner")
  end)

  it("leaves seasons without adopted activation untouched", function()
    local _, dibs = loader.load({ wow = { guildLeader = true,
      guildMembers = { "Main-Realm", "Alt-Realm" } } })
    local db = dibs.GetDB()
    db.seasonalRoster.seasons["s-plain"] = {
      activationIdentities = {
        ["identity:s-plain:person1"] = { mainCharacterKey = "main-realm",
          memberKeys = { "main-realm", "alt-realm" } },
      },
    }
    db.ledger.playerStates["s-plain"] = {
      ["main-realm"] = { allocation = 4, balance = 4, transactions = {} },
    }
    assert_equal(0, dibs.Ledger.GetBalance("Alt-Realm", "s-plain"),
      "a season without adopted activation must not rewrite accounting owners")
  end)
end)
