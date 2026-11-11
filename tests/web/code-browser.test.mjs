// Eden Code's Browser pane (web/features/code-browser.js, app/browser-pane-lib.js): its pure
// helpers (addresses, tabs, the dev server it offers, the width, what lies over the slot,
// Select element's rule) and the pane itself in a stand-in window with a fake app browser:
// the toolbar and tabs, the native view placed over the slot and stepped aside for an overlay,
// taken off when the pane closes, the dev server opened by itself, the agent watched and held
// while the owner has taken over, and Select element.
// node --test tests/web/
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';
import { elFor, load, makeDocument } from './fixtures/stand-dom.mjs';

const require = createRequire(import.meta.url);
const B = require('../../src/jarvis/web/features/code-browser.js');
const lib = require('../../app/browser-pane-lib.js');
const source = readFileSync(new URL('../../src/jarvis/web/features/code-browser.js', import.meta.url), 'utf8');
const web = (name) => readFileSync(new URL(`../../src/jarvis/web/${name}`, import.meta.url), 'utf8');

// ── pure parts ──

test('what is typed: an address, a page on this Mac, or words to search for', () => {
  for (const s of ['https://example.com', 'example.com', 'example.com/a?b=1', 'localhost:5173', 'localhost', '127.0.0.1:8000/x', 'app.localhost', 'devbox:8080', 'printer.local', '[::1]:3000', 'file:///Users/me/a.html', 'about:blank']) {
    assert.equal(B.addressKind(s), 'url', s);
  }
  for (const s of ['weather', 'how to center a div', 'react hooks', 'host:99999']) assert.equal(B.addressKind(s), 'search', s);
  assert.equal(B.addressKind('   '), 'empty');
  assert.equal(B.fieldText('about:blank'), '');
  assert.equal(B.fieldText('http://localhost:3000/'), 'http://localhost:3000/');
});

test('pages on this Mac, and what Select element works on (S29)', () => {
  for (const u of ['http://localhost:5173/', 'https://app.localhost/', 'http://127.0.0.1:8000/', 'http://[::1]:3000/']) assert.ok(B.isLocalUrl(u), u);
  for (const u of ['https://example.com/', 'http://localhost.evil.com/', 'http://192.168.1.4/', 'file:///etc/passwd', '']) assert.ok(!B.isLocalUrl(u), u);
  assert.equal(B.pickBlocked('http://localhost:5173/'), '');
  assert.equal(B.pickBlocked('file:///Users/me/site/index.html'), '');  // (the app checks it's one the owner opened)
  assert.equal(B.pickBlocked('https://example.com/'), B.NOT_LOCAL);
  assert.match(B.NOT_LOCAL, /dev server/);
});

test('tabs: their words, and the session that opened one', () => {
  assert.equal(B.tabTitle({ title: 'Docs', url: 'https://x.dev/' }), 'Docs');
  assert.equal(B.tabTitle({ title: 'https://x.dev/', url: 'https://x.dev/' }), 'x.dev');
  assert.equal(B.tabTitle({ title: '', url: '' }), 'New tab');
  assert.equal(B.sessionOf('code:12'), 12);
  assert.equal(B.sessionOf('jarvis'), null);
  assert.equal(B.sessionOf(''), null);
});

test('the dev server offered: a live one to open (ready first), else one to start; none when it shows', () => {
  const project = '/p/app';
  const servers = [
    { key: 'a', project, name: 'api', url: 'http://localhost:8000', status: 'starting' },
    { key: 'w', project, name: 'web', url: 'http://localhost:5173', status: 'ready' },
    { key: 'x', project: '/other', name: 'other', url: 'http://localhost:9000', status: 'running' },
    { key: 'd', project, name: 'dead', url: '', status: 'exited' },
  ];
  assert.deepEqual(B.devOffer({ servers, project, shown: '' }), { kind: 'open', name: 'web', url: 'http://localhost:5173', key: 'w' });
  assert.equal(B.devOffer({ servers, project, shown: 'http://localhost:5173/about' }), null);  // already on it
  assert.deepEqual(B.devOffer({ servers: [servers[0]], project }), { kind: 'starting', name: 'api', url: 'http://localhost:8000', key: 'a' });
  assert.deepEqual(B.devOffer({ servers: [], configs: [{ name: 'web' }], project }), { kind: 'start', name: 'web' });
  assert.equal(B.devOffer({ servers, project: '' }), null);
  assert.ok(B.blankish('') && B.blankish('about:blank') && B.blankish('https://www.google.com/') && B.blankish('https://duckduckgo.com'));
  assert.ok(!B.blankish('https://www.google.com/search?q=x') && !B.blankish('http://localhost:3000/'));
});

test('the pane is half the window by default, and never squeezes the conversation out', () => {
  assert.equal(B.paneWidth(0, 1400), 700);
  assert.equal(B.paneWidth(900, 1400), 900);
  assert.equal(B.paneWidth(1300, 1400), 1400 - B.MAIN_MIN);
  assert.equal(B.paneWidth(100, 1400), B.MIN_W);
  assert.equal(B.paneWidth(0, 500), B.MIN_W);
});

test('what lies over the slot is found anywhere on it, corners included', () => {
  const rect = { left: 600, top: 100, right: 1200, bottom: 800, width: 600, height: 700 };
  const pts = B.probePoints(rect);
  assert.ok(pts.length >= 16 && pts.every(([x, y]) => x > 600 && x < 1200 && y > 100 && y < 800));
  const slot = {};
  assert.equal(B.covered(rect, () => slot, (n) => n === slot), false);
  // a menu over the top-right corner only
  const menu = {};
  assert.equal(B.covered(rect, (x, y) => (x > 1100 && y < 160 ? menu : slot), (n) => n === slot), true);
  assert.deepEqual(B.probePoints({ width: 0, height: 0 }), []);
  assert.equal(B.rectKey({ x: 1.2, y: 2, width: 300.6, height: 40 }), '1,2,301,40');
});

test('the banner says who is using the browser', () => {
  assert.equal(B.agentWords({ kind: 'tab', session: 3 }, (id) => `Fix login (${id})`), 'Eden is using the browser · Fix login (3)');
  assert.equal(B.agentWords({ kind: 'check' }), 'Eden is checking its work in a hidden preview');
  assert.equal(B.agentWords(null), '');
});

test('the view goes inside the window, zoomed, and comes off when nothing of the slot shows', () => {
  assert.deepEqual(lib.viewRect({ x: 600, y: 120, width: 580, height: 640 }, 1, { width: 1240, height: 820 }), { x: 600, y: 120, width: 580, height: 640 });
  assert.deepEqual(lib.viewRect({ x: 100, y: 50, width: 200, height: 100 }, 1.25), { x: 125, y: 63, width: 250, height: 125 });
  // past the window's right and bottom edges: cut to the window
  assert.deepEqual(lib.viewRect({ x: 1000, y: 700, width: 400, height: 300 }, 1, { width: 1240, height: 820 }), { x: 1000, y: 700, width: 240, height: 120 });
  assert.equal(lib.viewRect({ x: 0, y: 0, width: 0, height: 0 }), null);  // the pane mid-close: off, never a 0 × 0 page
  assert.equal(lib.viewRect({ x: 2000, y: 10, width: 300, height: 300 }, 1, { width: 1240, height: 820 }), null);  // all outside
  assert.equal(lib.viewRect({ x: 'a', y: 0, width: 10, height: 10 }), null);
  assert.equal(lib.viewRect(null), null);
});

test('only a web page opens in the default browser', () => {
  assert.equal(lib.externalUrl('https://example.com/a'), 'https://example.com/a');
  assert.equal(lib.externalUrl('http://localhost:3000/'), 'http://localhost:3000/');
  for (const u of ['file:///etc/passwd', 'javascript:alert(1)', 'data:text/html,x', 'eden-app://x', '', null]) assert.equal(lib.externalUrl(u), '', String(u));
});

// ── the pane in a stand-in window ──

