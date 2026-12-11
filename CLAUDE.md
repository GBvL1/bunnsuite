# Bunnsuite: working notes

Bunnsuite is a suite of bunny-themed everyday Mac apps in one app. Bunnweather (the weather part) is the first; the source folder is still `Sources/Bunnweather/`.

- **After code changes, rebuild the local app by default**: run `scripts/bundle.sh` (builds `Bunnsuite.app` in the project folder, about a minute, few tokens), then quit and reopen it so the user sees the changes. Skip it only for changes that don't touch the app (docs, server, tests).
- **Do not make a release**: no `scripts/dmg.sh`, no DMG, no GitHub release, no `VERSION` bump until the user asks.
- **One menu bar item for the whole suite** (`MenuBarExtra` in `Sources/Bunnweather/App.swift`), shared by every app. An app adds a row to its pop-up (or a mark on its label) only when that clearly helps the user; never add a second menu bar item. Currently: weather in the label, a Bunnshare peek row and unread dot.
- Widgets open their tab on click through the `bunnsuite://<app>` link scheme (`SuiteApp.from(url:)`, `.onOpenURL` in `SuiteRoot`).
- Wind values in the forecast are m/s (`Units.wind` converts). 40 km/h is about 11 m/s.
- Bunny outfits are arrays: `BunnyView(wear: [...])`, chosen in `Advice.swift` (`Outfit.wear`, `Outfit.typical`).
- Sky weather effects live in `Views/Sky.swift`; city landmark silhouettes in `Views/Skyline.swift`.
- Releases: the user decides when and which version. **0.6** shipped on 2026-12-09 (GitHub release v0.6, DMG attached; 0.5 shipped the same day). Don't bump `VERSION` in `scripts/bundle.sh` until the user names the next version; until then only rebuild the local `Bunnsuite.app`.
- **Efficiency**: use as little CPU, memory, energy and network as possible, without hurting quality or the bunny idea. No idle timers or polling where a system notification or push exists, lazy-load each app's views, cache network results, stop work when the window is hidden.
- Signing is ad-hoc (no app groups). The widget reads what the app writes to `~/Library/Application Support/Bunnsuite` (`Sources/Shared/WidgetFeed.swift`). An Apple Development identity may come later.
- Planner reads calendars through EventKit (Google works once added in macOS Calendar). **Reminder for the user: consider a direct Google Calendar API later.**
- Keep the old Bunnweather icon renderer in `Preview.swift` when the tuxedo-bunny Bunnsuite icon replaces it; it may be reused.
- Handoff prompt for the suite work: `docs/bunnsuite-handoff.md`.
- Suite layout: `Sources/Suite/` (rail, `SuiteVisibility`, `Cleanup.swift` for upgrade cleanup and uninstall), `Sources/{Planner,Clock,Commute,PictureSwap}/` one folder per app, each with `XRoot` view and `XTests.run()` called from `SelfTest.run()`. PictureSwap crypto/pairing is `Sources/Shared/PictureSwapCore.swift`; its server function stays in `PictureSwap/server/`.
- Preview a tab: `BUNN_APP=clock BUNN_SNAPSHOT=out.png .build/Bunnsuite`. The tuxedo icon is `--icon`; the old one is `--icon-legacy`.
