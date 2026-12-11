# Things to do, and family profiles: plan

11 December 2026. Plan only; no code yet. Asked for by Michael: look for things to do, and give each family member a profile so the brain can suggest things that suit them. Builds on `docs/plans/out-and-about.md` (travel times, hand-off, bookings) and `docs/plans/family.md` (members and the sealed iCloud channel).

## 1. Profiles

One profile per family member, kept in the vault. It's Inglenook's own data, not calendar contents, so rule 6 allows it.

| Field | Example (invented) | Notes |
|---|---|---|
| Name and colour | Sam, green | Already in `FamilyMember`; a profile links to it, and to the person tags on calendars |
| Adult or child, and age | Child, 9 | Birth month and year only, never the full date. Age is worked out from it |
| Likes | dinosaurs, climbing, trains | Short tags, picked from a list or typed |
| Dislikes | loud places, long walks | Tags |
| Food | vegetarian, nut allergy | Tags. Allergies always reach the brain at "Ages and interests", because a suggestion that ignores one is worse than none |
| Access | buggy, step-free | Tags |
| Memberships | National Trust, Merlin pass | So suggestions favour places that are already paid for |
| Notes | "Gets tired after 2 hours" | Free text, 200 characters |

Family-wide settings: a home area (a town or postcode district, not an address), how far you'll travel for a day out, and a budget level (free, low, any).

- **Who edits a profile.** You make and edit everyone's to start with. Once family connecting is built, each adult edits their own on their own phone, and it's shared through the family zone, sealed as that plan describes. Children's profiles are kept by a parent.
- **How a profile grows.** Inglenook learns, on the phone, under the switch rule 6 gives each source (Off, Ask me, or Learn and show me). It starts at Ask me.
  - At **Ask me**, after a day out it asks "How was the Natural History Museum?", with a thumbs up or down for each person who went. A thumbs up leads to a proposal, such as "Add 'museums' to Sam's likes?", which you confirm.
  - At **Learn and show me**, it also notices patterns in the calendar, such as three climbing sessions in a month, and adds "climbing" itself. It then tells you, with Undo.
  - Everything learned appears in Settings, What Inglenook knows, with where it came from ("from Sam's calendar, Nov 2026"). Only the fact is kept, never the event.

## 2. What a brain may see of profiles

A new source, **Profiles**, starts at Nothing like every source. Its cloud choices:

| Level | What a cloud brain gets | Example |
|---|---|---|
| Nothing | Nothing. Suggestions use plain code and Apple's on-device model only | |
| Ages and interests, no names | Each person as a label, an age, likes, dislikes, food and access tags; memberships; home area; budget | "Adult A; Child B, 9: dinosaurs, climbing; avoid loud places; vegetarian, nut allergy; National Trust members; near Guildford; low budget" |
| Everything (your own key only) | Also names and notes | "Sam, 9: …; gets tired after 2 hours" |

- "Ages and interests" is the standard limit; "Everything" is the own-key limit, using the two ceilings from #51.
- Labels map back to names on the phone, so answers still say "Sam would like the climbing wall" on screen, while the brain only saw "Child B".
- Apple's on-device brain sees everything, because it never leaves the phone.

## 3. Finding things to do

1. **The frame, in plain code.** Who's free and when, from the family's calendars (the "find a time" gap). Then the weather for that window, how far you'll travel, and the budget.
2. **Candidates:**
   - **Apple Maps places** (`MKLocalSearch`): museums, parks, zoos, aquariums, farms, soft play, climbing, National Trust places. No key, and no host of Inglenook's own.
   - **Events:** the Ticketmaster Discovery API. It covers family shows, theatre, sport and music, with a free key (5,000 calls a day). Skiddle's API is for non-commercial use only without written approval, so it's left out for now.
   - **Web search** by your brain, on your own key. For "what's on near us this weekend", this catches local fairs and school-holiday events that no API lists. On Claude it costs $10 per 1,000 searches on top of tokens, so a few pence a week.
3. **Matching.** Plain code scores each candidate against everyone's likes, dislikes, ages, access needs and the weather, and drops anything that clashes with an allergy or access need. The brain then picks three and says why, person by person. Apple's on-device model can do the choosing too, from the scored list.
4. **Proposals.** Each suggestion is a card: "Saturday 10:00 to 15:00, the Natural History Museum: dinosaurs for Sam, café for the grown-ups". From it you can:
   - add the event;
   - see a leave-by time;
   - open directions in the app chosen for that way of travelling;
   - open the booking or ticket page;
   - and later, invite the family.

You start it from Ask ("What shall we do Saturday?"), or a skill can do it weekly ("Weekend ideas, Thursday 18:00"). The skill is off by default, like every skill.

## 4. What leaves the phone

| To | What | When |
|---|---|---|
| Apple Maps | The search area and categories | Each search, once Things to do is switched on |
| Apple Weather (WeatherKit) | The home area | Each search. iOS makes the request under the app's WeatherKit entitlement; up to 500,000 calls a month are included with the Developer Program |
| Ticketmaster | The area, dates and categories. Never names or profiles | Each search, if Events is on |
| Your brain | The frame, the candidates, and profiles at the level you chose | Each request |

Each of these is a new source, off by default, with its hosts declared and every send in the Sent log.

## 5. Build order

1. Profiles in the vault, with Settings screens and the Profiles source with its cloud levels. Tests for the labels and for the allergy rule.
2. "Find a time" across the family's calendars.
3. Apple Maps candidates with plain-code scoring, and suggestions from Apple's on-device model. Nothing new leaves the phone except through Apple.
4. Weather.
5. Brains: a profile brief at your chosen level, plus web search on your own key.
6. Ticketmaster events.
7. "How was it?" and profile proposals.
8. The Weekend ideas skill.

## 6. Questions for Michael

1. Should names ever reach a cloud brain, even on your own key? The plan allows it at "Everything" only.
2. Should allergies always go with "Ages and interests"? The plan says yes, for safety.
3. Rule 1, decided once for all the plans:
   - Add Apple Maps and Apple Weather to its list of Apple channels.
   - Ticketmaster (like TfL) needs a key for the app, not each user's own. Allow public-data services on the app's key, sending nothing personal beyond an area and dates? Or ask each user for their own free key?
4. Learning from calendars for profiles starts at Ask me. Is that the right default, or should it start at Learn and show me?
