# Inglenook roadmap

Updated 9 Dec 2026 by the cloud Claude session, after reading `main` at 27bc248 and the open pull requests. This is the one list of work. `docs/handoff.md` explains how to work in this repo; this file says what to do next.

## How to work through it

1. Before starting, run `git fetch`, then check open pull requests and branches. Someone else may have taken the item.
2. Take the first item marked **Ready** whose "Needs" are met. An item marked **Waiting on Michael** lists the questions to ask him. Ask; don't guess.
3. One item, one branch (named in the item), one pull request against `main`. Start the description with "Taken by" and who you are.
4. In the same pull request, tick the item here, add the pull request number, and set its status to **In review**. Michael sets **Done** when he merges, or the next agent does on seeing it merged.
5. If you find new work, add it under "Found along the way" with one line on why. Don't grow an item you've taken.

Every item is done only when:
- `swift test` passes, and the `Inglenook` (iPhone) and `InglenookMac` builds succeed.
- CI is green on the pull request. The iPad accessibility audit is report only until M1.
- The README's "What it reads, writes and sends" table is updated if the change reads, writes or sends anything new.
- The pull request says what was run, with commands and results, and what wasn't, including the phone checks still to do.
- No real family data appears anywhere.

Status: **Done**, **In review**, **Ready**, **Waiting on Michael**, **Later**.

## Done so far

| PR | What |
| --- | --- |
| #1, #5 | Core rules, iPhone app, iPad layout and Board, Mac app, Claude Desktop connector (never run end to end) |
| #6 | Morning briefing, widget, Siri "What's on today" and "Add a family event" |
| #8 (carrying #7) | Works with no AI model; iOS 18 support |
| #9 | Xcode 27 in CI, iPhone 17 Pro simulator, `scripts/setup-mac.sh` |
| #11 | First run on a real phone: checks 1, 2 and 4 passed |
| #12 | Widget laid out like Apple's Calendar widget |
| #13 | Reminders and chores on a To do tab; Skills moved into Settings |
| #14 | Handoff to Claude in Xcode, and the three research plans |
| #15 | Info.plist for signed UI test builds |
| #16 | Mic in Ask with on-device speech, answers read aloud, Siri "What's left to do" and "Add a chore" |
| #17, #20 | Conversation in Ask; hands-free voice and "Talk to Inglenook" |
| #19 | Footer and header contrast for the accessibility audit (33 findings to 27) |
| #21, #27, #31, #42, #43 | Photos: rules, clean-up of screenshots and bursts, near-duplicates and blur, look-up, sharing without location |
| #22, #25, #35 | Email core: rules, Google sign-in requests with PKCE, dates and sender checks |
| #24, #37 | Nudges, scheduled while unlocked and from the background |
| #26, #29 | Approval choices per action, and the fixed limits in rule 4 |
| #28 | The design system, copied from Michael's design page |
| #30 | TestFlight preparation: privacy manifests and `scripts/testflight.sh` |
| #32 | Draft of the public page, `docs/page.md` |
| #33 | Act for me: Messages, Mail, invites and Shortcuts, always with a tap |
| #34, #36, #38 | Family core: model, encryption, rules |
| #39 | Continue in Claude |
| #40 | Calendar and reminder tidy-up |
| #41, #44, #45 | Capture: in-app, with a brain, and from Shortcuts |

## 1. Finish what's in flight

- [x] **1.1 Conversation in Ask.** #17, **Done**. It conflicts with #16 in `AskView.swift`, which is now on `main`: merge `main` into `feat/conversation`, keep the mic and read-aloud in the thread layout, and re-run the checks.
- [x] **1.2 Hands-free voice.** #20, **Done**. Includes "Talk to Inglenook" in Siri, which Michael chose on 10 Dec: it opens Inglenook, unlocks with Face ID and starts listening. Branch `feat/hands-free-voice` from `main`. Commit 2d981fe on the Mac's `try/conversation-voice` is the starting point.
  - A pause sends the question, the answer is read aloud, then it listens again. A tap stops it.
  - It never listens while Inglenook is locked or in the background, and stops on lock.
  - Done when Michael has held a three-turn spoken conversation on his phone, and the pull request says on which brain.