function stand({ url = '' } = {}) {
  const document = makeDocument();
  document.body.setAttribute('data-app', 'eden-code');
  document.body.style.setProperty = (k, v) => { document.body.style[k] = v; };
  document.createElementNS = (_ns, tag) => document.createElement(tag);
  const el = elFor(document);
  const cc = el('div'); cc.id = 'cc';
  const btn = el('button', 'jc-tool'); btn.id = 'jc-browser';
  const pane = el('aside', 'jc-pane'); pane.id = 'jc-pane'; pane.hidden = true;
  const body = el('div'); body.id = 'jc-pane-body';
  pane.append(body);
  cc.append(btn, pane);
  document.body.append(cc);
  const calls = [];
  const listeners = {};
  const fakeBrowser = {
    place: async (b) => { calls.push(['place', b]); return true; },
    park: async () => { calls.push(['park']); return 'data:image/jpeg;base64,AAAA'; },
    hide: async () => { calls.push(['hide']); },
    nav: (action, u) => calls.push(['nav', action, u]),
    tab: (action, id, u) => calls.push(['tab', action, id, u]),
    external: async () => calls.push(['external']),
    devtools: async () => { calls.push(['devtools']); return true; },
    onState: (fn) => { listeners.state = fn; },
    onPageFullscreen: (fn) => { listeners.full = fn; },
    find: (o) => calls.push(['find', o]),
    onFound: (fn) => { listeners.found = fn; },
    onDownload: (fn) => { listeners.download = fn; },
    onNote: (fn) => { listeners.note = fn; },
    onEscape: (fn) => { listeners.escape = fn; },
    shortcut: (a) => calls.push(['shortcut', a]),
    shields: (a) => calls.push(['shields', a]),
    download: (id, a) => calls.push(['download', id, a]),
    data: async (a, u, t) => { calls.push(['data', a, u, t]); return { bookmarks: [{ url: u }] }; },
    pane: async (m) => { calls.push(['pane', m]); return paneAnswers[m.action] !== undefined ? (typeof paneAnswers[m.action] === 'function' ? paneAnswers[m.action](m) : paneAnswers[m.action]) : true; },
  };
  const paneAnswers = {};
  const invoked = [];
  const featureAnswers = {};
  const bridgeOn = {};
  const frames = [];
  const timers = [];
  const attached = [];
  const observers = [];
  const handlers = {};
  const sent = [];
  const notes = [];
  const panes = new Map();
  const picks = [];
  const F = {
    el, t: (x) => x, $: (id) => document.getElementById(id),
    send: (m) => { sent.push(m); return true; },
    on: (type, fn) => { (handlers[type] ||= []).push(fn); },
    registerPane: (id, p) => panes.set(id, p), registerMoreItem() {},
    openPane: (id) => { pane.dataset.kind = id; pane.hidden = false; },
    currentTask: () => ({ id: 7, kind: 'code', path: '/p/app' }),
  };
  const win = {
    jarvisFeatures: F,
    jarvisApp: {
      browser: fakeBrowser,
      feature: {
        invoke: async (ch, m) => { invoked.push([ch, m]); return featureAnswers[ch] !== undefined ? featureAnswers[ch] : { ok: false }; },
        on: (ch, fn) => { bridgeOn[ch] = fn; },
      },
    },
    jarvisCodePick: { available: () => true, start: async () => { picks.push('start'); } },
    innerWidth: 1400,
    // the window's own listeners (the capture phase's, heard before any element's)
    addEventListener: (type, fn) => { (winOn[type] ||= []).push(fn); },
  };
  const winOn = {};
  class MO { constructor(fn) { this.fn = fn; observers.push(this); } observe() {} disconnect() {} }
  let pointed = null;  // what elementFromPoint finds (null: the slot)
  document.elementFromPoint = () => pointed || document.querySelector('.cb-slot');
  const scope = {
    window: win, document, MutationObserver: MO, localStorage: { getItem: () => null, setItem() {} },
    requestAnimationFrame: (fn) => { frames.push(fn); return frames.length; }, cancelAnimationFrame() {},
    setTimeout: (fn) => { timers.push(fn); return timers.length; }, clearTimeout() {}, setInterval: () => 0, clearInterval() {},
    jcNote: (text) => notes.push(text), ccTasks: [{ id: 3, title: 'Fix login' }],
    attachItems: (items) => { attached.push(...items); return items.length; },
    closePane: () => { pane.hidden = true; delete pane.dataset.kind; for (const o of observers) o.fn(); },
  };
  load(source, scope);
  const fire = (type, ev) => { for (const fn of handlers[type] || []) fn(ev); };
  const open = () => { F.openPane('browser'); panes.get('browser').render(body); for (const o of observers) o.fn(); };
  const state = (st) => listeners.state({ url, tabs: [], canBack: false, canForward: false, loading: false, ...st });
  const tick = async () => { const fn = frames.shift(); if (fn) fn(); await new Promise((r) => setImmediate(r)); };
  const point = (node) => { pointed = node; };
  const flush = async () => { while (timers.length) timers.shift()(); for (let i = 0; i < 5; i += 1) await new Promise((r) => setImmediate(r)); };
  // A key the window hears first (its capture phase), aimed at target (the focus); the event,
  // to see whether anything after it would still hear it (stopped) and the default it kept.
  const winKey = (key, extra = {}, target = document.activeElement) => {
    const ev = document.event('keydown', { key, ...extra });
    ev.target = target;
    for (const fn of winOn.keydown || []) { if (ev.stopped) break; fn(ev); }
    return ev;
  };
  return { document, win, pane, body, btn, calls, sent, notes, picks, fire, open, state, tick, point, listeners, scope, paneAnswers, invoked, featureAnswers, bridgeOn, attached, flush, winKey };
}

test('the globe is on the title bar in the app, and its pane has the whole toolbar', () => {
  const w = stand();
  assert.equal(w.btn.hidden, false);
  w.open();
  const labels = w.body.querySelectorAll('button').map((b) => b.getAttribute('aria-label'));
  for (const want of ['New tab', 'Back', 'Forward', 'Reload', 'Select element: send it with your next message', 'Screenshot', 'Developer tools', 'More']) {
    assert.ok(labels.includes(want), want);
  }
  assert.ok(w.body.querySelector('.cb-url').hasAttribute('data-no-i18n'));  // (the address is data)
  assert.equal(w.document.body.style['--cb-w'], '700px');  // half the window
  assert.ok(w.pane.querySelector('.cb-resize'));
  // the index page's button opens this pane (not Eden Secretary's dock), with its shortcut
  assert.match(web('index.html'), /id="jc-browser" data-pane="browser" title="Browser \(⌥⌘B\)"/);
  assert.doesNotMatch(web('eden-code.css'), /#jc-browser \{ display: none; \}/);
});

test('the toolbar follows the page, and drives it', () => {
  const w = stand();
  w.open();
  w.state({ url: 'http://localhost:5173/', canBack: true, loading: true, tabs: [
    { id: 1, title: 'App', url: 'http://localhost:5173/', active: true },
    { id: 2, title: 'Docs', url: 'https://vite.dev/', active: false, owner: 'code:3' },
  ] });
  const by = (label) => w.body.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === label);
  assert.equal(by('Back').disabled, false);
  assert.equal(by('Forward').disabled, true);
  assert.ok(by('Stop'));  // loading: Reload is Stop
  assert.equal(w.body.querySelector('.cb-url').value, 'http://localhost:5173/');
  assert.equal(w.body.querySelector('.cb-progress').hidden, false);
  const tabs = w.body.querySelectorAll('.cb-tab');
  assert.equal(tabs.length, 2);
  assert.equal(tabs[0].getAttribute('aria-selected'), 'true');
  assert.match(tabs[1].querySelector('.cb-tab-agent').title, /Fix login/);  // a session's own tab
  tabs[1].click();
  assert.deepEqual(w.calls.at(-1), ['tab', 'select', 2, undefined]);
  tabs[1].querySelector('.cb-tab-x').click();
  assert.deepEqual(w.calls.at(-1), ['tab', 'close', 2, undefined]);
  by('Stop').click();
  assert.deepEqual(w.calls.at(-1), ['nav', 'stop', undefined]);
  by('New tab').click();
  assert.deepEqual(w.calls.at(-1), ['tab', 'new', undefined, undefined]);
  const input = w.body.querySelector('.cb-url');
  input.value = 'localhost:3000';
  w.body.querySelector('.cb-bar').dispatchEvent(w.document.event('submit'));
  assert.deepEqual(w.calls.at(-1), ['nav', 'go', 'localhost:3000']);
});

test('the page is laid over the slot, steps aside under an overlay, and comes off with the pane', async () => {
  const w = stand();
  w.open();
  const slot = w.body.querySelector('.cb-slot');
  slot.getBoundingClientRect = () => ({ left: 700, top: 120, right: 1380, bottom: 800, width: 680, height: 680 });
  await w.tick();
  assert.deepEqual(w.calls.find((c) => c[0] === 'place'), ['place', { x: 700, y: 120, width: 680, height: 680 }]);
  const placed = w.calls.length;
  await w.tick();
  assert.equal(w.calls.length, placed);  // nothing moved: nothing sent
  // Settings (or a menu) over the slot: the view steps aside, its picture stands in
  w.point(w.document.body);
  await w.tick();
  assert.deepEqual(w.calls.at(-1), ['park']);
  assert.equal(w.body.querySelector('.cb-snap').hidden, false);
  await w.tick();
  assert.equal(w.calls.filter((c) => c[0] === 'park').length, 1);  // once, not every frame
  // the overlay gone: back over the slot
  w.point(null);
  await w.tick();
  assert.equal(w.calls.at(-1)[0], 'place');
  assert.equal(w.body.querySelector('.cb-snap').hidden, true);
  // the window resized: moved
  slot.getBoundingClientRect = () => ({ left: 500, top: 120, right: 1180, bottom: 700, width: 680, height: 580 });
  await w.tick();
  assert.deepEqual(w.calls.at(-1), ['place', { x: 500, y: 120, width: 680, height: 580 }]);
  // the pane closed: the view comes off
  w.scope.closePane();
  assert.deepEqual(w.calls.at(-1), ['hide']);
});

test('the project’s running dev server opens by itself over an empty tab, else is offered', () => {
  const w = stand();
  w.open();
  assert.deepEqual(w.sent.at(-1), { type: 'cv_state', id: 7 });
  w.state({ url: 'https://www.google.com/' });
  w.fire('cv_state', { id: 7, path: '/p/app', configs: [{ name: 'web' }], servers: [{ key: 'k', project: '/p/app', name: 'web', url: 'http://localhost:5173', status: 'ready' }] });
  assert.deepEqual(w.calls.at(-1), ['nav', 'go', 'http://localhost:5173']);
  // once only: on another page it's offered instead
  w.state({ url: 'https://example.com/' });
  const offer = w.body.querySelector('.cb-offer');
  assert.equal(offer.hidden, false);
  assert.match(offer.textContent, /web is running at localhost:5173/);
  offer.querySelector('button').click();
  assert.deepEqual(w.calls.at(-1), ['nav', 'go', 'http://localhost:5173']);
  // none running: Start, and it opens once it answers
  w.fire('devservers', { items: [] });
  assert.match(offer.textContent, /Dev server web isn’t running\./);
  offer.querySelector('button').click();
  assert.deepEqual(w.sent.at(-1), { type: 'cv_server', action: 'start', name: 'web', id: 7 });
  w.fire('devservers', { items: [{ key: 'k2', project: '/p/app', name: 'web', url: 'http://localhost:5174', status: 'ready' }] });
  assert.deepEqual(w.calls.at(-1), ['nav', 'go', 'http://localhost:5174']);
});

