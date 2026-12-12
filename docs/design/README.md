# Design system

Copied on 10 Dec 2026 from Michael's design system page in claude.ai, called "Inglenook". That page is private to Michael and is the source; this folder is a copy so the session in Xcode can read it. If they disagree, ask Michael which is current.

## Decided

Michael decided these on 10 Dec 2026:

- **Native first.** The apps must feel like polished native apps. The platform draws backgrounds, navigation bars and titles, lists, sheets, buttons, pickers and materials. The brand is five things on top: the tint, four colours that carry meaning, the serif in three places, the arch, and the voice. `brand.md` has the rules and `native.md` the SwiftUI and Compose mapping.
- **The name is Inglenook.** Decided on 10 Dec 2026, because Homebase is also a UK DIY chain. What people see and hear says Inglenook; code names have said Inglenook since 12 Dec 2026, as `AGENTS.md` explains. No trade mark search has been done yet.
- **The assistant's face is the mark.** A small tile with the arch and a moving ember, overlaid at the top right of the app's own screens while an answer is spoken. It can be dragged to any corner or hidden to a tab, like a WhatsApp video call. It has no eyes, mouth or name. See `components/SpeakingMark.md`.

## Not decided

- **When to apply it.** Don't restyle the app from this folder until Michael asks for it as a roadmap item. When he does, a sensible order is one branch each: the accent colour and colour sets; the Ask tab's symbol; the polish list in `native.md`; then the speaking mark.
- **The mark** is a first proposal.

## What it would change in today's code

- An `AccentColor` colour set holding `tile`, in the app's and the widget's asset catalogues. The app has none now, so controls use the system blue, apart from one in `AskView` that sets `.tint(.primary)`.
- The Ask tab's symbol changes from `sparkles` to a speech bubble (`Shared/InglenookApp.swift`).
- Confirm and Skip stay as the two system buttons `TodayView` already uses. `EmptyState`, `FooterText` and `ValueRow` stay, because the system views they replace fail the accessibility audit.
- The speaking mark keeps its chosen corner in the vault, because only `LockScreenSettings` may live outside it (AGENTS.md rule 10). It shows only inside the app while unlocked, so the rules on locking and listening stand.

Nothing here changes a rule in `AGENTS.md`.

## Files

| File | What |
| --- | --- |
| `brand.md` | The rules: native first, voice, colour, type, space, icons, motion, each platform |
| `native.md` | How to build it in SwiftUI and Compose, and the polish list |
| `colours-and-type.md` | Every token as a table, light and dark |
| `tokens.json` | The tokens as data: the source for the tables |
| `components/` | Twelve components, each with what it shows, what you provide, the rules and the SwiftUI to use |
| `logos/` | The app icon artwork and the mark, as SVG, with usage notes |

## How it was checked

- 100 text and control colour pairs checked by script against WCAG 2 (4.5:1 for text, 3:1 for large text, control edges and icons), in light and dark: no failures.
- Each component's web preview rendered in Chrome in light and dark and looked at. The previews are web imitations of native controls and are not copied here.
- Not checked: anything on a device, the real New York face, Dynamic Type at large sizes, VoiceOver.
