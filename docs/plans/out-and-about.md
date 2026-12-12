# Out and about: plan

11 December 2026. Plan only; no code yet. Asked for by Michael: travel times, London transport, table bookings and National Trust places, with Apple Maps working out the times and the journey itself handed to Citymapper or Google Maps depending on how you're travelling.

## 1. What is possible, and what isn't

| Service | Open API? | What Inglenook can use |
|---|---|---|
| Apple Maps (MapKit) | Yes, built into iOS | Travel times by car, on foot, by bike and by public transport (`MKDirections`), and places search (`MKLocalSearch`). No key, no new host of Inglenook's own: iOS makes the request |
| Citymapper | No. Self-service APIs and SDKs ended on 23 June 2023; only a partner programme remains | Hand-off links that open a journey in the Citymapper app, or its website if it isn't installed |
| Google Maps | Hand-off links need no key | Hand-off links (`https://www.google.com/maps/dir/?api=1&destination=…&travelmode=…`) |
| TfL Unified API | Yes, free with a registered app key. TfL asks for the credit "Powered by the Transport for London Journey Planner API" | Live line status and disruptions in London |
| OpenTable | Partners only, by application | Later, once Inglenook is on the App Store |
| TheFork | Restaurant-side API only | None |
| Resy, SevenRooms | No public documentation | None |
| National Trust | Open data covers land boundaries only. Their website's places search is undocumented | Apple Maps places search, plus a link to the place's own page. Ask the National Trust before using their feed |

## 2. Leave-by times (MapKit)

- For an event with a location in the next day, Inglenook asks MapKit how long the journey takes, in the way you usually travel, and works out when to leave.
- It shows "Leave by 16:35" on the event row, the Board and the briefing (at the briefing's level: at Counts only, no place).
- A nudge comes 10 minutes before. It's off by default, like every nudge.
- Where you're starting from: your current location while the app is open, or home if you've saved it (a place in the vault, never a calendar's contents).
- Privacy: Apple's Maps service receives the start and end of each journey, as it does when you use Apple Maps. Rule 1 names iCloud, device to device and Private Cloud Compute as Apple's channels, so it needs "Apple Maps, when the user switches on Travel times" added (question 4). It's a new source, **Travel times**, off by default. Each lookup goes in the Sent log as "Apple Maps", with the time and no places.

## 3. Hand-off: the right app for each way of travelling

**Michael's choice:** Apple Maps works out the times; the journey opens in the app that's best for that way of travelling.

| How you're travelling | Opens in, by default | Why |
|---|---|---|
| Public transport, in London | Citymapper | The best London transit app |
| Public transport, elsewhere | Google Maps | Wider coverage outside the cities Citymapper knows |
| Driving | Google Maps | Live traffic |
| Walking and cycling | Apple Maps | Built in, and works on the watch |

- Each row is a setting under Settings, Travel, with Apple Maps, Google Maps and Citymapper as choices. Citymapper is offered for public transport only.
- If the chosen app isn't installed, the link opens its website, or Apple Maps for walking.
- "In London" means the destination is inside Greater London's bounds. That check is plain code in InglenookCore, with tests.
- The hand-off passes only the destination's name and coordinates, and only when you tap. Inglenook sends nothing itself, so it adds no host. The other app's own privacy then applies, and the button says which app it opens.
- Links are built in InglenookCore (`JourneyLink`), so they're tested on Linux:
  - Citymapper: `https://citymapper.com/directions?endcoord=…&endname=…`
  - Google Maps: the `dir` URL with `travelmode` set to `transit`, `driving`, `walking` or `bicycling`
  - Apple Maps: `MKMapItem.openInMaps` with the matching directions mode

## 4. London live status (TfL)

- A new source, **London transport**, off by default, with host `api.tfl.gov.uk` declared.
- For a journey on the Tube, Overground, Elizabeth line, DLR or buses, Inglenook checks the lines on the route and adds a warning: "Victoria line part closed; leave 10 minutes earlier".
- What leaves: line names, and the journey's start and end only if Inglenook asks TfL to plan it. It never sends calendar text or names.
- Whose key: rule 1 lets data leave only through Apple, a provider's API **with the user's key**, or the home network. So the simplest honest route is the same as for brains: you register a free TfL key and paste it in, and it lives in the Keychain. An app-wide key from thisnamespace would need rule 1 changed (question 3).
- The credit line goes in Settings, About.

## 5. Table bookings: Inglenook suggests, you book

1. Inglenook finds options with Apple Maps places search, or with your brain's web search if you're on your own key.
2. It proposes one: "Dishoom Covent Garden, Saturday 19:00, 4 people?"
3. One tap opens the restaurant's own booking page or app, with the date and party size filled in where the page accepts them.
4. Once you've booked, it offers to add the event. That's a normal proposal you confirm.

It never books on its own: that would mean signing in as you on someone else's site, which Inglenook won't do (see the project brief). Later upgrades:
- OpenTable's partner programme, once Inglenook is on the App Store.
- Booking apps adopting Siri AI, so Siri books in their app.

## 6. National Trust places

- "National Trust places near us" uses Apple Maps places search. Each result links to the place's page on nationaltrust.org.uk, or opens in the National Trust app.
- A day out becomes an event proposal with a leave-by time (section 2).
- Before using the National Trust's own places feed for opening times or events, ask them for permission. The address for that is their digital team.
- Their open land data ("Always Open" land, under an open licence) could later power "walks near us".

## 7. Build order

1. `JourneyLink` and the hand-off settings, with a Directions button on events that have a location. No new source: nothing leaves until you tap.
2. Travel times with MapKit: leave-by on rows, the Board and the briefing, and the leave-by nudge.
3. London transport (TfL) warnings.
4. Booking hand-off proposals.
5. National Trust places through Apple Maps.

## 8. Questions for Michael

1. Is "home" worth saving as a starting point, or only your current location?
2. Leave-by margin: a fixed 5 minutes, or a setting?
3. TfL: each user pastes their own free key (fits rule 1 as it stands), or one key for the app registered by thisnamespace (needs rule 1 to allow a public-data service with the app's key, where nothing personal is sent beyond the journey)?
4. Add Apple Maps to rule 1's list of Apple channels?
