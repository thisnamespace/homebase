# Tokens as tables

The same values as `tokens.json`, laid out for making colour sets and text styles. `tokens.json` is the source.

## Colour

Surfaces, text and separators (`plaster`, `plaster-raised`, `plaster-sunk`, `ink`, `hairline`) are the system's own colours. Use the system's, as `native.md` says; the values here are for mockups. Make colour sets for the rest.

| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| `plaster` | `#F2F2F7` | `#000000` | The page behind lists and cards. This is the system's grouped background, not a brand colour: in the apps use the system's own (a List or Form draws it), and use this value only in mockups. |
| `plaster-raised` | `#FFFFFF` | `#1C1C1E` | List rows, cards, sheets and the widget, on plaster. The system's secondary grouped background: `.background.secondary` in SwiftUI. |
| `plaster-sunk` | `#E9E9EE` | `#2C2C2E` | The system's fill: behind a bordered button, a segmented control, a search field, the arch in an empty state. `.fill.tertiary` in SwiftUI. |
| `ink` | `#000000` | `#FFFFFF` | The system's label colour (`Color.primary`). Primary text and icons on plaster, plaster-raised, plaster-sunk, every wash and every person colour. |
| `ink-muted` | `#636366` | `#AEAEB2` | Secondary text on plaster, plaster-raised and plaster-sunk: times, labels, footers. Never on a wash. A little stronger than the system's secondary label, which misses 4.5:1 on grouped backgrounds and fails the accessibility audit in footers. |
| `hairline` | `#C6C6C8` | `#38383A` | The system's separator between rows. Lists draw it themselves. Decoration only: it never carries meaning. |
| `border-control` | `#77777C` | `#8E8E93` | Outlines Inglenook draws itself: the To do circle and the Ask field. 3:1 on plaster, plaster-raised and plaster-sunk. |
| `tile` | `#0E5A61` | `#62C4C4` | The brand colour and the app's tint (the AccentColor asset). The colour of your decision: Confirm, a switch that is on, a ticked chore, the selected tab. Fill or icon on plaster, plaster-raised and plaster-sunk. |
| `on-tile` | `#FFFFFF` | `#06282B` | Text and icons on a tile fill. |
| `tile-ink` | `#0B4D53` | `#7FD3D2` | Tinted text: links, the labels of bordered and plain buttons, the selected tab. On plaster, plaster-raised, plaster-sunk and tile-wash. |
| `tile-wash` | `#D8EAE8` | `#143A3D` | Quiet tile ground: the On this device badge, your own question in Ask. Text on it is ink. |
| `ember` | `#C9481C` | `#FF8656` | Something is waiting for you: the dot on a proposal, a clash marker, a nudge count. Fill or icon on plaster and plaster-raised, always beside a word. |
| `on-ember` | `#FFFFFF` | `#2B0E02` | Text and icons on an ember fill. |
| `ember-ink` | `#9A3410` | `#FFA27C` | Clash and overdue wording, as text on plaster, plaster-raised and ember-wash. |
| `ember-wash` | `#FAE3D8` | `#41200F` | Ground of a clash notice. Text on it is ink or ember-ink. |
| `brass` | `#A37808` | `#E0B43C` | Something leaves this device: the icon beside a cloud brain, a Sent log entry, a share. Icon or fill on plaster and plaster-raised, always beside a word. |
| `brass-ink` | `#6E5208` | `#EBC65C` | Leaves this device wording, as text on plaster, plaster-raised and brass-wash. |
| `brass-wash` | `#F5EAC8` | `#3A2E0A` | Ground of the Leaves this device badge. Text on it is ink or brass-ink. |
| `danger` | `#A3161F` | `#FF8E8A` | Denied, and the word Delete, as text or fill on plaster, plaster-raised and danger-wash. Always with a word: in the dark theme it is close to ember in lightness. Destructive buttons, swipe actions and alerts take the system's own red through the destructive role. |
| `on-danger` | `#FFFFFF` | `#3A0505` | Text and icons on a danger fill. |
| `danger-wash` | `#F9DEDD` | `#451615` | Ground of a denied notice. Text on it is ink or danger. |
| `focus-ring` | `{tile}` | `{tile}` | Keyboard focus on Mac and iPad: a solid 3px ring, 2px clear of the control. 3:1 on plaster, plaster-raised and plaster-sunk. |
| `mark-ground` | `#0E5A61` | `#0E5A61` | The ground of the app icon and the speaking mark. The same in both themes, so the assistant looks the same day and night. |
| `mark-arch` | `#F4F2ED` | `#F4F2ED` | The arch on mark-ground. The same in both themes. |
| `mark-ember` | `#FF8656` | `#FF8656` | The ember on mark-ground: the part of the speaking mark that moves with the voice. The same in both themes. 3:1 on mark-ground. |
| `mark-ring` | `#0E5A61` | `#8E8E93` | A 1px ring round the speaking mark. It matches the ground in the light theme and shows in the dark theme, where mark-ground alone is under 3:1 against the page. |
| `person-1` | `#CFE6E4` | `#1D4A4C` | Family member colour 1 (peacock): avatar disc and Board card tint. Text on it is ink. A colour read from the person's calendar wins where iOS gives one. |
| `person-2` | `#F6D9CB` | `#5A2F1D` | Family member colour 2 (clay). Text on it is ink. |
| `person-3` | `#EFE0B0` | `#4D3F10` | Family member colour 3 (straw). Text on it is ink. |
| `person-4` | `#E3D6EC` | `#44325A` | Family member colour 4 (plum). Text on it is ink. |
| `person-5` | `#D7E4C4` | `#34481F` | Family member colour 5 (moss). Text on it is ink. |
| `person-6` | `#D5DCE6` | `#2F3B4D` | Family member colour 6 (slate), and Everyone. Text on it is ink. |

