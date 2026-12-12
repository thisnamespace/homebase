# First run on an iPhone

Written for an iPhone 17 Pro on iOS 27 and a Mac with Xcode 27.

Inglenook first ran on a real phone on 8 Dec 2026, an iPhone 17 Pro. Checks 1, 2 and 4 below passed there. The other 10 have not been reported yet, which is not the same as failing. CI builds the app with Xcode 27 and runs its tests on an iPhone 17 Pro simulator. A simulator has no Face ID sensor, no Apple Intelligence model and no home screen widget to add by hand, so this page lists what only a real phone can show.

## What you need

- A Mac on macOS Tahoe 26.6 or later, with Xcode 27 from the App Store. Open Xcode once so it finishes installing.
- The iPhone, on iOS 27, and a cable for the first connection.
- An Apple Account added in Xcode under Settings, Accounts. A free account works. A paid Apple Developer Program membership adds TestFlight and removes the 7-day limit below.

## Build and install

1. Clone the repository and run `scripts/setup-mac.sh`. Xcode opens the project.
2. Select the Inglenook project in the sidebar. For the targets `Inglenook` and `InglenookWidget`, open Signing & Capabilities and pick your team.
3. Run `scripts/setup-mac.sh` again. It saves the team to `Config/Local.xcconfig` so later runs keep it.
4. Plug in the iPhone and tap Trust on the phone.
5. On the phone, switch on Developer Mode under Settings, Privacy & Security. The phone restarts. The switch only appears after the phone has been connected to Xcode.
6. In Xcode's toolbar, choose the `Inglenook` scheme and your iPhone, then press Run.
7. With a free account, the first launch is blocked. On the phone, open Settings, General, VPN & Device Management, tap your Apple Account and trust it. Run again.

## What to check

Tick these off in order. Each one names what you should see.

| # | Do this | You should see | Tried on a real phone? |
| --- | --- | --- | --- |
| 1 | Open Inglenook | The lock screen, then a Face ID prompt, then Today | Yes, 8 Dec 2026 |
| 2 | Leave the app and come back | The lock screen again | Yes, 8 Dec 2026 |
| 3 | Settings, scroll to the bottom | "Inglenook may not contact any server right now." | Simulator only |
| 4 | Settings, Calendars, set to Read only | iOS asks for full calendar access. Today then lists the next 7 days, Google calendars included | Yes, 8 Dec 2026 |
| 5 | Set Calendars to Read and write, tap the plus on Today, add an event | The event appears in Apple's Calendar app | Not reported |
| 6 | Settings, Brain, On this device (Apple) | "Apple's model on this device. Free, and nothing leaves the device." | Not reported |
| 7 | Turn on Aeroplane Mode, then ask "What's on this week?" | An answer. With no connection, it can only have come from the phone | Not reported |
| 8 | Settings, Briefing, set Show to Counts only | Under "Today's briefing", lines with numbers and no names | Not reported |
| 9 | Add the Inglenook widget to the home screen | The same counts. Lock the phone: no titles or names anywhere | Not reported |
| 10 | Say "What's on today in Inglenook" to Siri | The briefing, spoken, at the level you chose | Not reported |
| 11 | Say "Add a family event in Inglenook" | Siri asks "What's the event?" | Not reported |
| 12 | Switch the phone between light and dark | Every screen follows | Not reported |
| 13 | Set text size to the largest in Settings, Display & Brightness | No text cut off on Today, the form or Settings | Simulator audit only |
| 14 | Say "Wake up Nook" to Siri | Inglenook opens, asks for Face ID, then listens | Not reported |

Step 6 can show two other messages on an iPhone 17 Pro. If it says Apple Intelligence is switched off, turn it on in the Settings app under Apple Intelligence & Siri. If it says the model isn't ready, iOS is still downloading it: leave the phone on Wi-Fi and try later.

The least certain are 9, 10 and 11. The widget reads the calendar under the app's permission, the app and widget share one small settings file through an app group, and Siri has to ask a follow-up question. None of those can be proved without a signed build on a phone, and none has been reported yet.

## If something fails

Note the step number, what you saw, and any message. In Xcode, the console at the bottom shows the app's log while it runs from the Run button. Open an issue with those three things.

## Limits of a free account

- The app stops opening 7 days after you install it. Press Run in Xcode again to renew it. Don't delete the app from the phone first: deleting it removes Inglenook's settings.
- No TestFlight, so other family phones have to be plugged into the Mac too.
- If you later move to a paid membership, the team changes. Expect to set Inglenook up again on the phone after that.
