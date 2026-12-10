# Bunnsuite
A suite of bunny apps for everyday use, one icon rail on the left: **Bunnweather** (weather from the median of ECMWF, GFS, ICON via Open-Meteo, MET Norway and SMHI), **Bunnplanner** (your calendars, with the forecast for events that have a place, plus a desktop widget), **Bunnclock** (clock, timers, stopwatch), **Bunncommute** (live departures and trips, free sources, no keys) and **PictureSwap** (share a photo with one person; end-to-end encrypted, shown in a desktop widget). Free, no keys. macOS 14+.

## Install
1. Download the `.dmg` from the latest release (Releases, on the right of the GitHub page).
2. Open it and drag Bunnsuite to Applications.
3. The app is not notarized by Apple, so macOS blocks the first launch. Open it once, then go to System Settings > Privacy & Security and click **Open Anyway**. (macOS 14: right-click the app > Open.)

Works on Apple Silicon and Intel.

## Build from source

    ./scripts/bundle.sh && open Bunnsuite.app
    .build/Bunnsuite --selftest   # logic checks
    .build/Bunnsuite --live       # one real fetch, printed
    BUNN_PREVIEW=night-snow .build/Bunnsuite   # force a theme (dawn|day|dusk|night - clear|partlyCloudy|cloudy|rain|snow|fog|storm)

Settings (⌘,) has °C/°F and wind units. The menu bar shows your current location (the selected place if Location is off).

Open-Meteo's free tier is for non-commercial use.

`./scripts/dmg.sh` makes the release DMG.

## Upgrading from Bunnweather or PictureSwap
On first launch Bunnsuite moves the old standalone **Bunnweather** and **PictureSwap** apps to the Trash (nothing is deleted outright), removes their widgets and old settings, and shows a one-line note. Bunnsuite starts fresh: set your places again, and PictureSwap partners enter their code once more.

## Calendars
Bunnplanner reads the calendars in macOS Calendar. To see Google Calendar, add your Google account in System Settings > Internet Accounts and turn on Calendars.

## Uninstall
In Bunnsuite: Settings (⌘,) > **Uninstall Bunnsuite…**. It moves the app and its data to the Trash and quits.

By hand in Finder: quit Bunnsuite, then move these to the Trash (Go > Go to Folder… to reach the Library paths):
- `Bunnsuite.app` (Applications)
- `~/Library/Application Support/Bunnsuite`
- `~/Library/Caches/app.bunnsuite`
- `~/Library/Containers/app.bunnsuite.widget`
- `~/Library/Preferences/app.bunnsuite.plist`

Widgets disappear from the gallery after the app is gone (log out and in if one lingers). Pending timer notifications are cleared by macOS when the app is removed.
