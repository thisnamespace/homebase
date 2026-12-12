# Inglenook: email plan

9 Dec 2026. Dates in brackets are each source's own "last updated" date.

## 1. What is possible, per provider

**Gmail.** Works from the phone with no server. Create an **iOS** OAuth client (bundle ID, reversed client ID as the URL scheme) [S4]. No client secret applies to iOS clients; use PKCE with S256; authorise at `accounts.google.com/o/oauth2/v2/auth`, swap and refresh at `oauth2.googleapis.com/token`, revoke at `oauth2.googleapis.com/revoke` [S3, 2026-10-16]. Incremental authorisation is not supported for installed apps, and users can untick single scopes, so read the `scope` field of the token response [S2, 2026-11-19]. One conflict: the installed-app guide says custom URI schemes "are no longer supported" [S3], while the iOS sign-in guide still uses the reversed client ID scheme [S4]. Build step 2 tests this on the phone before anything else.

Scopes [S1, 2026-09-10]: `gmail.readonly` (read) and `gmail.modify` (archive and label; it also allows sending) are both **restricted**. `gmail.metadata` is also restricted and can't search [S6]. `gmail.labels` is non-sensitive but can't apply labels. Archive is `messages.batchModify` removing `INBOX`, up to 1,000 ids a call [S5].

Release routes:
- **Personal audience**: only the Google account that created the project can sign in, with no verification, no user cap and no 7-day expiry. One-way choice [S8].
- **External, Testing**: up to 100 named test users, who see a warning, and whose consent and refresh tokens expire after 7 days [S8, S7].
- **In production**: restricted scope verification ("several weeks") plus a security assessment every 12 months [S9, 2026-11-18; S10]. Google charges nothing; labs do. A blog survey puts Tier 2 at about US$540 to $1,500 and 1 to 4 weeks (not Google) [S12]. Google ties the assessment to apps that can reach data "from or through a third-party server" but says nothing about apps that never use a server; a forum question on exactly this has no answer [S9, S11]. Expect to be assessed, especially with cloud brains.
- Limited Use: data may go to third parties only for user-facing features with the user's consent, and never to train general models [S13, 2026-09-03].

**Outlook and Microsoft 365.** MSAL or plain OAuth with an iOS/macOS registration, authority `login.microsoftonline.com/common` (personal and work accounts), Graph at `graph.microsoft.com` [S15]. `Mail.Read` and `Mail.ReadWrite` need no admin consent when delegated [S14, 2026-12-02]; `move` works on personal accounts [S16]. No Google-style assessment. Work tenants may block consent to unverified multi-tenant apps; publisher verification is free but needs a Partner Program ID and a work account [S17].

**iCloud Mail and other IMAP.** `imap.mail.me.com:993`, TLS, app-specific password [S18, 3 Feb 2026]. No OAuth or HTTPS API: needs a TLS socket, an IMAP client and a MIME parser.

**Apple Mail.** No iOS API reads Mail's messages. MailKit is **macOS 12+ only**: an action handler sees messages as Mail downloads them [S19]. A possible later Mac-only route.

**Most practical second provider: Outlook through Graph.** It is HTTPS, so it fits `NetworkGuard` and the Sent log as they are.

## 2. Recommended design

- **Gmail stays a `ConnectorManifest` entry, off by default.** `.read` asks for `gmail.readonly`; switching to `.readWrite` reruns sign-in asking for both scopes. Cloud visibility starts at Nothing; Titles and times means sender, subject and date, never bodies.
- **Own OAuth code, not Google's SDK or MSAL.** The SDKs make their own requests, bypassing `GuardedHTTP` (rule 2). Use `ASWebAuthenticationSession`, ephemeral; token calls go through `GuardedHTTP`; the refresh token lives in the vault.
- **Rule 6.** Mail is read live and held in memory. The vault keeps only the token and handled message ids, never subjects, snippets or drafts.
- **Finding dates, three layers, all producing the same `EventDraft`:**
  1. schema.org JSON-LD or Microdata (`EventReservation`, `Event`, flight and restaurant types) [S20], trusted only when the message passed DMARC, as Gmail requires DKIM or SPF for markup [S21].
  2. Plain rules plus `NSDataDetector` [S23] on subject and plain-text body, limited to senders on a short list (school, clubs, GP) or keywords. Every phone.
  3. Apple's on-device model with guided generation (`@Generable`) [S22], behind `#available`, given one message at a time with no tools. It only fills a draft.
