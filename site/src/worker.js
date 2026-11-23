// askeden.com: Eden (the routed chat), Eden's site (Eden Secretary and Eden Messenger) and the
// Eden Secretary download, on Cloudflare (the whole domain; the old Eden site on Vercel is no
// longer shown there).
//
//   /                        Eden for a signed-in browser, else the landing page below, with
//                            "Sign in to Eden" (eden/pages.js)
//   /signin                  Eden's sign-in page (Apple, Google, a passkey, a code the iPhone approves)
//   /privacy, /terms         the Privacy Policy and Terms of Service (eden/pages.js)
//   /help, /help/…           Help: the FAQ, signed out too (eden/help.js, via eden/pages.js)
//   /accuracy                how often AI makes things up: the chart and its method, signed out too (eden/pages.js)
//   POST /api/help/ask       Ask Help, grounded in the FAQ (eden/help.js)
//   /<Eden's files>, /signin/…, /artifact/<id>   the same (eden/pages.js)
//   /p/<id>                  a published Eden page (accounts/published.js, via eden/pages.js)
//   /download, /jarvis       the Eden Code and Eden Secretary landing page (./public/jarvis/index.html; Messenger hidden for now)
//   /jarvis/…               its images
//   /download/mac            Ask Eden for Mac (beta): a redirect to the GitHub release ask-eden-v<version> (ASK_EDEN_TAG)
//   /download/windows, /eden-code/windows, /jarvis/windows, /daredevil/windows, /jarvis/daredevil
//                            the Windows installers (beta, unsigned): redirects to GitHub pre-releases in the Eden Secretary repo (WINDOWS, below)
//   /windows/latest.json     their versions and sizes, for the page
//   /daredevil               Eden Daredevil's page: what it is, the download, the quick-start guide (./public/daredevil/index.html)
//   /downloads/ask-eden/release.json   its update feed (Squirrel.Mac JSON), read from the same release
//   /jarvis/download         the latest disk image, from R2 (resumable: Range requests)
//   /latest.json, /jarvis/latest.json   its version, size and file name, for the page
//   /eden-code/download, /jarvis/iphone, /messenger/download, /messenger/iphone   the other apps (SOON, below)
//   /messenger, /messenger/…   Eden Messenger itself, at messenger.askeden.com (MESSENGER)
//   POST /api/voice         the Eden Secretary voice for copies without a Fish Audio key of their own
//   POST /api/chat/voice    the same for Eden's Read aloud and talk mode, on the signed-in browser's account
//   /api/web/…              signing a browser in to Eden (eden/session.js)
//   /api/chat/browser       the browser panel's cloud browser, a WebSocket (browser/api.js, browser/session.js)
//   /api/chat/…, /api/route hosted Eden (eden/chat.js)
//   /eden/connect, /api/eden/…   @Eden for Eden Messenger: connect, then ask (eden/ask.js)
//   POST /api/stripe/webhook   Stripe's events for Plus bought on the web (eden/billing.js); nothing else under /api/stripe
//   POST /api/hook/<id>, /api/hook/slack, /api/hook/linear   webhooks for Eden Code's triggers (accounts/hooks.js)
//   /api/…                  Eden Secretary accounts (accounts/index.js, docs/accounts.md)
//   anything else           back to /
//
// Every /api request that changes something, and the relay's WebSocket upgrade, is refused
// when a browser sends it from another origin (the apps send no Origin at all).
//
// What "latest" is lives in R2 itself: latest.json, written by the release script after the
// disk image is up, so a half-uploaded release is never offered.

import { api, call } from './accounts/index.js';
import { hookIn } from './accounts/hooks.js';
import { PIXEL, openVia, readReceiptToken } from './accounts/receipts.js';
import { ApiError, parseToken, tokenFrom } from './accounts/util.js';
import { TEST_BLOCKED, isTestAccount, testLoginOn, testRouteAllowed } from './accounts/test-login.js';
import { chatApi } from './eden/chat.js';
import { connectPage, edenApi } from './eden/ask.js';
import { stripeApi } from './eden/billing.js';
import { promoAdmin } from './accounts/promo.js';
import { ltiAdmin, ltiRoute } from './edu/lti.js';
import { routerAdmin, routerApi } from './router-api/api.js';
import { edenPage } from './eden/pages.js';
import { notesPlanApi } from './eden/notes-handoff.js';
import { audiencePage } from './eden/audience-room.js'; // Eden Slides' audience: /a/<id>
import { limited as limitedBy } from './accounts/index.js';
import { helpApi } from './eden/help.js';
import { newsApi, newsOn, newsPage } from './news/api.js';
import { APPLE_CALLBACK, currentSession, web } from './eden/session.js';
import { assetLinks } from './eden/android.js';
import { robotsTxt, sitemapXml } from './eden/seo.js';
import { LANDING_CSP, SESSION_COOKIE, baseline, cookies, foreignOrigin, page, problem, sameOrigin } from './eden/web.js';
import { adminLeads, submitLead } from './leads/leads.js';
import { adminEnterprise, submitEnterprise } from './leads/enterprise.js'; // Eden Enterprise's contact form (ENTERPRISE_CONTACT)
import { adminBonusPool } from './accounts/bonus-pool.js'; // the Ultra/Platinum/Eden Black bonus pool (PLANS_V2)
import { clientError, clientEvent, observe } from './stats/stats.js';
import { adminCreditPacer, adminKeys, adminLb, adminPage, adminProviders, adminSession, adminStats, adminTravelRefunds } from './stats/admin.js';

export { Account, Identity, Link, Space } from './accounts/index.js';
export { Promo } from './accounts/promo.js';
export { BonusPool } from './accounts/bonus-pool.js'; // wrangler.toml BONUS_POOL (migration with new_sqlite_classes)
export { EnterpriseDesk } from './leads/enterprise.js'; // wrangler.toml ENTERPRISE (same migration)
export { BrowserSession } from './browser/session.js';
export { DeckRoom } from './eden/deck-room.js'; // Eden Slides, editing together (wrangler.toml DECK_ROOMS)
export { AudienceRoom } from './eden/audience-room.js'; // Eden Slides live polls, Q&A, follow-along (wrangler.toml AUDIENCE_ROOMS)
export { Course } from './edu/course.js';
export { NewsDesk } from './news/store.js';
export { RouterApi } from './router-api/store.js';
import { BROWSER_PATH, browserApi } from './browser/api.js';
import { RUN_PATH, runApi } from './eden/run.js';
import { JARVIS_VOICE_ID, LIMITS } from './voice-config.js';
import { quotaShard, shareOf } from './eden/quota-shard.js';
import { SPEND_COPY, companyCounterFetch, fishCostUSD, meterProvider, providerFull } from './eden/spend-counter.js';
import { configureDatedPrices } from './eden/dated-prices.js';
import { voiceCached, voiceToCache } from './eden/voice-cache.js';
import { courseVoice } from './edu/budget.js';
import { travelEmail } from './travel/inbox.js';
import { travelOn } from './travel/api.js';
import { adminTravelBeta, betaPage } from './travel/beta.js';

const LATEST = 'latest.json';
// Before the R2 bucket is bound (a deploy without it), the download is the notarized disk
// image of the latest GitHub release, found from its update feed (the zip it names, beside
// the .dmg of the same version); FALLBACK if the feed can't be read.
const FEED = 'https://github.com/bilelharrat/Jarvis/releases/latest/download/release.json';
const FALLBACK = {
  version: '0.1.0',
  size: 310650543,
  file: 'J.A.R.V.I.S.-0.1.0.dmg',
  url: 'https://github.com/bilelharrat/Jarvis/releases/latest/download/J.A.R.V.I.S.-0.1.0.dmg',
};

