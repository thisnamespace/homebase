# Button

The system's button, tinted `tile`, with a verb in sentence case. Inglenook has no button style of its own.

- **Prominent** (`tile` fill, `on-tile` label): the one action that lets something happen. Confirm, Add, Approve, Unlock. One on a screen at most.
- **Bordered** (the system's fill, label in the tint): everything else that does something. Add event, Skip, Open Connections.
- **Plain** (label in the tint, no fill): the way out. Cancel, Not now.
- **Destructive** (the system's red): Delete. It lives in a swipe action, a context menu or the system's confirmation dialog, not as a button sitting on the page.

**Confirm and Skip** are a prominent and a bordered button side by side at equal width, Confirm on the left. Skip is never styled as a mistake: skipping is a normal answer.

You provide the label and the action. Labels say what happens: "Add event", not "OK". Never "Yes" and "No".

- Do not set a corner radius, height, font or shadow on a button. The system chooses them, and they differ between iPhone, Mac and Android.
- The round add button is a toolbar item. The system gives it its shape and material.
- The preview imitates the current iOS look for mockups. On a device, the system's rendering is the right one.

SwiftUI: `.buttonStyle(.borderedProminent)`, `.bordered` and `.borderless`, with `.controlSize(.large)` for Confirm and Skip, and `role: .destructive` or `role: .cancel` where they apply. Compose: `Button`, `FilledTonalButton`, `TextButton`.
