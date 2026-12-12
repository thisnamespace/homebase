# Brand and rules

Inglenook is a family assistant for iPhone, iPad and Mac. It keeps the family's calendars, reminders and chores in view, and lets the family choose which AI does the thinking. Everything stays on their devices.

An inglenook is the seat built into the corner beside the fire: the warm, private place in the middle of a house. The design follows from that: it is quiet, it belongs to the house it is in, and nothing performs.

## Native first

Inglenook should feel as though the maker of the phone could have shipped it. The platform draws the app. The brand is five things laid on top, and no more:

1. **The tint.** `tile` is the app's accent colour, so every system control picks it up.
2. **Four meanings in colour.** Your decision, waiting for you, leaves this device, delete or denied.
3. **The serif, in three places.** The date on the Board, the briefing headline and the day number in the widget, plus the name itself.
4. **The arch.** The app icon, the lock screen, empty states and onboarding, and the speaking mark: the assistant's only face.
5. **The voice.**

Everything else is the platform's: backgrounds, navigation bars and their titles, tab bars and sidebars, lists, sheets, menus, buttons, switches, pickers, alerts, text fields, materials, transitions and haptics. Use each one as the system provides it, tinted and otherwise unstyled. When a new version of the system changes how they look, Inglenook changes with it and nothing needs redrawing.

- If the system has a control for the job, use it. Draw your own only for what it lacks: the person cards on the Board, a notice, the boundary badge, the To do circle, the speaking mark.
- Never imitate a system material, blur, shadow or corner shape. Ask the system for it.
- The test: put a screen beside Apple's Reminders or Settings, or beside Google Calendar on Android. Structure, spacing and controls should match. Only the tint, the four meanings and the words should differ.
- The previews in this system are web imitations of native controls, for mockups. Where a preview and the platform disagree, the platform is right.

## Three rules that come before style

1. **The brain proposes, you decide.** Anything an AI wants to change appears as a `ProposalCard` with Confirm and Skip. Nothing is styled to look done before it is.
2. **What leaves the device is marked.** Anything sent to a provider, an AI app or another person carries a `BoundaryBadge` in brass that names where it goes. Everything else may carry the tile "On this device" badge.
3. **Outside the lock, show only what was chosen.** The widget, notifications and Siri follow the briefing level. Design the Counts only version first.

## Voice

- British English. Sentence case everywhere, buttons and titles included.
- Short, plain sentences. No em dashes, no exclamation marks, no emoji, and no filler such as "seamless", "smart" or "magic".
- Say what happens, and to what. "Nothing is added until you tap Add."
- State privacy as fact, never as a boast. "Nothing. iOS syncs your calendars as it does today."
- Address the reader as "you". The product is "Inglenook", never "I" or "we".
- The AI is "the brain" in general and its real name once chosen: "Claude", "Apple's on-device model". It has no persona and no human face. Its only presence is the speaking mark: the arch, with the ember moving as it talks.
- The assistant answers to "Inglenook" and to "Nook", whichever voice is chosen. In text it is "Inglenook". The name never stands in for the brain's: the boundary badge still says which model answered.
- Use the product's own words: clash (not conflict), chore, briefing, brain, source, skill, Board, To do, "Waiting for you", Confirm and Skip.
- Write a path to a setting with commas: "Settings, Connections".
- Use invented names in every example and screenshot: Sam, Ella. Never a real family's data.

Copy as it should read:

> Calendars are off. Turn them on in Settings, Connections, and the board fills in.

> Nothing on today or tomorrow. Enjoy it.

> Reminders is not set to allow this.

> Choose what to show in Inglenook: Settings, Briefing.

## Colour

Four colours carry meaning. Everything else is plaster and ink.

| It means | Tokens | Use it for |
| --- | --- | --- |
| Your decision | `tile`, `on-tile`, `tile-ink`, `tile-wash` | Confirm, a switch that is on, a ticked chore, the selected tab, "On this device" |
| Waiting for you | `ember`, `on-ember`, `ember-ink`, `ember-wash` | The dot on a proposal, clashes, overdue, a nudge count |
| Leaves this device | `brass`, `brass-ink`, `brass-wash` | A cloud brain, the connector, the Sent log, sharing |
| Delete or denied | `danger`, `on-danger`, `danger-wash` | Delete, and anything the validator refused |

