# Bunnweather: working notes

- **Do not make a new installable or release**: no `scripts/dmg.sh`, no GitHub release, no new DMG or `.app` bundle (`scripts/bundle.sh`) until the user asks. Compile checks and previews for verification are fine.
- Wind values in the forecast are m/s (`Units.wind` converts). 40 km/h is about 11 m/s.
- Bunny outfits are arrays: `BunnyView(wear: [...])`, chosen in `Advice.swift` (`Outfit.wear`, `Outfit.typical`).
- Sky weather effects live in `Views/Sky.swift`; city landmark silhouettes in `Views/Skyline.swift`.
- Releases: the user decides when and which version. **0.6** shipped on 2026-12-09 (GitHub release v0.6, DMG attached; 0.5 shipped the same day). Don't bump `VERSION` in `scripts/bundle.sh` until the user names the next version; until then only rebuild the local `Bunnweather.app`.