test('watching the agent: the banner, Take over holds its browser steps, Hand back lets them go', () => {
  const w = stand();
  w.open();
  const pane = w.win.jarvisCodeBrowser;
  const ev = { id: 'c1', action: 'click', args: { owner: 'code:3', ref: 'e4' } };
  assert.equal(pane.agentStart(ev), '');
  const banner = w.body.querySelector('.cb-agent');
  assert.equal(banner.hidden, false);
  assert.match(banner.textContent, /Eden is using the browser/);
  assert.match(banner.textContent, /Fix login/);
  assert.ok(w.btn.classList.contains('cb-busy'));
  pane.agentEnd(ev, { ok: true, url: 'http://localhost:5173/cart' });
  assert.match(banner.textContent, /localhost:5173\/cart/);
  banner.querySelector('.cb-take').click();
  assert.equal(pane.agentStart(ev), B.HELD);
  assert.equal(pane.checkStart({ session: 3, action: 'act' }), B.HELD);  // a check waits too
  assert.match(banner.textContent, /You have the browser/);
  assert.equal(banner.querySelector('.cb-give').hidden, false);
  banner.querySelector('.cb-give').click();
  assert.equal(pane.agentStart(ev), '');
  // a check's hidden preview: said as such, and taken over into a tab of its own
  pane.checkStart({ session: 3, action: 'snapshot' });
  pane.checkEnd({ session: 3, action: 'snapshot' }, { ok: true, url: 'http://localhost:5173/' });
  assert.match(banner.textContent, /checking its work in a hidden preview/);
  banner.querySelector('.cb-take').click();
  assert.deepEqual(w.calls.at(-1), ['tab', 'new', undefined, 'http://localhost:5173/']);
});

test('Select element: Pick mode on a page on this Mac; elsewhere it says why', async () => {
  const w = stand();
  w.open();
  const pick = w.body.querySelector('.cb-pick');
  w.state({ url: 'https://example.com/' });
  assert.ok(pick.classList.contains('cb-off'));
  pick.click();
  assert.deepEqual(w.picks, []);
  assert.equal(w.notes.at(-1), B.NOT_LOCAL);
  w.state({ url: 'http://localhost:5173/' });
  assert.ok(!pick.classList.contains('cb-off'));
  pick.click();
  await new Promise((r) => setImmediate(r));
  assert.deepEqual(w.picks, ['start']);  // code-pick's chip on the composer: nothing new drawn there
});

test('the window hands the browser to the pane in Eden Code (no dock there)', () => {
  const app = web('app.js');
  assert.match(app, /if \(inEdenCode\) \{\n\s+if \(open && currentPane !== 'browser'\) openPane\('browser'\);/);
  assert.match(app, /const held = pane \? pane\.agentStart\(ev\) : '';/);
  assert.match(app, /if \(pane\) pane\.agentEnd\(ev, result\);/);
  assert.match(web('features/code-selfcheck.js'), /pane\.checkStart\(ev\)/);
  const preload = readFileSync(new URL('../../app/preload.js', import.meta.url), 'utf8');
  for (const name of ['place', 'park', 'external', 'devtools']) assert.match(preload, new RegExp(`${name}: \\(`));
  const main = readFileSync(new URL('../../app/main.js', import.meta.url), 'utf8');
  for (const ch of ['browser:place', 'browser:park', 'browser:external', 'browser:devtools']) assert.match(main, new RegExp(`ipcMain\\.handle\\('${ch}', `));
  assert.match(main, /paneLib\.viewRect\(/);
});

test('the address field is one pill: the input inside it has no box of its own', () => {
  const css = readFileSync(new URL('../../src/jarvis/web/features/code-browser.css', import.meta.url), 'utf8');
  assert.match(css, /\.cb-field input\.cb-url, \.cb-field input\.cb-url:focus \{[^}]*border: 0; border-radius: 0;[^}]*box-shadow: none;[^}]*background: transparent;/);
});

// ── the pane as the Claude desktop app's browser: pure parts ──

test('the address says what the page is: secure, not secure, this Mac, a file, past a warning', () => {
  assert.equal(B.security('https://example.com/').kind, 'secure');
  assert.equal(B.security('http://example.com/').kind, 'insecure');
  assert.match(B.security('http://example.com/').label, /Not secure/);
  assert.equal(B.security('http://localhost:5173/').kind, 'local');
  assert.equal(B.security('file:///Users/me/a.html').kind, 'file');
  assert.equal(B.security('https://bad.example/', true).kind, 'unsafe');
  assert.equal(B.security('view-source:http://example.com/').kind, 'insecure');
  for (const u of ['', 'about:blank', 'eden-app://x']) assert.equal(B.security(u).kind, 'none', u);
});

test('inline completion finishes the site first, then the address; never words', () => {
  const rows = [{ kind: 'history', url: 'https://www.github.com/anthropics/claude' }, { kind: 'history', url: 'https://gitlab.com/' }];
  assert.equal(B.inlineCompletion('git', rows), 'github.com');
  assert.equal(B.inlineCompletion('GitH', rows), 'GitHub.com');  // what's typed keeps its case
  assert.equal(B.inlineCompletion('github.com/an', rows), 'github.com/anthropics/claude');
  assert.equal(B.inlineCompletion('github.com', rows), '');  // nothing left to add
  assert.equal(B.inlineCompletion('how to', rows), '');
  assert.equal(B.inlineCompletion('https://git', rows), '');
  assert.equal(B.inlineCompletion('x', [{ url: 'javascript:alert(1)' }]), '');
});

test('size presets: the page laid out at a phone’s or tablet’s size, zoomed down to fit, centred', () => {
  const slot = { left: 700, top: 120, width: 680, height: 680, right: 1380, bottom: 800 };
  assert.equal(B.presetRect(slot, 'desktop'), null);
  assert.equal(B.presetRect(slot, ''), null);
  const phone = B.presetRect(slot, 'phone');
  assert.ok(phone.fit < 1);
  assert.ok(Math.abs(phone.width / phone.fit - 375) < 2 && Math.abs(phone.height / phone.fit - 812) < 2);  // its page is 375 × 812
  assert.ok(phone.height <= 680 - 24 && phone.top >= 120);
  assert.ok(Math.abs(phone.left + phone.width / 2 - 1040) <= 1);  // centred
  assert.equal(Math.round(phone.width / phone.fit), 375);  // exactly a phone's width, not one short
  const roomy = B.presetRect({ left: 0, top: 0, width: 2000, height: 1400 }, 'tablet');
  assert.deepEqual([roomy.width, roomy.height, roomy.fit], [768, 1024, 1]);  // never zoomed up
});

test('find, downloads and the console say what they show', () => {
  assert.equal(B.findLabel({ matches: 9, active: 2 }, 'x'), '2 of 9');
  assert.equal(B.findLabel({ matches: 0 }, 'x'), 'No matches');
  assert.equal(B.findLabel({ matches: 3, active: 1 }, ''), '');
  assert.match(B.downloadNote({ state: 'asking', from: 'example.com', total: 2.5e6 }), /From example\.com · 2\.5 MB · Save it\?/);
  assert.equal(B.downloadNote({ state: 'progressing', received: 1e6, total: 4e6 }), '1.0 MB of 4.0 MB');
  assert.equal(B.downloadNote({ state: 'completed', total: 3e3 }), 'Saved to Downloads · 3 KB');
  assert.equal(B.downloadShare({ state: 'progressing', received: 1, total: 4 }), 0.25);
  assert.equal(B.downloadShare({ state: 'asking' }), null);
  const net = B.logRows('network', [{ method: 'POST', url: 'http://localhost:5173/api', status: 500, done: true, ms: 12, type: 'Fetch' }, { url: 'http://x/a.js', failed: 'blocked (client)' }]);
  assert.deepEqual(net.map((r) => [r.level, r.head]), [['error', 'POST 500'], ['error', 'GET blocked (client)']]);
  assert.equal(net[0].meta, 'Fetch · 12 ms');
  const log = B.logRows('console', [{ level: 'error', text: 'boom', url: 'http://localhost:5173/main.js', line: 4 }, { level: 'log', text: 'hi' }]);
  assert.deepEqual(log.map((r) => [r.level, r.head, r.meta]), [['error', 'error', 'localhost:5173/main.js:4'], ['info', 'log', '']]);
});

test('the keys are Chrome’s and the Claude app’s', () => {
  const k = (key, mods = {}) => B.keyAction({ key, metaKey: true, ...mods });
  assert.equal(k('t'), 'new-tab');
  assert.equal(k('w'), 'close-tab');
  assert.equal(k('T', { shiftKey: true }), 'reopen');
  assert.equal(k('f'), 'find');
  assert.equal(k('l'), 'address');
  assert.equal(k('='), 'zoom-in');
  assert.equal(k('-'), 'zoom-out');
  assert.equal(k('0'), 'zoom-reset');
  assert.equal(k('3'), 'tab3');
  assert.equal(k('['), 'back');
  assert.equal(k('i', { altKey: true }), 'devtools');
  assert.equal(k('f', { ctrlKey: true }), 'full');
  assert.equal(B.keyAction({ key: 'Tab', ctrlKey: true }), 'next');
  assert.equal(B.keyAction({ key: 'Tab', ctrlKey: true, shiftKey: true }), 'previous');
  assert.equal(B.keyAction({ key: 't' }), '');  // without ⌘: typing
  assert.equal(k('a'), '');  // ⌘A, ⌘C, ⌘V: the field's own
  assert.equal(k('c'), '');
});

test('the ⋯ menu: its rows as a native menu, the state checked, the id picked comes back', () => {
  const spec = B.menuSpec({ url: 'https://example.com/', zoom: 125, pane: { devtools: 'docked', scheme: 'dark' } }, { preset: 'phone', drawer: true });
  const picked = [];
  const tpl = lib.menuTemplate(spec, (id) => picked.push(id));
  const sub = (label) => tpl.find((x) => x.label === label).submenu;
  assert.equal(sub('Size').find((x) => x.label.startsWith('Phone')).checked, true);
  assert.equal(sub('Size').find((x) => x.label === 'Desktop').checked, false);
  assert.equal(sub('Appearance').find((x) => x.label === 'Dark').checked, true);
  assert.equal(sub('Developer tools').find((x) => x.label === 'Docked in the pane').checked, true);
  assert.equal(tpl.find((x) => x.label === 'Console and network').checked, true);
  assert.equal(tpl.find((x) => x.label === 'Actual size').enabled, true);
  sub('Screenshot').find((x) => x.label === 'Attach to your message').click();
  tpl.find((x) => x.label === 'View page source').click();
  assert.deepEqual(picked, ['shot:attach', 'source']);
  // a local file: no source, no default browser
  const file = lib.menuTemplate(B.menuSpec({ url: 'file:///a.html' }), () => {});
  assert.equal(file.find((x) => x.label === 'View page source').enabled, false);
  assert.equal(file.find((x) => x.label === 'Open in your default browser').enabled, false);
  // what comes from the window is only words: no roles, nothing nested past two, labels cut
  const odd = lib.menuTemplate([{ type: 'separator' }, { id: 'a', label: 'x'.repeat(200), role: 'quit' }, { type: 'separator' }, { type: 'separator' },
    { label: 'Deep', submenu: [{ label: 'Deeper', submenu: [{ id: 'z', label: 'Z' }] }] }, { label: 'no id' }, { type: 'separator' }], () => {});
  assert.equal(odd[0].label.length, 80);
  assert.equal(odd[0].role, undefined);
  assert.equal(odd.filter((x) => x.type === 'separator').length, 1);
  assert.equal(odd.at(-1).label, 'Deep');
  assert.equal(odd.at(-1).submenu.length, 0);  // (a third level is dropped)
});

