/*
 * Concept D · shared SYNTHETIC fixture  (window.DDATA)
 * Source of truth: ../../../mockups/_shared/sample-data.md  — no real player, guild, item or SavedVariables data.
 *
 * Conventions (read before extending)
 *  - Plain JS objects, no behaviour except tiny lookup helpers at the bottom. State that changes during a demo
 *    (balance, `resolved`) is mutated in place by d.js; reload the page to reset.
 *  - Players are keyed by `short` (e.g. "Seraphine"), which is also the id used in URL hashes (`#sel=Seraphine`).
 *  - Ids: tickets R-1042 · awards RC-0431 · pre-Dibs PD-01…PD-06 · checks chk-… · status subjects are handled in d.js.
 *  - `severity` of a check: 'blocking' | 'warning' | 'info' | 'ok'.  `domain`: 'system' | 'sync' | 'readiness'.
 *    Readiness counts "passed" = ok + info (4 of 6 in the fixture).
 *  - Values marked [filler] are not in sample-data.md; they only complete a fixture so every screen has plausible content.
 *    Raw codes (RECONCILIATION_UNAVAILABLE, SYNC_READY, RC_MASTER_LOOTER_UNVERIFIABLE) come from sample-data.md.
 *  - Scenario: Tuesday 19:20, pull in 40 min, addon 0.8.10. Viewer = Maelor-Stormrage (Officer, not GM).
 *  - Add new fixture blocks under a new top-level key; do not rename existing keys (other pages rely on them).
 */
