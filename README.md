# Trust Issues

**a platformer you can't trust**

A 2D one-hit-kill troll platformer for Android (Godot 4.3+, GDScript only).
Every room fits one phone screen in landscape. Touch a hazard, a fake door,
or the bottom of the screen once and you die; 0.35s later you respawn with
the whole room restored to its first-frame state. Learn the lie, avoid the
lie, touch the real door. 16 doors × 5 stages = 80 stages, 10 hidden purple
keys, a secret 81st stage and a true ending.

---

## 1. Open and run

1. Install **Godot 4.3 or newer** (standard build, not .NET — the project is GDScript-only).
2. Open the project (`project.godot`) in the Project Manager → **Import / Edit**.
3. Press **F5** (run) or **F6** on a scene. Main scene: `scenes/main/Main.tscn` → Title.

No plugins, no addons, no image files, no audio files, no external fonts.
All art is drawn with `draw_rect / draw_circle / draw_line` and all audio is
synthesized at boot into `AudioStreamWAV` buffers by `AudioManager`.
The project should open with **zero errors** in the Output panel.

### Headless smoke test (optional)

```
godot --headless --path . -- --autotest --door=1 --stage=1
godot --headless --path . -- --autotest --door=9 --stage=3 --race
```

`--autotest` (handled in `scripts/main/Main.gd`) boots straight into a stage,
waits 2.5s, prints a line, and quits. Use it in CI after an import pass
(`godot --headless --path . --import` first so class caches exist).

## 2. How to play

| Action | Touch (Android) | Keyboard | Gamepad |
|---|---|---|---|
| Move | ◀ ▶ buttons (bottom-left) | P1: ←/→ or A/D · R to restart | P2: left stick / D-pad |
| Jump | JUMP button (bottom-right) | P1: ↑ / Space / W · P2: W | P2: A / Cross, D-pad up |
| Pause | `II` button (top-right) | Esc | — |
| Restart room | Pause menu → Restart | R | — |

2-player race: P1 = arrows/Space on desktop, touch buttons on phone.
P2 = WASD on desktop, gamepad on phone (first connected pad), or the small
cyan touch set shown in race mode. Same room, both players, first to touch
the real door wins the round. **Best of 5** (first to 3 round wins).
Stages marked with a sabotage button (`B` plate): stand on it for a moment
to drop a bomb on your opponent.

**Controls feel:** run 190 px/s, accel 2400, friction 3000, gravity 1400,
jump −430 with variable height (release while rising cuts velocity to 40%),
0.10s coyote time, 0.10s jump buffer, delta capped at 1/30s. Death = 0.15s
hitstop + 0.2s red flash + 6px screen shake + particle burst, then respawn:
**under 0.4s total, no death screen, ever.**

After **5 deaths in one stage attempt**, a **SKIP STAGE** button appears in
the HUD (skipping banks the clear and unlocks the next stage — no shame;
the door counter keeps your dignity intact).

## 3. The 15 traps (learn the tell)

Every trap is a node extending `TrapBase` with
`trigger / action / delay / speed / distance / duration / direction / one_shot`
uniforms. Traps live under the room's `Dynamics` node, fully separate from
tile collision, and are rebuilt from level data on every respawn
(snapshot restore). **No RNG anywhere in trap logic** — every death is
teachable and avoidable with knowledge.