test('history menus, the page’s source, a screenshot’s name, pages on this Mac', () => {
  const entries = [{ url: 'https://a.example/', title: 'A' }, { url: 'https://b.example/', title: '' }, { url: 'https://c.example/', title: 'C' }, { url: 'https://d.example/', title: 'D' }];
  assert.deepEqual(lib.historyItems(entries, 2, 'back').map((x) => [x.index, x.label]), [[1, 'https://b.example/'], [0, 'A']]);
  assert.deepEqual(lib.historyItems(entries, 2, 'forward').map((x) => x.index), [3]);
  assert.deepEqual(lib.historyItems(entries, 9, 'back'), []);
  assert.equal(lib.historyItems(Array.from({ length: 40 }, (_, i) => ({ url: `https://x/${i}` })), 39, 'back').length, 15);
  assert.equal(lib.sourceUrl('https://example.com/a'), 'view-source:https://example.com/a');
  for (const u of ['file:///etc/hosts', 'view-source:https://x/', 'data:text/html,x', 'eden-app://x', '']) assert.equal(lib.sourceUrl(u), '', u);
  assert.equal(lib.shotName('https://www.example.com/x', new Date(2026, 9, 16, 9, 5, 7)), 'Screenshot example.com 2026-10-16 at 09.05.07.png');
  assert.equal(lib.shotName('', new Date(2026, 0, 2, 3, 4, 5)), 'Screenshot 2026-01-02 at 03.04.05.png');
  for (const u of ['http://localhost:5173/', 'http://app.localhost/', 'http://127.0.0.1:8000/', 'http://[::1]:3000/']) assert.ok(lib.isLoopback(u), u);
  for (const u of ['https://example.com/', 'http://localhost.evil.com/', 'file:///x', '']) assert.ok(!lib.isLoopback(u), u);
});

// ── the pane as the Claude desktop app's browser: in the stand-in window ──

test('⌘F finds in the page: as you type, ↩ and ⇧↩, the count, Esc back to the page', () => {
  const w = stand();
  w.open();
  w.win.jarvisCodeBrowser.key('find');  // ⌘F with the page focused (main.js → app.js browserKey)
  const find = w.body.querySelector('.cb-find');
  const input = w.body.querySelector('.cb-find-input');
  assert.equal(find.hidden, false);
  assert.equal(w.document.activeElement, input);
  input.value = 'login';
  input.dispatchEvent(w.document.event('input'));
  assert.deepEqual(w.calls.at(-1), ['find', { text: 'login', forward: true, next: false }]);
  w.listeners.found({ matches: 4, active: 1 });
  assert.equal(w.body.querySelector('.cb-find-count').textContent, '1 of 4');
  w.document.key('Enter');
  assert.deepEqual(w.calls.at(-1), ['find', { text: 'login', forward: true, next: true }]);
  w.document.key('Enter', { shiftKey: true });
  assert.deepEqual(w.calls.at(-1), ['find', { text: 'login', forward: false, next: true }]);
  w.document.key('Escape');
  assert.equal(find.hidden, true);
  assert.deepEqual(w.calls.slice(-2), [['find', { stop: true }], ['pane', { action: 'focus' }]]);
});

test('the pane’s own keys while it has the keyboard; the conversation’s ⌘F is left alone', () => {
  const w = stand();
  w.open();
  w.state({ url: 'https://example.com/', tabs: [{ id: 1, url: 'https://example.com/', active: true }] });
  const input = w.body.querySelector('.cb-url');
  input.focus();
  const key = (k, mods = {}) => w.document.key(k, { metaKey: true, ...mods });
  assert.equal(key('t'), false);  // handled: the conversation never sees it
  assert.deepEqual(w.calls.find((c) => c[0] === 'tab'), ['tab', 'new', undefined, undefined]);
  key('=');
  assert.deepEqual(w.calls.at(-1), ['shortcut', 'zoom-in']);
  key('2');
  assert.deepEqual(w.calls.at(-1), ['shortcut', 'tab2']);
  key('T', { shiftKey: true });
  assert.deepEqual(w.calls.at(-1), ['shortcut', 'reopen']);
  key('f');
  assert.equal(w.body.querySelector('.cb-find').hidden, false);
  // the last tab: ⌘W closes the pane
  input.focus();
  key('w');
  assert.equal(w.pane.hidden, true);
  assert.deepEqual(w.calls.at(-1), ['hide']);
});

test('the address: suggestions from tabs, bookmarks and history, completed inline, ↓ and ↩ to go', async () => {
  const w = stand();
  w.open();
  w.state({ url: 'https://example.com/' });
  w.featureAnswers['feature:browser:suggest'] = {
    typed: { text: 'git', url: 'https://www.google.com/search?q=git', search: true, engine: 'Google' },
    rows: [{ kind: 'history', url: 'https://github.com/anthropics', title: 'Anthropic' }, { kind: 'tab', url: 'https://gitlab.com/', title: 'GitLab', tab: 4 }],
  };
  const input = w.body.querySelector('.cb-url');
  let sel = null;
  input.setSelectionRange = (a, b) => { sel = [a, b]; };
  input.focus();
  input.value = 'git';
  input.dispatchEvent(w.document.event('input', { inputType: 'insertText' }));
  await w.flush();
  assert.deepEqual(w.invoked.at(-1), ['feature:browser:suggest', { text: 'git' }]);
  assert.equal(input.value, 'github.com');  // the rest of the site, selected
  assert.deepEqual(sel, [3, 10]);
  const box = w.body.querySelector('.cb-suggest');
  assert.equal(box.hidden, false);
  const rows = box.querySelectorAll('.cb-sug');
  assert.equal(rows.length, 3);
  assert.match(rows[0].textContent, /github\.com.*Open/);  // the first row is the completed address, which ↩ opens
  assert.match(rows[2].textContent, /Switch to tab/);
  w.document.key('ArrowDown');
  w.document.key('ArrowDown');
  assert.equal(input.value, 'https://gitlab.com/');
  w.document.key('Enter');
  assert.deepEqual(w.calls.find((c) => c[0] === 'tab'), ['tab', 'select', 4, undefined]);  // an open tab: switched to
  assert.equal(box.hidden, true);
  // Esc puts the page's own address back, and gives the page the keyboard
  input.focus();
  input.value = 'whatever';
  w.document.key('Escape');
  assert.equal(input.value, 'https://example.com/');
  assert.deepEqual(w.calls.at(-1), ['pane', { action: 'focus' }]);
});

test('the address’s icon: a lock, “Not secure”, this Mac; a click is the site’s settings', () => {
  const w = stand();
  w.open();
  const site = w.body.querySelector('.cb-site');
  w.state({ url: 'https://example.com/' });
  assert.equal(site.dataset.kind, 'secure');
  w.state({ url: 'http://example.com/' });
  assert.equal(site.dataset.kind, 'insecure');
  assert.match(site.title, /Not secure/);
  w.state({ url: 'http://localhost:5173/' });
  assert.equal(site.dataset.kind, 'local');
  w.state({ url: 'https://expired.example/' });
  w.bridgeOn['feature:browser:site-state']({ unsafe: true });
  assert.equal(site.dataset.kind, 'unsafe');
  site.click();
  assert.equal(w.invoked.at(-1)[0], 'feature:browser:site-menu');
});

test('a site’s request, sign-in and certificate warning show in the pane (features/browser.js’s)', () => {
  const w = stand();
  const doc = w.document;
  const strip = doc.createElement('div'); strip.id = 'bd-ask';
  const cert = doc.createElement('div'); cert.id = 'bd-cert';
  const dock = doc.createElement('div'); dock.append(strip, cert);
  doc.body.append(dock);
  w.open();
  assert.equal(strip.parentNode, w.body.querySelector('.cb-asks'));
  assert.equal(cert.parentNode, w.body.querySelector('.cb-slot'));
});

test('downloads: Save first, then progress, Open and Show in Finder', () => {
  const w = stand();
  w.open();
  w.listeners.download({ id: 5, name: 'report.pdf', state: 'asking', from: 'example.com', total: 2e6, received: 0 });
  const list = w.body.querySelector('.cb-dls');
  assert.equal(list.hidden, false);
  const buttons = () => list.querySelectorAll('button').map((b) => b.textContent);
  assert.deepEqual(buttons().slice(0, 2), ['Save', 'Cancel']);
  list.querySelectorAll('button')[0].click();
  assert.deepEqual(w.calls.at(-1), ['download', 5, 'save']);
  w.listeners.download({ id: 5, name: 'report.pdf', state: 'progressing', total: 2e6, received: 5e5 });
  assert.equal(list.querySelector('.cb-dl-bar').style.width, '25%');
  w.listeners.download({ id: 5, name: 'report.pdf', state: 'completed', total: 2e6, received: 2e6 });
  assert.deepEqual(buttons().slice(0, 2), ['Open', 'Show in Finder']);
  list.querySelectorAll('button')[0].click();
  assert.deepEqual(w.calls.at(-1), ['download', 5, 'open']);
  list.querySelector('.cb-dl-x').click();
  assert.equal(list.hidden, true);
});

