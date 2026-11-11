# Eden Code for iPhone and iPad: build 11 (2026-11-11)

Branch `fix/ios-smooth` (worktree `JARVIS V1/.claude/worktrees/ios-smooth`). Build number 11 is set in
`project.yml` for Eden Code and its widgets (`CURRENT_PROJECT_VERSION`). Version 1.0.

**Not archived, not signed, not uploaded.** That needs your Xcode sign-in (below). Build 10 never reached the
phone, so build 11 is build 10's fixes plus this work. The build 10 archive (`eden-code-hardening/companion/
build/EdenCode-10.xcarchive`) is no longer needed.

## What changed since build 9

### Build 10's fixes (2026-11-06, `Eden Code/docs/2026-11-06-ios-lag.md`)
- iPhone: the transcript is lazy, with its rows and Markdown cached. A session opens on its newest 100 entries
  and loads older pages as you scroll up. The 8 sessions used last stay in memory.
- The drawer redraws only its slide, and exists only while it shows. The Changes screen is lazy and the
  terminal comes in blocks.
- The home poll slows to once a minute while the iPad's Mac window is open.
- The relay router is installed at launch: no request waits on a knock, relay pairings go straight to the
  relay, the tunnel reuses its port. (Relay-only Macs, such as the cloud server, were unreachable before.)
- iPad's Mac window: one in-memory web store for the app's life, kept across size and text-size changes,
  navy with no white flash, and it finds the Mac again on resume.

### Build 11 (this work, 2026-11-11)
Typing (input lane):
- A keystroke redraws only the text field. Before, it redrew the whole input bar, and on the new-session
  screen the whole screen (40 key presses: 40 redraws of the bar, now 1).
- The demo no longer redraws the session screen every 5 s.

Search (input lane, needs the Mac side below):
- The drawer's search is the Mac's ⌘K search (`GET /api/code/phone/search`): Sessions, Chats, Files, Code and
  Symbols, ranked as on the desktop. It asks after a 250 ms pause in typing and cancels the request before.
- One letter matches session titles on the phone. A file, a line of code or a symbol keeps the search to its
  project (✕ on the chip lets it go): the iPhone has no file view.
- Offline, a Mac that can't be reached, or an older Mac: it matches session titles on the phone and says why.
- With the keyboard up, the results take the room. Inbox, Queue, the Mac and Settings come back when it goes.
- Every result row is one button with its own VoiceOver words.

Background jobs (hunt lane, needs the Mac side below):
- A session's jobs sit on one line above the input bar, with Stop on each. Past two they fold into
  "↳ N running in the background ›", which opens a list (newest first). Open or folded is remembered.

Swipes, scrolling and feedback (hunt lane):
- A swipe is never also a tap on what it started on: the drawer's rows, search results, New session, Inbox,
  Queue, Settings, Send/Steer/Stop, Allow, "N files changed", Land/Discard and artifact cards.
- While a reply streams you can scroll back and read: the screen stays put. "↓" brings you back to the newest.
- An older page that arrives during a flick waits until the list is still (it used to jump a page back).
- A message sent while the session works says "Queued…" or "Steered into the running step." for 6 s.
- "Opening the session…" shows until a session's first answer comes.
- The Changes screen goes back with a swipe from the left edge.
- At large text sizes, two-button rows grow to fit and the Changes title stays one word. Changes' back,
  Read aloud, Kept and "N files changed" are 44 pt targets. Small grey text is at AA contrast.

Merging the two lanes (integrator):
- Search results got the swipe guard too. Without it, swiping the drawer shut from a result opened that
  result's session. A UI test failed before the fix and passes now.
- Search group titles and small grey words use the same AA grey as the drawer's day headings.

### Needs the Mac side (Eden Code)
Eden Code `main` has all three since 2026-11-11 (`fix/mobile-mac` is merged, up to 7313aab). The Mac app you have
installed is older: it serves them once it's rebuilt and reinstalled from `main`.
- **Search:** `GET /api/code/phone/search` (a44885b, 6f139c3). A Mac without it answers 404, and the phone matches
  session titles itself, with "Eden Code on your Mac can't search yet: update it there."
- **Background jobs:** the `background` field in the phone view (d2fa8c6) and the `bg_stop` action (3d98ce3). A
  Mac with neither shows no jobs line. (Eden Code `fix/ios-hunt` 6b32b0c adds the same `bg_stop`: it isn't needed
  any more and would clash with `main`, so don't merge it.)

## Tests (2026-11-11, one headless iPhone 17 Pro simulator, iOS 27)
- The whole EdenCode scheme on the merged code with build number 11: **113 tests, 0 failures**. That's 86 unit tests
  (EdenCodeTests) and 27 UI tests on the demo (EdenCodeUITests, 8 minutes). Log: `/tmp/eden-mobile/integrator/
  final.log` and `final.xcresult`.
- Tests that had never run before now pass: the large-text test (c494a015), the fixed UI walk (fc3ee7c3) and the
  review's two SwipeGuard tests (57eac649).
- The merge fix's test failed before the fix (`red.log`: swiping shut from a search result opened that session)
  and passes now.
- Typing speed, pre-merge input lane (a412e5ee) against the merged build, run in turn twice on the same
  simulator (ComposerSpeedTests):
  - A key redraws the same things in both: the field only, the input bar once (at the first letter), the
    new-session screen once and the drawer once.
  - A streamed update redraws only the live reply.
  - Main-thread time per key was within noise. A plain SwiftUI text field, the same code in both builds,
    measured 1.4–4.8 ms in these runs. Logs: `/tmp/eden-mobile/integrator/ab/`.
- Apple's accessibility audit (HuntTests) still lists 76 findings, mostly contrast over the glass and a few small
  targets (`final-shots/accessibility-audit.txt`). The test only reports them and doesn't fail. Nobody has
  sorted them yet.
- Before re-running: a "Developer Tools Access" password prompt left on the locked screen makes every
  simulator's app launches hang. Eden Code's test `tests/test_code_debugger.py::test_a_real_c_program_stops_steps_and_ends`
  raises it through lldb-dap while Developer Mode is off (00:44, 02:31 and 04:04 today).
  Cancelling it (end the SecurityAgent and the leftover debugserver) grants nothing. For it to stop, either turn
  on Developer Mode (`DevToolsSecurity -enable`, your admin password) or make that test skip when Developer Mode
  is off.

## Screenshots (demo mode, iPhone 17 Pro simulator)
In `/tmp/eden-mobile/final/`:
- Search: 01 (Sessions and Chats), 02 (Files, Code and Symbols), 03 (dark), 14 (kept to one project)
- Sessions: 04 (a long session), 10 (dark), 05 (typing in the input bar)
- Background jobs: 06 (open), 07 (folded), 08 (two on the line)
- 09: Changes
- 11: reading back while a reply streams, with ↓
- 12: after a swipe shut from a search result (the open session stays)
- 13: a queued follow-up

(macOS empties `/tmp` when the Mac restarts: copy them elsewhere to keep them.)

## Archive and upload (after you sign in to Xcode)
1. Xcode › Settings › Accounts: sign in with the account for team 8CV4X23Y2T (App Store Connect access).
2. Then, in Terminal (or tell Claude "upload Eden Code build 11"):

```sh
cd "$HOME/Ask Eden And Model Router For Query Gen/JARVIS V1/.claude/worktrees/ios-smooth/companion"
git log -1 --oneline                  # the build 11 commit on fix/ios-smooth
xcodegen generate                     # the Xcode project from project.yml (no change expected)

