# Inglenook

A family assistant for iPhone, iPad and Mac that orchestrates your calendars, reminders and the AI you choose. It lives on the device. There is no Inglenook server.

**The promise.** We never see your data. Inglenook keeps and learns what makes it better for your family, encrypted on your devices, and you can see, correct and delete all of it. You decide, source by source and brain by brain, what sees your data, and action by action, what it can do.

Renamed from Homebase on 10 Dec 2026, because Homebase is also a UK DIY chain. The app's name, Siri phrases and words on screen say Inglenook. Since 12 Dec 2026 the Xcode project, targets, Swift modules, bundle ids and the `inglenook-mcp` helper say Inglenook too, and so does the GitHub repository. Only the family encryption labels keep the old name, because they are protocol constants. Status: builds in CI for all three with Xcode 27, and its tests run on an iPhone 17 Pro simulator. It first ran on a real phone, an iPhone 17 Pro, on 8 Dec 2026; [First run on an iPhone](docs/first-run-iphone.md) lists what has been checked there. It is not on TestFlight.

| Build | Scheme | For |
| --- | --- | --- |
| iPhone | `Inglenook` | Your phone: Today, To do, Board, Ask and Settings, with a tab bar |
| iPad | `Inglenook` (same app) | A sidebar layout and the Board, made for a kitchen wall |
| Mac | `InglenookMac` | The same app on the Mac, plus a connector so Claude Desktop can use Inglenook on your normal plan |

## What it does today

