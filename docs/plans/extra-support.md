# Plan: Check-ins and extra support

12 Dec 2026. Research and design only; no code changed. Written by the cloud session, which can't build or run the app, from a conversation with Michael on 12 Dec, `main` at d58096d and the open pull requests. Apple's behaviour comes from its documentation where a source is given (Sources). Forum posts are marked as such, and anything not checked that day says so.

The idea: Inglenook asks whether a thing has been done, on the days it is due, and keeps asking until you answer. It keeps a record, gets more insistent in steps, can sit with you while you do the thing, and learns what works. All of it is optional, offered as an accessibility add-on designed with ADHD in mind. Examples here use invented names.

## 1. What is already there to build on

| Need | Already in the repo |
| --- | --- |
| Deciding what to ask, worded at the briefing level | `NudgeBuilder` and `NudgeSettings` in `InglenookCore/Briefing/Nudges.swift` (#24) |
| Scheduling local notifications at each refresh | `NudgeScheduler`, `BriefingScheduler` |
| Running without the vault, in the background | `BackgroundNudges`: a `BGAppRefreshTask` that reads only EventKit and `LockScreenSettings` (#37) |
| Chores | A chore is a repeating reminder on the To do tab (#13). Ticking one moves it to its next date |
| A spoken conversation that carries on across the app | `HandsFreeCall`, open in #67 |
| A list of what Inglenook has learned, with a switch per source | Open in #58 |
| Siri opening Inglenook to listen | `TalkIntent`; "Nook" as a second name is open in #66 |
| Email and calendar tidy | `docs/plans/email.md` (4.5, 6a) and #40. Nothing here changes them |

Nothing in the app registers a notification action or category yet, sets a notification sound, or uses AlarmKit, Live Activities or HealthKit.

## 2. What is possible and what isn't

| Wanted | Works? | Minimum OS | Notes |
| --- | --- | --- | --- |
| Ask again and again until answered | Yes | iOS 10 | An app can't wake itself to decide to ask again. The whole chain is scheduled in advance and the rest cancelled on an answer |
| Many pending asks | Limited | | 64 pending requests per app, a system limit [S2]. One developer found the last 64 added were kept, not the soonest [S3, forum], so never go over |
| Done and Snooze buttons on the notification | Yes | iOS 10 | Not checked on 12 Dec; the app has none yet. The handler runs in the app's process with the vault closed |
| A custom sound | Yes | iOS 10 | `aiff`, `wav` or `caf`, under 30 seconds, in the bundle or in `Library/Sounds` of the app's container or app group [S1] |
| The sound is a voice saying your name | Yes | | Render speech to a file on the device, or record one. Rendering with `AVSpeechSynthesizer` was not checked on 12 Dec. The file sits outside the vault: see rule 10 below |
| Sound through silent mode and a Focus | Yes | iOS 26 | AlarmKit, with the user's permission and `NSAlarmKitUsageDescription` [S4] |
| Your own voice clip on the AlarmKit alarm | Not reliably | | Reports through iOS 26.5 of `Library/Sounds` files falling back to the default, and bundled ones not looping [S6, forum] |
| AlarmKit when the user has locked or hidden the app with iOS's own setting | No | | Alarms silently fail [S5, Apple's FAQ on the forum]. Inglenook's own lock is not that setting, but prove it on the phone |
| Louder each time | No | | An app can't set the notification volume. Insistence comes from the clip, the gap between asks, and the step up to an alarm |
| Speak when the phone is unlocked | No | | It can speak through the notification sound, or once the app is open |
| A name Siri can wake it by | Yes | iOS 16 | Every phrase must contain the app's name, and a synonym counts [S10, S11]. "Nook" alone can't be a phrase |
| Stop asking when a dose is logged in Apple Health | Yes, read only | iOS 26 | HealthKit reads medications and dose events [S8]. A developer found no way to write a dose [S9, forum] |

AlarmKit on the iOS 27 betas: one developer reports alarm audio with no lock screen alert under a Focus, open as FB23754550 [S7, forum]. Test under each Focus before relying on the alarm step.

## 3. The design

### Check-ins

- A check-in has a question, the days it applies, a start time and a last time: "Have you taken your morning medication?", every day, from 08:00, last ask 11:00.
- Three answers: Done, Ask me later (10 minutes, 30 minutes, 1 hour, or after my next event), Skip today.
- With no answer it asks again at the check-in's own gap (default 20 minutes) until an answer or the last time.
- Done records the time. The row stays on Today all day and reads "Done at 08:14". Tapping a done row shows the time and Undo; it does not toggle.
- A medication check-in can't be marked done twice in a day. Inglenook records, and never advises on a dose.
- At the last time an unanswered check-in becomes "Not marked". Tomorrow starts clean, and check-ins never join Overdue.
- Today gets a section at the top, "Still to do today". The only count shown is today's: "4 of 6 done". No streaks.
- A check-in is one of two kinds. A chore that is already an Apple reminder stays one, with "Keep asking until done" as a switch on it. Medication, meals and anything private are Inglenook's own, kept in the vault and never written to Reminders.
- A check-in can be a routine: "Morning: medication, breakfast, teeth", one step showing at a time.

### The ladder

Each step is optional, per check-in:

1. A soft sound and a banner.
2. A voice clip: "Sam, morning check-in."
3. A longer clip that says it twice, with the gap shrinking: 20 minutes, 10, then 5.
4. An AlarmKit alarm, iOS 26 and later, with the default alarm sound until a custom one is proved.

It stops at the last time or after a set number of tries. Any answer ends the climb, and Ask me later restarts it from step 1. "Pause check-ins" always asks for an end time.

A clip follows the briefing level as text does. At Counts only it says the person's name and "check-in". The full question is spoken only at Titles, times and names.

### History

- One entry per check-in per day it was due: done with the time, skipped with the time, or not marked. Plus how many times it asked and how often it was put off. A paused or not-due day has no entry.
- "Not marked" is what Inglenook knows. Any past day can be corrected to "I did this" with a time, or "I missed this", and keeps the label "Added later".
- For a reminder-backed chore the vault holds the reminder's id, the state and the time. The title is read live. A chore ticked in Apple's Reminders is recorded as done at that time.
- Each check-in has a History screen: a month grid in symbols, the last 14 due days, one line of fact ("Done 7 of the last 8 Tuesdays"). Export as PDF or CSV through the share sheet.
- It applies to every check-in, whatever it is for.

### Shaping the day

Agreed by Michael on 12 Dec, borrowed from apps built for this:

1. Today as a timeline with a now line, and "in 25 minutes" beside each time.
2. Say or type everything on your mind in Ask; the brain proposes tasks with time estimates.
3. "Break this down" on any To do row.
4. A rough day switch: keep the essentials, propose moving the rest to tomorrow in one confirm.
5. Routines as steps (above).
6. A timer on a task, shown on the Lock Screen.
7. Start a check-in on arriving home or after the last event, in place of a clock time.

Items 1, 4, 5, 6 and 7 need no brain. Left out: streaks and pet games, body doubling with strangers through a server, and app blockers.

### Sit with me

A timed session in which Inglenook keeps you company by voice while you do one task.

- "Sit with me while I do the washing up, 20 minutes." It says the task and time back and starts the countdown.
- It stays quiet, speaks at the points chosen (halfway, 5 minutes left, or "Still on the washing up?"), and you can talk at any time. "I'm stuck" gets the next small step.
- At the end it asks "Done?", records the time, and asks "Anything to note?".
- Three levels: the timer and the mark only; scripted spoken prompts; a conversation with the brain. The first two need no brain.
- It has no personality and does not praise or scold. A session always has an end.
- Build it on `HandsFreeCall` (#67), which already keeps the phone awake and unlocked "like a call". Two things differ: a session ends on its timer, not after 8 seconds of silence, and the conversation is not kept except a note the user asks for.

### Learning what works

- Every entry also records planned and actual length, time of day, which step was answered, and an optional note.
- Patterns are plain counting, shown only from 5 entries up and always with the count: "Washing up takes about 14 minutes. You usually plan 20."
- The brain proposes one change at a time as a proposal with its evidence. A skipped suggestion stays away for a month.
- A change can run as a 7 day trial, one per check-in, ending in before and after and a choice to keep it.
- Inglenook may suggest when to ask about medication, never a change to a dose or a prescribed time.
- Check-ins become one more source on the What Inglenook knows screen (#58), starting at Ask me.

### An opt-in add-on

Decided by Michael on 12 Dec: opt-in, presented as an accessibility add-on, because not everyone needs it.

- For everyone: a check-in that asks once, with its history; the timeline; the timer on a task.
- In the add-on, off until switched on: keep asking until done, the ladder, routines, the Now view, break this down, the rough day switch, Sit with me, and learning what works.
- One question in setup ("Do you want extra help with remembering and starting things?"), default Not now. Then Settings, Accessibility: a recommended set, and a switch per feature.
- Per person. When off it is absent: no greyed-out rows, nothing recorded.
- Inglenook never asks for or stores a diagnosis, and never describes the person to a brain.

### The name

Decided by Michael on 12 Dec: the assistant answers to "Inglenook" and to "Nook", and Siri can wake it by either. That is #66. No face, no personality, and the badge still names the brain.

## 4. Where it meets the rules

**Rule 10, writing from the lock screen.** The rule says nothing is written from the lock screen: an intent that changes data opens the app and goes through Face ID. Marking a check-in done from a notification, the widget or the Watch is such a write, and the notification handler runs with the vault closed. Three ways:

- **A. Done opens Inglenook.** Face ID, then the write. No rule change. A few seconds each time, several times a day.
- **B. A ledger outside the vault.** Done from the notification appends one line to a small file beside `LockScreenSettings`: an opaque key for the check-in, the day, the state and the time. No title, name or question. At the next unlock Inglenook moves the lines into the vault and empties the file. Rule 10 gains one named exception. The precedent is the hashed clash keys kept in `LockScreenSettings` since #37.
- **C. B, as a switch per check-in**, off by default.

Recommended: B. The whole point of a check-in is the answer, and an answer that costs an unlock gets swiped away.

**Rule 10, what sits outside the vault.** The pending chain can be cancelled without the vault if notification identifiers are built from the same opaque key. A background top-up, like `BackgroundNudges`, needs each check-in's times and its wording at the briefing level in `LockScreenSettings`, which the rule already allows. A voice clip is a third thing outside the vault: iOS reads it while the app is locked. At Counts only it holds a first name and the word "check-in".

**Rule 6.** History, notes and patterns are learned items: listed in What Inglenook knows, with where they came from, editable and deletable. Reminder titles are read live, never copied.

**Rule 4.** Your own tick needs no validator, as now. A brain's suggestion to change a check-in is a proposal and waits for Confirm. Nothing a brain says can mark a check-in done.

**Rule 12.** Everything except the conversation level of Sit with me, break this down, the brain dump and suggestions is plain code. AlarmKit, HealthKit medications and anything else newer than iOS 18 goes inside `#available`.

**Rule 3.** Apple Health medications and Location are new sources: a `ConnectorManifest` entry each, off by default.

## 5. What it reads, writes and sends

| | |
| --- | --- |
| Reads | Reminders it is already allowed to read. Later, if switched on: medications and dose events in Apple Health; location, for "when I get home" |
| Writes | Its own check-ins, history, notes and patterns, in the vault. The ledger and voice clips outside it, if Michael agrees. Ticks a reminder the user marks done, as now |
| Sends | Nothing. Local notifications and AlarmKit need no server. A cloud brain sees check-ins, notes or patterns only at a sharing level the user sets, with the brass badge. An export leaves only when the user shares it |

No new host.

## 6. Build plan

One pull request each, in order. Branch names `feat/check-ins-1-core` and so on.

1. **Core.** The check-in model, the day's plan of asks (ladder, gaps, last time, tries), wording at each briefing level, history entries and the pattern counts. `InglenookCore` only, tested on Linux.
2. **App.** "Still to do today", Done with its time, Undo, the History screen. The chain scheduled while unlocked, with Done, Ask me later and Skip today as notification actions. Until decision 1 is made, Done opens the app (option A).
3. **Done without unlocking.** The ledger, the widget's tick button, and Siri: "I've done the bins in Inglenook". Needs decision 1.
4. **Sounds and the voice.** Custom sounds per step, the rendered or recorded clip, the shrinking gap. Needs decision 2.
5. **The alarm step.** AlarmKit behind `#available(iOS 26, *)`. Done only when tried on the phone under each Focus.
6. **The add-on.** The setup question, Settings, Accessibility, a switch per feature. Needs decision 4.
7. **Shaping the day.** The timeline and countdowns, the timer on a task as a Live Activity, the rough day switch, routines, the Now view. Then break this down and the brain dump.
8. **Sit with me.** After #67 is merged. Needs decision 3.
9. **Learning what works.** Durations, notes, patterns, then suggestions and trials. After #58 is merged.
10. **Later:** Apple Health medications as a source; Location for "when I get home"; a Lock Screen Live Activity while a check-in waits; a menu bar item on the Mac.

Tests to write, by step:

- 1: every due day ends with exactly one entry; a paused or not-due day writes none; no pattern from fewer than 5 entries; no wording says more than the briefing level allows; a day's plan never asks after the last time or beyond the try limit.
- 2: an answer cancels every pending ask for that check-in; pending requests across the briefing, nudges and check-ins never exceed 64; a medication check-in can't be done twice; Undo restores "waiting" and restarts the chain.
- 3: the ledger holds no title, name or question; unlocking empties it into the vault; a line for a check-in that no longer exists is dropped.
- 4: every clip is under 30 seconds and is deleted with its check-in; at Counts only a clip holds no question.
- 6: with the add-on off, no repeating chain is scheduled, nothing is recorded and none of its screens can be reached; no prompt to a brain contains the setting's name or a diagnosis word.
- 8: a session ends at its timer and releases the microphone; nothing said is in the vault afterwards except a note asked for.
- 9: every suggestion lists the entries behind it; with learning Off no learned item exists; no suggestion touches a dose or a prescribed time.
- All: a fresh install with check-ins set contacts no server.

## 7. Decisions for Michael

**Made on 12 Dec 2026:**

- Check-ins keep asking until marked done for the day, and can be snoozed.
- Custom sounds, his name spoken, and asks that grow more insistent, for a set time, then stop.
- History records missed days and when things were done, for every check-in, not only medication.
- The seven "Shaping the day" features.
- Sit with me, with durations and notes, and the brain learning what works.
- All of it opt-in, as an accessibility add-on.
- The assistant answers to "Inglenook" and "Nook", and Siri can wake Nook.

**Open.** Recommendations in italics.

1. May Done be recorded from the lock screen, through a ledger outside the vault with no titles in it? This changes rule 10. *Yes: option B.*
2. May a voice clip sit outside the vault, holding a first name and "check-in" at Counts only, and the full question only at the top briefing level? *Yes, with a line beside the setting saying so.*
3. Sit with me with the phone face down: keep the screen awake as #67 does, allow listening while locked until the timer ends, or press to talk? *Keep the screen awake, as #67 does. Press to talk later.*
4. What is the add-on called on screen? *"Extra support", with "Designed with ADHD in mind" in its description, the App Store text and the public page.*
5. Is the add-on free for good? *Yes. Accessibility is not a paid tier.*
6. How long is history kept by default: 3 months, 1 year, or until deleted? *1 year.*
7. Apple Health medications as a read-only source? *Later, after the alarm step.*
8. "Nook" is Barnes & Noble's e-reader brand, with live US registrations in class 9 [S14]. Use it in the App Store listing and the public page, or only as a spoken name? *Spoken only until he has taken advice.*

## 8. Sources

Read on 12 Dec 2026.

- S1 `UNNotificationSound`: https://developer.apple.com/documentation/usernotifications/unnotificationsound
- S2 Forum, "Does UNNotificationRequest have a 64-notification scheduling limit?", accepted answer from an Apple engineer (not documentation): https://developer.apple.com/forums/thread/811171
- S3 Forum, a developer's report of which 64 are kept (not Apple): https://developer.apple.com/forums/thread/860039
- S4 AlarmKit, and "Scheduling an alarm with AlarmKit": https://developer.apple.com/documentation/alarmkit
- S5 Forum, "AlarmKit FAQ", posted by Apple (not documentation): https://developer.apple.com/forums/thread/797158
- S6 Forum, AlarmKit custom sounds: https://developer.apple.com/forums/thread/798140 and, on iOS 26.5, https://developer.apple.com/forums/thread/836432
- S7 Forum, AlarmKit on the iOS 27 beta under a Focus (one developer, July 2026): https://developer.apple.com/forums/thread/844479
- S8 WWDC25 session 321, "Meet the HealthKit Medications API": https://developer.apple.com/videos/play/wwdc2025/321/
- S9 Forum, "How to save medication dose with new HealthKit apis?" (a question, not an answer from Apple): https://developer.apple.com/forums/thread/789821
- S10 "Specifying Synonyms for Your App Name": https://developer.apple.com/documentation/sirikit/specifying-synonyms-for-your-app-name
- S11 Forum, an Apple engineer: `INAlternativeAppNames` continues to work for App Shortcuts: https://developer.apple.com/forums/thread/832258
- S12 Due, the reminder app whose Auto Snooze repeats until done (App Store page): https://apps.apple.com/gb/app/id390017969
- S13 Tiimo, on reshuffling a day and estimating task lengths: https://www.tiimoapp.com/product/ai-planning
- S14 A third-party copy of the USPTO record for NOOK, serial 77751835: https://markinton.com/trademark/nook-77751835. The UK register was not checked.
