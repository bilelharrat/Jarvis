// Which camera hand control opens (web/cameras.js) and the hand panel's Camera menu
// (web/features/hand-camera.js): node --test tests/web/
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

import { VIDEO, cameraNames, openCamera, pickCamera } from '../../src/jarvis/web/cameras.js';

const WEB = process.env.JARVIS_WEB_DIR || fileURLToPath(new URL('../../src/jarvis/web/', import.meta.url));

const DEVICES = [
  { kind: 'audioinput', label: 'Brio 100', deviceId: 'mic-1' }, // its microphone: not a camera
  { kind: 'videoinput', label: 'MacBook Air Camera', deviceId: 'cam-builtin' },
  { kind: 'videoinput', label: 'Brio 100', deviceId: 'cam-brio' },
  { kind: 'videoinput', label: 'iPhone Camera', deviceId: 'cam-phone' },
  { kind: 'videoinput', label: 'Brio 100', deviceId: 'cam-brio-2' }, // the same name twice: listed once
  { kind: 'videoinput', label: '', deviceId: 'cam-unallowed' }, // no name until allowed
];

test('the picked camera is found by name among the cameras only', () => {
  assert.equal(pickCamera(DEVICES, 'Brio 100'), 'cam-brio');
  assert.equal(pickCamera(DEVICES, 'MacBook Air Camera'), 'cam-builtin');
  assert.equal(pickCamera(DEVICES, 'Unplugged Cam'), null);
  assert.equal(pickCamera(DEVICES, ''), null); // no pick: the Mac's default
  assert.equal(pickCamera(null, 'Brio 100'), null);
  assert.equal(pickCamera([{ kind: 'videoinput', label: 'Brio 100' }], 'Brio 100'), null); // no id to open
});

test('the menu lists each camera once, by name, in the Mac order', () => {
  assert.deepEqual(cameraNames(DEVICES), ['MacBook Air Camera', 'Brio 100', 'iPhone Camera']);
  assert.deepEqual(cameraNames(undefined), []);
});

function fakeMedia({ devices = DEVICES, failExact = false } = {}) {
  const asked = [];
  return {
    asked,
    async enumerateDevices() { return devices; },
    async getUserMedia(constraints) {
      asked.push(constraints);
      if (failExact && constraints.video.deviceId) throw new Error('OverconstrainedError');
      return { constraints };
    },
  };
}

test('the picked camera is opened, at the size hand tracking uses', async () => {
  const media = fakeMedia();
  await openCamera(media, 'Brio 100');
  assert.deepEqual(media.asked, [{ video: { ...VIDEO, deviceId: { exact: 'cam-brio' } }, audio: false }]);
});

test('no pick, a camera that is gone, or one that will not open: the Mac default', async () => {
  for (const [wanted, failExact] of [['', false], ['Unplugged Cam', false], ['Brio 100', true]]) {
    const media = fakeMedia({ failExact });
    const stream = await openCamera(media, wanted);
    assert.deepEqual(stream.constraints, { video: VIDEO, audio: false }, `${wanted} ${failExact}`);
  }
  const noList = fakeMedia();
  noList.enumerateDevices = async () => { throw new Error('not allowed'); };
  assert.deepEqual((await openCamera(noList, 'Brio 100')).constraints, { video: VIDEO, audio: false });
});

