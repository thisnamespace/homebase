# Family connecting: plan

9 December 2026. Research only; nothing in the repository was changed.

## 1. What is possible, and what isn't

Earlier findings, checked:

- **Reading a Family Sharing group: not possible.** I found no API, and a 2021 forum question asking for one has no answer. Inglenook needs its own family list.
- **Sharing a calendar from EventKit: not possible.** `EKCalendar` has no sharing property or method.
- **Shared calendars and reminders lists already sync through iCloud**, as Apple's support pages confirm. New gap: Apple's Reminders app can assign a reminder to a person, but `EKReminder` has no assignee property, so Inglenook can't read or set who does a chore.
- **Calendar IDs differ between phones.** A full sync loses `calendarIdentifier`. `calendarItemExternalIdentifier` (iOS 6) finds the same item across devices, except on Exchange.

| Option | API, minimum OS | Notes |
| --- | --- | --- |
| Share a zone | `CKShare(recordZoneID:)`, iOS 15 | Up to 100 participants, each with an iCloud account |
| Sync | `CKSyncEngine`, iOS 17 | Syncs the private and shared databases. The app handles `serverRecordChanged` |
| Encrypted fields | `CKRecord.encryptedValues`, iOS 15 | Keys belong only to the owner and participants **when Advanced Data Protection is on** |
| Invite | `ShareLink` with `CKShareTransferRepresentation`, iOS 16; `UICloudSharingController`, iOS 10 | Sent through Messages or Mail. Needs `CKSharingSupported` |
| Accept | `windowScene(_:userDidAcceptCloudKitShareWith:)`, iOS 13, then `CKAcceptSharesOperation` | SwiftUI needs a scene delegate |
| Remove, leave | `CKShare.removeParticipant`; a participant deleting the share removes them | |
| Nearby, new | Wi-Fi Aware with DeviceDiscoveryUI `DevicePicker`, iOS 26, iPhone 12 or later | The system pairs the devices. Needs the `com.apple.developer.wifi-aware` entitlement |
| Nearby, older | Bonjour with `NWListener`/`NWBrowser`, or `NetworkListener` from iOS 26 | You bring your own security. TLS-PSK works only on the older API, without TLS 1.3 |
| Multipeer Connectivity | | Deprecated in Xcode 27 (TN3213) |
| Own encryption | CryptoKit `HPKE`, iOS 17 | swift-crypto 4.5.2, which Inglenook pins, has HPKE, so it runs in Linux tests |

- **Encryption.** Apple says: "With standard data protection, iCloud content that you share with other people is not end-to-end encrypted." Advanced Data Protection keeps shared content end-to-end encrypted only "as long as all participants" have it on. Inglenook can't count on that, so it should encrypt with its own keys.
- **Storage.** The owner pays (an Apple engineer on the forums, not the docs). The data is a few kilobytes.
- **iOS 26.** CloudKit now hides participants' email addresses from apps without `com.apple.developer.icloud-extended-share-access` (an Apple engineer on the forums). Inglenook stores members' names itself, so it doesn't need that entitlement.
- **iOS 27.** The release notes have nothing new for family sharing, nearby networking or Multipeer.

## 2. Recommended design

**First set to share:**

1. Members: a name, a colour, and each device's public key.
2. Person tags for shared calendars and lists, matched by title and account. Each phone confirms the match once.
3. Who does each chore, keyed on the reminder's external identifier.
4. Facts the user marks as shared. Personal memory stays on the phone.
5. "Please add this" requests between parents.

Later: approved skills, and "seen" or "done" receipts.

**Channel.** Use iCloud only: one `Family` zone in the organiser's private database, shared zone-wide with `publicPermission = .none` and synced by two `CKSyncEngine`s (private and shared). Leave nearby out for now: it needs both phones together and iOS 26, and it's a second transport to maintain. Add it later for families who don't use iCloud.

**Encryption (rules in InglenookCore):**