- [ ] **1.4 Read answers in the best voice, with the speaking mark.** #48, from the Xcode session. Its checks passed on 10 Dec, but it now conflicts with `main`: merge `main` into it, run the tests again, then merge once green.
- [ ] **1.3 Second round of phone checks.** **Waiting on Michael** (he needs his phone). Branch `docs/phone-checks-2`.
  - Run the checks in `docs/first-run-iphone.md` not yet reported (3 and 5 to 13).
  - Add rows for what has shipped since: the widget at small, medium and large in light and dark, and at Counts only with the phone locked; the To do tab; the mic; reading aloud; the four Siri phrases; a conversation.
  - Record each as passed, failed (with what was seen) or not tried. A failure becomes its own Fix item under "Found along the way".

## 2. Assistant basics

- [ ] **2.1 Test the Mac connector end to end.** **Later**: Michael chose on 10 Dec 2026 to finish the app first. Needs his password and Claude Desktop's config. Branch `docs/connector-test`, plus a Fix branch for each bug found.
  - Steps, also on the Connect Claude Desktop screen in the Mac app's Settings:
    1. Run `InglenookMac`.
    2. `swift build -c release --product inglenook-mcp`, then copy `.build/release/inglenook-mcp` to `/usr/local/bin/`. Michael types his password.
    3. Add the config from that screen to Claude Desktop's config, then restart Claude Desktop. This briefly drops the cloud session's link to the Mac.
    4. In Inglenook on the Mac, switch on "Let AI apps on this Mac use Inglenook". Set Calendars and Reminders to read, and give cloud brains at least titles and times.
  - Done when: "What's on this week?" in Claude Desktop answers from Inglenook; "Add dentist Thursday at 9 for Sam" lands under "Waiting for you" and not in the calendar; the Sent log lists each read. The README's connector section records the result and the versions used.
- [x] **2.2 Nudges, scheduled while unlocked.** **Done**, #24. Agreed with Michael on 10 Dec: a new clash, chores overdue (one nudge each morning), and a birthday in the next 3 days with nothing else planned that day, each with its own switch and all off by default. Branch `feat/nudges`.
  - Rules in InglenookCore (`NudgeBuilder`): which nudges are due, worded at the briefing level. At Counts only no title or name appears. Tests for each kind, the wording at each level, and no repeat of a nudge already sent.
  - App: schedule them at each refresh, as `BriefingScheduler` does for the morning briefing. A switch per kind in Settings.
  - The vault's key needs Face ID, so nothing here may run with the vault closed.
- [x] **2.3 Nudges from the background.** **Done**, #37. Branch `feat/nudges-background`. Hashed keys of the clashes seen sit in `LockScreenSettings`, only while the briefing and new-clash nudges are on: a decision for Michael in the pull request.
  - A `BGAppRefreshTask` that reads only EventKit and `LockScreenSettings`, as the widget does, to catch a clash added while Inglenook hasn't been opened. It can't open the vault, run skills or ask a brain.
  - Done when a clash added in Apple's Calendar produces a nudge without opening Inglenook, at the briefing level. iOS decides when background tasks run, so the pull request says how it was tested.
