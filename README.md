# Aetheria

**Aetheria** (*Project Liquid*) is a cross-platform music streaming and offline player built with Flutter (Impeller GLSL Shaders) and synchronized directly with YouTube Music (InnerTube).

## Architecture Overview

- **Presentation Layer (`lib/ui/`)**: Adaptive layouts for Phone (`<600dp`), Tablet (`600-1024dp`), and Desktop (`>1024dp` 3-column + Always-on-Top Mini-Player Pop-out), powered by custom GLSL Fragment Shaders (`shaders/liquid_mesh.frag` and `shaders/liquid_glass.frag`), Dual-Kawase/Gaussian blur, dynamic pointer & gyroscope specular rim lighting, and `SpringSimulation` physics.
- **Core Services (`lib/data/services/`)**:
  - `innertube_client.dart`: YouTube Music browse, mood chips, auto-complete search, categorized search, album/playlist/artist details, Automix radio (`next`), stream resolution with multi-client fallback + cipher deciphering, and two-way account sync.
  - `audio_engine.dart`: `media_kit` playback supporting Opus/AAC audio & MP4 video (`Audio | Video` toggle), 15s pre-buffering gapless playback, equal-power crossfade, loudness normalization, 10-band parametric EQ, spatial crossfeed, silent HTTP 403 stream refresh, and OS media controls (`audio_service` Media3/AVFoundation, Windows `SMTCWindows`, Linux `audio_service_mpris`).
  - `lyrics_engine.dart`, `transliteration_engine.dart`, `translation_engine.dart`: Multi-provider waterfall (Local Cache -> YouTube Music -> LRCLIB -> NetEase YRC/LRC), TTML/Enhanced LRC/YRC word-by-word karaoke timing, offline transliteration (Japanese, Korean, Mandarin, Cyrillic, Greek, Arabic), and batch context-aware translation (Built-in NMT + BYOK Gemini/OpenAI/DeepL).
  - `download_manager.dart`: Persistent concurrent queue (`1-5`), HTTP Range pause/resume, atomic 4-asset offline bundles (audio + 1080px cover art + extracted palette + synced lyrics/translation), Wi-Fi only guard, 200 MB free space check, LRU smart playback cache, and auto-sync `Keep Downloaded` playlists.
- **Local Storage (`lib/data/database/aetheria_database.dart`, `lib/data/secure/credential_store.dart`)**: SQLite 3 in WAL mode with FTS5 full-text search + hardware-backed `flutter_secure_storage`.

## Running & Building

```bash
cd aetheria
flutter pub get
flutter analyze
flutter test
```

### Target Platforms

- **Android APK / AAB**: `flutter build apk --release`
- **Windows Desktop**: `flutter build windows --release` (requires Visual Studio C++ Desktop workload)
- **Linux Desktop**: `flutter build linux --release` (requires `libmpv-dev`, `libgtk-3-dev`, `libsqlite3-dev`, `libsecret-1-dev`)
- **macOS / iOS**: `flutter build macos --release` / `flutter build ios --release`
- **Web**: `flutter build web --release`
