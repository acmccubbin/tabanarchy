// Tabanarchy in the browser: a pretend desktop with the switcher on it.
//
// The switching itself is the plugin's own code: site/model.js is Model.js and site/strings.js
// is i18n/en.json, both copied in by tools/sync-docs, so the order, the starting selection, the
// window row and the labels are the real ones. This file plays the parts Hyprland and the
// shell play on a real desktop (keys, windows, focus) and follows Tabanarchy.qml for the rest.
// Space stands in for Super: a web page never sees Super+Tab.
(() => {
  'use strict';

  const $ = (selector, root = document) => root.querySelector(selector);
  const esc = (text) => String(text).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

  // ---- The strip's own words (i18n/en.json) -------------------------------------------------
  const fill = (text, ...args) => args.reduce((out, value, i) => out.replace('%' + (i + 1), value), text);
  const t = (key) => (typeof STRINGS[key] === 'string' ? STRINGS[key] : key);
  const tn = (key, n) => {
    const forms = STRINGS[key];
    if (!forms || typeof forms === 'string') return forms || key;
    return (n === 1 ? forms.one : forms.other) || forms.other;
  };

  // ---- Made-up apps and their icons ----------------------------------------------------------
  const tileBg = (a, b) => `<defs><linearGradient id="g-${a.slice(1)}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs><rect x="4" y="4" width="56" height="56" rx="14" fill="url(#g-${a.slice(1)})"/>`;
  const ICONS = {
    terminal: tileBg('#2b2b33', '#141418') + '<path d="M18 24l9 8-9 8" fill="none" stroke="#3ccf78" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/><path d="M31 42h15" stroke="#ececf0" stroke-width="4" stroke-linecap="round"/>',
    browser: tileBg('#1e9bff', '#0a5fc4') + '<circle cx="32" cy="32" r="16" fill="none" stroke="#fff" stroke-width="3"/><ellipse cx="32" cy="32" rx="7" ry="16" fill="none" stroke="#fff" stroke-width="3"/><path d="M16 32h32M19 24h26M19 40h26" stroke="#fff" stroke-width="2.5"/>',
    files: tileBg('#3a3a44', '#24242b') + '<path d="M14 22a3 3 0 0 1 3-3h10l4 4h16a3 3 0 0 1 3 3v17a3 3 0 0 1-3 3H17a3 3 0 0 1-3-3z" fill="#4aa3ff"/><path d="M14 28h36v15a3 3 0 0 1-3 3H17a3 3 0 0 1-3-3z" fill="#7cc0ff"/>',
    notes: tileBg('#ffd84a', '#f0b43c') + '<rect x="17" y="14" width="30" height="36" rx="4" fill="#fffbe9"/><path d="M22 24h20M22 31h20M22 38h13" stroke="#c9b67a" stroke-width="3" stroke-linecap="round"/>',
    music: tileBg('#ff3dc7', '#9b2c8f') + '<path d="M27 42V20l17-4v22" fill="none" stroke="#fff" stroke-width="3.5" stroke-linejoin="round"/><circle cx="23" cy="42" r="5" fill="#fff"/><circle cx="40" cy="38" r="5" fill="#fff"/>',
    calculator: tileBg('#4a4a55', '#2a2a31') + '<rect x="19" y="13" width="26" height="38" rx="4" fill="#1a1a1f"/><rect x="22" y="16" width="20" height="8" rx="2" fill="#9be7b2"/><g fill="#ececf0"><rect x="22" y="28" width="5" height="5" rx="1"/><rect x="29.5" y="28" width="5" height="5" rx="1"/><rect x="22" y="35" width="5" height="5" rx="1"/><rect x="29.5" y="35" width="5" height="5" rx="1"/><rect x="22" y="42" width="5" height="5" rx="1"/><rect x="29.5" y="42" width="5" height="5" rx="1"/></g><rect x="37" y="28" width="5" height="19" rx="1" fill="#f0a03c"/>',
  };
  const icon = (key) => `<svg viewBox="0 0 64 64" aria-hidden="true">${ICONS[key] || ICONS.files}</svg>`;
  const APPS = {
    terminal: 'Terminal', browser: 'Browser', files: 'Files', notes: 'Notes', music: 'Music', calculator: 'Calculator',
  };

  // Windows in the shape Model.js works with (see its header).
  const win = (address, key, ws, title, minimized = false) => ({
    address, appId: key, key, title,
    workspaceId: minimized ? -98 : ws,
    workspaceName: minimized ? 'special:minimized' : String(ws),
    monitorName: 'DP-1', minimized, dialog: false, recency: -1,
  });
  const windows = [
    win('0xa1', 'terminal', 1, '~/projects/site: vim index.html'),
    win('0xa2', 'terminal', 2, 'htop'),
    win('0xa3', 'terminal', 3, 'ssh build-box: tail -f deploy.log'),
    win('0xb1', 'browser', 1, 'Tabanarchy: hold Super, tap Tab, let go'),
    win('0xb2', 'browser', 2, 'Weather: the next seven days'),
    win('0xc1', 'notes', 2, 'Groceries'),
    win('0xc2', 'notes', 0, 'Ideas for the weekend', true),
    win('0xd1', 'files', 3, 'Pictures'),
    win('0xe1', 'music', 4, 'Now playing: Track 4'),
    win('0xf1', 'calculator', 1, 'Calculator'),
  ];
  // Most recent first: you're in the editor, and were in the browser before it.
  let history = ['0xa1', '0xb1', '0xc1', '0xd1', '0xa2', '0xe1', '0xf1', '0xb2', '0xa3', '0xc2'];
  let currentWorkspace = 1;
  const byAddress = (address) => windows.find((w) => w.address === address);
  const activeAddress = () => {
    const w = byAddress(history[0]);
    return w && !w.minimized && w.workspaceId === currentWorkspace ? w.address : '';
  };
  const nameFor = (entry) => (entry && entry.windows.length ? APPS[entry.windows[0].key] : '');
  const snapshot = () => windows.map((w) => ({ ...w, recency: history.indexOf(w.address) }));
  const here = () => ({ workspaceId: currentWorkspace, monitorName: 'DP-1' });

  // ---- Pretend windows -----------------------------------------------------------------------
  const lines = (n, widths) => Array.from({ length: n }, (_, i) => `<div class="line" style="width:${widths[i % widths.length]}%"></div>`).join('');
  function mock(w) {
    const head = `<div class="win-head"><i></i><i></i><i></i><span>${esc(w.title)}</span></div>`;
    let body = '';
    switch (w.key) {
      case 'terminal':
        body = w.title === 'htop'
          ? '<span class="d">  CPU [||||||      28%]</span><br><span class="d">  Mem [|||||||||  3.1G]</span><br><br><span class="m">  PID USER   CPU%  COMMAND</span><br>  812 you     9.1  hyprland<br>  944 you     4.3  quickshell<br> 1207 you     2.0  chrome'
          : w.title.startsWith('ssh')
            ? '<span class="p">build-box$</span> tail -f deploy.log<br><span class="m">10:08:51</span> pulling main<br><span class="m">10:08:53</span> building site<br><span class="m">10:09:02</span> <span class="p">ok</span> 214 files<br><span class="m">10:09:03</span> restarting web'
            : '<span class="d">&lt;section class="hero"&gt;</span><br>  &lt;h1&gt;Hold Super. Tap Tab.&lt;/h1&gt;<br>  &lt;p&gt;Let go.&lt;/p&gt;<br><span class="d">&lt;/section&gt;</span><br><span class="m">~</span><br><span class="m">~</span><br><span class="p">-- INSERT --</span>';
        break;
      case 'browser':
        body = `<div class="addr">${w.title.startsWith('Weather') ? 'weather.example' : 'tabanarchy.example'}</div>`
          + `<div class="hero-block" style="background:${w.title.startsWith('Weather') ? 'linear-gradient(160deg,#7cc0ff,#2a6fd0)' : 'linear-gradient(90deg,#00c7ff,#9b7bff,#ff3dc7)'}"></div>`
          + `<div class="lines">${lines(5, [92, 80, 86, 60, 74])}</div>`;
        break;
      case 'files':
        body = `<div class="side">${lines(6, [80, 64, 72, 56, 70, 60])}</div><div class="grid">${'<b></b>'.repeat(8)}</div>`;
        break;
      case 'notes':
        body = `<h4>${esc(w.title)}</h4><div class="lines" style="padding:0">${lines(w.title === 'Groceries' ? 6 : 4, [70, 54, 62, 40, 66, 48])}</div>`;
        break;
      case 'music':
        body = `<div class="cover"></div><div>${lines(4, [90, 60, 76, 50])}<div class="bar"></div></div>`;
        break;
      case 'calculator':
        body = `<div class="display">1,024</div><div class="pad">${'<b></b>'.repeat(16)}</div>`;
        break;
    }
    return `<div class="win ${esc(w.key)}">${head}<div class="win-body">${body}</div></div>`;
  }

  // ---- The desktop -----------------------------------------------------------------------------
  const desk = $('#desk');
  const area = $('#desk-area');
  const switcher = $('#switcher');
  const said = $('#said');
  const screen = $('#screen');

  function renderDesk() {
    const focused = byAddress(activeAddress());
    $('#workspaces').innerHTML = [1, 2, 3, 4].map((n) => {
      const used = windows.some((w) => !w.minimized && w.workspaceId === n);
      return `<span class="${n === currentWorkspace ? 'here' : ''} ${used ? 'used' : ''}">${n}</span>`;
    }).join('');
    $('#desk-title').textContent = focused ? `${APPS[focused.key]}: ${focused.title}` : '';
    area.innerHTML = focused ? mock(focused) : '<div class="desk-empty">Empty workspace</div>';
  }

  function say(text) { said.textContent = text || ' '; }

  function scale() {
    screen.style.setProperty('--u', Math.max(0.42, Math.min(1, desk.clientWidth / 1000)).toFixed(3));
  }
  new ResizeObserver(() => { scale(); if (state.revealed) render(); }).observe(desk);

  // ---- Switching (as in Tabanarchy.qml) ------------------------------------------------------
  const REVEAL_DELAY = 250;   // the revealDelay setting's default
  const state = {
    opened: false, revealed: false, mode: 'all', grouping: 'app', scope: 'all',
    entries: [], selectedIndex: -1, windowIndex: -1,
    lastPointer: null, hoverArmed: false,
  };
  let revealTimer = 0;
  let armTimer = 0;

  const selectedEntry = () => state.entries[state.selectedIndex] || null;
  const listedWindows = () => {
    const item = selectedEntry();
    if (state.grouping !== 'app' || !item || item.windows.length < 2) return [];
    return Model.windowEntries(item, activeAddress()).entries.map((e) => e.windows[0]);
  };
  const selectedWindow = () => {
    const listed = listedWindows();
    if (state.windowIndex >= 0 && state.windowIndex < listed.length) return listed[state.windowIndex];
    const item = selectedEntry();
    return item && item.windows.length ? item.windows[0] : null;
  };
  function select(index) {
    if (index !== state.selectedIndex) state.windowIndex = -1;
    state.selectedIndex = index;
  }

  function reveal() {
    clearTimeout(revealTimer);
    if (!state.revealed) {
      state.revealed = true;
      state.hoverArmed = false;
      clearTimeout(armTimer);
      armTimer = setTimeout(() => { state.hoverArmed = true; }, 150);
    }
  }

  function step(mode, direction) {
    if (state.opened && state.mode === mode) {
      select(Model.wrap(state.selectedIndex, direction, state.entries.length));
      reveal();   // a second Tab means browsing: show the strip now
      render();
      return;
    }
    const settings = Model.settingsFor(mode, {});
    Object.assign(state, { mode, grouping: settings.grouping, scope: settings.scope });
    state.entries = Model.buildEntries(snapshot(), state.grouping, state.scope, here());
    if (!state.entries.length) {
      close();
      say(mode === 'workspace' ? 'Nothing else on this workspace.' : 'Nothing to switch to.');
      return;
    }
    state.windowIndex = -1;
    state.selectedIndex = Model.initialIndex(state.entries, activeAddress(), direction);
    state.opened = true;
    state.revealed = false;
    clearTimeout(revealTimer);
    revealTimer = setTimeout(() => { if (state.opened) { reveal(); render(); } }, REVEAL_DELAY);
    render();
  }

  function across(direction) {
    if (!state.opened) return;
    const listed = listedWindows();
    if (state.windowIndex >= 0 && listed.length) {
      state.windowIndex = Model.wrap(state.windowIndex, direction, listed.length);
      render();
      return;
    }
    step(state.mode, direction);
  }

  function moveInList(direction) {
    const listed = listedWindows();
    if (!state.opened || !listed.length) return;
    const start = Model.windowEntries(selectedEntry(), activeAddress()).index;
    state.windowIndex = Model.windowStep(state.windowIndex, direction, listed.length, start);
    reveal();
    render();
  }

  function toggleGrouping() {
    if (!state.opened) return;
    const previous = selectedEntry();
    state.grouping = state.grouping === 'app' ? 'window' : 'app';
    state.entries = Model.buildEntries(snapshot(), state.grouping, state.scope, here());
    state.windowIndex = -1;
    state.selectedIndex = Model.indexAfterRegroup(state.entries, previous);
    render();
  }

  function close() {
    clearTimeout(revealTimer);
    clearTimeout(armTimer);
    Object.assign(state, { opened: false, revealed: false, entries: [], selectedIndex: -1, windowIndex: -1, lastPointer: null, hoverArmed: false });
    render();
  }

  function commit() {
    if (!state.opened) return;
    const target = selectedWindow();
    const quick = !state.revealed;
    close();
    if (target) bringForward(target, quick);
  }

  function cancel() {
    if (!state.opened) return;
    close();
    say('Closed without switching.');
  }

  // As the plugin does: a minimized window comes back to this workspace; then it is focused,
  // switching workspace if it's on another one.
  function bringForward(w, quick) {
    const where = w.minimized ? 'brought back from minimized' : (w.workspaceId === currentWorkspace ? 'same workspace' : `workspace ${w.workspaceId}`);
    if (w.minimized) {
      w.minimized = false;
      w.workspaceId = currentWorkspace;
      w.workspaceName = String(currentWorkspace);
    }
    currentWorkspace = w.workspaceId;
    history = Model.touchHistory(history, w.address);
    renderDesk();
    say(`${quick ? 'Quick switch: ' : ''}${APPS[w.key]}, ${w.title} (${where}).`);
  }

  // ---- Drawing the strip -----------------------------------------------------------------------
  function labelFor(item) {
    if (!item) return '';
    const name = nameFor(item);
    if (state.grouping === 'window') {
      const title = item.windows[0].title;
      return title && title !== name ? fill(t('label.window'), name, title) : name;
    }
    const count = item.windows.length;
    return count > 1 ? fill(tn('label.appWindows', count), name, String(count)) : name;
  }

  function render() {
    const show = state.opened && state.revealed;
    switcher.hidden = !show;
    if (!show) { switcher.innerHTML = ''; return; }
    const listed = listedWindows();
    const tiles = state.entries.map((item, i) => {
      const sel = i === state.selectedIndex;
      const count = item.windows.length;
      const badge = state.grouping === 'app' && count > 1 ? `<span class="sw-badge">${count}</span>` : '';
      const dot = item.windows.every((w) => w.minimized) ? '<span class="sw-dot"></span>' : '';
      const parent = sel && state.windowIndex >= 0 ? ' parent' : '';
      return `<div class="sw-tile${sel ? ' sel' : ''}${parent}" data-index="${i}" title="${esc(labelFor(item))}">${icon(item.windows[0].key)}${badge}${dot}</div>`;
    }).join('');
    let html = `<div class="sw-card"><div class="sw-tiles">${tiles}</div><div class="sw-label">${esc(labelFor(selectedEntry()))}</div></div>`;
    if (listed.length > 1) {
      const target = selectedWindow();
      const cells = listed.map((w, i) => {
        const where = w.minimized ? t('row.minimized') : fill(t('row.workspace'), w.workspaceName);
        const preview = w.minimized
          ? `<div class="sw-icon">${icon(w.key)}</div>`   // can't be captured: the app's icon
          : mock(w);
        return `<div class="sw-cell${i === state.windowIndex ? ' sel' : ''}" data-row="${i}">`
          + `<div class="sw-frame"><div class="sw-preview">${preview}</div></div>`
          + `<div class="sw-title">${esc(w.title || nameFor(selectedEntry()))}</div><div class="sw-where">${esc(where)}</div></div>`;
      }).join('');
      html += `<div class="sw-row"><span class="sw-notch"></span><div class="sw-cells">${cells}</div>`
        + `<div class="sw-detail">${esc(target ? target.title : '')}</div></div>`;
    }
    switcher.innerHTML = html;

    // Previews: each pretend window is drawn at 640 x 400, scaled into its frame.
    for (const preview of switcher.querySelectorAll('.sw-preview')) {
      const w = preview.querySelector('.win');
      if (w) w.style.transform = `scale(${preview.clientWidth / 640}, ${preview.clientHeight / 400})`;
    }
    // The tiles scroll to keep the selection in view, as the plugin's strip does.
    const tilesBox = switcher.querySelector('.sw-tiles');
    const selTile = switcher.querySelector('.sw-tile.sel');
    if (selTile) {
      const left = selTile.offsetLeft - tilesBox.offsetLeft;
      if (left < tilesBox.scrollLeft) tilesBox.scrollLeft = left;
      else if (left + selTile.offsetWidth > tilesBox.scrollLeft + tilesBox.clientWidth) tilesBox.scrollLeft = left + selTile.offsetWidth - tilesBox.clientWidth;
    }
    // The window row hangs under its app, its notch pointing at the tile.
    const row = switcher.querySelector('.sw-row');
    if (row && selTile) {
      const box = switcher.getBoundingClientRect();
      const tileBox = selTile.getBoundingClientRect();
      const card = switcher.querySelector('.sw-card').getBoundingClientRect();
      const center = tileBox.left + tileBox.width / 2 - box.left;
      const width = Math.min(row.offsetWidth, box.width - 24);
      const x = Math.max(12, Math.min(box.width - width - 12, center - width / 2));
      row.style.left = `${x}px`;
      row.style.maxWidth = `${box.width - 24}px`;
      row.style.top = `${card.bottom - box.top + 14 * parseFloat(getComputedStyle(screen).getPropertyValue('--u'))}px`;
      row.querySelector('.sw-notch').style.left = `${center - x}px`;
    }
    say(labelFor(selectedEntry()));
  }

  // ---- Keys: Space is Super --------------------------------------------------------------------
  let held = '';   // '', 'key' (Space held) or 'button' (the Super button latched)
  let demoMode = 'all';
  const superButton = $('#super-key');

  function hold(how) {
    held = how;
    superButton.setAttribute('aria-pressed', 'true');
  }
  function letGo() {
    held = '';
    superButton.setAttribute('aria-pressed', 'false');
    if (state.opened) commit();
  }
  function start() {
    desk.classList.add('started');
  }

  desk.addEventListener('focus', start);
  desk.addEventListener('keydown', (event) => {
    const { key, code } = event;
    if (key === ' ' || code === 'Space') {
      event.preventDefault();
      if (!event.repeat && !held) hold('key');
      return;
    }
    if (key === 'Tab') {
      if (!held) return;   // without Super, Tab moves on through the page as usual
      event.preventDefault();
      step(demoMode, event.shiftKey ? -1 : 1);
      return;
    }
    if (!state.opened) return;
    let handled = true;
    if (key === 'ArrowRight') across(1);
    else if (key === 'ArrowLeft') across(-1);
    else if (key === 'ArrowDown') moveInList(1);
    else if (key === 'ArrowUp') moveInList(-1);
    else if (code === 'Backquote') toggleGrouping();
    else if (key === 'Enter') commit();
    else if (key === 'Escape') cancel();
    else handled = false;
    if (handled) event.preventDefault();
  });
  desk.addEventListener('keyup', (event) => {
    if ((event.key === ' ' || event.code === 'Space') && held === 'key') letGo();
  });
  // Space let go somewhere else: as if the switch never finished.
  desk.addEventListener('blur', () => {
    if (held === 'key') {
      held = '';
      superButton.setAttribute('aria-pressed', 'false');
      if (state.opened) close();
    }
  });

  // The on-screen keys: Super latches (tap to hold, tap again to let go).
  superButton.addEventListener('click', () => {
    start();
    if (held === 'button') letGo();
    else hold('button');
  });
  $('#tab-key').addEventListener('click', () => {
    start();
    if (!held) { say('Hold Super first: hold Space on the desktop, or tap the Super key.'); return; }
    step(demoMode, 1);
  });
  for (const chip of document.querySelectorAll('.chip.mode')) {
    chip.addEventListener('click', () => {
      demoMode = chip.dataset.mode;
      for (const other of document.querySelectorAll('.chip.mode')) other.setAttribute('aria-pressed', String(other === chip));
      if (state.opened) close();
      say(demoMode === 'workspace'
        ? 'Tab now acts as Alt+Tab: the windows on this workspace, one each.'
        : 'Tab now acts as Super+Tab: every app, on every workspace.');
      desk.focus();
    });
  }

  // ---- The mouse -------------------------------------------------------------------------------
  // Hover selects only once the mouse really moves, and not in the first moment after the strip
  // shows (Tabanarchy.qml, pointerMoved).
  function moved(event) {
    const last = state.lastPointer;
    state.lastPointer = { x: event.clientX, y: event.clientY };
    return !!last && Math.abs(event.clientX - last.x) + Math.abs(event.clientY - last.y) >= 1 && state.hoverArmed;
  }
  switcher.addEventListener('pointermove', (event) => {
    if (event.pointerType !== 'mouse' || !moved(event)) return;
    const cell = event.target.closest('[data-row]');
    const tile = event.target.closest('[data-index]');
    if (cell) {
      const row = Number(cell.dataset.row);
      if (row !== state.windowIndex) { state.windowIndex = row; render(); }
    } else if (tile) {
      const index = Number(tile.dataset.index);
      if (index !== state.selectedIndex || state.windowIndex >= 0) { select(index); state.windowIndex = -1; render(); }
    }
  });
  switcher.addEventListener('click', (event) => {
    const cell = event.target.closest('[data-row]');
    const tile = event.target.closest('[data-index]');
    if (cell) { state.windowIndex = Number(cell.dataset.row); commit(); }
    else if (tile) { select(Number(tile.dataset.index)); commit(); }
    else if (!event.target.closest('.sw-card, .sw-row')) cancel();
    if (held === 'button') { held = ''; superButton.setAttribute('aria-pressed', 'false'); }
    desk.focus();
  });
  switcher.addEventListener('wheel', (event) => {
    if (!state.opened) return;
    event.preventDefault();
    step(state.mode, event.deltaY > 0 || event.deltaX > 0 ? 1 : -1);
  }, { passive: false });

  // ---- Start ---------------------------------------------------------------------------------
  scale();
  renderDesk();

  // ?demo=open: the strip open on Terminal with its second window picked, for the link-preview
  // image (with ?og, the screen alone at 1200 x 630).
  const params = new URLSearchParams(location.search);
  if (params.has('og')) document.body.classList.add('og');
  if (params.get('demo') === 'open') {
    desk.classList.add('started');
    scale();
    step('all', 1);
    select(state.entries.findIndex((e) => e.key === 'terminal'));
    reveal();
    state.windowIndex = 1;
    render();
  }

  // ---- The rest of the page (as on the fnstrip page) -----------------------------------------
  // The source links: from the tabanarchy-repo meta tag, once the repository is public.
  const repoUrl = document.querySelector('meta[name="tabanarchy-repo"]')?.content || '';
  if (/^https:\/\/github\.com\/[\w.-]+\/[\w.-]+$/.test(repoUrl)) {
    const repo = $('#repo');
    repo.href = repoUrl;
    repo.hidden = false;
    for (const link of document.querySelectorAll('.repo-link')) {
      link.href = repoUrl;
      link.hidden = false;
    }
    $('.repo-foot').hidden = false;
    // The install command names the repository.
    for (const code of document.querySelectorAll('#install pre code')) {
      code.textContent = code.textContent.replace('https://github.com/<owner>/tabanarchy', repoUrl);
    }
  }

  // The latest release, from the tabanarchy-version meta tag (filled in when published).
  const version = document.querySelector('meta[name="tabanarchy-version"]')?.content;
  if (/^\d+\.\d+\.\d+$/.test(version || '')) {
    for (const element of document.querySelectorAll('.version')) {
      element.querySelector('.version-number').textContent = version;
      element.querySelector('.version-link').href = repoUrl ? `${repoUrl}/releases/tag/v${version}` : '#install';
      element.hidden = false;
    }
  }

  // Copy buttons: the code block after each heading.
  for (const button of document.querySelectorAll('.copy-code')) {
    button.addEventListener('click', async () => {
      const code = button.closest('.code-head').nextElementSibling.querySelector('code');
      try {
        await navigator.clipboard.writeText(code.textContent);
        button.textContent = 'Copied';
      } catch {
        button.textContent = 'Select and copy';
      }
      setTimeout(() => { button.textContent = 'Copy'; }, 1600);
    });
  }

  // The reference folds away on phones (each part opens with a tap); open on wider screens.
  if (window.matchMedia('(max-width: 860px)').matches) {
    document.querySelectorAll('details.ref').forEach((d) => { d.open = false; });
  }

  // Floating jump arrows: hidden near the top, up and down in between, up only at the bottom.
  {
    const jump = $('.jump');
    const up = $('.jump-up');
    const down = $('.jump-down');
    const place = () => {
      const y = window.scrollY;
      const bottom = document.documentElement.scrollHeight - window.innerHeight;
      jump.hidden = y < 400;
      down.hidden = y >= bottom - 120;
    };
    up.addEventListener('click', () => window.scrollTo({ top: 0 }));
    down.addEventListener('click', () => window.scrollTo({ top: document.documentElement.scrollHeight }));
    window.addEventListener('scroll', place, { passive: true });
    place();
  }
})();
