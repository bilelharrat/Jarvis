// Eden Code's triggers through askeden.com (docs/accounts.md, "Hooks"): Slack, Linear, Sentry
// and GitHub webhooks reach the owner's Mac with no tunnel, over the line the Mac already
// holds for Eden on the web (webrelay.js, GET /api/relay/web).
//
// Two ways in:
//
// 1. A hook of the owner's own (any provider). Eden Code on a linked Mac asks for one
//    (POST /api/hooks { provider }) and gets an address, https://askeden.com/api/hook/<id>,
//    with an id of 128 random bits. The owner pastes it into their own Slack app (Eden Code
//    fills a manifest in for them), a Linear or GitHub webhook, or a Sentry integration, and
//    pastes that service's signing secret into Eden Code, which keeps it in the Keychain and
//    gives it to this hook (PUT /api/hooks/<id> { secret }). Here it's kept sealed (tokens.js
//    sealWith, under EDEN_TOKEN_KEY and the account; `hook:<account>:<id>` as associated data).
//    A delivery is checked against it (each provider's own signature, and Slack's and Linear's
//    timestamps) before it goes anywhere, then sent down that Mac's line as a request to its
//    door (/hooks/eden-slack, eden-linear, eden-sentry, eden-github); the Mac checks the
//    signature again with its own copy, and its answer goes back to the provider. Until a
//    secret is set, only Slack's URL check is answered (it carries nothing to act on).
//
// 2. Eden's own Slack and Linear apps, once the owner has made them (their ids and secrets in
//    the Worker's env: SLACK_CLIENT_ID, SLACK_CLIENT_SECRET, SLACK_SIGNING_SECRET;
//    LINEAR_CLIENT_ID, LINEAR_CLIENT_SECRET, LINEAR_WEBHOOK_SECRET). Without them, none of
//    this exists (404) and Eden Code shows way 1 only. "Add to Slack" / "Connect Linear" in
//    Eden Code: POST /api/hooks/install { provider } gives the provider's consent page (the
//    Mac opens it in the browser); its callback (GET /api/hooks/<provider>/callback) finishes
//    the install, and Eden Code picks the result up once (POST /api/hooks/install/take).
//    - Slack: the workspace's bot token goes to that Mac (its Keychain) and isn't kept here.
//      Each channel the owner ties to Eden Code is claimed for their account and Mac
//      (POST /api/hooks/slack/channels): a channel belongs to one Eden account, so people in
//      one workspace can each have their own. Slack's events and /eden for a claimed channel
//      (POST /api/hook/slack, checked with the app's signing secret) go to that Mac, marked
//      as checked here.
//    - Linear: the Linear workspace is claimed for the account (one Eden account a Linear
//      workspace). Linear's tokens last a day and need the client secret to renew, so they're
//      kept here, sealed, and the Mac asks for a current one (POST /api/hooks/linear/token).
//      The app's webhooks (POST /api/hook/linear, checked with its webhook secret) go to that Mac.
//
// The Mac may be asleep or offline: Slack hears 200 (its retries can't help, and failures
// count against the app), and /eden says so in the channel, to the one who typed it; the others
// hear 503 (Linear tries again later). Each hook counts what it missed, and Eden Code says so.
//
// Pointers from a hook id, an install's state, a Slack channel or a Linear workspace to the
// account live in Identity objects (identity.js: claim, get, forget), so they're found without
// the account's id ever being in an address. Nothing here logs a body, a secret or a token.

import { call, callIdentity, limited, subHashOf } from './index.js';
import { ApiError, hex, json, randomBytes, sameText, tokenFrom, signedOut } from './util.js';
import { openWith, sealWith } from './tokens.js';
import { hookForward, readCapped } from './webrelay.js';

export const HOOK_PROVIDERS = ['slack', 'linear', 'sentry', 'github'];
export const HOOKS = {
  body: 64 * 1024, // a delivery, at most (Eden Code's doors take 64 KB)
  secret: 512, // a signing secret's characters, at most
  perAccount: 16,
  installMs: 15 * 60_000, // an install's consent page, and its result waiting for the Mac
  slackFresh: 300, // seconds: Slack's own window
  linearFresh: 60, // seconds: Linear's
  renewMs: 10 * 60_000, // a Linear token this close to its end is renewed first
  channels: 20, // Slack channels a Mac ties to Eden Code (Eden Code's own limit)
  // For the Mac to answer: Slack wants an answer within 3 seconds, the others are patient.
  waitMs: { slack: 2500, linear: 4000, sentry: 4000, github: 8000 },
};
// The doors on the Mac (Eden Code's hook_listener names; eden_link.py HOOK_DOORS).
export const DOORS = { slack: '/hooks/eden-slack', linear: '/hooks/eden-linear', sentry: '/hooks/eden-sentry', github: '/hooks/eden-github' };
// The headers each provider's door reads; nothing else passes.
const PASS = {
  slack: ['content-type', 'x-slack-signature', 'x-slack-request-timestamp', 'x-slack-retry-num', 'x-slack-retry-reason'],
  linear: ['content-type', 'linear-signature', 'linear-delivery', 'linear-event'],
  sentry: ['content-type', 'sentry-hook-signature', 'sentry-hook-timestamp', 'sentry-hook-resource', 'request-id'],
  github: ['content-type', 'x-hub-signature-256', 'x-github-event', 'x-github-delivery', 'x-github-hook-id'],
};
const EVERY_HEADER = [...new Set(Object.values(PASS).flat())];
export const HOOK_ID = /^[0-9a-f]{32}$/;
const STATE = /^[0-9a-f]{32}$/;
const SLACK_ID = /^[A-Z0-9]{5,20}$/;
const SLACK_SCOPES = 'app_mentions:read,chat:write,commands';
const LINEAR_SCOPES = 'read,write,comments:create,app:assignable'; // (assignable: Eden is a user tickets go to; @mentions aren't acted on yet)
export const MAC_ASLEEP = 'Eden Code on that Mac is offline right now, so nothing started. Try again once it’s on.';
const NOT_TIED = 'This channel isn’t tied to anyone’s Eden Code. In Eden Code settings › Linear and Slack, add it to Slack’s channels.';
const enc = new TextEncoder();
const dec = new TextDecoder();

