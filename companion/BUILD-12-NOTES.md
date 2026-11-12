# Eden Code for iPhone and iPad: build 12 (2026-11-12)

Branch `fix/ios-build12` (worktree `JARVIS V1/.claude/worktrees/ios-build12`). Build number 12 is set in
`project.yml` for Eden Code, its widgets and its new notification extension (`CURRENT_PROJECT_VERSION`).
Version 1.0.

**Not archived, not signed, not uploaded, not merged into main.** Archiving needs your Xcode sign-in (below).
Build 11 went to TestFlight on 2026-11-11 (20:49); build 12 is build 11 plus the iPhone redesign.

Build 12 is the iPhone redesign you picked on 2026-11-11 (1A 2A 3A 4A 5A 6A 7B 8A 9B, mockups in
`Eden Code/docs/design/2026-11-11-iphone-redesign/`). It applies to the iPhone only (compact width). An iPad at
full width keeps today's layout: the sidebar, the stacked Changes and the old input bar.

## What's new since build 11, by mockup item

### 1A: the list of sessions is home
- The app opens on its list: Needs you (with the question being asked), Working (each row with its live
  step and time, "Running tests · 3 of 41 · 1:42"), then Recent. "Sessions" heads it, with the search field.
- Today's cost (or a limit past 80 %) sits beside Settings (8A). The Mac is one quiet line at the foot.
- A tap pushes the session in; its back button counts the other sessions that need you ("‹ 1"), and a swipe
  from the left edge goes back. A row swiped left shows Stop and Archive (a waiting session offers Stop).
- A poll that brings nothing new redraws nothing (it redrew the list, the back button and the bar every 5 s).
- The demo's project "jarvis" is now "model router" (the app never shows "Jarvis").

### 9B: a new task starts from the list
- The bar at the foot of the list: the project chip (its menu lists Recent with each project's second line,
  "main · 2 working", then All projects…), the model label, the field, the mic and pictures. The starters stay
  as chips. Start lights the new row on the list.
- The model label and its sheet are the input box's own (5A), so the two read and look the same.

### 2A: search opens full screen
- Recent sessions before you type; then the Mac's groups (Sessions, Chats, Files, Code, Symbols), two rows
  each with Show all; the typed words marked in yellow; "Searching…" on a group still coming, while what's
  found can be tapped. Chats say "You:" or "Eden Code:". A file, a code line or a symbol keeps the search to its
  project, with its whole list.
- Typing redraws only the field; the results follow a quarter-second after you stop.
- For VoiceOver the search is one modal screen (field, Close, results).

### 3A: a session reads as a chat
- Each turn: your words, one line for the work ("Worked 9 min · 12 steps ›"), the reply, a files chip
  ("4 files +42 −7 ›", opens Changes) and the receipt ("✓ 43 tests passed · $1.19"). A tap on the work line opens
  the steps. While it works the line is live: a spinner, the time so far and the step under way. A turn that
  ended on a failed step says "1 failed" in red.
- A finished turn's time is rounded as its receipts say it elsewhere (570 s is "10 min").
- A streaming reply is drawn at most 20 times a second, a paragraph at a time.