test('sizes, docked DevTools: the view placed at the preset and the DevTools below the page', async () => {
  const w = stand();
  w.open();
  const slot = w.body.querySelector('.cb-slot');
  slot.getBoundingClientRect = () => ({ left: 700, top: 120, right: 1380, bottom: 800, width: 680, height: 680 });
  w.paneAnswers.menu = 'size:phone';
  w.body.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === 'More').click();
  await w.flush();
  const menu = w.calls.find((c) => c[0] === 'pane' && c[1].action === 'menu');
  assert.ok(menu[1].items.some((x) => x.label === 'Size'));
  await w.tick();
  const placed = w.calls.filter((c) => c[0] === 'place').at(-1)[1];
  assert.ok(placed.fit > 0 && placed.fit < 1);
  assert.ok(Math.abs(placed.width / placed.fit - 375) < 2);
  assert.match(w.body.querySelector('.cb-chips').textContent, /Phone 375×812/);
  w.body.querySelector('.cb-chip').click();  // back to Desktop
  await w.tick();
  assert.deepEqual(w.calls.filter((c) => c[0] === 'place').at(-1)[1], { x: 700, y: 120, width: 680, height: 680 });
  // DevTools docked: the app says so, and they get their place under the page
  w.state({ url: 'http://localhost:5173/', pane: { devtools: 'docked' } });
  const dt = w.body.querySelector('.cb-dt');
  assert.equal(dt.hidden, false);
  dt.getBoundingClientRect = () => ({ left: 700, top: 520, right: 1380, bottom: 800, width: 680, height: 280 });
  slot.getBoundingClientRect = () => ({ left: 700, top: 120, right: 1380, bottom: 519, width: 680, height: 399 });
  await w.tick();
  assert.deepEqual(w.calls.filter((c) => c[0] === 'place').at(-1)[1].dt, { x: 700, y: 526, width: 680, height: 274 });
  w.body.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === 'Developer tools').click();
  assert.deepEqual(w.calls.at(-1), ['pane', { action: 'devtools', mode: 'docked', toggle: true }]);
});

test('a screenshot attaches to the message (the composer’s own attachItems), or is saved', async () => {
  const w = stand();
  w.open();
  w.state({ url: 'http://localhost:5173/' });
  w.paneAnswers.menu = 'shot:attach';
  w.paneAnswers.screenshot = (m) => (m.to === 'attach' ? { ok: true, to: 'attach', png: 'iVBORw0KGgo=', name: 'Screenshot localhost.png' } : { ok: true, to: 'file', name: 'Screenshot localhost.png' });
  w.body.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === 'Screenshot').click();
  await w.flush();
  assert.deepEqual(w.attached, [{ data: 'iVBORw0KGgo=', media_type: 'image/png', name: 'Screenshot localhost.png' }]);
  assert.match(w.notes.at(-1), /on your message/);
  w.paneAnswers.menu = 'shot:file';
  w.body.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === 'Screenshot').click();
  await w.flush();
  assert.match(w.notes.at(-1), /Saved Screenshot localhost\.png to Downloads/);
});

test('the console and network drawer shows what the agent reads', async () => {
  const w = stand();
  w.open();
  w.paneAnswers.menu = 'logs';
  w.paneAnswers.logs = (m) => (m.kind === 'network' ? { ok: true, entries: [{ method: 'GET', url: 'http://localhost:5173/api', status: 404, done: true }] } : { ok: true, entries: [{ level: 'error', text: 'Uncaught TypeError' }] });
  w.body.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === 'More').click();
  await w.flush();
  const drawer = w.body.querySelector('.cb-drawer');
  assert.equal(drawer.hidden, false);
  assert.match(drawer.textContent, /Uncaught TypeError/);
  assert.match(drawer.textContent, /Eden reads these too/);
  drawer.querySelectorAll('.cb-seg-btn')[1].click();
  await w.flush();
  assert.match(drawer.textContent, /GET 404/);
  w.scope.closePane();  // the pane closed: the drawer stops reading
  assert.equal(drawer.hidden, true);
});

test('the backend hears when the pane opens and closes (a session then works in its tab on show)', () => {
  const w = stand();
  w.open();
  assert.deepEqual(w.sent.find((m) => m.type === 'code_browser_pane'), { type: 'code_browser_pane', open: true });
  w.scope.closePane();
  assert.deepEqual(w.sent.at(-1), { type: 'code_browser_pane', open: false });
  w.fire('hello', {});
  assert.deepEqual(w.sent.at(-1), { type: 'code_browser_pane', open: false });  // said again to a backend that restarted
});

test('the app side: the pane’s asks, a dev-only second profile, ⌘-clicked links behind', () => {
  const main = readFileSync(new URL('../../app/main.js', import.meta.url), 'utf8');
  const preload = readFileSync(new URL('../../app/preload.js', import.meta.url), 'utf8');
  assert.match(main, /ipcMain\.handle\('browser:pane', /);
  assert.match(preload, /pane: \(msg\) => ipcRenderer\.invoke\('browser:pane', msg\)/);
  assert.match(main, /const DEV_USER_DATA = app\.isPackaged \? '' : String\(process\.env\.EDEN_DEV_USER_DATA \|\| ''\);/);
  assert.ok(main.indexOf('DEV_USER_DATA') < main.indexOf('requestSingleInstanceLock'));  // its own lock
  assert.match(main, /behind: details\.disposition === 'background-tab'/);
  assert.match(main, /if \(action === 'open' && d\.finished\) shell\.openPath\(d\.path\);/);
  assert.match(main, /label: 'View Page Source'/);
  assert.match(main, /paneLib\.isLoopback\(details\.url\)\) browserAgent\.watch\(view\);/);
});

test('an overlay hanging just over the slot’s top edge is found (the address’s suggestions)', () => {
  const rect = { left: 1000, top: 180, right: 1600, bottom: 860, width: 600, height: 680 };
  const list = { left: 1160, top: 120, right: 1760, bottom: 240 };  // 60px into the slot
  const inList = (x, y) => x >= list.left && x <= list.right && y >= list.top && y <= list.bottom;
  assert.ok(B.covered(rect, (x, y) => (inList(x, y) ? 'list' : 'slot'), (n) => n === 'slot'));
  assert.deepEqual(B.logRows('network', [{ url: 'data:image/png;base64,AAAA', status: 200 }]), []);
});

test('the address shows the tab’s page after a switch, even while the field keeps the focus', () => {
  const w = stand();
  w.open();
  const input = w.body.querySelector('.cb-url');
  input.focus();
  w.state({ url: '', tabs: [{ id: 9, url: '', active: true }] });
  w.state({ url: 'http://localhost:5173/', tabs: [{ id: 9, url: '', active: false }, { id: 2, url: 'http://localhost:5173/', active: true }] });
  assert.equal(input.value, 'http://localhost:5173/');
  input.value = 'typing';
  input.dispatchEvent(w.document.event('input', { inputType: 'insertText' }));
  w.state({ url: 'http://localhost:5173/x', tabs: [{ id: 2, url: 'http://localhost:5173/x', active: true }] });
  assert.equal(input.value, 'typing');  // what the owner types isn't overwritten by the page moving on
});

// ── full screen, as the old dock had it (the owner's ask) ──

const by = (w, label) => w.body.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === label);
const fieldIn = (w, tag = 'textarea') => { const f = w.document.createElement(tag); w.document.body.append(f); return f; };  // the conversation's composer, say

test('Esc’s order, full screen’s words and its keys (pure)', () => {
  assert.equal(B.fullTitle(false), 'Full screen (⌃⌘F)');
  assert.equal(B.fullTitle(true), 'Leave full screen (Esc)');
  const s = B.escapeStep;
  assert.equal(s({ inside: true, popup: true, full: true }), 'popup');  // the pane's own lists first
  assert.equal(s({ inside: true, full: true }), 'full');  // then full screen
  assert.equal(s({ inside: true }), 'close');  // then the browser
  assert.equal(s({ popup: true, full: true }), 'popup');  // from the window, while full screen
  assert.equal(s({ full: true }), 'full');
  assert.equal(s({ popup: true }), '');  // beside a browser that isn't full screen: the conversation's Esc
  assert.equal(s({}), '');
  assert.equal(s({ page: true, full: true }), 'full');  // from the page: only full screen
  assert.equal(s({ page: true }), '');  // (a page's own Esc, its dialog, closes nothing of ours)
  assert.equal(s({ page: true, full: true, pageFull: true }), '');  // a video's own full screen
  assert.equal(s({ full: true, pageFull: true }), 'hold');  // held, never the conversation's
  assert.equal(s({ inside: true, pageFull: true }), 'hold');
  // ⌃⌘F on a Mac; Ctrl+⊞+F elsewhere, where ⌘ is Ctrl
  assert.equal(B.keyAction({ key: 'f', metaKey: true, ctrlKey: true }), 'full');
  assert.equal(B.keyAction({ key: 'f', metaKey: true, ctrlKey: true }, false), 'full');
  assert.equal(B.keyAction({ key: 't', ctrlKey: true }, false), 'new-tab');
  assert.equal(B.keyAction({ key: 't', ctrlKey: true }), '');  // ⌃T on a Mac isn't ⌘T
  assert.equal(B.keyAction({ key: 'Tab', ctrlKey: true }, false), 'next');
});

test('full screen: a toggle after ⋯ with its state and tooltip, ⌃⌘F from anywhere in the window, the page moved at once', async () => {
  const w = stand();
  w.open();
  const slot = w.body.querySelector('.cb-slot');
  slot.getBoundingClientRect = () => ({ left: 700, top: 120, right: 1380, bottom: 800, width: 680, height: 680 });
  await w.tick();
  const bar = w.body.querySelector('.cb-bar');
  const full = by(w, 'Full screen');
  assert.equal(bar.children.at(-1), full);  // last, after ⋯, as in the old dock
  assert.equal(bar.children.at(-2), by(w, 'More'));
  assert.equal(full.getAttribute('aria-pressed'), 'false');
  assert.equal(full.title, 'Full screen (⌃⌘F)');
  const placed = () => w.calls.filter((c) => c[0] === 'place').length;
  const before = placed();
  full.click();
  assert.ok(w.document.body.classList.contains('cb-full'));
  assert.equal(full.getAttribute('aria-pressed'), 'true');
  assert.equal(full.title, 'Leave full screen (Esc)');
  assert.equal(full.getAttribute('aria-label'), 'Full screen');  // (the label stays; aria-pressed says which)
  await w.tick();
  assert.equal(placed(), before + 1);  // placed again at once, the slot's size not waited for
  full.click();
  assert.ok(!w.document.body.classList.contains('cb-full'));
  assert.equal(full.getAttribute('aria-pressed'), 'false');
  // ⌃⌘F with the keyboard in the conversation's composer, typing: the window's own (macOS full screen) never hears it
  const composer = fieldIn(w);
  composer.focus();
  const ev = w.winKey('f', { metaKey: true, ctrlKey: true, code: 'KeyF' });
  assert.ok(ev.defaultPrevented && ev.stopped);
  assert.ok(w.document.body.classList.contains('cb-full'));
  w.win.jarvisCodeBrowser.key('full');  // and with the page focused (main.js → app.js browserKey)
  assert.ok(!w.document.body.classList.contains('cb-full'));
  // the pane closed: ⌃⌘F is the window's again
  w.scope.closePane();
  const later = w.winKey('f', { metaKey: true, ctrlKey: true });
  assert.ok(!later.defaultPrevented && !later.stopped);
  assert.ok(!w.document.body.classList.contains('cb-full'));
});

