# Eden Code for iPhone and iPad: build 14 (2026-11-12)

Branch `fix/ios-build14` (worktree `JARVIS V1/.claude/worktrees/ios-build14`), from `fix/ios-build13` (build 13,
on TestFlight). Build number 14 is set in `project.yml` for Eden Code, its widgets and its notification
extension (`CURRENT_PROJECT_VERSION`). Version 1.0.

**Not archived, signed or uploaded from this branch, not merged into main.** But `TODO.md` says build 14 went
to TestFlight at 12:59 from `fix/b14-replies` (`8392d178`: this branch's `e29258f5` plus a chat fix, "an
answer no longer vanishes when work goes on after it"), uploaded by another session. The suite below ran on
`e29258f5`, without that fix. Build number 14 is now taken: the next upload needs 15 (the commands below
say 14, as asked).

## What's new since build 13

### The session's plan folds
A long plan (your session's had 56 steps) filled the screen. Now the plan's heading is a button:
"Plan · 5 of 18 done ›" (`EdenCode/Views/PlanCard.swift`).
- Folded, one line shows under the heading: the step under way (the first one not done). Open, every step
  shows, as before. A tap anywhere on the heading (44 pt or taller) opens or folds it; the heading stays
  under your finger and the list grows below it.
- A plan of more than 3 steps opens folded; a shorter one opens open. Once you fold or open a session's
  plan, it stays that way for that session until the app quits (kept in memory only, per Mac and session).
- VoiceOver: one button, "Plan, 5 of 18 done, collapsed. Current step: Label the Notifications section"
  ("expanded" when open), with a hint.
- Largest text (AX3, the app's cap): the count goes under "Plan" and the steps wrap; no word is cut.
- The words keep build 13's inks (`EdenTheme.muted`, `ink`, `chevron`), light and dark.
- The chat (iPhone) and the iPad's rows both use it, so the iPad's plan folds too. With Reduce Motion on,
  it opens and folds without moving.
- The card's glass sits behind it (as the background jobs' line does): wrapped in it, the open card became
  the heading's frame, so a tap on a step, or VoiceOver's finger on one, found the heading.
- The demo: "VoiceOver labels" now has a plan of 18 steps, 5 done (no other demo session has one).

## Tests (one headless iPhone 17 Pro simulator, iOS 27, no parallel testing, `nice -n 15`)
On `e29258f5` (build number 14), 2026-11-12 12:23 to 13:04:
- **Whole EdenCode scheme: 332 tests, 329 passed, 2 skipped, 1 failed.** 244 unit tests (EdenCodeTests; build
  13 had 238), 0 failures. 88 UI tests on the demo (EdenCodeUITests, 39 min): 85 passed, 2 skipped (the iPad
  test, on the iPhone; the App Store screenshots, without their folder), 1 failed:
  `OpeningUITests.testASessionOnItsWaySaysSo` ("an empty screen while it opens").
- That failure is a race in the test, not this change: it needs "Opening the session" still on screen 2.5 s
  after the session starts loading, while XCTest's launch waits about as long for the app to settle. Alone,
  3 runs each: build 14 failed the first and passed the next 2; build 13 passed 3. Nothing in build 14
  touches opening a session (that test's session has no plan). Logs: `/tmp/eden-b14/logs/whole.log`,
  `opening-rerun.log`, `opening-b13.log`; results `/tmp/eden-b14/results/whole.xcresult`.
- **New:** `PlanTests` 6 of 6 (the heading's words, the step under way, what VoiceOver reads, folded past 3
  steps, the choice kept per session and per Mac, the demo's plan). `PlanUITests` 3 of 3 on the iPhone: it
  starts folded, opens on a tap with the heading still under the finger (its frame only the heading), and
  folds again; it stays open after going back to the list and in again; no word cut at AX3, folded or open
  (Apple's text-clipped audit). Also 2 of 2 in dark (the screenshot runs), and on the iPad Pro 13-inch (M5)
  2 passed, 1 skipped (going back to the list: the iPad keeps it beside the session).
- Not run: VoiceOver (the simulator has none), a real iPhone. No Mac change in build 14.

## Screenshots
In `/tmp/eden-b14/` (macOS empties `/tmp` when the Mac restarts: copy it to keep it), the demo's "VoiceOver
labels" session, from `PlanUITests`:
- `light/` and `dark/` (iPhone 17 Pro): `plan-1-folded.png`, `plan-2-open.png` at the default text size,
  `plan-3-folded-largest.png`, `plan-4-open-largest.png` at AX3.
- `ipad/` (iPad Pro 13-inch (M5), light): the same four in the iPad's rows.

## Archive and upload (after you sign in to Xcode)
1. Xcode › Settings › Accounts: sign in with the account for team 8CV4X23Y2T (App Store Connect access). The
   sign-in has expired within hours before, so check it first.
2. Then, in Terminal (or tell Claude "upload Eden Code build 14"):

```sh
cd "$HOME/Ask Eden And Model Router For Query Gen/JARVIS V1/.claude/worktrees/ios-build14/companion"
git log -1 --oneline                  # the build 14 commit on fix/ios-build14
xcodegen generate                     # the Xcode project from project.yml (no change expected)

# Archive (signs with your account; uploads nothing).
xcodebuild archive \
  -project JarvisCompanion.xcodeproj \
  -scheme EdenCode \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath build/EdenCode-14.xcarchive \
  -allowProvisioningUpdates

# Check: all three say 14, and three privacy manifests are in it
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-14.xcarchive/Products/Applications/EdenCode.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-14.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeWidgets.appex/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-14.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeNotify.appex/Info.plist
find build/EdenCode-14.xcarchive -name PrivacyInfo.xcprivacy     # 3

# Export and upload: ExportOptions.plist says method app-store-connect, destination upload, team 8CV4X23Y2T.
# This is the only step that uploads.
xcodebuild -exportArchive \
  -archivePath build/EdenCode-14.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export-EdenCode-14 \
  -allowProvisioningUpdates
plutil -p build/export-EdenCode-14/DistributionSummary.plist | grep aps-environment   # "production"
```

3. App Store Connect › Eden Code › TestFlight: build 14 shows after processing (usually 10 to 30 minutes).

## What needs a real iPhone
Install build 14 from TestFlight first.
1. **A real long plan:** open your 56-step session: the plan shows folded with its step under way; a tap
   opens it, another folds it; go back to the list and in again, it stays as you left it.
2. **VoiceOver:** the plan's heading reads as one button with the count, collapsed or expanded, and the
   step under way.
3. Build 13's list still stands where you haven't done it: `BUILD-13-NOTES.md`.

## Known, not fixed
- Opening a plan at the foot of the screen keeps its heading where it was and the steps grow below it:
  scroll to read them (as a turn's steps open). The ↓ button then brings you back to the newest.
- The Mac sends each step's words and whether it's done, nothing more, so "the step under way" is the
  first one not done.
- Seen in the AX3 screenshots, not new and not touched here: the background jobs' line above the input box
  cuts its names and Stop at AX3 on the iPhone ("xco…", "St…").
- Reduce Motion (opens and folds without moving) is in the code, not run in a test.
- Nothing here ran on a real iPhone or iPad, or with VoiceOver (the simulator has none).