test('hands.js opens its camera through cameras.js', () => {
  const hands = readFileSync(`${WEB}/hands.js`, 'utf8');
  assert.match(hands, /import \{ openCamera \} from '\.\/cameras\.js'/);
  assert.match(hands, /await openCamera\(\)/);
  assert.doesNotMatch(hands, /getUserMedia\(/, 'every camera hand control opens goes through the pick');
});

// The feature script itself, run against a window made of stand-ins: the hand panel, the
// Mac's cameras, and jarvisFeatures as app.js gives it (events replay to late listeners).
function runFeature({ handsOn = false } = {}) {
  const node = (tag) => ({
    tag, className: '', textContent: '', value: '', hidden: false, children: [], attrs: {}, listeners: {},
    append(...n) { this.children.push(...n); },
    replaceChildren(...n) { this.children = n; },
    setAttribute(k, v) { this.attrs[k] = v; },
    addEventListener(type, fn) { (this.listeners[type] ||= []).push(fn); },
  });
  const panel = node('div');
  panel.hidden = true;
  const listeners = {};
  const last = {};
  const sent = [];
  const calls = [];
  const F = {
    on(type, fn, { replay = false } = {}) {
      (listeners[type] ||= []).push(fn);
      if (replay && type in last) fn(last[type]);
    },
    send: (msg) => sent.push(msg),
    t: (s) => s,
    $: (id) => (id === 'hand-panel' ? panel : null),
    el: (tag, cls, text) => Object.assign(node(tag), { className: cls || '', textContent: text ?? '' }),
  };
  const ctx = {
    jarvisFeatures: F,
    navigator: { mediaDevices: { enumerateDevices: async () => DEVICES, addEventListener() {} } },
    document: { createElement: node },
    MutationObserver: class { observe() {} },
    setTimeout: () => 0,
    handsOn,
    stopHandControl: () => { calls.push('stop'); },
    startHandControl: () => { calls.push('start'); },
  };
  ctx.window = ctx;
  vm.createContext(ctx);
  vm.runInContext(readFileSync(`${WEB}/features/hand-camera.js`, 'utf8'), ctx);
  const emit = (type, ev) => { last[type] = ev; for (const fn of listeners[type] || []) fn(ev); };
  const settle = () => new Promise((r) => setImmediate(r));
  const select = () => panel.children[0] && panel.children[0].children[1];
  return { ctx, panel, emit, settle, select, sent, calls };
}

test('the Camera menu is in the hand panel as soon as the window opens', async () => {
  const w = runFeature();
  await w.settle();
  assert.equal(w.panel.children.length, 1);
  assert.equal(w.panel.children[0].className, 'hand-camera');
  assert.deepEqual(w.select().children.map((o) => o.textContent), ['Default camera', 'MacBook Air Camera', 'Brio 100', 'iPhone Camera']);
});

test('the pick comes from the hello a window connects with, not only from later prefs', async () => {
  // A window that just opened hears its settings only in the backend's hello (app.js:
  // renderPrefs(ev.prefs)); a prefs event comes only when a setting changes.
  const w = runFeature();
  w.emit('hello', { type: 'hello', prefs: { features: { hand_camera: 'Brio 100' } } });
  await w.settle();
  assert.equal(w.ctx.jarvisHandCamera, 'Brio 100');
  assert.equal(w.select().value, 'Brio 100');
  w.emit('prefs', { type: 'prefs', features: { hand_camera: '' } });
  await w.settle();
  assert.equal(w.ctx.jarvisHandCamera, '');
  w.emit('hello', { type: 'hello' }); // a hello without settings leaves the pick alone
  w.emit('prefs', { type: 'prefs', features: { hand_camera: 'iPhone Camera' } });
  w.emit('hello', { type: 'hello' });
  await w.settle();
  assert.equal(w.ctx.jarvisHandCamera, 'iPhone Camera');
  assert.equal(w.panel.children.length, 1, 'one menu, however many times the settings come');
});

test('picking a camera keeps it and moves hand control onto it', async () => {
  const w = runFeature({ handsOn: true });
  await w.settle();
  w.select().value = 'Brio 100';
  for (const fn of w.select().listeners.change) fn();
  // (made inside the script's own context: compared by value, not by prototype)
  assert.deepEqual(JSON.parse(JSON.stringify(w.sent)), [{ type: 'feature_prefs', changes: { hand_camera: 'Brio 100' } }]);
  assert.deepEqual(w.calls, ['stop', 'start']);
  assert.equal(w.ctx.jarvisHandCamera, 'Brio 100');
});

test('every sentence the Camera menu shows has its Chinese', () => {
  const fragment = JSON.parse(readFileSync(`${WEB}/i18n/hand-camera.json`, 'utf8'));
  const core = JSON.parse(readFileSync(`${WEB}/i18n-zh.json`, 'utf8'));
  const strings = { ...core.strings, ...fragment.strings };
  const patterns = [...core.patterns, ...fragment.patterns].map(([re, rep]) => [new RegExp(re), rep]);
  const translate = (text) => strings[text] ?? patterns.reduce((out, [re, rep]) => (out === null && re.test(text) ? text.replace(re, rep) : out), null);
  for (const text of ['Camera', 'Default camera', 'Camera for hand control']) assert.ok(translate(text), text);
  assert.equal(translate('Brio 100 (not connected)'), 'Brio 100（未连接）');
  const source = readFileSync(`${WEB}/features/hand-camera.js`, 'utf8');
  for (const text of ['Camera', 'Default camera', 'Camera for hand control', '(not connected)']) {
    assert.ok(source.includes(`'${text}'`) || source.includes(text), `the script still says ${text}`);
  }
});
