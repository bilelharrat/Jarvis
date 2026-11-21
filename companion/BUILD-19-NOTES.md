# Eden Code for iPhone and iPad: build 19 (2026-11-20)

Branch `feat/ios-phone-accounts` (worktree `.worktrees/ios-phone-accounts`), from `3a28c8f6` (build 18,
`90f604aa`, plus the Exterminator owner items). Build number 19 is set in `project.yml` for Eden Code, its
widgets and its notification extension (`CURRENT_PROJECT_VERSION`). Version 1.0.

**Not archived, signed or uploaded, not merged.** Build 18 is on TestFlight; 19 is the next free number.

**It needs the Mac's side:** Eden Code (Mac) from `feat/phone-accounts` (Eden Code repo, `6bfc562`,
`de10c5c`; merges cleanly into `feat/editions`). A Mac without it sends none of this: the phone shows what
build 18 showed, and Switch account (never offered there) would say the Mac can't yet.

## What's new since build 18

### A session held by the weekly stop says so, and Switch account frees it
On 2026-11-20 three messages from the phone to session 99 sat behind "Claude account 3", past the weekly
stop (100% of 85%), and the phone showed neither the messages nor why.
- **The banner** above the input box: "On hold: Claude account 3 is past your weekly stop", then "It frees
  up at 6 PM. 3 messages wait for it. Switch account to go on now." and a **Switch account** button
  (`EdenCode/Views/ClaudeAccountViews.swift`, `HoldBanner`). "Switch account to go on now" only when
  another account is under the stop. Another hold (a spending cap) shows the Mac's own words, no button.
- **The waiting messages** show at the end of the chat as dashed bubbles, "Waiting · on hold" under each
  (`WaitingMessages`). When they go, they turn into your usual blue bubbles and the replies follow.