# Archive (signs with your account; uploads nothing)
xcodebuild archive \
  -project JarvisCompanion.xcodeproj \
  -scheme EdenCode \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath build/EdenCode-11.xcarchive \
  -allowProvisioningUpdates

# Check: both say 11
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-11.xcarchive/Products/Applications/EdenCode.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-11.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeWidgets.appex/Info.plist

# Export and upload: ExportOptions.plist says method app-store-connect, destination upload, team 8CV4X23Y2T.
# This is the only step that uploads.
xcodebuild -exportArchive \
  -archivePath build/EdenCode-11.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export-EdenCode-11 \
  -allowProvisioningUpdates
```

3. App Store Connect › Eden Code › TestFlight: build 11 shows after processing (usually 10–30 minutes). Add it
   to your internal testing group if it doesn't join by itself.

(`scripts/archive.sh` is the Jarvis app's script, not this one: it archives the JarvisCompanion scheme.)

## What to test on the phone
First rebuild and reinstall Eden Code on the Mac from `main`. Without that, search falls back to titles and
there's no jobs line.
1. **Typing:** in a long session, type fast, also while a reply streams. It should keep up with your thumbs.
2. **Search:** open the drawer and type two or more letters: "Searching your Mac…", then Sessions, Chats, Files,
   Code and Symbols. Open a session and a chat from it. Tap a file: the project chip, then ✕. Turn on Airplane
   Mode and search: titles on the phone, with a note. Try VoiceOver on the results.
3. **Swipes:** swipe the drawer shut from a session row and from a search result: nothing opens. Swipe right
   starting on Allow, Send or Stop: only the drawer opens.
4. **Reading back:** while a reply streams, scroll up: the screen stays. Tap ↓. Flick back through a long
   session: no jumps.
5. **Background jobs:** in a session running 3 or more background jobs, open the "↳ N running" line, then stop
   one.
6. **Feedback:** send a message while the session works (Queued or Steered). Open a session over the relay
   (cellular): "Opening the session…".
7. **Changes:** swipe from the left edge to go back.
8. **Large text:** at the largest size (Settings › Accessibility › Display & Text Size), check an approval card
   and the Changes screen.
9. **iPad (build 10's checks, still open in TODO.md):** leave the Mac window open more than 30 s with no offline
   banner. Away from home, open the cloud server's window through the relay, background the app and come back.

## Known, not fixed
- A streaming reply's update costs about 9–11 ms of main thread on a long reply (laying out one long Text and
  its Markdown). The screen, transcript and input bar aren't redrawn by it. Next to try: fewer live updates, or
  Markdown parsed off the main thread.
- The input bar's shadow may be re-rendered on each key and caret blink. It needs an Instruments check on a real
  iPhone.
- Every search error other than 404 (busy, 401, 5xx) says "Can't reach your Mac". The wording is wrong; titles
  still show.
- At the largest text size: the drawer list shows about 1.5 rows, and the title pill and the card's
  "Reply in…/Always…" links are still cut.
- Swiping right on the new-session starters row also opens the drawer.
- The input bar's Dictate button has a hit area of about 10 × 13 pt.
- The Changes screen's 20 pt left-edge strip takes taps and vertical scrolls that start in it.
- The demo's code search shows the same sample lines for every file type (App Review sees the demo).
- Nothing here ran on a real iPhone or against a real Mac.
