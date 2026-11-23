// Eden Code's triggers through askeden.com (accounts/hooks.js): a hook of the owner's own and its
// address, each provider's signature checked before anything reaches the Mac, the delivery down
// the Mac's web line and its answer back, a Mac that's offline or too old, and Eden's own Slack
// and Linear apps (install, channels and workspaces claimed, deliveries routed, Linear's tokens
// renewed). The Mac is a fake socket in the account's object, as in webrelay.test.js.
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { after, beforeEach, test } from 'node:test';
import worker from '../src/worker.js';
import { forgetAppleKeys } from '../src/accounts/apple.js';
import { HOOKS, MAC_ASLEEP, signedBy } from '../src/accounts/hooks.js';
import { bytesToB64 } from '../src/accounts/util.js';
import { frame, unframe } from '../src/accounts/webrelay.js';
import { Account, Identity, Link, identityToken, appleJwk, namespace } from './fakes.js';

const ORIGIN = 'https://askeden.com';
const enc = new TextEncoder();
const dec = new TextDecoder();
const WAITS = { ...HOOKS.waitMs };

let env;
let fetches;
let provider; // what slack.com and api.linear.app answer: (url, init) → Response
const ctx = { waitUntil: () => {} };
const realFetch = globalThis.fetch;

beforeEach(() => {
  forgetAppleKeys();
  Object.assign(HOOKS.waitMs, WAITS);
  fetches = [];
  provider = () => new Response('no', { status: 500 });
  globalThis.fetch = async (input, init) => {
    const url = typeof input === 'string' ? input : input.url;
    if (url === 'https://appleid.apple.com/auth/keys') return Response.json({ keys: [appleJwk] });
    fetches.push({ url, init });
    return provider(url, init);
  };
  env = { TRIAL_BUDGET_USD: '1', EDEN_TOKEN_KEY: Buffer.alloc(32, 7).toString('base64') };
  env.ACCOUNTS = namespace(Account, env);
  env.LINKS = namespace(Link, env);
  env.IDENTITIES = namespace(Identity, env);
  env.ASSETS = { fetch: async () => new Response('asset') };
});

after(() => {
  globalThis.fetch = realFetch;
  Object.assign(HOOKS.waitMs, WAITS);
});

async function hit(p, { method = 'GET', body, headers = {}, token, raw } = {}) {
  const h = { ...headers };
  if (token) h.authorization = `Bearer ${token}`;
  const init = { method, headers: h };
  if (raw !== undefined) init.body = raw;
  else if (body !== undefined) {
    init.body = JSON.stringify(body);
    h['content-type'] ??= 'application/json';
  }
  return worker.fetch(new Request(`${ORIGIN}${p}`, init), env, ctx);
}

let people = 0;
/** An owner with an iPhone and a linked Mac: { phone, mac, account }. */
async function owner() {
  people += 1;
  const phone = await (await hit('/api/account/apple', { method: 'POST', body: { identity_token: await identityToken({ sub: `apple-hooks-${people}` }), nonce: 'raw-nonce', device: { name: 'iPhone', kind: 'iphone' } } })).json();
  const started = await (await hit('/api/link/start', { method: 'POST', body: { name: 'MacBook Air', kind: 'mac', public_key: bytesToB64(new Uint8Array(32).fill(7)) } })).json();
  await hit(`/api/link/${started.code}/approve`, { method: 'POST', token: phone.token, body: {} });
  const mac = await (await hit('/api/link/poll', { method: 'POST', body: started })).json();
  return { phone, mac, account: env.ACCOUNTS.objects.get(phone.account.id) };
}

/** The Mac's web line (`serves`: what it says it takes). */
async function connect(o, serves = 'hooks') {
  const response = await hit('/api/relay/web', { token: o.mac.token, headers: { upgrade: 'websocket', ...(serves ? { 'x-eden-serves': serves } : {}) } });
  assert.equal(response.status, 200, await response.clone().text());
  return o.account.ctx.getWebSockets(`web:${o.mac.device_id}`)[0];
}

