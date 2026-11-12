# Eden Code for iPhone and iPad: build 13 (2026-11-12)

Branch `fix/ios-build13` (worktree `JARVIS V1/.claude/worktrees/ios-build13`), from `fix/ios-build12` with three
lanes merged: `fix/b13-a11y`, `fix/b13-store` and `fix/b13-reliable`. Build number 13 is set in `project.yml`
for Eden Code, its widgets and its notification extension (`CURRENT_PROJECT_VERSION`). Version 1.0.

**Not archived, not signed, not uploaded, not merged into main.** Archiving needs your Xcode sign-in (below).
Build 12 went to TestFlight on 2026-11-12 (02:36). Build 13 is build 12 made ready for the App Store: no Mac
change is needed for it.

## What's new since build 12

### Words you can read, light and dark (fix/b13-a11y)
- Every text colour keeps 4.5:1 wherever it sits, also on the bare wallpaper at its worst place, light and
  dark: secondary text is darker, blue words a deeper blue, and white words sit on a deeper blue
  (`accentFill`) or orange (`orangeFill`). Plain orange, green and red are now only for dots and fills; ticks,
  crosses, risk words and the mode word use their deeper inks. The input box's placeholder, grey and blue too.
  A unit test (`ContrastTests`) measures every token and fails on build 12's colours.
- Settings' headings, footnote and version are readable on the wallpaper; "Pair another Mac" is blue.
- VoiceOver: Usage reads "Today, $4.51" and its model lines as one element; the approval card's command is a
  button again.
- Largest text (AX3): the approval card's command shows whole under its line on a 6.1-inch iPhone or bigger.
  An iPhone SE at AX3 was checked: no words cut, every control reachable.
- Apple's audit walk now has a dark pass, Usage, a search with results and a file's own screen, and names the
  element behind each finding.

### Ready for the App Store (fix/b13-store)
- Privacy manifests in the widget and notification extensions (they had none); the app's manifest declares
  User ID and Device ID (App Functionality, linked, never tracking) for the relay's sign-in at askeden.com.
- Pushes: the phone names its push service as the Mac does (`sandbox` or `production`, read from the build's
  provisioning profile). TestFlight and App Store phones were already right; Debug builds registered no
  pushes at all before.
- The launch screen is the app's own background (it was a full blue screen); no Bonjour key (nothing browses);
  a clearer local network prompt.
- A crash fixed: an `edencode://pair` link with "²", "½" or Arabic-Indic digits in its address.
- "Eden Secretary" no longer shows: a card with no question says "Eden Code needs your OK.", and the relay
  pairing hint names the Eden app.