- **Proposals until confirmed.** A new `MailSuggestion` carries the draft plus its provenance (message id, From address, `Authentication-Results`, snippet). `ActionValidator` gains one rule: any action whose provenance is mail is `.needsConfirmation`, whatever `confirmWrites` says. The card shows the real From address, "Sender checked by Gmail" or "Sender not verified", the snippet and the date found. Add opens the existing event form prefilled. No links or attachments go into events.
- **Prompt injection.** Mail text reaches a brain only in a fenced, labelled data block; the extraction call has no tools; a proposal citing mail still needs a tap.
- **Clean-up** (needs `.readWrite`). Group mail by `List-Id` and `List-Unsubscribe`, show counts per sender, archive in batches the user approves. Unsubscribe uses RFC 8058 one-click: an HTTPS POST of `List-Unsubscribe=One-Click`, with no cookies or credentials [S24]; Gmail has required it of bulk senders since 1 Feb 2024 [S25]. The sender's host isn't in any manifest, so `NetworkGuard` gets a one-off allowance: one URL, one POST, after the user confirms a sheet naming the host. Never `mailto:`, which needs sending.

## 3. What it reads, writes and sends

| Part | Reads | Writes | Sends, and to which host |
| --- | --- | --- | --- |
| Google sign-in | Nothing from mail | Refresh token into the vault | Sign-in page `accounts.google.com` (in Apple's sign-in sheet); code, PKCE verifier and refresh token to `oauth2.googleapis.com` |
| Gmail read | Messages from the last 30 days matching a search: headers, snippet, body | Handled message ids into the vault | Requests to `gmail.googleapis.com` |
| Gmail clean-up | As above | Labels added, `INBOX` removed, in approved batches | `gmail.googleapis.com` |
| Unsubscribe | `List-Unsubscribe` headers | Nothing | One POST to the sender's own HTTPS host, after you confirm it. It tells the sender your address is live |
| Brains | Mail at its cloud visibility (on-device sees what Inglenook reads) | Nothing | Existing brain hosts only; each send in the Sent log |
| Outlook (later) | As Gmail | Move to Archive | `login.microsoftonline.com`, `graph.microsoft.com` |
| iCloud (later) | As Gmail | Move to Archive | `imap.mail.me.com:993` |

Inglenook never sends mail. `gmail.modify` would let it; the code has no send path and a test checks no send endpoint is built.

## 4. Setup Michael does himself, and review risks

1. Google Cloud console: new project, Gmail API on, branding page, audience **Personal** for your own mailbox.
2. Data access: add `gmail.readonly` and `gmail.modify`.
3. Clients: an iOS client with the app's bundle ID; a second for the Mac bundle if it differs. Put the client ID and reversed scheme in `Config/Local.xcconfig`, not in git.
4. For family later: a second project, External, Testing, each person a test user.
5. Later, Azure: app registration, iOS/macOS platform, "any organisational directory and personal Microsoft accounts".

App Store risks: guideline 4.8 shouldn't apply, as Google sign-in reads mail and doesn't create the user's primary account [S26]. 5.1.1 needs a privacy policy covering mail; 5.1.2(i) needs explicit permission before mail goes to a third-party AI [S26]. 2.1 needs review to work: reviewers can't sign in to an unverified Testing app unless added as test users, so ship Gmail behind a switch, or wait for verification.

## 5. Build plan

1. **Core: mail types and the confirmation rule.** `MailSummary` (in memory), `MailSuggestion` with provenance, the validator rule. Tests: mail-sourced actions need confirmation even with `confirmWrites` off; Titles and times drops bodies; the vault has no field for mail text. App and phone: none.
2. **Core: PKCE and Google OAuth requests.** Verifier and S256 challenge, authorise URL, token and refresh bodies, scope-granted parsing. Tests use the RFC 7636 example vector; all hosts sit in the Gmail manifest. App: `ASWebAuthenticationSession` sign-in, token in the vault, Settings shows "Signed in as ...". Phone: sign in with your own account; the Sent log shows only `oauth2.googleapis.com`; Sign out revokes.
3. **Core: date finding.** JSON-LD and Microdata parser, `Authentication-Results` reader, display-name spoof check, keyword and allow-list rules. Tests use invented emails, including a forged `PayPal <x@evil.example>` that fails DMARC. App: Gmail reader (list with `newer_than:30d`, then get), a Suggestions section under Today. Phone: email yourself "Sports day Friday 14:00"; a card shows sender and snippet; nothing saves until you tap Add.
4. **On-device extraction.** Prompt builder with a fenced data block and no tools, tested on Linux; app uses `@Generable` behind `#available`. Phone: an email with a vague date gets a suggestion on the 17 Pro and a rules-only one on an iOS 18 phone.
5. **Clean-up.** Newsletter grouping, batch splitting at 1,000, one-off unsubscribe allowance in `NetworkGuard`. Tests: the allowance covers one URL once; POST body and headers match RFC 8058; archive refused below `.readWrite`. App: Clean up screen with counts and Approve. Phone: archive one newsletter sender, check Gmail on the web.
6. **Outlook through Graph**, the same pattern, if chosen.
7. **README and thisnamespace.com page** with the table above.

## 6. Decisions for Michael

**Agreed on 10 Dec 2026:** Michael accepted all 7 recommendations below, in italics.

1. Personal audience (your mailbox only) or Testing (family, sign in weekly)? *Personal now; Testing when someone else asks.*
2. Pay for verification and the assessment to put Gmail in a public release? *Not yet; ship without Gmail first.*
3. May mail reach cloud brains? *Nothing at first; at most sender and subject.*
4. Keep pending suggestions between launches? *No, only handled ids.*
5. One-click unsubscribe POST, or open the link in Safari? *POST, after a sheet naming the host.*
6. Second provider: Outlook or iCloud? *Outlook, unless the family mostly uses iCloud Mail.*
7. Google's SDK or own OAuth code? *Own code, to keep rule 2.*

## 6a. Added on 11 Dec 2026: organise first, trust later

Michael's aim: tidy the inbox and unsubscribe from noise, by moving mail to folders that he checks and deletes himself, until he trusts Inglenook to do it on its own.
- Step 5's clean-up applies a label such as "Inglenook/Noise" and archives. It never deletes.
- After a sender's batches have been confirmed a few times without Undo, Inglenook offers "Allow and tell me" for that sender. It then says what it moved and offers Undo. That choice is per sender, and Michael can turn it back to "Ask each time" at any time.
- Mail still reaches no cloud brain, your own key included (decision 3). `docs/privacy-tiers.md` has the full flow.

## 7. Sources

- S1 Gmail API scopes (2026-09-10): https://developers.google.com/gmail/api/auth/scopes
- S2 OAuth for iOS and desktop apps (2026-11-19): https://developers.google.com/identity/protocols/oauth2/native-app
- S3 Same guide, installed-app version (2026-10-16): https://developers.google.com/accounts/docs/OAuth2InstalledApp
- S4 Google Sign-In for iOS and macOS (2026-11-18): https://developers.google.com/identity/sign-in/ios/start-integrating
- S5 messages.batchModify (2026-05-06): https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages/batchModify
- S6 messages.list (2026-04-15): https://developers.google.com/workspace/gmail/api/reference/rest/v1/users.messages/list
- S7 Using OAuth 2.0, refresh token expiry (2026-11-19): https://developers.google.com/identity/protocols/oauth2
- S8 Manage app audience (Personal, Testing): https://support.google.com/cloud/answer/15549945
- S9 Restricted scope verification (2026-11-18): https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification
- S10 Security assessment: https://support.google.com/cloud/answer/13465431 and FAQ https://support.google.com/cloud/answer/13463817
- S11 Forum question, client-only app and CASA, unanswered (13 Oct 2026, not Google): https://discuss.google.dev/t/restricted-gmail-scope-in-a-client-only-app-is-a-security-assessment-required/404126
- S12 CASA lab prices, blog citing 2024 figures (not Google): https://switchlabs.dev/post/casa-tier-2-tier-3-security-review-providers-pricing-and-the-cheapest-option
- S13 Workspace user data policy (2026-09-03): https://developers.google.com/workspace/gmail/api/policy
- S14 Graph permissions reference (2026-12-02): https://learn.microsoft.com/en-us/graph/permissions-reference
- S15 MSAL iOS tutorial: https://learn.microsoft.com/entra/identity-platform/tutorial-v2-ios
- S16 Graph message move (2024-04-04): https://learn.microsoft.com/en-us/graph/api/message-move
- S17 Publisher verification (2024-08-13): https://learn.microsoft.com/en-us/entra/identity-platform/publisher-verification-overview
- S18 iCloud Mail server settings (3 Feb 2026): https://support.apple.com/en-us/102525
- S19 MailKit: https://developer.apple.com/documentation/mailkit
- S20 Gmail markup, EventReservation: https://developers.google.com/workspace/gmail/markup/reference/event-reservation
- S21 Registering markup with Google (2026-09-10): https://developers.google.com/workspace/gmail/markup/registering-with-google
- S22 Foundation Models guided generation: https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation
- S23 NSDataDetector: https://developer.apple.com/documentation/foundation/nsdatadetector
- S24 RFC 8058, one-click unsubscribe (Jan 2017): https://www.rfc-editor.org/rfc/rfc8058
- S25 Gmail email sender guidelines: https://support.google.com/a/answer/81126
- S26 App Review Guidelines: https://developer.apple.com/app-store/review/guidelines/

Not verified: the Gmail scope page at its newer URL (https://developers.google.com/workspace/gmail/api/auth/scopes) could not be fetched; the older URL above gave the list. `messages.batchModify` also lists a `gmail.modify.restricted` scope that the scope page does not; don't rely on it.