const say = (o, ws, message) => o.account.webSocketMessage(ws, typeof message === 'string' || message instanceof Uint8Array ? message : JSON.stringify(message));

/** A Mac that answers each request with answer({ head, body }) → { status, json } (null: no answer). */
function answering(o, ws, answer) {
  ws.got = [];
  const send = ws.send.bind(ws);
  const parts = new Map();
  ws.send = (message) => {
    send(message);
    if (typeof message !== 'string') {
      const f = unframe(message);
      parts.get(f.id)?.push(f.payload);
      return;
    }
    const m = JSON.parse(message);
    if (m.t === 'req') parts.set(m.id, [m]);
    if (m.t === 'end' && parts.has(m.id)) {
      const [head, ...body] = parts.get(m.id);
      const got = { head, body: dec.decode(Buffer.concat(body)) };
      ws.got.push(got);
      setImmediate(() => {
        const out = answer(got);
        if (!out) return;
        say(o, ws, { t: 'res', id: m.id, status: out.status || 200, headers: { 'content-type': 'application/json' } });
        say(o, ws, frame(m.id, enc.encode(JSON.stringify(out.json ?? { ok: true }))));
        say(o, ws, { t: 'end', id: m.id });
      });
    }
  };
}

const hmac = (secret, data) => createHmac('sha256', secret).update(data).digest('hex');
const now = () => Math.floor(Date.now() / 1000);
function slackSigned(secret, body, { stamp = now(), type = 'application/json' } = {}) {
  return { 'content-type': type, 'x-slack-request-timestamp': String(stamp), 'x-slack-signature': `v0=${hmac(secret, `v0:${stamp}:${body}`)}` };
}

async function makeHook(o, kind) {
  const response = await hit('/api/hooks', { method: 'POST', token: o.mac.token, body: { provider: kind } });
  assert.equal(response.status, 200, await response.clone().text());
  return (await response.json()).hook;
}

const setSecret = (o, hook, secret) => hit(`/api/hooks/${hook.id}`, { method: 'PUT', token: o.mac.token, body: { secret } });
const deliver = (hook, raw, headers) => hit(`/api/hook/${hook.id}`, { method: 'POST', raw, headers });

// ── a hook of the owner's own ──

test('a Mac gets one address a provider, kept until it asks for a new one; only Macs may', async () => {
  const o = await owner();
  const hook = await makeHook(o, 'slack');
  assert.match(hook.url, /^https:\/\/askeden\.com\/api\/hook\/[0-9a-f]{32}$/);
  assert.equal(hook.has_secret, false);
  assert.equal((await makeHook(o, 'slack')).id, hook.id, 'the same one again');
  const listed = await (await hit('/api/hooks', { token: o.mac.token })).json();
  assert.deepEqual(listed.hooks.map((h) => [h.provider, h.url]), [['slack', hook.url]]);
  assert.deepEqual(listed.apps, { slack: false, linear: false });
  const phone = await hit('/api/hooks', { method: 'POST', token: o.phone.token, body: { provider: 'slack' } });
  assert.equal(phone.status, 403);
  assert.equal((await hit('/api/hooks', { method: 'POST', token: o.mac.token, body: { provider: 'jira' } })).status, 400);
  assert.equal((await hit('/api/hooks', { method: 'POST', body: { provider: 'slack' } })).status, 401);
});

test("Slack's URL check is answered before a secret is set; anything else waits for the secret", async () => {
  const o = await owner();
  const hook = await makeHook(o, 'slack');
  const check = await deliver(hook, JSON.stringify({ type: 'url_verification', challenge: 'abc123' }), { 'content-type': 'application/json' });
  assert.equal(check.status, 200);
  assert.deepEqual(await check.json(), { challenge: 'abc123' });
  const event = JSON.stringify({ type: 'event_callback', event_id: 'Ev1', event: { type: 'app_mention' } });
  const early = await deliver(hook, event, slackSigned('s3cret', event));
  assert.equal(early.status, 401);
  assert.equal((await early.json()).code, 'no_secret');
});

