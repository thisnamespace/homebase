# PersonCard

One family member's today and tomorrow on the Board, sized to be read from across a kitchen.

The name is `title-2`, each row is `title-3` with the time in tabular figures. The card is `plaster-raised` with `radius-md` and `space-4` padding, at least 280px wide, laid out in an adaptive grid with `space-4` gaps.

You provide a name and that person's events for the next two days. Untagged calendars go on one card called "Everyone", placed last.

- Tomorrow's rows carry the short weekday ("Wed 08:30"). Today's carry the time alone.
- No buttons on the card. The Board is for reading; changes happen on Today and To do.
- On iPad the Board can keep the screen on. Then burn-in matters: keep the cards on `plaster`, never on a tile fill.

SwiftUI: `LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16)])`, each card a `VStack(alignment: .leading, spacing: 12)`.