(function (root) {
  'use strict';

  var X = {};

  /* ------------------------------------------------------------------ context */
  X.context = {
    guild: 'Example Guild', realm: 'Stormrage', addon: '0.8.10',
    season: 'Season 1', seasonState: 'Active',
    ledger: 'Primary', ledgerState: 'Active',
    otherLedger: { name: 'Alt Raid', state: 'Proposed' },
    date: '2026-11-02', now: '19:20', pullInMin: 40,
    activeEncounter: 2,                               // used only by the "In raid" situation
    raid: { members: 20, instance: 'Sample Raid', kind: 'Raid group' },
    rc: { loaded: true, state: 'Degraded', code: 'RC_MASTER_LOOTER_UNVERIFIABLE' },
    requestMode: 'Wild Open'
  };

  /* Prototype-only viewer switch. The product derives the role from Permissions.Evaluate. */
  X.viewers = {
    officer: { name: 'Maelor-Stormrage', short: 'Maelor', rank: 'Officer', role: 'officer', roleLabel: 'Officer' },
    gm: { name: 'Thalric-Stormrage', short: 'Thalric', rank: 'Guild Master', role: 'gm', roleLabel: 'Guild Master' }
  };

  X.season = { players: 33, needReconciliation: 27, addedDibs: 34 };

  /* ------------------------------------------------------------------ four status domains (spec §6)
     Static facts only; the live state of each domain (kind/word/value) is computed by D.Status.summary(). */
  X.statusDomains = {
    system: {
      id: 'system', label: 'System', scope: 'SavedVariables', question: 'Is my data intact and saved?',
      source: 'Dibs.GetPersistenceStatus', lastChecked: '19:20',
      tech: [['persistence', 'VALID'], ['readOnly', 'false'], ['source', 'Dibs.GetPersistenceStatus (read-only)']]
    },
    sync: {
      id: 'sync', label: 'Sync', scope: 'Guild sync', question: 'Is guild sync up to date?',
      source: 'Sync.GetStatusSummary', lastChecked: '19:20', online: 4, total: 33,
      tech: [['state', 'SYNC_READY'], ['protocol', 'LEGACY_LOCAL'], ['policy', 'Not adopted'],
             ['catalogRevision', '0'], ['pendingAwardProposals', '2'], ['source', 'Sync.GetStatusSummary']]
    },
    readiness: {
      id: 'readiness', label: 'Readiness', scope: 'This raid', question: 'Am I ready for the raid?',
      source: 'Readiness.Evaluate', lastChecked: '19:20',
      tech: [['source', 'Readiness.Evaluate'], ['context.inRaid', 'false'], ['checks', '6']]
    },
    needs: {
      id: 'needs', label: 'Needs you', scope: 'Decisions', question: 'What is waiting for me?',
      source: 'Aggregate (Readiness blocking + Pre-Dibs + awards + tickets)', lastChecked: '19:20',
      tech: [['source', 'Dibs UI aggregate'], ['counts', 'blocking + preDibs + awards + tickets']]
    }
  };

  /* ------------------------------------------------------------------ readiness / system / sync checks */
  X.checks = [
    { id: 'chk-data', domain: 'system', severity: 'ok', title: 'Data valid',
      cause: 'SavedVariables loaded and writable.', impact: '', next: '', who: 'Any officer',
      code: 'VALID', source: 'Dibs.GetPersistenceStatus', lastChecked: '19:20' },
    { id: 'chk-sync', domain: 'sync', severity: 'ok', title: 'Guild sync ready',
      cause: '4 of 33 members with the addon are online and synchronized.', impact: '', next: '', who: 'Any officer',
      code: 'SYNC_READY', source: 'Sync.GetStatusSummary', lastChecked: '19:20' },

    { id: 'chk-season', domain: 'readiness', severity: 'ok', title: 'Season active',
      cause: 'Season 1 is active.', impact: '', next: '', who: 'Guild Master',
      code: 'SEASON_ACTIVE', source: 'Readiness.Evaluate', lastChecked: '19:20' },
    { id: 'chk-ledger', domain: 'readiness', severity: 'ok', title: 'Ledger present',
      cause: 'Ledger "Primary" is active for Season 1.', impact: '', next: '', who: 'Guild Master',
      code: 'LEDGER_PRESENT', source: 'Readiness.Evaluate', lastChecked: '19:20' },
    { id: 'chk-raid', domain: 'readiness', severity: 'ok', title: 'Raid group formed',
      cause: 'You are in a raid group of 20 members.', impact: '', next: '', who: 'Any officer',
      code: 'RAID_GROUP', source: 'Readiness.Evaluate', lastChecked: '19:20' },

    { id: 'chk-rank-rules', domain: 'readiness', severity: 'blocking',
      title: 'Rank Rules not published', queueMeta: 'Reconcile unavailable',
      cause: 'Rank Rules are a local draft; nothing is published to SEASON_CATALOG (revision 0).',
      impact: '“Reconcile all” is unavailable, so 27 players cannot receive their automatic Dibs.',
      next: 'The Guild Master must publish the Rank Rules before the pull.',
      who: 'Guild Master', code: 'RECONCILIATION_UNAVAILABLE', source: 'Readiness.Evaluate', lastChecked: '19:20',
      link: { label: 'Open Rank Rules', href: 'rules.html#lens=ranks' },
      fix: { label: 'Publish Rank Rules', gmOnly: true, confirm: 'Publish Rank Rules',
             note: 'Guild Master action · publishes the Rank Rules draft to SEASON_CATALOG for every officer.',
             result: 'Rank Rules published to SEASON_CATALOG (revision 1).' } },
    { id: 'chk-loot-rules', domain: 'readiness', severity: 'warning',
      title: 'Guild Loot Rules not adopted', queueMeta: 'Policy not adopted',
      cause: 'The loot policy is “Not adopted”; local defaults apply.',
      impact: 'Eligibility advice can differ between officers until the rules are adopted.',
      next: 'The Guild Master can adopt the Guild Loot Rules. You can raid without it.',
      who: 'Guild Master', code: 'LOOT_RULES_NOT_ADOPTED', source: 'Readiness.Evaluate', lastChecked: '19:20',
      link: { label: 'Open Loot Rules', href: 'rules.html#lens=loot' },
      fix: { label: 'Adopt Loot Rules', gmOnly: true, confirm: 'Adopt Loot Rules',
             note: 'Guild Master action · adopts the Guild Loot Rules for the guild.',
             result: 'Guild Loot Rules adopted.' } },
    { id: 'chk-rc-ml', domain: 'readiness', severity: 'info',
      title: 'RC Master Looter cannot be verified', queueMeta: 'Live awards unverified',
      cause: 'RCLootCouncil is loaded but its Master Looter could not be confirmed.',
      impact: 'Live awards cannot be validated; they stay proposals until an officer confirms them.',
      next: 'Nothing to do. Check the Master Looter in RCLootCouncil if you expect live awards.',
      who: 'Any officer', code: 'RC_MASTER_LOOTER_UNVERIFIABLE', source: 'Readiness.Evaluate', lastChecked: '19:20' }
  ];

  /* ------------------------------------------------------------------ ranks and draft (Rules) */
  X.ranks = [
    { index: 0, name: 'Guild Master', enabled: true,  startingDibs: 1, changed: false },
    { index: 1, name: 'Master',       enabled: true,  startingDibs: 1, changed: false },
    { index: 2, name: 'Officer',      enabled: true,  startingDibs: 1, changed: false },
    { index: 3, name: 'Veteran',      enabled: true,  startingDibs: 2, changed: true, was: { startingDibs: 1 } },
    { index: 4, name: 'Member',       enabled: true,  startingDibs: 1, changed: false },
    { index: 5, name: 'Initiate',     enabled: false, startingDibs: 0, changed: true, was: { enabled: true } },
    { index: 6, name: 'Trial',        enabled: false, startingDibs: 0, changed: false }
  ];
  X.rankDraft = {
    state: 'Local draft', publishedRevision: 0, publishTarget: 'SEASON_CATALOG', canPublish: 'Guild Master',
    changes: [
      { rank: 'Veteran', field: 'Starting Dibs', from: '1', to: '2' },
      { rank: 'Initiate', field: 'Enabled', from: 'Yes', to: 'No' }
    ],
    validation: [
      { severity: 'warning', text: 'Veteran starting Dibs 2 exceeds Officer 1 — rank order warning (not blocking).' },
      { severity: 'info', text: 'Rules are a local draft; the Guild Master must publish to SEASON_CATALOG.' }
    ]
  };

  /* ------------------------------------------------------------------ players (14 shown of 33) */
  X.playersTotal = 33;
  function P(name, rank, ri, bal, gr, used, exp, asg, status) {
    var i = name.indexOf('-');
    return { name: name, short: name.slice(0, i), realm: name.slice(i + 1), rank: rank, rankIndex: ri,
             balance: bal, granted: gr, used: used, expected: exp, assigned: asg, status: status };
  }
  X.players = [
    P('Aldwyn-Stormrage', 'Officer', 2, 2, 3, 1, 1, 0, 'Needs action'),
    P('Brisa-Stormrage', 'Veteran', 3, 1, 2, 1, 2, 0, 'Needs action'),
    P('Caldrith-Stormrage', 'Member', 4, 1, 1, 0, 1, 1, 'Aligned'),
    P('Dunmar-Stormrage', 'Veteran', 3, 0, 2, 2, 2, 0, 'Needs action'),
    P('Eowyne-Stormrage', 'Master', 1, 3, 4, 1, 1, 0, 'Needs action'),
    P('Fenwick-Stormrage', 'Member', 4, 1, 1, 0, 1, 1, 'Aligned'),
    P("Garnet-Zul'jin", 'Member', 4, 1, 1, 0, 1, 0, 'Needs action'),
    P('Hallowe-Stormrage', 'Officer', 2, 2, 2, 0, 1, 0, 'Needs action'),
    P('Ivar-Stormrage', 'Initiate', 5, 0, 0, 0, 0, 0, 'Rank disabled'),
    P('Jorun-Stormrage', 'Veteran', 3, 2, 3, 1, 2, 0, 'Needs action'),
    P('Kestrel-Stormrage', 'Member', 4, 1, 1, 0, 1, 0, 'Needs action'),
    P('Lyssa-Stormrage', 'Veteran', 3, 1, 2, 1, 2, 0, 'Needs action'),
    P('Maelor-Stormrage', 'Officer', 2, 2, 3, 1, 1, 0, 'Needs action'),
    P('Seraphine-Stormrage', 'Veteran', 3, 2, 3, 1, 2, 0, 'Needs action')
  ];

  /* Ledger (append-only), newest first. Seraphine's four events are verbatim from sample-data.md. */
  X.ledger = {
    Seraphine: [
      { when: '11-02 19:05', text: 'Season grant +1 · Rank allocation' },
      { when: '11-02 18:40', text: 'Pre-Dib confirmed · Radiant Vanguard Helm (Heroic) · reserved' },
      { when: '10-31 22:12', text: 'Dib used −1 · Gloaming Edge (Heroic) · RC award RC-0412' },
      { when: '10-29 21:03', text: 'Season grant +2 · Rank allocation' }
    ]
  };

  /* ------------------------------------------------------------------ requests (tickets) */
  X.tickets = [
    { id: 'R-1042', player: 'Dunmar', category: 'Wrong item recorded', status: 'Need information', age: '2 h',
      opened: '11-02 17:20', updated: '11-02 18:35',
      events: [ { when: '11-02 18:35', text: 'Officer asked Dunmar for details' },
                { when: '11-02 17:20', text: 'Ticket opened by Dunmar' } ] },          // [filler] events
    { id: 'R-1041', player: 'Garnet', category: 'Missing award', status: 'Open', age: '5 h',
      opened: '11-02 14:20', updated: '11-02 14:20',
      events: [ { when: '11-02 14:20', text: 'Ticket opened by Garnet' } ] },
    { id: 'R-1039', player: 'Kestrel', category: 'Balance question', status: 'Under review', age: '1 d',
      opened: '11-01 19:10', updated: '11-02 09:05',
      events: [ { when: '11-02 09:05', text: 'Review started by an officer' },
                { when: '11-01 19:10', text: 'Ticket opened by Kestrel' } ] }
  ];

  /* ------------------------------------------------------------------ pre-Dibs (by encounter) */
  X.encounters = [
    { enc: 1, item: 'Radiant Vanguard Helm', diff: 'Heroic', pre: 3, status: 'Confirmed' },
    { enc: 1, item: 'Gloaming Edge', diff: 'Heroic', pre: 1, status: 'Pending' },
    { enc: 2, item: "Voidcaller's Vestments", diff: 'Heroic', pre: 2, status: 'Pending' },
    { enc: 3, item: 'Seal of the Lantern-Warden', diff: 'Mythic', pre: 0, status: '—' }
  ];
  X.encounterNames = { 1: 'Encounter 1', 2: 'Encounter 2', 3: 'Encounter 3' };

  /* Seraphine/Brisa/Jorun are verbatim; Aldwyn, Kestrel and Lyssa [filler] complete the "5 pending" and the per-item counts
     (Helm 3 = Seraphine confirmed + 2 pending; Gloaming Edge 1; Voidcaller's Vestments 2). */
  X.predibs = [
    { id: 'PD-01', player: 'Seraphine', enc: 1, item: 'Radiant Vanguard Helm', diff: 'Heroic', at: '11-02 18:40', age: '40 min', status: 'Confirmed', sync: 'Delivered' },
    { id: 'PD-02', player: 'Aldwyn', enc: 1, item: 'Radiant Vanguard Helm', diff: 'Heroic', at: '11-02 18:31', age: '49 min', status: 'Pending', sync: 'Delivered' },
    { id: 'PD-03', player: 'Kestrel', enc: 1, item: 'Radiant Vanguard Helm', diff: 'Heroic', at: '11-02 18:05', age: '1 h 15', status: 'Pending', sync: 'Delivered' },
    { id: 'PD-04', player: 'Brisa', enc: 1, item: 'Gloaming Edge', diff: 'Heroic', at: '11-02 18:22', age: '58 min', status: 'Pending', sync: 'Delivered' },
    { id: 'PD-05', player: 'Jorun', enc: 2, item: "Voidcaller's Vestments", diff: 'Heroic', at: '11-02 17:55', age: '1 h 25', status: 'Pending', sync: 'Queued' },
    { id: 'PD-06', player: 'Lyssa', enc: 2, item: "Voidcaller's Vestments", diff: 'Heroic', at: '11-02 17:48', age: '1 h 32', status: 'Pending', sync: 'Delivered' }
  ];

  /* ------------------------------------------------------------------ pending awards (proposals to confirm) */
  X.awards = [
    { id: 'RC-0431', player: 'Hallowe', item: 'Gloaming Edge', diff: 'Heroic', by: 'Maelor', at: '11-02 18:45', age: '35 min', status: 'Pending' },
    { id: 'RC-0432', player: 'Eowyne', item: "Voidcaller's Vestments", diff: 'Heroic', by: 'Maelor', at: '11-02 19:02', age: '18 min', status: 'Pending' }
  ];

  /* Vault review (1 pending). [filler] — sample-data.md gives only the count. */
  X.vault = [ { id: 'VR-01', player: 'Caldrith', item: 'Gloaming Edge', diff: 'Heroic', status: 'Pending review', age: '3 h' } ];

  /* ------------------------------------------------------------------ rules (loot, eligibility, settings) */
  X.lootFamilies = [
    { name: 'Armor Tokens', code: 'TOKEN_SET' }, { name: 'Curio tokens', code: 'TOKEN' }, { name: 'Mounts', code: 'MOUNTS' },
    { name: 'Pets', code: 'PETS' }, { name: 'Recipes', code: 'RECIPE' }, { name: 'Decor', code: 'DECOR' },
    { name: 'Cosmetic', code: 'COSMETIC' }, { name: 'Other', code: 'OTHER' }
  ];
  X.lootTemplates = ['Standard', 'Tokens only'];
  X.lootOptions = ['Draft RC', 'Draft Adventure Guide', 'Button template'];
  X.lootSummary = { families: 8, customized: 3, adopted: false };            // "Loot rules · 8 families · 3 customized · Not adopted"
  X.eligibility = [
    { category: 'Curio', advice: 'Allowed' }, { category: 'Tier Set', advice: 'Allowed' }, { category: 'Token', advice: 'Allowed' },
    { category: 'Mount', advice: 'Blocked' }, { category: 'Pet', advice: 'Blocked' },
    { category: 'Cosmetic', advice: 'Blocked' }, { category: 'Catalyst', advice: 'Blocked' }
  ];
  X.announcements = {
    publicEnabled: true, publicChannel: 'Guild', officerEnabled: true, officerChannel: 'Officer',
    raidReminder: '[Dibs] Review your eligible Pre-Dibs before the encounter. [%date %time]'
  };
  X.preDibSettings = { requestMode: 'Wild Open', modes: ['WILD_OPEN', 'ENCOUNTER'], allowPublic: true };
  X.settings = {
    language: 'Auto (WoW client)', defaultAllocation: 1, highestOfficerRank: 2, installationMode: 'Automatic',
    syncIntervalMin: 5, showRaidEntryPrompt: false
  };

  /* ------------------------------------------------------------------ sync */
  X.sync = {
    transport: 'SYNC_READY', protocol: 'LEGACY_LOCAL', policy: 'Not adopted', catalogRevision: 0, pendingAwardProposals: 2,
    online: 4, offline: 29, total: 33
  };

  /* ------------------------------------------------------------------ lookups */
  X.player = function (key) {
    key = String(key || '').toLowerCase();
    for (var i = 0; i < X.players.length; i++) {
      if (X.players[i].short.toLowerCase() === key || X.players[i].name.toLowerCase() === key) return X.players[i];
    }
    return null;
  };
  X.byId = function (list, id) {
    for (var i = 0; i < X[list].length; i++) if (X[list][i].id === id) return X[list][i];
    return null;
  };
  /* Ledger for any player: Seraphine's real events, otherwise [filler] derived from granted/used. */
  X.ledgerFor = function (short) {
    if (X.ledger[short]) return X.ledger[short];
    var p = X.player(short), out = [];
    if (!p) return out;
    if (p.used > 0) out.push({ when: '10-31 22:10', text: 'Dib used −' + p.used + ' · RC award' });
    if (p.granted > 0) out.push({ when: '10-29 21:03', text: 'Season grant +' + p.granted + ' · Rank allocation' });
    return out;
  };

  root.DDATA = X;
})(window);
