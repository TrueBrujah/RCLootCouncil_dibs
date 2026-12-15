/*
 * Concept D · shared behaviour (prototype only — HTML/JS is for concept evaluation, not the addon technology).
 * Requires data.js (window.DDATA) loaded first. Exposes window.D.
 *
 * ──────────────────────────────── DOCUMENTED API ────────────────────────────────
 * Page skeleton:  <div class="stage"><div class="proto" id="proto"></div><div class="window" id="win" …> … </div></div>
 *                 <script src="data.js"></script><script src="d.js"></script>   then   D.init({page:'players', …})
 *
 * URL params   ?w=990|1200  (default 1200; window is exactly W × 760, data-tier = comfortable iff W ≥ 1100)
 *              ?role=officer|gm (default officer)      ?state=loading|empty|error (honoured by D.List.render)
 * URL hash     #sel=<subject id>  #panel=hidden|docked|focused  #lens=<id>  #group=<id>   (joined with &)
 *              D.hash.<key> holds the parsed hash at load; D.init handles sel + panel itself; pages read lens/group.
 *
 * (a) D.W, D.tier ('compact'|'comfortable'), D.contentW  — set on <html style=--w> and #win[data-tier].
 * (b) D.role ('officer'|'gm'), D.viewer, D.isGM(), D.setRole(r). Mark any element  data-gm-only  (optional value =
 *     reason text, default "Guild Master only"): officers get it disabled + a visible ".why" reason; GM gets it enabled.
 *     D.applyRole(root) re-applies to dynamically created nodes (Panel does this for you).
 * (c) D.Panel  — .select(subject[, {keepMode:true}]) resets the stack · .push(subject) / .back() (stack; 2 breadcrumb levels shown) ·
 *     .hide() · .focus() (panel replaces list, "← Back to list") · .dock() · .state() · .current() · .rootKey() · .refresh().
 *     Auto-Focused while contentW < 820. State is per page load only. subject = {type,id} or an id string
 *     ('R-1042','RC-0431','PD-02','chk-rank-rules','status-sync','Seraphine'). Events: D.on('panel', fn), D.on('data', fn).
 * (d) D.Subjects.register(type, fn(id) → descriptor). Built-in: check, predib, award, ticket, player, status.
 *     Descriptor = { typeLabel, crumb, name, state:{kind,word},
 *       needs:{ text, primary:{label, gmOnly?, disabled?:'reason', flow?, run?, href?} | null },
 *       facts:[[key, value]],  value = string | {link:{subject,label}} | {href,label} | {state:{kind,word}} | Node,
 *       actions:[{label, variant?:'secondary'|'tertiary', gmOnly?, disabled?:'reason', flow?, run?, href?}],
 *       recent:[{when,text}], tech:[[key,value]] }                            → always rendered as the same 6 sections.
 * (e) D.Flow.start(slotEl, {title, note, fields?:[{id,label,value,min,max}], confirm, danger?, onConfirm(values)→resultText})
 *     = authorization note → REQUIRED reason → Confirm (disabled until reason typed) → confirmation result.
 *     In descriptors just give  flow:{…}  on an action; the Panel hosts the flow inline and logs the result.
 * (f) D.Group.control({label,options:[{id,label}],value,onChange}) → node ·  D.Group.collapsed[id] (collapsible headers
 *     rendered by D.List).   D.List.render(container, {columns, groups|rows, selected, onSelect, onContext, state, empty})
 *     columns:[{key,label,w:'112px'|'1fr',align:'right',min:'comfortable'}]; key 'state' renders row.state glyph+word.
 *     group:{id,title,count,level:1|2,glyph:{kind},note,rows|groups,empty:'text'}; row:{key,subject,state,cells:{col:str|Node|[…]},strong}
 *     D.List.setSelected(container,key) · D.List.refresh(container) · D.empty({title,context,action}) · D.banner({kind,text,action})
 *     D.disclosure(title, summary, node, open) · D.Menu.open(x,y,[{label,run,disabled:'why'}]) · D.Modal.open({title,body,actions})
 * (g) D.Proto.mount(el,{page,extras:[{label,options,value,onChange}]}) — strip OUTSIDE the window (pages, width, role, extras).
 * (h) D.Find — subject-only search (players, tickets, pre-Dibs, awards). D.Find.route maps subject kind → page; choosing a
 *     result navigates with D.go(page,'sel=<id>'). Requests page does not exist yet, so tickets/pre-Dibs/awards route to
 *     dashboard.html; change D.Find.route['Ticket'] etc. when requests.html exists.
 * Status model: D.Status.summary() (four domains + counts), .mountStrip(el), .mountChip(btn), .recheck().
 * Shared chrome: D.init wires #foot-ctx, #foot-primary, #foot-result, #sevchip, #find, .rail badges ([data-count]).
 * Events/utilities: D.on/D.emit · D.el(tag,attrs,kids) · D.state(st) · D.go(page,hash) · D.search(overrides) · D.Log.
 */