test("a signed delivery goes down the Mac's line to its door, and the Mac's answer comes back", async () => {
  const o = await owner();
  const ws = await connect(o);
  answering(o, ws, () => ({ json: { ok: true, mac: 'here' } }));
  const hook = await makeHook(o, 'slack');
  assert.equal((await (await setSecret(o, hook, 's3cret')).json()).hook.has_secret, true);
  const event = JSON.stringify({ type: 'event_callback', event_id: 'Ev1', event: { type: 'app_mention', text: '<@U1> fix it' } });
  const response = await deliver(hook, event, { ...slackSigned('s3cret', event), 'x-slack-retry-num': '1', cookie: 'nope=1', 'x-forwarded-for': '1.2.3.4' });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), { ok: true, mac: 'here' });
  assert.equal(ws.got.length, 1);
  const { head, body } = ws.got[0];
  assert.equal(head.path, '/hooks/eden-slack');
  assert.equal(head.from, 'hook');
  assert.equal(head.hook, hook.id);
  assert.equal(head.verified, null, 'the Mac checks it again with its own copy');
  assert.equal(body, event);
  assert.deepEqual(Object.keys(head.headers).sort(), ['content-type', 'x-slack-request-timestamp', 'x-slack-retry-num', 'x-slack-signature']);
  const listed = await (await hit('/api/hooks', { token: o.mac.token })).json();
  assert.equal(listed.hooks[0].last_status, 200);
  assert.equal(listed.hooks[0].missed, 0);
});

test('a wrong signature, a stale timestamp or a browser never reach the Mac', async () => {
  const o = await owner();
  const ws = await connect(o);
  answering(o, ws, () => ({ json: { ok: true } }));
  const hook = await makeHook(o, 'slack');
  await setSecret(o, hook, 's3cret');
  const event = JSON.stringify({ type: 'event_callback', event_id: 'Ev2' });
  assert.equal((await deliver(hook, event, slackSigned('other', event))).status, 401);
  assert.equal((await deliver(hook, event, slackSigned('s3cret', event, { stamp: now() - 600 }))).status, 401);
  assert.equal((await deliver(hook, `${event} `, slackSigned('s3cret', event))).status, 401, 'a changed body');
  assert.equal((await deliver(hook, event, { ...slackSigned('s3cret', event), origin: 'https://evil.example' })).status, 403);
  assert.equal((await hit(`/api/hook/${'0'.repeat(32)}`, { method: 'POST', raw: event, headers: slackSigned('s3cret', event) })).status, 404);
  assert.equal(ws.got.length, 0);
});

test("Linear's, Sentry's and GitHub's signatures, each its own way", async () => {
  const secret = 'whsec';
  const body = enc.encode(JSON.stringify({ action: 'create', webhookTimestamp: Date.now() }));
  const text = dec.decode(body);
  assert.equal(await signedBy('linear', secret, body, { 'linear-signature': hmac(secret, text) }), true);
  const stale = enc.encode(JSON.stringify({ action: 'create', webhookTimestamp: Date.now() - 120_000 }));
  assert.equal(await signedBy('linear', secret, stale, { 'linear-signature': hmac(secret, dec.decode(stale)) }), false);
  assert.equal(await signedBy('sentry', secret, body, { 'sentry-hook-signature': hmac(secret, text) }), true);
  assert.equal(await signedBy('sentry', secret, body, { 'sentry-hook-signature': hmac('x', text) }), false);
  assert.equal(await signedBy('github', secret, body, { 'x-hub-signature-256': `sha256=${hmac(secret, text)}` }), true);
  assert.equal(await signedBy('github', secret, body, { 'x-hub-signature-256': hmac(secret, text) }), false);
  assert.equal(await signedBy('github', '', body, { 'x-hub-signature-256': `sha256=${hmac('', text)}` }), false);

  const o = await owner();
  const ws = await connect(o);
  answering(o, ws, () => ({ json: { ok: true } }));
  const hook = await makeHook(o, 'github');
  await setSecret(o, hook, secret);
  const ping = JSON.stringify({ zen: 'Keep it logically awesome.' });
  const response = await deliver(hook, ping, { 'content-type': 'application/json', 'x-github-event': 'ping', 'x-github-delivery': 'd1', 'x-hub-signature-256': `sha256=${hmac(secret, ping)}` });
  assert.equal(response.status, 200);
  assert.equal(ws.got[0].head.path, '/hooks/eden-github');
  assert.equal(ws.got[0].head.headers['x-github-event'], 'ping');
});

