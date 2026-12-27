/* Concept C prototype — shared command bar + palette (vanilla JS, offline). Viewer = Maelor (Officer). */
(function () {
  var win = document.querySelector('.win');
  var input = document.getElementById('cmd');
  if (!win || !input) return;

  var GM = 'Guild Master only';
  var D = [
    { g: 'Views', k: '▸', t: 'Overview', h: 'Home', u: 'dashboard.html' },
    { g: 'Views', k: '▸', t: 'Needs reconciliation', h: 'Saved view', c: '27', gl: '!', cl: 'warn', u: 'dibs-admin.html' },
    { g: 'Views', k: '▸', t: 'Pending decisions', h: 'Saved view', c: '10', gl: 'i', cl: 'info', u: 'dibs-admin.html' },
    { g: 'Views', k: '▸', t: 'Open tickets', h: 'Saved view', c: '3', gl: 'i', cl: 'info', u: 'dibs-admin.html' },
    { g: 'Views', k: '▸', t: 'Blocked checks', h: 'Saved view', c: '1', gl: '✕', cl: 'danger', u: 'dashboard.html' },
    { g: 'Views', k: '▸', t: 'Rules: Ranks', h: 'Open tab', u: 'guild-rules.html' },
    { g: 'Commands', k: '>', t: 'Run readiness check', h: 'Checks', kw: 'needs attention', u: 'dashboard.html' },
    { g: 'Commands', k: '>', t: 'Open Rank Rules', h: 'Blocking', gl: '✕', cl: 'danger', kw: 'needs publishing', u: 'guild-rules.html' },
    { g: 'Commands', k: '>', t: 'Resynchronize guild', h: 'Sync', kw: 'needs sync peers', u: 'dashboard.html' },
    { g: 'Commands', k: '>', t: 'Review pending Pre-Dibs', h: '5 waiting', kw: 'confirm', u: 'dibs-admin.html' },
    { g: 'Commands', k: '>', t: 'Grant Dib…', h: 'Opens confirmation', tag: 'requires reason', prot: 1, kw: 'give add' },
    { g: 'Commands', k: '>', t: 'Reconcile selected', h: 'Publish Rank Rules first', off: 1, kw: 'reconcile' },
    { g: 'Commands', k: '>', t: 'Set Veteran starting Dibs 2', h: 'Edits local draft', kw: 'rank rules', u: 'guild-rules.html' },
    { g: 'Commands', k: '>', t: 'Adopt Loot Rules', h: GM, off: 1, kw: 'policy' },
    { g: 'Commands', k: '>', t: 'Restore backup', h: GM, off: 1, kw: 'needs recovery' },
    { g: 'Players', k: '@', t: 'Brisa-Stormrage', h: 'Veteran · Needs action', kw: 'needs action', u: 'dibs-admin.html' },
    { g: 'Players', k: '@', t: 'Dunmar-Stormrage', h: 'Veteran · Needs action', kw: 'needs action', u: 'dibs-admin.html' },
    { g: 'Players', k: '@', t: 'Jorun-Stormrage', h: 'Veteran · Needs action', kw: 'needs action', u: 'dibs-admin.html' },
    { g: 'Players', k: '@', t: 'Lyssa-Stormrage', h: 'Veteran · Needs action', kw: 'needs action', u: 'dibs-admin.html' },
    { g: 'Players', k: '@', t: 'Seraphine-Stormrage', h: 'Veteran · Needs action', kw: 'needs action', u: 'dibs-admin.html' },
    { g: 'Players', k: '@', t: 'Caldrith-Stormrage', h: 'Member · Aligned', u: 'dibs-admin.html' },
    { g: 'Players', k: '@', t: 'Garnet-Zul\'jin', h: 'Member · Needs action', kw: 'needs action', u: 'dibs-admin.html' },
    { g: 'Items', k: '#', t: 'Radiant Vanguard Helm', h: 'Heroic · 3 Pre-Dibs', u: 'dibs-admin.html' },
    { g: 'Items', k: '#', t: 'Gloaming Edge', h: 'Heroic · 1 Pre-Dib', u: 'dibs-admin.html' },
    { g: 'Items', k: '#', t: 'Voidcaller\'s Vestments', h: 'Heroic · 2 Pre-Dibs', u: 'dibs-admin.html' },
    { g: 'Rules', k: '≡', t: 'Rank Rules draft', h: 'Local draft — needs publishing', kw: 'needs', u: 'guild-rules.html' },
    { g: 'Rules', k: '≡', t: 'Rank 3 Veteran — Starting Dibs', h: '2 · modified', u: 'guild-rules.html' },
    { g: 'Rules', k: '≡', t: 'Pre-Dibs — Request mode', h: 'Wild Open', u: 'guild-rules.html' },
    { g: 'Rules', k: '≡', t: 'Announcements — Public channel', h: 'Guild', u: 'guild-rules.html' }
  ];
  var ORDER = ['Views', 'Commands', 'Players', 'Items', 'Rules'];
  var CAP = { Views: 4, Commands: 4, Players: 2, Items: 2, Rules: 2 };
  var PFX = { '>': 'Commands', '@': 'Players', '#': 'Items' };

  var scrim = document.createElement('div'); scrim.className = 'scrim'; scrim.hidden = true;
  var pal = document.createElement('div'); pal.className = 'palette'; pal.hidden = true;
  pal.setAttribute('role', 'listbox'); pal.setAttribute('aria-label', 'Command palette');
  win.appendChild(scrim); win.appendChild(pal);

  var flat = [], sel = 0, kbd = document.querySelector('.field kbd');

  function esc(s) { return s.replace(/&/g, '&amp;').replace(/</g, '&lt;'); }
  function hit(t, q) {
    var i = q ? t.toLowerCase().indexOf(q.toLowerCase()) : -1;
    if (i < 0) return esc(t);
    return esc(t.slice(0, i)) + '<span class="hit">' + esc(t.slice(i, i + q.length)) + '</span>' + esc(t.slice(i + q.length));
  }

  function search(raw) {
    var q = raw.trim(), only = null;
    if (q && PFX[q.charAt(0)]) { only = PFX[q.charAt(0)]; q = q.slice(1).trim(); }
    if (q.charAt(0) === '/') return { filter: q.slice(1).trim(), q: q, groups: [] };
    var toks = q.toLowerCase().split(/\s+/).filter(Boolean);
    var out = ORDER.map(function (g) {
      if (only && g !== only) return null;
      var all = D.filter(function (e) {
        if (e.g !== g) return false;
        var hay = (e.t + ' ' + (e.kw || '')).toLowerCase();
        return toks.every(function (x) { return hay.indexOf(x) > -1; });
      });
      if (!all.length) return null;
      return { g: g, all: all.length, rows: all.slice(0, q ? CAP[g] : (g === 'Commands' ? 4 : 3)) };
    }).filter(Boolean);
    return { q: q, groups: out };
  }

  function render() {
    var r = search(input.value), html = '', n = 0;
    flat = [];
    var privates = [];
    if (r.filter !== undefined) {
      html = '<div class="pal-g">Filter current view</div><div class="res sel" data-i="0"><span class="k">/</span><span class="t">Filter this list for “' + esc(r.filter) + '”</span><span class="en">↵</span></div>';
      flat = [{}];
    } else if (!r.groups.length) {
      html = '<div class="pal-empty"><span class="g mut">○</span> No results for “' + esc(r.q) + '”. Try <kbd>&gt;</kbd> for commands or <kbd>@</kbd> for players.</div>';
    } else {
      r.groups.forEach(function (gr) {
        var more = gr.all > gr.rows.length ? (gr.rows.length + ' of ' + gr.all) : String(gr.all);
        html += '<div class="pal-g">' + gr.g + '<em>' + more + '</em></div>';
        gr.rows.forEach(function (e) {
          var i = n++;
          flat.push(e);
          var cls = 'res' + (e.off ? ' off' : '');
          var right = e.off
            ? '<span class="h"><span class="g">○</span>' + esc(e.h) + '</span>'
            : (e.tag ? '<span class="tag warn">' + e.tag + '</span>' : '') + (e.c ? '' : '<span class="h">' + (e.gl ? '<span class="g ' + e.cl + '">' + e.gl + '</span>' : '') + esc(e.h) + '</span>');
          var cnt = e.c ? '<span class="h">' + esc(e.h) + '</span><span class="cnt ' + e.cl + '">' + e.gl + ' ' + e.c + '</span>' : '';
          html += '<div class="' + cls + '" data-i="' + i + '" role="option"' + (e.off ? ' aria-disabled="true"' : '') + '><span class="k">' + e.k + '</span><span class="t">' + hit(e.t, r.q) + '</span>' + right + cnt + '<span class="en"></span></div>';
        });
      });
    }
    var first = flat.findIndex(function (e) { return !e.off; });
    if (sel >= flat.length || (flat[sel] && flat[sel].off)) sel = Math.max(first, 0);
    pal.innerHTML =
      '<div class="pal-top"><div class="pfx"><span><kbd>&gt;</kbd>command</span><span><kbd>@</kbd>player</span><span><kbd>#</kbd>item</span><span><kbd>/</kbd>filter</span></div>' +
      '<span class="perm"><span class="g ok">✓</span>Permission filter: Officer</span></div>' +
      '<div class="pal-body">' + html + '</div>' +
      '<div class="pal-foot"><span class="g info">i</span><span id="palnote">Accounting actions open a confirmation step</span><span class="keys"><span><kbd>↑↓</kbd>select</span><span><kbd>Enter</kbd>open</span><span><kbd>Esc</kbd>close</span></span></div>';
    paint();
  }

  function paint() {
    var rows = pal.querySelectorAll('.res');
    rows.forEach(function (el) {
      var on = +el.getAttribute('data-i') === sel && !el.classList.contains('off');
      el.classList.toggle('sel', on);
      var en = el.querySelector('.en'); if (en) en.textContent = on ? '↵' : '';
    });
  }

  function open() {
    if (!pal.hidden) return;
    pal.hidden = false; scrim.hidden = false;
    if (kbd) kbd.textContent = 'Esc';
    render();
  }
  function close() {
    pal.hidden = true; scrim.hidden = true;
    if (kbd) kbd.textContent = 'Ctrl+K';
    input.blur();
  }
  function move(d) {
    var i = sel;
    do { i += d; } while (flat[i] && flat[i].off);
    if (flat[i]) { sel = i; paint(); }
  }
  function run(i) {
    var e = flat[i];
    if (!e || e.off) return;
    if (e.prot) { document.getElementById('palnote').innerHTML = '<b>Opening the confirmation step…</b> authorization → reason (required) → confirm. Nothing is granted from here.'; return; }
    if (e.u) location.href = e.u;
  }

  input.addEventListener('focus', open);
  input.addEventListener('click', open);
  input.addEventListener('input', function () { open(); sel = 0; render(); });
  input.addEventListener('keydown', function (ev) {
    if (ev.key === 'ArrowDown') { ev.preventDefault(); move(1); }
    else if (ev.key === 'ArrowUp') { ev.preventDefault(); move(-1); }
    else if (ev.key === 'Enter') { ev.preventDefault(); run(sel); }
    else if (ev.key === 'Escape') { ev.preventDefault(); close(); }
  });
  pal.addEventListener('mousedown', function (ev) {
    var row = ev.target.closest('.res');
    ev.preventDefault();
    if (!row) return;
    sel = +row.getAttribute('data-i'); paint(); run(sel);
  });
  scrim.addEventListener('mousedown', function (ev) { ev.preventDefault(); close(); });
  document.addEventListener('keydown', function (ev) {
    if ((ev.ctrlKey || ev.metaKey) && ev.key.toLowerCase() === 'k') { ev.preventDefault(); input.focus(); open(); }
  });
  document.querySelectorAll('[data-open-palette]').forEach(function (a) {
    a.addEventListener('click', function (ev) { ev.preventDefault(); input.focus(); open(); });
  });

  var p = new URLSearchParams(location.search);
  if (p.get('palette') === '1') {
    if (p.get('q')) input.value = p.get('q');
    input.focus(); open();
  }
})();