// A request carrying a session of the shared test account (cookie or token): only the allow-list of routes, at most
// API_RATE a minute from one network; with the test login switched off, signed out. Everyone else: nothing changes.
const SIGNIN_PUBLIC_API = /^\/api\/web\/(config|apple|apple\/callback|google|google\/callback|passkey\/options|passkey\/verify|link|link\/poll|new-account)$/;

async function testSessionGuard(request, env, path) {
  const raw = cookies(request)[SESSION_COOKIE];
  const tokens = [raw ? parseToken(raw) : null, tokenFrom(request), parseToken(request.headers.get('x-api-key'))];
  if (!tokens.some((t) => t && isTestAccount(t.account))) return null;
  const reqUrl = new URL(request.url);
  if (SIGNIN_PUBLIC_API.test(path) && !reqUrl.searchParams.get('link') && (!testLoginOn(env) || path !== '/api/web/passkey/options')) return null;
  if (!testLoginOn(env)) return problem(401, 'This browser is signed out of Eden.', 'signed_out', { 'set-cookie': `${SESSION_COOKIE}=; Path=/; Secure; HttpOnly; SameSite=Strict; Max-Age=0` });
  if (!testRouteAllowed(request.method, path)) return problem(403, TEST_BLOCKED, 'test_account');
  try {
    await limitedBy(env, 'API_RATE', `test-ip:${request.headers.get('cf-connecting-ip') || 'unknown'}`);
  } catch (error) {
    if (error instanceof ApiError) return error.response();
    throw error;
  }
  return null;
}

export default {
  async fetch(request, env, ctx) {
    configureDatedPrices(env); // charging by the call's (Pacific) day: eden/dated-prices.js, DATED_PRICES=off turns it off
    // Never serve anything over plain http: a sign-in from http:// would hand Google an http
    // callback (redirect_uri_mismatch) and post forms unencrypted. 308 keeps a POST a POST.
    const insecure = toHttps(request);
    if (insecure) return insecure;
    // Every answer is counted for the owner's dashboard (stats/stats.js): a visit, a download, an action, an error.
    const path = new URL(request.url).pathname.replace(/\/+$/, '') || '/';
    let response;
    try {
      response = await route(request, env, ctx);
    } catch (error) {
      observe(env, ctx, request, null, { path, error });
      throw error;
    }
    try {
      observe(env, ctx, request, response, { path, download: downloadName(path) });
    } catch (error) {
      console.error('stats: observe failed', error && error.message);
    }
    return baseline(response);
  },
  // booking emails forwarded to an Eden Travel address (Cloudflare Email Routing → this Worker; travel/inbox.js)
  async email(message, env) {
    if (!travelOn(env)) return message.setReject('Eden Travel isn’t taking email yet.');
    return travelEmail(message, env);
  },
};

// www's sign-in page for a passkey made there (route, above): the page itself only with ?on=www; its own files, the
// page's French, and the passkey, code and config calls it makes (sent to askeden.com, they'd fail as cross-origin).
const WWW_SIGNIN = /^\/(signin\/[\w.-]+\.(js|css)|lang\/[\w.-]+\.js|api\/web\/(config|link|link\/poll|passkey\/options|passkey\/verify))$/;
const wwwSignIn = (url) => ((url.pathname === '/signin' || url.pathname === '/signin/') && url.searchParams.get('on') === 'www') || WWW_SIGNIN.test(url.pathname);

