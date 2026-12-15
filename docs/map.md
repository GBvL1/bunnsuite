# Bunnsuite map

Read this first. It says where things live and how to do the usual jobs. Rules are in `CLAUDE.md`; release history is in `docs/history.md`; the plugin API is in `docs/sdk.md`; ideas for new apps are in `docs/ideas.md`.

## Layers
| Layer | Where | Built as | Notes |
|---|---|---|---|
| **BunnSDK** | `Sources/SDK/**` + 4 files in `Sources/Shared/` (`TravelFeed`, `WidgetFeed`, `PictureSwapCore`, `ShareUpload`) | `libBunnSDK.dylib`, library evolution | The only thing plugins import. May only grow within a major (`scripts/abi-guard.sh`). |
| **Core (BunnKit)** | `Sources/Suite/**` (and everything not in a plugin dir) | `libBunnKit.dylib` + thin exe `scripts/main.swift` | Never references plugin types: go through `ModuleRegistry` and `Bunn.host`. |
| **Plugins** (all apps) | `Sources/Weather`, `Planner`, `Clock` (standard, bundled) and `Commute`, `PictureSwap`, `Fall` (downloadable) | one `module.dylib` each via `scripts/apps.sh` | Entry: `@_cdecl("bunnModule")` returning a `SuiteModule`. Listed in `scripts/store/<id>.json` (version, title, `standard`). |
| **Widget** | `Widget/*.swift` + `Sources/Shared/*.swift` + `Sources/Clock/ClockFeed.swift` | `BunnsuiteWidget.appex` | Reads what apps write to `~/Library/Application Support/Bunnsuite`. |

## Files worth knowing
**Core (`Sources/Suite/`)**
- `App.swift`: `@main`, window, menu bar item, startup order (host, notifications, sync, Sparkle, module load).
- `SuiteApp.swift`: the rail, selected app, `bunnsuite://` URL routing (`open(_:)`), overlays (store, settings).
- `Modules.swift`: `ModuleRegistry` (installed, standard, loaded), `ModuleLoader`. `CoreHost.swift`: the `SuiteHost` implementation apps call through `Bunn.host`.
- `Store.swift` / `StoreView.swift`: catalog, signed installs, updates, auto-update, App Store page ("On your other Mac" row).
- `Sync/SyncClient.swift`: Supabase REST, session in Keychain, live sync test (`SyncTests.live`). `Sync/SyncEngine.swift`: push, pull, realtime, tombstones, installed-app rows.
- `MenuBar.swift`, `NoteRouter.swift` (the one notification delegate), `Updater.swift` (Sparkle), `SettingsPage.swift` (Account card too), `Cleanup.swift` (upgrade and uninstall), `SelfTest.swift` (`--selftest`), `Preview.swift` (snapshots, icon).

**SDK (`Sources/SDK/`)**: `Bunn.swift` (`Bunn.host`, `SuiteHost`, service protocols, `defaults(for:)`, `sdkVersion`), `SuiteModule.swift` (the protocol and its hooks), `Units.swift`, `Theme.swift`/`Style.swift`/`BunnyControls.swift` (shared look), `Bunnies/` (the bunny).