- Pairing errors are printed in Debug builds only.
- "Try a demo" (App Review's way in, in Release builds too) is UI-tested from a fresh install.
- `Eden Code/docs/app-store/CHECKLIST.md` and `review-notes.md`: what App Store Connect asks, drafted.

### Steady, and clear when something's wrong (fix/b13-reliable)
- Each screen says what's wrong in plain words and recovers: a relay that's down says "Can't reach your Mac"
  (it said "HTTP 502"), an unreadable answer says so, Usage says why its numbers didn't come, the search says
  the Mac doesn't know this iPhone anymore on a 401, and Inbox and Queue show the problem instead of "Nothing
  waits on you" or "No to-dos". A message that fails to send keeps what was typed meanwhile.
- Leaving the search stops its ask on the way to the Mac; reopening asks again.
- The transcript: a new entry draws only its own row (1 row, not 27 of 30).
- The demo: each session on the list opens on its own conversation ("Chat list redesign" showed another's).
- The two flaky home UI tests and the Lock Screen's held-down notification (which the simulator can't
  hold) are fixed or checked in code instead.

### Found in the combine and review
- The three lanes merged with one conflict (the Inbox's empty state: the reliable lane's "only when the Mac
  answered" with the a11y lane's deeper green tick). Nothing of either was lost.
- Pairing: the reliable lane's new words for an answer that can't be read ("Your Mac's answer didn't make
  sense... update Eden Code") had replaced pairing's own hint when something other than Eden Code answers at
  the address. A typed address now says to check the address and the port (usually 8765); a scanned code
  says to check Eden Code is open on the Mac. Test: `PairPayloadTests.testAnAddressThatIsntEdenCodeSaysToCheckTheAddress`.
- App Store screenshots: `AppStoreShotsUITests` (skipped unless `EDEN_STORE_SHOTS` names a folder) and a
  Debug-only `-EDENCODEStoreShots` that leaves out the demo's strip. Release builds always show the strip in
  the demo.
- Build number 13 for all three targets.
- Read as a reviewer, the rest of the diff held up: the push environment matches what the Mac's push and
  Live Activity routes accept (`sandbox`, `production`; they refused `development`), every UI-test switch
  is still Debug-only (none in the Release binary), no em dashes, "Jarvis" or "Eden Secretary" in what
  people read.

## Tests (one headless iPhone 17 Pro simulator, iOS 27, no parallel testing, `nice -n 15`)
On `9fe95285` (the three lanes merged, build number 13), 2026-11-12 04:26 to 04:57:
- **Whole EdenCode scheme: 321 tests, 320 passed, 1 skipped, 0 failed.** 237 unit tests (EdenCodeTests; build
  12 had 206), 0 failures. 84 UI tests on the demo (EdenCodeUITests, 29 min): 83 passed, 1 skipped (the iPad
  test, on the iPhone). Log `/tmp/eden-b13/logs/whole-light.log`, results `/tmp/eden-b13/final/whole-light.xcresult`.
- After the review's changes (`a22ba0e1`, `fc3707d8`, `3d0fe5e3`): PairPayloadTests 14 of 14 (one new),
  StoreReadinessTests 6 of 6, ReviewDemoUITests passed (the demo's strip still shows); AppStoreShotsUITests
  skips without its folder and passed on the iPhone 18 Pro Max and the iPad Pro 13-inch (M5).
- **iPad (iPad Pro 13-inch (M5)):** IPadChangesUITests passed (the iPad keeps its stack of Changes).
- **Release build** for the simulator (no signing): succeeded; the app, widgets and notification extension
  all say 13; three privacy manifests; none of the UI tests' switches (`EDENCODEFixtures`, `EDENCODEDark`,
  `EDENCODEStoreShots`) is in the binary.
- `tests/test_companion_project_names.py`: 26 passed.
- Not run here: VoiceOver (the simulator has none), anything on a real iPhone, the lanes' iPhone SE runs
  (the a11y lane's, at AX3: see Known). No Mac change in build 13, so no Mac tests.

## Apple's accessibility audit (HuntTests.testAccessibilityAudit, light and dark)
Apple's audit on 12 screens, light and then dark (`-EDENCODEDark`), on the merged code:
**230 findings, 121 light and 109 dark. Not zero.**

| Screen | Light | Dark |
|---|---|---|
| session 5 (working) | 6 | 6 |
| session 6 (approval card) | 1 | 1 |
| home | 9 | 10 |
| Changes | 13 | 12 |
| a file's diff (new to the walk) | 53 | 51 |
| Inbox | 0 | 0 |
| Queue | 8 | 4 |
| Settings | 1 | 1 |
| Usage | 8 | 2 |
| new task | 7 | 8 |
| search | 8 | 7 |
| search "passkey" | 7 | 7 |

- On the 11 screens build 12's walk had (all but the file's diff): 126, from 431 on build 12's colours (the
  a11y lane's count of the same walk). The same 126 as the a11y lane's own run: the merge changed nothing.
- By kind: 186 "Contrast failed" and 1 "nearly passed", 34 "Hit area is too small" (the diff's 18 pt code
  lines, each a tap target by design), 6 "Potentially inaccessible text" and 3 "Text clipped" that the audit
  ties to no element.
- The contrast findings look like the audit misreading Liquid Glass and the wallpaper: they include the
  near-black 34 pt "Sessions" title and the Changes ticks, which measure 5 to 15:1 in the screenshots, while
  same-coloured words beside them pass. `ContrastTests` checks every colour against the wallpaper's worst
  place instead, and passes.
- Listed apart: 95 words under the keyboard, a bar or a sheet, and 108 of the keyboard's own.
- Files: `/tmp/eden-b13/final/accessibility-audit.txt` (each finding and its element) and
  `accessibility-audit-details.txt`.

## Screenshots
In `/tmp/eden-b13/final/` (macOS empties `/tmp` when the Mac restarts: copy it to keep it):
- `light/` and `dark/`: every main screen (home, session 5, session 6 with the card, Changes, a file's diff,
  Inbox, Queue, Settings, Usage, new task, search, search with results; light also the first screen).
- `shots/`: every picture the UI tests took.

**App Store set** in `Eden Code/docs/app-store/screenshots/` (not committed: that folder is untracked in Eden
Code's main checkout), the demo's sample sessions without the strip, status bar at 9:41:
- iPhone 6.9-inch, 1320 x 2868 (iPhone 18 Pro Max simulator): `iphone-01-sessions`, `-02-session`,
  `-03-approval`, `-04-changes`, `-05-file`, `-06-search`, `-07-usage`.
- iPad 13-inch, 2752 x 2064 landscape (iPad Pro 13-inch (M5)): `ipad-01-session`, `-02-approval`, `-03-changes`.
- PNG, sRGB, no alpha. To make them again (one headless simulator at a time):

```sh
xcrun simctl status_bar <udid> override --time 9:41 --dataNetwork wifi --wifiBars 3 --cellularBars 4 \
  --batteryState charged --batteryLevel 100
TEST_RUNNER_EDEN_STORE_SHOTS=<folder> xcodebuild test-without-building -project JarvisCompanion.xcodeproj \
  -scheme EdenCode -destination "id=<udid>" -parallel-testing-enabled NO \
  -only-testing:EdenCodeUITests/AppStoreShotsUITests
```

## App Store readiness
In the build (details and checks: `Eden Code/docs/app-store/CHECKLIST.md` section 1): privacy manifests in all
three bundles, prompts that say what they're for and nothing extra, `ITSAppUsesNonExemptEncryption` false
(only Apple's encryption), the demo for App Review in Release builds, no test hooks in Release, the
pairing-link crash fixed, the launch screen, the push environment, iPad multitasking, build 13.

Only you can do the rest (CHECKLIST.md section 3): the App Privacy answers (User ID and Device ID, App
Functionality, linked, no tracking: they must match the manifest), an Eden Code section in
askeden.com/privacy (a site deploy: coordinate with the other sessions), the age rating, category, text,
support URL, EU trader status, the screenshots above, and `review-notes.md` pasted into App Review
Information. Risks App Review may raise: 4.2.3 (the relay needs the Eden account, signed in only in the
Eden app; the app works without it on the local network and the demo needs nothing), and Mac-only
pairing, which the demo covers.

## Archive and upload (after you sign in to Xcode)
1. Xcode › Settings › Accounts: sign in with the account for team 8CV4X23Y2T (App Store Connect access). The
   sign-in has expired within hours before, so check it first.
2. Then, in Terminal (or tell Claude "upload Eden Code build 13"):

```sh
cd "$HOME/Ask Eden And Model Router For Query Gen/JARVIS V1/.claude/worktrees/ios-build13/companion"
git log -1 --oneline                  # the build 13 commit on fix/ios-build13
xcodegen generate                     # the Xcode project from project.yml (no change expected)

# Archive (signs with your account; uploads nothing).
xcodebuild archive \
  -project JarvisCompanion.xcodeproj \
  -scheme EdenCode \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath build/EdenCode-13.xcarchive \
  -allowProvisioningUpdates

# Check: all three say 13, and three privacy manifests are in it
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-13.xcarchive/Products/Applications/EdenCode.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-13.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeWidgets.appex/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-13.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeNotify.appex/Info.plist
find build/EdenCode-13.xcarchive -name PrivacyInfo.xcprivacy     # 3

# Export and upload: ExportOptions.plist says method app-store-connect, destination upload, team 8CV4X23Y2T.
# This is the only step that uploads.
xcodebuild -exportArchive \
  -archivePath build/EdenCode-13.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export-EdenCode-13 \
  -allowProvisioningUpdates
plutil -p build/export-EdenCode-13/DistributionSummary.plist | grep aps-environment   # "production"
```

3. App Store Connect › Eden Code › TestFlight: build 13 shows after processing (usually 10 to 30 minutes).
   Then, for the App Store: everything in `Eden Code/docs/app-store/CHECKLIST.md` section 3, the screenshots
   above, and Submit for Review.

## What needs a real iPhone
Install build 13 from TestFlight first.
1. **The demo, as App Review sees it:** delete the app, install it, turn on Airplane Mode, follow
   `review-notes.md` steps 1 to 9 on the iPhone and on an iPad.
2. **Pushes from a production build:** pair with your Mac (with your own APNs key in Eden Code › Settings ›
   On your phone); an ask must arrive as a notification and as a Live Activity. After the export,
   `DistributionSummary.plist` must say `aps-environment` production.
3. **The ask's notification held down** (Live Activities off in Eden Code's Settings): Allow asks Face ID
   first, Deny works locked, Reply instead… sends. The simulator can't hold a notification.
4. **When something's wrong, with a real Mac:** close the lid (the line says asleep, with the wake card),
   turn off the Mac's Wi-Fi ("Can't reach your Mac"), remove the iPhone on the Mac ("doesn't know this
   iPhone anymore", with Pair again), and open Inbox, Usage and Search while it can't be reached.
5. **VoiceOver:** the search keeps you in the field, Close and the results; the approval card's command reads
   as a button; the order on home, a session, Changes and Usage.
6. **The new look:** secondary text is darker and blue is deeper. If you want the audit's contrast findings
   checked, Accessibility Inspector's contrast check on a few screens.
7. Build 12's own list still stands where you haven't done it (Lock Screen Allow behind Face ID, the input
   box and card, home swipes, Changes' actions): `BUILD-12-NOTES.md`.

## Known, not fixed
- **Apple's audit isn't at zero** (above): 230 findings, most of them contrast the audit seems to misread on
  glass. Your call: accept, or check with Accessibility Inspector on a real iPhone.
- **iPhone SE at AX3** (the a11y lane's run, not this one): `SessionChatUITests.testNoWordsCutShortAtTheLargestTextSize`
  fails there only, because it can't scroll back to the first turn; its screenshot shows no word cut. The
  home list shows about one row above the new-task bar there. The approval card's command scrolls inside
  the card on the SE (no room), and shows whole on a 6.1-inch iPhone or bigger.
- **For VoiceOver** the search's list behind it is still in the tree (the search is modal); the session's
  background-jobs bar is an element with no description to the audit (labelling it moved the finding to its
  parent).
- **Not audited:** the widgets, Live Activities, the notification extension and the iPad's layouts.
- **Pushes** need your own APNs key on the Mac (askeden.com's relay pushes only to the companion app); asks
  don't break through a Focus (no Time Sensitive entitlement, your call).
- **Left as they were:** the session's long poll keeps retrying while the app is in the background; on the
  iPad, closing the terminal pane by switching session leaves the Mac's shell open; the pairing screen's
  first step and Settings' unpair note name the Mac's "Settings › iPhone & Watch".
- **Not committed:** `Eden Code/docs/app-store/` (checklist, review notes, screenshots) is untracked in Eden
  Code's main checkout, where the store lane wrote it.
- Nothing here ran on a real iPhone or iPad, or with VoiceOver.
