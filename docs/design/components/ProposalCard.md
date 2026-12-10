# ProposalCard

The brain proposes and you decide: this is where that happens, so it is the one place the ember dot appears.

It shows, in order: the "Waiting for you" label with the ember dot, the action as one plain sentence ("Add Dentist, Thu 10 Dec at 09:00, for Sam"), where the proposal came from, a boundary badge saying whether working it out stayed on the device, and the Confirm and Skip pair.

You provide the proposed action (tool and arguments from `ProposedAction`), its origin (your question, a skill by name, the connector) and which brain made it. The card writes the sentence; never show tool names such as `calendar.create`.

- On Today it is a row in the "Waiting for you" section of the list, as it is now, and takes the list's own shape and margins. It stands alone as a card, with `radius-lg`, only inside an Ask conversation.
- One proposal per row. Three proposals are three rows, newest first.
- Nothing changes until Confirm. The card never times out and never confirms itself.
- A proposal the validator refused is not a ProposalCard. Use the denied Notice.
- Proposals built from an email, a photo or a shared item always get a card, even when "confirm writes" is off for that source.

SwiftUI: a `VStack` in a `Section("Waiting for you")`, with the two system buttons in an `HStack`. Combine the text for VoiceOver and keep the buttons as separate elements. Add `.sensoryFeedback(.success, trigger:)` on Confirm.