- Each device makes a Curve25519 key pair. The private key goes in the Keychain, this device only.
- The organiser makes a 256-bit family key with an epoch number, and wraps it with HPKE for each approved device. The wrap uses HPKE's authenticated mode, so a device opens a wrapped key only when a device it has already approved made it.
- Each item is sealed with AES-GCM. The record name, type and epoch are associated data, so a ciphertext can't be moved to another record. It's stored in `encryptedValues["box"]`, so phones with Advanced Data Protection get Apple's layer too.
- **Safety code.** A joining device and the approving device both show 40 digits, in eight groups of five, worked out from all the device keys. People compare them in person or on FaceTime, so no one, Apple included, can slip in a key. Eight digits was too short: someone in the middle could try keys until two codes matched.
- Cost: about 500 lines with tests. If a phone loses its key, any approved device can wrap it again.

**Invite and accept.** The organiser taps Settings, Family, Invite, which sends a link by Messages. The other parent taps it. Inglenook accepts the share, makes a device key, writes a sealed Member record and shows the code. The organiser sees "Sam's iPhone wants to join" with the same code and approves, which wraps the key. A second device, such as an iPad, joins the same way.

**Leaving and removal.**

- The organiser removes someone with `removeParticipant`. Inglenook then moves to a new epoch: a new key, wrapped for the remaining devices, with live items sealed again.
- A member leaves by deleting the share. CloudKit then takes them off it.
- On the departed phone, the zone disappears and Inglenook deletes the family cache and keys. Personal data stays.
- Their items stay in the organiser's zone, and events they accepted stay in their own calendar. Inglenook can't take back what they saw, and it says so.
- If the organiser stops the family, it ends for everyone. I found no API to hand a share to another owner.

**Conflicts.** Store one fact per record.

- Each sealed payload carries a counter and a device ID. The higher counter wins, and a tie goes to the device ID.
- A delete beats an edit.
- Requests are append-only, and only the person a request went to can accept or decline it.
- `serverRecordChanged` goes to a pure `FamilyMerge.resolve`.

**Fitting the 12 rules:**

- A received request becomes a `ProposedAction`. It passes `ActionValidator` with the receiver's grants and always needs confirmation, as Mac connector proposals do under rule 8.
- Shared skills arrive as `.proposed` and must pass `SkillBook.problems` on the phone that receives them.
- Everything works with no AI model.
- iOS makes CloudKit's traffic itself, so `NetworkGuard` can't see it. Instead, the sync engines exist only while the Family grant is on, and a test checks that. Each send goes in the Sent log as "iCloud (CloudKit)" with its size.

## 3. What it reads, writes and sends

| | Reads | Writes | Sends |
| --- | --- | --- | --- |
| Family (off by default) | Sealed items from the family zone; calendar and list titles to match tags; reminder external IDs | Items you share; keys in the Keychain; received items in the vault (Inglenook data, not calendar contents) | Sealed items to iCloud through CloudKit. Apple sees the participants' Apple Accounts and record counts, sizes and times, not the contents. The invite link goes by Messages or Mail. No Inglenook server |

## 4. Entitlements, review and membership

- **Entitlements:**
  - iCloud with CloudKit, container `iCloud.com.thisnamespace.inglenook`
  - Push Notifications
  - Background Modes, remote notifications
  - `CKSharingSupported` in Info.plist
  - The same container on the Mac app
  - No Wi-Fi Aware yet
- **Paid membership.** iCloud and push need the paid Apple Developer Program (an Apple engineer on the forums; Apple's capability table couldn't be read here). A free account can't run this feature.
- **Schema.** Deploy the CloudKit schema to production before TestFlight.
- **Review risks:**
  - The app must stay useful without iCloud, and it does.
  - Privacy label: Apple's guidance says Apple's own data collection isn't the developer's to disclose. My reading is "Data Not Collected", but check before submitting.

## 5. Build plan

Each step is one pull request. Checks use two phones on two Apple Accounts. Every step with UI keeps `performAccessibilityAudit()` passing.

1. **Family model (core).**
   - Code: item types with size caps and versions, and new manifest text.
   - Tests: Family is off on a fresh install, `NetworkGuard` allows no host, and oversized or unknown items are refused.
2. **FamilyCrypto (core).**
   - Code: wrapping, sealing and the safety code.
   - Tests: round trips work, a wrong key fails, a moved box fails, the code is the same in any key order, and the sealed bytes don't contain the plain text.
3. **Rules (core).**
   - Code: `FamilyMerge`, the request states, the rotation plan, and `origin: .family` in `ActionValidator`.
   - Tests: a family request never gets `.run`.