(function () {
  'use strict';

  var DATA = window.DDATA;
  var D = window.D = { data: DATA };
  var win = null;

  /* ───────────────────────── utilities ───────────────────────── */
  function el(tag, attrs, kids) {
    var n = document.createElement(tag);
    if (attrs) {
      Object.keys(attrs).forEach(function (k) {
        var v = attrs[k];
        if (v === null || v === undefined || v === false) return;
        if (k === 'class') n.className = v;
        else if (k === 'text') n.textContent = v;
        else if (k === 'on') Object.keys(v).forEach(function (e) { n.addEventListener(e, v[e]); });
        else n.setAttribute(k, v === true ? '' : v);
      });
    }
    return append(n, kids);
  }
  function append(n, kids) {
    if (kids === null || kids === undefined || kids === false) return n;
    if (!Array.isArray(kids)) kids = [kids];
    kids.forEach(function (c) {
      if (c === null || c === undefined || c === false) return;
      if (Array.isArray(c)) append(n, c);
      else n.appendChild(c.nodeType ? c : document.createTextNode(String(c)));
    });
    return n;
  }
  function clear(n) { while (n.firstChild) n.removeChild(n.firstChild); return n; }
  function $(s, r) { return (r || document).querySelector(s); }
  function $$(s, r) { return Array.prototype.slice.call((r || document).querySelectorAll(s)); }
  D.el = el; D.$ = $; D.$$ = $$; D.clear = clear;

  var handlers = {};
  D.on = function (evt, fn) { (handlers[evt] = handlers[evt] || []).push(fn); };
  D.emit = function (evt, a) { (handlers[evt] || []).slice().forEach(function (fn) { fn(a); }); };

  var GLYPH = { ok: '✓', warn: '!', block: '✕', info: 'i', pend: '●', na: '○', load: '◌' };
  D.state = function (st) {
    return el('span', { class: 'st st-' + st.kind }, [
      el('span', { class: 'g', 'aria-hidden': 'true', text: GLYPH[st.kind] }),
      el('span', { class: 'w', text: st.word })
    ]);
  };

  /* ───────────────────────── params, tier, role ───────────────────────── */
  var qs = new URLSearchParams(location.search);
  var W = parseInt(qs.get('w'), 10);
  if (!(W >= 760 && W <= 1400)) W = 1200;
  D.W = W;
  D.tier = W >= 1100 ? 'comfortable' : 'compact';
  D.contentW = W - 2 - (D.tier === 'comfortable' ? 128 : 96);
  D.role = qs.get('role') === 'gm' ? 'gm' : 'officer';
  D.params = { state: qs.get('state') };
  D.page = 'dashboard';
  D.hash = {};
  D.isGM = function () { return D.role === 'gm'; };

  function parseHash() {
    var out = {};
    location.hash.replace(/^#/, '').split('&').forEach(function (p) {
      if (!p) return;
      var i = p.indexOf('=');
      if (i > 0) out[p.slice(0, i)] = decodeURIComponent(p.slice(i + 1));
    });
    return out;
  }

  D.search = function (over) {
    over = over || {};
    var p = [];
    p.push('w=' + (over.w || D.W));
    p.push('role=' + (over.role || D.role));
    if (D.params.state) p.push('state=' + D.params.state);
    return '?' + p.join('&');
  };
  D.go = function (page, hash) {
    var cur = location.pathname.split('/').pop();
    if (cur === page) { location.hash = hash || ''; applyHash(); }
    else location.href = page + D.search() + (hash ? '#' + hash : '');
  };
  function fixLinks() {
    $$('a[data-href]').forEach(function (a) {
      var h = a.getAttribute('data-href'), i = h.indexOf('#');
      a.setAttribute('href', (i < 0 ? h : h.slice(0, i)) + D.search() + (i < 0 ? '' : h.slice(i)));
    });
  }

  D.fixLinks = fixLinks;
  D.applyRole = function (root) {
    $$('[data-gm-only]', root || win).forEach(function (n) {
      var next = n.nextElementSibling, has = next && next.classList.contains('why-gm');
      if (D.role === 'gm') {
        n.disabled = false; n.removeAttribute('aria-disabled');
        if (has) next.parentNode.removeChild(next);
      } else {
        n.disabled = true; n.setAttribute('aria-disabled', 'true');
        if (!has) n.parentNode.insertBefore(el('span', { class: 'why why-gm', text: n.getAttribute('data-gm-only') || 'Guild Master only' }), n.nextSibling);
      }
    });
  };

  D.setRole = function (role) {
    D.role = role === 'gm' ? 'gm' : 'officer';
    D.viewer = DATA.viewers[D.role];
    win.setAttribute('data-role', D.role);
    try { history.replaceState(null, '', D.search() + location.hash); } catch (e) { /* file:// restrictions */ }
    fixLinks();
    chrome();
    D.Panel.refresh(true);
    D.applyRole(win);
    $$('.proto [data-role-btn]').forEach(function (b) { b.setAttribute('aria-pressed', String(b.getAttribute('data-role-btn') === D.role)); });
    D.emit('role', D.role);
  };

  /* ───────────────────────── clock + log (prototype session only) ───────────────────────── */
  var clockMin = 0;
  D.clock = function () { clockMin += 1; return '11-02 19:' + (20 + clockMin); };
  D.Log = {
    _l: {},
    add: function (key, text) { (this._l[key] = this._l[key] || []).unshift({ when: D.clock(), text: text }); },
    get: function (key) { return this._l[key] || []; }
  };
  function recent(key, base) { return D.Log.get(key).concat(base || []).slice(0, 4); }

  /* ───────────────────────── status model (four domains) ───────────────────────── */
  var OPEN_TICKET = { 'Open': 1, 'Under review': 1, 'Need information': 1 };
  D.open = {
    predibs: function () { return DATA.predibs.filter(function (p) { return p.status === 'Pending'; }); },
    awards: function () { return DATA.awards.filter(function (a) { return a.status === 'Pending'; }); },
    tickets: function () { return DATA.tickets.filter(function (t) { return OPEN_TICKET[t.status]; }); },
    blocking: function () { return DATA.checks.filter(function (c) { return c.domain === 'readiness' && c.severity === 'blocking' && !c.resolved; }); },
    warnings: function () { return DATA.checks.filter(function (c) { return c.domain === 'readiness' && c.severity === 'warning' && !c.resolved; }); }
  };

  D.Status = {
    summary: function () {
      var rc = DATA.checks.filter(function (c) { return c.domain === 'readiness'; });
      var passed = rc.filter(function (c) { return c.resolved || c.severity === 'ok' || c.severity === 'info'; }).length;
      var b = D.open.blocking().length, w = D.open.warnings().length;
      var decisions = D.open.predibs().length + D.open.awards().length + D.open.tickets().length;
      var needs = b + decisions;
      var s = DATA.sync, d = DATA.statusDomains;
      var rdy = b > 0 ? { kind: 'block', word: passed + ' of ' + rc.length + ' checks · ' + b + ' blocking' }
        : w > 0 ? { kind: 'warn', word: passed + ' of ' + rc.length + ' checks · ' + w + ' warning' + (w > 1 ? 's' : '') }
        : { kind: 'ok', word: passed + ' of ' + rc.length + ' checks passed' };
      return {
        blocking: b, warnings: w, decisions: decisions, needs: needs, passed: passed, total: rc.length,
        awards: D.open.awards().length, predibs: D.open.predibs().length, tickets: D.open.tickets().length,
        domains: [
          { id: 'system', label: d.system.label, scope: d.system.scope, state: { kind: 'ok', word: 'Data valid' } },
          { id: 'sync', label: d.sync.label, scope: d.sync.scope, state: { kind: 'ok', word: 'Ready · ' + s.online + ' of ' + s.total + ' online' } },
          { id: 'readiness', label: d.readiness.label, scope: d.readiness.scope, state: rdy },
          { id: 'needs', label: d.needs.label, scope: d.needs.scope, state: needs > 0 ? { kind: 'pend', word: needs + ' to decide' } : { kind: 'ok', word: 'Nothing waiting' } }
        ]
      };
    },
    recheck: function () {
      var t = '19:' + (21 + clockMin);
      clockMin += 1;
      Object.keys(DATA.statusDomains).forEach(function (k) { DATA.statusDomains[k].lastChecked = t; });
      var s = D.Status.summary();
      var msg = 'Checked ' + t + ' · ' + s.passed + ' of ' + s.total + ' passed · ' + s.blocking + ' blocking';
      var fr = $('#foot-result');
      if (fr) fr.textContent = '✓ ' + msg;
      D.emit('data');
      return msg + '.';
    },
    mountStrip: function (box) {
      function draw() {
        var s = D.Status.summary(), cur = D.Panel.rootKey();
        clear(box);
        s.domains.forEach(function (d) {
          var v = d.id === 'needs' && d.state.kind === 'pend'
            ? el('span', { class: 'v' }, [el('b', { text: String(s.needs) }), ' to decide'])
            : el('span', { class: 'v' }, D.state(d.state));
          box.appendChild(el('button', {
            class: 'cell', type: 'button', 'data-domain': d.id,
            'aria-pressed': String(cur === 'status:' + d.id),
            title: d.label + ' — ' + d.scope + ': ' + d.state.word,
            on: { click: function () { D.Panel.select('status-' + d.id); } }
          }, [el('span', { class: 'k' }, [d.label, d.id === 'needs' ? '' : el('span', { class: 'sc', text: ' · ' + d.scope })]), v]));
        });
      }
      draw();
      D.on('data', draw); D.on('panel', draw);
    },
    mountChip: function (btn) {
      function draw() {
        var s = D.Status.summary();
        var k = s.blocking ? 'blocking' : s.warnings ? 'warning' : 'ok';
        var g = k === 'blocking' ? '✕' : k === 'warning' ? '!' : '✓';
        var t = k === 'blocking' ? s.blocking + ' blocking' : k === 'warning' ? s.warnings + ' warning' + (s.warnings > 1 ? 's' : '') : 'No issues';
        btn.setAttribute('data-sev', k);
        btn.setAttribute('aria-pressed', String(D.Panel.rootKey() === 'status:all'));
        clear(btn);
        append(btn, [el('span', { class: 'g', 'aria-hidden': 'true', text: g }), el('span', { text: t }), el('span', { class: 'caret', 'aria-hidden': 'true', text: '▾' })]);
      }
      btn.addEventListener('click', function () { D.Panel.select('status-all'); });
      draw();
      D.on('data', draw); D.on('panel', draw);
    }
  };

  function chrome() {
    var v = D.viewer, c = DATA.context;
    var fc = $('#foot-ctx');
    if (fc) fc.textContent = v.short + ' · ' + v.roleLabel + ' · Ledger ' + c.ledger + ' · v' + c.addon + ' · Sync ready';
    var s = D.Status.summary();
    $$('[data-count]').forEach(function (n) {
      var k = n.getAttribute('data-count'), val = k === 'today' ? s.needs : k === 'requests' ? s.decisions : 0;
      n.textContent = String(val);
      n.hidden = !val;
    });
  }

  /* ───────────────────────── generic widgets ───────────────────────── */
  D.empty = function (o) {
    return el('div', { class: 'empty' }, [
      el('div', { class: 'e-title' }, o.kind ? D.state({ kind: o.kind, word: o.title }) : o.title),
      o.context ? el('div', { class: 'e-ctx', text: o.context }) : null,
      o.action ? el('button', { class: 'btn', type: 'button', on: { click: o.action.run } }, o.action.label) : null
    ]);
  };
  D.banner = function (o) {
    return el('div', { class: 'banner b-' + (o.kind || 'info') }, [
      D.state({ kind: o.kind === 'warn' ? 'warn' : o.kind === 'block' ? 'block' : 'info', word: o.word || '' }),
      el('span', { class: 'grow', text: o.text }),
      o.action ? el('button', { class: 'btn', type: 'button', on: { click: o.action.run } }, o.action.label) : null
    ]);
  };
  D.disclosure = function (title, summary, content, open) {
    var body = el('div', { class: 'disc-body' }, content);
    var car = el('span', { class: 'car', 'aria-hidden': 'true' });
    var btn = el('button', { type: 'button', 'aria-expanded': 'false' }, [car, el('span', { class: 't', text: title }), summary ? el('span', { class: 's', text: summary }) : null]);
    function set(o) { body.hidden = !o; car.textContent = o ? '▾' : '▸'; btn.setAttribute('aria-expanded', String(o)); }
    btn.addEventListener('click', function () { set(body.hidden); D.emit('disc', !body.hidden); });
    set(!!open);
    return el('div', { class: 'disc' }, [btn, body]);
  };

  D.Group = {
    collapsed: {},
    control: function (o) {
      var seg = el('div', { class: 'seg', role: 'group', 'aria-label': o.label });
      o.options.forEach(function (op) {
        seg.appendChild(el('button', {
          type: 'button', 'aria-pressed': String(op.id === o.value),
          on: { click: function () { $$('button', seg).forEach(function (b) { b.setAttribute('aria-pressed', String(b === this)); }, this); o.onChange(op.id); } }
        }, op.label));
      });
      return el('span', { class: 'ctl', style: 'display:inline-flex;align-items:center;gap:8px' }, [el('span', { text: o.label }), seg]);
    }
  };

  /* ───────────────────────── list ───────────────────────── */
  D.List = {
    render: function (box, spec) {
      box._spec = spec;
      var scroller = box.parentNode, top = scroller ? scroller.scrollTop : 0;
      clear(box);
      box.classList.add('list');
      var st = spec.state || D.params.state;
      if (st === 'loading') { box.appendChild(D.empty({ kind: 'load', title: 'Loading ' + (spec.noun || 'list') + '…', context: spec.loadingContext || 'WoW sends this data after login. Nothing is lost.' })); return; }
      if (st === 'error') { box.appendChild(D.empty({ kind: 'block', title: (spec.noun ? spec.noun[0].toUpperCase() + spec.noun.slice(1) : 'List') + ' could not be read', context: spec.errorContext || 'The source module reported an error. Your data is unchanged.', action: { label: 'Try again', run: function () { D.params.state = null; D.List.refresh(box); } } })); return; }
      if (st === 'empty') { box.appendChild(D.empty(spec.empty || { title: 'Nothing to show', context: 'No subjects match.' })); return; }

      var cols = spec.columns.filter(function (c) { return !(c.min === 'comfortable' && D.tier !== 'comfortable'); });
      box.style.setProperty('--cols', cols.map(function (c) { return c.w; }).join(' '));
      var head = el('div', { class: 'l-head', role: 'row' });
      cols.forEach(function (c) { head.appendChild(el('div', { class: 'c ' + colCls(c), role: 'columnheader', text: c.label || '' })); });
      box.appendChild(head);

      var body = el('div', { class: 'l-body', role: 'rowgroup' });
      function colCls(c) { return (c.align === 'right' ? 'c-num ' : c.align === 'center' ? 'c-center ' : '') + (c.cls || '') + ' c-' + c.key; }
      function row(r) {
        var n = el('div', {
          class: 'row' + (r.strong ? ' strong' : ''), role: 'row', tabindex: '0', 'data-key': r.key,
          'aria-selected': String(r.key === spec.selected),
          on: {
            click: function () { spec.onSelect && spec.onSelect(r); },
            keydown: function (e) {
              if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); spec.onSelect && spec.onSelect(r); }
              else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
                e.preventDefault();
                var rows = $$('.row', box), i = rows.indexOf(n) + (e.key === 'ArrowDown' ? 1 : -1);
                if (rows[i]) { rows[i].focus(); rows[i].click(); }
              }
            },
            contextmenu: function (e) { if (spec.onContext) { e.preventDefault(); spec.onContext(r, e); } }
          }
        });
        cols.forEach(function (c) {
          var v = c.key === 'state' && r.state ? D.state(r.state) : r.cells && r.cells[c.key];
          n.appendChild(el('div', { class: 'c ' + colCls(c), role: 'gridcell' }, v));
        });
        return n;
      }
      function group(g) {
        var col = !!D.Group.collapsed[g.id];
        var wrap = el('div', { class: 'grp l' + (g.level || 1), 'data-gid': g.id });
        var h = el('button', {
          class: 'grp-h', type: 'button', 'aria-expanded': String(!col),
          on: { click: function () { D.Group.collapsed[g.id] = !col; D.List.refresh(box); } }
        }, [
          el('span', { class: 'car', 'aria-hidden': 'true', text: col ? '▸' : '▾' }),
          g.glyph && g.count ? D.state({ kind: g.glyph.kind, word: '' }) : null,
          el('span', { class: 't', text: g.title }),
          el('span', { class: 'n', text: String(g.count) }),
          g.note ? el('span', { class: 'note', text: '· ' + g.note }) : null
        ]);
        wrap.appendChild(h);
        if (!col) {
          if (g.groups) g.groups.forEach(function (s) { wrap.appendChild(group(s)); });
          else if (g.rows && g.rows.length) g.rows.forEach(function (r) { wrap.appendChild(row(r)); });
          else if (g.empty) wrap.appendChild(el('div', { class: 'grp-empty', text: g.empty }));
        }
        return wrap;
      }
      if (spec.groups) spec.groups.forEach(function (g) { body.appendChild(group(g)); });
      else spec.rows.forEach(function (r) { body.appendChild(row(r)); });
      box.appendChild(body);
      if (spec.foot) box.appendChild(el('div', { class: 'l-foot', text: spec.foot }));
      if (scroller) scroller.scrollTop = top;
    },
    refresh: function (box) { this.render(box, box._spec); },
    setSelected: function (box, key) {
      if (box._spec) box._spec.selected = key;
      $$('.row', box).forEach(function (r) { r.setAttribute('aria-selected', String(r.getAttribute('data-key') === key)); });
    }
  };

  /* ───────────────────────── menu + modal ───────────────────────── */
  D.Menu = {
    node: null,
    close: function () { if (this.node) { this.node.parentNode.removeChild(this.node); this.node = null; } },
    open: function (x, y, items) {
      this.close();
      var wr = win.getBoundingClientRect();
      var m = el('div', { class: 'menu', role: 'menu' });
      items.forEach(function (it) {
        m.appendChild(el('button', { type: 'button', role: 'menuitem', disabled: !!it.disabled, on: { click: function () { D.Menu.close(); it.run && it.run(); } } },
          [it.label, it.disabled ? el('span', { class: 'why', text: it.disabled }) : null]));
      });
      win.appendChild(m);
      m.style.left = Math.max(4, Math.min(x - wr.left, wr.width - m.offsetWidth - 4)) + 'px';
      m.style.top = Math.max(4, Math.min(y - wr.top, wr.height - m.offsetHeight - 4)) + 'px';
      this.node = m;
      var first = $('button:not([disabled])', m); if (first) first.focus();
    }
  };
  document.addEventListener('mousedown', function (e) { if (D.Menu.node && !D.Menu.node.contains(e.target)) D.Menu.close(); });

  D.Modal = {
    node: null,
    close: function () { if (this.node) { this.node.parentNode.removeChild(this.node); this.node = null; } },
    open: function (o) {
      this.close();
      var acts = el('div', { class: 'm-actions' });
      (o.actions || []).forEach(function (a) {
        acts.appendChild(el('button', { type: 'button', class: 'btn' + (a.variant === 'primary' ? ' btn-primary' : a.variant === 'tertiary' ? ' btn-tertiary' : ''), disabled: !!a.disabled,
          on: { click: function () { if (a.close !== false) D.Modal.close(); a.run && a.run(); } } }, a.label));
      });
      var m = el('div', { class: 'modal', role: 'dialog', 'aria-modal': 'true', 'aria-label': o.title }, [el('h2', { text: o.title }), typeof o.body === 'string' ? el('div', { class: 'muted', text: o.body }) : o.body, acts]);
      this.node = el('div', { class: 'scrim' }, m);
      win.appendChild(this.node);
      var f = $('.btn-primary', m) || $('button', m); if (f) f.focus();
    }
  };

  /* ───────────────────────── protected-action inline flow ───────────────────────── */
  D.Flow = {
    start: function (slot, spec) {
      clear(slot);
      var uid = 'f' + Math.floor(Math.random() * 1e6);
      var vals = {};
      var reason = el('textarea', { class: 'field', id: uid, rows: '3', 'aria-describedby': uid + 'h', placeholder: 'Why is this being done? Recorded in the ledger.' });
      var confirm = el('button', { type: 'button', class: 'btn btn-primary', disabled: true }, spec.confirm || 'Confirm');
      var hint = el('span', { class: 'why', id: uid + 'h', text: 'Enter a reason to enable Confirm.' });
      var cancel = el('button', { type: 'button', class: 'btn btn-tertiary' }, 'Cancel');
      var fields = el('div', { class: 'f-fields' });
      (spec.fields || []).forEach(function (f) {
        var inp = el('input', { class: 'field', id: uid + f.id, type: 'number', value: f.value, min: f.min, max: f.max });
        vals[f.id] = inp;
        fields.appendChild(el('div', null, [el('label', { class: 'label', for: uid + f.id, text: f.label }), inp]));
      });
      reason.addEventListener('input', function () {
        var ok = reason.value.trim().length >= 3;
        confirm.disabled = !ok; hint.hidden = ok;
      });
      cancel.addEventListener('click', function () { clear(slot); spec.onCancel && spec.onCancel(); });
      confirm.addEventListener('click', function () {
        var out = { reason: reason.value.trim() };
        Object.keys(vals).forEach(function (k) { out[k] = Number(vals[k].value); });
        var msg = spec.onConfirm ? spec.onConfirm(out) : null;
        if (spec.afterConfirm) { spec.afterConfirm(msg, out); return; }
        clear(slot);
        slot.appendChild(el('div', { class: 'result' }, [el('span', { 'aria-hidden': 'true', text: '✓' }), el('span', { class: 'w', text: msg || 'Done.' })]));
      });
      var node = el('div', { class: 'flow', role: 'group', 'aria-label': spec.title }, [
        el('div', { class: 'f-title', text: spec.title }),
        el('div', { class: 'f-auth', text: spec.note || ('Protected action · ' + D.viewer.roleLabel + ' authority checked (Permissions.Evaluate) · recorded in the ledger.') }),
        spec.fields && spec.fields.length ? fields : null,
        el('div', null, [el('label', { class: 'label', for: uid, text: 'Reason (required)' }), reason]),
        el('div', { class: 'f-row' }, [confirm, cancel, hint])
      ]);
      slot.appendChild(node);
      reason.focus();
      return node;
    }
  };

  /* ───────────────────────── subjects (descriptors) ───────────────────────── */
  var Subjects = D.Subjects = {
    _r: {},
    register: function (type, fn) { this._r[type] = fn; },
    key: function (s) { return s.type + ':' + s.id; },
    parse: function (x) {
      if (!x) return null;
      if (typeof x === 'object') return x;
      var m;
      if (/^R-\d+$/.test(x)) return { type: 'ticket', id: x };
      if (/^RC-\d+$/.test(x)) return { type: 'award', id: x };
      if (/^PD-\d+$/.test(x)) return { type: 'predib', id: x };
      if (/^chk-/.test(x)) return { type: 'check', id: x };
      if ((m = /^status-(\w+)$/.exec(x))) return { type: 'status', id: m[1] };
      if ((m = /^(\w+):(.+)$/.exec(x)) && this._r[m[1]]) return { type: m[1], id: m[2] };
      var p = DATA.player(x);
      return p ? { type: 'player', id: p.short } : null;
    },
    describe: function (s) {
      var fn = this._r[s.type];
      var d = fn ? fn(s.id) : null;
      return d || { typeLabel: 'Subject', crumb: String(s.id), name: String(s.id), state: { kind: 'na', word: 'Unavailable' }, needs: { text: 'This subject is not available.', primary: null }, facts: [], actions: [], recent: [], tech: [] };
    }
  };

  function subj(type, id) { return { type: type, id: id }; }
  function link(type, id, label) { return { link: { subject: subj(type, id), label: label } }; }
  function flowDone(key, text) { D.Log.add(key, text); D.emit('data'); }
  var SYNC_NOTE = ' · recorded in the ledger (append-only)';

  /* check */
  Subjects.register('check', function (id) {
    var c = DATA.byId('checks', id); if (!c) return null;
    var key = 'check:' + id, sev = c.resolved ? { kind: 'ok', word: 'Resolved' }
      : { ok: { kind: 'ok', word: 'Passed' }, warning: { kind: 'warn', word: 'Warning' }, blocking: { kind: 'block', word: 'Blocking' }, info: { kind: 'info', word: 'Info' } }[c.severity];
    var needs;
    if (c.resolved) needs = { text: 'Nothing left to do.', primary: null };
    else if (c.severity === 'ok') needs = { text: 'Nothing to do.', primary: null };
    else {
      needs = { text: c.next, primary: null };
      if (c.fix) needs.primary = {
        label: c.fix.label, gmOnly: !!c.fix.gmOnly,
        flow: { title: c.fix.label, note: c.fix.note, confirm: c.fix.confirm, onConfirm: function () { c.resolved = true; flowDone(key, c.fix.result); return c.fix.result; } }
      };
    }
    var actions = [];
    if (c.link && D.page !== 'rules') actions.push({ label: c.link.label + ' ›', variant: 'tertiary', href: c.link.href });
    actions.push({ label: 'Run readiness check', run: D.Status.recheck });
    return {
      typeLabel: 'Check', crumb: 'Check', name: c.title, state: sev, needs: needs,
      facts: [['Domain', cap(c.domain)], ['Cause', c.resolved ? c.fix.result : c.cause], ['Impact', c.resolved ? 'None' : (c.impact || 'None')], ['Who can act', c.who], ['Last checked', c.lastChecked]],
      actions: actions,
      recent: recent(key, [{ when: '11-02 ' + c.lastChecked, text: 'Readiness check · ' + sev.word }]),
      tech: [['code', c.code], ['source', c.source], ['domain', c.domain], ['severity', c.severity]]
    };
  });

  /* pre-Dib */
  Subjects.register('predib', function (id) {
    var p = DATA.byId('predibs', id); if (!p) return null;
    var key = 'predib:' + id;
    var st = p.status === 'Pending' ? { kind: 'pend', word: 'Pending' } : p.status === 'Confirmed' ? { kind: 'ok', word: 'Confirmed' } : { kind: 'na', word: 'Rejected' };
    var same = DATA.predibs.filter(function (x) { return x.item === p.item && x.id !== p.id; }).length;
    var needs = p.status !== 'Pending' ? { text: 'Decision recorded.', primary: null } : {
      text: 'Confirm or reject ' + p.player + '’s Pre-Dib for ' + p.item + '.',
      primary: { label: 'Confirm Pre-Dib', flow: { title: 'Confirm Pre-Dib ' + p.id, note: 'Officer action · reserves ' + p.item + ' for ' + p.player + SYNC_NOTE + '.', confirm: 'Confirm Pre-Dib',
        onConfirm: function (v) { p.status = 'Confirmed'; var t = 'Pre-Dib confirmed for ' + p.player + ' · ' + v.reason; flowDone(key, t); return 'Pre-Dib confirmed — ' + p.item + ' reserved for ' + p.player + '.'; } } }
    };
    var actions = [];
    if (p.status === 'Pending') actions.push({ label: 'Reject Pre-Dib…', flow: { title: 'Reject Pre-Dib ' + p.id, note: 'Officer action · ' + p.player + ' is notified and the request is closed' + SYNC_NOTE + '.', confirm: 'Reject Pre-Dib',
      onConfirm: function (v) { p.status = 'Rejected'; flowDone(key, 'Pre-Dib rejected · ' + v.reason); return 'Pre-Dib rejected for ' + p.player + '.'; } } });
    actions.push({ label: 'Open ' + p.player + ' ›', variant: 'tertiary', run: function () { D.Panel.push(subj('player', p.player)); } });
    return {
      typeLabel: 'Pre-Dib', crumb: 'Pre-Dib ' + p.id, name: p.player + ' · ' + p.item, state: st, needs: needs,
      facts: [['Player', link('player', p.player, p.player)], ['Item', p.item], ['Encounter', DATA.encounterNames[p.enc]], ['Difficulty', p.diff],
              ['Submitted', p.at + ' · ' + p.age + ' ago'], ['Sync', p.sync]],
      actions: actions,
      recent: recent(key, [
        { when: p.at.slice(0, 11), text: p.sync === 'Queued' ? 'Queued — waiting to reach online members' : 'Delivered to online members' },
        { when: p.at.slice(0, 11), text: 'Pre-Dib submitted by ' + p.player + (same ? ' · ' + same + ' other for this item' : '') }
      ]),
      tech: [['id', p.id], ['mode', 'WILD_OPEN'], ['sync', p.sync.toUpperCase()], ['source', 'PreDibs requests']]
    };
  });

  /* award */
  Subjects.register('award', function (id) {
    var a = DATA.byId('awards', id); if (!a) return null;
    var key = 'award:' + id;
    var st = a.status === 'Pending' ? { kind: 'pend', word: 'To confirm' } : a.status === 'Confirmed' ? { kind: 'ok', word: 'Confirmed' } : { kind: 'na', word: 'Rejected' };
    var needs = a.status !== 'Pending' ? { text: 'Decision recorded.', primary: null } : {
      text: 'Confirm ' + a.by + '’s proposal: ' + a.player + ' receives ' + a.item + '.',
      primary: { label: 'Confirm award', flow: { title: 'Confirm award ' + a.id, note: 'Officer action · records ' + a.item + ' for ' + a.player + SYNC_NOTE + '. RC Master Looter is unverified, so this stays an officer-confirmed proposal.', confirm: 'Confirm award',
        onConfirm: function (v) { a.status = 'Confirmed'; flowDone(key, 'Award confirmed · ' + v.reason); return 'Award ' + a.id + ' confirmed for ' + a.player + '.'; } } }
    };
    var actions = [];
    if (a.status === 'Pending') actions.push({ label: 'Reject proposal…', flow: { title: 'Reject award ' + a.id, note: 'Officer action · the proposal is closed' + SYNC_NOTE + '.', confirm: 'Reject proposal',
      onConfirm: function (v) { a.status = 'Rejected'; flowDone(key, 'Award proposal rejected · ' + v.reason); return 'Award ' + a.id + ' rejected.'; } } });
    actions.push({ label: 'Open ' + a.player + ' ›', variant: 'tertiary', run: function () { D.Panel.push(subj('player', a.player)); } });
    return {
      typeLabel: 'Award', crumb: 'Award ' + a.id, name: a.item + ' → ' + a.player, state: st, needs: needs,
      facts: [['Player', link('player', a.player, a.player)], ['Item', a.item + ' (' + a.diff + ')'], ['Reference', a.id], ['Submitted by', a.by],
              ['Submitted', a.at + ' · ' + a.age + ' ago'], ['RC check', { state: { kind: 'info', word: 'Master Looter unverified' } }]],
      actions: actions,
      recent: recent(key, [{ when: a.at, text: 'Proposal submitted by ' + a.by }]),
      tech: [['reference', a.id], ['rc', DATA.context.rc.code], ['source', 'Pending award proposals']]
    };
  });

  /* ticket */
  Subjects.register('ticket', function (id) {
    var t = DATA.byId('tickets', id); if (!t) return null;
    var key = 'ticket:' + id;
    var map = { 'Need information': { kind: 'pend', word: 'Need info' }, 'Open': { kind: 'pend', word: 'Open' }, 'Under review': { kind: 'pend', word: 'In review' }, 'Resolved': { kind: 'ok', word: 'Resolved' }, 'Rejected': { kind: 'na', word: 'Rejected' } };
    var open = !!OPEN_TICKET[t.status];
    var resolve = { label: 'Resolve ticket', flow: { title: 'Resolve ticket ' + t.id, note: 'Officer action · closes the ticket and tells ' + t.player + SYNC_NOTE + '.', confirm: 'Resolve ticket',
      onConfirm: function (v) { t.status = 'Resolved'; flowDone(key, 'Ticket resolved · ' + v.reason); return 'Ticket ' + t.id + ' resolved.'; } } };
    var needs;
    if (!open) needs = { text: 'Ticket closed.', primary: null };
    else if (t.status === 'Open') needs = { text: t.player + ' is waiting for an officer to pick up “' + t.category + '”.', primary: { label: 'Start review', run: function () { t.status = 'Under review'; D.Log.add(key, 'Review started by ' + D.viewer.short); D.emit('data'); return t.id + ' is now Under review.'; } } };
    else if (t.status === 'Need information') needs = { text: 'Waiting for ' + t.player + '’s answer. You can still resolve the ticket.', primary: resolve };
    else needs = { text: 'Decide on “' + t.category + '” for ' + t.player + '.', primary: resolve };
    var actions = [];
    if (open) {
      if (t.status !== 'Need information') actions.push({ label: 'Request information', run: function () { t.status = 'Need information'; D.Log.add(key, 'Information requested from ' + t.player); D.emit('data'); return 'Information requested from ' + t.player + '.'; } });
      actions.push({ label: 'Reject ticket…', flow: { title: 'Reject ticket ' + t.id, note: 'Officer action · closes the ticket without change' + SYNC_NOTE + '.', confirm: 'Reject ticket',
        onConfirm: function (v) { t.status = 'Rejected'; flowDone(key, 'Ticket rejected · ' + v.reason); return 'Ticket ' + t.id + ' rejected.'; } } });
      if (t.status === 'Open') actions.unshift({ label: 'Resolve ticket…', flow: resolve.flow });
    }
    actions.push({ label: 'Open ' + t.player + ' ›', variant: 'tertiary', run: function () { D.Panel.push(subj('player', t.player)); } });
    return {
      typeLabel: 'Ticket', crumb: 'Ticket ' + t.id, name: t.category, state: map[t.status] || { kind: 'na', word: t.status }, needs: needs,
      facts: [['Ticket', t.id], ['Player', link('player', t.player, t.player)], ['Category', t.category], ['Status', t.status], ['Opened', t.opened + ' · ' + t.age + ' ago'], ['Last update', t.updated]],
      actions: actions, recent: recent(key, t.events),
      tech: [['id', t.id], ['status', t.status.toUpperCase().replace(/ /g, '_')], ['source', 'Disputes']]
    };
  });

  /* player */
  Subjects.register('player', function (id) {
    var p = DATA.player(id); if (!p) return null;
    var key = 'player:' + p.short;
    var diff = p.expected - p.assigned;
    var st = p.status === 'Aligned' ? { kind: 'ok', word: 'Aligned' } : p.status === 'Rank disabled' ? { kind: 'na', word: 'Rank disabled' } : { kind: 'warn', word: 'Needs action' };
    var needs;
    if (p.status === 'Needs action') needs = { text: diff + ' automatic Dib' + (diff === 1 ? '' : 's') + ' waiting for ' + p.short + '. Reconciliation is unavailable until the Rank Rules are published.', primary: { label: 'Reconcile ' + p.short + ' (+' + diff + ')', disabled: 'Rank Rules not published yet' } };
    else if (p.status === 'Rank disabled') needs = { text: 'Rank ' + p.rank + ' is disabled in the Rank Rules draft, so there are no automatic Dibs.', primary: null };
    else needs = { text: 'Nothing to do. Expected and assigned Dibs match.', primary: null };
    var pre = DATA.predibs.filter(function (x) { return x.player === p.short && x.status === 'Pending'; }).length;
    var tk = DATA.tickets.filter(function (x) { return x.player === p.short && OPEN_TICKET[x.status]; }).length;
    var adjust = function (title, sign, verb) {
      return { title: title + ' — ' + p.short, confirm: verb, note: 'Officer action · changes ' + p.short + '’s balance' + SYNC_NOTE + '.', fields: [{ id: 'amount', label: 'Amount', value: 1, min: 1, max: 20 }],
        onConfirm: function (v) { var n = Math.max(1, v.amount || 1); if (sign < 0 && n > p.balance) n = p.balance; p.balance += sign * n; if (sign > 0) p.granted += n; else p.used += n; flowDone(key, verb + ' ' + (sign > 0 ? '+' : '−') + n + ' · ' + v.reason); return verb + ' recorded: ' + (sign > 0 ? '+' : '−') + n + ' → balance ' + p.balance + '.'; } };
    };
    var actions = [
      { label: 'Grant Dib…', flow: adjust('Grant Dib', 1, 'Grant') },
      p.balance > 0 ? { label: 'Use Dib…', flow: adjust('Use Dib', -1, 'Use') } : { label: 'Use Dib…', disabled: 'No Dibs available' },
      { label: 'Correct balance…', variant: 'tertiary', flow: { title: 'Correct balance — ' + p.short, confirm: 'Record correction', note: 'Officer action · appends a correction event; history is never edited' + SYNC_NOTE + '.', fields: [{ id: 'amount', label: 'Balance to', value: p.balance, min: 0, max: 20 }],
        onConfirm: function (v) { var d = v.amount - p.balance; p.balance = v.amount; flowDone(key, 'Correction ' + (d >= 0 ? '+' : '−') + Math.abs(d) + ' · ' + v.reason); return 'Correction recorded → balance ' + p.balance + '.'; } } }
    ];
    if (D.page !== 'players') actions.push({ label: 'Open in Players ›', variant: 'tertiary', href: 'players.html#sel=' + p.short });
    return {
      typeLabel: 'Player', crumb: p.short, name: p.short, state: st, needs: needs,
      facts: [['Rank', p.rank + ' (' + p.rankIndex + ')'], ['Balance', String(p.balance)], ['Granted · Used', p.granted + ' · ' + p.used],       ['Reconcile', 'Expected ' + p.expected + ' · assigned ' + p.assigned],
              ['Pre-Dibs', pre ? pre + ' pending' : 'None pending'], ['Tickets', tk ? tk + ' open' : 'None open']],
      actions: actions, recent: recent(key, DATA.ledgerFor(p.short)),
      tech: [['character', p.name], ['rankIndex', String(p.rankIndex)], ['ledger', DATA.context.ledger + ' (' + DATA.context.ledgerState + ')'], ['source', 'Dibs ledger (append-only)']]
    };
  });

  /* status (four domains + "all") */
  Subjects.register('status', function (id) {
    var s = D.Status.summary(), dom = DATA.statusDomains;
    var d = id === 'all' ? null : s.domains.filter(function (x) { return x.id === id; })[0];
    var key = 'status:' + id;
    var showBlock = function () { var b = D.open.blocking()[0] || D.open.warnings()[0]; if (b) D.Panel.select(subj('check', b.id)); };
    var firstIssue = D.open.blocking()[0] || D.open.warnings()[0];
    var recheck = { label: 'Run readiness check', run: D.Status.recheck };
    if (id === 'all') {
      var worst = s.blocking ? { kind: 'block', word: s.blocking + ' blocking' } : s.warnings ? { kind: 'warn', word: s.warnings + ' warning' + (s.warnings > 1 ? 's' : '') } : { kind: 'ok', word: 'No issues' };
      return {
        typeLabel: 'Status', crumb: 'Status', name: 'Status · four domains', state: worst,
        needs: s.blocking ? { text: '1 issue blocks the raid, in Readiness. Data and sync are fine.'.replace('1 issue blocks', s.blocking + (s.blocking === 1 ? ' issue blocks' : ' issues block')), primary: { label: 'Show blocking item', run: showBlock } }
          : { text: s.warnings ? 'Nothing blocks the raid. ' + s.warnings + ' warning' + (s.warnings > 1 ? 's' : '') + ' to look at.' : 'Nothing blocks the raid.', primary: firstIssue ? { label: 'Show warning', run: showBlock } : null },
        facts: s.domains.map(function (x) { return [x.label, { state: x.state }]; }),
        actions: [recheck], recent: recent(key, [{ when: '11-02 ' + dom.readiness.lastChecked, text: 'Readiness check · ' + s.passed + ' of ' + s.total + ' passed' }, { when: '11-02 ' + dom.sync.lastChecked, text: 'Sync · Ready · ' + DATA.sync.online + ' of ' + DATA.sync.total + ' online' }, { when: '11-02 ' + dom.system.lastChecked, text: 'System · data valid' }]),
        tech: [['sources', 'Dibs.GetPersistenceStatus · Sync.GetStatusSummary · Readiness.Evaluate'], ['model', 'four domains, count-only chip']]
      };
    }
    var m = dom[id]; if (!d || !m) return null;
    var texts = {
      system: 'Nothing to do. Your data is intact and saved.',
      sync: 'Nothing to do. Guild sync is up to date; ' + (DATA.sync.offline) + ' members are offline and will sync when they log in.',
      readiness: s.blocking ? s.blocking + ' check blocks the raid. Fix it before the pull.' : s.warnings ? 'Nothing blocks the raid; ' + s.warnings + ' warning to review.' : 'All checks passed.',
      needs: s.needs ? s.needs + ' items are waiting for you: ' + s.blocking + ' blocking, ' + s.awards + ' award' + (s.awards === 1 ? '' : 's') + ', ' + s.predibs + ' Pre-Dibs, ' + s.tickets + ' tickets.' : 'Nothing is waiting for you.'
    };
    var facts = [['Scope', m.scope], ['Answers', m.question], ['State', { state: d.state }], ['Source', m.source], ['Last checked', m.lastChecked]];
    if (id === 'sync') facts.splice(3, 0, ['Online', DATA.sync.online + ' of ' + DATA.sync.total]);
    if (id === 'readiness') facts.splice(3, 0, ['Checks', s.passed + ' of ' + s.total + ' passed']);
    if (id === 'needs') facts.splice(3, 0, ['Counts', s.blocking + ' blocking · ' + s.decisions + ' decisions']);
    var primary = (id === 'readiness' || id === 'needs') && firstIssue ? { label: s.blocking ? 'Show blocking item' : 'Show warning', run: showBlock } : null;
    var tech = m.tech.slice();
    return {
      typeLabel: 'Status', crumb: 'Status', name: m.label + ' · ' + m.scope, state: d.state, needs: { text: texts[id], primary: primary },
      facts: facts, actions: id === 'readiness' || id === 'needs' ? [recheck] : [recheck],
      recent: recent(key, [{ when: '11-02 ' + m.lastChecked, text: m.label + ' checked · ' + d.state.word }, { when: '11-02 19:05', text: 'Previous check · same result' }]),
      tech: tech
    };
  });

  function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }

  /* ───────────────────────── panel controller ───────────────────────── */
  var P = D.Panel = {
    stack: [], mode: 'docked', result: null, techOpen: false, root: null,
    state: function () { return win.getAttribute('data-panel'); },
    current: function () { return this.stack[this.stack.length - 1] || null; },
    rootKey: function () { return this.stack.length ? Subjects.key(this.stack[0]) : null; },
    _apply: function () {
      win.setAttribute('data-panel', this.mode === 'docked' && D.contentW < 820 ? 'focused' : this.mode);
    },
    _go: function () { this.techOpen = false; this._apply(); this.refresh(); D.emit('panel', this.rootKey()); },
    select: function (s, opts) {
      s = Subjects.parse(s); if (!s) return;
      this.stack = [s]; this.result = null;
      if (this.mode === 'hidden' && !(opts && opts.keepMode)) this.mode = 'docked';
      this._go();
    },
    push: function (s) {
      s = Subjects.parse(s); if (!s) return;
      this.stack.push(s); this.result = null; this._go();
    },
    back: function () { if (this.stack.length > 1) { this.stack.pop(); this.result = null; this._go(); } },
    hide: function () { this.mode = 'hidden'; this._apply(); this.refresh(); D.emit('panel', this.rootKey()); },
    focus: function () { this.mode = 'focused'; this._apply(); this.refresh(); D.emit('panel', this.rootKey()); },
    dock: function () { this.mode = 'docked'; this._apply(); this.refresh(); D.emit('panel', this.rootKey()); },
    invokePrimary: function () { var b = $('.p-needs .slot .btn-primary', this.root); if (b && !b.disabled) b.click(); },
    refresh: function (keepScroll) {
      if (!this.root) return;
      var sc = this.root.scrollTop;
      render();
      if (keepScroll) this.root.scrollTop = sc;
    }
  };

  function render() {
    var root = P.root; clear(root);
    root.setAttribute('aria-label', 'Context panel');
    var s = P.current();
    if (!s) {
      root.appendChild(D.empty({ title: 'Nothing selected', context: 'Select a row to see what it needs, its facts and the valid actions.' }));
      return;
    }
    var d = Subjects.describe(s), key = Subjects.key(s);
    var focused = P.state() === 'focused', multi = P.stack.length > 1;
    var prev = multi ? Subjects.describe(P.stack[P.stack.length - 2]) : null;

    /* 1 · header: type/breadcrumb, name, state, controls */
    var bar = el('div', { class: 'p-bar' });
    if (focused) bar.appendChild(el('button', { class: 'btn btn-tertiary back', type: 'button', on: { click: function () { P.hide(); } } }, '← Back to list'));
    if (multi) bar.appendChild(el('button', { class: 'iconbtn', type: 'button', title: 'Back to ' + prev.crumb, 'aria-label': 'Back to ' + prev.crumb, on: { click: function () { P.back(); } } }, '←'));
    bar.appendChild(el('div', { class: 'p-crumb' }, multi
      ? [el('button', { type: 'button', on: { click: function () { P.back(); } } }, prev.crumb), ' › ', el('b', { text: d.crumb })]
      : d.typeLabel));
    bar.appendChild(el('div', { class: 'p-ctl' }, [
      el('button', { class: 'iconbtn', type: 'button', title: focused ? 'Dock panel' : 'Expand panel', 'aria-label': focused ? 'Dock panel' : 'Expand panel', on: { click: function () { focused ? P.dock() : P.focus(); } } }, focused ? '⤡' : '⤢'),
      el('button', { class: 'iconbtn', type: 'button', title: 'Close panel', 'aria-label': 'Close panel', on: { click: function () { P.hide(); } } }, '×')
    ]));
    root.appendChild(el('header', { class: 'p-head' }, [bar, el('h2', { class: 'p-title', text: d.name }), el('div', { class: 'p-state' }, D.state(d.state))]));

    var body = el('div', { class: 'p-body' });

    /* 2 · Needs */
    var slot = el('div', { class: 'slot' });
    function startFlow(flow) {
      flow = Object.assign({}, flow, {
        onCancel: function () { P.refresh(true); },
        afterConfirm: function (msg) { P.result = { key: key, text: msg || 'Done.' }; P.refresh(); }
      });
      D.Flow.start(slot, flow);
      slot.scrollIntoView && slot.scrollIntoView({ block: 'nearest' });
    }
    function invoke(a) {
      if (a.flow) return startFlow(a.flow);
      if (a.run) { var m = a.run(); if (typeof m === 'string') { P.result = { key: key, text: m }; P.refresh(true); } }
    }
    function actBtn(a, cls) {
      var b = el('button', { type: 'button', class: 'btn' + cls, disabled: !!a.disabled, 'data-gm-only': a.gmOnly ? '' : null, on: { click: function () { invoke(a); } } }, a.label);
      return b;
    }
    var pr = d.needs.primary;
    if (pr) {
      if (pr.href) slot.appendChild(el('a', { class: 'btn btn-primary', href: pr.href }, pr.label));
      else slot.appendChild(actBtn(pr, ' btn-primary'));
      if (pr.disabled) slot.appendChild(el('span', { class: 'why', text: pr.disabled }));
    }
    var needs = el('section', { class: 'p-sec p-needs' }, [
      el('h3', { text: 'Needs' }),
      el('p', { class: 'sentence' + (pr ? '' : ' none'), text: d.needs.text }),
      slot,
      P.result && P.result.key === key ? el('div', { class: 'result', role: 'status' }, [el('span', { 'aria-hidden': 'true', text: '✓' }), el('span', { class: 'w', text: P.result.text })]) : null
    ]);
    body.appendChild(needs);

    /* 3 · Facts */
    var dl = el('dl', { class: 'facts' });
    d.facts.forEach(function (f) {
      var v = f[1], node;
      if (v && typeof v === 'object' && v.link) node = el('button', { class: 'link', type: 'button', on: { click: function () { P.push(v.link.subject); } } }, v.link.label);
      else if (v && typeof v === 'object' && v.href) node = el('a', { class: 'link', href: v.href }, v.label);
      else if (v && typeof v === 'object' && v.state) node = D.state(v.state);
      else node = (v === null || v === undefined || v === '') ? '—' : v;
      dl.appendChild(el('dt', { text: f[0] })); dl.appendChild(el('dd', null, node));
    });
    body.appendChild(el('section', { class: 'p-sec p-facts' }, [el('h3', { text: 'Facts' }), dl]));

    /* 4 · Actions */
    var acts = el('section', { class: 'p-sec p-actions' }, el('h3', { text: 'Actions' }));
    if (!d.actions.length) acts.appendChild(el('div', { class: 'none', text: 'No other actions for this subject.' }));
    d.actions.forEach(function (a) {
      var row = el('div', { class: 'act' });
      if (a.href) row.appendChild(el('a', { class: 'btn btn-tertiary', href: a.href }, a.label));
      else {
        row.appendChild(actBtn(a, a.variant === 'tertiary' ? ' btn-tertiary' : ''));
        if (a.disabled) row.appendChild(el('span', { class: 'why', text: a.disabled }));
      }
      acts.appendChild(row);
    });
    body.appendChild(acts);

    /* 5 · Recent */
    var ul = el('ul', { class: 'recent' });
    d.recent.forEach(function (r) { ul.appendChild(el('li', null, [el('span', { class: 'when', text: r.when }), el('span', { class: 'what', text: r.text })])); });
    body.appendChild(el('section', { class: 'p-sec p-recent' }, [el('h3', { text: 'Recent' }), d.recent.length ? ul : el('div', { class: 'muted', text: 'No history yet.' })]));

    /* 6 · Technical details (collapsed) */
    var tl = el('dl', { class: 'facts' });
    d.tech.forEach(function (t) { tl.appendChild(el('dt', { text: t[0] })); tl.appendChild(el('dd', { text: t[1] })); });
    var disc = D.disclosure('Technical details', d.tech.length + ' fields', tl, P.techOpen);
    disc.addEventListener('click', function () { P.techOpen = !$('.disc-body', disc).hidden; });
    body.appendChild(el('section', { class: 'p-sec p-tech' }, disc));

    root.appendChild(body);
    D.applyRole(root);
  }

  /* ───────────────────────── Find (subjects only) ───────────────────────── */
  D.Find = {
    route: { 'Player': 'players.html', 'Ticket': 'dashboard.html', 'Pre-Dib': 'dashboard.html', 'Award': 'dashboard.html' },
    index: function () {
      var out = [];
      DATA.players.forEach(function (p) { out.push({ type: 'Player', id: p.short, label: p.short, sub: p.rank, hay: p.name + ' ' + p.rank }); });
      DATA.tickets.forEach(function (t) { out.push({ type: 'Ticket', id: t.id, label: t.id, sub: t.category + ' · ' + t.player, hay: t.id + ' ' + t.category + ' ' + t.player }); });
      DATA.predibs.forEach(function (p) { out.push({ type: 'Pre-Dib', id: p.id, label: p.player + ' · ' + p.item, sub: p.status, hay: p.id + ' ' + p.player + ' ' + p.item }); });
      DATA.awards.forEach(function (a) { out.push({ type: 'Award', id: a.id, label: a.id, sub: a.player + ' · ' + a.item, hay: a.id + ' ' + a.player + ' ' + a.item }); });
      return out;
    },
    search: function (q) {
      var toks = q.toLowerCase().split(/\s+/).filter(Boolean);
      if (!toks.length) return [];
      return this.index().filter(function (r) { var h = (r.hay + ' ' + r.label + ' ' + r.sub).toLowerCase(); return toks.every(function (t) { return h.indexOf(t) >= 0; }); }).slice(0, 8);
    },
    mount: function (box) {
      var self = this, hits = [], sel = 0;
      var input = el('input', { class: 'field', type: 'search', placeholder: 'Find player, item…', 'aria-label': 'Find a player, request, Pre-Dib or award', autocomplete: 'off' });
      var res = el('div', { class: 'find-results', role: 'listbox', hidden: true });
      var btn = null;
      function show() {
        clear(res);
        var q = input.value.trim();
        if (!q) { res.hidden = true; return; }
        hits = self.search(q); sel = 0;
        if (!hits.length) res.appendChild(el('div', { class: 'none', text: 'No subject matches “' + q + '”. ' + DATA.playersTotal + ' players this season.' }));
        hits.forEach(function (h, i) {
          res.appendChild(el('div', { class: 'hit', role: 'option', 'aria-selected': String(i === sel), on: { mousedown: function (e) { e.preventDefault(); go(h); } } },
            [el('span', { class: 't', text: h.type }), el('span', null, [h.label, h.sub ? el('span', { class: 's', text: '  ' + h.sub }) : null])]));
        });
        res.hidden = false;
      }
      function mark() { $$('.hit', res).forEach(function (n, i) { n.setAttribute('aria-selected', String(i === sel)); }); }
      function go(h) { res.hidden = true; input.value = ''; collapse(); D.go(self.route[h.type] || 'dashboard.html', 'sel=' + encodeURIComponent(h.id)); }
      function collapse() { if (btn) { box.classList.remove('open'); input.hidden = true; btn.hidden = false; } }
      input.addEventListener('input', show);
      input.addEventListener('keydown', function (e) {
        if (e.key === 'ArrowDown') { e.preventDefault(); sel = Math.min(hits.length - 1, sel + 1); mark(); }
        else if (e.key === 'ArrowUp') { e.preventDefault(); sel = Math.max(0, sel - 1); mark(); }
        else if (e.key === 'Enter' && hits[sel]) go(hits[sel]);
        else if (e.key === 'Escape') { e.stopPropagation(); input.value = ''; res.hidden = true; collapse(); }
      });
      input.addEventListener('blur', function () { res.hidden = true; if (!input.value) collapse(); });
      clear(box);
      if (D.tier === 'compact') {
        btn = el('button', { class: 'btn', type: 'button', 'aria-label': 'Find', on: { click: function () { btn.hidden = true; input.hidden = false; box.classList.add('open'); input.focus(); } } }, 'Find');
        input.hidden = true; box.appendChild(btn);
      }
      append(box, [input, res]);
    }
  };

  /* ───────────────────────── prototype strip (outside the window) ───────────────────────── */
  D.Proto = {
    pages: [
      { id: 'dashboard', href: 'dashboard.html', label: 'Today' },
      { id: 'players', href: 'players.html', label: 'Players' },
      { id: 'requests', href: null, label: 'Requests' },
      { id: 'rules', href: 'rules.html', label: 'Rules' },
      { id: 'system', href: null, label: 'System' },
      { id: 'states', href: 'states.html', label: 'States' }
    ],
    mount: function (box, o) {
      o = o || {};
      clear(box);
      var nav = el('nav', { 'aria-label': 'Prototype pages' });
      D.Proto.pages.forEach(function (p) {
        nav.appendChild(p.href
          ? el('a', { 'data-href': p.href, href: p.href, 'aria-current': p.id === D.page ? 'page' : null }, p.label)
          : el('a', { class: 'off', href: '#', title: 'not designed in this exploration' }, p.label));
      });
      box.appendChild(el('div', { class: 'proto-row' }, [
        el('span', { text: 'Concept D · prototype (HTML/CSS is for concept evaluation only — not the addon technology)' }),
        el('span', { class: 'grow' }), nav,
        el('a', { 'data-href': '../../../mockups/index.html', href: '../../../mockups/index.html' }, 'Index')
      ]));
      var row2 = el('div', { class: 'proto-row' });
      var wseg = el('span', { class: 'seg' });
      [990, 1200].forEach(function (w) { wseg.appendChild(el('a', { href: D.search({ w: w }) + location.hash, 'aria-current': String(w === D.W) }, String(w))); });
      row2.appendChild(el('span', { class: 'ctl' }, [el('span', { class: 'k', text: 'Width' }), wseg]));
      var rseg = el('span', { class: 'seg' });
      [['officer', 'Officer'], ['gm', 'Guild Master']].forEach(function (r) {
        rseg.appendChild(el('button', { type: 'button', 'data-role-btn': r[0], 'aria-pressed': String(r[0] === D.role), on: { click: function () { D.setRole(r[0]); } } }, r[1]));
      });
      row2.appendChild(el('span', { class: 'ctl' }, [el('span', { class: 'k', text: 'Viewing as' }), rseg]));
      (o.extras || []).forEach(function (x) {
        var seg = el('span', { class: 'seg' });
        x.options.forEach(function (op) {
          seg.appendChild(el('button', { type: 'button', 'aria-pressed': String(op.id === x.value), on: { click: function () {
            $$('button', seg).forEach(function (b) { b.setAttribute('aria-pressed', String(b === this)); }, this); x.onChange(op.id); } } }, op.label));
        });
        row2.appendChild(el('span', { class: 'ctl' }, [el('span', { class: 'k', text: x.label }), seg]));
      });
      row2.appendChild(el('span', { class: 'grow' }));
      box.appendChild(row2);
    }
  };

  /* ───────────────────────── hash + init ───────────────────────── */
  function applyHash() {
    D.hash = parseHash();
    if (D.hash.sel) P.select(D.hash.sel);
    if (D.hash.panel === 'focused') P.focus();
    else if (D.hash.panel === 'hidden') P.hide();
    else if (D.hash.panel === 'docked') P.dock();
    D.emit('hash', D.hash);
  }

  D.init = function (o) {
    o = o || {};
    D.page = o.page || 'dashboard';
    win = D.win = typeof o.win === 'string' ? $(o.win) : (o.win || $('#win'));
    document.documentElement.style.setProperty('--w', D.W + 'px');
    win.setAttribute('data-tier', D.tier);
    win.setAttribute('data-role', D.role);
    D.viewer = DATA.viewers[D.role];
    P.root = $('#panel', win);
    P.mode = 'docked';
    if (o.noPanel) win.setAttribute('data-panel', 'hidden'); else P._apply();
    var proto = $('#proto'); if (proto) D.Proto.mount(proto, o);
    var find = $('#find', win); if (find) D.Find.mount(find);
    var chip = $('#sevchip', win); if (chip) D.Status.mountChip(chip);
    var strip = $('#strip', win); if (strip) D.Status.mountStrip(strip);
    var fp = $('#foot-primary', win);
    if (fp) {
      var prim = o.primary || { label: 'Run readiness check', run: D.Status.recheck };
      fp.textContent = prim.label;
      fp.addEventListener('click', function () { var m = prim.run(); if (typeof m === 'string') { var fr = $('#foot-result'); if (fr) fr.textContent = '✓ ' + m; } });
    }
    fixLinks(); chrome();
    D.on('data', chrome);
    applyHash();
    P.refresh();
    D.applyRole(win);
    window.addEventListener('hashchange', applyHash);
    document.addEventListener('keydown', function (e) {
      if (e.key !== 'Escape') return;
      if (D.Modal.node) D.Modal.close();
      else if (D.Menu.node) D.Menu.close();
      else if (P.state() !== 'hidden') P.hide();
    });
    return D;
  };
})();
