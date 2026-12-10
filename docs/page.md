<!--
For Michael: the text for the Homebase page on thisnamespace.com (roadmap 6.2).
Everything below the line is the page. The numbers are from main at 028d11c on 10 Dec 2026.
Before you publish, run `swift test` and `gh run list --branch main` again and update the
"What has been checked" section, so each number still has a command and a result behind it.
-->

# Homebase

A family assistant for iPhone, iPad and Mac. It keeps your calendars, reminders and chores in view, and lets you choose which AI does the thinking. It lives on your devices. There is no Homebase server.

Homebase is a working title. The name may change before it ships.

## Why it was built

Someone close was using a cloud assistant for family life, and couldn't tell where their data went.

Homebase starts from that question. Before any feature, it decides what may leave the device, where to, and who switched it on. Then it proves the answer with tests that run on every change.

## How it works

- **Every source starts off.** Calendars, reminders, photos and the rest are switched off on a fresh install. For each one you choose what Homebase may do (off, read only, read and write) and, separately, what a cloud AI may see (nothing, titles and times, everything).
- **One way out.** Every network request in the app goes through one function, which checks the host against a list. A host is on the list only while a source you switched on, or the AI you chose, declares it. With everything off, the list is empty.
- **You choose the brain.** Apple's on-device model is the default. You can pick Claude, ChatGPT or Gemini with your own key, or Ollama on your home network. A cloud brain sees only the sources you share with it, and each send is listed in Settings, Sent log, without its contents.
- **The brain proposes, you decide.** When the AI wants to add an event or tick off a chore, Homebase checks the proposal against what you allowed. For each kind of change you choose: ask each time, allow and tell me, or never. Deletes, anything from an email and anything from an AI app on a Mac always wait for your tap.
- **Calendar and reminder contents are never copied.** Homebase reads them live from the device each time. What it does keep (your settings, skills, facts you saved and the sent log) is sealed with AES-256-GCM, with the key in the Keychain, readable only after Face ID, Touch ID or your passcode.
- **It works with no AI.** Today, To do, the Board, clash checks, the morning briefing and adding events by hand are plain code. They run on any iPhone with iOS 18.
- **Outside the lock, only what you chose.** The widget, notifications and Siri show nothing until you pick a briefing level: Counts only, or Titles, times and names.

## What it would do in a team

Homebase has not been used by a team. The same approach would carry over to a team assistant without changing shape:

- Each tool the assistant can reach is a source with its hosts declared. It starts off, and someone switches it on on purpose.
- What the AI may see is set per source, apart from what the assistant may do with it. A model can draft from a ticket title without reading the customer's message.
- The AI proposes and the team's rules decide. Anything that deletes, or leaves the organisation, waits for a person to confirm.
- The sent log answers "what left, and where to" without a meeting.
- The claims are tests in CI, so a change that breaks one fails before it merges, not after an audit.

## What it reads, writes and sends

Every source starts switched off. For each one you choose what Homebase may do (off, read only, read and write) and, separately, what a cloud brain may see (nothing, titles and times, everything).