async function route(request, env, ctx) {
  const url = new URL(request.url);
  // www.askeden.com is askeden.com, path and query kept: a page served on www was a second Eden with its own
  // cookie, its own chat history in the browser and its own passkey site, signed out and empty. 301 for a page,
  // 308 otherwise (a POST stays a POST). Except /.well-known/: Apple and Android read the app association files
  // on www itself (the Eden iPhone and Android apps open www links) and don't follow a redirect for them. And two
  // ways back in for a passkey made on www, which works only there (its RP ID is www.askeden.com), so an account
  // whose one way in it is would be locked out: a browser signed in on www goes on there as before (its session
  // cookie), and so does www's sign-in page opened with ?on=www (askeden.com's points to it when a passkey there
  // didn't open), with the files and calls it makes (WWW_SIGNIN). Apple and Google from that page go to askeden.com.
  // Never cached: the answer depends on the cookie, and a browser that kept the 301 would send someone who has just
  // signed in on www back to askeden.com signed out, without asking (Chromium keeps a 301 it may cache).
  if (url.hostname === 'www.askeden.com' && !url.pathname.startsWith('/.well-known/') && !cookies(request)[SESSION_COOKIE] && !wwwSignIn(url)) {
    const status = request.method === 'GET' || request.method === 'HEAD' ? 301 : 308;
    return new Response(null, { status, headers: { location: `https://askeden.com${url.pathname}${url.search}`, 'cache-control': 'no-store' } });
  }
  // Eden for Education's own address. With EDU_HOST set (askedenedu.com) Edu lives there, as its own
  // origin (its own cookie and sign-in; everything here builds addresses from the request's origin):
  // its front page is the Edu page, and askeden.com/edu and edu.askeden.com forward to it. Unset,
  // the other names are doorways to askeden.com/edu (one sign-in, one cookie).
  const eduHost = String(env.EDU_HOST || '').toLowerCase();
  if (eduHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${eduHost}` || url.hostname === 'edu.askeden.com') return Response.redirect(`https://${eduHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    if (url.hostname !== eduHost && (bare === '/edu' || bare.startsWith('/edu/')) && (request.method === 'GET' || request.method === 'HEAD')) {
      return Response.redirect(`https://${eduHost}${bare === '/edu' ? '/' : bare}${url.search}`, 301);
    }
    if (url.hostname === eduHost && (request.method === 'GET' || request.method === 'HEAD') && bare === '/') {
      return route(new Request(new URL(`/edu${url.search}`, url), request), env, ctx); // the same page, served at the front
    }
  } else if (/^(edu\.askeden\.com|(www\.)?askedenedu\.com)$/.test(url.hostname)) return Response.redirect('https://askeden.com/edu', 301);
  // Eden Code's own address, the same way. With CODE_HOST set (askedencode.com) its site lives there at the front, and
  // askeden.com/eden-code (the page only; /eden-code/download and /eden-code/windows stay put) and www forward to it. Unset,
  // askedencode.com is a doorway to askeden.com/eden-code.
  const codeHost = String(env.CODE_HOST || '').toLowerCase();
  if (codeHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${codeHost}`) return Response.redirect(`https://${codeHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    if (url.hostname !== codeHost && bare === '/eden-code' && (request.method === 'GET' || request.method === 'HEAD')) return Response.redirect(`https://${codeHost}/${url.search}`, 301);
    if (url.hostname === codeHost && (request.method === 'GET' || request.method === 'HEAD') && bare === '/') {
      return route(new Request(new URL(`/eden-code${url.search}`, url), request), env, ctx); // the same page, served at the front
    }
  } else if (/^(www\.)?askedencode\.com$/.test(url.hostname)) return Response.redirect('https://askeden.com/eden-code', 301);
  // Eden News' own address, the same way. With NEWS_HOST set (askedennews.com) and News on (EDEN_NEWS), News lives there at
  // the front (its own origin and cookie, like Edu), and askeden.com/news and www forward to it. Unset, askedennews.com is a
  // doorway to askeden.com/news.
  const newsHost = String(env.NEWS_HOST || '').toLowerCase();
  if (newsHost && newsOn(env)) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${newsHost}`) return Response.redirect(`https://${newsHost}${url.pathname}${url.search}`, 301);
    if (url.hostname !== newsHost && bare === '/news' && (request.method === 'GET' || request.method === 'HEAD')) return Response.redirect(`https://${newsHost}/${url.search}`, 301);
    if (url.hostname === newsHost && (request.method === 'GET' || request.method === 'HEAD') && bare === '/') {
      return route(new Request(new URL(`/news${url.search}`, url), request), env, ctx); // the same page, served at the front
    }
  } else if (/^(www\.)?askedennews\.com$/.test(url.hostname)) return Response.redirect('https://askeden.com/news', 301);
  // Eden Secretary's own address (edensecretary.com), the same way: with SECRETARY_HOST set its site lives there at the front, and
  // askedensecretary.com (every path), www and askeden.com/eden-secretary (the page only; /jarvis/download, /jarvis/windows and the
  // other download routes stay put) forward to it. Unset, those names are doorways to askeden.com/eden-secretary.
  const secHost = String(env.SECRETARY_HOST || '').toLowerCase();
  const secDoor = /^(www\.)?askedensecretary\.com$/;
  const getLike = request.method === 'GET' || request.method === 'HEAD';
  if (secHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${secHost}` || secDoor.test(url.hostname)) return Response.redirect(`https://${secHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    if (url.hostname !== secHost && bare === '/eden-secretary' && getLike) return Response.redirect(`https://${secHost}/${url.search}`, 301);
    if (url.hostname === secHost && getLike && bare === '/') return route(new Request(new URL(`/eden-secretary${url.search}`, url), request), env, ctx);
  } else if (secDoor.test(url.hostname) || /^(www\.)?edensecretary\.com$/.test(url.hostname)) return Response.redirect('https://askeden.com/eden-secretary', 301);
  // Eden Daredevil's own address (edendaredevil.com): the page at its front; askeden.com/daredevil (the page only; /daredevil/windows
  // and /jarvis/daredevil stay put) and www forward to it. Unset, the names are doorways to askeden.com/daredevil.
  const dareHost = String(env.DAREDEVIL_HOST || '').toLowerCase();
  if (dareHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${dareHost}`) return Response.redirect(`https://${dareHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    if (url.hostname !== dareHost && bare === '/daredevil' && getLike) return Response.redirect(`https://${dareHost}/${url.search}`, 301);
    if (url.hostname === dareHost && getLike && bare === '/') return route(new Request(new URL(`/daredevil${url.search}`, url), request), env, ctx);
  } else if (/^(www\.)?edendaredevil\.com$/.test(url.hostname)) return Response.redirect('https://askeden.com/daredevil', 301);
  // Eden Router's own address (edenrouter.com): with ROUTER_HOST set its site (public/router/) lives there at the front, and
  // askedenrouter.com and www forward to it. Unset (the page is held for the owner's OK), the names are doorways to askeden.com.
  const routerHost = String(env.ROUTER_HOST || '').toLowerCase();
  const routerDoor = /^(www\.)?(askedenrouter|edenrouter)\.com$/;
  if (routerHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${routerHost}` || (routerDoor.test(url.hostname) && url.hostname !== routerHost)) return Response.redirect(`https://${routerHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    // the Eden Router API, private beta (router-api/api.js): server to server, OpenAI-compatible
    if (url.hostname === routerHost && bare.startsWith('/v1/')) return routerApi(request, env, ctx, bare);
    if (url.hostname === routerHost && getLike && bare === '/') return route(new Request(new URL(`/router${url.search}`, url), request), env, ctx);
  } else if (routerDoor.test(url.hostname)) return Response.redirect('https://askeden.com/', 301);
  // Eden Mail's own address (askedenmail.com): with MAIL_HOST set its page (public/mail-home/) lives there at the front; the
  // app itself stays at askeden.com/mail (one sign-in, and Gmail's sign-in comes back there), so every other path forwards to
  // askeden.com. Unset, the names are doorways to askeden.com/mail.
  const mailHost = String(env.MAIL_HOST || '').toLowerCase();
  if (mailHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${mailHost}`) return Response.redirect(`https://${mailHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    // MAIL_APP "on": the app itself lives here too, as its own origin (its own cookie and sign-in, as Edu at EDU_HOST; Google,
    // Apple and Microsoft each need this address's callbacks registered first), and askeden.com/mail forwards here.
    const mailApp = env.MAIL_APP === 'on';
    if (mailApp && url.hostname !== mailHost && getLike && bare === '/mail') return Response.redirect(`https://${mailHost}/${url.search}`, 301);
    if (url.hostname === mailHost && getLike && bare === '/') return route(new Request(new URL(`/mail${url.search}`, url), request), env, ctx);
    if (url.hostname === mailHost && !mailApp) {
      // its page (also at /mail, which the front is served as), the page's files and its film; the rest is askeden.com's
      if (!(getLike && (bare === '/mail' || bare === '/home/paper-refinement.css' || bare.startsWith('/mail-home/') || /^\/jarvis\/walk-4\.(mp4|jpg)$/.test(bare)))) return Response.redirect(`https://askeden.com${url.pathname}${url.search}`, 301);
    }
  } else if (/^(www\.)?askedenmail\.com$/.test(url.hostname)) return Response.redirect('https://askeden.com/mail', 301);
  // Eden for Business's own address (edenforbusiness.com): with BUSINESS_HOST set its site (public/business-home/) lives there at the
  // front, and www and askeden.com/business forward to it. Unset (held while the deploy freeze lasts), the names are doorways to askeden.com.
  const bizHost = String(env.BUSINESS_HOST || '').toLowerCase();
  if (bizHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (url.hostname === `www.${bizHost}`) return Response.redirect(`https://${bizHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    if (url.hostname !== bizHost && bare === '/business' && getLike) return Response.redirect(`https://${bizHost}/${url.search}`, 301);
    if (url.hostname === bizHost && getLike && bare === '/') return route(new Request(new URL(`/business${url.search}`, url), request), env, ctx);
  } else if (/^(www\.)?edenforbusiness\.com$/.test(url.hostname)) return Response.redirect('https://askeden.com/', 301);
  // The other names bought to protect the brand are doorways: askeden.net/.org to askeden.com (path and query
  // kept), the Eden Code names to Eden Code's page, evesverification.com to the accuracy page.
  if (/^(www\.)?(askeden\.(net|org))$/.test(url.hostname)) return Response.redirect(`https://askeden.com${url.pathname}${url.search}`, 301);
  if (/^(www\.)?(edencode\.(app|dev)|codewitheden\.com)$/.test(url.hostname)) return Response.redirect(codeHost ? `https://${codeHost}/${url.search}` : `https://askeden.com/eden-code${url.search}`, 301);
  // EVES's own address (evesverification.com): with EVES_HOST set its site (public/eves-home/) lives there at the front, and www,
  // edenverification.com and askeden.com/eves forward to it. Unset, those names are doorways to the accuracy page.
  const evesHost = String(env.EVES_HOST || '').toLowerCase();
  const evesDoor = /^(www\.)?(evesverification|edenverification)\.com$/;
  if (evesHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    if (evesDoor.test(url.hostname) && url.hostname !== evesHost) return Response.redirect(`https://${evesHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    if (url.hostname !== evesHost && bare === '/eves' && getLike) return Response.redirect(`https://${evesHost}/${url.search}`, 301);
    if (url.hostname === evesHost && getLike && bare === '/') return route(new Request(new URL(`/eves${url.search}`, url), request), env, ctx);
  } else if (evesDoor.test(url.hostname)) return Response.redirect(`https://askeden.com/accuracy${url.search}`, 301);
  // Ask Eden Travel's own address (askedentravel.com): with TRAVEL_HOST set the Eden Travel app lives there (signed out, its
  // site, public/travel-home/, at the front), and www and askeden.com/travel forward to it. Unset (held for the owner's word),
  // the names are doorways to askeden.com.
  const travelHost = String(env.TRAVEL_HOST || '').toLowerCase();
  const travelDoor = /^(www\.)?askedentravel\.com$/;
  if (travelHost) {
    const bare = url.pathname.replace(/\/+$/, '') || '/';
    // www is the bare address, except Android's app-link file, which Android reads without following a redirect
    if (url.hostname === `www.${travelHost}` && url.pathname === '/.well-known/assetlinks.json') return assetLinks(env, travelHost);
    if (url.hostname === `www.${travelHost}`) return Response.redirect(`https://${travelHost}${url.pathname === '/' ? '/' : url.pathname}${url.search}`, 301);
    if (url.hostname !== travelHost && bare === '/travel' && getLike) return Response.redirect(`https://${travelHost}/${url.search}`, 301);
    if (url.hostname === travelHost) {
      if (getLike && bare === '/') return route(new Request(new URL(`/travel${url.search}`, url), request), env, ctx);
      // the rest is served here too, as Edu's is on its own address: the app, its files and its API, with this
      // address's own cookie (signed in with askeden.com's sign-in: eden/site-handoff.js)
    }
  } else if (travelDoor.test(url.hostname)) return Response.redirect('https://askeden.com/', 301);
  // askeden.ai: the same site under its other name, path and query kept
  if (/^(www\.)?askeden\.ai$/.test(url.hostname)) return Response.redirect(`https://askeden.com${url.pathname}${url.search}`, 301);
  const path = url.pathname.replace(/\/+$/, '') || '/';
  if (path.startsWith('/r/')) return receiptPixel(request, env, ctx, path); // Eden Mail's read receipts (accounts/receipts.js)
  // LTI 1.3 (Canvas, Moodle, Blackboard): the platform posts here cross-site, so before the Origin and GET-only rules (edu/lti.js)
  if (path.startsWith('/lti/')) return ltiRoute(request, env, ctx, path);
  if (path === '/api' || path.startsWith('/api/')) {
    const testRefused = await testSessionGuard(request, env, path); // the shared test account's limits (accounts/test-login.js)
    if (testRefused) return testRefused;
    // @Eden for Eden Messenger: its own Origin rules (CORS for Messenger only; eden/ask.js).
    if (path.startsWith('/api/eden/')) return edenApi(request, env, ctx, path);
    // Stripe's webhook: a server, so no Origin and no session; its signature is the guard (eden/billing.js).
    if (path === '/api/stripe' || path.startsWith('/api/stripe/')) return stripeApi(request, env, ctx, path);
    // Minting promo codes: the owner's server call, guarded by PROMO_ADMIN_TOKEN (accounts/promo.js).
    if (path === '/api/admin/promo') return promoAdmin(request, env);
    // LTI registrations: the owner's server call, guarded by LTI_ADMIN_TOKEN (edu/lti.js)
    if (path === '/api/admin/lti') return ltiAdmin(request, env);
    // Eden Router API clients and their keys: the owner's server call, guarded by ROUTER_ADMIN_TOKEN (router-api/api.js)
    if (path === '/api/admin/router') return routerAdmin(request, env);
    // Eden Notes' Plus check: its Worker's server call, no session; the body's signature is the guard (eden/notes-handoff.js)
    if (path === '/api/hand/notes/plan') return notesPlanApi(request, env);
    // Slack, Linear, Sentry and GitHub webhooks for Eden Code: servers, so no Origin and no session; each provider's
    // signature is the guard (accounts/hooks.js). Its setup, /api/hooks/… (plural), is the Mac's, below.
    if (path.startsWith('/api/hook/')) return hookIn(request, env, ctx, path);
    const refused = fromElsewhere(request, path);
    if (refused) return refused;
    if (path === BROWSER_PATH) return browserApi(request, env); // the cloud browser's socket (browser/api.js)
    if (path === RUN_PATH) return runApi(request, env); // the code canvas's cloud runner (eden/run.js)
    if (path === '/api/voice' || path === '/api/chat/voice') return voice(request, env, path, ctx);
    if (path === '/api/route' || path === '/api/chat' || path.startsWith('/api/chat/')) return chatApi(request, env, ctx, path);
    if (path === '/api/help' || path.startsWith('/api/help/')) return helpApi(request, env, ctx, path);
    if (path.startsWith('/api/web/')) return web(request, env, ctx, path);
    if (path === '/api/admin/stats') return adminStats(request, env); // the owner's dashboard (stats/admin.js)
    if (path === '/api/admin/providers') return adminProviders(request, env); // owner-only: each AI provider's own bill, apart so it never slows the stats (stats/admin.js)
    if (path === '/api/admin/keys') return adminKeys(request, env); // owner-only API keys, limits & failover (stats/admin.js)
    if (path === '/api/admin/lb') return adminLb(request, env); // owner-only key pool health, fingerprints only (stats/admin.js, eden/key-pool.js)
    if (path === '/api/admin/leads') return adminLeads(request, env); // owner-only lead export (leads/leads.js)
    if (path === '/api/leads') return submitLead(request, env, ctx); // email + SMS capture + Klaviyo welcome flow (leads/leads.js)
    if (path === '/api/enterprise') return submitEnterprise(request, env, ctx); // Eden Enterprise's form, 404 while ENTERPRISE_CONTACT is off (leads/enterprise.js)
    if (path === '/api/admin/enterprise') return adminEnterprise(request, env, adminSession); // owner-only list and CSV (leads/enterprise.js)
    if (path === '/api/admin/bonus-pool') return adminBonusPool(request, env, adminSession); // owner-only: the pool's months (accounts/bonus-pool.js)
    if (path === '/api/admin/travel-refunds') return adminTravelRefunds(request, env);
    if (path === '/api/admin/credit-pacer') return adminCreditPacer(request, env); // owner-only: the GCP credit pacer's state, and spend made elsewhere (stats/admin.js)
    if (path === '/api/admin/travel-beta' || path === '/api/admin/travel-beta/image') return adminTravelBeta(request, env, path); // the beta's invites and reports (travel/beta.js) // the owner's dashboard: Travel refunds (stats/admin.js)
    if (path === '/api/stats/error' && request.method === 'POST') return clientError(request, env, ctx); // a browser's error report (stats/stats.js)
    if (path === '/api/stats/event' && request.method === 'POST') return clientEvent(request, env, ctx); // funnel telemetry (stats/stats.js)
    if (path === '/api/news' || path.startsWith('/api/news/')) { // Eden News (news/api.js); null while EDEN_NEWS is off
      const news = await newsApi(request, env, ctx, path);
      if (news) return news;
    }
    return api(request, env, ctx);
  }
  if (path.startsWith('/a/')) { // a presentation's audience page and room (eden/audience-room.js): no sign-in
    const refused = fromElsewhere(request, path);
    if (refused) return refused;
    const aud = await audiencePage(request, env, path, { limited: limitedBy });
    if (aud) return aud;
  }
  if (path.startsWith('/s/')) {
    const refused = fromElsewhere(request, path);
    if (refused) return refused;
    const shared = await edenPage(request, env, path);
    if (shared) return shared;
  }
  if (path.startsWith('/f/')) { // a shared flight tracker and its pickup planner (travel/track.js): no sign-in
    const refused = fromElsewhere(request, path);
    if (refused) return refused;
    const tracked = await edenPage(request, env, path);
    if (tracked) return tracked;
  }
  // the private beta's page and its forms (travel/beta.js checks the Origin itself)
  if (path === '/travel/beta' || path.startsWith('/travel/beta/')) { const b = await betaPage(request, env, path); if (b) return b; }
  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return new Response('Method not allowed', { status: 405, headers: { allow: 'GET, HEAD' } });
  }
  if (path === '/robots.txt') return robotsTxt(request, env);
  if (path === '/sitemap.xml') return sitemapXml(request, env);
  if (path === '/.well-known/apple-app-site-association') return appSiteAssociation(env, url.hostname);
  if (path === '/.well-known/assetlinks.json') return assetLinks(env, url.hostname); // Eden for Android (eden/android.js)
  if (path === '/jarvis/download') return download(request, env);
  if (path === '/download/mac' || path === '/downloads/ask-eden/release.json') return askEdenMac(request, env, path);
  if (Object.hasOwn(WINDOWS_PATHS, path)) return Response.redirect(windowsInstaller(WINDOWS_PATHS[path], env).url, 302);
  if (path === '/windows/latest.json') return windowsInfo(env);
  if (path === '/daredevil') return daredevil(request, env, url);
  if (path === '/download' || path === '/jarvis') return landing(request, env, url);
  if (Object.hasOwn(SOON, path)) return elsewhere(path, env);
  if (path === '/messenger' || path.startsWith('/messenger/')) return toMessenger(url);
  if (path === '/latest.json' || path === '/jarvis/latest.json') return latestInfo(env);
  if (path === '/eden/connect') return connectPage(request, env, url); // "Connect Eden Messenger?" (eden/ask.js)
  const news = await newsPage(request, env, path); // null while EDEN_NEWS is off
  if (news) return news;
  const admin = await adminPage(request, env, path); // the owner's dashboard, /admin (stats/admin.js)
  if (admin) return admin;
  const eden = await edenPage(request, env, path);
  if (eden) return eden;
  if (path.startsWith('/jarvis/')) {
    const asset = await env.ASSETS.fetch(request);
    if (asset.status !== 404) return asset;
  }
  // An old Eden address, a typo: home, not a dead end.
  return Response.redirect(new URL('/', url).toString(), 302);
}

