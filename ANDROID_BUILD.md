# Trust Issues — Native Android (Kotlin)

The full game, rewritten natively in Kotlin for Android Studio. The Gradle
Android project lives at the **repository root** (next to the Godot files):
`settings.gradle.kts`, `build.gradle.kts`, `gradle.properties` and the `app/`
module are all in the root folder. Open the **repo root folder** in Android
Studio, let it sync, and press **Run ▶** (or Build → Build APK).

> The Godot project in the repo root is the original PC/desktop version.
> This Kotlin port shares the same level data (80 stages + secret) and the
> same game rules, and targets Android (API 24+, landscape phones/tablets).
> No Godot, no assets. The game code is pure framework APIs; the only
> library dependency is the Google Mobile Ads SDK (wired with TEST IDs).

## Quick start (Android Studio)

1. **File → Open** → select the **repository root folder** (the one containing `settings.gradle.kts` at its top level).
2. Wait for Gradle sync. First sync downloads: AGP 8.5.2, Kotlin 2.0.20,
   Gradle 8.7 — needs internet once, then it works offline.
3. Pick a device/emulator targeting **API 34**, hit **Run**.

Requirements: Android Studio (Koala or newer), JDK 17 (bundled with Studio),
Android SDK platform 34. `minSdk is 24 (Android 7)`.

## Command line (optional)

```bash
# run from the repository root folder:
./gradlew assembleDebug      # debug APK -> app/build/outputs/apk/debug/
./gradlew installDebug       # install on a connected device/emulator
./gradlew assembleRelease    # unsigned release APK (sign before publishing)
```

## Key design change vs the Godot version: NO visual tells

The Godot build drew deceptive elements differently (fake spikes normal-colored,
fake doors cracked, hidden floors shimmering…). In this Android port every
deceptive element is **indistinguishable** before it triggers:

- **Fake spikes** are drawn pixel-identical to real spikes — the only difference
  is they have no hitbox. You find out by surviving them.
- **Fake doors** look exactly like the real door (no cracks).
- **Hide floors** draw *nothing* until you land on them.
- **Blink floors** vanish when off — no ghost tile, no warning outline.
- **Collapse floors** look like ordinary tiles until you stand on them.
- **Delay spikes** are invisible until they erupt.
- **Explode coins** sparkle identically to safe coins.
- **Reverse / gravity / teleport / bomb / slide / chase** triggers give no
  warning arrows, glows, or messages. The stage HUD no longer shows titles or
  hints. Death is the only teacher — respawn is instant and the room resets.

## What is implemented (parity with the Godot original)

- 80 stages (16 doors × 5) + secret 81st stage, same maps as `data/levels/levels.json`
- Engine: 32px tiles, 1280×720 logical space, one-hit death, instant respawn
  with full room reset, coyote time, jump buffer, jump-height cut, springs
- Traps: collapse floor, slide spike, fake door, reverse controls, drop
  ceiling, hide floor, chase spike, falling bomb, gravity flip, fake spike,
  teleport wall, spring pad, delay spike, explode coin, blink floor,
  moving platforms, coins, sabotage buttons, 2-player race (best of 5)
- Purple keys (10, ids 1–10), secret-stage reveal (version-tap easter egg in
  Settings, same as Godot), true ending, game-complete panel
- Save: settings (music/SFX volume, shake toggle), deaths, clears, best times,
  keys, secret/ending flags, race wins — SharedPreferences
- Audio: fully synthesized (AudioTrack PCM): jump, spring, death, explosion,
  door, key, coin, click, land, trap fire, reverse, flip, teleport, win,
  skip + ambient drone loop. No audio files.
- Controls: multi-touch on-screen buttons (P1 left/JUMP right; race mode adds
  P2 on the other side), pause button, keyboard/gamepad (DPad/A/WASD), Esc pause
- Settings overlay, pause menu (resume/restart/settings/quit), skip after 5
  deaths, door select with per-stage stats, title screen with CONTINUE

## Project layout

```
. (repository root — open THIS folder in Android Studio)
├── settings.gradle.kts          # plugin/dependency repositories, project name
├── build.gradle.kts             # AGP 8.5.2 + Kotlin 2.0.20 (versions)
├── gradle.properties
├── gradle/wrapper/…             # Gradle 8.7 wrapper (NOTE: see below)
└── app/
    ├── build.gradle.kts         # namespace/applicationId com.kptyagi.trustissues, sdk 24–34
    └── src/main/
        ├── AndroidManifest.xml
        └── java/com/kptyagi/trustissues/
            ├── MainActivity.kt  # fullscreen landscape Activity host
            ├── GameView.kt      # all screens + Canvas rendering + touch input
            ├── Engine.kt        # physics, traps, race, particles
            ├── LevelData.kt     # generated: 80 stages + secret (DO NOT EDIT)
            ├── SaveData.kt      # SharedPreferences save system
            └── Sfx.kt           # synthesized sound effects + drone
```

`LevelData.kt` is generated from `data/levels/levels.json` (repo root) by
`tools/generate_kotlin_levels.py`. If you regenerate the levels, re-run it:

```bash
python3 tools/generate_kotlin_levels.py
```

> **Gradle wrapper JAR note:** `gradle-wrapper.jar` is a binary and is not
> committed here. Android Studio does not need it (it uses its bundled Gradle
> via the wrapper properties). If you want command-line builds, run
> `gradle wrapper` once with any local Gradle, or just use the Run button.

## Ads (AdMob — TEST IDs only)

Google Mobile Ads is integrated with Google's official **test** IDs, so ads
always fill with test creatives and earn nothing (safe during development):

- App ID (in `app/src/main/AndroidManifest.xml`):
  `ca-app-pub-3940256099942544~3347511713`
- Interstitial unit (in `GameView.kt`):
  `ca-app-pub-3940256099942544/1033173712` — shown when a stage clear
  advances to the next stage (the game pauses behind it).

Before publishing, create a real AdMob account/app and replace **both** IDs
(search the codebase for `ca-app-pub-`). The SDK dependency is
`com.google.android.gms:play-services-ads:23.1.0` in `app/build.gradle.kts`;
`android.useAndroidX=true` is required for it.

## Known gaps (honest list)

- **AdMob flow not runtime-verified yet** — wired with test IDs only; the
  first run after this change is the test (clear stage 1 and the
  interstitial should appear as you advance to stage 2).

- **Compiled in Android Studio up to `:app:compileDebugKotlin`** (sync,
  resources and manifest all pass — verified 2026-12-24 on the user's PC).
  The first compile surfaced 4 errors (`paint.drawText/drawRect` in GameView
  helpers, and `track.volume` property syntax in Sfx), fixed in the follow-up
  commit. If your rebuild shows anything new, paste the `e:` lines.
- Physics is a careful port (axis-separated AABB vs. the original threshold
  sweep). Edge cases (landing exactly on a blink tile as it turns off, riding
  a moving platform into a wall) behave sanely but were not play-tested on a
  device.
- No app icon is bundled (Android will use the default). Add `res/mipmap-*`
  assets if you want one.
- No signed release build configured; `assembleRelease` produces an unsigned APK.
- Portrait phones get a letterboxed landscape view (by design — the game is
  landscape-only, like the Godot original).