| Source | Reads | Writes | Sends |
| --- | --- | --- | --- |
| Calendars | Events from every account on the device | Events you confirm, or that the brain adds under Allow and tell me | Nothing. iOS syncs your calendars as it does today |
| Reminders | Open reminders, those ticked off today, and lists | Reminders you add, change, tick off or delete on the To do tab, and those the brain proposes and you confirm or allow | Nothing. A list you share in Apple's Reminders app reaches the family through iCloud, as it does today |
| Nudges | Events, the device's birthday calendar and chores, live, only while Homebase is unlocked | In the vault: which nudges are on, and hashed keys of the clashes seen and the nudges sent, with their times. No titles or names | Nothing. They are local notifications that iOS holds until the morning time |
| Memory | Facts saved in Homebase | Facts you or the brain add | Nothing |
| Photos | Dates, types, burst picks, favourite, hidden and edited marks of photos on this device, to find screenshots older than 30 days and the extra shots in bursts (Settings, Photos, Clean up). Whether a photo is on the device, by asking PhotoKit for its first bytes with downloads off; photos only in iCloud are counted and skipped, never downloaded. Full access is asked for; limited access works on the photos you chose. Later: places and small previews, for duplicates, blurry shots and look-up | Moves photos you confirm to Recently Deleted, and Photos asks too. Never a favourite, a hidden photo or a whole burst. A delete always waits for your tap, whatever you choose under "When the brain proposes a change" | Nothing. A cloud brain or AI app gets photo ids, dates and labels at most ("old screenshot", "burst extra"), never the photos, places or text in them. Nothing about your photos is kept: a scan lives only while Clean up is open. iCloud Photos syncs deletes as it does today |
| Microphone (iPhone and iPad) | Your voice, only after you tap the mic in Ask and until you tap it again | Nothing: the text goes into the question box for you to check | Nothing. On iOS 26 and later, iOS may first need Apple's speech model for your language. Homebase asks before iOS downloads it; no audio or text is sent |
| On-device brain | Your question, the conversation so far, and what Homebase can read | Nothing | Nothing |
| Cloud brain (Claude, ChatGPT, Gemini) | Your question, the conversation so far, and only the sources you share with it | Nothing | To that provider's API, with your key. Each send is listed in Settings, Sent log, without its contents |
| Ollama | As above | Nothing | To the address you type, on your home network |
| AI apps on your Mac (connector) | Only the sources you share with cloud brains, at the same level | Nothing directly: every proposal waits for you | To the AI app on your Mac, which may send it to its provider. Each read is listed in the Sent log |
| Google sign-in for Gmail (not in the app yet) | Nothing from mail | The refresh token, into the vault | Only while Gmail is on: the sign-in page at `accounts.google.com`, in Apple's sign-in sheet; the sign-in code, PKCE verifier and tokens to `oauth2.googleapis.com`. Signing out asks `oauth2.googleapis.com` to revoke the token |

Gmail, Home Assistant and Family sharing are listed in the app as planned and can't be switched on yet.

## What has been checked

Each line says what it rests on, so you can run it yourself. The code is public at [github.com/thisnamespace/homebase](https://github.com/thisnamespace/homebase).

- **The core tests pass.** `swift test` on `main` at `028d11c`, on a Mac with Swift 6.4.2, 10 Dec 2026: "Test run with 226 tests in 27 suites passed". These cover access rules, the network guard, the vault, the briefing, nudges, the AI's proposals and the connector.
- **A fresh install allows no host.** The "Network guard" suite in `Tests/HomebaseCoreTests/PrivacyTests.swift` passed in that run: 6 tests. `freshInstallAllowsNoHosts` checks that the allowed list is empty and that `api.anthropic.com`, `api.openai.com`, `generativelanguage.googleapis.com`, `gmail.googleapis.com` and `example.com` are each refused. Two more tests switch on each source alone (7 cases) and each brain alone (5 cases) and check that it adds only its own host.
- **There is one way out.** `grep -rn URLSession Shared Sources Widget` finds one line, in `GuardedHTTP.send`, which calls the guard before every request.
- **The app says so too.** On an iPhone 17 Pro simulator, the UI test `testFreshInstallAllowsNoServers` opens Settings on a fresh install and finds "Homebase may not contact any server right now."
- **CI runs it all on every change.** [Run 48456034907](https://github.com/thisnamespace/homebase/actions/runs/48456034907), 10 Dec 2026, on `main` at `17fa476`, passed both jobs. On Linux: `swift test`, and the Mac connector's helper answering that Homebase isn't available when it isn't running. On Xcode 27: `swift test` on macOS, the Mac build, and the iPhone build and tests, including the UI test above. Apple's accessibility audit on iPad ran and passed; it is report only for now. On the next merge, [run 48462075961](https://github.com/thisnamespace/homebase/actions/runs/48462075961) on `028d11c` passed the Linux job; the Xcode job was still running when this was written. Other runs on `main` that day show as cancelled because a newer merge replaced them.
- **It has run on a real phone.** It first ran on an iPhone 17 Pro on 8 Dec 2026. This rests on the checklist in `docs/first-run-iphone.md`, not on a command: 3 of its 13 checks have passed on the phone so far, and the other 10 have not been reported yet. It is not on TestFlight yet.