- Locks behind Face ID, Touch ID or your passcode, and locks again whenever it goes to the background.
- Reads your calendars and reminders on the device, iCloud and Google accounts included, and shows the next 7 days with clashes per family member.
- Answers questions with a brain you pick: Apple's on-device model (the default), Apple's larger model on Private Cloud Compute (iOS 27, no key needed), Claude, ChatGPT, Gemini with your own key, or Ollama on your home network.
- Holds a conversation in Ask, so you can follow up ("And Saturday?"). The conversation stays in memory and is cleared when Inglenook locks; it is never saved, because the replies are made of calendar and reminder contents. If you change the brain or what it may read, the next question starts a fresh conversation, so nothing one brain saw reaches another.
- Answers in a few plain sentences, with the events, reminders and facts they are about shown beneath as the same rows as Today and To do, with clashes said in words. The brain only names items by id; Inglenook draws them from what it has read, so a made-up id shows nothing. Changes an answer proposes wait under it for Confirm or Skip. Apple's models answer through guided generation, so their replies always arrive in the right shape. A cloud brain's reply that can't be read never shows as raw JSON, and a proposal to add an event or reminder you already have is dropped.
- Lets the brain propose changes (add an event, add or tick off a reminder, remember a fact). For each kind of change you choose: Ask each time (the default), Allow and tell me, or Never. Allow and tell me makes the change, shows it in Ask with Undo for 5 minutes, and lists it in Settings, Done without asking. It applies to Apple's on-device model unless you let cloud brains too. Deletes, anything from an email, skills and AI apps on a Mac always wait for your tap.
- Acts for you with a tap: the brain can write a message or an email, share an event as an invite, or run one of your Shortcuts. Each source is off until you switch it on in Settings, Connections, and each action waits under Waiting for you, marked "Leaves this device". Confirm fills in iOS's own Messages or Mail sheet, or the share sheet, and nothing goes until you tap Send there. On the Mac an email opens in your mail app instead. Shortcuts opens only a Shortcut on the list you make in Settings.
- Learns skills: routines the brain proposes, such as "every Sunday at 6pm, check next week for clashes". They are data, not code, and nothing runs until you approve it.
- Keeps a memory of facts you or the brain add, which you can read and delete.
- Adds events by hand with a plain form (the plus button on Today), on any phone, with no AI.
- Captures from a school letter, a screenshot or some text (off by default; switch it on in Settings, Connections, Capture). On Today, tap Capture, then paste, choose a photo or drop something on it. From another app, share to a shortcut that runs "Read this in Inglenook" (Settings, Connections, Capture shows how): Inglenook opens and reads the text, picture or PDF only once you unlock it. Text in a photo is read on the device with Vision, plain code finds the dates, and Inglenook proposes events and reminders. With Apple's model as your brain, it reads the capture too, on the device. With a cloud brain, you can tap Ask on the Capture sheet: it shows exactly what would go before you tap Send. That needs Capture's cloud visibility raised from Nothing. At "Only lines with a date" only those lines go; at "All of it", which only Claude, ChatGPT or Gemini on your own key can get, the whole text goes. Each draft waits for your Add tap, whichever brain found it. Links are never opened: a link goes in the event's notes. Nothing captured is kept.
- Keeps reminders and chores on a To do tab: overdue, today, the next 7 days, later and no date, with a filter per family member. You add, change, tick off and delete them by hand, with no AI. A chore is a reminder that repeats.
- Tidies calendars and reminders (Settings, Connections, Calendars or Reminders, Tidy): duplicate events, calendars with nothing in them for a year either way, reminders ticked off over a year ago, and empty lists. It shows the counts before and after, and you pick what goes.
- Shows a Board: today and tomorrow in large type, one card per family member, clashes and reminders. On iPad it can keep the screen on.
- On the Mac, lets AI apps such as Claude Desktop use Inglenook as a connector (off by default, see below).
- Gives a morning briefing as a notification and a home screen widget, worked out by plain code on the device. No AI and no push server.
- Sends nudges you switch on in Settings, Briefing, each off by default: a clash that wasn't there before, chores overdue (at most once each morning), and a birthday in the next 3 days with nothing else planned that day. They are worked out on the device while Inglenook is unlocked, arrive at the morning notification time, and follow the briefing level. None is sent twice. On iPhone and iPad, a clash added while Inglenook hasn't been opened is caught too: iOS wakes Inglenook in the background now and then, and it reads only the calendar and the small file outside the vault, as the widget does.
- Works with Siri: "Talk to Inglenook", "What's on today in Inglenook", "What's left to do in Inglenook", "Add a family event in Inglenook" and "Add a chore in Inglenook". The app's name has to be in the phrase, and Siri takes "Nook" as the name too: "Talk to Nook", "Wake up Nook".
- Listens in Ask: tap the mic and speak. Speech is turned into text on the device, and Inglenook refuses rather than send your voice to Apple's servers. It can read answers aloud with the best voice installed on the device, or one you pick in Settings, Brain, including your Personal Voice if you allow it. While it speaks, a small Inglenook mark floats over the app with its ember moving to the voice; drag it to any corner, hide it with the chevron, or tap it to open Ask.
- Hands-free on iPhone: when you speak in Ask, a pause sends what you said, the answer is read aloud, and Inglenook listens again. Like a call, the conversation carries on while you move between tabs, with a bar below the tabs to end it. While it lasts the phone doesn't auto-lock; after 20 seconds without a touch the screen dims behind a dark call screen, and it goes dark when you hold the phone to your ear. Tap the mic or End to stop. It stops by itself after 8 seconds of silence, after a minute with nothing happening, when Inglenook locks and when you leave the app, and the brightness goes back to where it was. "Talk to Inglenook", "Talk to Nook" or "Wake up Nook" opens Inglenook, unlocks it with Face ID and starts listening.
- Shares photos from Clean up as copies, with where each was taken removed unless you turn that off, and puts them in an album you pick or name.
- Continues a conversation in the Claude app on iPhone and iPad, on your own Claude subscription. Anthropic doesn't let other apps sign in with a subscription, so Ask hands it over instead: "Continue in Claude" shows you exactly what it would share (your question, the conversation, and only what you share with cloud brains), then opens the share sheet. "Paste Claude's answer" brings Claude's reply back into the thread. Inglenook reads it with plain code, and every change it suggests waits for your tap.

## Which phones

Inglenook runs on iOS 27 and later, on iPhone and iPad.

| Phone | What works |
| --- | --- |
| Any iPhone on iOS 27 or later | Today, To do, the Board, clash checks, the briefing, the widget, "What's on today" through Siri, and adding events by hand or from a typed or spoken line |
| iPhone 15 Pro or newer, with Apple Intelligence on | All of that, plus Ask and skills answered by Apple's on-device model |
| iPhone 17 Pro, 17 Pro Max or iPhone Air | The same, with Apple's larger on-device model. Inglenook asks the model how much it can read and sends up to 80 events, reminders and facts per question, where other phones get 40 |
| A phone that supports Apple Intelligence | Apple's larger model on Private Cloud Compute as the brain, within Apple's daily allowance |
| Any of them with a cloud brain or the Mac connector | Ask and skills through the brain you chose |

