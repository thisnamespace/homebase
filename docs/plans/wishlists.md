# Wishlists and deals: plan

11 December 2026. Plan only; no code yet. Asked for by Michael: keep wishlists for the family, and now and then look for deals on what's on them. Builds on `docs/plans/things-to-do.md` (profiles) and the household-scope idea of keeping lists in Apple's Reminders.

## 1. Where the lists live

**In Apple's Reminders, one list per person: "Wishlist: Sam", "Wishlist: Alex".**
- They sync through iCloud, and a list can be shared with the family the way Reminders lists already are.
- Anyone can add to theirs with Siri ("add the red trainers to my wishlist"), from Reminders, or from Inglenook. A link to the product goes in the reminder's URL field, and size or colour in its notes.
- Inglenook reads them live, like every reminder (rule 6).

**Inglenook's own extras for each item sit in the vault, keyed by the reminder's external identifier:**
- a target price ("tell me under £40");
- the last price seen, the lowest seen, and where;
- when it was last checked.

These are Inglenook's own data, not the reminder's contents. They appear in What Inglenook knows, like everything it learns.

## 2. Keeping gifts a surprise

Wishlists are shared, but gifts mustn't be:
- **Gift ideas** are kept in the vault by default (rule 6 allows it: they're Inglenook's own data), private to whoever makes them, and never shared or synced to that person's devices. A private Reminders list is an option if you want them in Reminders too (question 1).
- **Buying something off someone's wishlist** is never ticked on their shared list, because they'd see it. Inglenook marks it "Got it" in your private gift notes instead, and hides it from your view of their list.
- When family connecting is built, gift ideas and "Got it" marks stay out of the family zone. The tests check that.

## 3. Finding deals

| Route | Covers | Cost | Fits Inglenook? |
|---|---|---|---|
| **Your brain's web search** (own key) | Any UK shop | On Claude, $10 per 1,000 searches plus tokens. 20 items checked weekly is roughly $1 a month | **Yes, recommended.** No new host of Inglenook's own: the provider searches. Only the item's name and your target price go |
| eBay Browse API | eBay listings, new and used | Free developer membership; an app token | Later, optional. Needs the rule 1 decision about app keys |
| Amazon Creators API | Amazon's catalogue and prices | For Amazon Associates. The older PA-API was retired in 2026 | No: it's built for affiliate links |
| Keepa | Amazon price history | From €49 a month, no free tier | No: too costly for a family |
| PriceRunner | 6,400 UK shops | Commercial, by enquiry | Ask, for later |
| Fetching shop pages directly | Any shop | Free | **No**: unknown hosts break rule 2, and many shops' terms forbid it |

How a check works:
1. Inglenook sends the brain the item's name, its link if it has one, and your target price. Never who it's for, never the list's name.
2. The brain returns current prices from UK shops, each with a link.
3. Plain code compares them with the last and lowest prices it saw, and with your target.
4. Only a real drop makes a card: "Lego Botanical set £34.99 at Argos (was £44.99; your target £40)". The card opens the shop's page. **Inglenook never buys**, and buying always needs you.

No affiliate links, ever. Inglenook earns nothing from what you buy, and the public page can say so.

## 4. When checks run

- Inglenook can't open the vault or ask a brain in the background (see roadmap 2.3). So checks run **when you open the app**, at most once a week per item, a few items at a time.
- Once there's a Mac companion (discussed on 11 Dec, not yet planned), a desktop Mac can do the weekly check overnight and send the phone sealed cards.
- **Occasions sharpen it.** Three weeks before a birthday on the calendar, or from mid-November for Christmas, the person's list and your gift ideas for them are checked twice a week, and the briefing can say "2 things on Sam's list are on offer".

## 5. What leaves the phone

| To | What |
|---|---|
| Your brain's provider (and the search engine it uses) | Item names, links and target prices. Nothing about who it's for |
| The shop | Nothing, until you tap a card and open its page |

A new source, **Wishlists**, off by default. Its cloud choices are Nothing, or "Item names and prices". Price checks need the second, on a brain with web search.

## 6. Build order

1. Wishlist and gift-idea lists in Reminders, read and added to from Inglenook, with the gift-secrecy rules and tests.
2. Target prices, and a Deals card made from a manual "check now".
3. Weekly checks when the app opens, and occasion-aware checks with the briefing line.
4. Mac companion overnight checks, once the companion exists.
5. Optional: eBay, then PriceRunner if they'll give access.

## 7. Questions for Michael

1. Gift ideas: in the vault (the default; this phone, and your other devices once the Mac companion or family channel syncs them, sealed), or also in a private Reminders list?
2. Is "Item names and prices" all right to send to your brain's provider for price checks?
3. How often: weekly, plus twice a week before occasions?
