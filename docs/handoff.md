# Homebase: handoff to the session on the MacBook

Written 8 Dec 2026, 23:45 UTC, by the cloud session that built the repo so far. It is a snapshot of that moment: tell the new session to read it, and delete it once its first jobs are done.

## Who and what

Michael Day (GitHub: thisnamespace) is building Homebase, a family assistant for iPhone, iPad and Mac, with Android planned. It is a personal tool and a public showcase build.

- Repo: https://github.com/thisnamespace/homebase (public). Work from `main`, currently at `7cdcbba` (merge of pull request #9).
- Read first, in this order: `AGENTS.md` (12 rules that do not bend), `README.md`, `docs/first-run-iphone.md`.
- The idea in one line: an on-device orchestrator. No Homebase server, no own APIs. Data leaves the device only through a channel the user switches on.

## State on 8 Dec 2026

- Merged to `main`: #1 core and first iPhone app, #5 iPad and Mac and the Claude Desktop connector, #6 briefing, widget and Siri, #8 older iPhones with no AI model, #9 iPhone 17 Pro readiness.
- Open: Dependabot #3 (`actions/checkout` 4 to 7) and #4 (`swift-crypto` 4.5.2 to 5.2.0). Issue #2: accessibility audit findings; the iPad audit is report only until that is fixed.
- CI on pull request #9, run 48172123015, attempt 2: macOS 27.0.1, Xcode 27.2 (27B52), Swift 6.4.2; 82 core tests pass on Linux and macOS; `scripts/setup-mac.sh --no-open` creates the project; the Mac app builds; the iPhone app builds and `testFreshInstallAllowsNoServers` passes on an iPhone 17 Pro simulator on iOS 27.2; the iPad audit reports 30 findings.
- CI on `main` after the merge, run 48181527634 on `7cdcbba`: passed, Linux and macOS jobs both.
- Michael says he connected his iPhone 17 Pro to the MacBook and ran Homebase on it. That is the first run on a real device. What he saw has not been recorded yet.

## What changes now that there is a Mac

The cloud session had no Swift toolchain and no Xcode, so every build happened in CI, 30 to 40 minutes a run. On the Mac you can build and test before pushing:

```sh
swift test                      # core tests, 82 expected
scripts/setup-mac.sh --no-open  # recreate Homebase.xcodeproj after changing project.yml
xcodebuild build -project Homebase.xcodeproj -scheme HomebaseMac CODE_SIGNING_ALLOWED=NO
```

`.github/workflows/ci.yml` has the exact simulator commands CI uses for the iPhone tests and the iPad audit. Copy them from there.

Things that exist only on this Mac and must stay out of git:

- `Config/Local.xcconfig` holds Michael's Apple team ID. It is ignored by git. Don't print it in pull requests or logs.
- `Homebase.xcodeproj` is generated. Change `project.yml`, never the project file.
- Anything from Michael's real calendars. Rule 7: no real family data in the repo, tests, screenshots or issues. If a screenshot from the phone is needed, use invented events.

## First jobs, in order

