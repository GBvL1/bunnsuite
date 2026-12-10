# PictureSwap

Each of you picks a photo in the app. The desktop widget shows the other person's latest photo and checks for a new one about once an hour.

## Connecting

1. One of you opens the app and clicks **Create a Code** (e.g. `K7QM4-ZP2RX`).
2. Send that code to the other person; they type it in and click **Connect**.
3. Both: right-click the desktop → Edit Widgets → search "PictureSwap" → drag "Their Photo" onto the desktop.

**Disconnect** (bottom of the app) forgets the code on that Mac.

## How it works

- **End-to-end encrypted.** Each Mac turns the code into a key with PBKDF2 (600,000 rounds) and encrypts photos with AES-GCM before upload. The server, Supabase and the project owner only ever store unreadable bytes.
- **The server never sees the code**, only a fingerprint of it from the same slow derivation, so a leaked database can't be used to guess codes.
- `server/index.ts` is the `pictureswap` Supabase Edge Function in the BvLWebsite project, the only way in to the private `pictureswap` bucket. Codes must be registered with **Create a Code** before anyone can use them.
- **Rate limits** per internet address: 5 new codes and 20 wrong guesses per hour.
- Photos not replaced within 7 days are deleted by the hourly `pictureswap-expire` cron job, and the widget clears them too.
- The app and widget share the code through an app group tied to your free Apple ID's team.

## Tests

```bash
./tests/run.sh                 # code handling + encryption, offline
./tests/e2e.sh some-photo.jpg  # both partners against the live server (leaves one test room behind)
```

## Build

```bash
./build.sh   # -> build/PictureSwap.zip, the same file for both of you
```

Needs only the Xcode command line tools and a free "Apple Development" signing identity.

## Install

Unzip, move PictureSwap.app to Applications, open it. If macOS blocks it: System Settings → Privacy & Security → "Open Anyway".
