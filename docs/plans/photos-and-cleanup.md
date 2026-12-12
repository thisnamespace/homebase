# Plan: Photos (dedupe, look up, share) and clean-up

9 Dec 2026. Minimum OS versions come from Apple's documentation (Sources). Forum and blog claims are marked.

## 1. What is possible and what isn't

### Photos dedupe

| Need | How | Minimum OS |
| --- | --- | --- |
| Read the library | `PHPhotoLibrary.requestAuthorization(for: .readWrite)`, full or limited | iOS 14 |
| Bursts | `PHAsset.burstIdentifier`, `burstSelectionTypes`, `representsBurst`, `fetchAssets(withBurstIdentifier:options:)` | iOS 8 |
| Screenshots | `PHAssetCollectionSubtype.smartAlbumScreenshots`, or `mediaSubtypes` | iOS 9 |
| Near-duplicates | Vision `GenerateImageFeaturePrintRequest`, `FeaturePrintObservation.distance(to:)`, raw `data` and `elementCount` | iOS 18 |
| Receipts, notes | `CalculateImageAestheticsScoresRequest` (`isUtility`, `overallScore`) | iOS 18 |
| Hazy shots | `DetectLensSmudgeRequest` (A14 or later) | iOS 26 |
| Blurry shots | No Apple request; our own sharpness measure (Laplacian variance, from a blog) | Any |
| Delete | `PHAssetChangeRequest.deleteAssets(_:)`; Photos shows its own alert per change block; photos go to Recently Deleted (forum) | iOS 8 |
| Long scans | `BGContinuedProcessingTask`: starts from a tap, progress in a Live Activity | iOS 26 |
| Only rescan what changed | `PHPersistentChangeToken` | iOS 16 |
| No downloads | `PHImageRequestOptions.isNetworkAccessAllowed = false` (default) | iOS 8 |

Apple's Duplicates album (iOS 16) is not exposed: `PHAssetCollectionSubtype` has no duplicates, People or Places case.

Speed has no Apple figure. Blogs report 12,000 photos in under a minute on an iPhone, and on a Mac with 35,000 photos, splitting at 10-minute gaps cut 600 million comparisons to a few hundred thousand (distance threshold 0.35). We measure our own in step 3.

### Photos look up

| By | How | Minimum OS |
| --- | --- | --- |
| Date, type, favourite | `PHFetchOptions` predicates on `creationDate`, `mediaSubtypes`, `isFavorite` | iOS 8 |
| Place | `PHAsset.location` on the device. Place names need `MKReverseGeocodingRequest` (iOS 26) or deprecated `CLGeocoder`, which ask Apple's servers | iOS 8 |
| Caption, keywords | `PHAsset.extendedMetadata` (`caption`, `keywords`), `PHAsset.rating` | iOS 27 |
| Text in a photo | Vision `RecognizeTextRequest` | iOS 18 |
| Plain labels ("dog", "beach") | Vision `ClassifyImageRequest` | iOS 18 |
| Description | Foundation Models `Attachment`, on-device model, Apple Intelligence only | iOS 27 |

Not available: People and Pets (forum: no API), Places, Memories, Photos' search index, and a locked Hidden album (forum). At the WWDC26 lab Apple said keywords can't be queried. Without Apple Intelligence everything but descriptions works. A blog measured about 3 seconds per description on an iPhone 16e.

### Photos share

| Route | Possible | Notes |
| --- | --- | --- |
| Share sheet (`ShareLink`, iOS 16) | Yes | Messages, AirDrop, any app |
| Photos picker (`PhotosPicker`, iOS 16) | Yes | Needs no library permission |
| Normal album (`PHAssetCollectionChangeRequest`) | Yes | Not shared |
| iCloud Shared Album | Read only | `albumCloudShared`; no creation API (unanswered forum). Don't build on adding |
| iCloud Shared Library | No | Apple DTS on the forums |

### Calendar and reminder clean-up