test('Esc while full screen: the pane’s find first, then full screen; from the window and from the page; never the conversation’s', () => {
  const w = stand();
  w.open();
  const composer = fieldIn(w);
  w.win.jarvisCodeBrowser.key('full');
  w.win.jarvisCodeBrowser.key('find');
  composer.focus();
  let ev = w.winKey('Escape');
  assert.ok(ev.stopped && ev.defaultPrevented);  // nothing after the window's capture hears it (jcEscape included)
  assert.equal(w.body.querySelector('.cb-find').hidden, true);
  assert.ok(w.document.body.classList.contains('cb-full'));
  ev = w.winKey('Escape');
  assert.ok(ev.stopped);
  assert.ok(!w.document.body.classList.contains('cb-full'));
  ev = w.winKey('Escape');  // beside a browser that isn't full screen: the conversation's Esc, as ever
  assert.ok(!ev.stopped && !ev.defaultPrevented);
  // from the page (main.js browser:escape): full screen ends; else a page's Esc is its own
  w.win.jarvisCodeBrowser.key('full');
  w.listeners.escape();
  assert.ok(!w.document.body.classList.contains('cb-full'));
  w.listeners.escape();
  assert.equal(w.pane.hidden, false);
  // Settings or a sheet drawn in front of the full-screen browser, with the keyboard: its Esc
  w.win.jarvisCodeBrowser.key('full');
  const sheet = fieldIn(w, 'input');
  sheet.getBoundingClientRect = () => ({ left: 100, top: 100, right: 300, bottom: 140, width: 200, height: 40 });
  sheet.focus();
  w.point(sheet);
  ev = w.winKey('Escape');
  assert.ok(!ev.stopped);
  assert.ok(w.document.body.classList.contains('cb-full'));
  w.point(null);
});

test('Esc in the pane: its lists, then full screen, then the browser; it never reaches the conversation, so a session at work goes on', () => {
  const w = stand();
  w.open();
  w.state({ url: 'https://example.com/', tabs: [{ id: 1, url: 'https://example.com/', active: true }] });
  const conversation = [];
  w.document.addEventListener('keydown', (e) => { if (e.key === 'Escape') conversation.push(e); });  // where app.js's jcEscape hears it
  const more = by(w, 'More');
  w.win.jarvisCodeBrowser.key('full');
  w.win.jarvisCodeBrowser.key('find');
  more.focus();
  assert.ok(!w.winKey('Escape').stopped);  // in the pane: its own fields and the pane hear it, not the window's capture
  w.document.key('Escape');
  assert.equal(w.body.querySelector('.cb-find').hidden, true);
  assert.ok(w.document.body.classList.contains('cb-full'));
  more.focus();
  w.document.key('Escape');
  assert.ok(!w.document.body.classList.contains('cb-full'));
  assert.equal(w.pane.hidden, false);
  more.focus();
  w.document.key('Escape');
  assert.equal(w.pane.hidden, true);  // the browser closes
  assert.deepEqual(conversation, []);
});

test('a page’s own full screen (a video) takes the window, and ending it gives back what was there before', () => {
  const w = stand();
  w.open();
  const composer = fieldIn(w);
  w.win.jarvisCodeBrowser.key('full');
  w.listeners.full(true);
  assert.ok(w.document.body.classList.contains('cb-page-full'));
  w.listeners.escape();  // the video's Esc: its own
  assert.ok(w.document.body.classList.contains('cb-full'));
  composer.focus();
  assert.ok(w.winKey('Escape').stopped);  // pressed in the window meanwhile: held, never the conversation's
  w.listeners.full(false);
  assert.ok(!w.document.body.classList.contains('cb-page-full'));
  assert.ok(w.document.body.classList.contains('cb-full'));  // back in full screen, as before
  w.win.jarvisCodeBrowser.key('full');
  w.listeners.full(true);
  w.listeners.full(false);
  assert.ok(!w.document.body.classList.contains('cb-full'));  // and out of it, when it wasn't
  w.win.jarvisCodeBrowser.key('full');
  w.scope.closePane();  // the browser closed: full screen goes with it
  assert.ok(!w.document.body.classList.contains('cb-full'));
  const css = readFileSync(new URL('../../src/jarvis/web/features/code-browser.css', import.meta.url), 'utf8');
  assert.match(css, /body\.cb-full \.jc-pane\[data-kind="browser"\] \.cb-resize \{ display: none; \}/);  // no resize handle
  assert.match(css, /body\.in-app\.cb-full:not\(\.cb-page-full\):not\(\.win-fullscreen\) \.deck\.jc \.jc-pane\[data-kind="browser"\] \{ padding-top: 40px; -webkit-app-region: drag; \}/);  // clear of the window's buttons
});

// ── everything else of the old dock's ──

test('the browser’s keys, and where the window hears them (pure)', () => {
  const k = (key, mods = {}) => B.keyAction({ key, metaKey: true, ...mods });
  assert.equal(k('A', { shiftKey: true }), 'tab-search');
  assert.equal(k('N', { shiftKey: true }), 'private-tab');
  assert.equal(k('d'), 'bookmark');
  assert.equal(k('y'), 'history');
  // Eden Code has ⌘F, ⇧⌘A and ⌘1–6 for itself: the browser's only while the pane has the keyboard
  for (const a of ['find', 'tab-search', 'tab1', 'tab6', 'tab9']) assert.equal(B.keyWhere(a), 'pane', a);
  // the old dock's from anywhere, even typing in the window's fields
  for (const a of ['new-tab', 'close-tab', 'next', 'previous', 'full', 'devtools', 'reopen', 'private-tab']) assert.equal(B.keyWhere(a), 'any', a);
  for (const a of ['address', 'bookmark', 'history', 'reload', 'back', 'forward', 'print', 'zoom-in', 'zoom-out', 'zoom-reset']) assert.equal(B.keyWhere(a), 'window', a);
  assert.ok(B.keyHeard('find', { inPane: true }));
  assert.ok(!B.keyHeard('find', {}));
  assert.ok(B.keyHeard('new-tab', { typing: true }));
  assert.ok(B.keyHeard('reload', {}));
  assert.ok(!B.keyHeard('reload', { typing: true }));
  assert.ok(!B.keyHeard('', { inPane: true }));
});

test('browser keys from anywhere in the window while the pane is open; Eden Code’s own stay its own outside the pane; Ctrl on Windows', () => {
  const w = stand();
  w.open();
  w.state({ url: 'https://example.com/', tabs: [{ id: 1, url: 'https://example.com/', active: true }, { id: 2, url: 'https://b.example/', active: false }] });
  const composer = fieldIn(w);
  composer.focus();
  // ⌘T and ⌘W even while typing in the composer, as the old dock
  assert.ok(w.winKey('t', { metaKey: true }).stopped);
  assert.deepEqual(w.calls.at(-1), ['tab', 'new', undefined, undefined]);
  assert.ok(w.winKey('w', { metaKey: true }).stopped);
  assert.deepEqual(w.calls.at(-1), ['tab', 'close', undefined, undefined]);
  // ⇧⌘N: a private tab from the window (with the page focused, features/browser.js opens it)
  assert.ok(w.winKey('N', { metaKey: true, shiftKey: true }).stopped);
  assert.equal(w.invoked.at(-1)[0], 'feature:browser:private-tab');
  const before = w.invoked.length;
  w.win.jarvisCodeBrowser.key('private-tab');
  assert.equal(w.invoked.length, before);  // (not twice)
  // ⌘R and ⌘L: not while typing in a field of the window's; from elsewhere, the browser's
  assert.ok(!w.winKey('r', { metaKey: true }).stopped);
  composer.blur();
  assert.ok(w.winKey('r', { metaKey: true }).stopped);
  assert.deepEqual(w.calls.at(-1), ['nav', 'reload', undefined]);
  w.winKey('l', { metaKey: true });
  assert.equal(w.document.activeElement, w.body.querySelector('.cb-url'));
  // ⌘F, ⇧⌘A, ⌘2: Eden Code's (its find, Needs attention, split view) outside the pane; the browser's in it
  w.document.activeElement.blur();
  for (const [key, mods] of [['f', {}], ['A', { shiftKey: true }], ['2', {}]]) assert.ok(!w.winKey(key, { metaKey: true, ...mods }).stopped, key);
  const input = w.body.querySelector('.cb-url');
  input.focus();
  assert.ok(w.winKey('f', { metaKey: true }).stopped);
  assert.equal(w.body.querySelector('.cb-find').hidden, false);
  input.focus();
  assert.ok(w.winKey('2', { metaKey: true }).stopped);
  assert.deepEqual(w.calls.at(-1), ['shortcut', 'tab2']);
  // Windows: Ctrl is the browser's ⌘
  w.scope.IS_MAC = false;
  composer.focus();
  assert.ok(!w.winKey('t', { metaKey: true }).stopped);
  assert.ok(w.winKey('t', { ctrlKey: true }).stopped);
  assert.deepEqual(w.calls.at(-1), ['tab', 'new', undefined, undefined]);
});

