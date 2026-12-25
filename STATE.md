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

## Two different things, never to be confused
What runs on Ammar's phone and what the gate tests are not the same artifact, and neither can stand in for the other.
On his phone: arm64, his own Gboard 18.8, patched on the device by our installer (package com.liquidgboard.installer,
versionName 1.4.28-lgb9 in v12, signed CN=LiquidGboard Installer, certificate SHA-256
6d50a9a2e0aedd17734b1ef3765637246f174a255a49aaf2c00fb45573663e2a). The installer pulls his installed Gboard, patches it
with the engine it carries, signs the result with that same embedded key and installs it as com.liquidgboard.keyboard.
Nothing about that build is produced on a runner. The gate, by contrast, runs on an x86_64 API 33 emulator, patches an
x86_64 Gboard base with a throwaway key generated inside the run, and exists only to prove that our keyboard code draws
and types: its APK can never be sent to him, because the ABI is wrong, the signer is not ours, and on the preloaded 12.4
base the app dies in Gboard's own signature check. So a gate screenshot is evidence about our code, and the installer is
the only thing that ships.
