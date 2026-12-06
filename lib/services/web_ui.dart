// Browser UI served by WebServerService. Self-contained (no CDN, no external
// fonts): works without internet and satisfies the strict CSP, which allows
// only same-origin scripts and styles (no inline code).

// Logo artwork generated from tool/branding/logo.py (OLED tile, metal clip).
const _logoArt =
    '<defs><linearGradient id="hc-bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="'
    '#16171C"/><stop offset="1" stop-color="#000000"/></linearGradient><radialGradient id="hc-g'
    'low" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="#6D5CFF" stop-opacity="0.22"/>'
    '<stop offset="1" stop-color="#6D5CFF" stop-opacity="0"/></radialGradient><linearGradient i'
    'd="hc-wave" gradientUnits="userSpaceOnUse" x1="204.8" y1="204.8" x2="819.2" y2="512"><stop'
    ' offset="0" stop-color="#8E7DFF"/><stop offset="1" stop-color="#5EE7F5"/></linearGradient>'
    '<linearGradient id="hc-metal" gradientUnits="userSpaceOnUse" x1="307.2" y1="430.08" x2="71'
    '6.8" y2="839.68"><stop offset="0" stop-color="#FFFFFF"/><stop offset="0.45" stop-color="#B'
    '7BECD"/><stop offset="0.7" stop-color="#E9EDF5"/><stop offset="1" stop-color="#8E96A8"/></'
    'linearGradient></defs><rect width="1024" height="1024" rx="230" fill="url(#hc-bg)"/><rect '
    'width="1024" height="1024" rx="230" fill="url(#hc-glow)"/><path d="M380.2 314.4 A172 172 0'
    ' 0 1 643.8 314.4 M283.7 233.4 A298 298 0 0 1 740.3 233.4" fill="none" stroke="url(#hc-wave'
    ')" stroke-width="54" stroke-linecap="round" stroke-linejoin="round"/><path d="M607 474 V70'
    '7 A95 95 0 0 1 417 707 V455.5 A63.5 63.5 0 0 1 544 455.5 V694.4 A32 32 0 0 1 480 694.4 V51'
    '5" fill="none" stroke="#4A5061" stroke-width="50" stroke-linecap="round" stroke-linejoin="'
    'round"/><path d="M607 474 V707 A95 95 0 0 1 417 707 V455.5 A63.5 63.5 0 0 1 544 455.5 V694'
    '.4 A32 32 0 0 1 480 694.4 V515" fill="none" stroke="url(#hc-metal)" stroke-width="44" stro'
    'ke-linecap="round" stroke-linejoin="round"/><path d="M607 474 V707 A95 95 0 0 1 417 707 V4'
    '55.5 A63.5 63.5 0 0 1 544 455.5 V694.4 A32 32 0 0 1 480 694.4 V515" fill="none" stroke="#F'
    'FFFFF" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity="0.8'
    '5" transform="translate(-8 -6)"/>';

const _logoSvg =
    '<svg class="logo" viewBox="0 0 1024 1024" aria-hidden="true">$_logoArt</svg>';

const faviconSvg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">$_logoArt</svg>';

String _escape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _head(String title) => '''<!doctype html>
<html lang="de">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="light dark">
<meta name="robots" content="noindex">
<title>${_escape(title)}</title>
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/style.css">
</head>''';

String loginPage(String device, {String? error}) => '''${_head('HomeClip')}
<body class="login">
<main class="login-card">
  $_logoSvg
  <h1>Home<span>Clip</span></h1>
  <p class="muted">Ablage von <strong>${_escape(device)}</strong></p>
  <form method="post" action="/login" autocomplete="off">
    <label for="pin">PIN</label>
    <input id="pin" name="pin" inputmode="numeric" pattern="[0-9]{6}" maxlength="6"
      autocomplete="one-time-code" placeholder="6-stellige PIN" required autofocus>
    ${error == null ? '' : '<p class="error" role="alert">${_escape(error)}</p>'}
    <button type="submit">Öffnen</button>
  </form>
  <p class="muted small">Die PIN steht in HomeClip unter Einstellungen → Webserver.</p>
</main>
</body>
</html>''';

