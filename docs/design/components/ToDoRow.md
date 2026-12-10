# ToDoRow

A reminder or a chore on the To do tab. A chore is a reminder that repeats.

The circle is 24px inside a 44px tap area, outlined in `border-control`; ticked, it fills with `tile` and shows a check in `on-tile`. The title is `headline`. The second line is `subheadline`: the due date, the repeat, and the person. Overdue wording is `ember-ink` and starts with the word "Overdue".

You provide the reminder's title, due date, repeat rule and person. Sections come from the screen: Overdue, Today, Next 7 days, Later, No date.

- Ticking is immediate and needs no confirmation when you do it yourself. A tick the brain proposes goes through a ProposalCard.
- A ticked repeating chore moves to its next date, as Apple's Reminders does. Say so in the second line ("Next: Tuesday 15 Dec") rather than leaving it struck through.
- Swipe to delete uses the system's destructive action and the word Delete. Offer the same in a context menu.

SwiftUI: a `Toggle` with a custom `ToggleStyle`, or a `Button` with `.accessibilityAddTraits(.isToggle)`; `.sensoryFeedback(.success, trigger:)` on tick.
