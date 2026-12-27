/*
 * Concept D · Players (DIBS Administration) — page behaviour. Prototype only; relies on data.js + d.js (not modified).
 * Lenses: Roster · Reconcile (full), History · Stats (one-line placeholder). Lens changes columns/primary action only;
 * selection and panel are shared. Overrides the built-in `player` subject (adds Pre-Dib / Ticket mini-rows that push,
 * Correct balance…, View history, Copy Name-Realm) and registers a `history` subject pushed from the player.
 */
(function () {
  'use strict';
  var DATA = window.DDATA, el = D.el, $ = D.$, $$ = D.$$;
  var OPEN = { 'Open': 1, 'Under review': 1, 'Need information': 1 };
  var PAGE_SIZE = 14, PAGES = Math.ceil(DATA.playersTotal / PAGE_SIZE);
  var LENSES = { roster: 1, reconcile: 1, history: 1, stats: 1 };
  var S = { lens: 'roster', group: 'none', filter: null, q: '', msg: '', ready: false };

  var win = document.getElementById('win');
  var list = document.getElementById('list');
  var qInput = document.getElementById('q');

  if (/demo=aligned/.test(location.hash)) {
    DATA.players.forEach(function (p) { if (p.status === 'Needs action') { p.assigned = p.expected; p.status = 'Aligned'; } });
  }

  D.on('hash', function (h) {
    if (LENSES[h.lens]) S.lens = h.lens;
    if (h.group === 'rank' || h.group === 'none') S.group = h.group;
    if ('filter' in h) S.filter = h.filter || null;
    if ('q' in h) { S.q = h.q; qInput.value = h.q; }
    if (S.ready) draw();
  });

  /* The built-in subject has no mini-rows, so the Needs link is added after each panel render (see decoratePanel). */
  var baseRefresh = D.Panel.refresh;
  D.Panel.refresh = function (keep) { baseRefresh.call(D.Panel, keep); decoratePanel(); };

  D.init({
    page: 'players',
    primary: { label: 'Grant Dib…', run: footPrimary },
    extras: [{
      label: 'List state', value: D.params.state || 'normal',
      options: [{ id: 'normal', label: 'Normal' }, { id: 'loading', label: 'Loading' }, { id: 'empty', label: 'Empty' }, { id: 'error', label: 'Error' }],
      onChange: function (v) { D.params.state = v === 'normal' ? null : v; location.href = D.search() + location.hash; }
    }]
  });
  if (D.params.state) { if (D.Panel.state() !== 'hidden') D.Panel.hide(); }
  else if (D.hash.sel === undefined) D.Panel.select('Seraphine', { keepMode: true });

  /* ───────── data helpers ───────── */
  function stateOf(p) {
    return p.status === 'Aligned' ? { kind: 'ok', word: 'Aligned' } : p.status === 'Rank disabled' ? { kind: 'na', word: 'Rank disabled' } : { kind: 'warn', word: 'Needs action' };
  }
  function predibsOf(p) {
    var l = DATA.predibs.filter(function (x) { return x.player === p.short; });
    return l.filter(function (x) { return x.status === 'Pending'; }).concat(l.filter(function (x) { return x.status !== 'Pending'; }));
  }
  function pendingPD(p) { return predibsOf(p).filter(function (x) { return x.status === 'Pending'; }); }
  function openTickets(p) { return DATA.tickets.filter(function (t) { return t.player === p.short && OPEN[t.status]; }); }
  function pdState(x) { return x.status === 'Pending' ? { kind: 'pend', word: 'Pending' } : x.status === 'Confirmed' ? { kind: 'ok', word: 'Confirmed' } : { kind: 'na', word: 'Rejected' }; }
  var TK_WORD = { 'Need information': 'Need info', 'Open': 'Open', 'Under review': 'In review' };
  function nameRealm(p) { return p.name; }
  function note(p, text) { D.Log.add('player:' + p.short, text); D.emit('data'); }

  /* ───────── filters ───────── */
  function chipDefs() {
    if (S.lens === 'reconcile') return [
      { id: 'needs', label: 'Needs action', test: function (p) { return p.status === 'Needs action'; } },
      { id: 'aligned', label: 'Aligned', test: function (p) { return p.status === 'Aligned'; } },
      { id: 'disabled', label: 'Rank disabled', test: function (p) { return p.status === 'Rank disabled'; } }
    ];
    return [
      { id: 'needs', label: 'Needs action', test: function (p) { return p.status === 'Needs action'; } },
      { id: 'pd', label: 'Pending Pre-Dib', test: function (p) { return pendingPD(p).length > 0; } },
      { id: 'tk', label: 'Open ticket', test: function (p) { return openTickets(p).length > 0; } }
    ];
  }
  function activeChip() { return chipDefs().filter(function (c) { return c.id === S.filter; })[0] || null; }
  function visiblePlayers() {
    var q = S.q.trim().toLowerCase(), chip = activeChip();
    return DATA.players.filter(function (p) {
      if (chip && !chip.test(p)) return false;
      return !q || (p.name + ' ' + p.rank).toLowerCase().indexOf(q) >= 0;
    });
  }

  /* ───────── list ───────── */
  function playerCell(p) {
    var realm = p.realm === DATA.context.realm ? null : el('span', { class: 'realm', text: '-' + p.realm });
    return [el('span', { class: 'who', text: p.short }), realm];
  }
  function waitCell(p) {
    var w = [];
    if (pendingPD(p).length) w.push('Pre-Dib');
    if (openTickets(p).length) w.push('Ticket');
    return w.length ? w.join(' · ') : '—';
  }
  function pdCell(p) {
    var x = predibsOf(p)[0];
    return x ? D.state(pdState(x)) : '—';
  }
  function tkCell(p) {
    var t = openTickets(p)[0];
    return t ? D.state({ kind: 'pend', word: TK_WORD[t.status] }) : '—';
  }
  function rosterColumns(grouped) {
    var comf = D.tier === 'comfortable', wide = comf || D.Panel.state() === 'hidden';
    var cols = [{ key: 'state', label: 'State', w: '104px' }, { key: 'player', label: 'Player', w: 'minmax(0,1fr)', cls: 'c-player' }];
    if (!grouped) cols.push({ key: 'rank', label: 'Rank', w: '72px' });
    cols.push({ key: 'balance', label: 'Balance', w: '56px', align: 'right', cls: 'c-balance' });
    if (wide) cols.push({ key: 'granted', label: 'Granted', w: '56px', align: 'right' }, { key: 'used', label: 'Used', w: '40px', align: 'right' });
    if (comf) cols.push({ key: 'pd', label: 'Pre-Dib', w: '96px' }, { key: 'tk', label: 'Ticket', w: '88px' });
    else cols.push({ key: 'wait', label: 'Pending', w: '112px' });
    return cols;
  }
  function rosterRow(p) {
    return {
      key: 'player:' + p.short, subject: { type: 'player', id: p.short }, state: stateOf(p), short: p.short,
      cells: { player: playerCell(p), rank: p.rank, balance: String(p.balance), granted: String(p.granted), used: String(p.used), pd: pdCell(p), tk: tkCell(p), wait: waitCell(p) }
    };
  }
  var STATE_ORDER = { 'Needs action': 0, 'Aligned': 1, 'Rank disabled': 2 };
  function reconcileRow(p) {
    var d = p.expected - p.assigned;
    return {
      key: 'player:' + p.short, subject: { type: 'player', id: p.short }, state: stateOf(p), short: p.short,
      cells: { player: playerCell(p), rank: p.rank, expected: String(p.expected), assigned: String(p.assigned), diff: d > 0 ? '+' + d : '0' }
    };
  }
  function groups(rows) {
    var by = {}, order = [];
    rows.forEach(function (r) {
      var p = DATA.player(r.short);
      if (!by[p.rank]) { by[p.rank] = { idx: p.rankIndex, rows: [], needs: 0 }; order.push(p.rank); }
      by[p.rank].rows.push(r);
      if (p.status === 'Needs action') by[p.rank].needs++;
    });
    order.sort(function (a, b) { return by[a].idx - by[b].idx; });
    return order.map(function (rk) {
      var g = by[rk], disabled = !DATA.ranks.filter(function (x) { return x.name === rk; })[0].enabled;
      return { id: 'rank-' + rk, title: rk, count: g.rows.length, rows: g.rows, level: 1, note: disabled ? 'rank disabled' : g.needs ? g.needs + ' need action' : 'all aligned' };
    });
  }

  function emptyFor() {
    var chip = activeChip(), q = S.q.trim();
    var ctx = DATA.playersTotal + ' players this season · ' + DATA.players.length + ' on this page.';
    if (chip && chip.id === 'needs' && !q && !DATA.players.some(chip.test)) {
      return { title: 'Nothing to do', context: 'No player needs action. All ' + DATA.players.length + ' on this page are aligned or rank-disabled. ' + DATA.playersTotal + ' players this season.', action: { label: 'Show all players', run: clearFilters } };
    }
    var why = q ? 'No players match “' + q + '”' + (chip ? ' with ' + chip.label : '') : 'No players with ' + (chip ? chip.label.toLowerCase() : 'this filter');
    return { title: why, context: ctx, action: { label: q ? 'Clear search' : 'Clear filter', run: clearFilters } };
  }
  function clearFilters() { S.q = ''; S.filter = null; qInput.value = ''; draw(); }

  function drawList() {
    var grouped = S.lens === 'roster' && S.group === 'rank';
    list.classList.remove('list');
    if (S.lens === 'history' || S.lens === 'stats') {
      D.clear(list);
      list.appendChild(el('div', { class: 'ph' }, [el('span', { class: 'st st-na' }, [el('span', { class: 'g', 'aria-hidden': 'true', text: '○' }), el('span', { class: 'w', text: S.lens === 'history' ? 'History' : 'Stats' })]),
        ' is not designed in this exploration. A player’s events stay in the panel: select a player, then View history.']));
      return;
    }
    var players = visiblePlayers();
    var rows = players.map(S.lens === 'reconcile' ? reconcileRow : rosterRow);
    if (S.lens === 'reconcile') rows.sort(function (a, b) { return STATE_ORDER[DATA.player(a.short).status] - STATE_ORDER[DATA.player(b.short).status]; });
    var spec = {
      noun: 'guild roster', loadingContext: 'WoW sends it after login. Nothing is lost.',
      empty: { title: 'No players in this ledger yet', context: 'Season 1 · Primary has 0 of ' + DATA.playersTotal + ' guild members. Players are added when the roster is read after login.', action: { label: 'Open Seasons ›', run: function () { D.go('rules.html', 'lens=seasons'); } } },
      selected: D.Panel.rootKey(),
      onSelect: function (r) { S.msg = ''; D.Panel.select(r.subject); },
      onContext: rowMenu
    };
    if (D.params.state === 'error') {
      spec.state = 'empty';
      spec.empty = { kind: 'block', title: 'Guild roster could not be read', context: 'The roster source reported an error. Your Dibs data is unchanged.', action: { label: 'Try again', run: function () { D.params.state = null; draw(); } } };
    } else if (!D.params.state && !rows.length) {
      spec.state = 'empty'; spec.empty = emptyFor();
    }
    if (S.lens === 'reconcile') {
      spec.columns = [
        { key: 'player', label: 'Player', w: 'minmax(0,1fr)', cls: 'c-player' }, { key: 'rank', label: 'Rank', w: '72px' },
        { key: 'expected', label: 'Expected', w: '64px', align: 'right' }, { key: 'assigned', label: 'Assigned', w: '64px', align: 'right' },
        { key: 'diff', label: 'Difference', w: '72px', align: 'right', cls: 'c-diff' }, { key: 'state', label: 'State', w: '112px' }
      ];
      spec.rows = rows;
    } else {
      spec.columns = rosterColumns(grouped);
      if (grouped) spec.groups = groups(rows); else spec.rows = rows;
    }
    D.List.render(list, spec);
  }

  function rowMenu(r, e) {
    var p = DATA.player(r.short), pd = predibsOf(p);
    D.Menu.open(e.clientX, e.clientY, [
      { label: 'View Dibs', run: function () { D.Panel.select(r.subject); } },
      { label: 'View Pre-Dibs', disabled: pd.length ? null : 'No Pre-Dibs for ' + p.short, run: function () { D.Panel.select(r.subject); D.Panel.push({ type: 'predib', id: pd[0].id }); } },
      { label: 'View History', run: function () { D.Panel.select(r.subject); D.Panel.push({ type: 'history', id: p.short }); } },
      { label: 'Copy Name-Realm', run: function () { copyName(p); } }
    ]);
  }
  function copyName(p) {
    try { navigator.clipboard && navigator.clipboard.writeText(nameRealm(p)); } catch (err) { /* prototype: clipboard may be unavailable */ }
    return 'Copied ' + nameRealm(p) + ' to the clipboard.';
  }

  /* ───────── toolbar, lens tools, sit line, pager, footer ───────── */
  function drawToolbar() {
    var chips = document.getElementById('chips'), busy = !!D.params.state;
    D.clear(chips);
    qInput.disabled = busy;
    chipDefs().forEach(function (c) {
      var n = DATA.players.filter(c.test).length;
      chips.appendChild(el('button', {
        class: 'chip', type: 'button', 'aria-pressed': String(S.filter === c.id), disabled: busy,
        title: n + ' of ' + DATA.players.length + ' players on this page',
        on: { click: function () { S.filter = S.filter === c.id ? null : c.id; draw(); } }
      }, [c.label, el('span', { class: 'n', text: busy ? '–' : String(n) })]));
    });
  }
  function drawLensTools() {
    var t = document.getElementById('lens-tools'); D.clear(t);
    if (S.lens === 'roster' && !D.params.state) t.appendChild(D.Group.control({ label: 'Group by', value: S.group, options: [{ id: 'none', label: 'None' }, { id: 'rank', label: 'Rank' }], onChange: function (v) { S.group = v; draw(); } }));
    if (S.lens === 'reconcile') t.appendChild(el('span', { text: 'Sorted: Needs action first' }));
    if (D.Panel.state() === 'hidden' && !D.params.state) t.appendChild(el('button', { class: 'btn', type: 'button', on: { click: function () { D.Panel.dock(); } } }, 'Show panel'));
    $$('.lens').forEach(function (b) { b.setAttribute('aria-selected', String(b.getAttribute('data-lens') === S.lens)); });
    win.setAttribute('data-lens', S.lens);
  }
  function drawSit() {
    var box = document.getElementById('sitline'); D.clear(box);
    box.hidden = !(S.lens === 'reconcile' && !D.params.state);
    if (box.hidden) return;
    var onPage = DATA.players.filter(function (p) { return p.status === 'Needs action'; }).length;
    box.appendChild(el('span', { class: 'sit-l' }, [D.state({ kind: 'block', word: 'Blocked' }), el('span', { class: 'sit', text: 'Rank Rules are not published' }), el('a', { href: 'rules.html' + D.search() + '#lens=ranks', text: 'Open Rank Rules ›' })]));
    box.appendChild(el('span', { text: DATA.season.needReconciliation + ' of ' + DATA.playersTotal + ' players need reconciliation' + (D.tier === 'comfortable' ? ' · ' + onPage + ' on this page' : '') }));
  }
  function drawPager() {
    var n = visiblePlayers().length, total = DATA.players.length, filtered = !!(S.q.trim() || S.filter);
    var text = D.params.state ? (D.params.state === 'loading' ? 'Waiting for the guild roster' : DATA.playersTotal + ' players this season')
      : filtered ? n + ' of ' + total + ' players on this page match · ' + DATA.playersTotal + ' this season'
      : '1–' + total + ' of ' + DATA.playersTotal + ' players';
    document.getElementById('pg-text').textContent = text;
    document.getElementById('pg-page').textContent = D.params.state ? '' : 'Page 1 of ' + PAGES;
    document.getElementById('pg-prev').hidden = document.getElementById('pg-next').hidden = !!D.params.state;
    if (D.params.state) document.getElementById('pg-note').textContent = '';
  }
  function selectedShort() {
    var k = D.Panel.rootKey();
    return k && k.indexOf('player:') === 0 ? k.slice(7) : null;
  }
  function drawFoot() {
    var fp = document.getElementById('foot-primary'), fr = document.getElementById('foot-result');
    var label, reason = '';
    if (S.lens === 'reconcile') { label = 'Reconcile all (' + DATA.season.needReconciliation + ')'; reason = 'Rank Rules are not published'; }
    else {
      label = 'Grant Dib…';
      if (D.params.state) reason = D.params.state === 'loading' ? 'Roster is still loading' : 'No roster to act on';
      else if (!selectedShort()) reason = 'Select a player first';
    }
    fp.textContent = label; fp.disabled = !!reason;
    D.clear(fr);
    if (reason) fr.appendChild(el('span', { class: 'why', text: reason }));
    else if (S.msg) fr.textContent = '✓ ' + S.msg;
  }
  function footPrimary() { var s = selectedShort(); if (S.lens !== 'reconcile' && s) openFlow('grant', s); }
  function openFlow(kind, short) {
    D.Panel.select({ type: 'player', id: short });
    var label = { grant: 'Grant Dib…', use: 'Use Dib…', correct: 'Correct balance…' }[kind];
    var b = $$('.p-actions .btn', D.Panel.root).filter(function (x) { return x.textContent === label; })[0];
    if (b && !b.disabled) b.click();
  }

  function draw() {
    drawLensTools(); drawToolbar(); drawSit(); drawList(); drawPager(); drawFoot();
  }

  $$('.lens').forEach(function (b) {
    b.addEventListener('click', function () {
      S.lens = b.getAttribute('data-lens');
      if (!activeChip()) S.filter = null;
      draw();
    });
  });
  qInput.addEventListener('input', function () { S.q = qInput.value; draw(); });
  qInput.addEventListener('keydown', function (e) { if (e.key === 'Escape' && qInput.value) { e.stopPropagation(); S.q = ''; qInput.value = ''; draw(); } });
  document.getElementById('pg-next').addEventListener('click', function () {
    document.getElementById('pg-note').textContent = 'Pages 2–' + PAGES + ' are not part of this prototype fixture.';
  });
  document.getElementById('ctx').addEventListener('click', function (e) {
    var r = e.currentTarget.getBoundingClientRect();
    D.Menu.open(r.left, r.bottom + 2, [
      { label: '✓ Season 1 · Primary (Active)', run: function () {} },
      { label: 'Season 1 · Alt Raid (Proposed)', disabled: 'Proposed ledgers need Guild Master approval' }
    ]);
  });
  D.on('panel', function () { draw(); });
  D.on('data', function () { if (S.ready) draw(); });

  /* ───────── Player subject (overrides the built-in) ───────── */
  function miniRow(subject, text, state) {
    return el('span', { class: 'mini' }, [
      el('button', { class: 'link', type: 'button', on: { click: function () { D.Panel.push(subject); } } }, text),
      state ? el('span', { class: 'muted', text: ' · ' + state }) : null
    ]);
  }
  D.Subjects.register('player', function (id) {
    var p = DATA.player(id); if (!p) return null;
    var key = 'player:' + p.short, diff = p.expected - p.assigned, st = stateOf(p), needs;
    if (p.status === 'Needs action') {
      needs = { text: 'Expected ' + p.expected + ', assigned ' + p.assigned + '. Reconcile is blocked until the Rank Rules are published' + (D.isGM() ? ' — you can publish them in Rules.' : ' by the Guild Master.'), primary: null };
    } else if (p.status === 'Rank disabled') needs = { text: 'Rank ' + p.rank + ' is disabled in the Rank Rules draft, so there are no automatic Dibs.', primary: null };
    else needs = { text: 'Nothing to do. Expected and assigned Dibs match (' + p.expected + ').', primary: null };

    var pds = predibsOf(p), tks = openTickets(p);
    var pdRow = pds.length ? miniRow({ type: 'predib', id: pds[0].id }, pds[0].item, pdState(pds[0]).word + (pds.length > 1 ? ' · +' + (pds.length - 1) + ' more' : '')) : 'None';
    var tkRow = tks.length ? miniRow({ type: 'ticket', id: tks[0].id }, tks[0].id + ' · ' + tks[0].category, TK_WORD[tks[0].status]) : 'None open';

    function adjust(title, sign, verb) {
      return {
        title: title + ' — ' + p.short, confirm: verb,
        note: 'Officer authority checked (Permissions.Evaluate) · changes ' + p.short + '’s balance · recorded in the ledger (append-only).',
        fields: [{ id: 'amount', label: 'Amount', value: 1, min: 1, max: sign < 0 ? Math.max(1, p.balance) : 20 }],
        onConfirm: function (v) {
          var n = Math.max(1, v.amount || 1); if (sign < 0 && n > p.balance) n = p.balance;
          p.balance += sign * n; if (sign > 0) p.granted += n; else p.used += n;
          note(p, verb + ' ' + (sign > 0 ? '+' : '−') + n + ' · ' + v.reason);
          return verb + ' recorded: ' + (sign > 0 ? '+' : '−') + n + ' → balance ' + p.balance + '.';
        }
      };
    }
    var actions = [
      { label: 'Grant Dib…', flow: adjust('Grant Dib', 1, 'Grant') },
      p.balance > 0 ? { label: 'Use Dib…', flow: adjust('Use Dib', -1, 'Use') } : { label: 'Use Dib…', disabled: 'No Dibs to use' },
      { label: 'Correct balance…', variant: 'tertiary', flow: {
        title: 'Correct balance — ' + p.short, confirm: 'Record correction',
        note: 'Advanced · Officer authority checked. This overrides the computed balance. A correction event is appended; earlier history is never edited. Use Grant or Use for normal changes.',
        fields: [{ id: 'amount', label: 'Balance to', value: p.balance, min: 0, max: 20 }],
        onConfirm: function (v) {
          var d = v.amount - p.balance; p.balance = v.amount;
          note(p, 'Correction ' + (d >= 0 ? '+' : '−') + Math.abs(d) + ' · ' + v.reason);
          return 'Correction recorded → balance ' + p.balance + '.';
        } } },
      { label: 'View history ›', variant: 'tertiary', run: function () { D.Panel.push({ type: 'history', id: p.short }); } },
      { label: 'Copy Name-Realm', variant: 'tertiary', run: function () { return copyName(p); } }
    ];
    return {
      typeLabel: 'Player', crumb: p.short, name: p.short, state: st, needs: needs,
      facts: [['Rank', p.rank + ' (' + p.rankIndex + ')'], ['Balance', String(p.balance)], ['Granted · Used', p.granted + ' · ' + p.used],
        ['Reconcile', diff > 0 ? 'Expected ' + p.expected + ' · assigned ' + p.assigned : 'Expected ' + p.expected + ' · aligned'], ['Pre-Dib', pdRow], ['Ticket', tkRow]],
      actions: actions,
      recent: D.Log.get(key).concat(DATA.ledgerFor(p.short)).slice(0, 4),
      tech: [['character', p.name], ['rankIndex', String(p.rankIndex)], ['ledger', DATA.context.ledger + ' (' + DATA.context.ledgerState + ')'], ['source', 'Dibs ledger (append-only)']]
    };
  });

  D.Subjects.register('history', function (id) {
    var p = DATA.player(id); if (!p) return null;
    var ev = D.Log.get('player:' + p.short).concat(DATA.ledgerFor(p.short));
    return {
      typeLabel: 'History', crumb: 'History', name: p.short + ' · Dibs history', state: { kind: 'info', word: 'Append-only' },
      needs: { text: 'Nothing to do. Entries are never edited; a correction adds a new event.', primary: null },
      facts: [['Player', p.name], ['Events', String(ev.length)], ['Balance', String(p.balance)], ['Granted · Used', p.granted + ' · ' + p.used]],
      actions: [], recent: ev,
      tech: [['ledger', DATA.context.ledger + ' (' + DATA.context.ledgerState + ')'], ['source', 'Dibs ledger (append-only)']]
    };
  });

  /* Needs section: "Open Rank Rules ›" is a link (tertiary), never a second primary button. */
  function decoratePanel() {
    var s = D.Panel.current();
    if (!s || s.type !== 'player') return;
    var p = DATA.player(s.id), slot = $('.p-needs .slot', D.Panel.root);
    if (!p || !slot || slot.children.length || p.status !== 'Needs action') return;
    slot.appendChild(el('a', { class: 'btn btn-tertiary', href: 'rules.html' + D.search() + '#lens=ranks' }, 'Open Rank Rules ›'));
  }
  D.Panel.refresh(true);

  /* Reason validation: show "✕ A reason is required." once the empty field loses focus. */
  function showReasonError(t) {
    var flow = t.closest('.flow');
    if (!flow || t.value.trim().length >= 3 || flow.querySelector('.field-error')) return;
    t.setAttribute('aria-invalid', 'true');
    t.parentNode.appendChild(el('div', { class: 'field-error', role: 'alert', text: '✕ A reason is required to confirm.' }));
    var h = flow.querySelector('.f-row .why'); if (h) h.hidden = true;
  }
  document.addEventListener('focusout', function (e) { if (e.target.matches && e.target.matches('.flow textarea.field')) showReasonError(e.target); });
  document.addEventListener('input', function (e) {
    var t = e.target; if (!t.matches || !t.matches('.flow textarea.field')) return;
    var err = t.parentNode.querySelector('.field-error'), flow = t.closest('.flow'), h = flow.querySelector('.f-row .why');
    if (t.value.trim().length >= 3) { if (err) err.parentNode.removeChild(err); t.removeAttribute('aria-invalid'); }
    else if (err && h) h.hidden = true;
  });

  S.ready = true;
  draw();
  if (D.hash.flow && selectedShort()) {
    openFlow(D.hash.flow, selectedShort());
    var ta = $('.flow textarea.field', D.Panel.root); if (ta) { ta.blur(); showReasonError(ta); }
  }
})();
