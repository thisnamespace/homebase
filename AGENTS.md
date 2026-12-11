# Working on Inglenook

Read this before changing anything.

## Rules that do not bend

1. No Inglenook server, ever. Data leaves the device only through a channel the user switched on: Apple (iCloud, device to device, or Private Cloud Compute when the user chooses it as the brain), a provider's own API with the user's key, or the user's home network.
2. Every network request goes through `NetworkGuard` (`GuardedHTTP.send` in the app). Never call `URLSession` anywhere else.
3. A new source is a `ConnectorManifest` entry with its hosts declared. Its default is off.
4. The brain proposes; Inglenook decides. Every action passes `ActionValidator` against the user's grant. Never add a path where model output runs without that check. Some actions always wait for the user's tap, whatever the grant says: deletes, anything that leaves the house (a message, an email, an invite, running a Shortcut), anything that came from an email, and anything an AI app on the Mac proposes (rule 8). The user may let other actions run without asking, but only for Apple's on-device brain unless they choose otherwise for cloud brains, and Inglenook then tells them and offers undo.
5. Skills are data. No downloaded or generated code, no `JavaScriptCore`, no dynamic loading. App Store guideline 2.5.2 forbids it, and it would break rule 4.
6. Never store calendar, reminder, email or photo contents in the vault. Read them live.
7. No real family data in the repository, tests or screenshots. Invent names and dates.
8. AI apps using the Mac connector are treated as cloud brains: they see each source at its cloud visibility, and every action they propose is queued for the user, never run directly. Only Claude, ChatGPT or Gemini on the user's own key may see a source up to its `ownKeyMaxCloudVisibility`; Mac apps, Private Cloud Compute, Ollama and the Claude app hand-over keep `maxCloudVisibility`. Ask `AccessPolicy.cloudVisibility(for:yourKey:)`, never a grant's raw value.
9. Code in `Shared/` builds for iOS and macOS. Wrap platform-only APIs in `#if os(iOS)` or `#if os(macOS)`.
10. Only `LockScreenSettings` may be stored outside the vault, and only what the user's briefing level allows. The widget, Siri intents and notifications show nothing beyond that level. Nothing is written from the lock screen: an intent that changes data opens the app and goes through Face ID and rule 4.
11. `Shared/Briefing/` is compiled into the widget. Keep it free of the vault, keys, the brain and the network.
12. Inglenook must stay useful with no brain. Reading, the Board, the briefing and adding events by hand are plain code. The iOS app supports iOS 18, so wrap anything newer in `#available`, as `OnDeviceBrain` does.

## The name

The app is Inglenook, renamed from Homebase on 10 Dec 2026. Words people see or hear say Inglenook. Code names keep Homebase until a planned rename (roadmap M5): the Xcode project and targets, `HomebaseCore` and the other modules, bundle ids and the app group, the `homebase-mcp` helper and its `homebase_` tools, the widget's kind, and the `Homebase` folders that hold the vault and lock-screen settings. Renaming any of those in passing can break the build, drop people's widgets or lose the vault.

## Before you push

- `swift test` passes.
- Anything with UI keeps `performAccessibilityAudit()` passing in `UITests`.
- A new host or source updates the table in README.md.
- Prose follows the Humanise skill: British English, no em dashes, no filler.

## Commits

Conventional Commits with a capital subject, as in the other thisnamespace repositories. Agents work on branches; a person merges through a pull request.