// The landing page (Eden Secretary and Eden Messenger), at /download and /jarvis, without a redirect.
async function landing(request, env, url) {
  const asset = await env.ASSETS.fetch(new Request(new URL('/jarvis/', url), request));
  return page(asset, LANDING_CSP, { cache: asset.headers.get('cache-control') || 'public, max-age=0, must-revalidate' });
}

// No other site may make a browser change anything here: an /api request that isn't a plain
// read, or a WebSocket upgrade, with a foreign Origin is refused. (Apple's sign-in posts back
// from appleid.apple.com, to that one address, where its state cookie and nonce guard it; a
// browser may send that Origin as "null".)
// The download buttons, by what they give (stats/stats.js counts them; productOf names the product).
function downloadName(path) {
  if (path === '/jarvis/download' || path === '/download/mac' || path === '/eden-code/download' || path === '/eden-code/mac' || path === '/messenger/download' || path === '/messenger/mac') return 'mac';
  if (Object.hasOwn(WINDOWS_PATHS, path)) return 'windows';
  if (path === '/jarvis/iphone' || path === '/messenger/iphone') return 'iphone';
  return null;
}

function fromElsewhere(request, path) {
  const upgrade = (request.headers.get('upgrade') || '').toLowerCase() === 'websocket';
  if ((request.method === 'GET' || request.method === 'HEAD') && !upgrade) return null;
  if (!foreignOrigin(request)) return null;
  if (path === APPLE_CALLBACK && request.method === 'POST' && ['https://appleid.apple.com', 'null'].includes(request.headers.get('origin'))) return null;
  return problem(403, 'Not from another site.', 'forbidden');
}