Without an AI model, a line such as "Swimming Tuesday 5pm for Ella" is read by the system's date detector and plain code, then shown in the add-event form for you to check. Nothing is added until you tap Add.

## What it reads, writes and sends

Every source starts switched off. For each one you choose what Inglenook may do (off, read only, read and write) and, separately, what a cloud brain may see (nothing, titles and times, everything).

| Source | Reads | Writes | Sends |
| --- | --- | --- | --- |
| Calendars | Events from every account on the device. Tidy (Settings, Connections, Calendars) reads events from a year ago to a year ahead and which calendars are read only, subscribed or birthdays, to find duplicate events and unused calendars, and keeps none of it after the screen closes | Events you confirm, or that the brain adds under Allow and tell me. Tidy deletes the duplicates and unused calendars you pick, each batch in one save. Never an event in a read-only, subscribed or birthday calendar, never a repeating event, never your default calendar. From an event's row in Today you can change it or delete it, only in a calendar that can be changed, and only that one occurrence of a repeating event. A delete always waits for your tap | Nothing. iOS syncs your calendars as it does today |
| Reminders | Open reminders, those ticked off today, and lists. Tidy reads every reminder, ticked off or not, to find those ticked off over a year ago and lists with nothing in them, and keeps none of it after the screen closes | Reminders you add, change, tick off or delete on the To do tab, and those the brain proposes and you confirm or allow. Tidy deletes the old reminders and empty lists you pick, each batch in one save. Never a repeating reminder, a read-only list or your default list. A delete always waits for your tap | Nothing. A list you share in Apple's Reminders app reaches the family through iCloud, as it does today, and a tidy changes it for everyone in it |
| Nudges | Events, the device's birthday calendar and chores, live, while Inglenook is unlocked. With new-clash nudges on, iOS also wakes Inglenook in the background now and then to read the next 7 days' events, live, without opening the vault | In the vault: which nudges are on, and hashed keys of the clashes seen and the nudges sent, with their times. With new-clash nudges on, outside the vault: hashed keys of the clashes seen, and of any clash nudge sent from the background, with its time. No titles or names | Nothing. They are local notifications that iOS holds until the morning time |
| Memory | Facts saved in Inglenook | Facts you or the brain add | Nothing |
| Capture (paste, photo picker, drag and drop, Shortcuts) | Only the item you hand over on the Capture sheet, or to the "Read this in Inglenook" Shortcuts action: no photo library permission is asked for. The action holds its text, picture or PDF (up to 20 MB) in memory and Inglenook reads it only after you unlock; if Capture is off, it is dropped unread. Text in a picture or a scanned PDF is read on the device with Vision. The text and the proposals are held in memory until you add or skip each one, or close the sheet | Events and reminders you add, through Calendars and Reminders and their grants. Every one waits for your tap, whatever you choose under "When the brain proposes a change" | Nothing by default. Links are never fetched. Apple's model reads a capture on the device. A cloud brain sees one only if you raise Capture's cloud visibility from Nothing, and only after you tap Ask on that capture and then Send. At "Only lines with a date": the lines with a date. At "All of it", which goes only to Claude, ChatGPT or Gemini on your own key (Private Cloud Compute and Ollama still get the dated lines): the whole text. Either way it also sends today's date and time zone, and family names if Memory is shared with cloud brains, to that brain's provider. Never the picture. Each send is listed in the Sent log, without the text |
| Photos | Dates, types, burst picks, favourite, hidden and edited marks of photos on this device, to find screenshots older than 30 days and the extra shots in bursts (Settings, Photos, Clean up). For near-duplicates and blurry shots, a preview about 512 pixels across of each photo taken within 10 minutes of another, from this device only, measured on the device with Vision and a sharpness score while Clean up is open. Whether a photo is on the device, by asking PhotoKit for its first bytes with downloads off; photos only in iCloud are counted and skipped, never downloaded. To look photos up (Settings, Photos, Find): dates, types and favourites across the library, and for things in photos or words in them, a preview from this device read with Vision over the dates you type or a range you pick, plus captions and keywords from Photos on iOS 27. Places only to find photos within a kilometre of another photo, never shown or turned into a name. No faces. When you share, the photos you chose, as they look in Photos, from this device only. Full access is asked for; limited access works on the photos you chose | Moves photos you confirm to Recently Deleted, and Photos asks too. Never a favourite, a hidden photo or a whole burst. A delete always waits for your tap, whatever you choose under "When the brain proposes a change". Adds the photos you chose to an album you pick or name, when you tap. When you share, a copy of each photo in a temporary folder, deleted when the share sheet closes. The vault keeps only whether Remove location is on | Only the copies you share, to the app you pick in the share sheet, with where each photo was taken removed unless you turn Remove location off. A cloud brain or AI app gets photo ids, dates and labels at most ("screenshot", "dog"), never the photos, places or text in them, and its searches can't look for words in photos. Nothing about your photos is kept: a scan or search, its previews and measures live only while Clean up or Find is open. iCloud Photos syncs deletes as it does today |
| Microphone (iPhone and iPad) | Your voice, only after you tap the mic in Ask and until you tap it again | Nothing: the text goes into the question box for you to check | Nothing. iOS may first need Apple's speech model for your language. Inglenook asks before iOS downloads it; no audio or text is sent |
| Reading aloud | The answer being read, and the list of voices installed on the device. Your Personal Voice only if you allow it when Inglenook asks | In the vault: the voice you chose and the corner the speaking mark rests in | Nothing. The voice is made on the device; no text or audio leaves it |
| Messages | Nothing | Nothing. It fills in Messages' own sheet with the people and words the brain proposed, after you tap Confirm. iPhone and iPad only | Only when you tap Send in Messages. Inglenook doesn't keep the message |
| Mail | Nothing | Nothing. It fills in Mail's own sheet after you tap Confirm. Where the device can't send mail, and on the Mac, it opens a `mailto:` link in your mail app instead | Only when you send it from Mail or your mail app. Inglenook doesn't keep the email |
| Event invites | One event, live from Calendars by its id, when you confirm (Calendars must be on) | An invite file (.ics) with the title, times and place, never the notes, in a temporary folder. It is deleted when the share sheet closes | Only to the people and app you pick in the share sheet |
| Shortcuts | Nothing | In the vault: the names of the Shortcuts you list in Settings, Connections, Shortcuts. The brain is told only those names | Nothing itself. After Confirm it opens the listed Shortcut by name, and the Shortcut does what you built it to do |
| On-device brain | Your question, the conversation so far, and what Inglenook can read | Nothing | Nothing |
| Cloud brain (Claude, ChatGPT, Gemini) | Your question, the conversation so far, and only the sources you share with it | Nothing | To that provider's API, with your key. Each send is listed in Settings, Sent log, without its contents |
| Ollama | As above | Nothing | To the address you type, on your home network |
| Apple Private Cloud Compute | Your question, the conversation so far, and only the sources you share with cloud brains, at the same level | Nothing | To Apple's Private Cloud Compute servers, through iOS. Apple says requests aren't stored, and publishes the server software for researchers to check. Inglenook opens no connection of its own. Each send is listed in the Sent log, without its contents |
| Claude app hand-over (iPhone and iPad) | Your latest question, the conversation so far, and only the sources you share with cloud brains, at the same level. Never mail. Inglenook's own answers are left out when Apple's on-device model wrote them | A line in the Sent log saying where it went and which sources, without the text. A pasted answer stays in memory and goes nowhere; its changes wait for your tap | Only when you tap Share on the preview and choose the Claude app (or another destination) in the share sheet. No host of Inglenook's own: iOS passes the text to the app you pick |
| AI apps on your Mac (connector) | Only the sources you share with cloud brains, at the same level | Nothing directly: every proposal waits for you | To the AI app on your Mac, which may send it to its provider. Each read is listed in the Sent log |
| Google sign-in for Gmail (not in the app yet) | Nothing from mail | The refresh token, into the vault | Only while Gmail is on: the sign-in page at `accounts.google.com`, in Apple's sign-in sheet; the sign-in code, PKCE verifier and tokens to `oauth2.googleapis.com`. Signing out asks `oauth2.googleapis.com` to revoke the token |