test("a Mac that's offline: Slack hears 200 (and /eden says so), the others 503; each miss is counted", async () => {
  const o = await owner();
  const slack = await makeHook(o, 'slack');
  await setSecret(o, slack, 's3cret');
  const event = JSON.stringify({ type: 'event_callback', event_id: 'Ev3' });
  const quiet = await deliver(slack, event, slackSigned('s3cret', event));
  assert.equal(quiet.status, 200);
  const slash = 'command=%2Feden&text=fix+it&channel_id=C123456&team_id=T123456&user_id=U1';
  const told = await deliver(slack, slash, slackSigned('s3cret', slash, { type: 'application/x-www-form-urlencoded' }));
  assert.deepEqual(await told.json(), { response_type: 'ephemeral', text: MAC_ASLEEP });
  const linear = await makeHook(o, 'linear');
  await setSecret(o, linear, 'lin');
  const ticket = JSON.stringify({ action: 'update', type: 'Issue', webhookTimestamp: Date.now() });
  const later = await deliver(linear, ticket, { 'content-type': 'application/json', 'linear-signature': hmac('lin', ticket) });
  assert.equal(later.status, 503);
  const listed = await (await hit('/api/hooks', { token: o.mac.token })).json();
  assert.deepEqual(listed.hooks.map((h) => [h.provider, h.missed]).sort(), [['linear', 1], ['slack', 2]]);
});

test('an Eden Code too old to take hooks, or one that never answers, counts as asleep', async () => {
  HOOKS.waitMs.linear = 50;
  const o = await owner();
  const old = await connect(o, null);
  const linear = await makeHook(o, 'linear');
  await setSecret(o, linear, 'lin');
  const ticket = () => JSON.stringify({ action: 'update', webhookTimestamp: Date.now() });
  let body = ticket();
  assert.equal((await deliver(linear, body, { 'content-type': 'application/json', 'linear-signature': hmac('lin', body) })).status, 503);
  assert.equal(old.sent.length, 0);
  const ws = await connect(o);
  answering(o, ws, () => null);
  body = ticket();
  assert.equal((await deliver(linear, body, { 'content-type': 'application/json', 'linear-signature': hmac('lin', body) })).status, 503);
  assert.ok(ws.sent.some((m) => typeof m === 'string' && JSON.parse(m).t === 'cancel'), 'the Mac hears to stop');
});

test('a new address replaces the old (which stops working) and keeps the secret; removing it ends it', async () => {
  const o = await owner();
  const ws = await connect(o);
  answering(o, ws, () => ({ json: { ok: true } }));
  const first = await makeHook(o, 'sentry');
  await setSecret(o, first, 'cs');
  const second = (await (await hit('/api/hooks', { method: 'POST', token: o.mac.token, body: { provider: 'sentry', fresh: true } })).json()).hook;
  assert.notEqual(second.id, first.id);
  assert.equal(second.has_secret, true);
  const issue = JSON.stringify({ action: 'created' });
  const signed = { 'content-type': 'application/json', 'sentry-hook-signature': hmac('cs', issue), 'sentry-hook-resource': 'issue' };
  assert.equal((await deliver(first, issue, signed)).status, 404);
  assert.equal((await deliver(second, issue, signed)).status, 200);
  assert.equal(ws.got[0].head.path, '/hooks/eden-sentry');
  assert.equal((await hit(`/api/hooks/${second.id}`, { method: 'DELETE', token: o.mac.token })).status, 204);
  assert.equal((await deliver(second, issue, signed)).status, 404);
});