- `plaster`, `plaster-raised`, `plaster-sunk`, `ink` and `hairline` are the system's own grouped background, row background, fill, label and separator colours. In the apps, use the system's colours themselves, so Increase Contrast, materials and later versions of the system keep working. The hex values here are for mockups.
- Set text in `ink`. Use `ink-muted` only on the three plaster surfaces, never on a wash or a person colour.
- Destructive buttons, swipe actions and alerts take the system's red through the destructive role. `danger` is for the words and notices Inglenook draws itself.
- Use the `-ink` token of a colour for text, the plain token for fills and symbols, and the `on-` token for text on a fill.
- Never let colour carry meaning alone. `ember` and `brass` are close in lightness in the light theme, and `ember` and `danger` in the dark theme, so each always sits beside its word or symbol.
- Show one prominent, tile-filled button on a screen at most.
- Give each family member one of `person-1` to `person-6` in the order they were added, unless iOS supplies a colour for their calendar. Text on a person colour is `ink`.
- Do not tint whole screens, and do not use gradients.

## Type

- Use the **sans** family, the platform's own, for nearly everything: SF Pro on Apple platforms, Roboto on Android. Screen titles (`large-title`) are drawn by the navigation bar in this face. Leave them alone.
- Use the **serif** family for `display`, `numeral` and `title-1` only: the date on the Board, the day number in the widget, the briefing headline, and the name. On Apple platforms this is New York, the system's own serif, so it still reads as native. Source Serif 4 stands in on the web and on Android.
- Use `code` for keys, model names and hosts.
- The sizes are the iOS text styles at the default Dynamic Type size, and every one of them scales. Never fix a size, and let titles wrap rather than truncate.
- Set times and counts in tabular figures.
- Do not use capitals for emphasis. The only capitals are the weekday in the widget (`caption-2`).

## Space and shape

- In lists, forms, sheets and widgets the system sets the margins, row heights and corner shapes. Do not override them.
- The tokens apply to what Inglenook draws itself. Space comes in steps of 4px, `space-1` to `space-8`: card padding is `space-4`, and sections sit `space-6` apart. Person cards and notices are `radius-md`.
- Anything tapped is at least `touch-min` in both directions.
- Separate cards with space. Cards have no border and no shadow.
- `mark-ground`, `mark-arch` and `mark-ember` are fixed in both themes. Use them only for the app icon and the speaking mark.
- `shadow-float` exists for mockups only, to stand in for the material the system gives floating controls.

**The arch** is the one signature shape: a rectangle whose top is a full half-round, like the opening of a fireplace. It also reads as a keyhole. Use it in the app icon, on the lock screen, in empty states, in onboarding and as the `SpeakingMark`. Never put it on cards or buttons, and never repeat it as a pattern inside the app.

## Icons

- On Apple platforms use SF Symbols in the outline style, at the weight of the text beside them. On Android use Material Symbols, outlined. In web mockups use a 24px outline with a 1.9px stroke and round joins.
- Symbols in use: `lock` and `lock.shield` (locked, on this device), `arrow.up.right` (leaves this device), `exclamationmark.triangle` (clash), `nosign` and `exclamationmark.octagon` (denied), `checkmark.circle` and `checklist` (To do), `calendar` and `calendar.badge.exclamationmark` (calendars, and calendars off), `rectangle.grid.2x2` (Board), `mic`, `arrow.up.circle.fill` (send), `square.and.pencil` (new conversation), `plus`, `trash`, `sun.max`, `bell.slash`, `gearshape`.
- A symbol never appears without a label, except the round add, mic and send buttons, which carry an accessibility label.
- No sparkles, wands, robots, faces or glowing orbs for the AI. Ask is a speech bubble, and the assistant itself is only ever the mark.
- No emoji anywhere in the interface.

## Motion and states

- Use the platform's own transitions, pressed states and disabled states. Honour Reduce Motion.
- Use the platform's haptics, sparingly: success when you confirm a proposal or tick a chore, a warning when something is refused.
- Nothing moves, pulses or slides in to ask for attention. The ember dot on a proposal is still.
- The one thing that moves by itself is the ember in the `SpeakingMark`, and only while Inglenook is listening or speaking. It stops with the voice.
- Keyboard focus on Mac and iPad is `focus-ring`: solid, 3px, 2px clear of the control.

## On each platform

- **iPhone.** A tab bar, large titles, inset grouped lists, swipe actions on rows, context menus on a long press, pull to refresh, and sheets for adding and editing.
- **iPad.** The same app with a sidebar. Support keyboard shortcuts, the pointer, and any window size. The Board is the screen made for a wall.
- **Mac.** A Mac app, not a stretched iPad app: a sidebar and toolbar, every action in the menu bar with a shortcut, right-click menus, a Settings window, and windows that remember their size.
- **Android.** Material 3 components throughout: its navigation bar or rail, its sheets and pickers, the predictive back gesture, and content drawn edge to edge. The four meanings map to Material's colour roles.
- **Widgets.** The system's container, margins and corners. Check the tinted and clear styles.
- Light and dark follow the system setting. There is no theme switch in the app.
- Check every screen with the largest accessibility text size, Increase Contrast and VoiceOver. Apple's accessibility audit must pass on every tab.
- Everything important works with no AI chosen. Never design a screen whose only content is an answer from a brain.
