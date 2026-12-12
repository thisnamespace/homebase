# Design system

Copied on 10 Dec 2026 from Michael's design system page in claude.ai, called "Inglenook". That page is private to Michael and is the source; this folder is a copy so the session in Xcode can read it. If they disagree, ask Michael which is current.

## Decided

Michael decided these on 10 Dec 2026:

- **Native first.** The apps must feel like polished native apps. The platform draws backgrounds, navigation bars and titles, lists, sheets, buttons, pickers and materials. The brand is five things on top: the tint, four colours that carry meaning, the serif in three places, the arch, and the voice. `brand.md` has the rules and `native.md` the SwiftUI and Compose mapping.
- **The name is Inglenook.** Decided on 10 Dec 2026, because Homebase is also a UK DIY chain. What people see and hear says Inglenook; code names have said Inglenook since 12 Dec 2026, as `AGENTS.md` explains. No trade mark search has been done yet.
- **The assistant's face is the mark.** A small tile with the arch and a moving ember, overlaid at the top right of the app's own screens while an answer is spoken. It can be dragged to any corner or hidden to a tab, like a WhatsApp video call. It has no eyes, mouth or name. See `components/SpeakingMark.md`.
- **Apply it.** Michael asked on 12 Dec 2026 for everything this folder calls for. It went in as #60 (icon, colour sets, Ask's symbol, the meaning colours and the serif), #61 (the polish list) and #PR_ARCH (the arch on the lock screen and in empty states, search on To do, the widget's tinted style). Editing and deleting events from their rows is in a pull request of its own.

## Not decided

- **The mark** is a first proposal. No trade mark search has been done.

## How it sits in the code

- The app icon is `Assets/AppIcon.icon`, an Icon Composer document with the arch and the ember as layers on `mark-ground`. `scripts/make-icon.py` writes it.
- `AccentColor` holds `tile`, and the other brand colours have a set each, in the iPhone, Mac and widget catalogues. `scripts/make-colours.py` writes them from `tokens.json`; `Brand` in `Shared/Briefing/Brand.swift` names them in code.
- `EmptyState`, `FooterText`, `ValueRow` and To do's search field stay Inglenook's own, because the system views they replace fail the accessibility audit.
- Windows don't use `@SceneStorage`, because only `LockScreenSettings` may live outside the vault (AGENTS.md rule 10). For the same reason the speaking mark keeps its chosen corner in the vault. It shows only inside the app while unlocked, so the rules on locking and listening stand.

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
