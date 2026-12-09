# Bunnweather: working notes

- **Do not make a new installable or release**: no `scripts/dmg.sh`, no GitHub release, no new DMG or `.app` bundle (`scripts/bundle.sh`) until the user asks. Compile checks and previews for verification are fine.
- Wind values in the forecast are m/s (`Units.wind` converts). 40 km/h is about 11 m/s.
- Bunny outfits are arrays: `BunnyView(wear: [...])`, chosen in `Advice.swift` (`Outfit.wear`, `Outfit.typical`).
- Sky weather effects live in `Views/Sky.swift`; city landmark silhouettes in `Views/Skyline.swift`.
- Releases: the user decides when. The next release is a big bump, **0.5** (set `VERSION` in `scripts/bundle.sh` then, not before). Until then only rebuild the local `Bunnweather.app`.
