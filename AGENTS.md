# Working on Inglenook

Read this before changing anything.

## The promise

**We never see your data.** There is no Inglenook server, and nothing goes to us.

**Inglenook may keep and learn what makes it better for your family**, on your devices and encrypted in the vault: profiles, preferences, facts it has learned, gift ideas, prices it has seen. You can see, correct and delete all of it.

**You control, in detail, what sees your data and what it can do.**
- What sees it: each source, each brain, at each level.
- What it can do: each kind of action, from Never to Allow and tell me.

Every rule below serves that promise. When a new feature doesn't obviously fit, the promise decides.

## Rules that do not bend

1. No Inglenook server, ever. Data leaves the device only through a channel the user switched on: Apple (iCloud, device to device, or Private Cloud Compute when the user chooses it as the brain), a provider's own API with the user's key, or the user's home network.
2. Every network request goes through `NetworkGuard` (`GuardedHTTP.send` in the app). Never call `URLSession` anywhere else.
3. A new source is a `ConnectorManifest` entry with its hosts declared. Its default is off.
4. The brain proposes; Inglenook decides. Every action passes `ActionValidator` against the user's grant. Never add a path where model output runs without that check. Some actions always wait for the user's tap, whatever the grant says: deletes, anything that leaves the house (a message, an email, an invite, running a Shortcut), anything that came from an email, and anything an AI app on the Mac proposes (rule 8). The user may let other actions run without asking, but only for Apple's on-device brain unless they choose otherwise for cloud brains, and Inglenook then tells them and offers undo.
5. Skills are data. No downloaded or generated code, no `JavaScriptCore`, no dynamic loading. App Store guideline 2.5.2 forbids it, and it would break rule 4.
6. The vault may hold what Inglenook has learned about the family: profiles, preferences, memory facts, gift ideas, prices seen. Each learned item is listed in Settings, What Inglenook knows, with where it came from, and can be edited or deleted there. Learning from each source has its own switch (Off, Ask me, or Learn and show me), and starts at Ask me. Calendar, reminder, email and photo contents themselves are still read live, never copied: learning keeps the fact ("Sam swims on Tuesdays"), not the event or the message.
7. No real family data in the repository, tests or screenshots. Invent names and dates.
8. AI apps using the Mac connector are treated as cloud brains: they see each source at its cloud visibility, and every action they propose is queued for the user, never run directly. Only Claude, ChatGPT or Gemini on the user's own key may see a source up to its `ownKeyMaxCloudVisibility`; Mac apps, Private Cloud Compute, Ollama and the Claude app hand-over keep `maxCloudVisibility`. Ask `AccessPolicy.cloudVisibility(for:yourKey:)`, never a grant's raw value.
9. Code in `Shared/` builds for iOS and macOS. Wrap platform-only APIs in `#if os(iOS)` or `#if os(macOS)`.
10. Only `LockScreenSettings` may be stored outside the vault, and only what the user's briefing level allows. The widget, Siri intents and notifications show nothing beyond that level. Nothing is written from the lock screen: an intent that changes data opens the app and goes through Face ID and rule 4.
11. `Shared/Briefing/` is compiled into the widget. Keep it free of the vault, keys, the brain and the network.
12. Inglenook must stay useful with no brain. Reading, the Board, the briefing and adding events by hand are plain code. The iOS app needs iOS 27 or later (raised from iOS 18 on 12 Dec 2026), so wrap anything newer in `#available`.

## The name

The app is Inglenook, renamed from Homebase on 10 Dec 2026. Words people see or hear say Inglenook. Code names followed on 12 Dec 2026 (roadmap M5): the Xcode project and targets, `InglenookCore` and the other modules, bundle ids (`com.thisnamespace.inglenook`), the app group, the `inglenook-mcp` helper and its `inglenook_` tools, the widget's kind, and the `Inglenook` folders that hold the vault and lock-screen settings. The GitHub repository followed on 12 Dec 2026 (`thisnamespace/inglenook`; GitHub redirects the old address). The family encryption labels (`homebase-family-key-v1` and the others in `FamilyCrypto.swift`) keep the old name because they are protocol constants. Changing a bundle id, the app group, the widget's kind or the vault folder again would drop people's widgets or lose the vault, so don't.

The assistant answers to "Inglenook" and to "Nook", which Michael chose on 12 Dec 2026 so that one name fits whichever voice is picked. Write "Inglenook" on screen. "Nook" is for speech: it is an app-name synonym for Siri (`INAlternativeAppNames` in `project.yml`), so every phrase works with either name, and people may say it in Ask. It has no other name, no face and no personality, and it never stands in for the brain's name: the boundary badge still says which model answered. "Nook" is also Barnes & Noble's e-reader brand, so keep it out of the App Store listing and the public page until the trade mark check is done.

## Before you push

- `swift test` passes.
- Anything with UI keeps `performAccessibilityAudit()` passing in `UITests`.
- A new host or source updates the table in README.md.
- Prose follows the Humanise skill: British English, no em dashes, no filler.

## Commits

Conventional Commits with a capital subject, as in the other thisnamespace repositories. Agents work on branches and pull requests. Michael reviews and merges. Open the pull request and carry on with the next piece of work: don't wait for CI to merge it (12 Dec 2026).