test("another account's Mac can't touch a hook, and a hook goes only to the Mac that made it", async () => {
  const a = await owner();
  const b = await owner();
  const hook = await makeHook(a, 'github');
  assert.equal((await setSecret(b, hook, 'mine')).status, 404);
  assert.equal((await hit(`/api/hooks/${hook.id}`, { method: 'DELETE', token: b.mac.token })).status, 404);
  const bLine = await connect(b);
  answering(b, bLine, () => ({ json: { ok: true } }));
  await setSecret(a, hook, 'gh');
  const body = '{}';
  const response = await deliver(hook, body, { 'content-type': 'application/json', 'x-github-event': 'issues', 'x-hub-signature-256': `sha256=${hmac('gh', body)}` });
  assert.equal(response.status, 503, "a's Mac is offline");
  assert.equal(bLine.got.length, 0);
});

test('a signing secret is kept sealed, never in the clear', async () => {
  const o = await owner();
  const hook = await makeHook(o, 'linear');
  await setSecret(o, hook, 'lin_wh_supersecret');
  const stored = JSON.stringify([...o.account.ctx.storage.map.values()]);
  assert.ok(!stored.includes('lin_wh_supersecret'));
  assert.equal((await setSecret(o, hook, 'has space')).status, 400);
});

// ── Eden's own apps ──

function withApps() {
  Object.assign(env, {
    SLACK_CLIENT_ID: '111.222',
    SLACK_CLIENT_SECRET: 'slack-client-secret',
    SLACK_SIGNING_SECRET: 'slack-signing',
    LINEAR_CLIENT_ID: 'lin-client',
    LINEAR_CLIENT_SECRET: 'lin-client-secret',
    LINEAR_WEBHOOK_SECRET: 'lin-webhook',
  });
}

async function addToSlack(o, team = 'T0TEAM01') {
  const started = await (await hit('/api/hooks/install', { method: 'POST', token: o.mac.token, body: { provider: 'slack' } })).json();
  const consent = new URL(started.url);
  assert.equal(consent.origin + consent.pathname, 'https://slack.com/oauth/v2/authorize');
  assert.equal(consent.searchParams.get('state'), started.state);
  assert.equal(consent.searchParams.get('redirect_uri'), 'https://askeden.com/api/hooks/slack/callback');
  provider = (url) => (url === 'https://slack.com/api/oauth.v2.access' ? Response.json({ ok: true, access_token: 'xoxb-bot-token', team: { id: team, name: 'Acme' }, bot_user_id: 'UBOT1' }) : new Response('no', { status: 500 }));
  const back = await hit(`/api/hooks/slack/callback?code=abc&state=${started.state}`);
  assert.equal(back.status, 200);
  assert.match(back.headers.get('content-type'), /text\/html/);
  assert.match(await back.text(), /Eden is in Acme/);
  return started.state;
}

test('without the apps set up, there is no Add to Slack and no app door', async () => {
  const o = await owner();
  const r = await hit('/api/hooks/install', { method: 'POST', token: o.mac.token, body: { provider: 'slack' } });
  assert.equal(r.status, 404);
  assert.equal((await r.json()).code, 'no_app');
  assert.equal((await hit('/api/hook/slack', { method: 'POST', raw: '{}', headers: { 'content-type': 'application/json' } })).status, 404);
});