String appPage(String device) => '''${_head('HomeClip – $device')}
<body>
<header class="bar">
  <div class="brand">$_logoSvg<div><h1>Home<span>Clip</span></h1>
    <p class="muted small" id="device">${_escape(device)}</p></div></div>
  <form method="post" action="/logout"><button class="ghost" type="submit">Abmelden</button></form>
</header>
<main class="wrap">
  <section class="composer" id="drop">
    <textarea id="text" rows="2" placeholder="Text, Link oder Notiz hinzufügen …"></textarea>
    <div class="composer-actions">
      <label class="button ghost" for="files">Dateien wählen</label>
      <input id="files" type="file" multiple hidden>
      <button id="send" type="button">Hinzufügen</button>
    </div>
    <p class="muted small">Oder Dateien hierher ziehen. Alles wird mit deinen HomeClip-Geräten synchronisiert.</p>
    <div class="progress" id="progress" hidden><div id="progress-bar"></div></div>
  </section>
  <nav class="filters" id="filters">
    <button type="button" data-kind="" class="chip active">Alle</button>
    <button type="button" data-kind="text" class="chip">Texte</button>
    <button type="button" data-kind="image" class="chip">Bilder</button>
    <button type="button" data-kind="video" class="chip">Videos</button>
    <button type="button" data-kind="file" class="chip">Dateien</button>
    <input id="search" type="search" placeholder="Suchen">
  </nav>
  <section id="list" class="list" aria-live="polite"></section>
  <p id="empty" class="empty muted" hidden>Keine Einträge.</p>
</main>
<div id="toast" class="toast" role="status" hidden></div>
<div id="viewer" class="viewer" hidden><img id="viewer-img" alt=""></div>
<script src="/app.js"></script>
</body>
</html>''';