| Need | How | Minimum OS |
| --- | --- | --- |
| Which calendars can change | `EKCalendar.allowsContentModifications`, `isImmutable`, `isSubscribed`, `type` (`.subscription`, `.birthday`) | iOS 4 |
| Delete events and reminders | `remove(...commit: false)`, then `commit()` | In use in Inglenook today |
| Delete a calendar or list | `EKEventStore.removeCalendar(_:commit:)`; error 72 if an account would lose its last default calendar (forum) | iOS 5 |
| Old completed reminders | `predicateForCompletedReminders(withCompletionDateStarting:ending:calendars:)` | iOS 6 |
| Scan events | `predicateForEvents(withStart:end:calendars:)`, four years per query | iOS 4 |

Unknown until tried: whether `removeCalendar` removes a subscribed calendar, and whether a reminder list is shared (`EKCalendar` has no property for it).

### What iOS does not allow

Inglenook must never claim to: see or delete other apps or their caches; read Apple's Duplicates, People, Places or Memories; delete without iOS's alert, permanently, or from Recently Deleted; add to Shared Albums or the Shared Library; scan reliably while closed; read photos inside other apps. Deleting frees no space at once.

## 2. Recommended design

**Photos manifest entry** changes to:

- reads: "Dates, places, types and small previews of photos on this device, to find duplicates and blurry shots and to look photos up. Photos only in iCloud are not downloaded."
- writes: "Moves photos you confirm to Recently Deleted (iOS asks too), favourites, and albums you name."
- hosts stay `[]`; status becomes `.ready` in step 2.

Rules:

1. **Nothing about photos is stored** (rule 6). Results live in memory; only each scan's count and duration go in the vault.
2. **Local previews** about 512 pixels wide. Photos only in iCloud are counted and skipped.
3. **Group by time first** (10-minute gaps), then compare feature prints inside each group.
4. **Keep the best**: burst pick, favourite or edited, then sharpest. Never a whole group, a favourite or a hidden photo.
5. **Deletes always confirm.** A new `ToolDescriptor.alwaysConfirm` makes `ActionValidator` return `.needsConfirmation` for `photos.delete`, `calendar.deleteMany` and `reminders.deleteMany`, whatever `confirmWrites` says.
6. **Cloud cap.** `AccessPolicy.set` caps Photos at `.summary`: dates, counts, labels. Never pixels, places or recognised text. No Private Cloud Compute.
7. **No geocoding.** "Near" means near another photo or a place saved from one.
8. **No face recognition**: biometric data, and guideline 5.1.2(vi) questions.
9. **Share copies** with location removed by default.
10. **Family connector** later sends a note ("the photos are in the album *Swimming 2027*"), not photos.

Clean-up uses the existing Calendars and Reminders grants. It skips immutable, birthday and read-only calendars, and recurring events at first.

## 3. What it reads, writes and sends

| Part | Reads | Writes | Sends |
| --- | --- | --- | --- |
| Photo scan | Dates, types, bursts, local previews | Deletes and favourites you confirm | Nothing. iCloud Photos syncs deletes as today |
| Look up | As above, captions and keywords on iOS 27 | Nothing | Nothing; a cloud brain gets dates, counts, labels if allowed |
| Describe (iOS 27, Apple Intelligence) | Previews the person chose, up to 200 | Nothing | Nothing (on-device model) |
| Share | The photos picked | A temporary copy, deleted after | To the app picked in the share sheet |
| Calendar clean-up | Events and calendars | Deletes events and calendars the person confirms | Nothing |
| Reminder clean-up | Completed reminders and lists | Deletes those the person confirms | Nothing. Shared lists change for everyone through iCloud |

## 4. Permissions, keys and review risks

- `NSPhotoLibraryUsageDescription` (iOS and Mac): "Inglenook looks through your photos on this device to find duplicates and blurry shots, and deletes only the ones you confirm."
- `BGTaskSchedulerPermittedIdentifiers` for the iOS 26 scan task.
- Mac sandbox: `com.apple.security.personal-information.photos-library`.
- Maybe `PHPhotoLibraryPreventAutomaticLimitedAccessAlert`; confirm the name in Xcode first.
- None for clean-up.