- [ ] **2.4 Capture from anywhere.** Steps 1 to 4 **Done**: core rules and in-app capture (#41), brains (#44), the "Read this in Inglenook" Shortcuts action (#45). Step 5, the share extension, is **Waiting on Michael**: it needs rule 10 changed. Step 5 to come. Built with the plan's recommended answers; Michael to confirm. Branch `docs/plan-capture`, then `feat/capture`.
  - The idea: share a screenshot, a photo of a school letter, some text or a link to Inglenook, and it proposes events and reminders for you to confirm.
  - The hard part: a share extension can't open the vault, and rule 10 allows nothing else outside it. Write `docs/plans/capture.md` first. It should answer how the item reaches the app (held in memory and handed over as the app opens, or a rule change for one short-lived encrypted file), and read text from images on the device with Vision. Ask Michael before building.
  - Plan in review: `docs/plans/capture.md`, pull request #23. It has 7 decisions for Michael.
- [ ] **2.5 Mail-style event rows and the Confirm / Skip control from the mockups.** **Waiting on Michael**: offered on 8 Dec, not agreed. Branch `feat/mail-style-rows`.
- [x] **2.6 Choose how each action is approved.** #29, **Done**. Agreed with Michael on 10 Dec 2026. Branch `feat/approvals`.
  - Replace the single "Ask before every change" switch per source with a choice per kind of action: Ask each time (the default), Allow and tell me, or Never.
  - "Allow and tell me" runs the action, sends a notification and offers undo for a few minutes. Every such action is listed, as sends are in the Sent log.
  - Fixed limits, now part of rule 4 in `AGENTS.md`: deletes, anything that leaves the house (messages, emails, invites, Shortcuts), anything from an email, and anything from an AI app on the Mac always wait for a tap. "Allow and tell me" applies to Apple's on-device brain; cloud brains get their own choice.
  - An older vault's switch carries over: on becomes Ask each time, off becomes Allow and tell me for the on-device brain only.
  - Done when tests cover each fixed limit, the carry-over, and that no brain can lift a limit.
- [x] **2.7 Act for me with a tap.** **Done**, #33. Agreed with Michael on 10 Dec 2026. Branch `feat/act-for-me`.
  - New sources, each off by default: Messages and Mail (iOS's compose sheets, filled in by Inglenook, sent only when the user taps Send), event invites (share the event), and Shortcuts (opens a Shortcut from a list the user approved in Inglenook). No new hosts: iOS sends messages and email as it does now.
  - Every one of these always waits for a tap (rule 4).
- [x] **2.8 Continue in Claude.** #39, **Done**. Branch `feat/continue-in-claude`.
  - Michael wants Claude on his subscription, not an API key. Anthropic doesn't let other apps sign in with a Claude subscription, so on the iPhone the route is a hand-over: a button in Ask shares the question, the conversation and the context allowed for cloud brains into the Claude app, which answers there. On the Mac the route is the connector (2.1).
  - What Claude proposes comes back only if the user pastes it into Inglenook, where it becomes a proposal like any other.
- [ ] **2.9 Apple's Private Cloud Compute as a brain.** Built and merged (#50); **Waiting on Michael** for Apple's entitlement. Asked for by Michael on 11 Dec 2026. Branch `feat/pcc-brain`.
  - A new brain choice: Apple's larger model on Private Cloud Compute, through the Foundation Models framework on iOS and macOS 27. No API key and no cost to the family within Apple's daily allowance.
  - It counts as a cloud brain everywhere privacy is decided: sources cut to their cloud visibility, no mail, no photo places or text, its changes always proposed as a cloud brain's, and a Sent log line for each send. It opens no connection of Inglenook's own, so the network guard allows no new host.
  - **Waiting on Michael** before it can answer on a phone: Apple gives it only to developers in the App Store Small Business Program (which needs the paid Apple Developer Program) with its managed entitlement assigned; request the entitlement at developer.apple.com/private-cloud-compute, then add it to the app's entitlements. Testing is through TestFlight or ad hoc builds. Until then the app shows why it can't answer.
  - Done when a question on Michael's phone is answered through it and appears in the Sent log, and the pull request says on which phone.
  - Merged in #50. 11 Dec: Michael is in the Developer Program and has applied to the Small Business Program; next, request the entitlement.
- [x] **2.10 Your key, your choice.** **Done**, #51. Asked for by Michael on 11 Dec 2026. Branch `feat/your-key-your-choice`.
  - Continue in Claude is hidden once a brain on your own key is set up.
  - Each source gets a second ceiling, `ownKeyMaxCloudVisibility`, for Claude, ChatGPT or Gemini on your key. Capture can go to "All of it"; Photos and Gmail keep their caps. Everything else, Mac apps included, keeps the standard limits.
  - `docs/privacy-tiers.md`: what each brain sees, what each provider keeps, six gaps (a consent screen first), and the email plan that earns trust.
- [ ] **2.11 Out and about.** Plan merged (#52); **Waiting on Michael** for its questions. Asked for by Michael on 11 Dec 2026. Branch `docs/plan-out-and-about`, then `feat/journey-handoff`.
  - Apple Maps works out leave-by times; the journey opens in Citymapper for public transport in London, Google Maps for other public transport and driving, and Apple Maps for walking and cycling, each a setting.
  - Then London transport warnings (TfL), booking hand-off proposals and National Trust places through Apple Maps.
  - Plan: `docs/plans/out-and-about.md`. It has 4 questions for Michael, two of them about rule 1.
- [ ] **2.12 Things to do, and family profiles.** Plan merged (#52); **Waiting on Michael** for its questions. Asked for by Michael on 11 Dec 2026. Branch `docs/plan-out-and-about`, then `feat/profiles`.
  - A profile per family member in the vault: age (month and year), likes, dislikes, food, access, memberships, notes. A new Profiles source: Nothing, "Ages and interests, no names" (labels like "Child B, 9"), or Everything on your own key.
  - Suggestions: who's free, the weather, Apple Maps places, Ticketmaster events and your brain's web search, scored against everyone's profile, as proposal cards with leave-by, directions and booking links.
  - Profiles grow only through proposals you confirm, after "How was it?".
  - Plan: `docs/plans/things-to-do.md`, with 4 questions for Michael.
- [ ] **2.13 Wishlists and deals.** Plan merged (#52); **Waiting on Michael** for its questions. Asked for by Michael on 11 Dec 2026. Branch `docs/plan-out-and-about`, then `feat/wishlists`.
  - A Reminders list per person ("Wishlist: Sam"), with target prices and prices seen kept in the vault. Gift ideas and "Got it" marks stay private, never on the person's shared list.
  - Deals: your brain's web search checks item names and target prices, weekly when the app opens and more often before birthdays and Christmas. Cards open the shop's page; Inglenook never buys, and has no affiliate links.
  - Plan: `docs/plans/wishlists.md`, with 3 questions for Michael.

## 3. Photos and clean-up

Plan: `docs/plans/photos-and-cleanup.md`. **Agreed**: Michael accepted all 9 recommendations on 10 Dec 2026. Each step below is one pull request, in order. Branch names `feat/photos-1-rules` and so on.

- [x] 3.1 Core rules: manifest text, deletes always confirmed, Photos capped at summary for cloud brains, `photos.find` and `photos.delete` tools. #21, **Done**.
- [x] 3.2 Screenshots and bursts. #27, **Done**.
- [x] 3.3 Near-duplicates and blur. Measure scan time on Michael's phone and put the number in the pull request. #31, **Done**.
- [x] 3.4 Look up by date, place, type, text and labels. #42, **Done**.
- [x] 3.5 Share, with location removed by default. #43, **Done**.
- [x] 3.6 Calendar and reminder clean-up: duplicate events, stale calendars, old completed reminders, empty lists. Find out on the phone whether iOS lets an app delete a subscribed calendar. #40, **Done**.

## 4. Email

Plan: `docs/plans/email.md`. Its 7 decisions were agreed on 10 Dec 2026: all the recommendations. **Waiting on Michael** for him to create a Google Cloud project with an iOS OAuth client and the "Personal" audience. Steps 4.1 to 4.3 need no Google setup and can start once he has agreed the design. Branches `feat/mail-1-rules` and so on.

- [x] 4.1 Core: mail types, and the rule that anything from an email always waits for a tap. #22, **Done**.
- [x] 4.2 Core: PKCE and Google OAuth requests, all through `NetworkGuard`. #25, **Done**.
- [x] 4.3 Core: finding dates, sender checks, the forged-sender test. #35, **Done**.
- [ ] 4.4 On-device extraction with Apple's model behind `#available`. The model gets no tools.
- [ ] 4.5 Clean-up: newsletter groups, archive in approved batches, one-click unsubscribe.
- [ ] 4.6 Outlook through Microsoft Graph, if Michael chooses it.
- [ ] 4.7 README section for email.

## 5. Family connecting

Plan: `docs/plans/family.md`. **Waiting on Michael** for its 8 decisions and for the paid Apple Developer Program: iCloud for this doesn't work with a free account. Branches `feat/family-1-model` and so on.

- [x] 5.1 Family model (core). #34, **Done**. Uses the plan's recommended answers; Michael to confirm.
- [x] 5.2 Family encryption (core), with test vectors. #36, **Done**. Uses the plan's recommended answers; Michael to confirm.
- [x] 5.3 Rules (core). #38, **Done**. Uses the plan's recommended answers; Michael to confirm.
- [ ] 5.4 Join a family, with the safety code. Needs two phones.
- [ ] 5.5 Share person tags, chores and facts.
- [ ] 5.6 "Please add this" requests between parents.
- [ ] 5.7 Remove, leave and rotate keys.
- [ ] 5.8 **Later**: shared skills, then a nearby mode.

## 6. Ship it

- [ ] **6.1 TestFlight.** **Waiting on Michael**. His paid membership is active (11 Dec 2026), and he has applied to the App Store Small Business Program for Private Cloud Compute. `scripts/testflight.sh` archives and uploads; the README has the steps. Once it is active, waiting on Michael to pick the paid team in Xcode, create the app in App Store Connect, answer export compliance, and invite the family. This also ends the 7-day expiry of builds from Xcode.
- [ ] **6.2 The public page on thisnamespace.com.** **Waiting on Michael** to place it. The draft, `docs/page.md`, is in review in #32. That site is a different repo, so this item is the text, written here as `docs/page.md` for him to place. Cover:
  - Why it was built: someone close was using a cloud assistant and couldn't tell where their data went. Don't name the person or the product.
  - How it works, and what it would do in a team.
  - The reads, writes and sends table.
  - Only claims with a command and a result behind them: test counts, the network guard test, CI runs.
  - No employer details.
- [ ] **6.3 App Store listing.** **Later**. Privacy answers must match the reads, writes and sends table. Gmail in a public release needs Google's paid review: see the email plan.

## 7. Android

**Waiting on Michael**: he starts it by saying "build phase 1". The full plan is a Claude doc only he can open; ask him to export it to `docs/plans/android.md` first. The parts agreed on 8 Dec:

- Version 1 is the no-AI core: lock, encrypted vault, calendars, person tags, Today, Board, adding events by hand and quick add, then the briefing notification and widget. No Ask, skills, brains or connectors.
- Same repo, in `android/` (modules `core` in plain Kotlin and `app` in Compose), with `spec/*.json` test cases read by both the Swift and the Kotlin tests.
- No `INTERNET` permission. CI checks the built APK's permissions against `android/allowed-permissions.txt`.
- App id `com.thisnamespace.inglenook`, minimum Android 11 (API 30), target API 36, Kotlin, Compose, Material 3, light and dark. AndroidX and kotlinx only.
- Four phases, one pull request each against `main`: `feat/android-core`, `feat/android-lock-and-read`, `feat/android-add-event`, `feat/android-briefing`.
- Check tool versions on the official pages before pinning them.

Since then, To do and voice have shipped on iPhone, so version 1 on Android is smaller than iPhone. Ask Michael whether To do joins Android version 1.

## 8. Check-ins and extra support

Plan: `docs/plans/extra-support.md`, written 12 Dec 2026 from a conversation with Michael that day. He made seven decisions then; eight are open, listed in the plan's section 7. Each step is one pull request. Branches `feat/check-ins-1-core` and so on. The plan was written by the cloud session without building anything, so treat its Apple facts as leads and check them on the Mac.

- [ ] **8.1 Core.** **Ready**. The check-in model, the day's plan of asks (steps, gaps, last time, tries), wording at each briefing level, history entries and pattern counts, in `InglenookCore` beside `NudgeBuilder`. Tests in the plan's section 6.
- [ ] **8.2 App.** **Ready** after 8.1. "Still to do today" on Today, Done with its time, Undo, the History screen, and the chain scheduled while unlocked with Done, Ask me later and Skip today as notification actions. Done opens the app until decision 1 is made.
  - Done when a check-in on Michael's phone asks, asks again, stops on Done, and shows "Done at" with the time. The pull request says how many requests were pending at the most.
- [ ] **8.3 Done without unlocking.** **Waiting on Michael**: decision 1, which changes rule 10. The ledger, the widget's tick button and a Siri phrase.
- [ ] **8.4 Sounds and the voice.** **Waiting on Michael**: decision 2. Custom sounds per step, the spoken clip, the shrinking gap.
- [ ] **8.5 The alarm step.** After 8.4. AlarmKit behind `#available(iOS 26, *)`. Done only when tried on the phone under each Focus, and with Inglenook locked.
- [ ] **8.6 The add-on.** **Waiting on Michael**: decisions 4 and 5. The setup question, Settings, Accessibility, and a switch per feature.
- [ ] **8.7 Shaping the day.** **Ready** after 8.2; Michael agreed all seven on 12 Dec. The timeline with countdowns, a timer on a task, the rough day switch, routines as steps and the Now view. Then "Break this down" and the brain dump, which need a brain.
- [ ] **8.8 Sit with me.** After #67 is merged; **Waiting on Michael**: decision 3. A timed session on `HandsFreeCall` that ends on its timer.
- [ ] **8.9 Learning what works.** After #58 is merged and 8.2. Durations, notes and patterns, then suggestions and 7 day trials.
- [ ] **8.10 Later.** Apple Health medications and Location as sources, a Lock Screen Live Activity while a check-in waits, and a menu bar item on the Mac.

## Maintenance (any time, small)

- [x] **M1 Accessibility audit (issue #2).** **Done**, #47. Inglenook's own findings are fixed (#19 and later changes); the audit now blocks CI and allows only the 5 Dynamic Type findings iPadOS draws in its tab bar. Branch `fix/accessibility-audit`. 30 to 37 findings on iPad on Xcode 27, mostly Dynamic Type on unlabelled elements, and a few contrast findings in footers iOS draws. Fix what is Inglenook's own, then make the audit blocking again in `ci.yml`. If what's left is drawn by iOS, list it in the issue and say so.
- [x] **M2 Dependabot #3 and #4.** **Done**: both merged on 10 Dec 2026, with swift-crypto 5.2.0 pinned. `actions/checkout` 4 to 7, and `swift-crypto` 4.5.2 to 5.2.0. Merge `main` into each, run the tests, and note in the pull request anything the major version changes. Michael merges.
- [ ] **M3 Retire the handoff.** **Later**. When 1.1 to 2.1 are done, fold what's still useful from `docs/handoff.md` into `AGENTS.md` or the README, and delete it.
- [x] **M4 Rename the app to Inglenook.** **Done**, #49. Homebase is also a UK DIY chain. The display name (so the Siri phrases follow), the permission sentences, every sentence on screen, the words sent to brains and the connector, the widget's text, the README, the public page draft and the phone checklist now say Inglenook. Still to do by hand, before TestFlight: search the name in App Store Connect (the app record needs a name no other app has) and the UK and US trade mark registers, and say "What's on today in Inglenook" to Siri on the phone.
- [x] **M5 Rename the code names.** **In review**, 12 Dec 2026, done before the App Store record exists so the bundle id is right from the start. The Xcode project (`Inglenook.xcodeproj`), targets, modules, bundle ids (`com.thisnamespace.inglenook`), app group, keychain services, widget kind, vault folders and the `inglenook-mcp` helper and its tools. Michael chose a fresh start over a migration: on his own devices, delete the old app, install again and set it up, add the widget again, and change the Claude Desktop config key and path to `inglenook-mcp`.

## Found along the way

- [x] **Apply the design system.** #60, #61, #63, **In review**. Michael asked on 12 Dec 2026 for everything `docs/design` calls for: the app icon from the mark, the colour sets, the speech bubble for Ask, the meaning colours and serif, the polish list, the arch on the lock screen and in empty states, and search on To do. Editing and deleting events from their rows is #64. Not done: `@SceneStorage` (rule 10), and hover effects (no tappable cards yet).
- [x] **Consent before the first send off the device.** **In review**, 12 Dec 2026. Gap 1 in `docs/privacy-tiers.md`: Apple's guideline 5.1.2(i) needs it, and App Review would refuse without it. Before the first question or capture to any brain off the device, a sheet names who gets it, which sources at what level, and what they keep. It asks again for a new brain or host, or when a source would show more than was agreed. Skills wait until you've agreed from Ask. Settings, Brain lists what you agreed to, with Take back. Phone check still to do: the sheet with Claude on a key, Don't send, then Agree and send.

- [x] **A better voice and the speaking mark.** #48, **In review**. Michael found iOS's default voice poor: answers now use the best voice on the device (or one picked in Settings, Brain), with sentence pauses, and the Inglenook mark floats over the app while Inglenook speaks.

- Deletes always need a tap from 2.6 onwards, calendar events included. Until then a calendar delete runs without one when "Ask before every change" is off (found in #21).

- Ticking off a repeating reminder through EventKit moves it to its next due date, as Apple's Reminders app does (found in #15, simulator).
- Apps can't read or set who a reminder is assigned to in Apple's Reminders. Family connecting has to carry "who does this chore" itself.
- The same shared calendar has a different `calendarIdentifier` on each phone.
- The Homebase screens mockups (a Claude design canvas, not in this repo) still show a Skills tab. Michael's to update.
