#!/usr/bin/env python3
"""Static checks for the Trust Issues Godot project (no Godot binary needed):
- required files exist
- GDScript files use tab indentation, brackets balance outside strings/comments
- every preload() / ext_resource path resolves
- class_name values are unique
- LevelDatabase.gd parses to 80 stages + secret, each 40x22
- project.godot carries the required application/package-adjacent settings
Exits non-zero on any failure.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
errors = []
warnings = []


def rel(p):
    return os.path.join(ROOT, p)


REQUIRED = [
    "project.godot", "README.md", "export_presets.cfg",
    "scenes/main/Main.tscn", "scenes/title/TitleScreen.tscn", "scenes/doors/DoorSelect.tscn",
    "scenes/game/Game.tscn", "scenes/game/Room.tscn", "scenes/game/Player.tscn",
    "scenes/game/Trap.tscn", "scenes/game/HUD.tscn", "scenes/game/TouchControls.tscn",
    "scripts/autoload/SaveManager.gd", "scripts/autoload/AudioManager.gd", "scripts/autoload/GameState.gd",
    "scripts/player/Player.gd", "scripts/player/PlayerVisual.gd",
    "scripts/game/Room.gd", "scripts/game/Game.gd", "scripts/game/Effects.gd",
    "scripts/traps/TrapBase.gd", "scripts/traps/CollapseFloor.gd", "scripts/traps/SlideSpike.gd",
    "scripts/traps/FakeDoor.gd", "scripts/traps/ReverseControls.gd", "scripts/traps/DropCeiling.gd",
    "scripts/traps/HideFloor.gd", "scripts/traps/ChaseSpike.gd", "scripts/traps/FallingBomb.gd",
    "scripts/traps/GravityFlip.gd", "scripts/traps/FakeSpike.gd", "scripts/traps/TeleportWall.gd",
    "scripts/traps/SpringPad.gd", "scripts/traps/DelaySpike.gd", "scripts/traps/ExplodeCoin.gd",
    "scripts/traps/BlinkFloor.gd", "scripts/levels/LevelData.gd", "scripts/levels/LevelDatabase.gd",
    "scripts/ui/TitleScreen.gd", "scripts/ui/DoorSelect.gd", "scripts/ui/HUD.gd",
    "scripts/ui/TouchControls.gd", "scripts/ui/SettingsMenu.gd",
    "data/levels/levels.json",
]
for p in REQUIRED:
    if not os.path.isfile(rel(p)):
        errors.append(f"missing required file: {p}")


def gd_files():
    out = []
    for dirpath, _dirs, files in os.walk(rel("scripts")):
        for f in files:
            if f.endswith(".gd"):
                out.append(os.path.join(dirpath, f))
    return sorted(out)


def strip_strings_comments(src):
    out = []
    i = 0
    n = len(src)
    state = None  # None, "'", '"', 'comment'
    while i < n:
        ch = src[i]
        if state == "comment":
            if ch == "\n":
                state = None
                out.append(ch)
            i += 1
            continue
        if state in ("'", '"'):
            if ch == "\\" and i + 1 < n:
                i += 2
                continue
            if ch == state:
                state = None
            if ch == "\n":
                out.append(ch)
            i += 1
            continue
        if ch == "#":
            state = "comment"
            i += 1
            continue
        if ch in ("'", '"'):
            state = ch
            i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


class_names = {}
for path in gd_files():
    name = os.path.relpath(path, ROOT)
    text = open(path).read()
    # indentation: leading whitespace must be tabs
    for ln, line in enumerate(text.split("\n"), 1):
        stripped = line.lstrip(" \t")
        lead = line[: len(line) - len(stripped)]
        if " " in lead:
            errors.append(f"{name}:{ln}: space indentation: {line[:60]!r}")
            break
    # bracket balance outside strings/comments
    clean = strip_strings_comments(text)
    depth = {"(": 0, "[": 0, "{": 0}
    pairs = {")": "(", "]": "[", "}": "{"}
    ok = True
    for ch in clean:
        if ch in depth:
            depth[ch] += 1
        elif ch in pairs:
            depth[pairs[ch]] -= 1
            if depth[pairs[ch]] < 0:
                ok = False
                break
    if not ok or any(v != 0 for v in depth.values()):
        errors.append(f"{name}: unbalanced brackets {depth}")
    # class_name uniqueness
    m = re.search(r"^class_name\s+(\w+)", text, re.M)
    if m:
        if m.group(1) in class_names:
            errors.append(f"duplicate class_name {m.group(1)} in {name} and {class_names[m.group(1)]}")
        class_names[m.group(1)] = name
    # preload paths
    for pm in re.finditer(r'preload\("res://([^"]+)"\)', text):
        if not os.path.isfile(rel(pm.group(1))):
            errors.append(f"{name}: preload missing file {pm.group(1)}")
    # obvious placeholder leftovers
    if "rest of code here" in text or "TODO" in text or "FIXME" in text:
        errors.append(f"{name}: contains placeholder/TODO")

# scene ext_resources resolve
for dirpath, _dirs, files in os.walk(rel("scenes")):
    for f in files:
        if not f.endswith(".tscn"):
            continue
        path = os.path.join(dirpath, f)
        text = open(path).read()
        nm = os.path.relpath(path, ROOT)
        for em in re.finditer(r'path="res://([^"]+)"', text):
            if not os.path.isfile(rel(em.group(1))):
                errors.append(f"{nm}: ext_resource missing {em.group(1)}")

# LevelDatabase parses to 80 + secret 40x22 stages
try:
    lvl_text = open(rel("scripts/levels/LevelDatabase.gd")).read()
    entries = re.findall(r'^\t("(?:[^"\\]|\\.)*"),$', lvl_text, re.M)
    if len(entries) != 80:
        errors.append(f"LevelDatabase.gd: expected 80 entries, found {len(entries)}")
    for e in entries:
        s = json.loads(e)
        lines = s.split("\n")
        if len(lines) != 23:
            errors.append(f"LevelDatabase.gd: entry has {len(lines)} lines (want header+22)")
            break
        if any(len(x) != 40 for x in lines[1:]):
            errors.append("LevelDatabase.gd: a map row is not 40 chars")
            break
    sm = re.search(r'const SECRET_TEXT := ("(?:[^"\\]|\\.)*")', lvl_text)
    if not sm:
        errors.append("LevelDatabase.gd: SECRET_TEXT missing")
    else:
        s = json.loads(sm.group(1))
        if len(s.split("\n")) != 23:
            errors.append("LevelDatabase.gd: secret stage malformed")
    data = json.load(open(rel("data/levels/levels.json")))
    if len(data["levels"]) != 80:
        errors.append("levels.json: expected 80 levels")
except Exception as exc:  # noqa: BLE001
    errors.append(f"level data checks crashed: {exc}")

# project.godot essentials
proj = open(rel("project.godot")).read() if os.path.isfile(rel("project.godot")) else ""
for needle in ['config/name="Trust Issues"', 'window/size/viewport_width=1280',
               'window/size/viewport_height=720', 'window/stretch/mode="canvas_items"',
               'window/stretch/aspect="keep"', 'renderer/rendering_method="mobile"',
               'SaveManager=', 'AudioManager=', 'GameState=']:
    if needle not in proj:
        errors.append(f"project.godot missing: {needle}")

exp = open(rel("export_presets.cfg")).read() if os.path.isfile(rel("export_presets.cfg")) else ""
for needle in ['name="Android"', 'com.kptyagi.trustissues', 'version/code=1',
               'version/name="1.0.0"', 'architectures/arm64-v8a=true', 'architectures/armeabi-v7a=true',
               'screen/immersive_mode=true']:
    if needle not in exp:
        errors.append(f"export_presets.cfg missing: {needle}")

print(f"checked {len(gd_files())} GDScript files, class_names: {sorted(class_names)}")
if warnings:
    print("WARNINGS:")
    for w in warnings:
        print("  -", w)
if errors:
    print(f"FAILED with {len(errors)} error(s):")
    for e in errors:
        print("  -", e)
    sys.exit(1)
print("ALL STATIC CHECKS PASSED")
