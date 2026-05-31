# Sat — always-on-screen edge-AI voice assistant

Sat is a macOS-native Swift app that lives on your screen as a small,
draggable ASCII-rendered orb. It listens for the wake phrase
**"hey sat"** or a global hotkey, transcribes any speech to
grammar-corrected English **fully on-device** using
[MOSS-Audio-4B-Thinking-MLX-4bit](https://huggingface.co/RumiLabs/MOSS-Audio-4B-Thinking-MLX-4bit),
and keeps a searchable 30-day history.

```
                    ┌───────────────────────────┐
   "hey sat" ──►    │  Sat (Swift + AppKit)     │
                    │                           │
   ⌥Space    ──►    │  • orb overlay (ASCII)    │
                    │  • main window + history  │  ──► local SQLite + AAC clips
   audio     ──►    │  • settings/hotkey UI     │
                    │           │               │
                    │           ▼               │
                    │  MOSS sidecar (MLX/Py)    │  ──► nothing leaves the Mac
                    └───────────────────────────┘
```

---

## Requirements

* Apple Silicon Mac (M1/M2/M3/M4). The MLX model is arm64-only.
* macOS 14 Sonoma or newer (uses the `@Observable` macro).
* ~4 GB free disk for the embedded Python + MOSS weights.
* Microphone + Speech Recognition permission on first launch.

---

## Quick start

```bash
# 1. fetch the embedded Python runtime + MOSS weights (~3 GB, one-time)
./Scripts/bootstrap.sh

# 2. run the unit tests
swift test

# 3. build + assemble Sat.app
./Scripts/package_app.sh release

# 4. launch
open dist/Sat.app
```

When the app first opens:
1. macOS will prompt for microphone + speech-recognition permission — accept both.
2. The orb appears at the centre of your main display. Drag it anywhere.
3. Click the menu-bar status item (hex grid icon) → **Open Sat** to see history + settings.
4. Say **"hey sat"** or press **⌥ Space** to start an utterance.

---

## Architecture

| Layer              | Owner                                                     |
|--------------------|-----------------------------------------------------------|
| Orb overlay        | `OrbOverlayWindow` + `ASCIIOrbView` (SwiftUI Canvas)      |
| Audio capture      | `AudioCaptureService` actor (16 kHz mono Int16)           |
| Wake word          | `WakeWordService` + `WakePhraseMatcher` (SFSpeechRec.)    |
| Hotkey             | `HotkeyService` (Carbon, user-customisable)               |
| Inference brain    | `InferenceCoordinator` actor                              |
| MOSS bridge        | `MOSSClient` ⟷ Python sidecar (JSON-RPC over stdio)       |
| Storage            | `HistoryRepository` (GRDB) + `AudioStore` (AAC `.caf`)    |
| UI                 | `MainWindow`, `SettingsView`, `MenuBarController`         |

Everything is wired by `ServiceContainer`. Each service is a `protocol`
+ `actor` so the UI never reaches across concurrency boundaries directly.

The Python sidecar lives in `Resources/sidecar/`:
* `moss_sidecar.py` — persistent MLX model + JSON-RPC server.
* `rpc.py` — LSP-style length-prefixed framing.

The Swift side speaks the same framing in `MOSSClient.swift` and
`FrameParser`.

---

## Privacy

* Audio never leaves your Mac. The sidecar is a local subprocess; no
  network calls are made by Sat itself.
* The wake-word recogniser uses Apple's on-device speech model
  (`requiresOnDeviceRecognition = true`).
* All transcripts and clips live under
  `~/Library/Application Support/Sat/` and are pruned after 30 days.

---

## Project layout

```
Sources/Sat/
├── App/           SatApp, SatAppDelegate, ServiceContainer, SettingsStore
├── Audio/         AudioCaptureService, PCMRingBuffer, VAD, WAVWriter
├── SpeechIntent/  WakeWordService, WakePhraseMatcher
├── Hotkey/        HotkeyService, HotkeyRecorder, KeyCombo
├── Inference/     InferenceCoordinator, MOSSClient, MOSSSidecarHost, PromptBuilder
├── Persistence/   Database, HistoryRepository, AudioStore, Models/
├── UI/            Theme/, Orb/, Main/, MenuBar/
└── Util/          Logger, PathProvider, AsyncSerialQueue

Resources/
├── sidecar/       moss_sidecar.py + rpc.py + requirements.lock
├── python/        embedded Python (created by bootstrap.sh)
└── models/        MOSS weights (created by bootstrap.sh)

Scripts/
├── bootstrap.sh   one-time dev setup (downloads Python + weights)
└── package_app.sh wraps SwiftPM binary into a Sat.app bundle
```

---

## Tests

```bash
# If `swift test` fails with "no such module 'Testing'", point xcrun
# at the full Xcode toolchain (Command Line Tools don't ship the
# Swift Testing framework):
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

Covers `WakePhraseMatcher`, `PromptBuilder`, `VoiceActivityDetector`,
the JSON-RPC `FrameParser`, and `HistoryRepository` (insert + 30-day
prune). Integration tests against a real MOSS sidecar are not part of
the default suite because they require ~3 GB of weights to be present;
add them manually under a feature flag if you wire CI for it.

---

## License

Sat is your code. MOSS-Audio-4B-Thinking-MLX-4bit is licensed under
Apache-2.0 by RumiLabs; you must comply with that license when
redistributing the bundled weights.
