/*
 * Concept D · Rules page (prototype only). Requires data.js + d.js. Synthetic fixture only.
 * Areas: Ranks (full), Loot (progressive disclosure), Announcements (scope tags); the rest are placeholders.
 * The Review panel is the shared d.js panel with a page-registered subject type "draft".
 * [filler] = values not in sample-data.md / data.js, added only so every control has plausible content:
 *   per-family Draft RC / Draft Adventure Guide / Button template choices, the channel list, the "Recent" seed entry.
 */
(function () {
  'use strict';
  var DATA = window.DDATA, el = D.el, $ = D.$, clear = D.clear;
  var KEY = 'draft:rules';

  /* ───────────────────────── model ───────────────────────── */
  var RANKS = DATA.ranks.map(function (r) { return { index: r.index, name: r.name, enabled: r.enabled, dibs: r.startingDibs, raw: String(r.startingDibs) }; });
  var BASE = {
    ranks: DATA.ranks.map(function (r) {
      var w = r.was || {};
      return { enabled: 'enabled' in w ? w.enabled : r.enabled, dibs: 'startingDibs' in w ? w.startingDibs : r.startingDibs };
    })
  };

  var REC = { rc: false, ag: false, tpl: 'Standard' };                       // [filler] recommendation
  var LOOT_DRAFT = {                                                          // [filler] the 3 customized families
    'Armor Tokens': { rc: true, ag: false, tpl: 'Tokens only' },
    'Curio tokens': { rc: true, ag: true, tpl: 'Tokens only' },
    'Mounts': { rc: true, ag: false, tpl: 'Standard' }
  };
  var LOOT = DATA.lootFamilies.map(function (f) { return { name: f.name, code: f.code, cur: Object.assign({}, LOOT_DRAFT[f.name] || REC) }; });
  BASE.loot = LOOT.map(function (f) { return Object.assign({}, f.cur); });

  var A = DATA.announcements;
  var ANN = { pubOn: A.publicEnabled, pubCh: A.publicChannel, offOn: A.officerEnabled, offCh: A.officerChannel };   // Local preference
  var MSG = { cur: A.raidReminder, base: A.raidReminder };                                                        // Guild policy
  var CHANNELS = ['Guild', 'Officer', 'Raid', 'Party'];                                                           // [filler]
  var MAXLEN = 255;

  var AREAS = [
    { id: 'ranks', label: 'Ranks' }, { id: 'loot', label: 'Loot' }, { id: 'eligibility', label: 'Eligibility' },
    { id: 'predibs', label: 'Pre-Dibs' }, { id: 'announcements', label: 'Announcements' }, { id: 'seasons', label: 'Seasons' }
  ];
  var S = { lens: 'ranks', showAll: false, adv: false, rev: 0, lootAdopted: false, footMsg: '', sent: '' };
  var CH = [], V = { block: [], warn: [], byRank: {}, msg: null };
  var updaters = [];

  function plural(n, w) { return n + ' ' + w + (n === 1 ? '' : 's'); }
  function validNum(r) { return r.dibs >= 0 && r.dibs <= 20 && !isNaN(r.dibs); }
  function lootCustom(f) { return f.cur.rc !== REC.rc || f.cur.ag !== REC.ag || f.cur.tpl !== REC.tpl; }
  function onOff(b) { return b ? 'On' : 'Off'; }

  /* ───────────────────────── derived: changes + validation ───────────────────────── */
  function compute() {
    CH = [];
    RANKS.forEach(function (r, i) {
      var b = BASE.ranks[i];
      if (r.enabled !== b.enabled) CH.push({ area: 'ranks', rank: i, who: r.name, text: r.enabled ? 'Enabled' : 'Disabled' });
      if (r.enabled && r.dibs !== b.dibs && !(isNaN(r.dibs) && isNaN(b.dibs))) CH.push({ area: 'ranks', rank: i, who: r.name, text: 'Starting Dibs ' + b.dibs + ' → ' + (r.raw.trim() === '' ? '—' : r.raw.trim()) });
    });
    LOOT.forEach(function (f, i) {
      var b = BASE.loot[i];
      if (f.cur.rc !== b.rc) CH.push({ area: 'loot', who: f.name, text: 'Draft RC ' + onOff(b.rc) + ' → ' + onOff(f.cur.rc) });
      if (f.cur.ag !== b.ag) CH.push({ area: 'loot', who: f.name, text: 'Draft Adventure Guide ' + onOff(b.ag) + ' → ' + onOff(f.cur.ag) });
      if (f.cur.tpl !== b.tpl) CH.push({ area: 'loot', who: f.name, text: 'Template ' + b.tpl + ' → ' + f.cur.tpl });
    });
    if (MSG.cur !== MSG.base) CH.push({ area: 'announcements', who: 'Reminder', text: 'Message edited' });

    V = { block: [], warn: [], byRank: {}, msg: null };
    RANKS.forEach(function (r, i) {
      if (!r.enabled) return;
      if (!validNum(r)) {
        var t = 'Starting Dibs must be a whole number from 0 to 20.';
        V.byRank[i] = { kind: 'block', word: 'Blocking', text: t }; V.block.push({ text: r.name + ': ' + t });
        return;
      }
      var ref = null;
      for (var j = i - 1; j >= 0; j--) { if (RANKS[j].enabled && validNum(RANKS[j])) { ref = RANKS[j]; break; } }
      if (ref && r.dibs > ref.dibs) {
        var w = r.name + ' starts with ' + r.dibs + ' Dibs, more than ' + ref.name + ' (' + ref.dibs + '). Not blocking.';
        V.byRank[i] = { kind: 'warn', word: 'Warning', text: w }; V.warn.push({ text: w });
      }
    });
    if (MSG.cur.length > MAXLEN) {
      V.msg = 'Message is ' + MSG.cur.length + ' characters; chat allows ' + MAXLEN + '.';
      V.block.push({ text: V.msg });
    }
  }
  function count(area) { return CH.filter(function (c) { return c.area === area; }).length; }

  /* ───────────────────────── small builders ───────────────────────── */
  function tag(text, why) { return el('span', { class: 'tag', title: why || null, text: text }); }
  function dot(sep) { return el('span', { class: 'sep', 'aria-hidden': 'true', text: sep || '·' }); }
  function reg(fn) { updaters.push(fn); fn(); }

  function lifeLine(area) {
    var p = el('p', { class: 'r-life' });
    reg(function () {
      clear(p);
      var done = area === 'ranks' ? S.rev > 0 && !count('ranks') : area === 'loot' ? S.lootAdopted && !count('loot') : false;
      if (area === 'announcements') {
        p.appendChild(D.state({ kind: 'pend', word: 'Draft' }));
        p.appendChild(el('span', { text: '· Guild policy edits stay local to this computer until the Guild Master adopts them · Local preferences apply immediately' }));
      } else if (done) {
        p.appendChild(D.state({ kind: 'ok', word: 'Adopted' }));
        p.appendChild(el('span', { text: area === 'ranks' ? '· published to the season catalog (revision ' + S.rev + ')' : '· adopted for the guild' }));
      } else {
        p.appendChild(D.state({ kind: 'pend', word: 'Draft' }));
        p.appendChild(el('span', { text: '· not adopted · local to this computer until the Guild Master adopts it' }));
      }
    });
    return p;
  }
  function pageHead(title, tags, area, desc) {
    return el('section', { class: 'r-head' }, [
      el('h2', { class: 'r-title' }, [title].concat(tags)),
      area ? lifeLine(area) : null,
      desc ? el('p', { class: 'r-desc', text: desc }) : null
    ]);
  }
  function group(title, n, kids, cls) {
    return el('section', { class: 'r-group' + (cls ? ' ' + cls : '') }, [
      el('h3', null, [title, n === undefined || n === null ? null : el('span', { class: 'n', text: String(n) })])
    ].concat(kids));
  }
  function cbox(checked, label, onChange, aria) {
    var inp = el('input', { type: 'checkbox', 'aria-label': aria || label });
    inp.checked = !!checked;
    inp.addEventListener('change', function () { onChange(inp.checked); });
    var w = el('span', { class: 'w' });
    return { node: el('label', { class: 'cb' }, [inp, label === null ? null : w]), input: inp, word: w };
  }
  function selectBox(opts, value, onChange, aria) {
    var s = el('select', { 'aria-label': aria });
    opts.forEach(function (o) { s.appendChild(el('option', { value: o, text: o })); });
    s.value = value;
    s.addEventListener('change', function () { onChange(s.value); });
    return { node: el('span', { class: 'sel' }, s), select: s };
  }
  function head(cols) {
    return el('div', { class: 'eg-head', role: 'row' }, cols.map(function (c) { return el('div', { role: 'columnheader', class: c[1] || null, text: c[0] }); }));
  }

  /* ───────────────────────── Ranks ───────────────────────── */
  function rankItem(r, i) {
    var row = el('div', { class: 'eg-row', role: 'row' });
    var note = el('div', { class: 'eg-note', hidden: true, role: 'status' });
    var en = cbox(r.enabled, '', function (v) { r.enabled = v; edit(); }, r.name + ' enabled');
    var inp = el('input', { type: 'text', inputmode: 'numeric', 'aria-label': r.name + ' Starting Dibs', value: r.raw, autocomplete: 'off' });
    var minus = el('button', { type: 'button', 'aria-label': 'Decrease ' + r.name + ' Starting Dibs', text: '−' });
    var plus = el('button', { type: 'button', 'aria-label': 'Increase ' + r.name + ' Starting Dibs', text: '+' });
    var stp = el('span', { class: 'stp', role: 'group' }, [minus, inp, plus]);
    var chg = el('div', { class: 'ch', role: 'gridcell' });

    function set(raw, fromInput) {
      r.raw = String(raw);
      r.dibs = /^\d+$/.test(r.raw.trim()) ? Number(r.raw) : NaN;
      if (!fromInput) inp.value = r.raw;
      edit();
    }
    inp.addEventListener('input', function () { set(inp.value, true); });
    minus.addEventListener('click', function () { set(isNaN(r.dibs) ? 0 : Math.max(0, r.dibs - 1)); });
    plus.addEventListener('click', function () { set(isNaN(r.dibs) ? 1 : Math.min(99, r.dibs + 1)); });

    row.appendChild(el('div', { class: 'c', role: 'gridcell' }, [el('span', { class: 'ix', text: String(r.index) }), el('span', { class: 'who', text: r.name })]));
    row.appendChild(el('div', { class: 'c', role: 'gridcell' }, en.node));
    row.appendChild(el('div', { class: 'c', role: 'gridcell' }, stp));
    row.appendChild(chg);

    reg(function () {
      var off = !r.enabled, v = V.byRank[i], mine = CH.filter(function (c) { return c.rank === i; });
      en.input.checked = r.enabled; en.word.textContent = r.enabled ? 'On' : 'Off';
      inp.disabled = minus.disabled = plus.disabled = off;
      minus.disabled = off || r.dibs <= 0;
      stp.setAttribute('data-off', String(off)); stp.setAttribute('data-invalid', String(!!(v && v.kind === 'block')));
      stp.title = off ? 'Rank disabled — no automatic Dibs' : '';
      row.classList.toggle('changed', mine.length > 0);
      clear(chg);
      if (mine.length) chg.appendChild(D.state({ kind: 'pend', word: mine.map(function (c) { return c.text; }).join(' · ') }));
      else chg.appendChild(el('span', { class: 'none', text: '—' }));
      clear(note); note.hidden = !v;
      if (v) { note.appendChild(D.state({ kind: v.kind, word: v.word })); note.appendChild(dot()); note.appendChild(el('span', { text: v.text })); }
    });
    return el('div', { class: 'eg-item' }, [row, note]);
  }

  function ranksPage() {
    var grid = el('div', { class: 'eg rk', role: 'grid', 'aria-label': 'Rank Rules' }, [
      head([['Rank'], ['Enabled'], ['Starting Dibs (0–20)'], ['Change']])
    ].concat(RANKS.map(rankItem)));

    var impact = el('div', { class: 'r-note' });
    reg(function () {
      clear(impact);
      var pub = S.rev > 0;
      impact.style.color = 'var(--text)'; impact.style.fontSize = 'var(--fs-body)';
      impact.appendChild(el('div', { style: 'display:flex;flex-wrap:wrap;gap:0 8px;align-items:baseline' }, [
        D.state(pub ? { kind: 'ok', word: 'Reconcile available' } : { kind: 'na', word: 'Reconcile unavailable' }),
        el('span', { text: pub ? '· Automatic Dibs can now be reconciled for ' + DATA.season.needReconciliation + ' of ' + DATA.season.players + ' players.'
          : '· ' + DATA.season.needReconciliation + ' of ' + DATA.season.players + ' players are waiting for automatic Dibs until the Guild Master publishes these rules.' }),
        el('a', { class: 'btn btn-tertiary', 'data-href': 'players.html#lens=reconcile', href: 'players.html', text: 'Review players ›' })
      ]));
      D.fixLinks();
    });

    return [
      pageHead('Ranks', [tag('Guild policy'), tag('GM-only', 'Only the Guild Master can publish Rank Rules')], 'ranks', 'Starting Dibs each rank receives as its season allocation. Disabled ranks get no automatic Dibs.'),
      el('section', null, grid),
      group('What this affects', null, [impact])
    ];
  }

  /* ───────────────────────── Loot ───────────────────────── */
  function lootRow(f, i) {
    var row = el('div', { class: 'eg-row', role: 'row', title: 'Recommended: Draft RC Off · Draft Adventure Guide Off · Template Standard' });
    var rc = cbox(f.cur.rc, null, function (v) { f.cur.rc = v; edit(); }, f.name + ' Draft RC');
    var ag = cbox(f.cur.ag, null, function (v) { f.cur.ag = v; edit(); }, f.name + ' Draft Adventure Guide');
    var tp = selectBox(DATA.lootTemplates, f.cur.tpl, function (v) { f.cur.tpl = v; edit(); }, f.name + ' Button template');
    var st = el('div', { class: 'c', role: 'gridcell' });
    row.appendChild(el('div', { class: 'c', role: 'gridcell' }, [el('span', { class: 'who', text: f.name }), el('span', { class: 'code', text: f.code })]));
    row.appendChild(el('div', { class: 'c', role: 'gridcell' }, rc.node));
    row.appendChild(el('div', { class: 'c', role: 'gridcell' }, ag.node));
    row.appendChild(el('div', { class: 'c', role: 'gridcell' }, tp.node));
    row.appendChild(st);
    reg(function () {
      var b = BASE.loot[i], edited = f.cur.rc !== b.rc || f.cur.ag !== b.ag || f.cur.tpl !== b.tpl;
      rc.input.checked = f.cur.rc; ag.input.checked = f.cur.ag; tp.select.value = f.cur.tpl;
      row.classList.toggle('changed', edited);
      clear(st);
      st.appendChild(D.state(lootCustom(f) ? { kind: 'pend', word: 'Customized' } : { kind: 'na', word: 'Recommended' }));
    });
    return row;
  }
  function lootGrid(items, noHead) {
    return el('div', { class: 'eg lg', role: 'grid' }, [noHead ? null : head([['Family'], ['Draft RC'], ['Draft Adventure Guide'], ['Button template'], ['State']])].concat(items));
  }

  function lootPage() {
    var custom = [], rest = [];
    LOOT.forEach(function (f, i) { (lootCustom(f) ? custom : rest).push({ f: f, i: i }); });

    var sum = el('div', { class: 'sum' });
    reg(function () {
      clear(sum);
      var n = LOOT.filter(lootCustom).length;
      sum.appendChild(el('span', null, ['Loot rules · ', el('b', { text: LOOT.length + ' item families' }), ' · ' + n + ' customized · ']));
      sum.appendChild(D.state(S.lootAdopted ? { kind: 'ok', word: 'Adopted' } : { kind: 'pend', word: 'Not adopted' }));
    });
    var adopt = el('span', { class: 'l-adopt' });
    if (!S.lootAdopted) adopt.appendChild(el('button', { type: 'button', class: 'btn', 'data-gm-only': 'Guild Master only', on: { click: openAdopt } }, 'Adopt reviewed Loot Rules'));

    var rowsCustom = custom.map(function (x) { return lootRow(x.f, x.i); });
    var restWrap = el('div', { hidden: !S.showAll });
    var restGrid = rest.length ? lootGrid(rest.map(function (x) { return lootRow(x.f, x.i); }), true) : null;
    var toggle = el('button', { type: 'button', class: 'btn btn-tertiary linkbtn', 'aria-expanded': String(S.showAll) });
    function drawToggle() {
      restWrap.hidden = !S.showAll;
      toggle.setAttribute('aria-expanded', String(S.showAll));
      toggle.textContent = S.showAll ? 'Hide the ' + rest.length + ' families that match the recommendation ▾' : 'Show all ' + LOOT.length + ' families ▸';
    }
    toggle.addEventListener('click', function () { S.showAll = !S.showAll; drawToggle(); });
    if (restGrid) restWrap.appendChild(restGrid);
    drawToggle();

    var tpl = el('dl', { class: 'tpl-sum' });
    DATA.lootTemplates.forEach(function (t) {
      var used = LOOT.filter(function (f) { return f.cur.tpl === t; }).map(function (f) { return f.name; });
      tpl.appendChild(el('dt', { text: t })); tpl.appendChild(el('dd', { text: used.length ? used.join(', ') : 'No family uses this template' }));
    });
    var adv = D.disclosure('Advanced (button templates)', plural(DATA.lootTemplates.length, 'template') + ' · read-only summary', tpl, S.adv);

    return [
      pageHead('Loot', [tag('Guild policy'), tag('GM-only', 'Only the Guild Master can adopt Loot Rules')], 'loot'),
      el('section', { class: 'l-sum' }, [sum, adopt]),
      group('Differs from the recommendation', custom.length, [custom.length ? lootGrid(rowsCustom) : el('p', { class: 'r-note', text: 'Every family follows the recommendation.' }), toggle, restWrap]),
      el('section', { class: 'r-group' }, adv)
    ];
  }

  /* ───────────────────────── Announcements ───────────────────────── */
  function annPage() {
    function chanRow(name, key, chKey, label) {
      var on = cbox(ANN[key], '', function (v) { ANN[chKey === 'pubCh' ? 'pubOn' : 'offOn'] = v; appliedRefresh(); refreshSend(); }, label + ' enabled');
      var sel = selectBox(CHANNELS, ANN[chKey], function (v) { ANN[chKey] = v; refreshSend(); }, label + ' channel');
      var applied = null;
      function appliedRefresh() { on.word.textContent = (chKey === 'pubCh' ? ANN.pubOn : ANN.offOn) ? 'On' : 'Off'; sel.select.disabled = !(chKey === 'pubCh' ? ANN.pubOn : ANN.offOn); }
      appliedRefresh();
      return el('div', { class: 'frow' }, [
        el('div', { class: 'lab' }, [el('span', { class: 'nm', text: name }), tag('Local preference')]),
        el('div', { class: 'ctl' }, el('div', { class: 'line' }, [on.node, el('span', { class: 'k', text: 'Channel' }), el('span', { style: 'width:144px' }, sel.node)]))
      ]);
    }

    var ta = el('textarea', { class: 'field msg-ta', rows: '3', 'aria-label': 'Raid reminder message', spellcheck: 'false' });
    ta.value = MSG.cur;
    var meta = el('div', { class: 'msg-meta' });
    var prev = el('div', { class: 'preview' });
    function drawMsg() {
      clear(meta);
      var n = MSG.cur.length;
      meta.appendChild(V.msg ? D.state({ kind: 'block', word: 'Blocking · ' + V.msg }) : el('span', { text: MSG.cur === MSG.base ? 'Unchanged' : 'Edited — part of the draft' }));
      meta.appendChild(el('span', { class: 'num', text: n + ' / ' + MAXLEN }));
      clear(prev);
      prev.appendChild(el('span', { class: 'k', text: 'Preview' }));
      prev.appendChild(el('span', { class: 'v', text: MSG.cur.split('%date').join(DATA.context.date).split('%time').join(DATA.context.now) }));
    }
    ta.addEventListener('input', function () { MSG.cur = ta.value; edit(); });
    reg(drawMsg);

    var vars = D.disclosure('Variables', '2 available', el('dl', { class: 'vars' }, [
      el('dt', { text: '%date' }), el('dd', { text: 'Today’s date' }), el('dt', { text: '%time' }), el('dd', { text: 'Current time' })
    ]), false);

    var sendBtn = el('button', { type: 'button', class: 'btn', text: 'Send raid reminder' });
    var sendInfo = el('span', { class: 'why' });
    var result = el('span', { class: 'st st-ok', hidden: true });
    function refreshSend() {
      var off = !ANN.pubOn;
      sendBtn.disabled = off || !!V.msg;
      sendInfo.hidden = !off && !V.msg;
      sendInfo.textContent = off ? 'Enable public announcements first' : V.msg ? 'Fix the message length first' : '';
    }
    reg(refreshSend);
    sendBtn.addEventListener('click', function () {
      var t = D.clock();
      S.sent = 'Sent to ' + ANN.pubCh + ' · ' + t;
      clear(result); result.hidden = false;
      result.appendChild(el('span', { class: 'g', 'aria-hidden': 'true', text: '✓' })); result.appendChild(el('span', { class: 'w', text: S.sent }));
      var fr = $('#foot-result'); if (fr) fr.textContent = '✓ Raid reminder ' + S.sent.charAt(0).toLowerCase() + S.sent.slice(1);
    });

    var msgRow = el('div', { class: 'frow' }, [
      el('div', { class: 'lab' }, [el('span', { class: 'nm', text: 'Raid reminder message' }), tag('Guild policy')]),
      el('div', { class: 'ctl' }, [ta, meta, prev, vars, el('div', { class: 'send' }, [sendBtn, sendInfo, result])])
    ]);

    return [
      pageHead('Announcements', [tag('Guild policy'), tag('Local preference')], 'announcements'),
      group('Channels', null, [chanRow('Public announcements', 'pubOn', 'pubCh', 'Public announcements'), chanRow('Officer announcements', 'offOn', 'offCh', 'Officer announcements')]),
      group('Message', null, [msgRow])
    ];
  }

  function placeholder(a) {
    return [
      pageHead(a.label, [], null),
      D.empty({ title: a.label + ' is not designed in this exploration', context: 'Ranks, Loot and Announcements show the pattern for every policy area.', action: { label: 'Back to Ranks', run: function () { setLens('ranks'); } } })
    ];
  }

  /* ───────────────────────── lens bar + page render ───────────────────────── */
  var lensbar = $('#lensbar'), tools = $('#lens-tools'), body = $('#rules'), bar = $('#draftbar');

  function buildLens() {
    AREAS.forEach(function (a) {
      var b = el('button', { class: 'lens', type: 'button', role: 'tab', 'data-lens': a.id, 'aria-selected': 'false', on: { click: function () { setLens(a.id); } } }, [a.label, el('span', { class: 'n', hidden: true })]);
      lensbar.insertBefore(b, tools);
    });
  }
  function drawLens() {
    AREAS.forEach(function (a) {
      var b = $('[data-lens="' + a.id + '"]', lensbar), n = count(a.id), mark = $('.n', b);
      b.setAttribute('aria-selected', String(a.id === S.lens));
      mark.hidden = !n; mark.textContent = '• ' + n;
      b.setAttribute('aria-label', a.label + (n ? ', ' + plural(n, 'modified setting') : ''));
    });
    tools.textContent = 'Season catalog · revision ' + S.rev + (S.rev ? '' : ' · nothing published');
  }

  function render() {
    updaters = [];
    compute();
    clear(body);
    var a = AREAS.filter(function (x) { return x.id === S.lens; })[0];
    var kids = S.lens === 'ranks' ? ranksPage() : S.lens === 'loot' ? lootPage() : S.lens === 'announcements' ? annPage() : placeholder(a);
    kids.forEach(function (k) { body.appendChild(k); });
    D.applyRole(body);
    body.parentNode.scrollTop = 0;
    drawLens();
  }
  function setLens(id) { S.lens = id; render(); }

  /* ───────────────────────── draft bar, footer ───────────────────────── */
  function drawBar() {
    var n = CH.length, nb = V.block.length, nw = V.warn.length, st = D.Panel.state();
    var full = D.tier === 'compact' || st === 'hidden';
    clear(bar);
    bar.appendChild(el('span', { class: 'db-k', text: 'Draft' }));
    bar.appendChild(el('span', { class: 'db-t', text: n ? plural(n, 'change') : 'No changes' }));
    if (nb) { bar.appendChild(dot()); bar.appendChild(D.state({ kind: 'block', word: nb + ' blocking' })); }
    if (nw) { bar.appendChild(dot()); bar.appendChild(D.state({ kind: 'warn', word: plural(nw, 'warning') })); }
    if (n && !nb && !nw) { bar.appendChild(dot()); bar.appendChild(D.state({ kind: 'ok', word: 'No issues' })); }
    bar.appendChild(el('span', { class: 'grow' }));
    var btns = el('span', { class: 'btns' });
    if (full) {
      btns.appendChild(el('button', { type: 'button', class: 'btn', on: { click: function () { D.Panel.focus(); } } }, 'Review ▸'));
      if (D.tier === 'compact') {
        btns.appendChild(el('button', { type: 'button', class: 'btn btn-tertiary', disabled: !n, title: n ? '' : 'No changes to discard', on: { click: openDiscard } }, 'Discard'));
        btns.appendChild(el('button', { type: 'button', class: 'btn', disabled: !n || nb > 0, title: nb ? 'Fix the blocking error first' : n ? '' : 'No changes to save', on: { click: function () { save(); } } }, 'Save draft'));
      }
    }
    bar.appendChild(btns);
  }

  function drawFoot() {
    var fp = $('#foot-primary'), fr = $('#foot-result'), n = CH.length, nb = V.block.length;
    fp.disabled = !n || nb > 0;
    fr.textContent = nb ? '✕ ' + plural(nb, 'blocking error') + ' — fix it to save the draft' : !n ? '○ No changes to save' : S.footMsg;
  }

  function update() {
    compute();
    updaters.forEach(function (f) { f(); });
    drawLens(); drawBar(); drawFoot();
    D.Panel.refresh(true);
    D.emit('data');
  }
  function edit() { S.footMsg = ''; update(); }

  /* ───────────────────────── actions: save, discard, publish, adopt ───────────────────────── */
  function save() {
    compute();
    if (!CH.length || V.block.length) return null;
    D.Log.add(KEY, 'Draft saved on this computer · ' + plural(CH.length, 'change'));
    var msg = 'Draft saved on this computer · ' + D.Log.get(KEY)[0].when;
    S.footMsg = '✓ ' + msg;
    drawFoot();
    D.Panel.refresh(true);
    return msg;
  }

  function reasonBody(text, hint) {
    var ta = el('textarea', { class: 'field', rows: '3', 'aria-label': 'Reason (required)', placeholder: 'Why is this being done? Recorded in the ledger.' });
    return { ta: ta, node: el('div', { style: 'display:grid;gap:8px' }, [el('div', { class: 'muted', text: text }), el('div', null, [el('label', { class: 'label', text: 'Reason (required)' }), ta])]) };
  }
  function needReason(rb) {
    var ok = D.$('.modal .btn-primary');
    if (!ok) return;
    ok.disabled = true;
    rb.ta.addEventListener('input', function () { ok.disabled = rb.ta.value.trim().length < 3; });
    rb.ta.focus();
  }

  function openDiscard() {
    if (!CH.length) return;
    D.Modal.open({
      title: 'Discard draft?',
      body: 'This removes ' + plural(CH.length, 'change') + ' from this computer and returns Rank Rules, Loot Rules and the reminder message to the adopted rules. Nothing has been published.',
      actions: [{ label: 'Discard draft', variant: 'primary', run: doDiscard }, { label: 'Keep draft', variant: 'tertiary' }]
    });
  }
  function doDiscard() {
    var n = CH.length;
    RANKS.forEach(function (r, i) { r.enabled = BASE.ranks[i].enabled; r.dibs = BASE.ranks[i].dibs; r.raw = String(r.dibs); });
    LOOT.forEach(function (f, i) { f.cur = Object.assign({}, BASE.loot[i]); });
    MSG.cur = MSG.base;
    D.Log.add(KEY, 'Draft discarded · ' + plural(n, 'change') + ' removed');
    S.footMsg = '✓ Draft discarded — ' + plural(n, 'change') + ' removed';
    render(); update();
  }

  function openPublish() {
    compute();
    if (V.block.length) return 'Fix the blocking error before publishing.';
    var rb = reasonBody('Publishes the Rank Rules to the season catalog for every officer. Guild Master action · recorded in the ledger. Loot Rules are adopted separately.');
    D.Modal.open({
      title: 'Publish Rank Rules to the season catalog?', body: rb.node,
      actions: [{ label: 'Publish Rank Rules', variant: 'primary', run: function () { doPublish(rb.ta.value.trim()); } }, { label: 'Cancel', variant: 'tertiary' }]
    });
    needReason(rb);
    return null;
  }
  function doPublish(reason) {
    RANKS.forEach(function (r, i) { BASE.ranks[i] = { enabled: r.enabled, dibs: r.dibs }; });
    S.rev = 1;
    var c = DATA.byId('checks', 'chk-rank-rules'); if (c) c.resolved = true;
    D.Log.add(KEY, 'Rank Rules published (revision 1) · ' + reason);
    S.footMsg = '✓ Rank Rules published to the season catalog (revision 1)';
    render(); update();
  }

  function openAdopt() {
    var rb = reasonBody('Adopts the reviewed Loot Rules (' + LOOT.filter(lootCustom).length + ' customized families) as the Guild Loot Rules. Guild Master action · recorded in the ledger.');
    D.Modal.open({
      title: 'Adopt the Guild Loot Rules?', body: rb.node,
      actions: [{ label: 'Adopt Loot Rules', variant: 'primary', run: function () { doAdopt(rb.ta.value.trim()); } }, { label: 'Cancel', variant: 'tertiary' }]
    });
    needReason(rb);
  }
  function doAdopt(reason) {
    LOOT.forEach(function (f, i) { BASE.loot[i] = Object.assign({}, f.cur); });
    S.lootAdopted = true;
    var c = DATA.byId('checks', 'chk-loot-rules'); if (c) c.resolved = true;
    D.Log.add(KEY, 'Guild Loot Rules adopted · ' + reason);
    S.footMsg = '✓ Guild Loot Rules adopted';
    render(); update();
  }

  /* ───────────────────────── Review panel subject ───────────────────────── */
  D.Subjects.register('draft', function () {
    var n = CH.length, nb = V.block.length, nw = V.warn.length, gm = D.isGM();
    var adopted = S.rev > 0 && !count('ranks');
    var st = nb ? { kind: 'block', word: plural(nb, 'blocking error') } : n ? { kind: 'pend', word: 'Draft · ' + plural(n, 'change') } : adopted ? { kind: 'ok', word: 'Adopted' } : { kind: 'pend', word: 'Draft · no changes' };

    var needs;
    if (nb) needs = { text: 'Fix ' + plural(nb, 'blocking error') + ' before the draft can be saved.', primary: { label: 'Save draft', disabled: 'Blocked by ' + plural(nb, 'error') } };
    else if (!n) needs = { text: adopted ? 'Rank Rules are published; there is nothing left to save.' : 'No changes yet — edit a rank, a loot family or the reminder to start a draft.', primary: { label: 'Save draft', disabled: 'No changes to save' } };
    else needs = { text: gm ? 'Save the draft, then publish it to the season catalog.' : 'Save the draft; only the Guild Master can adopt it.', primary: { label: 'Save draft', run: save } };

    function step(label, state) {
      return el('span', { class: state }, state === 'done' ? '✓ ' + label : state === 'cur' ? '● ' + label : label);
    }
    var stepper = el('span', { class: 'stepper', role: 'img', 'aria-label': 'Lifecycle: ' + (adopted ? 'Adopted' : 'Draft') + ' is current' }, [
      step('Draft', adopted ? 'done' : 'cur'), el('span', { class: 'arrow', 'aria-hidden': 'true', text: '→' }),
      step('Review', adopted ? 'done' : ''), el('span', { class: 'arrow', 'aria-hidden': 'true', text: '→' }),
      step('Adopted', adopted ? 'cur' : '')
    ]);
    var valNode = el('span', null, [
      nb ? D.state({ kind: 'block', word: nb + ' blocking' }) : '0 blocking', ' · ',
      nw ? D.state({ kind: 'warn', word: plural(nw, 'warning') }) : '0 warnings'
    ]);

    var facts = [['Lifecycle', stepper], ['Changes', n ? String(n) : 'None']];
    CH.forEach(function (c) { facts.push([c.who, c.text]); });
    facts.push(['Validation', valNode]);
    facts.push(['Who can adopt', 'Guild Master only']);

    var recentBase = [{ when: '11-02 19:12', text: 'Draft saved on this computer' }];   // [filler]
    return {
      typeLabel: 'Review', crumb: 'Review', name: 'Rules draft', state: st, needs: needs, facts: facts,
      actions: [
        { label: 'Discard draft…', disabled: n ? null : 'No changes to discard', run: openDiscard },
        { label: 'Publish to season catalog', gmOnly: true, run: openPublish }
      ],
      recent: D.Log.get(KEY).concat(recentBase).slice(0, 4),
      tech: [['target', 'SEASON_CATALOG revision ' + S.rev], ['rankRules', S.rev ? 'published' : 'not published'], ['lootRules', S.lootAdopted ? 'adopted' : 'not adopted'],
             ['draft storage', 'Local · this computer only'], ['canAdopt', 'Guild Master']]
    };
  });

  /* ───────────────────────── init ───────────────────────── */
  D.init({
    page: 'rules',
    primary: { label: 'Save draft', run: save }
  });
  buildLens();

  function fromHash() {
    var h = D.hash || {};
    if (h.lens && AREAS.some(function (a) { return a.id === h.lens; })) S.lens = h.lens;
    if (h.show === 'all') S.showAll = true;
    if (h.adv === '1') S.adv = true;
  }
  fromHash();
  D.on('hash', function (h) { if (h.lens && h.lens !== S.lens) { fromHash(); render(); update(); } });

  new MutationObserver(function () {
    var b = $('.back', D.Panel.root);
    if (b && b.textContent === '← Back to list') b.textContent = '← Back to editor';
  }).observe(D.Panel.root, { childList: true, subtree: true });
  D.on('panel', drawBar);

  render();
  D.Panel.select({ type: 'draft', id: 'rules' }, { keepMode: true });
  if (D.tier === 'compact' && !D.hash.panel) D.Panel.hide();
  drawBar(); drawFoot();
  D.Panel.refresh();
})();
