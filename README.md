<div align="center">

<img src="docs/readme/icon.png" width="132" alt="Bunnsuite, a bunny in a tuxedo">

# Bunnsuite

**Eleven little bunny apps for your Mac, in one window.**<br>
Weather, plans, timers, departures, photos, moon, countdowns, a shopping list, and a bunny who lives on your desktop.

[![Latest release](https://img.shields.io/github/v/release/GBvL1/bunnsuite?label=release&color=C9A961&labelColor=1F2D52)](https://github.com/GBvL1/bunnsuite/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-C9A961?labelColor=1F2D52)
![Apple Silicon and Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-C9A961?labelColor=1F2D52)
![Free, no keys](https://img.shields.io/badge/free-no%20keys-C9A961?labelColor=1F2D52)

[**Download for Mac**](https://github.com/GBvL1/bunnsuite/releases/latest) · [Privacy](https://gbvl1.github.io/bunnsuite/privacy.html) · [Plugin SDK](docs/sdk.md)

</div>

<br>

<table>
<tr>
<td width="50%"><img src="docs/readme/shots/basket.jpg" alt="Bunnbasket: a shared shopping list with a bunny holding a basket"></td>
<td width="50%"><img src="docs/readme/shots/pet.jpg" alt="Bunnpet: choose a breed for the bunny that lives on your desktop"></td>
</tr>
<tr>
<td width="50%"><img src="docs/readme/shots/count.jpg" alt="Bunncount: countdowns to holidays, birthdays and trips"></td>
<td width="50%"><img src="docs/readme/shots/awake.jpg" alt="Bunnawake: a coffee bunny that keeps your Mac awake"></td>
</tr>
</table>

## The bunnies

One icon rail on the left, one app per bunny. Each has its own look, and all of them use the same buttons, springs and glass cards, so the suite feels like one thing.

**Comes with Bunnsuite**

<table>
<tr>
<td align="center" width="33%"><img src="docs/readme/logos/weather.png" width="72" alt=""><br><b>Bunnweather</b><br><sub>The forecast from five sources, with a bunny that dresses for it.</sub></td>
<td align="center" width="33%"><img src="docs/readme/logos/planner.png" width="72" alt=""><br><b>Bunnplanner</b><br><sub>Your day and next event, with the weather where it happens.</sub></td>
<td align="center" width="33%"><img src="docs/readme/logos/clock.png" width="72" alt=""><br><b>Bunnclock</b><br><sub>Timers, alarms, focus rounds and world clocks.</sub></td>
</tr>
</table>

**From the store** (Bunnsuite's own app store, free, updated in the background)

<table>
<tr>
<td align="center" width="25%"><img src="docs/readme/logos/commute.png" width="72" alt=""><br><b>Bunntravel</b><br><sub>Departures and trips, and when to leave.</sub></td>
<td align="center" width="25%"><img src="docs/readme/logos/pictureSwap.png" width="72" alt=""><br><b>Bunnshare</b><br><sub>One private photo a day, with someone you love.</sub></td>
<td align="center" width="25%"><img src="docs/readme/logos/basket.png" width="72" alt=""><br><b>Bunnbasket</b><br><sub>Groceries and errands, shared.</sub></td>
<td align="center" width="25%"><img src="docs/readme/logos/count.png" width="72" alt=""><br><b>Bunncount</b><br><sub>Days until the things you look forward to.</sub></td>
</tr>
<tr>
<td align="center"><img src="docs/readme/logos/sky.png" width="72" alt=""><br><b>Bunnsky</b><br><sub>The moon, golden hour and what is up tonight.</sub></td>
<td align="center"><img src="docs/readme/logos/awake.png" width="72" alt=""><br><b>Bunnawake</b><br><sub>A coffee bunny that keeps your Mac awake.</sub></td>
<td align="center"><img src="docs/readme/logos/fall.png" width="72" alt=""><br><b>Bunnfall</b><br><sub>Snow, leaves and blossom over your desktop.</sub></td>
<td align="center"><img src="docs/readme/logos/pet.png" width="72" alt=""><br><b>Bunnpet</b><br><sub>A little bunny who lives on your desktop.</sub></td>
</tr>
</table>

## Made to be light and kind

- **One menu bar bunny** for the whole suite, with a row per app only when it helps.
- **Desktop widgets** for the weather, plans, photos, countdowns, sky and the basket.
- **Easy on your Mac.** No idle timers, views load when you open them, work stops when the window is hidden.
- **Free, with no keys.** Open data and no tracking. Nothing is sent to us unless you sign in.
- **Optional account.** Sign in and your places, timers and settings follow you to your other Macs. Without it, everything stays on your Mac.
- **One partner for everything.** Pick who you share with once, in Settings > Partner. Bunnshare photos and the Bunnbasket list are end-to-end encrypted between the two of you.
- **Open to plugins.** Every app is a plugin built on the [Bunnsuite SDK](docs/sdk.md).

## Install

1. Download the `.dmg` from the [latest release](https://github.com/GBvL1/bunnsuite/releases/latest).
2. Open it and drag Bunnsuite to Applications.
3. Bunnsuite is not notarized by Apple, so macOS blocks the first launch. Open it once, go to System Settings > Privacy & Security and click **Open Anyway**. (macOS 14: right-click the app > Open.)

After that Bunnsuite updates itself. macOS asks for Calendar, Location and Contacts access again after an update, because the app is signed ad hoc. That is expected.

Calendar events come from macOS Calendar. To see Google Calendar, add your Google account in System Settings > Internet Accounts and turn on Calendars.

## Build from source

```sh
./scripts/bundle.sh && open Bunnsuite.app
scripts/check.sh              # build and self-test
.build/Bunnsuite --selftest   # logic checks only
```

Plain `swiftc`, no Package.swift. Start with [docs/map.md](docs/map.md), which says where everything lives. Release history is in [docs/history.md](docs/history.md) and the plugin API in [docs/sdk.md](docs/sdk.md).

## Uninstall

In Bunnsuite: Settings (⌘,) > **Uninstall Bunnsuite…**. It moves the app and its data to the Trash and quits.

By hand: quit Bunnsuite, then move these to the Trash (Go > Go to Folder… reaches the Library paths):

- `Bunnsuite.app` (Applications)
- `~/Library/Application Support/Bunnsuite`
- `~/Library/Caches/app.bunnsuite`
- `~/Library/Containers/app.bunnsuite.widget`
- `~/Library/Preferences/app.bunnsuite*.plist`

Widgets leave the gallery once the app is gone (log out and in if one lingers).

<br>

<div align="center">
<sub>Forecasts from Open-Meteo (free tier, non-commercial), MET Norway and SMHI. Aurora guide from NOAA. Departures from open transit feeds.<br>
Made with carrots.</sub>
</div>