test('Add to Slack: the bot token goes to the Mac once; channels are claimed; events reach that Mac, checked here', async () => {
  withApps();
  const o = await owner();
  const state = await addToSlack(o);
  const take = await (await hit('/api/hooks/install/take', { method: 'POST', token: o.mac.token, body: { state } })).json();
  assert.deepEqual(take, { done: true, provider: 'slack', team: 'T0TEAM01', name: 'Acme', bot_user: 'UBOT1', token: 'xoxb-bot-token' });
  const again = await (await hit('/api/hooks/install/take', { method: 'POST', token: o.mac.token, body: { state } })).json();
  assert.equal(again.token, undefined, 'only once');
  assert.ok(!JSON.stringify([...o.account.ctx.storage.map.values()]).includes('xoxb-bot-token'), 'not kept here');
  const listed = await (await hit('/api/hooks', { token: o.mac.token })).json();
  assert.deepEqual(listed.slack, [{ team: 'T0TEAM01', name: 'Acme' }]);
  assert.deepEqual(listed.apps, { slack: true, linear: true });

  const claimed = await (await hit('/api/hooks/slack/channels', { method: 'POST', token: o.mac.token, body: { team: 'T0TEAM01', channels: ['C0APP0001', 'c0web0002', 'bad id'] } })).json();
  assert.deepEqual(claimed, { channels: ['C0APP0001', 'C0WEB0002'], taken: [] });
  const ws = await connect(o);
  answering(o, ws, () => ({ json: { ok: true } }));
  const event = JSON.stringify({ type: 'event_callback', team_id: 'T0TEAM01', event_id: 'Ev9', event: { type: 'app_mention', channel: 'C0APP0001', user: 'U1' } });
  const response = await hit('/api/hook/slack', { method: 'POST', raw: event, headers: slackSigned('slack-signing', event) });
  assert.equal(response.status, 200);
  assert.equal(ws.got.length, 1);
  assert.equal(ws.got[0].head.verified, 'slack');
  assert.equal(ws.got[0].head.path, '/hooks/eden-slack');
  assert.equal((await hit('/api/hook/slack', { method: 'POST', raw: event, headers: slackSigned('wrong', event) })).status, 401);

  // A channel nobody tied: /eden says how; an event is dropped.
  const slash = 'command=%2Feden&text=go&channel_id=C0OTHER01&team_id=T0TEAM01&user_id=U1';
  const told = await (await hit('/api/hook/slack', { method: 'POST', raw: slash, headers: slackSigned('slack-signing', slash, { type: 'application/x-www-form-urlencoded' }) })).json();
  assert.equal(told.response_type, 'ephemeral');
  assert.match(told.text, /isn’t tied/);
  assert.equal(ws.got.length, 1);

  // Someone else in the same workspace can't take a claimed channel, but can have their own.
  const other = await owner();
  const theirs = await (await hit('/api/hooks/slack/channels', { method: 'POST', token: other.mac.token, body: { team: 'T0TEAM01', channels: ['C0APP0001', 'C0OTHER01'] } })).json();
  assert.deepEqual(theirs, { channels: ['C0OTHER01'], taken: ['C0APP0001'] });
  // Letting a channel go frees it.
  await hit('/api/hooks/slack/channels', { method: 'POST', token: o.mac.token, body: { team: 'T0TEAM01', channels: ['C0WEB0002'] } });
  const now2 = await (await hit('/api/hooks/slack/channels', { method: 'POST', token: other.mac.token, body: { team: 'T0TEAM01', channels: ['C0APP0001', 'C0OTHER01'] } })).json();
  assert.deepEqual(now2.taken, []);
});

test("Slack's own URL check for the app, and an install the owner didn't allow", async () => {
  withApps();
  const check = JSON.stringify({ type: 'url_verification', challenge: 'xyz' });
  assert.deepEqual(await (await hit('/api/hook/slack', { method: 'POST', raw: check, headers: slackSigned('slack-signing', check) })).json(), { challenge: 'xyz' });
  const o = await owner();
  const started = await (await hit('/api/hooks/install', { method: 'POST', token: o.mac.token, body: { provider: 'slack' } })).json();
  const back = await hit(`/api/hooks/slack/callback?error=access_denied&state=${started.state}`);
  assert.match(await back.text(), /didn’t allow/);
  const take = await (await hit('/api/hooks/install/take', { method: 'POST', token: o.mac.token, body: { state: started.state } })).json();
  assert.equal(take.done, true);
  assert.match(take.error, /didn’t allow/);
  assert.equal((await hit(`/api/hooks/slack/callback?code=x&state=${'f'.repeat(32)}`)).status, 410);
});