Gmail, Home Assistant and Family sharing are listed in the app as planned and can't be switched on yet.

## What shows outside the lock

Inglenook's own data sits behind Face ID. A notification, a widget and Siri all work while the app is locked, so you choose how much they may show in Settings, Briefing. It starts at Off.

| Level | Notification, widget and Siri show | Kept outside the encrypted vault |
| --- | --- | --- |
| Off | Nothing | Nothing |
| Counts only | "4 events, the first at 09:05", "1 clash". The widget words the time as "Next at 09:05". Nudges say "2 chores overdue" or "A birthday on Sunday 13 December" | The level and time. Calendars are numbered, not named. With new-clash nudges on, hashed keys of the clashes already seen, so the background check doesn't repeat one |
| Titles, times and names | Each event, who it's for, and clashes | The level, the time, and which calendar belongs to whom. iOS holds the next 7 mornings' notification text, and the next morning's nudges, until each is due. With new-clash nudges on, hashed keys of the clashes already seen |

The notifications are local. Inglenook works them out for the next 7 mornings each time you open it, so a briefing can be out of date if the calendar changed since. The widget reads the calendar live and hides its events and counts when the phone is locked. It shows today's date and all-day events, then the rest of today, or tomorrow once today's events are over. At Titles, times and names it also reads each calendar's colour to draw the bar beside an event, and marks clashing events. At Counts only it shows the number of events, the next start time and the number of clashes.

