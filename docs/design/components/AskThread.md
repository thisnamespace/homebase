# AskThread

The conversation in Ask: your questions, the brain's answers, and a field to type or speak into.

Your question sits right-aligned on `tile-wash` with `radius-lg`. An answer is plain `body` text on `plaster` with no bubble: the answer is the page. Under the first answer from a brain, one line names it with a boundary badge ("On this device, Apple's on-device model"). The field is a `plaster-raised` pill with a `border-control` outline and `shadow-float`, holding the mic and the send button.

You provide the turns and the name of the brain. The thread lives in memory and is cleared when the app locks, so there is no history list. "New conversation" in the toolbar clears it sooner.

- When the brain or what it may read changes, the next question starts a new conversation. Mark the break with a `hairline` and say why in `footnote`. Nothing one brain saw reaches another.
- A proposal inside an answer is a ProposalCard in the thread, not a sentence with a link. It sits under the answer that proposed it.
- The events, reminders and facts an answer is about sit under it as EventRow (with the day, since an answer can span the week) and ToDoRow, with a clash said in words. The brain names them by id only: the rows come from what Inglenook read, so the brain can't make one up or change how it reads.
- The answer is a few plain sentences that read well aloud. Raw JSON never shows: an answer that can't be read says so.
- While listening, the mic button fills with `tile` and the field shows the words as they are heard. It never listens while locked.
- No typing dots that pretend to be a person, and no human avatar or human name for the assistant. It answers to "Inglenook" and to "Nook", so "Nook, what's left today?" is a question like any other. It is a tool the family uses, not a member of it. While an answer is read aloud, the `SpeakingMark` shows over the screen.

SwiftUI: `ScrollView` with a `LazyVStack`, the field in `.safeAreaInset(edge: .bottom)`.