test('the ad-block shield: what it blocked here; a click allows the site, ⌥-click (⌥↩) turns blocking off everywhere', () => {
  const sh = { on: true, ready: true, site: 'example.com', allowed: false, research: false, blocked: 12 };
  const v = B.shieldView(sh, 'https://example.com/');
  assert.deepEqual([v.hidden, v.pressed, v.count], [false, true, '12']);
  assert.match(v.title, /^12 ads and trackers blocked on this page · click to allow them on example\.com · ⌥-click: off everywhere$/);
  assert.equal(B.shieldView({ ...sh, blocked: 5000 }, 'https://example.com/').count, '999+');
  const allowed = B.shieldView({ ...sh, allowed: true }, 'https://example.com/');
  assert.deepEqual([allowed.pressed, allowed.count], [false, '']);
  assert.match(allowed.title, /Ads allowed on example\.com/);
  assert.match(B.shieldView({ ...sh, on: false }, 'https://example.com/').title, /off everywhere · ⌥-click to turn it on/);
  for (const [s, u] of [[sh, 'http://localhost:5173/'.replace('http', 'file')], [{ ...sh, ready: false }, 'https://x/'], [{ ...sh, research: true }, 'https://x/'], [null, 'https://x/']]) assert.equal(B.shieldView(s, u).hidden, true);
  const w = stand();
  w.open();
  const shield = w.body.querySelector('.cb-shield');
  assert.equal(shield.hidden, true);
  w.state({ url: 'https://example.com/', shields: sh });
  assert.equal(shield.hidden, false);
  assert.equal(shield.getAttribute('aria-pressed'), 'true');
  assert.equal(shield.getAttribute('aria-label'), 'Ad blocking');
  assert.equal(shield.querySelector('.cb-blocked').textContent, '12');
  shield.click();
  assert.deepEqual(w.calls.at(-1), ['shields', 'site']);
  shield.dispatchEvent(w.document.event('click', { altKey: true }));
  assert.deepEqual(w.calls.at(-1), ['shields', 'toggle']);
  shield.focus();
  w.document.key('Enter', { altKey: true });
  assert.deepEqual(w.calls.at(-1), ['shields', 'toggle']);
});

test('★ in the address: lit on a bookmark, a click or ⌘D adds the page or takes it off', async () => {
  const w = stand();
  let marks = [{ url: 'https://saved.example/', title: 'Saved' }];
  w.win.jarvisApp.browser.data = async (action, url, title) => {
    w.calls.push(['data', action, url, title]);
    if (action === 'bookmark') marks = marks.some((m) => m.url === url) ? marks.filter((m) => m.url !== url) : [...marks, { url, title }];
    return { bookmarks: marks, history: [] };
  };
  w.open();
  await w.flush();
  const star = w.body.querySelector('.cb-star');
  w.state({ url: 'https://saved.example/', title: 'Saved' });
  assert.equal(star.getAttribute('aria-pressed'), 'true');
  w.state({ url: 'https://other.example/', title: 'Other' });
  assert.equal(star.getAttribute('aria-pressed'), 'false');
  assert.equal(w.calls.filter((c) => c[0] === 'data').length, 1);  // read when the pane opened, not on every page
  star.click();
  await w.flush();
  assert.deepEqual(w.calls.filter((c) => c[0] === 'data').at(-1), ['data', 'bookmark', 'https://other.example/', 'Other']);
  assert.equal(star.getAttribute('aria-pressed'), 'true');
  assert.equal(w.notes.at(-1), 'Bookmarked.');
  w.win.jarvisCodeBrowser.key('bookmark');  // ⌘D with the page focused
  await w.flush();
  assert.equal(star.getAttribute('aria-pressed'), 'false');
  assert.equal(w.notes.at(-1), 'Bookmark removed.');
  w.state({ url: 'http://localhost:5173/'.replace('http:', 'file:') });
  assert.equal(star.disabled, true);  // only a web page is bookmarked
});

test('tab search (⇧⌘A, the strip’s button): found as you type, ↑↓ and ↩, × closes one; the page steps aside meanwhile', async () => {
  assert.ok(B.tabMatches({ title: 'React docs', url: 'https://react.dev/learn' }, 'react learn'));
  assert.ok(B.tabMatches({ title: 'x', url: 'https://www.github.com/a' }, 'github'));
  assert.ok(!B.tabMatches({ title: 'React docs', url: 'https://react.dev/' }, 'vue'));
  assert.ok(B.tabMatches({ title: 'Any' }, ''));
  const w = stand();
  w.open();
  const slot = w.body.querySelector('.cb-slot');
  slot.getBoundingClientRect = () => ({ left: 700, top: 120, right: 1380, bottom: 800, width: 680, height: 680 });
  await w.tick();
  w.state({ url: 'https://react.dev/', tabs: [
    { id: 1, title: 'React', url: 'https://react.dev/', active: true },
    { id: 2, title: 'Vite', url: 'https://vite.dev/guide/', active: false },
    { id: 3, title: 'Vitest', url: 'https://vitest.dev/', active: false, pinned: true },
  ] });
  const button = by(w, 'Search tabs');
  button.click();
  assert.equal(button.getAttribute('aria-pressed'), 'true');
  const panel = w.body.querySelector('.cb-panel');
  assert.equal(panel.hidden, false);
  const search = panel.querySelector('.cb-panel-search');
  assert.equal(w.document.activeElement, search);
  const rows = () => panel.querySelectorAll('.cb-row');
  assert.equal(rows().length, 3);
  assert.match(rows()[0].textContent, /Current tab/);
  await w.tick();
  assert.deepEqual(w.calls.at(-1), ['park']);  // the page steps aside under the panel
  search.value = 'vit';
  search.dispatchEvent(w.document.event('input'));
  assert.deepEqual(rows().map((r) => r.textContent.split('vite')[0]), ['Vite', 'Vitest']);
  assert.match(rows()[1].textContent, /Pinned tab/);
  assert.equal(search.getAttribute('aria-activedescendant'), 'cb-tabrow-2');
  w.document.key('ArrowDown');
  assert.equal(rows()[1].getAttribute('aria-selected'), 'true');
  rows()[0].querySelector('.cb-row-x').click();
  assert.deepEqual(w.calls.at(-1), ['tab', 'close', 2, undefined]);
  search.focus();
  w.document.key('Enter');
  assert.deepEqual(w.calls.filter((c) => c[0] === 'tab').at(-1), ['tab', 'select', 3, undefined]);
  assert.equal(panel.hidden, true);
  await w.tick();
  assert.equal(w.calls.filter((c) => c[0] === 'place').length > 0, true);
  // ⇧⌘A from the page, Esc to close, never on to the conversation
  w.win.jarvisCodeBrowser.key('tab-search');
  assert.equal(panel.hidden, false);
  const conversation = [];
  w.document.addEventListener('keydown', (e) => { if (e.key === 'Escape') conversation.push(e); });
  w.document.key('Escape');
  assert.equal(panel.hidden, true);
  assert.deepEqual(conversation, []);
  search.value = 'zzz';
  w.win.jarvisCodeBrowser.key('tab-search');
  w.body.querySelector('.cb-panel-search').value = 'nothing like it';
  w.body.querySelector('.cb-panel-search').dispatchEvent(w.document.event('input'));
  assert.match(w.body.querySelector('.cb-panel').textContent, /No open tab matches\./);
});

test('bookmarks and history (⌘Y): history by day, Clear history; bookmarks in folders, renamed or moved; ⌘-click opens a new tab', async () => {
  const w = stand();
  const day = new Date(2026, 9, 18, 9, 30).getTime();
  let lib = {
    bookmarks: [{ url: 'https://a.example/', title: 'Alpha' }, { url: 'https://b.example/', title: 'Beta', folder: 'Work/Reading' }],
    history: [{ url: 'https://h1.example/', title: 'One', at: day }, { url: 'https://h2.example/', title: 'Two', at: day - 86400000 }],
  };
  w.win.jarvisApp.browser.data = async (action, url) => {
    w.calls.push(['data', action, url]);
    if (action === 'clear-history') lib = { ...lib, history: [] };
    if (action === 'bookmark') lib = { ...lib, bookmarks: lib.bookmarks.filter((b) => b.url !== url) };
    return lib;
  };
  w.open();
  w.state({ url: 'https://a.example/', tabs: [{ id: 1, url: 'https://a.example/', active: true }] });
  w.win.jarvisCodeBrowser.key('history');
  await w.flush();
  const panel = w.body.querySelector('.cb-panel');
  assert.equal(panel.hidden, false);
  assert.equal(by(w, 'History').getAttribute('aria-pressed'), 'true');
  assert.equal(panel.querySelector('[role="tab"][aria-selected="true"]').textContent, 'History');
  assert.equal(panel.querySelectorAll('.cb-day').length, 2);  // grouped by day
  assert.ok(panel.querySelector('.cb-day').hasAttribute('data-no-i18n'));
  const go = panel.querySelectorAll('.cb-row-go');
  go[0].dispatchEvent(w.document.event('click', { metaKey: true }));
  assert.deepEqual(w.calls.filter((c) => c[0] === 'tab').at(-1), ['tab', 'new', undefined, 'https://h1.example/']);
  assert.equal(panel.hidden, true);
  w.win.jarvisCodeBrowser.key('history');
  await w.flush();
  const clear = panel.querySelector('.cb-clear');
  assert.equal(clear.hidden, false);
  clear.click();
  await w.flush();
  assert.match(panel.textContent, /No history yet\./);
  // the Bookmarks tab: the loose ones first, then the folders, opened and closed
  panel.querySelectorAll('[role="tab"]')[0].click();
  assert.equal(by(w, 'Bookmarks').getAttribute('aria-pressed'), 'true');
  assert.deepEqual(panel.querySelectorAll('.cb-row-title').map((x) => x.textContent), ['Alpha', 'Work']);
  panel.querySelector('.cb-folder .cb-row-go').click();
  assert.deepEqual(panel.querySelectorAll('.cb-row-title').map((x) => x.textContent), ['Alpha', 'Work', 'Reading']);
  panel.querySelectorAll('.cb-folder .cb-row-go')[1].click();
  assert.deepEqual(panel.querySelectorAll('.cb-row-title').map((x) => x.textContent), ['Alpha', 'Work', 'Reading', 'Beta']);
  // renamed in place: the app files it (browser-parity.js bookmarkEdit)
  w.featureAnswers['feature:browser:bookmark'] = { ok: true };
  const labelled = (root, label) => root.querySelectorAll('button').find((b) => b.getAttribute('aria-label') === label);
  labelled(panel.querySelector('.cb-bm'), 'Rename or move').click();
  const fields = panel.querySelectorAll('.cb-edit-field');
  assert.equal(fields[0].value, 'Alpha');
  fields[0].value = 'Alpha docs';
  fields[1].value = 'Work › Docs';
  panel.querySelector('.cb-edit-form').dispatchEvent(w.document.event('submit'));
  await w.flush();
  assert.deepEqual(w.invoked.find((c) => c[0] === 'feature:browser:bookmark'), ['feature:browser:bookmark', { url: 'https://a.example/', title: 'Alpha docs', folder: 'Work/Docs' }]);
  // an edit's Esc ends the edit; the next closes the panel
  labelled(panel.querySelector('.cb-folder'), 'Rename folder').click();
  panel.querySelector('.cb-edit-field').focus();
  w.document.key('Escape');
  assert.equal(panel.querySelector('.cb-edit-form'), null);
  assert.equal(panel.hidden, false);
  panel.querySelector('.cb-panel-search').focus();
  w.document.key('Escape');
  assert.equal(panel.hidden, true);
  // searching finds a bookmark in its folder
  w.win.jarvisCodeBrowser.run('bookmarks');
  await w.flush();
  const search = panel.querySelector('.cb-panel-search');
  search.value = 'beta';
  search.dispatchEvent(w.document.event('input'));
  assert.match(panel.textContent, /b\.example · Work › Reading/);
  labelled(panel.querySelector('.cb-bm'), 'Remove bookmark').click();
  await w.flush();
  assert.deepEqual(w.calls.filter((c) => c[0] === 'data').at(-1), ['data', 'bookmark', 'https://b.example/']);
  // a page on its way: the panel makes way for it
  w.state({ url: 'https://a.example/', loading: true, tabs: [{ id: 1, url: 'https://a.example/', active: true }] });
  assert.equal(panel.hidden, true);
});