// ── what's set up here ──

/** Which of Eden's own apps exist on this server (their env is all there). */
export function appsOf(env) {
  return {
    slack: Boolean(env.SLACK_CLIENT_ID && env.SLACK_CLIENT_SECRET && env.SLACK_SIGNING_SECRET),
    linear: Boolean(env.LINEAR_CLIENT_ID && env.LINEAR_CLIENT_SECRET && env.LINEAR_WEBHOOK_SECRET),
  };
}

const hookUrl = (origin, id) => `${origin}/api/hook/${id}`;
const callbackUrl = (origin, provider) => `${origin}/api/hooks/${provider}/callback`;
const pointer = async (kind, key) => [kind, await subHashOf(kind, key)];

// ── signatures ──

async function hmacHex(secret, bytes) {
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await crypto.subtle.sign('HMAC', key, bytes));
}

function joined(head, bytes) {
  const out = new Uint8Array(head.byteLength + bytes.byteLength);
  out.set(head, 0);
  out.set(bytes, head.byteLength);
  return out;
}

function jsonOf(bytes) {
  try {
    return JSON.parse(dec.decode(bytes));
  } catch {
    return null;
  }
}

/**
 * Whether a delivery is the provider's own: Slack's v0 signature over its timestamp and body
 * (the timestamp within HOOKS.slackFresh), Linear's HMAC of the body (its webhookTimestamp within
 * HOOKS.linearFresh), Sentry's HMAC of the body with the integration's client secret, GitHub's
 * sha256= HMAC of the body. `headers`: lower-case names to values.
 */
export async function signedBy(provider, secret, body, headers, now = Date.now()) {
  if (!secret || typeof secret !== 'string') return false;
  const said = (name) => String(headers[name] || '').trim();
  if (provider === 'slack') {
    const stamp = said('x-slack-request-timestamp');
    if (!/^\d{1,12}$/.test(stamp) || Math.abs(now / 1000 - Number(stamp)) > HOOKS.slackFresh) return false;
    const expected = `v0=${await hmacHex(secret, joined(enc.encode(`v0:${stamp}:`), body))}`;
    return sameText(said('x-slack-signature').toLowerCase(), expected);
  }
  if (provider === 'linear') {
    if (!sameText(said('linear-signature').toLowerCase(), await hmacHex(secret, body))) return false;
    const stamp = Number(jsonOf(body)?.webhookTimestamp);
    return Number.isFinite(stamp) && Math.abs(now - stamp) <= HOOKS.linearFresh * 1000;
  }
  if (provider === 'sentry') return sameText(said('sentry-hook-signature').toLowerCase(), await hmacHex(secret, body));
  if (provider === 'github') return sameText(said('x-hub-signature-256').toLowerCase(), `sha256=${await hmacHex(secret, body)}`);
  return false;
}

/** Slack's URL check ({ type: url_verification, challenge }): its challenge, else null. */
function slackChallenge(body, headers) {
  if (/form-urlencoded/i.test(headers['content-type'] || '')) return null;
  const payload = jsonOf(body);
  if (!payload || payload.type !== 'url_verification' || typeof payload.challenge !== 'string') return null;
  return payload.challenge.slice(0, 200);
}

function picked(source, names) {
  const out = {};
  for (const name of names) {
    const value = source.get(name);
    if (value && value.length <= 500) out[name] = value;
  }
  return out;
}

// What the Worker hands the account's object: the delivery's headers as x-eden-h-<name>.
const carried = (headers) => Object.fromEntries(Object.entries(headers).map(([k, v]) => [`x-eden-h-${k}`, v]));
const uncarried = (request, names) => {
  const out = {};
  for (const name of names) {
    const value = request.headers.get(`x-eden-h-${name}`);
    if (value) out[name] = value;
  }
  return out;
};

// ── the Worker: deliveries (no session, no Origin: a provider's server) ──

const accountStub = (env, id) => env.ACCOUNTS.get(env.ACCOUNTS.idFromName(id));

