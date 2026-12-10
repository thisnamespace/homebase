# EventRow

One event on Today: who it is for, what it is, when it starts, and whether it clashes.

The avatar is a 44px disc in the person's colour (`person-1` to `person-6`, or the colour iOS gives for their calendar) with their initial in `ink`. The title is `headline`, the time is `subheadline` in `ink-muted` with tabular figures, the person's name is `subheadline` in `ink`. A clash adds one line in `ember-ink` with the warning symbol: "Clashes with Piano".

You provide a `FamilyEvent` and, if there is one, the event it clashes with. An event with no person tag uses `person-6` and the name "Everyone".

- A clash is always said in words. Colour and the symbol support it; they never stand alone.
- All-day events show "All day" in place of the time.
- Times follow the device's 12 or 24 hour setting. Do not format them by hand.
- Rows sit in the system's list, which draws the grouping and the separators.
- Swipe to delete, and offer the same actions in a context menu. A tap opens the event's details in a sheet.

SwiftUI: a `List` row with `.swipeActions` and `.contextMenu`. Use `.monospacedDigit()` on the time and `.accessibilityElement(children: .combine)` on the row.