test('popped-out tabs stay in the strip (a click brings their window forward); private and Eden’s own tabs are marked', () => {
  const w = stand();
  w.open();
  w.state({ url: 'https://a.example/', tabs: [
    { id: 1, title: 'A', url: 'https://a.example/', active: true, private: true },
    { id: 2, title: 'B', url: 'https://b.example/', active: false, popout: true },
    { id: 3, title: 'C', url: 'https://c.example/', active: false, agentProfile: true },
  ] });
  const tabs = w.body.querySelectorAll('.cb-tab');
  assert.equal(tabs.length, 3);
  assert.ok(tabs[1].classList.contains('popout'));
  assert.equal(tabs[1].querySelector('.cb-tab-mark').getAttribute('aria-label'), 'In a window of its own');
  tabs[1].click();
  assert.deepEqual(w.calls.at(-1), ['tab', 'select', 2, undefined]);  // main.js selectTab brings its window forward
  assert.match(tabs[0].querySelector('.cb-tab-mark').title, /^Private:/);
  assert.equal(tabs[2].querySelector('.cb-tab-mark').getAttribute('aria-label'), 'Eden’s own profile');
  assert.equal(w.body.querySelector('.cb-private').hidden, false);  // "Private" in the address
  w.state({ url: 'https://c.example/', tabs: [{ id: 3, title: 'C', url: 'https://c.example/', active: true }] });
  assert.equal(w.body.querySelector('.cb-private').hidden, true);
  // the keyboard keeps its place in the strip through a redraw, and an arrow to a popped-out tab only moves it there
  w.state({ url: 'https://a.example/', tabs: [{ id: 1, url: 'https://a.example/', active: true }, { id: 2, url: 'https://b.example/', popout: true }, { id: 4, url: 'https://d.example/' }] });
  const strip = () => w.body.querySelectorAll('.cb-tab');
  strip()[0].focus();
  const made = w.calls.length;
  w.document.key('ArrowRight');
  assert.equal(w.document.activeElement, strip()[1]);
  assert.equal(w.calls.length, made);  // (nothing selected: an arrow doesn't bring its window forward)
  w.document.key('ArrowRight');
  assert.deepEqual(w.calls.at(-1), ['tab', 'select', 4, undefined]);
  w.state({ url: 'https://d.example/', tabs: [{ id: 1, url: 'https://a.example/' }, { id: 2, url: 'https://b.example/', popout: true }, { id: 4, url: 'https://d.example/', active: true }] });
  assert.equal(w.document.activeElement, strip()[2]);  // on the tab it picked
});

test('a tab dragged into order shows where it lands', () => {
  const w = stand();
  w.open();
  w.state({ url: 'https://a.example/', tabs: [{ id: 1, url: 'https://a.example/', active: true }, { id: 2, url: 'https://b.example/' }, { id: 3, url: 'https://c.example/' }] });
  const tabs = w.body.querySelectorAll('.cb-tab');
  tabs[2].getBoundingClientRect = () => ({ left: 200, width: 100, top: 0, height: 26, right: 300, bottom: 26 });
  tabs[0].dispatchEvent(w.document.event('dragstart'));
  assert.ok(tabs[0].classList.contains('dragging'));
  tabs[2].dispatchEvent(w.document.event('dragover', { clientX: 220 }));
  assert.ok(tabs[2].classList.contains('drop-before') && !tabs[2].classList.contains('drop-after'));
  tabs[2].dispatchEvent(w.document.event('dragover', { clientX: 290 }));
  assert.ok(tabs[2].classList.contains('drop-after') && !tabs[2].classList.contains('drop-before'));
  tabs[2].dispatchEvent(w.document.event('drop', { clientX: 290 }));
  assert.deepEqual(w.invoked.at(-1), ['feature:browser:tab', { action: 'move', id: 1, to: 2 }]);
  assert.ok(!tabs.some((t) => t.classList.contains('drop-after') || t.classList.contains('dragging')));
});

test('⋯: a private tab, search tabs, bookmarks, history, open in a window; closing the browser stops its videos and sound', async () => {
  const spec = B.menuSpec({ url: 'https://example.com/' }, { panel: 'history' });
  const ids = spec.map((x) => x.id).filter(Boolean);
  for (const id of ['private', 'tab-search', 'bookmarks', 'history', 'popout']) assert.ok(ids.includes(id), id);
  assert.equal(spec.find((x) => x.id === 'history').checked, true);
  assert.equal(B.menuSpec({ url: '' }).find((x) => x.id === 'popout').enabled, false);
  const w = stand();
  w.open();
  assert.deepEqual(w.invoked.find((c) => c[0] === 'feature:browser:dock'), ['feature:browser:dock', { open: true }]);
  w.state({ url: 'https://example.com/', tabs: [{ id: 1, url: 'https://example.com/', active: true }] });
  w.paneAnswers.menu = 'popout';
  by(w, 'More').click();
  await w.flush();
  assert.equal(w.invoked.at(-1)[0], 'feature:browser:pop-out');
  w.scope.closePane();
  assert.deepEqual(w.invoked.at(-1), ['feature:browser:dock', { open: false }]);  // every video and sound stops (browser-parity.js dock)
});

test('the Console button: the drawer, and "Send errors to chat" puts the errors on the message as a document', async () => {
  assert.equal(B.errorReport('http://localhost:5173/', [{ level: 'log', text: 'hi' }], [{ url: 'http://x/a', status: 200, done: true }]), '');
  const report = B.errorReport('http://localhost:5173/', [{ level: 'error', text: 'Uncaught TypeError: x is undefined', url: 'http://localhost:5173/main.js', line: 9 }], [{ method: 'POST', url: 'http://localhost:5173/api', status: 500, done: true }]);
  assert.match(report, /^Errors in the browser on http:\/\/localhost:5173\/\n\nConsole:\nUncaught TypeError: x is undefined \(localhost:5173\/main\.js:9\)\n\nFailed requests:\nPOST 500 http:\/\/localhost:5173\/api$/);
  const w = stand();
  w.open();
  w.state({ url: 'http://localhost:5173/' });
  const button = by(w, 'Console and network');
  button.click();
  assert.equal(button.getAttribute('aria-pressed'), 'true');
  assert.equal(w.body.querySelector('.cb-drawer').hidden, false);
  w.paneAnswers.logs = (m) => (m.kind === 'network' ? { ok: true, entries: [] } : { ok: true, entries: [{ level: 'error', text: 'boom' }] });
  w.body.querySelector('.cb-send-errors').click();
  await w.flush();
  assert.equal(w.attached.length, 1);
  assert.equal(w.attached[0].media_type, 'text/plain');
  assert.match(w.attached[0].data, /Console:\nboom/);
  assert.equal(w.attached[0].name, 'Browser errors · localhost');
  assert.equal(w.notes.at(-1), 'The errors are on your message.');
  w.paneAnswers.logs = { ok: true, entries: [] };
  w.body.querySelector('.cb-send-errors').click();
  await w.flush();
  assert.equal(w.attached.length, 1);
  assert.equal(w.notes.at(-1), 'No errors in the console or the requests.');
  button.click();
  assert.equal(button.getAttribute('aria-pressed'), 'false');
});

test('Eden Code’s window: the dock’s dormant listeners skipped, its dead CSS gone, its drag regions kept', () => {
  const app = web('app.js');
  assert.match(app, /if \(app && app\.browser && app\.browser\.find\) app\.browser\.onShortcut\(browserKey\);/);
  assert.match(app, /if \(app && app\.browser && app\.browser\.find && !inEdenCode\) \{\n\s+app\.browser\.onFound/);
  assert.match(app, /browserState = st;\n\s+if \(inEdenCode\) return;/);
  assert.match(app, /app\.browser\.onEscape\(\(\) => \{\n\s+if \(inEdenCode\) return;/);
  const css = web('eden-code.css');
  assert.doesNotMatch(css, /--browser-w|br-devbar|br-console|body\.eden-code #browser \{/);
  assert.match(css, /body\.in-app\.eden-code \.deck\.jc \.jc-pane-head,/);  // (the window's drag regions stay)
  assert.match(css, /body\.in-app\.eden-code \.deck\.jc \.jc-pane-body,/);
});