/** POST /api/hook/<id>, /api/hook/slack, /api/hook/linear. */
export async function hookIn(request, env, ctx, path) {
  try {
    if (!env.ACCOUNTS || !env.IDENTITIES) throw new ApiError(503, 'not_set_up', 'Hooks are not set up here yet.');
    if (request.method !== 'POST') throw new ApiError(405, 'method', 'A hook takes POST.');
    if (request.headers.get('origin')) throw new ApiError(403, 'forbidden', 'Hooks come from servers, not web pages.');
    const name = path.slice('/api/hook/'.length);
    if (name === 'slack') return await slackApp(request, env);
    if (name === 'linear') return await linearApp(request, env);
    if (!HOOK_ID.test(name)) throw new ApiError(404, 'not_found', 'No such hook.');
    await limited(env, 'HOOK_RATE', `hook:${name}`);
    const found = await callIdentity(env, ...(await pointer('hook', name)), 'get');
    if (!found.account_id) throw new ApiError(404, 'not_found', 'No such hook.');
    const body = await readCapped(request, HOOKS.body);
    const headers = { 'x-eden-hook': name, ...carried(picked(request.headers, EVERY_HEADER)) };
    return await accountStub(env, found.account_id).fetch('https://account/hook-deliver', { method: 'POST', headers, body });
  } catch (error) {
    if (error instanceof ApiError) return error.response();
    throw error;
  }
}

/** Slack's events, /eden and its buttons for Eden's own app: to the Mac whose channel it is. */
async function slackApp(request, env) {
  if (!appsOf(env).slack) throw new ApiError(404, 'not_found', 'No such hook.');
  await limited(env, 'HOOK_RATE', 'app:slack');
  const body = await readCapped(request, HOOKS.body);
  const headers = picked(request.headers, PASS.slack);
  if (!(await signedBy('slack', env.SLACK_SIGNING_SECRET, body, headers))) throw new ApiError(401, 'bad_signature', 'That isn’t signed by Slack.');
  const challenge = slackChallenge(body, headers);
  if (challenge !== null) return json({ challenge });
  let team = '';
  let channel = '';
  let slash = false;
  if (/form-urlencoded/i.test(headers['content-type'] || '')) {
    const fields = new URLSearchParams(dec.decode(body));
    const payload = fields.get('payload'); // a button or a shortcut
    if (payload) {
      const p = jsonOf(enc.encode(payload)) || {};
      team = String(p.team?.id || '');
      channel = String(p.channel?.id || '');
    } else {
      slash = true;
      team = fields.get('team_id') || '';
      channel = fields.get('channel_id') || '';
    }
  } else {
    const payload = jsonOf(body);
    if (!payload || payload.type !== 'event_callback') return json({ ok: true });
    team = String(payload.team_id || '');
    channel = String(payload.event?.channel || '');
  }
  const quiet = slash ? json({ response_type: 'ephemeral', text: NOT_TIED }) : json({ ok: true });
  if (!SLACK_ID.test(team) || !SLACK_ID.test(channel)) return quiet;
  const found = await callIdentity(env, ...(await pointer('slackchan', `${team}:${channel}`)), 'get');
  if (!found.account_id) return quiet;
  return accountStub(env, found.account_id).fetch('https://account/hook-app-deliver', {
    method: 'POST',
    headers: { 'x-eden-app': 'slack', 'x-eden-route': `${team}:${channel}`, ...carried(headers) },
    body,
  });
}

/** Linear's webhooks for Eden's own app: to the Mac of the account that connected that workspace. */
async function linearApp(request, env) {
  if (!appsOf(env).linear) throw new ApiError(404, 'not_found', 'No such hook.');
  await limited(env, 'HOOK_RATE', 'app:linear');
  const body = await readCapped(request, HOOKS.body);
  const headers = picked(request.headers, PASS.linear);
  if (!(await signedBy('linear', env.LINEAR_WEBHOOK_SECRET, body, headers))) throw new ApiError(401, 'bad_signature', 'That isn’t signed by Linear.');
  const org = String(jsonOf(body)?.organizationId || '');
  if (!org || org.length > 100) return json({ ok: true });
  const found = await callIdentity(env, ...(await pointer('linearorg', org)), 'get');
  if (!found.account_id) return json({ ok: true }); // a workspace that disconnected: nothing to do
  return accountStub(env, found.account_id).fetch('https://account/hook-app-deliver', {
    method: 'POST',
    headers: { 'x-eden-app': 'linear', 'x-eden-route': org, ...carried(headers) },
    body,
  });
}

// ── the Worker: Eden Code's own calls (a linked Mac's token) ──

function macToken(request) {
  const token = tokenFrom(request);
  if (!token) throw signedOut();
  return token;
}