// Eden Messenger lives at its own host (deploy/gcp in its repo): a redirect, not a proxy, since
// its session cookie, live events and calls belong to that host. The rest of the path and the
// query come along (an invite link, a conversation).
const MESSENGER = 'https://messenger.askeden.com';

function toMessenger(url) {
  const rest = url.pathname.replace(/^\/messenger\/?/, '');
  return Response.redirect(`${MESSENGER}/${rest}${url.search}`, 302);
}

// The page's other buttons: each goes wherever its variable in wrangler.toml says (a TestFlight
// invite, the Messenger's disk image), and until that is set, to a page saying it's on its way.
const SOON = {
  '/jarvis/iphone': { variable: 'JARVIS_IPHONE_URL', app: 'Eden Secretary for iPhone' },
  '/eden-code/download': { variable: 'EDEN_CODE_MAC_URL', app: 'Eden Code for Mac' },
  '/eden-code/mac': { variable: 'EDEN_CODE_MAC_URL', app: 'Eden Code for Mac' },
  '/messenger/download': { variable: 'MESSENGER_MAC_URL', app: 'Eden Messenger for Mac' },
  '/messenger/mac': { variable: 'MESSENGER_MAC_URL', app: 'Eden Messenger for Mac' },
  '/messenger/iphone': { variable: 'MESSENGER_IPHONE_URL', app: 'Eden Messenger for iPhone' },
};

function elsewhere(path, env) {
  const { variable, app } = SOON[path];
  const target = String(env[variable] || '').trim();
  if (/^https:\/\//.test(target)) return Response.redirect(target, 302);
  const html = `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>${app}: almost ready</title>
<link rel="icon" type="image/svg+xml" href="/jarvis/eden-logo.svg">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght@9..144,300&family=Instrument+Sans:wght@400;600&display=swap">
<style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#0b0e13;color:#f4f5f7;font:400 17px/1.55 'Instrument Sans',-apple-system,sans-serif;-webkit-font-smoothing:antialiased;text-align:center;padding:24px;box-sizing:border-box}
h1{margin:0 0 12px;font:300 clamp(34px,6vw,52px)/1.1 Fraunces,Georgia,serif}p{margin:0 auto 28px;max-width:440px;color:rgba(244,245,247,.72)}
a{display:inline-block;padding:13px 24px;border-radius:999px;border:1px solid rgba(255,255,255,.22);color:#f4f5f7;text-decoration:none;font-weight:600}a:hover{background:rgba(255,255,255,.06)}</style>
</head><body><main><h1>${app} is almost ready.</h1><p>It isn't out yet. Check back soon: this button will download it.</p><a href="/">Back to askeden.com</a></main></body></html>`;
  return page(new Response(html, { status: 200, headers: { 'content-type': 'text/html; charset=utf-8' } }), LANDING_CSP);
}

async function readLatest(env) {
  if (!env.DOWNLOADS) return null;
  const object = await env.DOWNLOADS.get(LATEST);
  if (!object) return null;
  try {
    const latest = JSON.parse(await object.text());
    return latest && typeof latest.file === 'string' && latest.file ? latest : null;
  } catch {
    return null;
  }
}

async function fromGitHub() {
  try {
    const feed = await (await fetch(FEED, { cf: { cacheTtl: 300, cacheEverything: true } })).json();
    const version = String(feed.currentRelease || '');
    const zip = ((feed.releases || []).find((r) => r.version === version) || {}).updateTo?.url || '';
    if (!/^\d+\.\d+\.\d+$/.test(version) || !zip.endsWith('-mac.zip')) return FALLBACK;
    const file = `J.A.R.V.I.S.-${version}.dmg`;
    return { version, size: 0, file, url: zip.replace(/[^/]*$/, file) };
  } catch {
    return FALLBACK;
  }
}

async function latestInfo(env) {
  const latest = env.DOWNLOADS ? await readLatest(env) : await fromGitHub();
  if (!latest) return json({ error: 'No release yet.' }, 404);
  const { version = '', size = 0, file, published = '' } = latest;
  return json({ version, size, file, published }, 200, { 'cache-control': 'public, max-age=60' });
}

// Ask Eden for Mac: its zip and update feed are assets of one GitHub release in the Eden Secretary
// repo (no R2 needed). The tag decides the version; a new release is a new tag (ASK_EDEN_TAG).
const ASK_EDEN_REPO = 'bilelharrat/Jarvis';
const ASK_EDEN_TAG = 'ask-eden-v0.1.0';
export function askEdenAssets(env = {}) {
  const tag = /^ask-eden-v\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$/.test(String(env.ASK_EDEN_TAG || '')) ? env.ASK_EDEN_TAG : ASK_EDEN_TAG;
  const version = tag.replace(/^ask-eden-v/, '');
  const base = `https://github.com/${ASK_EDEN_REPO}/releases/download/${tag}`;
  return { tag, version, zip: `${base}/Ask-Eden-${version}-arm64-mac.zip`, feed: `${base}/release.json` };
}
async function askEdenMac(request, env, path) {
  const { zip, feed } = askEdenAssets(env);
  if (path === '/download/mac') return Response.redirect(zip, 302);
  try {
    const upstream = await fetch(feed, { redirect: 'follow', cf: { cacheTtl: 300, cacheEverything: true } });
    if (!upstream.ok) return json({ error: 'No release yet.' }, 404);
    return new Response(request.method === 'HEAD' ? null : await upstream.text(), {
      status: 200, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'public, max-age=300' },
    });
  } catch {
    return json({ error: 'No release yet.' }, 502);
  }
}

