# New app ideas

Built so far (2026-12-15): Bunnawake, Bunncount, Bunnsky, Bunnpet, Bunnbasket (sharing needs the pictureswap relay redeployed).

Five candidate apps, picked 2026-12-15. Weather-only ideas live in `docs/feature-ideas.md`. Each app needs both looks (rail `symbol`, bunny `mascot` in `SuiteModule.mascot` and `scripts/store/<id>.json`), uses house controls, and adds a menu bar row only where noted. Paths checked against the code on 2026-12-15.

Existing mascot props (`BunnyAccessory`, `Sources/SDK/Bunnies/BunnyShape.swift`): umbrella, scarf, boater, sunglasses, earmuffs, beanie, mittens, rainHat, boots, snowball, cocoa, iceCream, lantern, kite, nightcap, tuxedo, santaHat, candleCrown, partyHat, wreath, calendar, alarmClock, ticket, loveLetter. Breeds: white, fawn, dutch, lop, grey, brown, blackTan. **New props needed** are marked below (adding one is a small SDK change).

## Suggested order
Bunnawake (smallest) → Bunncount → Bunnsky → Bunnpet → Bunnbasket (needs a sync design).

## Bunnawake: keep the Mac awake
- **Look:** symbol `cup.and.saucer.fill`, brown bunny with a new `coffee` prop (or reuse `cocoa`). Subtitle: "A coffee bunny that keeps your Mac awake."
- **MVP:** one big toggle; 30 min / 1 h / 3 h / until I turn it off; "until this app quits" (watch the app's termination notification); optional "only on power". Bunny drinks coffee while on, naps in a `nightcap` when off.
- **Menu bar:** one row in the suite pop-up (toggle plus time left). No second item.
- **Reuses:** `Bunn.timers` for the countdown display only; the hold itself is an `IOPMAssertion` (nothing in the repo uses one yet).
- **Efficiency:** no polling; one assertion plus one scheduled end time; release the assertion on quit.
- **Later:** schedule ("weekdays 9 to 17"), keep display on vs only the system.
- **Risks:** assertion must be released if the app crashes (the OS does this on process exit); never keep a laptop awake on battery below a threshold without telling the user.

## Bunncount: countdowns
- **Look:** symbol `hourglass`, dutch bunny with `partyHat`. Subtitle: "Days until the things you look forward to."
- **MVP:** list of countdowns (title, date, emoji); add from birthdays, holidays or custom; bunny gets more excited as the day nears (pose changes at 30 / 7 / 1 / 0 days); desktop widget for the next one; `bunnsuite://count` link.
- **Menu bar:** one row only for the next countdown inside 7 days.
- **Reuses:** holiday dates idea from `FallAuto` (`Sources/Fall/FallData.swift`); Bunntravel saved trips through `Bunn.host` and cross-app links; widget plumbing as in Weather's `WidgetWriter`; sync through `Sources/Suite/Sync` (one key per app).
- **Efficiency:** schedule a local notification per countdown; one midnight refresh via the system day-changed notification, not a timer.
- **Later:** import from Apple Calendar (`Bunn.calendar`) or a trip's dates.
- **Risks:** birthdays from Contacts need the Contacts framework (not used anywhere yet) and a new permission prompt; ad-hoc signing means it asks again after each hand install (say so in release notes). MVP can skip Contacts.

## Bunnsky: moon and stars (built, `Sources/Sky/`)
Shipped with the nightcap bunny (no new prop), meteor showers, NOAA aurora guide (cached 3 h), a "look up tonight" notification and a desktop widget. The stargazing call is a simple rule on Bunnweather's night symbol and the moon's brightness, not a calibrated forecast.

- **Look:** symbol `moon.stars.fill`, blackTan bunny with `nightcap` and a new `telescope` prop. Subtitle: "The moon, the golden hour and what's up tonight."
- **MVP:** moon phase and illumination, days to full moon, sunrise and sunset, golden and blue hour, "good night for stargazing" from cloud cover; sky drawn with the existing night stars.
- **Reuses:** `Moon` (phase, illumination, name, `daysToFull`) and `Sun.times` in `Sources/SDK/Sun.swift`; `TimeOfDay` and `Palette` in `Sources/SDK/Theme.swift`; `Sky` in `Sources/Weather/Views/Sky.swift`; places and cloud forecasts through `Bunn.places`. Golden/blue hour is new maths on top of `Sun`.
- **Efficiency:** the moon and sun are computed locally, no network; reuse Weather's cached forecast for clouds.
- **Later:** meteor shower calendar (static list), aurora chance from NOAA Kp (cached, high latitudes only), a nightly "look up" notification on clear nights.
- **Risks:** `Sky` lives in the Weather module and core code must not reference an app's types, so share it by moving the star drawing into the SDK or going through `Bunn.host`. NOAA terms and endpoints not checked.

## Bunnpet: a bunny on the desktop
- **Look:** symbol `pawprint.fill`, lop bunny; wears today's weather outfit. Subtitle: "A little bunny who lives on your desktop."
- **MVP:** bunny hops along the top of the Dock and sits on window tops, naps when you are idle (`nightcap`), nibbles a carrot when you drag one in or click it, goes behind windows when asked; on/off and "only on this display".
- **Reuses:** window tops via `FallPiles.windows()` (CGWindowList, `Sources/Fall/FallPiles.swift`); Dock top via `NSScreen.visibleFrame` and `ParticleCanvas.floor`; the click-through overlay window and `level(behind:)` in `Sources/Fall/FallOverlay.swift`; the existing desktop bunny and `ClickSpot` click panel in `Sources/Fall/FallBunny.swift`; weather outfit through `Bunn.host`.
- **Efficiency:** the main risk. Animate only while awake and visible; stop completely on idle, screen lock, full-screen apps and low power mode; window list refreshed on notifications, not a fast timer.
- **Later:** friends (a second bunny when a Bunnshare partner is paired), reacts to timers finishing in Bunnclock.
- **Risks:** overlaps Bunnfall's overlay and desktop bunny: decide whether to extract a shared overlay into the SDK (SDK change, `scripts/check.sh full`) or keep two overlays. Screen Recording permission is not needed for window frames, only for titles.

## Bunnbasket: a shared list
- **Look:** symbol `basket.fill`, fawn bunny with a new `basket` prop. Subtitle: "Groceries and errands, shared with the one you shop with."
- **MVP:** one shared list per pair (groceries first, any title); add, tick, clear done; items synced both ways; the bunny's basket fills as items are ticked; notification when your partner adds or ticks something (once, batched).
- **Reuses:** pairing code, roles and encryption from `Pairing` in `Sources/Shared/PictureSwapCore.swift` (note: there is no `Pairing.swift`); sealed upload pattern in `Sources/Shared/ShareUpload.swift`; inbox with unread state and hourly background refresh in `Sources/PictureSwap/ShareInbox.swift`.
- **Open design question:** Bunnshare's server is a separate edge function ("pictureswap") that stores one photo slot per side, which suits a photo a day but not a list that both sides edit. Options: (a) extend that function with a small encrypted list document per room, last-writer-wins per item; (b) use the account sync (`records` table, Realtime already on) so it needs sign-in but gets push for free. Pick (b) if both people have accounts, (a) if not. Needs a merge rule for offline edits (per-item timestamps, tombstones for deletes).
- **Efficiency:** no polling; push via Realtime if (b), otherwise reuse the 5-minute-throttled fetch.
- **Later:** several lists, recurring items, shop mode with big tick targets.
- **Risks:** data on a server again, so the privacy page needs a line; encrypt item text as Bunnshare does.

## Done when (per app, if we build it)
Module registered, both looks, store json, `scripts/check.sh` passes, `scripts/bundle.sh` run and app reopened. Release only when the user says so.
