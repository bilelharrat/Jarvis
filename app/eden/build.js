// npm-free build of Ask Eden for Mac (dist/Ask Eden-darwin-arm64/Ask Eden.app):
//   node eden/build.js            unsigned local build (ad hoc, or signed when a team 8CV4X23Y2T
//                                 Developer ID Application certificate is in the keychain)
// Signing: ONLY team 8CV4X23Y2T (Bilel Harrat, bilel.harrat@icloud.com). Never Robert Parker's
// team (9ZSY5R8A5C) or the jarvis-notary profile. Without that team's certificate the app is
// ad hoc signed, which is for local testing only: a release needs the certificate (Xcode >
// Settings > Accounts > Manage Certificates > Developer ID Application) and notarization with a
// notary profile of that team.
// The update feed (Squirrel.Mac JSON, update-feed.js) is baked into Resources/update.json:
// ASK_EDEN_UPDATE_URL, else the default below. Its own name, so J.A.R.V.I.S.'s feed is untouched.
'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync, execSync } = require('child_process');

const APP_DIR = path.resolve(__dirname, '..');
const NAME = 'Ask Eden';
const BUNDLE_ID = 'com.askeden.eden.mac';
const TEAM = '8CV4X23Y2T';
const { buildBackend } = require('../scripts/release/backend');
const { appDirIn, checkAppDir, fillAppDir } = require('../scripts/release/backend-app-dir');
const { helpersDirIn, fillHelpers, checkHelpers, signatureProblems } = require('../scripts/release/backend-helpers');
const { electronZipDir, minimumFor } = require('../scripts/release/dist');
const { flipMacApp } = require('../scripts/release/fuses');
const macho = require('../scripts/release/macho');
const { ENTITLEMENTS: HELPER_ENTITLEMENTS, entitlementsFor: helperEntitlementsFor } = require('../scripts/release/sign');
const EDEN_SRC = process.env.ASKEDEN_HOME || path.join(os.homedir(), 'askeden');
const ENGINE_CACHE = process.env.ASK_EDEN_BACKEND || path.join(APP_DIR, 'dist', '.engine-cache');
const DEFAULT_FEED = 'https://askeden.com/downloads/ask-eden/release.json';

function teamIdentity() {
  if (process.env.ASK_EDEN_SIGN_IDENTITY) return process.env.ASK_EDEN_SIGN_IDENTITY;
  const out = execSync('security find-identity -v -p codesigning', { encoding: 'utf8' });
  for (const m of out.matchAll(/^\s*\d+\)\s+([0-9A-F]{40})\s+"(.+)"/gm)) {
    if (m[2].startsWith('Developer ID Application') && m[2].includes(`(${TEAM})`)) return m[1];
  }
  return '';
}

// The engine inside the app, the way J.A.R.V.I.S.'s release carries its backend: uv's CPython,
// the locked dependencies and the jarvis package (scripts/release/backend.js), built once and
// cached (ASK_EDEN_REBUILD_ENGINE=1 builds it afresh), plus Eden's own server (no dependencies).
// buildBackend writes build.json last: a cache without it is an engine build cut short (offline
// uv lacking a package, a ^C), Python without its packages, built again rather than shipped. A
// folder ASK_EDEN_BACKEND names is never built over unasked.
function addEngine(resources) {
  const built = fs.existsSync(path.join(ENGINE_CACHE, 'build.json'));
  const rebuild = process.env.ASK_EDEN_REBUILD_ENGINE === '1';
  if (!built && !rebuild && process.env.ASK_EDEN_BACKEND) {
    throw new Error(`ASK_EDEN_BACKEND (${ENGINE_CACHE}) holds no finished engine (no build.json); ASK_EDEN_REBUILD_ENGINE=1 builds one there`);
  }
  if (rebuild || !built) buildBackend({ out: ENGINE_CACHE });
  const backend = path.join(resources, 'backend');
  fs.mkdirSync(backend, { recursive: true });
  execFileSync('/usr/bin/ditto', [path.join(ENGINE_CACHE, 'python'), path.join(backend, 'python')]);
  const server = path.join(resources, 'eden-server');
  fs.mkdirSync(server, { recursive: true });
  for (const f of ['dist', 'web', 'package.json', 'model-router.config.json']) {
    if (fs.existsSync(path.join(EDEN_SRC, f))) fs.cpSync(path.join(EDEN_SRC, f), path.join(server, f), { recursive: true });
  }
  fs.rmSync(path.join(server, 'dist', '__tests__'), { recursive: true, force: true });
  addAppDir(resources);
}

// What the engine serves the window from outside app.asar, where the launcher points it
// (JARVIS_APP_DIR, Resources/app.asar.unpacked): hand tracking's and the terminal's scripts,
// the companion's icon (scripts/release/backend-app-dir.js). Copied from app/, as
// J.A.R.V.I.S.'s release unpacks them from its app.asar.
function addAppDir(resources) {
  fillAppDir(APP_DIR, appDirIn(resources));
}