// The Windows installers (beta, unsigned): each is the one file of a GitHub pre-release in the Eden Secretary repo,
// like Ask Eden for Mac (no R2 needed; a pre-release never becomes the repo's "latest", which the Mac feed
// above reads). A new build is a new tag: change its entry here (tag, file, version, size) and deploy, or set
// WINDOWS_<APP>_TAG and WINDOWS_<APP>_FILE in wrangler.toml (APP: ASK_EDEN, EDEN_CODE, Eden Secretary).
// Eden Daredevil is Eden Secretary as an app of its own for people who are blind or have low vision: its own
// installer, which opens in screen-reader mode (one replaces the other on a PC).
export const WINDOWS = {
  'ask-eden': { variable: 'ASK_EDEN', name: 'Ask Eden', tag: 'ask-eden-windows-v0.1.0', file: 'Ask-Eden-Setup-0.1.0-x64.exe', version: '0.1.0', size: 110809211 },
  'eden-code': { variable: 'EDEN_CODE', name: 'Eden Code', tag: 'eden-code-windows-v0.1.8', file: 'Eden-Code-Setup-0.1.8-x64.exe', version: '0.1.8', size: 300218062 },
  jarvis: { variable: 'JARVIS', name: 'Eden Secretary', tag: 'jarvis-windows-v0.1.18', file: 'J-A-R-V-I-S--Setup-0.1.18-x64.exe', version: '0.1.18', size: 328564464 },
  daredevil: { variable: 'DAREDEVIL', name: 'Eden Daredevil', tag: 'daredevil-windows-v0.1.18', file: 'J-A-R-V-I-S-Daredevil-Setup-0.1.18-x64.exe', version: '0.1.18', size: 328464570 },
};
const WINDOWS_PATHS = {
  '/download/windows': 'ask-eden',
  '/eden-code/windows': 'eden-code',
  '/jarvis/windows': 'jarvis',
  '/daredevil/windows': 'daredevil',
  '/jarvis/daredevil': 'daredevil',
};
const TAG = /^[0-9A-Za-z][0-9A-Za-z._-]{0,79}$/;
const FILE = /^[0-9A-Za-z][0-9A-Za-z._-]{0,119}\.exe$/;

/** An installer's details: the entry above, or the tag and file wrangler.toml names for it (only plain ones). */
export function windowsInstaller(key, env = {}) {
  const app = WINDOWS[key];
  const tag = TAG.test(String(env[`WINDOWS_${app.variable}_TAG`] || '')) ? env[`WINDOWS_${app.variable}_TAG`] : app.tag;
  const file = FILE.test(String(env[`WINDOWS_${app.variable}_FILE`] || '')) ? env[`WINDOWS_${app.variable}_FILE`] : app.file;
  const same = tag === app.tag && file === app.file;
  return { ...app, tag, file, size: same ? app.size : 0, version: same ? app.version : '', url: `https://github.com/${ASK_EDEN_REPO}/releases/download/${tag}/${file}` };
}

function windowsInfo(env) {
  const out = {};
  for (const key of Object.keys(WINDOWS)) {
    const { version, size, file } = windowsInstaller(key, env);
    out[key] = { version, size, file };
  }
  return json(out, 200, { 'cache-control': 'public, max-age=300' });
}

// Eden Daredevil's page: what it is, the download, and the quick-start guide.
async function daredevil(request, env, url) {
  const asset = await env.ASSETS.fetch(new Request(new URL('/daredevil/', url), request));
  return page(asset, LANDING_CSP, { cache: asset.headers.get('cache-control') || 'public, max-age=0, must-revalidate' });
}

async function download(request, env) {
  if (!env.DOWNLOADS) return Response.redirect((await fromGitHub()).url, 302);
  const latest = await readLatest(env);
  if (!latest) return new Response('No release yet.', { status: 404 });
  const range = parseRange(request.headers.get('range'));
  const options = range ? { range } : {};
  const object = request.method === 'HEAD'
    ? await env.DOWNLOADS.head(latest.file)
    : await env.DOWNLOADS.get(latest.file, options);
  if (!object) return new Response('The release file is missing.', { status: 404 });
  const headers = new Headers({
    'content-type': 'application/x-apple-diskimage',
    'content-disposition': `attachment; filename="${latest.file.replace(/"/g, '')}"`,
    'accept-ranges': 'bytes',
    'cache-control': 'public, max-age=300',
    etag: object.httpEtag,
  });
  const size = object.size;
  if (range && request.method !== 'HEAD') {
    const start = range.offset ?? Math.max(0, size - range.suffix);
    const length = range.length ?? size - start;
    if (start >= size) return new Response(null, { status: 416, headers: { 'content-range': `bytes */${size}` } });
    headers.set('content-range', `bytes ${start}-${start + length - 1}/${size}`);
    headers.set('content-length', String(length));
    return new Response(object.body, { status: 206, headers });
  }
  headers.set('content-length', String(size));
  return new Response(request.method === 'HEAD' ? null : object.body, { status: 200, headers });
}

// "bytes=100-199", "bytes=100-" and "bytes=-500", as R2's range option; null for anything
// else (several ranges, nonsense): then the whole file.
export function parseRange(header) {
  const m = /^bytes=(\d*)-(\d*)$/.exec(String(header || '').trim());
  if (!m || (m[1] === '' && m[2] === '')) return null;
  if (m[1] === '') return { suffix: Number(m[2]) };
  const offset = Number(m[1]);
  if (m[2] === '') return { offset };
  const end = Number(m[2]);
  return end >= offset ? { offset, length: end - offset + 1 } : null;
}