- **"On hold"** in the title pill, the list of sessions and the drawer, in the needs-you orange.
- **The account picker** (a sheet from Switch account; also the last row of the model sheet, "Claude
  account · Automatic · Claude account 3 · past your weekly stop"; on the iPad, the last row of the model
  popover): Automatic (what the Mac's Settings picks, "now Claude account 3"), then each account with its
  week ("Week 44% used · resets Tue 9 AM", "Week 100% used · past your 85% stop · resets 6 PM") and a
  meter. An account not signed in on the Mac can't be picked. A pick goes to the Mac at once
  (`POST /api/code/phone/account`); the sheet closes when the session is free.
- The reset time reads as the Mac's stop line does: "6 PM", "tomorrow 9 AM", "Tue 9 AM".
- Largest text: the banner stacks (words above the button) and every word wraps; VoiceOver reads the
  banner as one ("On hold: …. It frees up at 6 PM. …") with the button after it, each waiting message as
  "Waiting, on hold: …", each account row with its week and "selected" on the one in use.
- The demo has the held session (debug builds only, session 98, for the tests): not in the shown demo.

## Tests (headless iPhone 17 Pro and iPad Pro 13-inch (M5) simulators, iOS 27, one job at a time)
On this branch (build number 19), 2026-11-20 18:31 to 19:40, on simulators made for this run:
- **Whole EdenCode scheme on the iPhone 17 Pro: 436 tests, 431 passed, 3 skipped, 2 failed.** 330 unit tests
  (EdenCodeTests), 2 failures; 106 UI tests on the demo (EdenCodeUITests, 43 min), 103 passed, 3 skipped
  (2 iPad-only, the App Store screenshots without their folder), 0 failures.
- The 2 failures are the Live Activity tests in `LockScreenTests` (`testAnActivityOverHereIsToldToTheMac…`,
  `testTheAppShowsEachSession…`): no activity starts on the freshly made simulator. They fail the same
  way on build 18's line (`3a28c8f6`) on the same simulator; nothing here touches Live Activities.
- **New:** `ClaudeAccountTests` 8 of 8 (the Mac's view with its waiting messages, hold and accounts; an
  older Mac's view; the Mac's answer and Automatic sent as null; each row's words; reset times; the
  banner's words; switching frees the demo's held session; an older Mac says it can't yet).
  `ClaudeAccountUITests` 3 of 3 on the iPhone: the held session's banner, waiting messages and "On hold",
  Switch account › Claude Code's own, the banner goes and the messages go in; the model sheet's Claude
  account row; the largest text (AX XXXL) with Apple's text-clipped audit on the banner and the picker.
  On the iPad Pro 13-inch (M5): the 8 unit tests and the held-session UI test passed (the other 2 are
  iPhone-layout tests and skip there).
- **Against a throwaway Mac engine** (`feat/phone-accounts` on its own temp folders, mocked keychain,
  fake Claude accounts: "Claude account 3" at 100% past the 85% stop, Claude Code's own at 44%; a session
  with 3 messages held): the simulator paired with it, showed the session "On hold" with the banner and the
  3 waiting messages, Switch account › you@example.com; the engine pinned the session to its own account,
  the 3 messages went in order ("reply 3"), its line said "as picked on your phone", and the phone's
  audit log has "Switched an Eden Code session's Claude account".
- Mac side (Eden Code repo, `feat/phone-accounts`): `test_code_phone_accounts.py` and the plan, phone,
  week-stop, companion and task suites, 236 passed (the 99 nearest the change again after the last
  wording fix); web tests (code-claude-plan, companion, app) 41 passed.
- Not run: VoiceOver (the simulator has none), a real iPhone or iPad, the iPad's whole suite.

## Screenshots
In `/private/tmp/edsearch/phone-accounts/` (macOS empties `/tmp` when the Mac restarts: copy it to keep it):
- The demo (iPhone 17 Pro): `phone-accounts-1-held.png` (banner, waiting messages), `-2-picker.png`,
  `-3-switched.png` (the messages went in), `-4-model-sheet.png` (the Claude account row),
  `-5-big-held.png` and `-6-big-picker.png` (largest text).
- Against a throwaway Mac engine: `phone-accounts-live-0-list.png` to `-live-3-switched.png`.

## Archive and upload (after you sign in to Xcode)
1. Xcode › Settings › Accounts: sign in with the account for team 8CV4X23Y2T (App Store Connect access).
2. Then, in Terminal (or tell Claude "upload Eden Code build 19"):

```sh
cd "$HOME/Ask Eden And Model Router For Query Gen/.worktrees/ios-phone-accounts/companion"
git log -1 --oneline                  # the build 19 commit on feat/ios-phone-accounts
xcodegen generate                     # the Xcode project from project.yml (no change expected)

# Archive (signs with your account; uploads nothing).
xcodebuild archive \
  -project JarvisCompanion.xcodeproj \
  -scheme EdenCode \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath build/EdenCode-19.xcarchive \
  -allowProvisioningUpdates

# Check: all three say 19, and three privacy manifests are in it
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-19.xcarchive/Products/Applications/EdenCode.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-19.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeWidgets.appex/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-19.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeNotify.appex/Info.plist
find build/EdenCode-19.xcarchive -name PrivacyInfo.xcprivacy     # 3

# Export and upload: ExportOptions.plist says method app-store-connect, destination upload, team 8CV4X23Y2T.
# This is the only step that uploads.
xcodebuild -exportArchive \
  -archivePath build/EdenCode-19.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export-EdenCode-19 \
  -allowProvisioningUpdates
plutil -p build/export-EdenCode-19/DistributionSummary.plist | grep aps-environment   # "production"
```

3. App Store Connect › Eden Code › TestFlight: build 19 shows after processing (usually 10 to 30 minutes).

## What needs a real iPhone
Install build 19 from TestFlight, with the Mac on `feat/phone-accounts`.
1. **A held session:** with an account past your weekly stop, send a message from the phone: the banner
   says why and when it frees up, the message shows as waiting. Switch account › Claude Code's own: the
   banner goes, the messages go in, the session's line says "as picked on your phone".
2. **VoiceOver** on the banner, the waiting messages and the picker's rows.

## Known, not fixed
- The phone shows the accounts the Mac knows and their last checked week; it doesn't ask Claude for fresh
  numbers itself (the Mac checks them as before).
- The weekly stop itself is set on the Mac only (Settings › Models); the picker's footer says so.
- At the largest text an email can break mid-word in the picker ("you@example.c / om"): no space to break at.
- `SessionScreen.swift` has an older `Text + Text` the compiler warns about (iOS 26 deprecation), not
  touched here.
- Nothing here ran on a real iPhone or iPad, or with VoiceOver.
