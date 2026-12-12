# What each brain sees

A review of how much of your data each choice in Inglenook exposes, written 11 December 2026 from the code at `feat/your-key-your-choice`. It is the source for the consent screen and the public page, so every claim here should have a test or a line of code behind it.

The promise is the same at every level: **Inglenook has no server and never sees your data.** What changes is who else processes it, and you choose that source by source.

## The tiers

| Tier | Who processes your data | What can it see | What the provider says it keeps | Status |
|---|---|---|---|---|
| **1. On this device** (Apple's model, the default) | Your phone | Everything you've switched on | Nothing leaves the phone | Built |
| **2. Apple Private Cloud Compute** | Apple's servers, one question at a time | Each source at its standard limit (below) | Apple says data is used only for the request, isn't stored, and isn't accessible to Apple; outside researchers can inspect the server software | Built; needs Apple's entitlement |
| **3. Siri AI** | Apple, through Siri | Only what Inglenook's Siri tools return. Siri also has its own access to your mail and messages, which you gave Apple, not Inglenook | Apple's Siri AI terms. Not yet published for the developer preview | Proposed |
| **4. Your own key** (Claude, ChatGPT, Gemini) | That company, under your own account | Each source up to its own-key limit (below). You choose, and every source starts at Nothing | See "Your own key" below | Built |

Alongside the tiers:
- **Ollama on your network.** Runs on a computer you own. Gets the standard limits.
- **Continue in Claude.** You share the conversation into the Claude app yourself. It gets the standard limits, and you see all of it before it goes. It is hidden once a brain on your own key is set up.
- **Claude Desktop on your Mac.** Gets the standard limits, and anything it proposes waits for you.

### Your own key

The three providers differ in what they keep:

- **Anthropic (Claude).** For API use, Anthropic deletes prompts and outputs within 30 days and doesn't train on them without your permission. It keeps them for 90 days if a prompt may break its usage policy.
- **OpenAI (ChatGPT).** API data isn't used for training unless you opt in. Abuse-monitoring logs are kept for up to 30 days.
- **Google (Gemini).** Paid and free use differ:
  - With billing set up, prompts and responses aren't used to improve Google's products.
  - On the free tier, Google may use them to improve its products, and human reviewers may read them.
  - **Inglenook should warn about this before a Gemini key is saved.** See gap 3.

## Source by source

"Standard" is what tier 2, Ollama, Continue in Claude and Mac apps get. "Your key" is the most tier 4 can get, if you choose it.

| Source | Apple's on-device brain | Standard, at most | Your key, at most |
|---|---|---|---|
| Calendars (next 7 days) | Title, time, person, place, notes | Title, time, person, place, notes. "Titles and times" drops all but title and time | Same as standard |
| Reminders | Title, due date, list, person | Same | Same |
| Memory (saved facts) | The fact | The fact | Same |
| Capture (something you paste or share) | All of it | Only the lines with a date, and only after you tap Ask, then Send | All of it, if you choose "All of it" |
| Photos | Photo ids, dates and labels. Inglenook's own code reads the photos, text in them and places (for duplicates), but no brain is given those | Photo ids, dates and labels. Never the photos, places or text in them | Same as standard. Nothing more is sent to any brain yet |
| Gmail (planned) | Messages from the last 30 days, read on the device | Nothing | Nothing |
| Messages, Mail, Invites, Shortcuts | Read nothing | Nothing | Nothing |

### Always true, whatever you choose

- Every source starts off, and every cloud setting starts at Nothing.
- Every send is in the Sent log (Settings): where it went, when, and which sources. Never the text.
- The brain only proposes; Inglenook checks each action against your settings. Some actions always wait for your tap, on any brain:
  - deletes;
  - anything that leaves the house: a message, an email, an invite, a Shortcut;
  - anything that came from an email;
  - anything an app on the Mac proposes.
- Keys are kept in the iPhone's Keychain. Nothing goes to an Inglenook server, because there isn't one.

## Gaps this review found

1. **No consent screen yet.** Built on 12 Dec 2026 (`ConsentBook`, `CloudConsentSheet`), for every brain off the device, Private Cloud Compute and Ollama included. Continue in Claude doesn't show it: you see all of what goes and share it yourself. Apple's guideline 5.1.2(i) needs clear consent before personal data goes to a third-party AI, and the user's own key doesn't change that. The first send to each provider should show:
   - the provider's name;
   - which sources it gets, at what level;
   - what the provider keeps (the table above).
2. **One setting covers different brains.** "A cloud brain may see" applies to Apple, Anthropic, OpenAI, Google and your own Ollama alike. The footer now says when a choice only reaches your key. A one-page summary per brain ("Claude gets: calendars with notes, reminders, memory") would be clearer still. Done on 12 Dec 2026: Settings, Brain lists what the chosen brain gets, source by source.
3. **Gemini's free tier.** Done on 12 Dec 2026. Settings, Brain says, above the key field, that free-tier prompts may be used by Google and read by people, and points to setting up billing.
4. **Siri AI needs its own limits.** If Inglenook offers tools to Siri, decide whether Siri counts as a standard brain. The safe default is yes, since its answers run on Apple's servers under Siri's terms, not Inglenook's.
5. **Private Cloud Compute's hardware.** A developer forum thread cites reports that PCC now also runs outside Apple's own data centres. Apple's published promise hasn't changed. Watch for Apple's answer before saying more than "Apple says".
6. **Ask's footer.** Done on 12 Dec 2026. It named the host but not what the provider keeps; it now adds one line from the table above.

## Email: organise first, trust later

Michael's aim: tidy the inbox and unsubscribe from noise, moving mail to folders so you can check and delete it yourself, until you trust Inglenook to do it on its own.

1. **Read on the device only.** Plain code spots noise from the message headers:
   - a List-Unsubscribe header;
   - bulk-mail markers;
   - senders you never open or reply to.

   Apple's on-device model can help with borderline cases. Mail stays at Nothing for every cloud brain, your key included. That keeps the promise, and it keeps mail off any server, which matters for Google's review (step 6).
2. **Suggest.** For example: "42 newsletters from 9 senders this month". Nothing has moved yet.
3. **Move.** One tap applies a label such as "Inglenook/Noise" and archives the mail. It's reversible, and Inglenook never deletes. You check the folder and delete it yourself.
4. **Earn trust per sender.** After you've confirmed a sender's batches a few times without undoing, Inglenook offers "Allow and tell me" for that sender. It then says what it moved and offers undo. You can turn it back to "Ask each time" whenever you like.
5. **Unsubscribe.** Every unsubscribe waits for your tap: it leaves the house, and it tells the sender your address is live. As agreed in `docs/plans/email.md` (decision 5), Inglenook sends the sender's one-click unsubscribe request (RFC 8058) itself. It does this only after a sheet naming the sender's host, and through a one-off `NetworkGuard` allowance for that one address, once. Senders without one-click get their unsubscribe page opened for you instead.
6. **Google's rules.** Reading and labelling Gmail needs `gmail.modify`, which is a restricted scope.
   - Personal use and testing with up to 100 people need no verification.
   - A public release needs Google's restricted-scope verification. The yearly security assessment is tied to storing or sending the data to servers, which Inglenook doesn't do.
   - Apple's Mail app has no API for other apps, so iCloud and other accounts would need IMAP later.
