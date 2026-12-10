# Bunnsuite handoff prompt

Paste everything below the line into a new Claude chat opened in `~/Developer/Bunnsuite`. Start it with `/cheapplan` and ask it to question you before building.

---

You are working on **Bunnsuite**, a suite of bunny-themed everyday Mac apps in one SwiftUI app (macOS 14+, plain `swiftc` via `scripts/bundle.sh`, no Xcode project). It was renamed from Bunnweather, which is now the weather part of the suite. Read `CLAUDE.md` first and follow it. Key rules: no new release, DMG or version bump unless I ask; be as efficient as possible with CPU, memory, energy and network without hurting quality or the bunny idea; signing is ad-hoc.

## Build, in this order, with a plan and questions first

1. **Suite shell.** Sidebar app switcher: Weather, Planner, Clock, Commute, PictureSwap. Lazy-load each app's views. Reuse `Bunnies/` (`BunnyView`, `BunnyAccessory`, breeds) and the badge system in `Achievements.swift`.
2. **Tuxedo bunny logo.** A cute, fresh bunny in a tuxedo (add a `BunnyAccessory` case, e.g. `tuxedo`). It becomes the Bunnsuite app icon via `--icon` in `Preview.swift` and the sidebar logo. **Keep the old Bunnweather icon renderer** (switch by flag) for possible reuse.
3. **Day planner.** Read calendars with EventKit, so Apple calendars work and Google works once added in macOS Calendar. Add the calendar usage strings in `bundle.sh`. Day view and a small widget showing the next event. For events with a location, show the forecast from Bunnweather. **Remind me at the end to consider a direct Google Calendar API later.**
4. **Bunnclock.** Clock, timer and stopwatch. Notifications follow the pattern in `Nudge.swift` (note: `UNUserNotificationCenter` crashes without a bundle). No ticking when the window is hidden.
5. **Bunncommute.** SL through Trafiklab (free key, check the current terms) plus free sources outside Sweden. Verify each is actually free and reachable before choosing. Candidates: Entur (Norway), Rejseplanen (Denmark), transport.opendata.ch (Switzerland), Digitransit (Finland), Transitous/MOTIS (Europe-wide, keyless). Prefer keyless ones. Use the existing `Providers/` pattern (`HTTP.swift`, `ProviderError`). Poll only while visible.
6. **PictureSwap merge.** Source is at
   `/Users/gustav/Library/Application Support/Claude/scratch-workspaces/c781ac9d-d0cb-4534-9c7a-b8d2e31d231a/6f244473-f1f1-4547-b1b7-ed36a2303925/scratch-2026-12-10-7b38f4`
   (`App/`, `Widget/`, `Shared/`, `server/index.ts`, `tests/`, `README.md`). **Copy it into the repo first**: scratch folders can be cleared. It uses an app group tied to an Apple Development team. Replace that with the file approach in `Sources/Shared/WidgetFeed.swift` (ad-hoc signing, sandbox exception under `Application Support/Bunnsuite`). The Supabase edge function stays unchanged. Partners re-enter their code once. Keep its end-to-end encryption and its tests.
7. **Upgrade cleanup.** On first launch of Bunnsuite, find old `app.bunnweather` and standalone PictureSwap (`local.pictureswap`) apps, move them to the Trash (never `rm`), unregister their widgets, delete `app.bunnweather` preferences and `~/Library/Application Support/Bunnweather`, then show a one-line note. Removing is automatic; the Trash keeps it recoverable. Also tell users in the README.
8. **Uninstall Bunnsuite.** "Uninstall Bunnsuite…" in Settings with a confirmation. It removes preferences, `~/Library/Application Support/Bunnsuite`, caches, notifications and the widget registration, moves the app to the Trash and quits. Write the same steps by hand in the README for people who prefer Finder.

## Decisions already made
- Bundle ID is `app.bunnsuite` (fresh start, no settings migration from Bunnweather).
- Weather keeps the name Bunnweather inside the suite; the source folder `Sources/Bunnweather/` stays.
- Ad-hoc signing for now; Apple Development maybe later.

## Process
- Plan with the top model, ask me questions about anything unclear, mark each step with the cheapest model that can do it (Haiku search/simple edits, Sonnet implementation, Opus hard design), then switch to Sonnet to build.
- Hand independent, well-scoped steps to cheaper subagents.
- Verify each feature (build, `--selftest`, add selftests for new logic, preview screenshots), and tell me what you could not verify.