| Trap | Trigger | What happens | The tell |
|---|---|---|---|
| `collapse_floor` | on_step | Tile vanishes 0.15s after being stepped on | Rivets + hairline crack that shakes before it goes |
| `slide_spike` | on_proximity | Spike shoots from wall mount within 70px | Glinting mount; blade is shorter than the trigger range near doors — bait it, then dash |
| `fake_door` | on_enter | Walking into the fake door kills you | 1px crack, low on the left frame. Jump over it (zone is only the lower 44px) |
| `reverse_controls` | on_enter | Left/right swap for 1.5s | Blue zone, swapped-arrow signpost, arrows over the player's head |
| `drop_ceiling` | on_proximity (X line) | Ceiling slab falls; crushes while falling, then lands as a bridge over the pit | Chains + hazard stripes; cross the trigger, then **wait** at the pit edge |
| `hide_floor` | on_land | Floor is solid but invisible until landed on | Faint dust shimmer on the tile edge |
| `chase_spike` | on_proximity | Ball shudders 0.5s, then rolls at you (max 175 px/s < your 190) | Sweat drops + jitter while arming; jump over it |
| `falling_bomb` | on_proximity | Bomb falls from a ceiling spawner, always drifting sideways; explodes (62px radius) on landing | Floor shadow + landing marker. When you see it: stop moving |
| `gravity_flip` | on_proximity | Gravity inverts for 1.2s; walk on the ceiling over the spikes | Purple up/down rune at the trigger tile |
| `fake_spike` | — | Nothing. Pure mind games | Duller, shorter, rounder spikes than real ones |
| `teleport_wall` | on_proximity | A 56px wall appears instantly ~4 tiles ahead for 2.2s | No animation by design. Jump it (56px < 66px apex) or wait it out |
| `spring_pad` | on_step | Launches you at −980 px/s — far too high | Red chevron plate. Hold toward the ledge while flying |
| `delay_spike` | on_step | Spike erupts 0.4s after you pass over it, lethal for 1.1s | Seamed floor plate; red light in the seam while armed. Keep moving |
| `explode_coin` | on_enter | Coin detonates on pickup | Lit, sparking fuse and orange tint. Jump over it |
| `blink_floor` | on_timer | Floor blinks solid 0.75s / gone 0.5s on a fixed rhythm | Tiles glow amber as their "on" phase expires; ghost outline while off |

Plus: a **moving platform** (`~`), a race **sabotage button** (`B`), real
spikes, safe coins, and the real door.

## 4. Levels are data

`scripts/levels/LevelDatabase.gd` holds all 80 stages + the secret stage as
ASCII maps (40×22 tiles, 32px). `tools/generate_levels.py` generates that file
(and `data/levels/levels.json`) from obstacle-segment definitions and
**validates** every room with a BFS reachability check (spawn → door, and
spawn → key) before writing. Edit the plans in the generator, re-run it,
and the game picks the stages up — no scene editing. Doors 1–3 each teach a
single trap; doors 4–14 each introduce one new trap beside earlier ones;
door 15 mixes three, door 16 mixes four, and every door's stage 5 is a
longer boss mix.

ASCII legend:

```
# solid        . empty         ^ spike          D real door     F fake door
P spawn P1     2 spawn P2      K purple key     C coin          e explode coin
= collapse     b blink floor   h hide floor     ~ moving plat.  S spring pad
s fake spike   d delay spike   L slide mount    x chase spike   o bomb spawner
t bomb trigger T drop trigger  g drop slab      r reverse zone  v gravity zone
W teleport trigger             B race sabotage button
```

Rooms are fixed-rectangle: no camera, no scrolling. The bottom row (21) is
the walking surface; its *top* (y=672) is where feet land, so dynamic
floors (`= b h`) live in that row and pits are simply its absence.

## 5. Secrets & endings

10 purple keys hide across the 80 stages — behind spawn, up staircases
nobody climbs, in ceilings, on spring ledges, on steps in front of fake
doors. They shimmer only when a player gets close. Keys, deaths, clears,
best times and settings persist in `user://save.cfg`.

* Key stages: 1-3, 3-2, 5-4, 7-1, 9-3, 11-2, 12-4, 14-5, 16-2, 16-5.
* Collect all 10 → the **SECRET DOOR** appears in door select (door 17).
* **Hidden option:** in Settings, tap the version number **5 times** to
  reveal a direct "PLAY SECRET STAGE" button (requires all 10 keys).
* Beat the secret stage's double-purple door → **TRUE ENDING** + credits stats.

## 6. Project layout

```
project.godot                 name, package id is in export presets, mobile renderer, 1280x720 canvas_items
export_presets.cfg            "Android" (AAB) + "Android APK Debug"
scenes/main/Main.tscn         boot + screen swapping
scenes/title/TitleScreen.tscn
scenes/doors/DoorSelect.tscn
scenes/game/Game.tscn         World{Room, PlayersHolder, Effects} + HUD + TouchControls
scenes/game/Room.tscn         Tiles(TileMapLayer) + Solids + Dynamics
scenes/game/Player.tscn       CharacterBody2D + Collision + Visual
scenes/game/Trap.tscn         TrapBase template scene
scenes/game/HUD.tscn / TouchControls.tscn
scripts/autoload/  SaveManager · AudioManager · GameState
scripts/player/    Player (physics/input) · PlayerVisual (drawn sprite)
scripts/game/      Game (flow/death/race) · Room (level builder) · Effects · Coin · PurpleKey
scripts/traps/     TrapBase + 15 trap types + StaticSpike, MovingPlatform, Door, SabotageButton
scripts/levels/    LevelData (Resource) · LevelDatabase (80+1 stages as data)
scripts/ui/        TitleScreen · DoorSelect · HUD · TouchControls · SettingsMenu · Vignette · UITheme
data/levels/levels.json        same level data for tooling
tools/generate_levels.py       regenerates LevelDatabase.gd + levels.json, with BFS validation
```