**Apps** (each has `XModule.swift` = the `SuiteModule`, `XRoot.swift` = main view, `XData.swift` = its settings domain and `local` keys, plus a model/store):
- Weather: `WeatherModule.swift` (places and forecast service), `PlacesStore.swift`, `WeatherService.swift`, `Aggregator.swift`, `Providers/`, `Views/MainView.swift` (dashboard card order), `Views/Cards/`, `Advice.swift` (outfits), `Nudge.swift` (notifications).
- Planner: `CalendarStore.swift` (EventKit, event coordinates), `PlannerRoot.swift` (event card, "Plan the trip"), `GoogleCalendar.swift` (dormant).
- Clock: `ClockModel.swift` (timers, alarms, `bunnsuite://clock/...`), `ClockViews.swift`, `ClockFeed.swift` (widget).
- Commute: `CommuteModel.swift` (stops, trips, `TripRequest`), `CommuteProviders.swift` (transit APIs), `CommuteRoot.swift` (board, plan sheet), `CommuteTests.swift`.
- Fall (Bunnfall): the particle engine now lives in the SDK (`Sources/SDK/Particles.swift`, `ParticleView`/`ParticleCanvas`; Bunnweather's `Sky` uses it too); `FallBunny.swift` (desktop snow bunny + click spot + carrot hop), `FallFeed.swift` + `Widget/FallWidget.swift` (widget, Control Center), `FallRoot.swift` (presets, tiles, Advanced), `FallOverlay.swift` (`FallController`: one click-through window per display, Auto weather/season), `FallPiles.swift` (1 Hz window-bounds poll, piles on window tops and above the Dock), `FallData.swift` (settings, kinds, `FallAuto`). Gotcha: on macOS `emissionLongitude` 0 points down; the overlay is visible in screenshots on purpose. Tested via `BUNN_PLUGINS=<dir with an unpacked .build/stage-fall> .build/Bunnsuite --selftest` (check.sh does not load downloadable apps).
- Awake (Bunnawake): `AwakeModule.swift` (IOKit power assertion, no timers). Count (Bunncount): `CountFeed.swift` (date maths, shared with `Widget/CountWidget.swift`), `CountModule.swift` (own + Contacts + dated Bunntravel trips via `dated-trips.json`). Sky (Bunnsky): `SkyData.swift` (pure, tested), `SkyModule.swift` (place from `Bunn.places`, NOAA Kp cache, notifications), `SkyFeed.swift` + `Widget/SkyWidget.swift`. Basket (Bunnbasket): `BasketData.swift` (item merge, per-item last-writer-wins + tombstones, tested), `BasketSync.swift` (sealed list blob on the Bunnshare relay, `who=list`, uses `Pairing`), `BasketModule.swift` (model, notification, feed), `BasketFeed.swift` + `Widget/BasketWidget.swift`. Pet (Bunnpet): `PetData.swift` (pure planner of hops between the Dock top and window tops, tested), `PetOverlay.swift` (`PetController`: one click-through window, Core Animation keyframe hops, 3 s window check only while perched, global mouse monitor only while napping, a click-spot panel for pats), `PetRoot.swift`.
- PictureSwap (Bunnshare): `PictureSwapModel.swift`, `ShareInbox.swift`; crypto in `Sources/Shared/PictureSwapCore.swift`; relay function in `Sources/PictureSwap/server/`.

**Scripts**
- `bundle.sh`: incremental build of everything, writes `Bunnsuite.app` and `.build/`. `BUNN_CLEAN=1` ignores the stamps.
- `check.sh` (quick) / `check.sh full` (before a release). `abi-guard.sh` runs inside the build. `abi-check.sh` is the slow proof that old plugins still load.
- `dmg.sh`, `apps.sh` (called by bundle.sh), `publish-apps.sh`, `appcast.sh`, `release.sh`, `verify-live.sh`: release only, never without the user's go-ahead.

## How to
- **Build and run:** `scripts/bundle.sh`, quit and reopen `Bunnsuite.app`. Preview one tab: `BUNN_APP=clock BUNN_SNAPSHOT=out.png .build/Bunnsuite`. Preview the store logos: `.build/Bunnsuite --bunnies out.png` (from the repo root) draws them all at the top of the bunny sheet.
- **Quick check:** `scripts/check.sh`.
- **Add an SDK hook:** add it to the protocol and give it a default in the extension (same file, `Bunn.swift`), bump the minor of `sdkVersion`, `sh scripts/abi-guard.sh --update`, document it in `docs/sdk.md`, bump the versions of the apps that use it in `scripts/store/*.json`.
- **Add an app:** a `Sources/<Dir>/` folder with a `SuiteModule` and `@_cdecl("bunnModule")`, plus `scripts/store/<id>.json`. It needs a `symbol` (rail) and a `mascot` (a `mascot` property on the module and the same `mascot` in its store json).
- **Synced vs local data:** an app's settings live in `Bunn.defaults(for: "<app>")`. Everything is synced except the keys in the module's `localKeys` (current location, caches, device-specific things). React to synced changes in `dataChanged(_:)`.
- **Cross-app link:** register `handle(url:)` in the target module; open it with `NSWorkspace.shared.open(URL("bunnsuite://<app>/..."))`. Never import another app's types; use `Bunn.host`, `Bunn.places`, `Bunn.timers`, `Bunn.calendar`.
- **Test sync live:** create two throwaway users with SQL on the Supabase project (`gwwuwdssxsjbmpdhggfd`), run `BUNN_SYNC_TEST=1 BUNN_SYNC_A=<email> BUNN_SYNC_B=<email> BUNN_SYNC_PW=<pw> .build/Bunnsuite --selftest`, delete the users. Two-instance test: run `Bunnsuite.app/Contents/MacOS/Bunnsuite` twice with `BUNN_PREFS=ta|tb BUNN_SYNC_ALWAYS=1 BUNN_SYNC_AUTOLOGIN=email:pw` and stop them by PID.

## Environment variables (dev and tests)
`BUNN_PREFS=<name>` own data domains and Keychain account per instance · `BUNN_APPS_DIR` where downloaded apps go · `BUNN_CATALOG` catalog folder or URL · `BUNN_STANDARD_DIR` where standard apps are read · `BUNN_PLUGINS` extra plugins for the self-test · `BUNN_SYNC_ALWAYS` keep the socket open · `BUNN_SYNC_AUTOLOGIN=email:pw` · `BUNN_SYNC_TEST=1` (+ `BUNN_SYNC_A/B/PW`) live sync test · `BUNN_SUPABASE_URL` · `BUNN_APP`, `BUNN_SNAPSHOT`, `BUNN_DAY` previews · `BUNN_CLEAN=1` full rebuild.

## Gotchas
- Never overwrite a signed dylib in place (`cp` over it): the kernel then kills the process that loads it. `rm` it first, then copy.
- Never stop processes by name (`pkill Bunnsuite`): that can kill the user's own running app. Stop by PID.
- The zsh in the Bash tool does not split `$VAR` into words, so `env $E cmd` fails. Use `bash` for scripts that rely on it.
- The bare `.build/Bunnsuite` has no bundle id, so sync stays off and its data domains are `app.bunnsuite.dev.*`. Sync tests need `Bunnsuite.app/Contents/MacOS/Bunnsuite`.
- A stale Keychain session blocks `BUNN_SYNC_AUTOLOGIN` (it only logs in when there is no session); run the instance once to clear it.
- `defaults write` from outside does not trigger a sync push (no change notification). Realtime and pull do work.
- Old cores must keep working: bump an app's version in `scripts/store/*.json` whenever the SDK minor changes, or the catalog entry of the old SDK is replaced.
- Run an old release's binary from a copy outside its `.app`, with `BUNN_STANDARD_DIR` set to its `Contents/Resources/Apps`, or the "tampered download is refused" test fails falsely.
- GitHub Pages takes about a minute to serve a new appcast or catalog.
- `scripts/apps.key` is the store and Sparkle signing key: never print it, never commit it (it is gitignored).