// Universal links: askeden.com links tapped elsewhere (a task's push, Mail, Messages) open the
// Eden iOS app when it's installed. The API and the sign-in pages stay in the browser (Apple's and
// Google's callbacks must land where their cookies are). Apple fetches this file itself.
export function appSiteAssociation(env, host = '') {
  const team = String(env.APPLE_TEAM_ID || '8CV4X23Y2T');
  // Edu's own address (EDU_HOST) belongs wholly to Eden for Education's app
  if (env.EDU_HOST && host === String(env.EDU_HOST).toLowerCase()) {
    return json({ applinks: { details: [{ appIDs: [`${team}.com.askeden.edu`], components: [{ '/': '/api/*', exclude: true }, { '/': '/signin*', exclude: true }, { '/': '/lti/*', exclude: true }, { '/': '/*' }] }] }, webcredentials: { apps: [`${team}.com.askeden.edu`] } }, 200, { 'cache-control': 'public, max-age=3600' });
  }
  // Eden Travel's own address (TRAVEL_HOST) belongs wholly to Ask Eden Travel's app (askeden ios/ EdenTravel)
  if (env.TRAVEL_HOST && host === String(env.TRAVEL_HOST).toLowerCase()) {
    return json({ applinks: { details: [{ appIDs: [`${team}.com.askeden.travel`], components: [{ '/': '/api/*', exclude: true }, { '/': '/signin*', exclude: true }, { '/': '/f/*', exclude: true }, { '/': '/*' }] }] } }, 200, { 'cache-control': 'public, max-age=3600' });
  }
  const body = {
    applinks: {
      details: [{
        // Eden for Education's app takes its own pages; Eden's takes the rest
        appIDs: [`${team}.com.askeden.edu`],
        components: [{ '/': '/edu*' }],
      }, {
        appIDs: [`${team}.com.askeden.eden`],
        components: [
          { '/': '/edu*', exclude: true }, // Eden for Education's own pages
          { '/': '/api/*', exclude: true },
          { '/': '/signin*', exclude: true },
          { '/': '/download*', exclude: true },
          { '/': '/jarvis/*', exclude: true },
          { '/': '/daredevil*', exclude: true },
          { '/': '/p/*', exclude: true },
          { '/': '/s/*', exclude: true },
          { '/': '/*' },
        ],
      }],
    },
    webcredentials: { apps: [`${team}.com.askeden.eden`, `${team}.com.askeden.edu`, `${team}.com.askeden.travel`, `${team}.com.askeden.admin`] }, // Ask Eden Travel's and Eden Admin's apps sign in here too (their passkeys are askeden.com's)
  };
  return json(body, 200, { 'cache-control': 'public, max-age=3600' });
}

function json(body, status, extra = {}) {
  return new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json', ...extra } });
}


// ── the Eden Secretary voice, for copies of the app without a Fish Audio key of their own ──
//
// The app (speech.CloudVoice "hosted") posts {text, format: "wav" | "pcm", speed?} with its
// install id in X-Jarvis-Install. The text goes to Fish Audio with the owner's key (the
// Worker secret FISH_API_KEY: never in the app or the repo) and the public Eden Secretary voice, and
// the audio streams back. Each install, each network and everyone together have a daily
// allowance in characters (VoiceQuota), so the owner's bill has a ceiling; past it the app
// hears 429 and speaks with the Mac's voice.
//
// Eden at askeden.com posts {text} to /api/chat/voice (its X-Jarvis-Chat header, same origin,
// the session cookie): the browser's account pays from its own daily voice allowance (the
// Account's `voice` op, which a `web` device may use only this way, with eden: true).


function limits(env) {
  const n = (v, d) => (Number.isFinite(Number(v)) && Number(v) > 0 ? Number(v) : d);
  return {
    text: n(env.VOICE_MAX_TEXT, LIMITS.text),
    install: n(env.VOICE_DAILY_PER_INSTALL, LIMITS.install),
    network: n(env.VOICE_DAILY_PER_NETWORK, LIMITS.network),
    everyone: n(env.VOICE_DAILY_TOTAL, LIMITS.everyone),
  };
}

async function voice(request, env, path = '/api/voice', ctx = null) {
  if (request.method !== 'POST') return json({ error: 'POST only.' }, 405, { allow: 'POST' });
  const eden = path === '/api/chat/voice';
  if (eden && (request.headers.get('x-jarvis-chat') !== '1' || !sameOrigin(request))) return json({ error: 'Only askeden.com’s own page may do that.' }, 403);
  if (!env.FISH_API_KEY || !env.VOICE_QUOTA) return json({ error: 'The Eden Secretary voice is not set up here yet.' }, 503);
  const install = eden ? '' : String(request.headers.get('x-jarvis-install') || '');
  let account = eden ? null : tokenFrom(request);
  if (eden) {
    const { session } = await currentSession(request, env);
    if (!session) return json({ error: 'Signed out. Sign in at askeden.com again.', code: 'signed_out' }, 401);
    account = session.token;
  }
  if (!account && !/^[0-9a-f]{32}$/.test(install)) return json({ error: 'Unknown install.' }, 400);
  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'Send JSON.' }, 400);
  }
  const cap = limits(env);
  const text = typeof body.text === 'string' ? body.text.trim() : '';
  if (!text) return json({ error: 'Nothing to say.' }, 400);
  if (text.length > cap.text) return json({ error: `At most ${cap.text} characters at a time.` }, 413);
  const format = body.format === 'pcm' ? 'pcm' : 'wav';
  const network = request.headers.get('cf-connecting-ip') || 'unknown';
  if (env.VOICE_RATE) {
    const { success } = await env.VOICE_RATE.limit({ key: network });
    if (!success) return json({ error: 'Too many requests; slow down.' }, 429, { 'retry-after': '60' });
  }
  // Signed in: the account's own daily allowance (more with Eden Plus). The everyone-
  // together ceiling still counts, so the owner's bill keeps its limit.
  // A student's Eden Secretary tutor in a course (`course`): the free study voice, or more while the course is funded (edu/budget.js)
  const studyVoice = eden && account && env.ACCOUNTS && typeof body.course === 'string' ? await courseVoice(env, account, body.course, text.length, { own: body.eduOwn === true }).catch(() => null) : null;
  if (studyVoice && !studyVoice.ok) return json({ error: studyVoice.why, allowance: 'study' }, 429, { 'retry-after': '3600' });
  let voicePaid = false; // the company spend counter's column: a Plus account's own voice is paid; a course's or no account's, free
  if (account && env.ACCOUNTS && !studyVoice) {
    const answer = await env.ACCOUNTS.get(env.ACCOUNTS.idFromName(account.account)).fetch('https://account/voice', {
      method: 'POST',
      headers: { 'x-jarvis-device': account.device, 'x-jarvis-secret': account.secret },
      body: JSON.stringify({ chars: text.length, ...(eden ? { eden: true } : {}) }),
    });
    const verdict = await answer.json().catch(() => ({}));
    if (answer.status === 401) return json({ error: verdict.error || 'Signed out.', code: 'signed_out' }, 401);
    if (answer.status === 403) return json({ error: verdict.error || 'Not allowed.', code: 'forbidden' }, 403);
    if (!verdict.ok) return json({ error: verdict.why || 'No voice allowance left today.', allowance: 'account' }, 429, { 'retry-after': '3600' });
    voicePaid = verdict.paid === true;
  }
  // SPEND_CAP_FISH_USD (eden/spend-counter.js, CREDIT_PACER=on only): free voice stops for the day once the cap is used up
  const fishCap = await providerFull(env, 'fish', { paid: voicePaid });
  if (fishCap.full) return json({ error: SPEND_COPY.voice, allowance: 'company' }, 429, { 'retry-after': String(fishCap.retryAfter || 3600) });
  // the day's counts: one shard per asker (account, else network), each with its part of the everyone-together
  // ceiling (eden/quota-shard.js; VOICE_QUOTA_SHARDS, 1 = the one 'daily' object)
  const shard = quotaShard(env, 'daily', account ? `a:${account.account}` : network);
  const shared = { ...cap, everyone: shareOf(cap.everyone, shard.n) };
  const quota = env.VOICE_QUOTA.get(env.VOICE_QUOTA.idFromName(shard.name));
  const verdict = await (await quota.fetch('https://quota/take', {
    method: 'POST',
    body: JSON.stringify({ install: account ? `a:${account.account}` : install, network, chars: text.length, limits: account ? { ...shared, install: 1e12, network: 1e12 } : shared }),
  })).json();
  if (!verdict.ok) return json({ error: verdict.why, allowance: verdict.which }, 429, { 'retry-after': String(verdict.retryAfter || 3600) });
  const speed = Number(body.speed);
  // one of Eden's own fixed sentences said before: the same audio from the cache, no Fish call (eden/voice-cache.js; VOICE_PHRASE_CACHE=on only)
  const phrase = { text, format, speed: body.speed, voiceId: JARVIS_VOICE_ID };
  const kept = await voiceCached(env, phrase);
  if (kept) return kept;
  const backup = voiceBackupModel(env);
  const fish = await fetch('https://api.fish.audio/v1/tts', {
    method: 'POST',
    headers: {
      authorization: `Bearer ${env.FISH_API_KEY}`,
      model: env.FISH_MODEL || 's2.1-pro',
      'content-type': 'application/json',
    },
    body: JSON.stringify({
      text,
      reference_id: JARVIS_VOICE_ID,
      format,
      sample_rate: 24000,
      latency: 'low',
      ...(Number.isFinite(speed) && Math.abs(speed - 1) >= 0.01 ? { prosody: { speed: Math.min(2, Math.max(0.5, speed)) } } : {}),
    }),
  }).catch((error) => {
    if (!backup) throw error; // no backup: as before
    return null;
  });
  if (fish && !fish.ok) fish.body?.cancel().catch(() => {}); // a failed answer's body is never read: free it
  // Fish down (network, 5xx, 429) and VOICE_FALLBACK set: the backup voice answers in the same format
  if (backup && (!fish || fish.status === 429 || fish.status >= 500)) {
    const audio = await voiceBackup(env, backup, text, format);
    if (audio) return audio;
    if (!fish) return json({ error: 'The voice service could not be reached.' }, 502);
  }
  if (!fish.ok) return json({ error: `The voice service said ${fish.status}.` }, 502);
  // the company spend counter (eden/spend-counter.js, CREDIT_PACER warn/on): Fish at list price per byte, an upper bound
  meterProvider(env, ctx, { provider: 'fish', usd: fishCostUSD(text), paid: voicePaid, feature: eden ? 'chat-voice' : 'app-voice' });
  const fresh = await voiceToCache(env, fish, phrase).catch(() => null); // a fixed phrase: kept for next time
  if (fresh) return fresh;
  return new Response(fish.body, {
    status: 200,
    headers: { 'content-type': format === 'wav' ? 'audio/wav' : 'application/octet-stream', 'cache-control': 'no-store' },
  });
}

