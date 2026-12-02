// CTW Launcher Site Bridge (POC). Talks only to the local native host "com.startapp.sitebridge".
// Requests from the app: ping, lookup (name + icon of a URL), tabs (all open tabs).
const HOST = 'com.startapp.sitebridge';
const MAX_ICON_BYTES = 262144;
const FETCH_TIMEOUT_MS = 8000;

function decodeEntities(s) {
  return s.replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
    .replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(parseInt(d, 10)))
    .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&');
}
function attr(tag, name) {
  const m = new RegExp('\\b' + name + '\\s*=\\s*("([^"]*)"|\'([^\']*)\'|([^\\s>]+))', 'i').exec(tag);
  return m ? decodeEntities(m[2] ?? m[3] ?? m[4] ?? '') : null;
}
function b64(bytes) {
  let s = ''; const step = 0x8000;
  for (let i = 0; i < bytes.length; i += step) s += String.fromCharCode.apply(null, bytes.subarray(i, i + step));
  return btoa(s);
}
async function sha256Hex(bytes) {
  const d = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(d)).map((b) => b.toString(16).padStart(2, '0')).join('');
}
async function timedFetch(url, ms = FETCH_TIMEOUT_MS) {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), ms);
  try { return await fetch(url, { redirect: 'follow', credentials: 'omit', cache: 'no-store', signal: ctl.signal }); }
  finally { clearTimeout(timer); }
}
// A saved site on this computer or local network is fine, but a public page must not make us
// fetch an icon from a local or private address (localhost, 10.x, 192.168.x, 172.16-31.x, 169.254.x, *.local).
function isPrivateHost(host) {
  const h = String(host || '').toLowerCase().replace(/^\[|\]$/g, '');
  if (h === 'localhost' || h.endsWith('.localhost') || h.endsWith('.local') || h.endsWith('.internal')) return true;
  const m = /^(\d+)\.(\d+)\.(\d+)\.(\d+)$/.exec(h);
  if (m) { const a = +m[1], b = +m[2]; return a === 10 || a === 127 || a === 0 || (a === 169 && b === 254) || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168); }
  return h.includes(':') && (h === '::1' || h.startsWith('fc') || h.startsWith('fd') || h.startsWith('fe80'));
}
function hostOf(u) { try { return new URL(u).hostname; } catch { return ''; } }
async function readIcon(url) {
  const r = await timedFetch(url);
  if (!r.ok) return { error: 'http ' + r.status };
  const bytes = new Uint8Array(await r.arrayBuffer());
  if (bytes.length === 0) return { error: 'empty' };
  if (bytes.length > MAX_ICON_BYTES) return { error: 'too large' };
  return { mime: (r.headers.get('content-type') || '').split(';')[0], bytes };
}
function pickIcons(html, baseUrl) {
  const found = [];
  for (const m of html.matchAll(/<link\b[^>]*>/gi)) {
    const tag = m[0]; const rel = (attr(tag, 'rel') || '').toLowerCase(); const href = attr(tag, 'href');
    if (!href || !/\bicon\b/.test(rel) || /mask-icon/.test(rel)) continue;
    let abs; try { abs = new URL(href, baseUrl).href; } catch { continue; }
    if (abs.startsWith('data:')) continue;
    const sizes = attr(tag, 'sizes') || ''; const n = parseInt(sizes, 10) || 0;
    const type = (attr(tag, 'type') || '').toLowerCase();
    found.push({ url: abs, size: n, svg: type.includes('svg') || /\.svg(\?|$)/i.test(abs), apple: rel.includes('apple') });
  }
  // prefer non-SVG (the app cannot decode SVG), a size near 32..64, then declared order
  const score = (f) => (f.svg ? -1000 : 0) + (f.apple ? -5 : 0) + (f.size === 0 ? 0 : -Math.abs(f.size - 48) / 8);
  return found.sort((a, b) => score(b) - score(a));
}
async function browserFaviconApi(url) {
  try {
    const r = await fetch(chrome.runtime.getURL('/_favicon/?pageUrl=' + encodeURIComponent(url) + '&size=32'));
    if (!r.ok) return { error: 'http ' + r.status };
    const bytes = new Uint8Array(await r.arrayBuffer());
    return { bytes: bytes.length, sha: await sha256Hex(bytes), mime: r.headers.get('content-type') || '' };
  } catch (e) { return { error: String(e && e.message || e) }; }
}
async function lookup(url) {
  const t0 = Date.now();
  const out = { url, reachable: false };
  let html = '';
  try {
    const r = await timedFetch(url);
    out.reachable = true; out.status = r.status; out.finalUrl = r.url;
    const ct = r.headers.get('content-type') || '';
    if (/html|xml|text/i.test(ct) || ct === '') html = (await r.text()).slice(0, 300000);
  } catch (e) { out.error = String(e && e.message || e); }
  if (out.reachable) {
    const t = /<title[^>]*>([\s\S]*?)<\/title>/i.exec(html);
    if (t) out.title = decodeEntities(t[1]).replace(/\s+/g, ' ').trim();
    const og = /<meta\b[^>]*property\s*=\s*["']og:site_name["'][^>]*>/i.exec(html);
    if (og) { const c = attr(og[0], 'content'); if (c) out.siteName = c.trim(); }
    const base = out.finalUrl || url;
    const candidates = pickIcons(html, base).map((f) => f.url);
    try { candidates.push(new URL('/favicon.ico', base).href); } catch { }
    out.iconTried = [];
    const publicSite = !isPrivateHost(hostOf(base));
    for (const c of [...new Set(candidates)].filter((c) => !(publicSite && isPrivateHost(hostOf(c)))).slice(0, 4)) {
      try {
        const ic = await readIcon(c);
        out.iconTried.push(c + (ic.error ? ' -> ' + ic.error : ' -> ok'));
        if (ic.bytes) { out.iconUrl = c; out.iconMime = ic.mime; out.iconBase64 = b64(ic.bytes); out.iconBytes = ic.bytes.length; break; }
      } catch (e) { out.iconTried.push(c + ' -> ' + String(e && e.message || e)); }
    }
  }
  out.browserFavicon = await browserFaviconApi(out.finalUrl || url);
  out.ms = Date.now() - t0;
  return out;
}
async function allTabs() {
  const tabs = await chrome.tabs.query({});
  return tabs.map((t) => ({ windowId: t.windowId, index: t.index, active: t.active, incognito: !!t.incognito, discarded: !!t.discarded, title: t.title || '', url: t.url || '', favIconUrl: t.favIconUrl || '' }));
}
async function handle(port, req) {
  try {
    if (!req || typeof req.cmd !== 'string') return;
    if (req.cmd === 'ping') return port.postMessage({ id: req.id, ok: true, version: chrome.runtime.getManifest().version });
    if (req.cmd === 'lookup' && typeof req.url === 'string' && /^https?:\/\//i.test(req.url)) return port.postMessage({ id: req.id, ok: true, result: await lookup(req.url) });
    if (req.cmd === 'tabs') return port.postMessage({ id: req.id, ok: true, tabs: await allTabs() });
    port.postMessage({ id: req.id, ok: false, error: 'unknown command' });
  } catch (e) { try { port.postMessage({ id: req && req.id, ok: false, error: String(e && e.message || e) }); } catch { } }
}
let port = null; let retry = 0;
function connect() {
  if (port) return;                       // one connection only: a second one would start a second host process
  try {
    const p = chrome.runtime.connectNative(HOST);
    port = p;
    p.onMessage.addListener((m) => handle(p, m));
    p.onDisconnect.addListener(() => { if (port === p) port = null; void chrome.runtime.lastError; setTimeout(connect, Math.min(30000, 1000 * (++retry))); });
  } catch (e) { port = null; setTimeout(connect, 5000); }
}
chrome.runtime.onStartup.addListener(connect);
chrome.runtime.onInstalled.addListener(connect);
connect();