test("Connect Linear: the workspace is claimed, tokens stay here and are renewed, the app's webhooks reach the Mac", async () => {
  withApps();
  const o = await owner();
  const started = await (await hit('/api/hooks/install', { method: 'POST', token: o.mac.token, body: { provider: 'linear' } })).json();
  const consent = new URL(started.url);
  assert.equal(consent.searchParams.get('actor'), 'app');
  let refreshed = 0;
  provider = (url, init) => {
    if (url === 'https://api.linear.app/oauth/token') {
      const form = new URLSearchParams(String(init.body));
      if (form.get('grant_type') === 'refresh_token') {
        refreshed += 1;
        return Response.json({ access_token: `lin-access-${refreshed + 1}`, refresh_token: `lin-refresh-${refreshed + 1}`, expires_in: 86399 });
      }
      return Response.json({ access_token: 'lin-access-1', refresh_token: 'lin-refresh-1', expires_in: 86399 });
    }
    if (url === 'https://api.linear.app/graphql') return Response.json({ data: { viewer: { id: 'app-user' }, organization: { id: 'org-1', name: 'Acme Linear' } } });
    return new Response('no', { status: 500 });
  };
  const back = await hit(`/api/hooks/linear/callback?code=abc&state=${started.state}`);
  assert.match(await back.text(), /Eden is in Acme Linear/);
  const take = await (await hit('/api/hooks/install/take', { method: 'POST', token: o.mac.token, body: { state: started.state } })).json();
  assert.deepEqual(take, { done: true, provider: 'linear', org: 'org-1', name: 'Acme Linear' });
  const token = await (await hit('/api/hooks/linear/token', { method: 'POST', token: o.mac.token, body: {} })).json();
  assert.equal(token.token, 'lin-access-1');
  assert.equal(token.viewer, 'app-user');
  assert.ok(!JSON.stringify([...o.account.ctx.storage.map.values()]).includes('lin-access-1'), 'sealed');
  // Near its end: renewed first.
  const realNow = o.account.now;
  o.account.now = () => realNow() + 86_000_000;
  const renewed = await (await hit('/api/hooks/linear/token', { method: 'POST', token: o.mac.token, body: {} })).json();
  assert.equal(renewed.token, 'lin-access-2');
  assert.equal(refreshed, 1);
  o.account.now = realNow;

  const ws = await connect(o);
  answering(o, ws, () => ({ json: { ok: true } }));
  const ticket = JSON.stringify({ action: 'update', type: 'Issue', organizationId: 'org-1', webhookTimestamp: Date.now() });
  const delivered = await hit('/api/hook/linear', { method: 'POST', raw: ticket, headers: { 'content-type': 'application/json', 'linear-signature': hmac('lin-webhook', ticket) } });
  assert.equal(delivered.status, 200);
  assert.equal(ws.got[0].head.verified, 'linear');
  assert.equal(ws.got[0].head.path, '/hooks/eden-linear');

  // Another account can't connect the same workspace.
  const other = await owner();
  const theirs = await (await hit('/api/hooks/install', { method: 'POST', token: other.mac.token, body: { provider: 'linear' } })).json();
  const refused = await hit(`/api/hooks/linear/callback?code=abc&state=${theirs.state}`);
  assert.equal(refused.status, 409);
  // Disconnecting lets it go.
  assert.equal((await hit('/api/hooks/linear', { method: 'DELETE', token: o.mac.token })).status, 204);
  assert.equal((await hit('/api/hooks/linear/token', { method: 'POST', token: o.mac.token, body: {} })).status, 404);
});

