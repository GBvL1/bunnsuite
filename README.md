# Bunnsuite
A suite of bunny apps for everyday use. The first one is **Bunnweather**: weather from the middle value (median) of ECMWF, GFS, ICON (via Open-Meteo), MET Norway and SMHI. Free, no keys. macOS 14+.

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