// The build stops when the app carries the engine without all of that: hand control
// ("couldn't start") and the terminal would break in every Eden app sharing that engine.
function checkApp(app) {
  checkAppDir(appDirIn(path.join(app, 'Contents', 'Resources')), APP_DIR, `${NAME}.app`);
}

const plistFile = (app) => path.join(app, 'Contents', 'Info.plist');
function plistValue(app, key) {
  try {
    return execFileSync('/usr/libexec/PlistBuddy', ['-c', `Print :${key}`, plistFile(app)], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch {
    return '';
  }
}

// The app's minimum macOS: what its Electron and its engine need (dist.js minimumFor), never
// below what Info.plist declares (eden/extend-info.plist), which is raised to it if the engine
// needs more, so the app never claims a macOS its code doesn't run on.
function minimumMacos(app) {
  const python = path.join(app, 'Contents', 'Resources', 'backend', 'python');
  const declared = plistValue(app, 'LSMinimumSystemVersion');
  const minimum = macho.maxVersion([minimumFor({ minos: macho.maxVersion(macho.scan(python).map((m) => m.minos)) }), declared]);
  if (!declared || macho.compareVersions(minimum, declared) > 0) {
    const command = declared ? `Set :LSMinimumSystemVersion ${minimum}` : `Add :LSMinimumSystemVersion string ${minimum}`;
    execFileSync('/usr/libexec/PlistBuddy', ['-c', command, plistFile(app)]);
    console.log(`LSMinimumSystemVersion ${declared || '(none)'} -> ${minimum}: what the engine and Electron need`);
  }
  return minimum;
}

// The Swift helpers the engine runs (JARVIS_HELPERS_DIR, Resources/helpers: text recognition,
// call audio, embeddings, the Accessibility reader, …), prebuilt as J.A.R.V.I.S.'s release
// carries them (dist.js), so a Mac without developer tools has them too and swiftc is never
// asked for. Built for the app's minimum macOS from the sources the engine carries, the ones
// its prebuilt() hashes (scripts/release/backend-helpers.js). Returns helpers.json's manifest.
// (`options.swiftc`: the compiler, for the tests.)
function addHelpers(app, options = {}) {
  const resources = path.join(app, 'Contents', 'Resources');
  return fillHelpers(path.join(resources, 'backend', 'python'), helpersDirIn(resources), minimumMacos(app), options);
}

// The build stops when the app carries the engine without a helper its prebuilt() would take
// (the program and `<name>.sha256` of the source the engine carries; helpers.json), and, once
// signed with the team's certificate, when one isn't signed with exactly its own entitlements.
function checkHelpersIn(app, { signed = false } = {}) {
  const resources = path.join(app, 'Contents', 'Resources');
  const dir = helpersDirIn(resources);
  checkHelpers(dir, path.join(resources, 'backend', 'python'), `${NAME}.app`);
  const problems = signed ? signatureProblems(dir, TEAM) : [];
  if (problems.length) throw new Error(`${NAME}.app's Swift helpers aren't signed as they need:\n  ${problems.join('\n  ')}`);
}

// Developer ID signing for notarization: hardened runtime + secure timestamp on every Mach-O,
// signed inside-out (no --deep): loose binaries/libraries first, then nested bundles deepest
// first (frameworks, helper apps), then the app itself. Programs get the app's entitlements,
// libraries none, and each prebuilt Swift helper only its own, as J.A.R.V.I.S.'s release signs
// them (scripts/release/sign.js): the microphone for the one that opens it (helpers.json says
// which: helpers.js entitlementsFor), nothing for the others.
const ENTITLEMENTS = path.join(__dirname, 'build', 'entitlements.plist');
function isMachO(file) {
  const fd = fs.openSync(file, 'r');
  const b = Buffer.alloc(4);
  const n = fs.readSync(fd, b, 0, 4, 0);
  fs.closeSync(fd);
  if (n < 4) return false;
  const m = b.readUInt32BE(0);
  if (m === 0xcafebabe) return /Mach-O/.test(execFileSync('/usr/bin/file', ['-b', file], { encoding: 'utf8' }));
  return [0xfeedface, 0xfeedfacf, 0xcefaedfe, 0xcffaedfe, 0xcafebabf].includes(m);
}
function walk(dir, files, bundles) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isSymbolicLink()) continue;
    if (e.isDirectory()) {
      if (/\.(app|framework|xpc)$/.test(e.name)) bundles.push(p);
      walk(p, files, bundles);
    } else if (e.isFile() && isMachO(p)) files.push(p);
  }
}
// [target, its entitlements file or null] for each codesign, in order.
function signPlan(app) {
  const files = []; const bundles = [];
  walk(path.join(app, 'Contents'), files, bundles);
  const manifest = path.join(helpersDirIn(path.join(app, 'Contents', 'Resources')), 'helpers.json');
  const { helpers = {} } = fs.existsSync(manifest) ? JSON.parse(fs.readFileSync(manifest, 'utf8')) : {};
  const helperEntitlements = Object.fromEntries(Object.entries(helpers).map(([name, h]) => [name, h.entitlements || null]));
  const entitlementsOf = (file) => {
    const rel = path.relative(app, file).split(path.sep).join('/');
    if (rel.startsWith('Contents/Resources/helpers/')) {
      const kind = helperEntitlementsFor(rel, helperEntitlements);
      return kind ? path.join(HELPER_ENTITLEMENTS, `${kind}.plist`) : null;
    }
    return /\.(dylib|so)$/.test(file) ? null : ENTITLEMENTS;
  };
  bundles.sort((a, b) => b.split('/').length - a.split('/').length);
  return [...files.map((f) => [f, entitlementsOf(f)]), ...bundles.map((b) => [b, ENTITLEMENTS]), [app, ENTITLEMENTS]];
}
function signApp(app, identity) {
  for (const [target, entitlements] of signPlan(app)) {
    execFileSync('codesign', ['--force', '--options', 'runtime', '--timestamp', '--sign', identity,
      ...(entitlements ? ['--entitlements', entitlements] : []), target], { stdio: 'inherit' });
  }
}

