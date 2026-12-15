# Bunnsuite: working notes

Bunnsuite is a suite of bunny-themed everyday Mac apps in one app (SwiftUI, plain `swiftc`, no Package.swift). **Read `docs/map.md` first**: it says where everything lives and how to do the usual jobs. Release history and design notes are in `docs/history.md`; the plugin API is in `docs/sdk.md`.

## Ground rules (the user's, 2026-12-15)
- **Never release unless the user says so in this conversation.** No version bump, no DMG, no `publish-apps.sh`, no appcast, no push to `gh-pages` or `main`, no GitHub release. You may ask "want me to release?". When told to release: `scripts/release.sh <version> "<notes>" --yes`, then `scripts/verify-live.sh <version> <older versions>`. The user decides when and which version.
- **After a code change:** `scripts/bundle.sh` (incremental, parallel, prints its time), then quit and reopen `Bunnsuite.app` so the user sees it. Skip it for docs-only changes. Nothing else by default: no DMG, no catalog, no ABI check.
- **Checks:** `scripts/check.sh` (quick: build + self-test) after a change; `scripts/check.sh full` only before a release or after an SDK change. Don't run slow checks "to be safe".
- Commit on the `suite` branch; merge to `main` only as part of a release.
- Keep Claude's own time short: read `docs/map.md` instead of exploring, build once, test what changed.

## Product rules
- **One menu bar item for the whole suite** (`Sources/Suite/MenuBar.swift`), shared by every app. An app adds a row to its pop-up (or a mark on its label) only when that clearly helps the user; never add a second menu bar item.
- **Efficiency:** use as little CPU, memory, energy and network as possible, without hurting quality or the bunny idea. No idle timers or polling where a system notification or push exists, lazy-load each app's views, cache network results, stop work when the window is hidden.
- **Look and feel (the user's, 2026-12-15):** clean Apple, but fun. Use the house controls from the SDK, never system ones: `BunnyButtonStyle` (one gold `prominent` main action per screen), `BunnyIconStyle`, `BunnyToggle`, `BunnyChips`, `BunnyField`, `PressStyle`, springs from `bunnySpring`; serif titles, rounded 13 pt controls, glass cards (`Card`). Every control animates (press dip, hover lift) and honours Reduce Motion. A whole card that opens something is a real `Button`, so keyboard and VoiceOver reach it.
- **Every sheet closes on a click outside it:** put `.dismissOnOutsideClick()` (SDK 1.5) on the sheet's content, in core and in every app. Popovers already do. Exceptions only when the user must choose (the first-run chooser) and system confirmation dialogs for destructive actions.
- **Every app has two looks:** a plain `symbol` in the rail, and a bunny `mascot` (`SuiteModule.mascot` plus `"mascot"` in `scripts/store/<id>.json`, kept identical) as its logo in the store and its page header. A new app needs both. The Bunnsuite tuxedo icon stays.
- Widgets open their tab on click through the `bunnsuite://<app>` link scheme.
- Wind values in the forecast are m/s (`Units.wind` converts). 40 km/h is about 11 m/s.
- Bunny outfits are arrays: `BunnyView(wear: [...])`, chosen in `Advice.swift`. Sky effects: `Views/Sky.swift`; city skylines: `Views/Skyline.swift`.
- Keep the old Bunnweather icon renderer in `Preview.swift`; it may be reused.
- Signing is ad-hoc, so macOS asks for Calendar and Location permission again after each hand install (not a bug; say so in release notes).
- Core code never references an app's types: go through `ModuleRegistry`, `Bunn.host`, `Bunn.places`, `Bunn.timers`, `Bunn.calendar`.
- Never print or commit `scripts/apps.key` (store and Sparkle signing key; back it up in iCloud Drive `Bunnsuite-keys/`). Never put real passwords anywhere. Test users in Supabase are throwaway: delete them after.

## Versioning (decided 2026-12-14)
Small updates use three parts (1.2.1, 1.2.2); larger ones are 1.3, 2.0. Each app has its own `version` in `scripts/store/<id>.json` (bump it only when releasing that app). Current: Bunnsuite 1.2.1, SDK 1.4.

## Todo list (the user's, in order)
1. **Google Calendar direct, the user chooses** (last item). Code is built and dormant: `Sources/Planner/GoogleCalendar.swift`, the Apple | Google switch in Settings. It only shows when `scripts/google.env` (gitignored, template `scripts/google.env.example`) gives `bundle.sh` a client ID. Open: Google Cloud desktop OAuth client, app verification above 100 users, where to keep the secret, no push refresh without a server.
2. **Rust, only if we go cross-platform.** Not a rewrite: widgets stay Swift, UI stays SwiftUI; move the platform-free core (transit parsing, Bunnshare crypto, feed formats) into a Rust library. Until then keep `Sources/Shared/` and provider parsing free of Apple APIs. Ask the user before starting.
3. **Reminders for the user:** custom SMTP for sign-in emails (default sender is rate limited); a stable Apple Developer ID would stop the repeated permission prompts and Gatekeeper warnings; weather at a trip's destination on saved trip cards (planner sheet has it already).
4. **New app ideas**: all five in `docs/ideas.md` are built. Ask the user for the next ones. Before Bunnbasket can share, redeploy `PictureSwap/server/index.ts` (the `who=list` slot) and add a line about the shared list to the privacy page.
5. Done and recorded in `docs/history.md`: store, SDK, standard apps as plugins, Sparkle, accounts and sync, cross-app links, saved-trip leave timer.

## Where things are
`docs/map.md`. Supabase project "Personal Projects" (`gwwuwdssxsjbmpdhggfd`), privacy page https://gbvl1.github.io/bunnsuite/privacy.html, catalog https://gbvl1.github.io/bunnsuite/apps/apps.json, appcast https://gbvl1.github.io/bunnsuite/appcast.xml, repo GBvL1/bunnsuite.
