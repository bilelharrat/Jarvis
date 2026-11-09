// Which camera hand control opens (web/cameras.js) and the hand panel's Camera menu
// (web/features/hand-camera.js): node --test tests/web/
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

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
