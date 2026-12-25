# What the gate runs on right now

Recorded 25 Dec 2026, so that when the base APK changes there is no ambiguity about what changed.

## Emulator
- GitHub-hosted runner, Android emulator, API 33, `google_apis`, **x86_64**, pixel_6 profile, 1080x2400.
- The workflow is `.github/workflows/gate.yml`, which calls `gate.sh`.

## Gboard base currently being patched
- Version: **12.4.05.482060964-preload-x86_64** (the emulator image's preloaded build).
- Path on the device: `/product/app/LatinIMEGooglePrebuilt/LatinIMEGooglePrebuilt.apk`, 88,672,959 bytes.
- ABI: x86_64 only. This is the version the emulator ships, not the version the phone runs.

## Our pieces
- `engine.zip` (the patcher), md5 `b130b65159344aa8048a07cd963e3a04`.
- `helper.dex` (our keyboard code), 439,668 bytes, sha1 `d7d47651f713f2d5d7ec1c8b5b6c1048b62d7c3b`
  (KeyStone palette, flat key with a soft shadow, same shadow on the drawn bottom row).

## What that combination does today
1. The engine patches the base to the end: "patches applied", 47 MB APK. Its signature step reports the check
   missing on this version and continues.
2. The repacked APK installs: native libs stored and page aligned, `resources.arsc` stored and 4-byte aligned,
   `adb install` returns Success, and Android compiles the package (dex2oat success).
3. Our IME registers and is selected as the current input method.
4. The keyboard process then dies on every start:
   `java.lang.IllegalStateException: APK is signed by unrecognized certificates: B69F1193...`
   thrown from `AppBase.onCreate` through `ImeLatinApp.c` and `btp.c`.
   So 12.4 checks its own signer at startup. We are not going to patch that check.

## What the gate needs instead
- Put the base APK in the repo as `gboard-base.apk`: `gate.sh` patches that file when it exists and only falls back
  to the emulator's preloaded build when it does not.
- Gboard **18.8.4** (the version on the phone), installed on the emulator **x86_64** so the ABI matches the emulator,
  pulled off that emulator and kept as the patch base. Layout and dp geometry do not depend on the ABI, so
  measurements from an x86_64 build of 18.8.4 are valid against the phone's arm64 build of the same version.
- Once that base exists, `gate.sh` should patch it instead of the preloaded 12.4, and the rest of the pipeline
  (repack, zipalign, sign, install, select IME, type, screenshot) stays as it is.

## Evidence files
- `results/gate/` holds the newest run's `build.txt`, `ime.txt`, `state.txt`, `logcat.txt`, `keyboard.png`,
  `keyboard-empty.png`, `keyboard-dark.png`.
- `results/probe.txt` records that the APK mirrors answer 403 to the runner, so a mirror cannot be the source.