### 4A: the approval card on the input box, and on the Lock Screen
- A command that asks shows a small card 8 pt above the input box: an icon and one line ("Run a database
  migration"), the command in small mono (tap for all of it), Deny and Allow (Face ID), and "Always for this
  command" (Face ID; it names its scope). The box stays and reads "Or say what to do instead…": words typed
  there go back as the card's no, with those words. If the Mac refuses them, the box says so and keeps them.
- Questions, plans and asks only the Mac may allow keep the full card above the box.
- Held down on the Lock Screen, the ask's notification has Allow (unlock first), Deny and Reply instead…, in
  the session's own words: the new notification extension (EdenCodeNotify) opens the words the Mac seals.

### 5A: the input box
- A + button, a one-line field that grows, the mic and one round button: Talk when empty, Send once you type;
  while the session works, Stop when empty and Steer once you type, with "Queue instead" above it. Return
  starts a new line; the round button sends.
- "Opus 5.5 · Medium ›" above the box (the mode only for Plan or Bypass, Bypass in orange; hidden while a card
  waits) opens one sheet for model, effort and mode: Model Router and the first models, More models, the five
  efforts, the four modes with Bypass behind Face ID. A pick applies at once.

### 6A: Changes as a list of files, each on its own screen
- The receipt (now with the turn's time and cost), then the files: a dot (orange to review, green reviewed),
  the folder, what's left to do and the +/− counts.
- A file opens on its own screen with line numbers. Tap a line to comment (it reaches the session and stays
  under its line after the app is closed); swipe to the next file. Mark reviewed at a file's end.
- One bar on both screens: Discard (today's Undo all: only what isn't kept, and it asks first), Commit
  ("Write it for me" uses the Mac's commit-message model) and Create PR.
- A Keep redraws 9 rows and its page (it was 86 rows and 4 pages).

### 7B: the Live Activity asks, with receipts
- A session that needs you asks on its own Live Activity: the question, the command in mono, Deny and Allow.
  Allow needs Face ID or the passcode (App Intent authentication), or opens the app. Running sessions show the
  step, a progress bar, the time, the model, the cost and Stop. Done carries the receipt ("18 tests passed · 3
  files changed", "Took 9 min · $0.38"). The Dynamic Island opens on an ask with the same Deny and Allow (whole,
  44 pt targets).
- The app sends its push-to-start token to the Mac, which can then start an activity for a session that asks
  while the app is closed. A card or notification that launches the app opens its session.

### 8A: Usage and the Mac's connection
- Today's cost beside Settings opens Usage: the gauge, each limit and when it resets (counted from now).
- The Mac's line: "Connected through the relay", "Reconnecting… <Mac> is asleep" with the wake card ("Tell me
  when it's back"), and working rows say "Paused while your Mac sleeps".

### Across the app (final merge, 2026-11-12)
- Text grows with Dynamic Type up to AX3 and stops there, as RootView meant: the app's own sizes
  (`Font.eden`) read the phone's setting past that cap, so at AX4 and AX5 their words grew past the app's text
  styles and were cut.
- The list no longer waits for the Live Activities' sync, which asks the Mac for each live session's state
  (up to 10 s over the relay); it runs after the refresh, one at a time (code review finding).
- Line numbers have no thousands separators ("Line 2851"); the edge-swipe strip on Changes is 12 pt, so it no
  longer covers the back button.

## What needs the Mac (Eden Code)
All of it is on Eden Code `fix/build12-mac` (46 commits ahead of `main`, not merged, not rebuilt). The
redesign's routes and fields: each working session's step and when it began, Archive, the effort in the session
view and the new-session options, the card's one-line summary, the search's "You:"/"Eden Code:" and its groups
still coming, the Live Activities' states and push-to-start, the commit route, Usage, the Mac's sleep push, and
the review's four Mac fixes (no ask lost on the way to a Live Activity, build 11 phones keep their
notifications, phone Commit says its secrets card is on the Mac). A contract test reads every route and field
the iPhone uses. Merging it and rebuilding Eden Code restarts it: your call (TODO.md).

On an older Mac the phone still works: rows say "Working…" with no step or time, the label has no effort,
chats show the message without "You:", Changes' Commit and folds say to update Eden Code, and Live
Activities show the title and status as in build 11.

Pushes (the Lock Screen's asks, Live Activities started by push, the wake notice) need your own APNs key for
`com.askeden.jarvis.edencode` in Eden Code › Settings › On your phone: askeden.com's relay pushes only to the
Jarvis app.

## Tests (one headless iPhone 17 Pro simulator, iOS 27, no parallel testing, `nice -n 15`)
On `878b6bd5`, the last code commit (what follows it is these notes), 2026-11-12 01:49–02:30:
- **Whole EdenCode scheme, light: 289 tests.** 206 unit tests (EdenCodeTests), 0 failures. 83 UI tests on the
  demo (EdenCodeUITests, 29 min): 81 passed, 1 skipped (the iPad test, on the iPhone), 1 failed: the held
  notification on the Lock Screen (see Known). Log `/tmp/eden-b12/final/logs/final-light.log`, results
  `final-light.xcresult`.
- **Dark:** the home, session and input-box UI tests (27): all passed (`final-dark.log`).
- **iPad (iPad Pro 11-inch M5):** IPadChangesUITests passed; the iPad keeps today's sidebar, card and input bar
  (`final-ipad.log`, `beside/ipad-keeps-todays-layout.png`).
- Before that, the merged code's unit tests and the 51 UI tests of the merged areas (run A) found what the
  merge broke: the demo search's chats (the composer lane's new conversation) and a large-text test written
  for text past AX3. Both fixed; the 48 tests touched since then passed (run B).
- Apple's accessibility audit (HuntTests): 159 findings, 154 of them contrast; the test reports, it doesn't fail.
- The Mac side wasn't run here. Its lane's own last full run (Eden Code `fix/build12-mac` 1b89e9f): Python 3,656
  passed, 3 skipped; web 1,573 passed, 2 skipped; the contract test covers every route and field the iPhone reads.

## Screenshots (demo mode, iPhone 17 Pro simulator)
In `/tmp/eden-b12/final/` (macOS empties `/tmp` when the Mac restarts: copy it to keep it):
- `beside/`: each mockup (left) beside the app (right): `1A-9B-home`, `1A-swiped`, `9B-menu-started`,
  `2A-search` (before typing, a group still searching, the results), `3A-session` (three states),
  `4A-approval`, `5A-composer` (typing while it works, the sheet, at rest), `6A-changes` (list and file),
  `7B-lockscreen-island`, `8A-usage` (Usage, the Mac asleep with the wake card, the button), `dark-1A-3A`,
  `dark-4A-5A`, `ax3` (home, approval, session at AX3) and `ipad-keeps-todays-layout`.
- `shots-light/`: every screen the UI tests visit; `shots-dark/`: home, session and input box in dark;
  `ax3/`: the app launched at AX3 (Accessibility XL); `shots-ipad/`.

Compared by eye: the screens match the mockups apart from the differences listed under Known.

## Archive and upload (after you sign in to Xcode)
1. Xcode › Settings › Accounts: sign in with the account for team 8CV4X23Y2T (App Store Connect access). The
   sign-in has expired within hours before (build 11's first upload failed on it), so check it first.
2. Then, in Terminal (or tell Claude "upload Eden Code build 12"):

```sh
cd "$HOME/Ask Eden And Model Router For Query Gen/JARVIS V1/.claude/worktrees/ios-build12/companion"
git log -1 --oneline                  # the build 12 commit on fix/ios-build12
xcodegen generate                     # the Xcode project from project.yml (no change expected)

# Archive (signs with your account; uploads nothing). New in build 12: the EdenCodeNotify extension
# (com.askeden.jarvis.edencode.notify, App Group group.com.askeden.jarvis); automatic signing registers it.
xcodebuild archive \
  -project JarvisCompanion.xcodeproj \
  -scheme EdenCode \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath build/EdenCode-12.xcarchive \
  -allowProvisioningUpdates

# Check: all three say 12
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-12.xcarchive/Products/Applications/EdenCode.app/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-12.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeWidgets.appex/Info.plist
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/EdenCode-12.xcarchive/Products/Applications/EdenCode.app/PlugIns/EdenCodeNotify.appex/Info.plist

# Export and upload: ExportOptions.plist says method app-store-connect, destination upload, team 8CV4X23Y2T.
# This is the only step that uploads.
xcodebuild -exportArchive \
  -archivePath build/EdenCode-12.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export-EdenCode-12 \
  -allowProvisioningUpdates
```

3. App Store Connect › Eden Code › TestFlight: build 12 shows after processing (usually 10–30 minutes). Add it
   to your internal testing group if it doesn't join by itself.

(`scripts/archive.sh` is the Jarvis app's script, not this one: it archives the JarvisCompanion scheme.)

## What needs a real iPhone
First merge `fix/build12-mac` into Eden Code's `main` and rebuild it, and add your APNs key (above).
1. **Lock Screen safety:** lock the phone, tap Allow on a session's Live Activity: Face ID (or the passcode)
   must come before anything runs. Deny and Stop work locked.
2. **Asks while the app is closed:** an ask starts its Live Activity by push; with Live Activities off, the
   notification held down shows Allow / Deny / Reply instead… in the session's words. (On the simulator the
   notification never reached the Lock Screen in any run; see Known.)
3. **Approval card and input box:** Allow and "Always for this command" ask Face ID first; words typed under the
   card go back as its no. While a session works, typing turns the button into Steer, with Queue instead.
   Typing should feel instant.
4. **Home:** the back swipe from the left edge, a row swiped left (Stop, Archive), a task started on the list
   over the relay.
5. **Search:** a word in a big project: Code says "Searching…" while the rest can be tapped. With VoiceOver on,
   swiping should stay inside the search.
6. **Changes:** swipe to the next file and back, comment on a line, Keep, Undo, Mark reviewed, Commit, Create PR.
   (Your call: Create PR acts on one tap, as Open pull request did.)
7. **Usage:** numbers against the Mac's Usage pane; close the lid: "Reconnecting… asleep" and the wake card;
   "Tell me when it's back", open the lid, get the notification (a quiet push iOS may hold back, and never gives
   an app swiped away).
8. **Large text:** at the largest size, the list, a session with a card, Changes and Usage.

## Known, not fixed
- **The Lock Screen notification held down (4A's second picture) never showed on the simulator**, in any
  run: the permission is answered and the notification is scheduled, but nothing reaches the Lock Screen
  (the simulator's notification service logged XPC errors at boot). `LockScreenUITests.
  testTheAskNotificationHeldDownHasAllowDenyAndReplyInstead` fails for that reason. Check 2 above, on a real
  iPhone, settles it.
- **Asks don't break through a Focus:** the Mac sends them as time-sensitive, but the app has no Time
  Sensitive Notifications entitlement (TODO.md, your call).
- **On iOS 27 SwiftUI never calls a view's own `==` (nor `.equatable()`):** it compares the bytes each view
  holds. Changes is rebuilt for it (a Keep redraws 9 rows, not 86); other lists still redraw more rows than
  their authors meant (the transcript's rows hold an enum). Measured only on Changes.
- **Apple's accessibility audit lists 159 findings**, 154 of them contrast over the glass (build 11: 76).
  Not sorted.
- **At the largest text sizes:** the session's title pill takes up to four lines; the approval card's
  command sits one scroll below its line inside the card; on the list the new-task bar takes about a
  quarter of the screen. Nothing is cut. A small iPhone (SE) at those sizes wasn't checked.
- **Where it differs from the mockups because iOS draws it:** a row's Stop and Archive are round pills with
  the word under them; the project menu has no folder icons and "2 working" isn't blue; a code line in the
  search shows about 41 characters, not 42 (iOS's mono font is a little wider); the keyboard is iOS 27's.
- **By design (later items replace earlier pictures):** the input box's + takes the orb's place (5A over
  the orb in 03 and 04); 3A folds the steps, so 04-approval-a's steps card and first reply sit inside
  "Worked 5 min · 4 steps ›"; 9B's bar replaces 1A's New session button; the session's back button ("‹ 1")
  replaces the menu button.
- **The demo:** a strip at the top says it's sample data (it pushes every screen down about 43 pt); "Chat
  list redesign" shows the share-sheet session's sample conversation (only Passkey sign-in, Fix
  share-sheet crash and Resume after restart have their own words); the search's chats are 14 and 9 min
  ago, not 12 and 9.
- **VoiceOver inside the search** (one modal screen) is unproven: the simulator has no VoiceOver.
- Nothing here ran on a real iPhone or against a real Mac on `fix/build12-mac`.
