# Notice

A short message set into the page, for three things only: a clash, a refusal, and something that is switched off.

- **Clash** (`ember-wash`, warning symbol in `ember-ink`): "Ella: Swimming overlaps Piano."
- **Denied** (`danger-wash`, no-entry symbol in `danger`): what the validator refused and why, in the validator's words: "Reminders is not set to allow this."
- **Off** (`plaster-sunk`, lock symbol in `ink`): a feature that is off, and where to turn it on.

The title is `headline`, the body `subheadline`, both in `ink`. The notice has `radius-md` and `space-4` padding.

You provide the kind, a title and one sentence. A notice has no buttons of its own; if there is something to do, put a Button under it.

- No success notices. When something worked, the thing itself appears in the list.
- No banners that slide in, and nothing that dismisses itself on a timer.
- Say where the setting is by its path: "Settings, Connections".

SwiftUI: a `Label` inside a rounded rectangle, with `.accessibilityElement(children: .combine)`.