Review risks: 2.3.1(a), misleading marketing (say "move 212 photos to Recently Deleted", never "free 4 GB"); 5.1.1(ii), purpose strings; 5.1.2(vi), no photo data for marketing or data mining.

## 5. Build plan

One pull request each, on a branch.

**1. Core rules.** Manifest text, `alwaysConfirm`, cloud cap, `photos.find` and `photos.delete` tools. Tests: delete confirms with `confirmWrites` off; Photos never above `.summary`; Photos adds no host to `NetworkGuard`. Phone: Connections shows the new wording.

**2. Screenshots and bursts.** Core: `PhotoCleanupRules` over plain values. Tests: never a whole burst or a favourite; screenshots over 30 days old. App: `Shared/Sources/PhotoLibrarySource.swift`, permission and limited access, a Clean up screen. Phone: take a burst and three screenshots, delete them, find them in Recently Deleted.

**3. Near-duplicates and blur.** Core: time groups, distance on `[Float]`, sharpness on a greyscale buffer, best-pick order; tests with invented vectors and tiny synthetic images. App: Vision requests, the iOS 26 task behind `#available`, "Scanned N photos in S seconds". Phone: five near-identical shots and one blurred; record count and seconds in `docs/first-run-iphone.md`.

**4. Look up.** Core: `PhotoQuery` from a typed line ("screenshots last week", "dog") with a fixed word-to-label list; parsing tests. App: metadata search everywhere, text and labels over a chosen range, iOS 27 captions and descriptions behind `#available`. `photos.find` returns ids, dates and labels only. Phone: find a screenshot by a word in it, Apple Intelligence on and off.

**5. Share.** Core: a pure function stripping GPS keys from metadata; tests. App: `ShareLink` with copies, "Put in an album". Phone: message yourself a photo; its Info shows no location.

**6. Calendar and reminder clean-up.** Core: `DuplicateEvents` (normalised title, same times, writable copy only), `StaleCalendars` (nothing 12 months either side), `OldCompletedReminders`, `EmptyLists`; tests with invented events. App: a Tidy screen, one `commit()`. Phone: add a test event twice, subscribe to a holiday calendar, compare counts with Calendar and Reminders.

## 6. Decisions for Michael

Michael agreed all 9 recommendations on 10 Dec 2026.

1. Keep a photo index between runs? **No.** Measure first; it would need rule 6 changed.
2. How much may a cloud brain see of Photos? **Dates, counts and labels at most.**
3. May the brain propose photo deletes? **Yes, always confirmed, plus iOS's alert.**
4. Ask for full library access? **Yes, and work with limited access.**
5. Strip location when sharing? **Yes, by default, with a switch.**
6. Download iCloud originals to scan? **No.**
7. Use Private Cloud Compute for photos? **No.** Rule 1 doesn't list it.
8. Include recurring events in clean-up? **Not in the first version.**
9. Delete subscribed calendars? **Try on a test one;** if iOS refuses, show the Settings steps.

## 7. Sources