/** /api/hooks…: the hooks of the Mac that asks, installs, Slack's channels, Linear's token. */
export async function hooksApi(request, env, ctx, path) {
  const method = request.method;
  const origin = new URL(request.url).origin;
  const callback = /^\/hooks\/(slack|linear)\/callback$/.exec(path);
  if (callback && method === 'GET') return installed(request, env, callback[1], origin);
  const token = macToken(request);
  const as = (op, body = {}) => call(env, token.account, op, body, token);
  if (path === '/hooks' && method === 'GET') {
    const listed = await as('hook-list');
    return json({ ...listed, hooks: listed.hooks.map((h) => ({ ...h, url: hookUrl(origin, h.id) })), apps: appsOf(env) });
  }
  if (path === '/hooks' && method === 'POST') {
    await limited(env, 'API_RATE', token.account);
    const asked = await readBody(request);
    const made = await as('hook-make', { provider: asked.provider, fresh: asked.fresh === true });
    if (made.dropped) await callIdentity(env, ...(await pointer('hook', made.dropped)), 'forget', { account_id: token.account });
    if (made.made) await callIdentity(env, ...(await pointer('hook', made.hook.id)), 'claim', { account_id: token.account });
    return json({ hook: { ...made.hook, url: hookUrl(origin, made.hook.id) } });
  }
  const one = /^\/hooks\/([0-9a-f]{32})$/.exec(path);
  if (one && method === 'PUT') {
    const asked = await readBody(request);
    return json({ hook: await as('hook-secret', { id: one[1], secret: asked.secret }) });
  }
  if (one && method === 'DELETE') {
    await as('hook-drop', { id: one[1] });
    await callIdentity(env, ...(await pointer('hook', one[1])), 'forget', { account_id: token.account });
    return new Response(null, { status: 204 });
  }
  if (path === '/hooks/install' && method === 'POST') {
    const { provider } = await readBody(request);
    if (provider !== 'slack' && provider !== 'linear') throw new ApiError(400, 'bad_request', 'Eden has apps for Slack and Linear.');
    if (!appsOf(env)[provider]) throw new ApiError(404, 'no_app', `Eden’s ${provider === 'slack' ? 'Slack' : 'Linear'} app isn’t ready yet. Use your own for now.`);
    await limited(env, 'AUTH_RATE', `hookinstall:${token.account}`);
    const { state } = await as('hook-install-start', { provider });
    await callIdentity(env, ...(await pointer('hookstate', state)), 'claim', { account_id: token.account });
    return json({ state, url: consentUrl(env, provider, origin, state) });
  }
  if (path === '/hooks/install/take' && method === 'POST') {
    const { state } = await readBody(request);
    const taken = await as('hook-install-take', { state });
    if (taken.done && STATE.test(String(state))) await callIdentity(env, ...(await pointer('hookstate', state)), 'forget', { account_id: token.account });
    return json(taken);
  }
  if (path === '/hooks/slack/channels' && method === 'POST') return json(await slackChannels(env, token, await readBody(request)));
  if (path === '/hooks/linear/token' && method === 'POST') return json(await as('hook-linear-token'));
  if (path === '/hooks/linear' && method === 'DELETE') {
    const { org } = await as('hook-linear-drop');
    if (org) await callIdentity(env, ...(await pointer('linearorg', org)), 'forget', { account_id: token.account });
    return new Response(null, { status: 204 });
  }
  throw new ApiError(404, 'not_found', 'No such thing.');
}

async function readBody(request) {
  const text = await request.text();
  if (text.length > 8192) throw new ApiError(413, 'too_big', 'That’s too big.');
  try {
    const value = text ? JSON.parse(text) : {};
    return value && typeof value === 'object' ? value : {};
  } catch {
    throw new ApiError(400, 'bad_request', 'Send JSON.');
  }
}

function consentUrl(env, provider, origin, state) {
  if (provider === 'slack') {
    const q = new URLSearchParams({ client_id: env.SLACK_CLIENT_ID, scope: SLACK_SCOPES, redirect_uri: callbackUrl(origin, 'slack'), state });
    return `https://slack.com/oauth/v2/authorize?${q}`;
  }
  const q = new URLSearchParams({ client_id: env.LINEAR_CLIENT_ID, redirect_uri: callbackUrl(origin, 'linear'), response_type: 'code', scope: LINEAR_SCOPES, actor: 'app', state, prompt: 'consent' });
  return `https://linear.app/oauth/authorize?${q}`;
}

/**
 * Slack's channels this Mac ties to Eden Code, claimed for the account: { channels, taken }
 * (taken: those another Eden account has). The ones it no longer lists are let go.
 */
async function slackChannels(env, token, asked) {
  if (!appsOf(env).slack) throw new ApiError(404, 'no_app', 'Eden’s Slack app isn’t ready yet.');
  const team = String(asked.team || '');
  if (!SLACK_ID.test(team)) throw new ApiError(400, 'bad_request', 'Which Slack workspace?');
  const wanted = [...new Set((Array.isArray(asked.channels) ? asked.channels : []).map((c) => String(c).toUpperCase()))].filter((c) => SLACK_ID.test(c)).slice(0, HOOKS.channels);
  const before = await call(env, token.account, 'hook-slack-routes', { team }, token);
  const kept = [];
  const taken = [];
  for (const channel of wanted) {
    try {
      await callIdentity(env, ...(await pointer('slackchan', `${team}:${channel}`)), 'claim', { account_id: token.account });
      kept.push(channel);
    } catch (error) {
      if (error instanceof ApiError && error.status === 409) taken.push(channel);
      else throw error;
    }
  }
  for (const channel of before.channels || []) {
    if (!kept.includes(channel)) await callIdentity(env, ...(await pointer('slackchan', `${team}:${channel}`)), 'forget', { account_id: token.account });
  }
  await call(env, token.account, 'hook-slack-routes-set', { team, channels: kept }, token);
  return { channels: kept, taken };
}

// ── the Worker: the consent page's way back (a browser, no session) ──

