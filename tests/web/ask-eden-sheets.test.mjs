// Ask Eden's native sheets for the engine's cards (app/eden/approval-sheets.js): one at a time, in
// order; Return (the default button) is always the no; a card answered elsewhere takes its sheet
// down; only while the engine is Ask Eden's own; the app steps back when it wasn't in front.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { createApprovalSheets } = require('../../app/eden/approval-sheets.js');

const START = { id: 'c1', question: 'Let Eden steer your Mac for this?', detail: 'The task: …', choices: [{ id: 'allow', label: 'Start' }, { id: 'deny', label: "Don't start" }] };
const APP = { id: 'c2', question: 'Let Eden use Notes?', detail: '', choices: [{ id: 'task', label: 'Allow for this task' }, { id: 'always', label: 'Always allow Notes' }, { id: 'deny', label: "Don't allow" }] };
const tick = () => new Promise((r) => setTimeout(r, 0));

function rig({ enabled = true, front = false } = {}) {
  const shown = [], sent = [], calls = { hide: 0, show: 0 };
  let answer = null;
  const dialog = {
    showMessageBox: (parent, opts) => new Promise((resolve, reject) => {
      shown.push(opts);
      answer = (i) => resolve({ response: i });
      opts.signal.addEventListener('abort', () => reject(new Error('aborted')));
    }),
  };
  const sheets = createApprovalSheets({
    dialog, show: () => { calls.show++; return 'win'; }, hide: () => { calls.hide++; }, focused: () => front,
    send: async (o) => { sent.push(o); }, enabled: () => enabled,
  });
  return { sheets, shown, sent, calls, press: async (i) => { answer(i); await tick(); await tick(); } };
}

test('a card becomes a sheet whose default (Return) is the no', async () => {
  const r = rig();
  assert.equal(r.sheets.add(START), true);
  await tick();
  const [opts] = r.shown;
  assert.equal(opts.message, START.question);
  assert.deepEqual(opts.buttons, ['Start', "Don't start"]);
  assert.equal(opts.defaultId, 1);
  assert.equal(opts.cancelId, 1);
  await r.press(0);
  assert.deepEqual(r.sent, [{ type: 'approve', id: 'c1', choice: 'allow' }]);
  assert.equal(r.calls.hide, 1, 'Ask Eden steps back: the app the task works in is in front again');
});

test('one at a time, in order; no step back when Ask Eden was in front', async () => {
  const r = rig({ front: true });
  r.sheets.add(START);
  r.sheets.add(APP);
  r.sheets.add(START); // the same card again (the state list): not twice
  await tick();
  assert.equal(r.shown.length, 1);
  assert.deepEqual(r.sheets.waiting, ['c2']);
  await r.press(0);
  assert.equal(r.shown.length, 2);
  assert.equal(r.shown[1].defaultId, 2);
  await r.press(1);
  assert.deepEqual(r.sent.map((s) => s.choice), ['allow', 'always']);
  assert.equal(r.calls.hide, 0);
});

test('a card answered elsewhere takes its sheet down, unanswered', async () => {
  const r = rig();
  r.sheets.add(START);
  r.sheets.add(APP);
  await tick();
  r.sheets.gone('c2'); // waiting: dropped
  r.sheets.gone('c1'); // showing: taken down
  await tick();
  assert.equal(r.sheets.showing, '');
  assert.deepEqual(r.sheets.waiting, []);
  assert.deepEqual(r.sent, []);
});

test('the engine list: new ones shown, missing ones taken down', async () => {
  const r = rig();
  r.sheets.sync([START]);
  await tick();
  assert.equal(r.sheets.showing, 'c1');
  r.sheets.sync([APP]);
  await tick();
  await tick();
  assert.equal(r.sheets.showing, 'c2');
  assert.deepEqual(r.sent, []);
});

test('nothing when the engine is shared (the J.A.R.V.I.S. app shows its cards), or for a bad card', async () => {
  const r = rig({ enabled: false });
  assert.equal(r.sheets.add(START), false);
  const ok = rig();
  assert.equal(ok.sheets.add({ id: 'x', question: 'Q?', choices: [] }), false);
  assert.equal(ok.sheets.add({ id: 'y', question: 'Q?', choices: [{ id: 1 }] }), false);
  await tick();
  assert.equal(r.shown.length + ok.shown.length, 0);
});

test('the main process wires it to the engine socket and packages it', async () => {
  const fs = await import('node:fs');
  const main = fs.readFileSync(new URL('../../app/eden/main.js', import.meta.url), 'utf8');
  assert.match(main, /require\('\.\/approval-sheets'\)/);
  assert.match(main, /eden-card-gone:/);
  assert.match(main, /enabled: \(\) => Boolean\(engine && !engine\.shared\)/);
  assert.match(fs.readFileSync(new URL('../../app/eden/build.js', import.meta.url), 'utf8'), /'approval-sheets\.js'/);
});
