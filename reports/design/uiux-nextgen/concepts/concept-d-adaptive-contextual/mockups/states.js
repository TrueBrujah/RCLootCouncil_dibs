/* Concept D · states sheet behaviour (prototype only). Builds the section A matrix from a small spec and wires the
   few live bits: ?part=2, the live protected-action flow (D.Flow) and the strip's section jumper.
   Requires data.js + d.js (only D.Flow / D.el are used; D.init is not called because this page has no window frame). */
(function () {
  'use strict';

  var qs = new URLSearchParams(location.search);

  /* ---------- tiny markup helpers ---------- */
  var G = { ok: '✓', warn: '!', block: '✕', info: 'i', pend: '●', na: '○', load: '◌' };
  function st(kind, word, wrap) {
    return '<span class="st st-' + kind + (wrap ? ' st-wrap' : '') + '"><span class="g" aria-hidden="true">' + G[kind] + '</span><span class="w">' + word + '</span></span>';
  }
  function why(t) { return '<span class="why">' + t + '</span>'; }
  function btn(cls, label, extra) { return '<button type="button" class="btn ' + cls + '"' + (extra || '') + '>' + label + '</button>'; }
  function cell(s, n) { return { s: s, n: n || '' }; }
  var NA = function (reason) { return { na: true, s: '<span class="na">— n/a</span>', n: reason || '' }; };

  /* ---------- state columns ---------- */
  var STATES = [
    ['def', 'Default', '—'],
    ['hov', 'Hover', 'fill or outline'],
    ['sel', 'Selected', '3px bar or ✓ + tone'],
    ['foc', 'Focus', '2px accent ring'],
    ['dis', 'Disabled', 'muted + visible reason'],
    ['load', 'Loading', '◌ + word, slot kept'],
    ['err', 'Error', '✕ + message + retry'],
    ['warn', 'Warning', '! + message'],
    ['ok', 'Success', '✓ + brief message'],
    ['empty', 'Empty', 'cause, context, action']
  ];

  /* ---------- component rows ---------- */
  function buttonRow(cls, label, retry) {
    return {
      name: cls.indexOf('primary') >= 0 ? 'Primary button' : 'Secondary button',
      sub: cls.indexOf('primary') >= 0 ? 'one per area' : 'default weight',
      c: {
        def: cell(btn(cls, label)),
        hov: cell(btn(cls + ' f-hover', label), cls.indexOf('primary') >= 0 ? 'lighter fill' : 'fill'),
        sel: NA('not selectable'),
        foc: cell(btn(cls + ' f-focus', label), 'ring 2px'),
        dis: cell(btn(cls, label, ' disabled aria-disabled="true"'), why('Guild Master only')),
        load: cell(btn(cls, '◌ Saving…', ' disabled aria-busy="true"'), 'width kept'),
        err: cell(btn(cls, retry), st('block', 'Not saved')),
        warn: cell(btn(cls, label), st('warn', 'Balance 0 after')),
        ok: cell(btn(cls, label), st('ok', 'Granted · 1 Dib')),
        empty: NA('no empty form')
      }
    };
  }
  function field(attrs, cls) { return '<input class="field ' + (cls || '') + '" type="text" ' + attrs + '>'; }
  var RR = 'aria-label="Reason (required)"';

  var ROWS = [
    buttonRow('btn-primary', 'Grant…', 'Retry'),
    buttonRow('btn-secondary', 'Run check', 'Retry'),
    {
      name: 'Tertiary link', sub: 'navigate or undo',
      c: {
        def: cell(btn('btn-tertiary', 'Open rules ›')),
        hov: cell(btn('btn-tertiary f-hover', 'Open rules ›'), 'underline'),
        sel: NA('not selectable'),
        foc: cell(btn('btn-tertiary f-focus', 'Open rules ›'), 'ring 2px'),
        dis: cell(btn('btn-tertiary', 'Open rules ›', ' disabled'), why('Not published')),
        load: cell(btn('btn-tertiary', '◌ Opening…', ' disabled'), 'word + glyph'),
        err: cell(btn('btn-tertiary', 'Try again'), st('block', 'Page unavailable')),
        warn: cell(btn('btn-tertiary', 'Review ›'), st('warn', '1 warning')),
        ok: cell(btn('btn-tertiary', 'Undo'), st('ok', 'Reverted')),
        empty: NA('no empty form')
      }
    },
    {
      name: 'Text field', sub: 'search / value',
      c: {
        def: cell(field('value="Dunmar" aria-label="Player"')),
        hov: cell(field('value="Dunmar" aria-label="Player"', 'f-hover'), 'outline'),
        sel: NA('no selected state'),
        foc: cell(field('value="Dunmar" aria-label="Player"', 'f-focus'), 'ring 2px'),
        dis: cell(field('value="Season 1" aria-label="Season" disabled'), why('Read-only')),
        load: cell(field('value="◌ Checking…" aria-label="Player" readonly aria-busy="true"', 'dis'), 'locked'),
        err: cell(field('value="Dunmarr" aria-label="Player"', 'f-err'), st('block', 'No such player')),
        warn: cell(field('value="Dunmar" aria-label="Player"'), st('warn', 'Two realms match')),
        ok: cell(field('value="Dunmar-S" aria-label="Player"'), st('ok', 'Found')),
        empty: cell(field('placeholder="Find player…" aria-label="Player"'), 'placeholder')
      }
    },
    {
      name: 'Required reason', sub: 'protected action',
      c: {
        def: cell(field('placeholder="Reason…" aria-label="Reason (required)"'), 'required · Confirm off'),
        hov: cell(field('placeholder="Reason…" aria-label="Reason (required)"', 'f-hover'), 'outline'),
        sel: NA('no selected state'),
        foc: cell(field('placeholder="Reason…" aria-label="Reason (required)"', 'f-focus'), 'ring 2px'),
        dis: cell(field('placeholder="Reason…" aria-label="Reason (required)" disabled'), why('Pick an action first')),
        load: cell(field('value="◌ Saving…" aria-label="Reason" readonly', 'dis'), 'locked while saving'),
        err: cell(field('placeholder="Reason…" aria-label="Reason (required)"', 'f-err'), st('block', 'Reason is required')),
        warn: cell(field('value="ok" aria-label="Reason (required)"'), st('warn', 'Too short · min 3')),
        ok: cell(field('value="Fixed R-1042" aria-label="Reason (required)"'), st('ok', 'Confirm enabled')),
        empty: NA('= Default')
      }
    },
    {
      name: 'Select', sub: 'menu button',
      c: {
        def: cell('<button type="button" class="select">Primary <span class="caret" aria-hidden="true">▾</span></button>'),
        hov: cell('<button type="button" class="select f-hover">Primary <span class="caret" aria-hidden="true">▾</span></button>', 'outline'),
        sel: NA('value is not a state'),
        foc: cell('<button type="button" class="select f-focus">Primary <span class="caret" aria-hidden="true">▾</span></button>', 'ring 2px'),
        dis: cell('<button type="button" class="select" disabled>Primary <span class="caret" aria-hidden="true">▾</span></button>', why('One ledger only')),
        load: cell('<button type="button" class="select" disabled>◌ Loading… <span class="caret" aria-hidden="true">▾</span></button>', 'slot kept'),
        err: cell('<button type="button" class="select">Primary <span class="caret" aria-hidden="true">▾</span></button>', st('block', 'Ledgers unavailable')),
        warn: cell('<button type="button" class="select">Draft <span class="caret" aria-hidden="true">▾</span></button>', st('warn', 'Not the active ledger')),
        ok: cell('<button type="button" class="select">Primary <span class="caret" aria-hidden="true">▾</span></button>', st('ok', 'Switched')),
        empty: cell('<button type="button" class="select"><span style="color:var(--disabled)">Choose…</span> <span class="caret" aria-hidden="true">▾</span></button>', 'no value yet')
      }
    },
    {
      name: 'Filter chip', sub: 'shows its count',
      c: {
        def: cell('<button type="button" class="chip" aria-pressed="false">Open <span class="n">3</span></button>'),
        hov: cell('<button type="button" class="chip f-hover" aria-pressed="false">Open <span class="n">3</span></button>', 'outline'),
        sel: cell('<button type="button" class="chip" aria-pressed="true">Open <span class="n">3</span></button>', '✓ + fill'),
        foc: cell('<button type="button" class="chip f-focus" aria-pressed="false">Open <span class="n">3</span></button>', 'ring 2px'),
        dis: cell('<button type="button" class="chip" disabled>Open <span class="n">3</span></button>', why('Not on this view')),
        load: cell('<button type="button" class="chip" aria-busy="true">Open <span class="n">◌</span></button>', 'count loading'),
        err: cell('<button type="button" class="chip">Open <span class="n">✕</span></button>', st('block', 'Count failed')),
        warn: NA('chips carry counts only'),
        ok: NA('chips carry counts only'),
        empty: cell('<button type="button" class="chip" aria-pressed="false">Open <span class="n">0</span></button>', 'stays visible at 0')
      }
    },
    {
      name: 'List row', sub: 'selected = bar + tone', cls: 'rowbox',
      c: (function () {
        function row(extra, glyph, name, num, attrs) {
          return '<div class="rowbox"><div class="row ' + extra + '" ' + (attrs || '') + '><span class="c c-state">' + glyph + '</span><span class="c">' + name + '</span><span class="c c-num">' + num + '</span></div></div>';
        }
        function g(k) { return '<span class="st st-' + k + '"><span class="g" aria-hidden="true">' + G[k] + '</span></span>'; }
        return {
          def: cell(row('', g('pend'), 'Dunmar', '3')),
          hov: cell(row('f-hover', g('pend'), 'Dunmar', '3'), 'hover fill'),
          sel: cell(row('', g('pend'), '<b>Dunmar</b>', '3', 'aria-selected="true"'), '3px bar + tone'),
          foc: cell(row('f-focus', g('pend'), 'Dunmar', '3'), '2px inset ring'),
          dis: cell(row('dis', g('na'), 'Dunmar', '—', 'aria-disabled="true"'), why('Archived')),
          load: cell(row('', g('load'), 'Loading…', ''), 'row slot kept'),
          err: cell(row('', g('block'), 'Unreadable', ''), 'row stays; retry in panel'),
          warn: cell(row('', g('warn'), 'Dunmar', '3'), 'glyph in state column'),
          ok: cell(row('', g('ok'), 'Dunmar', '0'), 'resolved'),
          empty: NA('see B · empty list')
        };
      })()
    },
    {
      name: 'Rail item', sub: 'active bar, badge',
      c: (function () {
        function ri(attrs, label, badge, cls) {
          return '<div class="rail-wrap"><a class="rail-item ' + (cls || '') + '" href="#" ' + (attrs || '') + '><span>' + label + '</span>' + (badge ? '<span class="badge">' + badge + '</span>' : '') + '</a></div>';
        }
        return {
          def: cell(ri('', 'Requests', '10')),
          hov: cell(ri('', 'Requests', '10', 'f-hover'), 'text + fill'),
          sel: cell(ri('aria-current="page"', 'Today', '11'), '3px bar + bold'),
          foc: cell(ri('', 'Requests', '10', 'f-focus'), 'ring 2px'),
          dis: cell(ri('aria-disabled="true"', 'Rules', '', 'dis'), why('Officer only')),
          load: cell(ri('', 'Requests', '◌'), 'badge = ◌'),
          err: cell(ri('', 'Requests', '✕'), 'badge = ✕ · count failed'),
          warn: cell(ri('', 'Rules', '!'), 'badge = ! · draft'),
          ok: NA('badge only for work'),
          empty: cell(ri('', 'Requests', ''), '0 → badge hidden')
        };
      })()
    },
    {
      name: 'Lens tab', sub: 'underline, modified dot',
      c: (function () {
        function lt(attrs, label, extra, cls) {
          return '<div class="lens-wrap"><button type="button" class="lens ' + (cls || '') + '" role="tab" ' + (attrs || 'aria-selected="false"') + '>' + label + (extra || '') + '</button></div>';
        }
        var dot = '<span class="dot" aria-hidden="true">• 2</span>';
        return {
          def: cell(lt('', 'Loot', dot), '• 2 = modified'),
          hov: cell(lt('', 'Loot', dot, 'f-hover'), 'text tone'),
          sel: cell(lt('aria-selected="true"', 'Ranks', dot), '2px underline + bold'),
          foc: cell(lt('', 'Loot', dot, 'f-focus'), 'ring 2px'),
          dis: cell(lt('aria-selected="false" disabled', 'Vault'), why('No Vault data')),
          load: cell(lt('', 'Queue', '<span class="dot">◌</span>'), 'dot = ◌'),
          err: cell(lt('', 'Queue', '<span class="dot">✕</span>'), 'tab = ✕ · load failed'),
          warn: cell(lt('', 'Ranks', '<span class="dot">!</span>'), '! = 1 warning'),
          ok: cell(lt('', 'Ranks', '<span class="dot">✓</span>'), '✓ = adopted'),
          empty: cell(lt('', 'Vault', '<span class="dot">0</span>'), 'tab stays reachable')
        };
      })()
    },
    {
      name: 'Status indicator', sub: 'glyph + word',
      c: {
        def: cell(st('info', 'Info'), 'neutral'),
        hov: cell('<span style="text-decoration:underline;text-decoration-color:var(--border-strong);text-underline-offset:3px">' + st('info', 'Info') + '</span>', 'tooltip names scope'),
        sel: NA('not selectable'),
        foc: cell('<span class="f-focus">' + st('info', 'Info') + '</span>', 'ring on its cell'),
        dis: cell(st('na', 'Unavailable'), 'no source'),
        load: cell(st('load', 'Loading'), 'no spinner'),
        err: cell(st('block', 'Blocking'), 'stops the raid'),
        warn: cell(st('warn', 'Warning'), 'act soon'),
        ok: cell(st('ok', 'Ready'), 'names its scope'),
        empty: cell(st('na', 'No data'), 'never shown as Ready')
      }
    },
    {
      name: 'Disclosure', sub: 'Technical details',
      c: (function () {
        function d(car, label, extra, cls, attrs) {
          return '<div class="disc-wrap"><div class="disc"><button type="button" class="' + (cls || '') + '" ' + (attrs || 'aria-expanded="false"') + '><span class="car" aria-hidden="true">' + car + '</span><span class="t">' + label + '</span>' + (extra ? '<span class="s">' + extra + '</span>' : '') + '</button></div></div>';
        }
        return {
          def: cell(d('▸', 'Technical', '4'), 'collapsed ▸'),
          hov: cell(d('▸', 'Technical', '4', 'f-hover'), 'title tone'),
          sel: cell(d('▾', 'Technical', '4', '', 'aria-expanded="true"'), 'expanded ▾'),
          foc: cell(d('▸', 'Technical', '4', 'f-focus'), 'ring 2px'),
          dis: cell(d('▸', 'Technical', '', '', 'aria-expanded="false" disabled'), why('Nothing recorded')),
          load: cell(d('▸', 'Technical', '◌'), 'fields loading'),
          err: cell(d('▸', 'Technical', '✕'), 'source unreadable'),
          warn: NA('content, not state'),
          ok: NA('content, not state'),
          empty: cell(d('▸', 'Technical', '0'), '0 fields · stays')
        };
      })()
    }
  ];

  /* ---------- build the matrix ---------- */
  var mount = document.getElementById('mx-body');
  var head = document.getElementById('mx-head');
  if (head) {
    head.innerHTML = '<tr><th scope="col" style="padding-left:0">Component</th>' + STATES.map(function (s) { return '<th scope="col">' + s[1] + '</th>'; }).join('') + '</tr>' +
      '<tr class="sig"><th scope="col" style="padding-left:0">Signal without colour</th>' + STATES.map(function (s) { return '<th scope="col">' + s[2] + '</th>'; }).join('') + '</tr>';
  }
  if (mount) {
    var html = ROWS.map(function (r) {
      var tds = STATES.map(function (s) {
        var c = r.c[s[0]];
        return '<td data-state="' + s[0] + '"' + (c.na ? ' class="is-na"' : '') + '><div class="s">' + c.s + '</div>' + (c.n ? '<div class="n">' + c.n + '</div>' : '') + '</td>';
      }).join('');
      return '<tr><th scope="row">' + r.name + '<small>' + r.sub + '</small></th>' + tds + '</tr>';
    }).join('');
    html += '<tr><th scope="row">Banner<small>full width</small></th><td colspan="10" class="span">Banners need the full content width, so all of their states are shown in A2 below (Default · Hover · Focus · Disabled · Loading · Error · Warning · Success · Empty).</td></tr>';
    mount.innerHTML = html;
    /* ?part=2 (used for the second 1280x820 capture) hides the first eight matrix rows: header + Rail item onward + A2 + the top of B */
    if (qs.get('part') === '2') document.body.setAttribute('data-part', '2');
  }

  /* ---------- live protected-action flow ---------- */
  var slot = document.getElementById('live-slot');
  var start = document.getElementById('live-start');
  if (slot && start && window.D && window.D.Flow) {
    start.addEventListener('click', function () {
      window.D.Flow.start(slot, {
        title: 'Grant Dibs · Seraphine',
        note: 'Protected action · Officer authority checked (Permissions.Evaluate) · recorded in the ledger.',
        fields: [{ id: 'n', label: 'Dibs', value: 1, min: 1, max: 5 }],
        confirm: 'Confirm grant',
        onConfirm: function (v) { return 'Granted ' + v.n + ' Dib to Seraphine · reason recorded in the ledger (prototype: nothing was saved).'; }
      });
    });
  }
})();
