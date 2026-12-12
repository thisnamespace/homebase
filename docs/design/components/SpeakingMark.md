# SpeakingMark

The assistant's only face: the Inglenook mark in a small floating tile, with the ember moving as it speaks. It sits over the app's own screens while an answer is read aloud, the way your own picture sits over a video call.

The tile is 84 by 108pt with `radius-md`, filled `mark-ground`, with the arch in `mark-arch` and the ember in `mark-ember`. These three are the same in both themes. In the dark theme a 1px `mark-ring` keeps the tile's edge visible.

Four states:

- **Hidden.** A tab 26 by 56pt on the screen's edge, with a chevron. A tap brings the tile back.
- **Idle.** The ember is a still circle, or breathes very slowly.
- **Listening.** The ember swells and settles about three times a second.
- **Speaking.** The ember's height follows the loudness of the voice, between about 6 and 13pt, and narrows slightly as it grows.

How it behaves:

- It appears at the top trailing corner when an answer starts to be spoken, and tucks to its tab about two and a half seconds after the voice stops.
- Drag it anywhere. On release it snaps to the nearest corner, 12pt in from the edges and clear of the navigation bar, the tab bar and the Ask field. It remembers the corner.
- The chevron hides it at once. Hiding it never stops the voice; the stop control is in Ask.
- A tap on the tile opens Ask at the answer being spoken.
- It shows only inside Inglenook, only while unlocked, and only when reading aloud or hands-free voice is on. It never floats over other apps. While the screen is dimmed during a hands-free conversation, the call screen shows a larger mark instead.

You provide the state and, while speaking, a level from 0 to 1 taken from the device's own voice as it plays. Nothing about the mark needs the network.

- The mark has no eyes, mouth or expression, and never gains them. It is a hearth with a fire in it, not a person.
- It answers to "Inglenook" and to "Nook", and to no other name. No greeting and no speech bubble. What is said appears as text in Ask.
- It never moves to get attention. With nothing to say it is hidden.
- With Reduce Motion on, the ember holds still and the state is carried by the caption in Ask.
- For VoiceOver it is one element, "Inglenook, speaking", with Hide and Open Ask as actions. It never takes focus by itself.
- This is the one place the app draws a floating surface of its own, because the system has none for it.

SwiftUI: an `.overlay(alignment: .topTrailing)` on the root view, above the `TabView`. Draw the mark with two `Shape`s, move it with a `DragGesture`, and animate the snap with the system's default spring. Take the level from the audio buffers the speech synthesiser produces. Keep the chosen corner with the app's other settings in the vault, not in `UserDefaults`, since only `LockScreenSettings` may live outside it. On the Mac the same overlay sits inside the window.
