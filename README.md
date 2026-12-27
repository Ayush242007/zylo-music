# Zylo Music Player

[![Author](https://img.shields.io/badge/Author-ayushtarani-fa2d48?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Ayush242007)
[![Version](https://img.shields.io/badge/Version-v1.0.8%2B9-1c1c1e?style=for-the-badge)](https://github.com/Ayush242007/zylo-music/releases/tag/v1.0.8)
[![Platform](https://img.shields.io/badge/Platform-Android%207.0%2B-3ddc84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/Ayush242007/zylo-music/raw/main/releases/Zylo-v1.0.8-ayushtarani.apk)

> **Author:** **ayushtarani** ([@Ayush242007](https://github.com/Ayush242007)) — Personal-use, Apple Music–inspired Flutter music streaming app for Android (`v1.0.8+9`).

## Download APK

- **[Download Zylo-v1.0.8-ayushtarani.apk](https://github.com/Ayush242007/zylo-music/raw/main/releases/Zylo-v1.0.8-ayushtarani.apk)** (66 MB • Android 7.0+ / minSdk 24 • Universal APK)
- SHA-256: `144c55e14a3fa314c3a72c79d90cf3f3f46e04b6e12c2e6540314898643cca13`

## Features

- **Frosted Dark Apple Music–Style UI** — Floating blurred tab bar (Home, Discover, Library, Search), ambient album-art gradient background, mini-player capsule, and smooth Now Playing sheet.
- **Instant 2-Song Preload Memory (`PreloadCacheService`)** — Pre-resolves and caches the upcoming 2 songs (including deterministic Shuffle lookahead) into a bounded 48 MB app-private temp cache so pressing **Next** plays instantly with zero buffering. Toggle and monitor cache usage in **Settings → Storage & Diagnostics**; bolt icons mark ready tracks inside **Playing Next**.
- **Reliable Auto Audio Engine (`PulseAudioHandler`)** — Single-player background playback (`just_audio` 0.10.x + `audio_service` + `audio_session`) with full notification shade & lock-screen controls, persistent Pause controls, monochrome notification icon protected via `res/raw/keep.xml`, and silent multi-source Auto fallback (no paid API keys required).
- **Two-Tier Audio Quality (Settings Only)** — Switch between **High Quality** and **Data Saver** inside Settings.
- **10-Band Android Equalizer** — Native `DynamicsProcessing` 10-band EQ (`32 Hz – 16 kHz`) with limiter and dynamic headroom on Android 9+.
- **Live Time-Synced Lyrics** — LRCLIB synced lyrics with tap-to-seek and plain lyrics fallback.
- **Smart Autoplay & Discovery** — Zero-key recommendations based on your recently played tracks and moods.
- **Encrypted In-App Offline Downloads** — AES-256-CTR encrypted `.pulse` files inside app-private storage (`offline_vault/`), played exclusively through a token-protected loopback proxy (`127.0.0.1`) with HTTP Range seeking.
- **Playlist Import / Export** — Import `.xlsx`, `.csv`, Apple Music `.xml`/`.txt`, `.m3u`/`.m3u8`, `.json`, or public YouTube playlist links; export backups as `.csv`, `.json`, or `.m3u8`.
- **Password-Protected Admin Device Monitor** — Listeners can use the app directly with no login. Only the owner with the server-side admin password can unlock the Admin Device Monitor. **No admin password, API secret, or `.env` credentials are stored in this repository.**

## Build From Source

```bash
cp .env.example .env
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

To point the app at your own monitoring backend, pass it at build time:

```bash
flutter build apk --release --dart-define=ZYLO_MONITOR_URL=https://YOUR_MONITOR_URL
```

## Security Notice

- No admin password, private key, keystore, `.env`, or service secret is committed to this repository.
- Server-side admin authentication uses a salted `scrypt` hash configured strictly via the `INITIAL_ADMIN_PASSWORD` environment variable on the server.
- Users sharing this app can build or install the APK freely; admin device controls remain locked behind the owner's server-side password.