async function main() {
  const withEngine = process.env.ASK_EDEN_NO_ENGINE_BUNDLE !== '1';
  // First, before anything is built: app/ has them (npm ci in app/ installs the packages).
  if (withEngine) checkAppDir(APP_DIR, APP_DIR, 'app/ (npm ci in app/ installs the packages)');
  const { packager } = await import('@electron/packager');
  const electron = JSON.parse(fs.readFileSync(path.join(APP_DIR, 'node_modules', 'electron', 'package.json'), 'utf8')).version;
  const stage = fs.mkdtempSync(path.join(os.tmpdir(), 'ask-eden-'));
  const put = (from, to = from) => { fs.mkdirSync(path.dirname(path.join(stage, to)), { recursive: true }); fs.cpSync(path.join(APP_DIR, from), path.join(stage, to), { recursive: true }); };
  for (const f of ['backend-launch.js', 'backend-share.js', 'update-feed.js', 'features/updates.js']) put(f);
  for (const f of ['main.js', 'preload.js', 'local-browser.js', 'page-path.js', 'approval-sheets.js', 'quick.html', 'quick-preload.js', 'loading.html', 'loading.css']) put(`eden/${f}`);
  put('eden/build/icon-1024.png');
  put('eden/build/boot-sound.wav');
  for (const f of fs.readdirSync(path.join(APP_DIR, 'eden', 'build')).filter((n) => /Template(@2x)?\.png$/.test(n))) put(`eden/build/${f}`);
  fs.copyFileSync(path.join(APP_DIR, 'eden', 'package.json'), path.join(stage, 'package.json'));
  try { put('jarvis-home.json', 'eden/jarvis-home.json'); } catch { /* JARVIS_HOME or ~/JARVIS V1 */ }
  const [folder] = await packager({
    dir: stage, name: NAME, platform: 'darwin', arch: 'arm64', out: path.join(APP_DIR, 'dist'), overwrite: true,
    icon: path.join(APP_DIR, 'eden', 'build', 'icon.icns'), extendInfo: path.join(APP_DIR, 'eden', 'extend-info.plist'),
    appBundleId: BUNDLE_ID, electronVersion: electron, quiet: true,
    // The Electron zip npm already cached (else one made from node_modules/electron), as
    // J.A.R.V.I.S.'s release takes it: never downloaded, so GitHub being down can't stop a build.
    electronZipDir: electronZipDir(electron),
  });
  fs.rmSync(stage, { recursive: true, force: true });
  const app = path.join(folder, `${NAME}.app`);
  if (withEngine) {
    addEngine(path.join(app, 'Contents', 'Resources'));
    addHelpers(app);
  }
  fs.writeFileSync(path.join(app, 'Contents', 'Resources', 'update.json'), `${JSON.stringify({ feed: process.env.ASK_EDEN_UPDATE_URL || DEFAULT_FEED })}\n`);
  await flipMacApp(app); // in the Electron binary: before signing
  const identity = teamIdentity();
  if (identity) signApp(app, identity);
  else execFileSync('codesign', ['--force', '--deep', '--sign', '-', app], { stdio: 'inherit' });
  if (identity) {
    const info = execSync(`codesign -dvv "${app}" 2>&1`, { encoding: 'utf8' });
    if (!info.includes(`TeamIdentifier=${TEAM}`)) throw new Error(`signed by a team other than ${TEAM}: refused`);
    console.log(`Signed with team ${TEAM}`);
  } else {
    console.log(`No team ${TEAM} Developer ID certificate in the keychain: signed ad hoc (local testing only; not notarized)`);
  }
  if (withEngine) { // the finished, signed app
    checkApp(app);
    checkHelpersIn(app, { signed: Boolean(identity) });
  }
  return app;
}

module.exports = { main, addEngine, addAppDir, checkApp, addHelpers, checkHelpersIn, minimumMacos, signPlan, NAME, BUNDLE_ID, TEAM, DEFAULT_FEED };
if (require.main === module) main().then((a) => console.log(`Built ${a}`)).catch((e) => { console.error(e); process.exit(1); });
