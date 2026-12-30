# Zylo Music Player

[![Author](https://img.shields.io/badge/Author-ayushtarani-fa2d48?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Ayush242007)
[![Version](https://img.shields.io/badge/Version-v1.2.0%2B13-1c1c1e?style=for-the-badge)](https://github.com/Ayush242007/zylo-music/releases/latest)
[![Platform](https://img.shields.io/badge/Platform-Android%207.0%2B-3ddc84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/Ayush242007/zylo-music/releases/latest)
[![Web PWA](https://img.shields.io/badge/iOS%20%2F%20Web%20PWA-v1.0.23-000000?style=for-the-badge&logo=safari&logoColor=white)](https://zylo-music.cloud.run)

> **Author:** **ayushtarani** ([@Ayush242007](https://github.com/Ayush242007)) — Personal-use, Apple Music–inspired Flutter music streaming app for Android (`v1.2.0+13`) and iPhone Safari Web PWA (`web_app/`, `v1.0.23`).

## Download & Auto-Update

- **Latest Release APK:** **[Download Zylo v1.2.0](https://github.com/Ayush242007/zylo-music/releases/latest)** (Android 7.0+ / minSdk 24)
- **iPhone Safari / Web PWA:** **[https://zylo-music.cloud.run](https://zylo-music.cloud.run)** *(Tap Share → Add to Home Screen)*
- **In-App Updates:** Starting with **v1.1.0+12**, Zylo checks GitHub Releases automatically on launch (and via **Settings → App Updates → Check for Updates**). Whenever a newer release APK is published on GitHub, users see an **Update Available** sheet right inside the app, download with live progress, and install **in-place** without losing playlists, likes, or listening taste!

## What's New in v1.2.0+13 (Web v1.0.23)

- **Infinite Skip-Adaptive Smart Play** — Suggestions never stop after 6 songs! Uses organic seed rotation, 2nd-hop Deezer related-artist expansion, and a trending chart safety net to keep queuing fresh matching-vibe tracks forever. Skipping a song early automatically removes upcoming unplayed tracks by that artist (preserving Liked Songs), records a short-term avoid penalty (cleared if you play/like them later), and immediately refills the queue.
- **Apple Music–Style Dual-Deck AutoMix Blend** — Real dual-deck (`_deckA` / `_deckB`) engine on Android (and dual-`<audio>` engine on Web foreground) silently pre-buffers the next track ~20s early and performs a smooth **equal-power `cos`/`sin` crossfade** with zero silent gap between songs. Wired directly to **Settings → Playback Transitions** (`Off`, `Gapless`, `Simple Crossfade 1–12s`, and `AI AutoMix`: `Subtle` / `Balanced` / `DJ Blend`) with a live `"Mixing into …"` badge in Now Playing.
- **Also included from v1.1.0:** In-app GitHub Releases self-updater, Smart Play taste-learning radio, true Fisher–Yates Shuffle Play, and floating blurred long-press icon popup.

## Features

- **Frosted Dark Apple Music–Style UI** — Floating blurred tab bar (Home, Discover, Library, Search), ambient album-art gradient background, mini-player capsule, and smooth Now Playing sheet.
- **Instant 2-Song Preload Memory (`PreloadCacheService`)** — Pre-resolves and caches the upcoming 2 songs into a bounded 48 MB app-private temp cache so pressing **Next** plays instantly.
- **Reliable Auto Audio Engine (`PulseAudioHandler`)** — Background playback (`just_audio` 0.10.x + `audio_service` + `audio_session`) with persistent notification/lock-screen controls and silent multi-source Auto fallback (no paid API keys required).
- **Two-Tier Audio Quality (Settings Only)** — Switch between **High Quality** and **Data Saver** inside Settings.
- **10-Band Android Equalizer** — Native `DynamicsProcessing` 10-band EQ (`32 Hz – 16 kHz`) with limiter and dynamic headroom on Android 9+.
- **Live Time-Synced Lyrics** — LRCLIB synced lyrics with tap-to-seek and plain lyrics fallback.
- **Encrypted In-App Offline Downloads** — AES-256-CTR encrypted `.pulse` files inside app-private storage (`offline_vault/`), played exclusively through a token-protected loopback proxy (`127.0.0.1`).
- **Playlist Import / Export** — Import `.xlsx`, `.csv`, Apple Music `.xml`/`.txt`, `.m3u`/`.m3u8`, `.json`, or public YouTube playlist links; export backups as `.csv`, `.json`, or `.m3u8`.
- **Password-Protected Admin Device Monitor** — Listeners can use the app directly with no login. Only the owner with the server-side admin password can unlock the Admin Device Monitor. **No admin password, API secret, or `.env` credentials are stored in this repository.**

## Publishing a Future In-App Update

1. Bump `version` in `pubspec.yaml` (e.g., `1.2.0+13`) and `AppConstants.appVersion` (`1.2.0`).
2. Build the release APK:
   ```bash
   flutter build apk --release
   ```
3. Push your changes and create a GitHub Release tagged `v1.2.0` with `Zylo-v1.2.0-ayushtarani.apk` attached:
   ```bash
   gh release create v1.2.0 build/app/outputs/flutter-apk/app-release.apk#Zylo-v1.2.0-ayushtarani.apk \
     --title "Zylo v1.2.0" --notes "What's new in this update..."
   ```
4. Every installed Zylo app (`v1.1.0+`) will automatically detect `v1.2.0` and prompt users to update directly inside the app!

## Build From Source

```bash
cp .env.example .env
flutter pub get
flutter analyze
flutter build apk --release
```

## Security Notice

- No admin password, private key, keystore, `.env`, or service secret is committed to this repository.
- Server-side admin authentication uses a salted `scrypt` hash configured strictly via the `INITIAL_ADMIN_PASSWORD` environment variable on the server.
- Users sharing this app can build or install the APK freely; admin device controls remain locked behind the owner's server-side password.