Siri's "What's left to do" follows the same level: at Counts only it says how many reminders are due today and overdue, with no titles or names. It says nothing about reminders unless Reminders are switched on in Inglenook.

"Add a family event" and "Add a chore" never add anything from the lock screen. "Add a chore" opens To do with the chore filled in, for you to check and add.

For "Add a family event", Siri passes what you said to Inglenook, which unlocks with Face ID, works out the event with the brain you chose, and shows it for you to confirm.

## How the privacy claims are checked

- `NetworkGuard` is the only way the app reaches the network. A host is allowed only while a switched-on source or the chosen brain declares it. `swift test` checks that a fresh install allows no host at all, and that each source and brain adds only its own.
- The vault (grants, skills, memory, sent log, your API keys) is sealed with AES-256-GCM. Its key is in the Keychain, readable only after Face ID, Touch ID or the passcode, only on this device, never synced. The file also has iOS complete file protection and is excluded from backups. Tests check the sealed bytes don't contain the plain text and that another key can't open them.
- Calendar and reminder data are never copied into the vault. They are read live from iOS each time. What Inglenook learns from them is kept as short facts you can see and delete, never as copies.
- `swift test` checks the no-AI entry path too: how a typed line is split into title, time and person, and that only known family members are picked out.
- `swift test` checks Capture with invented school letters: it starts off with no host, British dates such as "Friday 9 January" and 9/1/2027 resolve to 9 January, and no capture action ever runs without your tap. For brains it checks that the prompt fences the captured text as data and the text can't close the fence, that a cloud send is refused while Capture's cloud visibility is Nothing, that at "Only lines with a date" the request holds only the dated lines, that "All of it" reaches only a brain on your own key, and that drafts from any brain still wait for your tap. It also checks what the Shortcuts action accepts: text cut to 20,000 characters, pictures and PDFs told apart by their first bytes, and nothing over 20 MB.
- `swift test` checks that a fresh install keeps nothing outside the vault, that Counts only keeps and shows no titles or names, and that the briefing is off whenever Calendars are off. It checks that every nudge starts off, that none is sent with the briefing off or twice, that at Counts only a nudge has no titles or names, and that what is kept about sent nudges is only hashed keys. For the background check it tests that nothing is kept outside the vault unless the briefing and new-clash nudges are both on, that the file holds only hashed clash keys, that the background and the unlocked app make the same keys, and that neither repeats a nudge the other sent.
- Requests to OpenAI and Gemini ask the provider not to store them (`store: false`).

## Use Inglenook from Claude Desktop (Mac)

Claude subscriptions can't be used inside other apps, so this works the other way round: Inglenook becomes a connector that Claude Desktop uses.

1. In the Mac app, open Settings and switch on "Let AI apps on this Mac use Inglenook".
2. Build and install the helper from this repository:

   ```sh
   swift build -c release --product inglenook-mcp
   sudo cp .build/release/inglenook-mcp /usr/local/bin/
   ```

3. In Claude Desktop, open Settings, Developer, Edit Config, and add:

   ```json
   {
     "mcpServers": {
       "inglenook": { "command": "/usr/local/bin/inglenook-mcp" }
     }
   }
   ```

4. Restart Claude Desktop, and keep Inglenook open and unlocked.

The helper holds no data and opens no network connections. It passes messages to a socket file inside the Mac app's sandbox folder, readable only by you. When Inglenook is closed or locked, the helper answers that Inglenook isn't available. The first time, macOS may ask whether Claude can use data from Inglenook.

