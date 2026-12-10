# EmptyState

What a screen shows when there is nothing to show, and one of the few places the arch appears.

A symbol stands in the arch (72 by 88px, `plaster-sunk`, the top fully rounded), then a title in `headline` and one sentence in `subheadline`, both in `ink` and centred, with `space-8` above and below.

You provide a symbol, a title and a sentence, and at most one bordered Button.

- Say what is true and what to do next. "Calendars are off. Turn them on in Settings, Connections, and the board fills in."
- An empty day is good news, so say so briefly: "Nothing on today or tomorrow. Enjoy it."
- Every font is a text style so it scales with Dynamic Type. Do not use `ContentUnavailableView`: its title fails the accessibility audit.

SwiftUI: the existing `EmptyState` view, with the symbol placed in an `UnevenRoundedRectangle(topLeadingRadius: 36, bottomLeadingRadius: 8, bottomTrailingRadius: 8, topTrailingRadius: 36)`.