- PHAssetCollectionSubtype: https://developer.apple.com/documentation/photos/phassetcollectionsubtype
- PHAsset: https://developer.apple.com/documentation/photos/phasset
- PHAssetExtendedMetadata (iOS 27): https://developer.apple.com/documentation/photos/phassetextendedmetadata
- PHAsset.rating (iOS 27): https://developer.apple.com/documentation/photos/phasset/rating-swift.property
- PHAssetChangeRequest: https://developer.apple.com/documentation/photos/phassetchangerequest
- deleteAssets(_:): https://developer.apple.com/documentation/photos/phassetchangerequest/deleteassets(_:)
- Requesting changes to the photo library: https://developer.apple.com/documentation/photokit/requesting-changes-to-the-photo-library
- PHAssetCollectionChangeRequest: https://developer.apple.com/documentation/photos/phassetcollectionchangerequest
- requestAuthorization(for:handler:): https://developer.apple.com/documentation/photos/phphotolibrary/requestauthorization(for:handler:)
- PHPersistentChangeToken: https://developer.apple.com/documentation/photos/phpersistentchangetoken
- isNetworkAccessAllowed: https://developer.apple.com/documentation/photos/phimagerequestoptions/isnetworkaccessallowed
- GenerateImageFeaturePrintRequest: https://developer.apple.com/documentation/vision/generateimagefeatureprintrequest
- FeaturePrintObservation: https://developer.apple.com/documentation/vision/featureprintobservation
- CalculateImageAestheticsScoresRequest: https://developer.apple.com/documentation/vision/calculateimageaestheticsscoresrequest
- ImageAestheticsScoresObservation: https://developer.apple.com/documentation/vision/imageaestheticsscoresobservation
- DetectLensSmudgeRequest: https://developer.apple.com/documentation/vision/detectlenssmudgerequest
- ClassifyImageRequest: https://developer.apple.com/documentation/vision/classifyimagerequest
- RecognizeTextRequest: https://developer.apple.com/documentation/vision/recognizetextrequest
- Vision updates: https://developer.apple.com/documentation/updates/vision
- Foundation Models Attachment (iOS 27): https://developer.apple.com/documentation/foundationmodels/attachment
- Analyzing images with multimodal prompting: https://developer.apple.com/documentation/foundationmodels/analyzing-images-with-multimodal-prompting
- WWDC26 "What's new in image understanding": https://developer.apple.com/videos/play/wwdc2026/237
- WWDC26 Camera and Photo group lab (keywords, rating): https://developer.apple.com/videos/play/wwdc2026/8018/
- BGContinuedProcessingTask: https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask
- ShareLink: https://developer.apple.com/documentation/swiftui/sharelink
- PhotosPicker: https://developer.apple.com/documentation/photosui/photospicker
- MKReverseGeocodingRequest: https://developer.apple.com/documentation/mapkit/mkreversegeocodingrequest
- CLGeocoder (deprecated in 26): https://developer.apple.com/documentation/corelocation/clgeocoder
- EKCalendar: https://developer.apple.com/documentation/eventkit/ekcalendar
- EKCalendarType: https://developer.apple.com/documentation/eventkit/ekcalendartype
- removeCalendar(_:commit:): https://developer.apple.com/documentation/eventkit/ekeventstore/removecalendar(_:commit:)
- predicateForEvents (four-year cap): https://developer.apple.com/documentation/eventkit/ekeventstore/predicateforevents(withstart:end:calendars:)
- App Review Guidelines: https://developer.apple.com/app-store/review/guidelines/
- Apple support, Duplicates album: https://support.apple.com/en-gb/HT213450
- Forum, no People API: https://developer.apple.com/forums/thread/722050
- Forum, Hidden album: https://developer.apple.com/forums/thread/709822
- Forum, Shared Library (DTS answer): https://developer.apple.com/forums/thread/766203
- Forum, Shared Album creation (unanswered): https://developer.apple.com/forums/thread/98256
- Forum, deletes go to Recently Deleted: https://developer.apple.com/forums/thread/678736
- Forum, calendar delete error 72: https://developer.apple.com/forums/thread/130170
- Blog, on-device duplicate finder (12,000 photos): https://dev.to/heocoi/i-built-an-on-device-duplicate-photo-finder-for-iphone-and-why-i-avoided-the-cloud-1ndn
- Blog, Vision similarity at 35,000 photos: https://shutterslim.com/blog/2026/01/18/vision-framework-image-similarity
- Blog, Foundation Models image timing: https://dev.classmethod.jp/en/articles/foundation-models-multimodal-image-analysis/
- 9to5Mac, Photos in iOS 27: https://9to5mac.com/2026/06/16/heres-everything-new-for-apple-photos-in-ios-27/
