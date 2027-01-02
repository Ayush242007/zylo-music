# Zylo Music Player

[![Author](https://img.shields.io/badge/Author-ayushtarani-fa2d48?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Ayush242007)
[![Version](https://img.shields.io/badge/Version-v2.0.1%2B21-1c1c1e?style=for-the-badge)](https://github.com/Ayush242007/zylo-music/releases/latest)
[![Platform](https://img.shields.io/badge/Android%20%7C%20iOS%20%7C%20macOS-7.0%2B%20%7C%2015%2B-3ddc84?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/Ayush242007/zylo-music/releases/latest)
[![Web PWA](https://img.shields.io/badge/iOS%20%2F%20Web%20PWA-v2.0.1-000000?style=for-the-badge&logo=safari&logoColor=white)](https://zylo-music.cloud.run)

> **Author:** **ayushtarani** ([@Ayush242007](https://github.com/Ayush242007)) — Personal-use, Apple Music–inspired Flutter music streaming app for Android (`v2.0.1+21`), iOS IPA & macOS DMG (built automatically via GitHub Actions macOS), and iPhone Safari Web PWA (`web_app/`, `v2.0.1`).

## Download & Auto-Update

- **Latest Release (Android APK, iOS IPA & macOS DMG):** **[GitHub Releases](https://github.com/Ayush242007/zylo-music/releases/latest)** *(iOS `.ipa` can be sideloaded via AltStore / SideStore / Sideloadly; macOS `.dmg` is ad-hoc signed)*
- **iPhone Safari / Web PWA:** **[https://zylo-music.cloud.run](https://zylo-music.cloud.run)** *(Tap Share → Add to Home Screen)*
- **In-App Updates:** Zylo checks GitHub Releases automatically on launch (and via **Settings → App Updates → Check for Updates**). Android installs APK updates in-place; iPhone & MacBook check for newer `.ipa` / `.dmg` releases and open direct download links.

## What's New in v2.0.1+21 (Stable Unified Release — Web v2.0.1)

- **Smart Scene-Aware Suggestions & Fresh Hits:** Playing AP Dhillon now queues fresh modern Punjabi hits (Karan Aujla, Shubh, Talwiinder, Diljit, Cheema Y, Arjan Dhillon, Prem Dhillon, Gurinder Gill, etc.) instead of random unrelated tracks. Added strict junk filtering (blocks mashups, jukeboxes, slowed/reverb, 8D, lofi, remixes, ringtones, covers, bhajans, karaoke), primary-artist lookup fixes, and 2024–2026 recency ranking across both app & Web.
- **Native Android Home Screen Widgets (2 Styles):** **Zylo Mini Bar (`4×1`)** and **Zylo Now Playing (`4×2`)** with cover art, progress bar, and instant background Prev / Play-Pause / Next controls.
- **Native iPhone (iOS) WidgetKit Widgets (3 Sizes):** **Small, Medium & Lock Screen** via `ZyloWidgetExtension` (`ios/ZyloWidget/`) with App Group artwork sync and `zylo://widget?action=...` quick controls.
- **iOS & macOS Update Checker + Honest Equalizer Notice:** **Check for Updates** now checks GitHub Releases on iPhone (`.ipa`) and Mac (`.dmg`), and Equalizer explains Apple `AVPlayer`'s HTTPS streaming limitation clearly with System / AirPods EQ tips.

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

1. Bump `version` in `pubspec.yaml` (e.g., `2.0.1+21`) and `AppConstants.appVersion` (`2.0.1`).
2. Build the release APK:
   ```bash
   flutter build apk --release
   ```
3. Push your changes and create a GitHub Release tagged `v2.0.1` with `Zylo-v2.0.1-ayushtarani.apk` attached:
   ```bash
   gh release create v2.0.1 build/app/outputs/flutter-apk/app-release.apk#Zylo-v2.0.1-ayushtarani.apk \
     --title "Zylo v2.0.1" --notes "What's new in this update..."
   ```
4. Every installed Zylo app (`v1.1.0+`) will automatically detect `v2.0.1` and prompt users to update directly inside the app!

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
