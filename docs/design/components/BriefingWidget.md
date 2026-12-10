# BriefingWidget

The home screen widget, which is the only part of Inglenook most of the family sees without unlocking it.

It follows the layout of Apple's Calendar widget: the weekday in `caption-2` capitals in `ember-ink`, the day number in the serif `numeral`, then either counts or events. At **Counts only** (left) it shows the number of events, "Next at 09:05" and the number of clashes. At **Titles, times and names** (right) each event has a 4px bar in its calendar's own colour, its title, its times and who it is for; clashing events say "Clashes".

You provide a `WidgetBoard` built at the user's briefing level. At Off the widget shows the name in `headline` and one line in `subheadline`: "Choose what to show in Inglenook: Settings, Briefing."

- The widget shows nothing beyond the level chosen in Settings, Briefing, and hides its events and counts while the phone is locked.
- The bars take their colour from iOS, not from this system. The two in the preview are the sample colours from the widget's own preview data.
- iOS can draw widgets in tinted and clear styles, which remove colour. A clash is therefore always the word "Clashes" with the symbol, and the widget is checked in every style.
- The system sets the widget's corners, margins and background treatment. Never draw a rounded rectangle of your own inside it.
- Small, medium and large sizes, light and dark. No buttons: a tap opens Inglenook, which asks for Face ID.

SwiftUI: WidgetKit, `containerBackground(for: .widget)` filled `plaster-raised`, `.widgetAccentable()` on the day number.