// The voice backup (docs/load-balancing.md item 4): VOICE_FALLBACK names a Workers AI Deepgram Aura model
// (e.g. @cf/deepgram/aura-1, @cf/deepgram/aura-2-en), whose linear16 output at 24 kHz matches Fish's wav and pcm.
// Unset or 'off', or another model (its output format unknown here): no backup. VOICE_FALLBACK_SPEAKER picks the voice.
function voiceBackupModel(env) {
  const model = String(env.VOICE_FALLBACK || '').trim();
  return env.AI && /^@cf\/deepgram\/aura-[\w.-]+$/.test(model) ? model : null;
}

async function voiceBackup(env, model, text, format) {
  try {
    const speaker = String(env.VOICE_FALLBACK_SPEAKER || '').trim();
    const out = await env.AI.run(model, { text, encoding: 'linear16', container: format === 'wav' ? 'wav' : 'none', sample_rate: 24000, ...(speaker ? { speaker } : {}) });
    const audio = out instanceof Response ? (out.ok ? out.body : null) : out;
    if (!audio) return null;
    return new Response(audio, {
      status: 200,
      headers: { 'content-type': format === 'wav' ? 'audio/wav' : 'application/octet-stream', 'cache-control': 'no-store', 'x-eden-voice': 'backup' },
    });
  } catch (error) {
    console.error('voice backup failed', error && error.message);
    return null;
  }
}

// The day's characters, per install, per network and in all: one object for everyone (or one
// per shard, eden/quota-shard.js), so every check-and-add is atomic. A new day (UTC) starts from nothing.
export class VoiceQuota {
  constructor(state) {
    this.storage = state.storage;
  }

  async fetch(request) {
    // the GCP credit pacer's day counter (eden/credit-pacer.js): its own object, "credit-pacer", never a voice day's
    // and the company spend counter's per-provider days (eden/spend-counter.js), which hands the pacer's requests on
    if (new URL(request.url).hostname === 'credit-pacer') return companyCounterFetch(this.storage, request);
    const { install, network, chars, limits: cap } = await request.json();
    const day = new Date().toISOString().slice(0, 10);
    if ((await this.storage.get('day')) !== day) {
      await this.storage.deleteAll();
      await this.storage.put('day', day);
    }
    const keys = { install: `i:${install}`, network: `n:${network}`, everyone: 'all' };
    const used = await this.storage.get(Object.values(keys));
    const nextMidnight = Math.ceil((Date.parse(`${day}T00:00:00Z`) + 86400000 - Date.now()) / 1000);
    for (const [which, key] of Object.entries(keys)) {
      if ((used.get(key) || 0) + chars > cap[which]) {
        const why = which === 'everyone'
          ? "Today's Eden Secretary voice allowance is used up for everyone; it resets at midnight UTC."
          : "This Mac's Eden Secretary voice allowance for today is used up; it resets at midnight UTC. Add your own Fish Audio key in Settings › Speaking for unlimited use.";
        return Response.json({ ok: false, which, why, retryAfter: nextMidnight });
      }
    }
    const next = {};
    for (const key of Object.values(keys)) next[key] = (used.get(key) || 0) + chars;
    await this.storage.put(next);
    return Response.json({ ok: true, left: cap.install - next[keys.install] });
  }
}

/** A 308 to the https address for a plain-http request to a real host (local development excepted), else null. */
export function toHttps(request) {
  const url = new URL(request.url);
  // A custom domain can hand the Worker an https URL for a plain-http visit: Cloudflare's headers say.
  const proto = (request.headers.get('x-forwarded-proto') || '').toLowerCase();
  const visitor = (request.headers.get('cf-visitor') || '').toLowerCase();
  const plain = url.protocol === 'http:' || proto === 'http' || visitor.includes('"scheme":"http"');
  if (!plain) return null;
  if (/^(localhost|127\.0\.0\.1|\[::1\])$/.test(url.hostname) || url.hostname.endsWith('.localhost')) return null;
  url.protocol = 'https:';
  url.port = '';
  return new Response(null, { status: 308, headers: { location: url.toString(), 'cache-control': 'public, max-age=3600' } });
}

// A read receipt's image: always the same transparent pixel (never an error a mail app could
// show), never cached, so each open reaches here. The open is logged after the answer.
async function receiptPixel(request, env, ctx, path) {
  const m = /^\/r\/([A-Za-z0-9_.-]{1,500})\.gif$/.exec(path);
  if (m && (request.method === 'GET' || request.method === 'HEAD') && env.ACCOUNTS) {
    const work = (async () => {
      const t = await readReceiptToken(env, m[1]).catch(() => null);
      if (t) await call(env, t.account, 'rcpt-open', { id: t.id, via: openVia(request.headers.get('user-agent') || '') }).catch(() => {});
    })();
    if (ctx && ctx.waitUntil) ctx.waitUntil(work); else await work;
  }
  return new Response(request.method === 'HEAD' ? null : PIXEL, { headers: { 'content-type': 'image/gif', 'cache-control': 'no-store, no-cache, must-revalidate, private', 'referrer-policy': 'no-referrer', 'x-robots-tag': 'noindex' } });
}