1. **Record the first run.** Go through the 13 checks in `docs/first-run-iphone.md` with Michael. For each: passed, failed, or not tried, and what he saw. Ask which Apple Account type signed the build (free or paid), and note the iOS and Xcode versions. Then update the "Tried on a real phone?" column and the sentences in that file and in `README.md` that say nothing has run on a real phone. One pull request.
2. **Fix what failed.** The cloud session rated checks 9, 10 and 11 the least certain: the widget reading the calendar under the app's permission, the app group shared by the app and widget on a signed build, and Siri's follow-up question for "Add a family event in Homebase". Also unproven until now: Face ID with the Keychain key, `scripts/setup-mac.sh` copying the team out of the project, and how the larger on-device model on the 17 Pro answers Homebase's prompt (`OnDeviceBudget` reads the model's context size at run time).
3. **Check light and dark on the phone** (check 12). The app sets no colour scheme of its own, so it should follow the phone. Michael wants it to look native and polished in both.
4. **Rebuild the widget. Michael asked for this on 8 Dec after seeing it on his phone.** His words: Apple's Calendar widget "is better than our current widget". He is right: ours is a headline and up to 4 plain text lines (`Widget/BriefingWidget.swift`, 98 lines). His reference is Apple's medium Calendar widget in dark mode:
   - Left column: the weekday in small red capitals, the date as a large number, then all-day events as rounded chips.
   - Right column: a grey "TOMORROW" label when today is done, an event count, then each event with a vertical bar in its calendar's colour, the title in that colour, and the time range in grey underneath.
   - What Homebase should add that Apple's widget lacks: an orange dot on clashing events and the person each event belongs to.
   - At the "Counts only" level the right column shows numbers only (events, first start time, clashes), never titles or names. Keep `.privacySensitive()` on anything from the calendar.
   - The widget needs structured items, not strings: time range, title, person, calendar colour, all-day flag, clash flag. Add them to `BriefingBuilder` in `HomebaseCore` with tests, and keep `Briefing.lines` for the notification and Siri. Rules 10 and 11 still apply: nothing beyond the briefing level, and no vault, keys, brain or network in `Shared/Briefing/`.
   - Do small, medium and large. Build it with Xcode previews using invented events, then check it on the phone in light and dark and in a widget stack. One pull request.
   - Michael's screenshot of his own Calendar widget shows real names and appointments. Don't put it, or anything copied from it, in the repo or a pull request.
5. **Offered, not yet agreed:** two things from the mockups that the app lacks. Mail-style event rows (round initials, time and chevron on the right, an orange dot on clashing events) and a capsule Confirm / Skip control. Ask before building. One pull request.
6. **Later:** issue #2, then make the audit blocking again; try the Mac connector with Claude Desktop (never run end to end); Android phase 1 when Michael says "build phase 1".

## How Michael wants work done

- Name the leadership habit a change shows before writing code. For the repo as a whole: decide the data boundary before code and prove it in CI.
- Agents write on a branch; Michael reviews and merges. One pull request per piece of work, always against `main`. Never stack one branch on another: it went wrong once (#7).
- Only claims that can be measured. Every pull request says what was run, with the command or CI run and its result, and what was not run.
- Every pull request states what the change reads, writes and sends.
- Conventional Commits with a capital subject, for example `Feat: Add the morning briefing`.
- Prose in commits, pull requests, README and docs: British English, no em dashes, no filler words such as "robust" or "seamless". Short paragraphs. Say what the thing does.
- The app must stay useful with no AI model, and must still launch on iOS 18 (rule 12).
- Keep his employer and team sizes out of anything public.

## Decisions already made (don't reopen without asking)

- Brain: Apple's on-device model by default. Other routes are Homebase as a connector for Claude Desktop on the Mac, and API keys (Claude, OpenAI, Gemini, Ollama) as an option.
- A "decisions brief v2" from another session was compared and not adopted. The original plan stands.
- Skills are data the user approves; no downloaded or generated code.
- The briefing level (off, counts only, details) is one setting covering the notification, the widget and Siri. Only `LockScreenSettings` lives outside the encrypted vault.
- Look: native to each platform, light and dark, following the phone's setting. No theme switch.
- Android: version 1 is the no-AI core with no `INTERNET` permission, in `android/` in the same repo, four phases, not started.

## Links

- Brief, the plan in force: https://claude.ai/artifact/8jKnNUjf5p5fd2NBPLKono
- Android build plan: https://claude.ai/artifact/PEAHs5P1pmoHGvr24jLp4c
- Screen mockups, light and dark for both platforms: https://claude.ai/artifact/1p8yr8eFwztzctTYrTVQ9w
- Running notes, kept in Michael's Claude project as `claude/homebase.md`. Update them after each merged pull request if the session can reach the project.

## Known gaps in this handoff

- The first-run results are unknown. Don't assume any of the 13 checks passed.
- Whether a free Apple Account can sign the app group and data protection entitlements was not confirmed from Apple's capability table. Michael's build answers it: ask which account he used.
- The 8,192-token context figure for the 17 Pro came from a developer forum thread, not Apple's documentation. The code reads the value at run time.