const webStyle = r'''
:root{--canvas:#FAFAFA;--card:#fff;--ink:#171717;--muted:#666;--line:#EBEBEB;
--primary:#171717;--on-primary:#fff;--cyan:#0F8B74;--danger:#EE0000;--image:#AB570A;
--video:#C41562;--file:#0F8B74;--text:#0070F3;
--shadow:0 1px 1px rgba(0,0,0,.02),0 2px 2px rgba(0,0,0,.04)}
@media (prefers-color-scheme:dark){:root{--canvas:#000;--card:#0A0A0A;--ink:#EDEDED;
--muted:#A1A1A1;--line:#1F1F1F;--primary:#EDEDED;--on-primary:#0A0A0A;--danger:#FF4D4D;
--image:#F5A623;--video:#F75F8F;--file:#50E3C2;--text:#52A8FF;--shadow:none}}
*{box-sizing:border-box}
[hidden]{display:none!important}
html,body{margin:0;background:var(--canvas);color:var(--ink);
font:15px/1.5 Geist,Inter,system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;letter-spacing:-.01em}
button,.button,input,textarea{font:inherit}
.muted{color:var(--muted)}.small{font-size:13px;margin:4px 0 0}
h1{margin:0;font-size:20px;font-weight:600;letter-spacing:-.8px}h1 span{color:var(--muted)}
.logo{width:40px;height:40px;flex:none}
button,.button{border:0;border-radius:999px;padding:10px 18px;background:var(--primary);
color:var(--on-primary);font-weight:500;cursor:pointer;display:inline-flex;align-items:center;gap:6px}
button.ghost,.button.ghost{background:var(--card);color:var(--ink);border:1px solid var(--line);font-weight:500}
button:disabled{opacity:.5;cursor:default}
.login{display:grid;place-items:center;min-height:100vh;padding:16px}
.login-card{width:100%;max-width:360px;background:var(--card);border:1px solid var(--line);
border-radius:12px;padding:28px;text-align:center;box-shadow:var(--shadow)}
.login-card .logo{width:72px;height:72px;margin-bottom:12px}
.login-card form{display:grid;gap:10px;margin-top:18px;text-align:left}
.login-card input{padding:12px 14px;border-radius:8px;border:1px solid var(--line);
background:var(--canvas);color:var(--ink);font-size:22px;letter-spacing:6px;text-align:center}
.error{color:var(--danger);margin:0}
.bar{position:sticky;top:0;z-index:5;display:flex;justify-content:space-between;align-items:center;
gap:12px;padding:12px max(16px,env(safe-area-inset-left));background:color-mix(in srgb,var(--canvas) 85%,transparent);
backdrop-filter:blur(16px);border-bottom:1px solid var(--line)}
.brand{display:flex;align-items:center;gap:10px;min-width:0}
.wrap{max-width:900px;margin:0 auto;padding:16px}
.composer{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:14px;box-shadow:var(--shadow)}
.composer.drag{outline:2px dashed var(--primary)}
.composer textarea{width:100%;resize:vertical;border:1px solid var(--line);border-radius:12px;
padding:10px 12px;background:var(--canvas);color:var(--ink)}
.composer-actions{display:flex;gap:8px;justify-content:flex-end;margin-top:10px;flex-wrap:wrap}
.progress{height:6px;border-radius:3px;background:var(--line);margin-top:10px;overflow:hidden}
.progress div{height:100%;width:0;background:var(--primary);transition:width .2s}
.filters{display:flex;gap:8px;align-items:center;margin:16px 0 8px;flex-wrap:wrap}
.chip{background:var(--card);color:var(--ink);border:1px solid var(--line);padding:6px 12px;
border-radius:999px;font-weight:600}
.chip.active{background:var(--primary);color:var(--on-primary);border-color:transparent}
.filters input{flex:1;min-width:140px;padding:8px 12px;border-radius:999px;border:1px solid var(--line);
background:var(--card);color:var(--ink)}
.list{display:grid;gap:8px}
.row{display:flex;gap:12px;align-items:center;background:var(--card);border:1px solid var(--line);
border-radius:12px;padding:10px;box-shadow:var(--shadow);min-width:0}
.thumb{width:56px;height:56px;border-radius:12px;flex:none;display:grid;place-items:center;
font-weight:800;font-size:12px;overflow:hidden;background:color-mix(in srgb,var(--k) 16%,transparent);color:var(--k);
border:0;padding:0;cursor:default}
.thumb img{width:100%;height:100%;object-fit:cover}
button.thumb{cursor:zoom-in}
.k-text{--k:var(--text)}.k-image{--k:var(--image)}.k-video{--k:var(--video)}.k-file{--k:var(--file)}
.body{flex:1;min-width:0}
.title{font-weight:600;overflow:hidden;text-overflow:ellipsis;display:-webkit-box;-webkit-line-clamp:2;
-webkit-box-orient:vertical;word-break:break-word;white-space:pre-wrap}
.meta{font-size:12px;color:var(--muted);margin-top:2px}
.actions{display:flex;gap:6px;flex:none}
.actions button,.actions a{padding:8px 10px;border-radius:10px;font-size:13px}
.actions a{background:var(--primary);color:var(--on-primary);text-decoration:none;font-weight:700}
.row video{width:100%;max-height:60vh;border-radius:12px;margin-top:8px;background:#000}
.empty{text-align:center;padding:40px 0}
.toast{position:fixed;left:50%;bottom:max(20px,env(safe-area-inset-bottom));transform:translateX(-50%);
background:var(--ink);color:var(--canvas);padding:10px 16px;border-radius:12px;font-weight:600;
max-width:calc(100% - 32px);z-index:20}
.viewer{position:fixed;inset:0;background:rgba(0,0,0,.92);display:grid;place-items:center;z-index:30;cursor:zoom-out}
.viewer img{max-width:100%;max-height:100%;object-fit:contain}
@media (max-width:560px){.row{flex-wrap:wrap}.actions{width:100%;justify-content:flex-end}}
''';