## Type

Families: `serif` is "Source Serif 4", "New York", ui-serif, Georgia, serif; `sans` is system-ui, -apple-system, "SF Pro Text", Roboto, "Segoe UI", sans-serif; `mono` is ui-monospace, "SF Mono", Menlo, "Roboto Mono", monospace.

| Style | Family | Size and line height | Weight | Use |
| --- | --- | --- | --- | --- |
| `display` | serif | 56px / 60px | 600 | The date on the Board, and the name on the lock screen and in onboarding. |
| `numeral` | serif | 34px / 41px | 700 | The day number in the widget. |
| `title-1` | serif | 28px / 34px | 600 | The briefing headline and sheet titles. |
| `large-title` | sans | 34px / 41px | 700 | Screen titles: Today, To do, Board, Ask, Settings. The navigation bar draws them in the system face; never restyle them. |
| `title-2` | sans | 22px / 28px | 700 | Card headings: a person's name on the Board, Clashes, Reminders. |
| `title-3` | sans | 20px / 25px | 400 | Rows on the Board, read from across a kitchen. |
| `headline` | sans | 17px / 22px | 600 | Row titles and button labels. |
| `body` | sans | 17px / 22px | 400 | Answers in Ask, form fields, settings rows. |
| `callout` | sans | 16px / 21px | 400 | The text of a proposal under its title. |
| `subheadline` | sans | 15px / 20px | 400 | The second line of a row: who it is for, a clash, a due date. |
| `footnote` | sans | 13px / 18px | 400 | Section footers and the Waiting for you label. |
| `caption-1` | sans | 12px / 16px | 500 | Badges: On this device, Leaves this device. |
| `caption-2` | sans | 11px / 13px | 600 | Widget labels and tab labels. |
| `code` | mono | 17px / 22px | 400 | Keys, model names, hosts and addresses in Settings and the Sent log. |

## Spacing

| Token | Value | Use |
| --- | --- | --- |
| `space-1` | 4px | Between a title and its date; the inset of the Confirm and Skip track. |
| `space-2` | 8px | Between lines inside a card; between an icon and its label. |
| `space-3` | 12px | Between rows in a person card; between a time and a title. |
| `space-4` | 16px | Padding inside the cards Inglenook draws, and the gap between them. Lists and forms take their margins from the system. |
| `space-6` | 24px | Between sections; the Board's margin on iPad and Mac. |
| `space-8` | 32px | Above a screen's first section; around an empty state. |
| `touch-min` | 44px | The smallest height and width of anything you tap. |

## Radius

| Token | Value | Use |
| --- | --- | --- |
| `radius-sm` | 8px | Badges and the widget's colour bars. |
| `radius-md` | 16px | Cards Inglenook draws itself: person cards on the Board, notices. List rows take their shape from the system. |
| `radius-lg` | 26px | The proposal card where it stands alone in Ask. Sheets and the widget take their corners from the system. |
| `radius-pill` | 999px | Avatars, the ember dot and the Ask field. Buttons and segmented controls are the system's: do not set their shape in the apps. |

## Shadow

| Token | Value | Use |
| --- | --- | --- |
| `shadow-float` | light 0 8px 28px rgba(0, 0, 0, 0.14), dark 0 8px 28px rgba(0, 0, 0, 0.5) | Mockups only: stands in for the material the system gives floating controls. In the apps, never draw a shadow. |
