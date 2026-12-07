# Homebase

A family assistant for iPhone and iPad that orchestrates your calendars, reminders and the AI you choose. It lives on the device. There is no Homebase server.

Working title. Status: first build, not yet on TestFlight.

## What it does today

- Locks behind Face ID, Touch ID or your passcode, and locks again whenever it goes to the background.
- Reads your calendars and reminders on the device, iCloud and Google accounts included, and shows the next 7 days with clashes per family member.
- Answers questions with a brain you pick: Apple's on-device model (the default), Claude, ChatGPT, Gemini with your own key, or Ollama on your home network.
- Lets the brain propose changes (add an event, add or tick off a reminder, remember a fact). You confirm each one unless you switch that off per source.
- Learns skills: routines the brain proposes, such as "every Sunday at 6pm, check next week for clashes". They are data, not code, and nothing runs until you approve it.
- Keeps a memory of facts you or the brain add, which you can read and delete.

## What it reads, writes and sends

Every source starts switched off. For each one you choose what Homebase may do (off, read only, read and write) and, separately, what a cloud brain may see (nothing, titles and times, everything).

| Source | Reads | Writes | Sends |
| --- | --- | --- | --- |
| Calendars | Events from every account on the device | Events you confirm | Nothing. iOS syncs your calendars as it does today |
| Reminders | Open reminders and lists | Reminders you confirm | Nothing |
| Memory | Facts saved in Homebase | Facts you or the brain add | Nothing |
| On-device brain | Your question and what Homebase can read | Nothing | Nothing |
| Cloud brain (Claude, ChatGPT, Gemini) | Your question and only the sources you share with it | Nothing | To that provider's API, with your key. Each send is listed in Settings, Sent log, without its contents |
| Ollama | As above | Nothing | To the address you type, on your home network |

Gmail, Photos, Home Assistant and Family sharing are listed in the app as planned and can't be switched on yet.

## How the privacy claims are checked

- `NetworkGuard` is the only way the app reaches the network. A host is allowed only while a switched-on source or the chosen brain declares it. `swift test` checks that a fresh install allows no host at all, and that each source and brain adds only its own.
- The vault (grants, skills, memory, sent log) is sealed with AES-256-GCM. Its key is in the Keychain, readable only after Face ID, Touch ID or the passcode, only on this device, never synced. The file also has iOS complete file protection and is excluded from backups. Tests check the sealed bytes don't contain the plain text and that another key can't open them.
- Calendar and reminder data are never copied into the vault. They are read live from iOS each time.
- Requests to OpenAI and Gemini ask the provider not to store them (`store: false`).

## Build it

You need a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen
open Homebase.xcodeproj
```

Pick your team under Signing, then run on a device with iOS 26. The on-device brain needs Apple Intelligence switched on.

Core tests run anywhere Swift 6 runs:

```sh
swift test
```

## Layout

- `Sources/HomebaseCore`: every rule about access, the network, the brain, skills, memory and the vault. No UI and no Apple-only frameworks, so it is tested on Linux and macOS.
- `App`: the SwiftUI app. Face ID lock, the vault on disk, EventKit, and the screens.
- `UITests`: Apple's accessibility audit on every tab.

## Licence

MIT