function page(title, words, status = 200) {
  const esc = (s) => String(s).replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>${esc(title)}</title><style>body{font:16px/1.5 -apple-system,system-ui,sans-serif;max-width:34rem;margin:15vh auto;padding:0 1.5rem;color:#1d1d1f}h1{font-size:1.4rem}@media (prefers-color-scheme:dark){body{background:#111;color:#eee}}</style></head><body><h1>${esc(title)}</h1><p>${esc(words)}</p></body></html>`;
  return new Response(html, {
    status,
    headers: {
      'content-type': 'text/html; charset=utf-8',
      'cache-control': 'no-store',
      'content-security-policy': "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
      'referrer-policy': 'no-referrer',
      'x-content-type-options': 'nosniff',
    },
  });
}

const BACK = 'You can close this tab and go back to Eden Code.';

async function installed(request, env, provider, origin) {
  const url = new URL(request.url);
  const state = url.searchParams.get('state') || '';
  const code = url.searchParams.get('code') || '';
  const name = provider === 'slack' ? 'Slack' : 'Linear';
  try {
    if (!appsOf(env)[provider]) return page('Not set up', `Eden’s ${name} app isn’t ready on this server yet.`, 404);
    await limited(env, 'AUTH_RATE', `hookcb:${provider}`);
    if (!STATE.test(state)) return page('That link is broken', `Start again from Eden Code: Settings › Linear and Slack › ${provider === 'slack' ? 'Add to Slack' : 'Connect Linear'}.`, 400);
    const found = await callIdentity(env, ...(await pointer('hookstate', state)), 'get');
    if (!found.account_id) return page('That link ran out', `Start again from Eden Code: Settings › Linear and Slack.`, 410);
    const say = (result) => call(env, found.account_id, 'hook-install-done', { state, provider, ...result });
    if (url.searchParams.get('error') || !code) {
      await say({ error: 'You didn’t allow it, so nothing changed.' });
      return page(`${name} wasn’t connected`, `You didn’t allow it, so nothing changed. ${BACK}`);
    }
    if (provider === 'slack') {
      const got = await slackExchange(env, code, origin);
      await say({ result: { team: got.team, team_name: got.team_name, bot_user: got.bot_user, token: got.token } });
      return page(`Eden is in ${got.team_name || 'your Slack'}`, `Tie channels to your projects in Eden Code: Settings › Linear and Slack. ${BACK}`);
    }
    const got = await linearExchange(env, code, origin);
    try {
      await callIdentity(env, ...(await pointer('linearorg', got.org)), 'claim', { account_id: found.account_id });
    } catch (error) {
      if (!(error instanceof ApiError && error.status === 409)) throw error;
      await say({ error: 'That Linear workspace is already connected to another Eden account.' });
      return page('Already connected', `That Linear workspace is connected to another Eden account. Its owner can disconnect it in Eden Code first. ${BACK}`, 409);
    }
    await say({ result: { org: got.org, org_name: got.org_name, viewer: got.viewer }, tokens: got.tokens });
    return page(`Eden is in ${got.org_name || 'your Linear'}`, `Assign a ticket to Eden in Linear, or give it your label, and Eden Code starts on it. ${BACK}`);
  } catch (error) {
    if (error instanceof ApiError) return page(`${name} wasn’t connected`, `${error.message} ${BACK}`, error.status >= 400 && error.status < 600 ? error.status : 502);
    throw error;
  }
}

async function slackExchange(env, code, origin) {
  const form = new URLSearchParams({ client_id: env.SLACK_CLIENT_ID, client_secret: env.SLACK_CLIENT_SECRET, code, redirect_uri: callbackUrl(origin, 'slack') });
  let got;
  try {
    const response = await fetch('https://slack.com/api/oauth.v2.access', { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: form });
    got = await response.json();
  } catch {
    throw new ApiError(502, 'slack_down', 'Couldn’t reach Slack. Try again in a minute.');
  }
  if (!got || got.ok !== true || typeof got.access_token !== 'string' || !SLACK_ID.test(String(got.team?.id || ''))) {
    throw new ApiError(502, 'slack_said_no', 'Slack didn’t finish adding Eden. Try again.');
  }
  return { token: got.access_token, team: got.team.id, team_name: String(got.team.name || '').slice(0, 100), bot_user: String(got.bot_user_id || '').slice(0, 30) };
}

async function linearExchange(env, code, origin) {
  const form = new URLSearchParams({ code, redirect_uri: callbackUrl(origin, 'linear'), client_id: env.LINEAR_CLIENT_ID, client_secret: env.LINEAR_CLIENT_SECRET, grant_type: 'authorization_code' });
  let tokens;
  try {
    const response = await fetch('https://api.linear.app/oauth/token', { method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' }, body: form });
    tokens = response.ok ? await response.json() : null;
  } catch {
    throw new ApiError(502, 'linear_down', 'Couldn’t reach Linear. Try again in a minute.');
  }
  if (!tokens || typeof tokens.access_token !== 'string') throw new ApiError(502, 'linear_said_no', 'Linear didn’t finish connecting Eden. Try again.');
  const who = await linearAsk(tokens.access_token, 'query { viewer { id } organization { id name } }');
  const org = String(who.organization?.id || '');
  if (!org) throw new ApiError(502, 'linear_said_no', 'Linear didn’t say which workspace this is.');
  return {
    org,
    org_name: String(who.organization?.name || '').slice(0, 100),
    viewer: String(who.viewer?.id || '').slice(0, 100),
    tokens: tokenSet(tokens, Date.now()),
  };
}

async function linearAsk(token, query) {
  try {
    const response = await fetch('https://api.linear.app/graphql', { method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' }, body: JSON.stringify({ query }) });
    const got = response.ok ? await response.json() : null;
    if (got && got.data) return got.data;
  } catch {
    // below
  }
  throw new ApiError(502, 'linear_down', 'Couldn’t reach Linear. Try again in a minute.');
}

const tokenSet = (t, now) => ({ access: t.access_token, refresh: typeof t.refresh_token === 'string' ? t.refresh_token : '', expires: now + (Number(t.expires_in) > 0 ? Number(t.expires_in) * 1000 : 86_400_000) });

// ── in the account's object ──

const accountIdOf = async (account) => (await account.storage.get('account'))?.id || '';
const sealHook = async (account, id, value) => sealWith(account.env, `account:${await accountIdOf(account)}`, `hook:${await accountIdOf(account)}:${id}`, value);
const openHook = async (account, id, sealed) => openWith(account.env, `account:${await accountIdOf(account)}`, `hook:${await accountIdOf(account)}:${id}`, sealed);

function shown(hook) {
  return {
    id: hook.id,
    provider: hook.provider,
    has_secret: Boolean(hook.sealed),
    created: hook.created,
    last_at: hook.last_at || null,
    last_status: hook.last_status || null,
    missed: hook.missed || 0,
  };
}

/** The hook ops (account.js): the Worker's own (deliveries, an install's result) and a Mac's. */
export async function hookOp(account, op, request) {
  try {
    if (op === 'hook-deliver') return await deliver(account, request);
    if (op === 'hook-app-deliver') return await appDeliver(account, request);
    const body = await request.json().catch(() => ({}));
    if (op === 'hook-install-done') return json(await installDone(account, body));
    const device = await account.authenticate(request);
    if (device.kind !== 'mac' || device.grant) throw new ApiError(403, 'forbidden', 'Only Eden Code on a linked Mac sets up its hooks.');
    if (op === 'hook-list') return json(await list(account, device));
    if (op === 'hook-make') return json(await make(account, device, body));
    if (op === 'hook-secret') return json(await setSecret(account, device, body));
    if (op === 'hook-drop') return json(await drop(account, device, body));
    if (op === 'hook-install-start') return json(await installStart(account, device, body));
    if (op === 'hook-install-take') return json(await installTake(account, device, body));
    if (op === 'hook-slack-routes') return json({ channels: (await slackRoutes(account, device, String(body.team || ''))).map((r) => r.channel) });
    if (op === 'hook-slack-routes-set') return json(await slackRoutesSet(account, device, body));
    if (op === 'hook-linear-token') return json(await linearToken(account, device));
    if (op === 'hook-linear-drop') return json(await linearDrop(account));
    throw new ApiError(404, 'not_found', 'No such thing.');
  } catch (error) {
    if (error instanceof ApiError) return error.response();
    throw error;
  }
}

async function list(account, device) {
  const hooks = [...(await account.storage.list({ prefix: 'hook:' })).values()].filter((h) => h.mac === device.id).map(shown);
  const teams = [...(await account.storage.list({ prefix: 'hookslackteam:' })).values()].filter((t) => t.mac === device.id).map((t) => ({ team: t.team, name: t.name }));
  const linear = await account.storage.get('hooklinear');
  return { hooks, slack: teams, linear: linear && linear.mac === device.id ? { org: linear.org, name: linear.name } : null };
}

async function make(account, device, { provider, fresh }) {
  if (!HOOK_PROVIDERS.includes(provider)) throw new ApiError(400, 'bad_request', 'A hook is for Slack, Linear, Sentry or GitHub.');
  const all = [...(await account.storage.list({ prefix: 'hook:' })).values()];
  const mine = all.find((h) => h.mac === device.id && h.provider === provider);
  if (mine && !fresh) return { hook: shown(mine), made: false };
  if (!mine && all.length >= HOOKS.perAccount) throw new ApiError(409, 'too_many', 'This account has as many hooks as it can. Remove one in Eden Code first.');
  const id = hex(randomBytes(16));
  // A new address keeps the secret (the provider's app is the same; only where it sends changes).
  const hook = { id, provider, mac: device.id, sealed: null, created: account.now() };
  if (mine?.sealed) {
    const old = await openHook(account, mine.id, mine.sealed);
    if (old?.secret) hook.sealed = await sealHook(account, id, { secret: old.secret });
  }
  await account.storage.put(`hook:${id}`, hook);
  if (mine) await account.storage.delete(`hook:${mine.id}`);
  return { hook: shown(hook), made: true, dropped: mine ? mine.id : null };
}

async function mineOr404(account, device, id) {
  const hook = HOOK_ID.test(String(id || '')) ? await account.storage.get(`hook:${id}`) : null;
  if (!hook || hook.mac !== device.id) throw new ApiError(404, 'not_found', 'No such hook on this Mac.');
  return hook;
}

async function setSecret(account, device, { id, secret }) {
  const hook = await mineOr404(account, device, id);
  const text = typeof secret === 'string' ? secret.trim() : '';
  if (text.length > HOOKS.secret || /[\s\u0000-\u001f]/.test(text)) throw new ApiError(400, 'bad_request', 'That doesn’t look like a signing secret.');
  hook.sealed = text ? await sealHook(account, hook.id, { secret: text }) : null;
  await account.storage.put(`hook:${hook.id}`, hook);
  return shown(hook);
}

async function drop(account, device, { id }) {
  const hook = await mineOr404(account, device, id);
  await account.storage.delete(`hook:${hook.id}`);
  return {};
}

// A delivery's way to its Mac, and the provider's answer.

async function note(account, hook, status, missed = false) {
  const now = await account.storage.get(`hook:${hook.id}`);
  if (!now) return;
  await account.storage.put(`hook:${hook.id}`, { ...now, last_at: account.now(), last_status: status, missed: (now.missed || 0) + (missed ? 1 : 0) });
}

/** What the provider hears when the Mac can't answer (asleep, offline, or an Eden Code without hooks). */
function asleep(provider, headers) {
  if (provider === 'slack') {
    return /form-urlencoded/i.test(headers['content-type'] || '') ? json({ response_type: 'ephemeral', text: MAC_ASLEEP }) : json({ ok: true, offline: true });
  }
  return json({ error: 'The Mac this hook goes to is offline. Try again later.', code: 'mac_offline' }, 503, { 'retry-after': '300' });
}

async function toMac(account, { mac, provider, hook, headers, body, verified }) {
  if (!(await account.storage.get(`dev:${mac}`))) return { gone: true, response: json({ error: 'This hook’s Mac was unlinked from its account.', code: 'gone' }, 410) };
  const answer = await hookForward(account, mac, { hook, path: DOORS[provider], headers, body, verified, wait: HOOKS.waitMs[provider] });
  if (answer.headers.get('x-eden-relay') === 'error') {
    const problem = await answer.json().catch(() => ({}));
    if (['mac_offline', 'needs_update', 'mac_timeout', 'slow_down'].includes(problem.code)) return { missed: true, response: asleep(provider, headers) };
    return { response: json({ error: 'The Mac couldn’t take that.', code: 'mac_error' }, 502) };
  }
  const bytes = new Uint8Array(await answer.arrayBuffer());
  const type = answer.headers.get('content-type') || '';
  return { status: answer.status, response: new Response(bytes, { status: answer.status, headers: { 'content-type': /^application\/json\b/i.test(type) ? type : 'application/json', 'cache-control': 'no-store' } }) };
}

async function deliver(account, request) {
  const id = request.headers.get('x-eden-hook') || '';
  const hook = HOOK_ID.test(id) ? await account.storage.get(`hook:${id}`) : null;
  if (!hook) throw new ApiError(404, 'not_found', 'No such hook.');
  const body = new Uint8Array(await request.arrayBuffer());
  if (body.byteLength > HOOKS.body) throw new ApiError(413, 'too_big', 'At most 64 KB.');
  const headers = uncarried(request, PASS[hook.provider]);
  const opened = hook.sealed ? await openHook(account, hook.id, hook.sealed) : null;
  const secret = opened?.secret || '';
  const challenge = hook.provider === 'slack' ? slackChallenge(body, headers) : null;
  if (!secret) {
    // Slack checks the address as soon as the app is made, before its secret can be pasted.
    if (challenge !== null) return json({ challenge });
    await note(account, hook, 401);
    throw new ApiError(401, 'no_secret', 'Paste this service’s signing secret in Eden Code first.');
  }
  if (!(await signedBy(hook.provider, secret, body, headers, account.now()))) {
    await note(account, hook, 401);
    throw new ApiError(401, 'bad_signature', 'That isn’t signed with this hook’s secret.');
  }
  if (challenge !== null) return json({ challenge });
  const out = await toMac(account, { mac: hook.mac, provider: hook.provider, hook: hook.id, headers, body, verified: null });
  await note(account, hook, out.status || (out.missed ? 0 : out.response.status), out.missed);
  return out.response;
}

/** A delivery to Eden's own app, checked by the Worker: to the Mac that claimed its channel or workspace. */
async function appDeliver(account, request) {
  const app = request.headers.get('x-eden-app');
  const route = request.headers.get('x-eden-route') || '';
  const body = new Uint8Array(await request.arrayBuffer());
  if (app !== 'slack' && app !== 'linear') throw new ApiError(404, 'not_found', 'No such hook.');
  const headers = uncarried(request, PASS[app]);
  let mac = null;
  if (app === 'slack') {
    const [team, channel] = route.split(':');
    mac = (await account.storage.get(`hookslack:${team}:${channel}`))?.mac || null;
  } else {
    const linear = await account.storage.get('hooklinear');
    if (linear && linear.org === route) {
      mac = linear.mac;
      const payload = jsonOf(body);
      if (payload?.type === 'OAuthApp' && payload?.action === 'revoked') {
        await account.storage.delete('hooklinear'); // the workspace took Eden out: its tokens go too
        return json({ ok: true });
      }
    }
  }
  if (!mac) return app === 'slack' && /form-urlencoded/i.test(headers['content-type'] || '') ? json({ response_type: 'ephemeral', text: NOT_TIED }) : json({ ok: true });
  const out = await toMac(account, { mac, provider: app, hook: `app:${app}`, headers, body, verified: app });
  return out.response;
}

// Installs of Eden's own apps.

async function installStart(account, device, { provider }) {
  for (const [key, held] of await account.storage.list({ prefix: 'hookinst:' })) {
    if (held.until <= account.now() || (held.mac === device.id && held.provider === provider)) await account.storage.delete(key);
  }
  const state = hex(randomBytes(16));
  await account.storage.put(`hookinst:${state}`, { provider, mac: device.id, until: account.now() + HOOKS.installMs });
  return { state };
}

async function installDone(account, { state, provider, result, tokens, error }) {
  const held = STATE.test(String(state || '')) ? await account.storage.get(`hookinst:${state}`) : null;
  if (!held || held.until <= account.now() || held.provider !== provider) throw new ApiError(410, 'gone', 'That install ran out. Start again from Eden Code.');
  if (error) {
    await account.storage.put(`hookinst:${state}`, { ...held, error: String(error).slice(0, 300) });
    return {};
  }
  if (provider === 'slack') {
    // The bot token waits here, sealed, for its Mac to take it once; then only the Mac has it.
    const sealed = await sealHook(account, `install:${state}`, result);
    await account.storage.put(`hookinst:${state}`, { ...held, sealed, until: account.now() + HOOKS.installMs });
    await account.storage.put(`hookslackteam:${result.team}`, { team: result.team, name: result.team_name, mac: held.mac, at: account.now() });
    return {};
  }
  const before = await account.storage.get('hooklinear');
  await account.storage.put('hooklinear', {
    org: result.org,
    name: result.org_name,
    viewer: result.viewer,
    mac: held.mac,
    sealed: await sealHook(account, 'linear', tokens),
    at: account.now(),
    replaced: before && before.org !== result.org ? before.org : null,
  });
  await account.storage.put(`hookinst:${state}`, { ...held, done: { provider, org: result.org, name: result.org_name } });
  return {};
}

async function installTake(account, device, { state }) {
  const held = STATE.test(String(state || '')) ? await account.storage.get(`hookinst:${state}`) : null;
  if (!held || held.mac !== device.id || held.until <= account.now()) {
    if (held) await account.storage.delete(`hookinst:${state}`);
    return { done: true, error: 'That install ran out. Start again.' };
  }
  if (held.error) {
    await account.storage.delete(`hookinst:${state}`);
    return { done: true, error: held.error };
  }
  if (held.sealed) {
    const result = await openHook(account, `install:${state}`, held.sealed);
    await account.storage.delete(`hookinst:${state}`);
    if (!result) return { done: true, error: 'That install couldn’t be read. Start again.' };
    return { done: true, provider: 'slack', team: result.team, name: result.team_name, bot_user: result.bot_user, token: result.token };
  }
  if (held.done) {
    await account.storage.delete(`hookinst:${state}`);
    return { done: true, ...held.done };
  }
  return { done: false };
}

async function slackRoutes(account, device, team) {
  if (!SLACK_ID.test(team)) return [];
  return [...(await account.storage.list({ prefix: `hookslack:${team}:` })).values()].filter((r) => r.mac === device.id);
}

async function slackRoutesSet(account, device, { team, channels }) {
  if (!SLACK_ID.test(String(team || ''))) throw new ApiError(400, 'bad_request', 'Which Slack workspace?');
  const keep = new Set((Array.isArray(channels) ? channels : []).filter((c) => SLACK_ID.test(String(c))));
  for (const route of await slackRoutes(account, device, team)) {
    if (!keep.has(route.channel)) await account.storage.delete(`hookslack:${team}:${route.channel}`);
  }
  for (const channel of keep) await account.storage.put(`hookslack:${team}:${channel}`, { team, channel, mac: device.id });
  return { channels: [...keep] };
}

/** A Linear token for the Mac that connected the workspace, renewed when it's near its end. */
async function linearToken(account, device) {
  const held = await account.storage.get('hooklinear');
  if (!held || held.mac !== device.id) throw new ApiError(404, 'not_connected', 'Linear isn’t connected to Eden on this Mac.');
  const tokens = await openHook(account, 'linear', held.sealed);
  if (!tokens) throw new ApiError(409, 'linear_gone', 'Connect Linear again.');
  if (tokens.expires - account.now() > HOOKS.renewMs) return { token: tokens.access, expires: tokens.expires, org: held.org, viewer: held.viewer };
  // One renewal at a time (Linear's refresh token is good for one use).
  account.linearRenewing ??= renew(account, held, tokens).finally(() => {
    account.linearRenewing = null;
  });
  const fresh = await account.linearRenewing;
  return { token: fresh.access, expires: fresh.expires, org: held.org, viewer: held.viewer };
}

async function renew(account, held, tokens) {
  const env = account.env;
  if (!tokens.refresh || !env.LINEAR_CLIENT_ID || !env.LINEAR_CLIENT_SECRET) throw new ApiError(409, 'linear_gone', 'Connect Linear again.');
  let got = null;
  let status = 0;
  try {
    const response = await fetch('https://api.linear.app/oauth/token', {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'refresh_token', refresh_token: tokens.refresh, client_id: env.LINEAR_CLIENT_ID, client_secret: env.LINEAR_CLIENT_SECRET }),
    });
    status = response.status;
    got = response.ok ? await response.json() : null;
  } catch {
    throw new ApiError(502, 'linear_down', 'Couldn’t reach Linear. Try again in a minute.');
  }
  if (!got || typeof got.access_token !== 'string') {
    if (status === 400 || status === 401) {
      await account.storage.delete('hooklinear');
      throw new ApiError(409, 'linear_gone', 'Linear let Eden go. Connect Linear again.');
    }
    throw new ApiError(502, 'linear_down', 'Linear didn’t renew Eden’s access. Try again in a minute.');
  }
  const next = tokenSet({ refresh_token: tokens.refresh, ...got }, account.now());
  await account.storage.put('hooklinear', { ...held, sealed: await sealHook(account, 'linear', next) });
  return next;
}

async function linearDrop(account) {
  const held = await account.storage.get('hooklinear');
  await account.storage.delete('hooklinear');
  return { org: held ? held.org : null };
}