4. **Join (app).**
   - Code: the capabilities, the sync engines, invite, accept and the safety-code screen.
   - Check: A invites B, both show the same code, and A approves. CloudKit Console shows only ciphertext.
5. **Tags, chores, facts (app).**
   - Check: put both phones in aeroplane mode and edit the same chore on each. After reconnecting, both show the same result.
6. **"Please add this" (app).**
   - Check: an event A sends waits under Today on B until B confirms it.
7. **Remove, leave, rotate (app).**
   - Also: the README table and a docs page.
   - Check: A removes B, and B's Family screen empties. A's next item uses the new epoch.
8. **Later:** shared skills, then nearby mode.

## 6. Decisions for Michael

1. Pay for the Developer Program now? **Yes.** Nothing here runs without it.
2. Use the first set above? **Yes.** Skills come later.
3. Encrypt with Inglenook's own keys on top of iCloud? **Yes.**
4. Can any approved device approve new ones, or only the organiser? **Any, with the safety code.**
5. Children in the first version? **No.** They come later, read only.
6. Nearby mode now? **No.**
7. Sign each item per device? **Not yet.**
8. The family ends if the organiser stops it: acceptable? **Yes, with a warning.**

Recommended answers used for 5.1 to 5.3; Michael to confirm. Decisions 2 to 8 had no answer on 10 Dec 2026, when Michael asked for the rest of the roadmap to be built, so 5.1 to 5.3 follow the recommended answer to each. They are plain Swift in `InglenookCore` and need no CloudKit or paid membership.

## 7. Sources

Apple documentation:
- https://developer.apple.com/documentation/cloudkit/ckshare
- https://developer.apple.com/documentation/cloudkit/ckshare/init(recordzoneid:)
- https://developer.apple.com/documentation/cloudkit/ckshare/participant
- https://developer.apple.com/documentation/cloudkit/ckrecord/encryptedvalues
- https://developer.apple.com/documentation/cloudkit/encrypting-user-data
- https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5
- https://developer.apple.com/documentation/cloudkit/cksharetransferrepresentation
- https://developer.apple.com/documentation/cloudkit/sharing-cloudkit-data-with-other-icloud-users
- https://developer.apple.com/documentation/uikit/uicloudsharingcontroller
- https://developer.apple.com/documentation/uikit/uiwindowscenedelegate/windowscene(_:userdidacceptcloudkitsharewith:)
- https://developer.apple.com/documentation/xcode/configuring-icloud-services
- https://developer.apple.com/documentation/eventkit/ekcalendar
- https://developer.apple.com/documentation/eventkit/ekcalendar/calendaridentifier
- https://developer.apple.com/documentation/eventkit/ekcalendaritem/calendaritemexternalidentifier
- https://developer.apple.com/documentation/eventkit/ekreminder
- https://developer.apple.com/documentation/wifiaware
- https://developer.apple.com/documentation/wifiaware/building-peer-to-peer-apps
- https://developer.apple.com/documentation/devicediscoveryui
- https://developer.apple.com/documentation/technotes/tn3213-moving-from-multipeer-connectivity-to-network-framework
- https://developer.apple.com/documentation/cryptokit/hpke
- https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27-release-notes
- https://developer.apple.com/app-store/app-privacy-details/

Apple session, security guide and support pages:
- WWDC21 "What's new in CloudKit": https://developer.apple.com/videos/play/wwdc2021/10086/
- https://support.apple.com/en-us/guide/security/sec973254c5f/web
- https://support.apple.com/102651
- https://support.apple.com/guide/iphone/share-icloud-calendars-iph7613c4fb/ios
- https://support.apple.com/guide/iphone/share-and-assign-reminders-iph2a8f9121e/ios

Forums (Apple engineers' replies, not documentation):
- Who pays for storage: https://developer.apple.com/forums/thread/851999
- Hidden participant details in iOS 26: https://developer.apple.com/forums/thread/788427
- iCloud and push need the paid membership: https://developer.apple.com/forums/thread/811929
- Unanswered question about Family Sharing members: https://developer.apple.com/forums/thread/671141

Code:
- swift-crypto, which has `Sources/Crypto/HPKE` at 4.5.2: https://github.com/apple/swift-crypto