const webScript = r'''
(() => {
  'use strict';
  const $ = (id) => document.getElementById(id);
  const list = $('list'), empty = $('empty'), toastEl = $('toast');
  let items = [], kind = '', query = '', version = -1, toastTimer = 0;
  const openVideos = new Set();

  const toast = (msg) => {
    toastEl.textContent = msg; toastEl.hidden = false;
    clearTimeout(toastTimer); toastTimer = setTimeout(() => { toastEl.hidden = true; }, 3200);
  };
  const api = async (url, options = {}) => {
    const res = await fetch(url, { credentials: 'same-origin', ...options,
      headers: { 'X-HomeClip': '1', ...(options.headers || {}) } });
    if (res.status === 401) { location.reload(); throw new Error('Bitte neu anmelden'); }
    let data = {};
    try { data = await res.json(); } catch (_) {}
    if (!res.ok && res.status !== 207) throw new Error(data.error || ('Fehler ' + res.status));
    return data;
  };
  const size = (b) => b < 1024 ? b + ' B' : b < 1048576 ? Math.round(b / 1024) + ' KB'
    : b < 1073741824 ? (b / 1048576).toFixed(1) + ' MB' : (b / 1073741824).toFixed(2) + ' GB';
  const when = (iso) => {
    const d = new Date(iso), now = new Date();
    const t = d.toLocaleTimeString('de-AT', { hour: '2-digit', minute: '2-digit' });
    const days = Math.round((new Date(now.toDateString()) - new Date(d.toDateString())) / 864e5);
    if (days === 0) return 'Heute ' + t;
    if (days === 1) return 'Gestern ' + t;
    return d.toLocaleDateString('de-AT') + ' · ' + t;
  };
  const el = (tag, cls, text) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  };
  const copyText = async (text) => {
    // Plain HTTP in the LAN is not a "secure context": the async clipboard
    // API is unavailable there, so fall back to execCommand.
    try {
      if (navigator.clipboard && window.isSecureContext) { await navigator.clipboard.writeText(text); return true; }
    } catch (_) {}
    const area = el('textarea'); area.value = text; area.setAttribute('readonly', '');
    area.className = 'offscreen'; area.style.position = 'fixed'; area.style.opacity = '0';
    document.body.appendChild(area); area.select();
    let ok = false; try { ok = document.execCommand('copy'); } catch (_) {}
    area.remove(); return ok;
  };
  const label = { text: 'TXT', image: 'IMG', video: 'VID', file: 'DAT' };

  const render = () => {
    const q = query.toLowerCase();
    const shown = items.filter((it) => (!kind || it.kind === kind) &&
      (!q || (it.text || it.name || '').toLowerCase().includes(q)));
    list.replaceChildren();
    empty.hidden = shown.length > 0;
    for (const it of shown) {
      const row = el('article', 'row k-' + it.kind);
      const fileUrl = '/files/' + encodeURIComponent(it.id);
      let thumb;
      if (it.kind === 'image' && it.available) {
        thumb = el('button', 'thumb'); thumb.type = 'button'; thumb.title = 'Vergrößern';
        const img = el('img'); img.loading = 'lazy'; img.decoding = 'async'; img.alt = it.name || '';
        img.src = fileUrl; thumb.appendChild(img);
        thumb.addEventListener('click', () => { $('viewer-img').src = fileUrl; $('viewer').hidden = false; });
      } else {
        thumb = el('div', 'thumb', label[it.kind] || 'DAT');
      }
      const body = el('div', 'body');
      body.appendChild(el('div', 'title', it.kind === 'text' ? it.text : (it.name || 'Datei')));
      const meta = [when(it.created)];
      if (it.kind !== 'text') meta.unshift(size(it.size));
      if (it.kind !== 'text' && !it.available) meta.push('noch nicht auf diesem Gerät');
      body.appendChild(el('div', 'meta', meta.join('  ·  ')));
      const actions = el('div', 'actions');
      if (it.kind === 'text') {
        const copy = el('button', '', 'Kopieren'); copy.type = 'button';
        copy.addEventListener('click', async () => toast(await copyText(it.text) ? 'Kopiert' : 'Kopieren nicht möglich'));
        actions.appendChild(copy);
      } else if (it.available) {
        if (it.kind === 'video') {
          const play = el('button', 'ghost', openVideos.has(it.id) ? 'Schließen' : 'Abspielen'); play.type = 'button';
          play.addEventListener('click', () => { openVideos.has(it.id) ? openVideos.delete(it.id) : openVideos.add(it.id); render(); });
          actions.appendChild(play);
        }
        const dl = el('a', '', 'Laden'); dl.href = fileUrl + '?download=1'; dl.setAttribute('download', it.name || '');
        actions.appendChild(dl);
      } else {
        const fetchBtn = el('button', 'ghost', 'Auf Gerät holen'); fetchBtn.type = 'button';
        fetchBtn.addEventListener('click', async () => {
          fetchBtn.disabled = true; fetchBtn.textContent = 'Wird geholt …';
          try { await api('/api/fetch/' + encodeURIComponent(it.id), { method: 'POST' }); toast('Datei geholt'); await load(true); }
          catch (e) { toast(e.message); fetchBtn.disabled = false; fetchBtn.textContent = 'Auf Gerät holen'; }
        });
        actions.appendChild(fetchBtn);
      }
      row.append(thumb, body, actions);
      if (it.kind === 'video' && it.available && openVideos.has(it.id)) {
        const wrap = el('div'); wrap.className = 'body';
        const video = el('video'); video.controls = true; video.preload = 'metadata'; video.src = fileUrl;
        wrap.appendChild(video); row.appendChild(wrap);
      }
      list.appendChild(row);
    }
  };

  const load = async (force) => {
    try {
      const data = await api('/api/items', { method: 'GET' });
      if (!force && data.version === version && JSON.stringify(data.items) === JSON.stringify(items)) return;
      version = data.version; items = data.items; render();
    } catch (e) { /* keep last state; next poll retries */ }
  };

  const upload = (files) => new Promise((resolve) => {
    if (!files.length) return resolve();
    const form = new FormData();
    for (const f of files) form.append('files', f, f.name);
    const xhr = new XMLHttpRequest();
    const bar = $('progress'), fill = $('progress-bar');
    bar.hidden = false; fill.style.width = '0%';
    xhr.upload.onprogress = (e) => { if (e.lengthComputable) fill.style.width = (e.loaded / e.total * 100) + '%'; };
    xhr.onloadend = () => {
      bar.hidden = true;
      let data = {}; try { data = JSON.parse(xhr.responseText); } catch (_) {}
      if (xhr.status === 401) location.reload();
      else if (data.error) toast(data.error);
      else toast(files.length === 1 ? 'Datei hinzugefügt' : files.length + ' Dateien hinzugefügt');
      load(true); resolve();
    };
    xhr.open('POST', '/api/upload'); xhr.setRequestHeader('X-HomeClip', '1'); xhr.send(form);
  });

  $('send').addEventListener('click', async () => {
    const text = $('text').value.trim();
    const files = Array.from($('files').files);
    if (!text && !files.length) { $('files').click(); return; }
    $('send').disabled = true;
    try {
      if (text) { await api('/api/text', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ text }) }); $('text').value = ''; toast('Text hinzugefügt'); }
      if (files.length) { await upload(files); $('files').value = ''; }
      await load(true);
    } catch (e) { toast(e.message); } finally { $('send').disabled = false; }
  });
  $('files').addEventListener('change', async () => { const f = Array.from($('files').files); $('files').value = ''; await upload(f); });
  $('text').addEventListener('keydown', (e) => { if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) $('send').click(); });
  const drop = $('drop');
  ['dragenter', 'dragover'].forEach((t) => drop.addEventListener(t, (e) => { e.preventDefault(); drop.classList.add('drag'); }));
  ['dragleave', 'drop'].forEach((t) => drop.addEventListener(t, (e) => { e.preventDefault(); drop.classList.remove('drag'); }));
  drop.addEventListener('drop', (e) => upload(Array.from(e.dataTransfer.files)));
  $('filters').addEventListener('click', (e) => {
    const b = e.target.closest('.chip'); if (!b) return;
    kind = b.dataset.kind; document.querySelectorAll('.chip').forEach((c) => c.classList.toggle('active', c === b)); render();
  });
  $('search').addEventListener('input', (e) => { query = e.target.value; render(); });
  $('viewer').addEventListener('click', () => { $('viewer').hidden = true; $('viewer-img').removeAttribute('src'); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') $('viewer').hidden = true; });

  load(true);
  setInterval(() => { if (!document.hidden) load(false); }, 4000);
})();
''';