Claude gets five tools: upcoming events, clashes, reminders, memory, and proposing an action. Proposals always wait under Today for you to confirm.

## Build it

You need a Mac with Xcode 27, which needs macOS Tahoe 26.6 or later, and [Homebrew](https://brew.sh).

```sh
scripts/setup-mac.sh
```

The script checks Xcode, installs [XcodeGen](https://github.com/yonaskolb/XcodeGen) if it is missing, creates `Inglenook.xcodeproj` and opens it. CI runs the same script, so this path is tested on every pull request.

In Xcode, pick your team under Signing & Capabilities for the `Inglenook` and `InglenookWidget` targets, then run the script once more. It copies the team into `Config/Local.xcconfig`, which git ignores, so you don't have to pick it again when the project is recreated.

Run `Inglenook` on an iPhone or iPad with iOS 27 or later, or `InglenookMac` on macOS 26. A free Apple Account is enough for your own phone. [First run on an iPhone](docs/first-run-iphone.md) has the steps and a list of what to check, and which of them have passed on a real phone so far.

CI stopped building with Xcode 26 on 8 Dec 2026, so that version is no longer checked.

### Share it through TestFlight

TestFlight needs a paid Apple Developer Program membership. Builds installed from TestFlight last 90 days, rather than 7 from Xcode with a free account.

1. In Xcode, Settings, Accounts, sign in with the Apple Account that holds the membership. Then pick that team (not "Personal Team") for `Inglenook` and `InglenookWidget`, and run `scripts/setup-mac.sh` again.
2. In [App Store Connect](https://appstoreconnect.apple.com), Apps, add a new iOS app with the bundle id `com.thisnamespace.inglenook`. The name must be unique on the App Store; the name on the home screen stays Inglenook.
3. Run `scripts/testflight.sh`. It archives the app with a new build number and uploads it. `scripts/testflight.sh --no-upload` stops after signing, to check it.
4. In App Store Connect, TestFlight, answer the export compliance question for the build, then add testers:
   - Internal testers are people in your App Store Connect team. They get builds straight away.
   - External testers, such as family, get an email or a public link. Apple reviews the first build before they can install it.
5. Each tester installs Apple's TestFlight app and taps the invitation.

Each phone keeps its own encrypted data. Installing from TestFlight over a build from Xcode starts Inglenook afresh on that phone, because the signing team is different.

Core tests run anywhere Swift 6 runs:

```sh
swift test
```

## Layout

- `Sources/InglenookCore`: every rule about access, the network, the brain, skills, memory, the vault, and the connector's MCP handler. No UI and no Apple-only frameworks, so it is tested on Linux and macOS.
- `Sources/InglenookSocket`: the local socket the Mac connector uses.
- `Sources/inglenook-mcp`: the helper Claude Desktop launches.
- `Shared`: the SwiftUI app for iPhone, iPad and Mac. Face ID lock, the vault on disk, EventKit, the screens, the Siri shortcuts and the notification scheduler.
- `Shared/Briefing`: the only app code the widget also gets. It reads the calendar, reminders and the outside-the-lock settings file; it can't reach the vault.
- `Shared/Voice`: speech to text on the device for Ask, and reading answers aloud.
- `Widget`: the home screen briefing widget (iPhone and iPad).
- `UITests`: Apple's accessibility audit on every tab, and flows that add, change and delete an event, a reminder and a remembered fact as a person would. Each flow keeps screenshots in the test report, and CI keeps the report for 14 days, with a screen recording of any test that failed.
- `Assets/AppIcon.icon`: the app icon for iPhone and Mac, an Icon Composer document with the arch and the ember as layers. `scripts/make-icon.py` writes it from `docs/design/logos/app-icon.svg`. `Assets/iOS`, `Assets/macOS`, `Assets/Widget`: the brand's colours, which `scripts/make-colours.py` writes from `docs/design/tokens.json`.
- `docs/design`: the design system. The app keeps the system's own surfaces, controls and text, and adds the tint, four colours with a meaning, the serif in a few places and the arch.
- `Config`: signing settings. Your team ID goes in `Config/Local.xcconfig`, which is not committed.
- `scripts/setup-mac.sh`: gets a Mac ready to build.

## Later

- Android: Gemini Nano now runs on recent Android flagships through ML Kit's Prompt API, so an Android app could keep the same on-device-first design.
- Family, Gmail and Home Assistant connectors, and the rest of Photos: look-up.

## Licence

MIT