## 7. Export to Android (AAB + debug APK)

**Package:** `com.kptyagi.trustissues` · version code 1 · version name 1.0.0
· arm64-v8a + armeabi-v7a · min SDK 24 / target SDK 34+ (per the 4.3 export
templates) · landscape, immersive, zero permissions.

1. **Templates:** Editor → *Manage Export Templates* → download/install the
   templates for your exact Godot 4.3.x version.
2. **Android SDK:** install the Android SDK + build-tools (Editor → *Editor
   Settings → Network* is not needed; set paths under *Editor Settings →
   Export → Android* if Godot can't find `adb`/SDK automatically). JDK 17 is
   required by Godot 4.3's Gradle build.
3. **Keystore (for release AAB):** generate one once, e.g.
   `keytool -genkeypair -keystore trustissues.keystore -alias trustissues -keyalg RSA -validity 10000`
   then in *Project → Export → Android*: set **Keystore → Release** to your
   keystore + alias + passwords. (The shipped preset has `package/signed=false`
   so it exports unsigned until you fill this in — Play requires a signed AAB.)
4. **Build the AAB:** *Project → Export → Android* (preset **"Android"**,
   `export_path=builds/android/trust-issues.aab`) → Export Project. Upload
   the `.aab` to Play Console.
5. **Build a sideloadable debug APK:** pick preset **"Android APK Debug"**
   instead (same settings, `.apk` output) and install with
   `adb install builds/android/trust-issues-debug.apk`, or set Format=APK in
   the export dialog of the main preset if your Godot version exposes the
   AAB/APK toggle there. Debug builds use the debug keystore automatically.
6. **Verify on-device:** landscape lock, touch buttons (multi-touch:
   hold ▶ + tap JUMP), pause button, performance. The game renders at a
   1280×720 logical canvas scaled by `canvas_items`, so it stays crisp and
   60 FPS on mid-range phones; there is no per-frame allocation in the hot
   paths (particles/pooled audio players are reused).

Notes: `screen/immersive_mode=true` hides the nav bar system-wide by the
engine. If your Android version rejects the preset's Gradle options after an
editor upgrade, open *Project → Export* once and re-save the preset — Godot
normalizes option keys per version; the package id, architectures, version
code/name and orientation are what matter and are set above.

## 8. Known design decisions

* **Race mode shares one screen** instead of split-screen viewports: both
  racers inhabit the same room (that's what makes sabotage bombs land).
  Deaths respawn only the dead racer; the room (and score race) keeps
  running. This keeps the fixed-room readability the whole game depends on.
* **2P on Android = gamepad** (per spec); a small cyan touch set is also
  provided in race mode.
* Stage 5 of door 2 and door 16 stage 3 have a slide spike **guarding the
  real door** — its blade (58px) is deliberately shorter than its trigger
  range (95px), so there is a safe bait distance. Learn it once, dash it forever.
* The fake door's kill zone is only its lower 44px, so the intended line is
  a running jump *over* it — brutal the first time, trivial after.

---

## Native Android (Kotlin) version

The Android Studio Gradle project is at the **repository root** of this repo:
`settings.gradle.kts`, `build.gradle.kts`, `gradle.properties`, `gradle/` and
the `app/` module sit next to the Godot files. Open the **repo root folder**
in Android Studio and press Run. Pure Kotlin game code (no Godot runtime;
the only library dependency is the Google Mobile Ads SDK, wired with
Google's official TEST ad IDs), package `com.kptyagi.trustissues`.
It ships the same 80 stages + secret stage with the same rules — except
deceptive elements have **no visual tells** (fake spikes look real, fake
doors are uncracked, hidden floors are invisible until landed on). See
[`ANDROID_BUILD.md`](ANDROID_BUILD.md) for build instructions and the honest
known-gaps list.
