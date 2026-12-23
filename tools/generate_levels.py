#!/usr/bin/env python3
"""
Trust Issues - level generator + validator.

Generates:
  scripts/levels/LevelDatabase.gd   (80 stages + secret stage, as data)
  data/levels/levels.json           (same data, for tooling/inspection)

Every stage is built from left-to-right obstacle *segments* on a fixed
40x22 grid (1280x720 / 32px tiles). A segment is only used where its
traversal is known-good, so every generated room is clearable once the
pattern is known. A BFS reachability validator double-checks spawn ->
door (and spawn -> key) connectivity before anything is written.

Legend (see README.md):
  '#' solid      '.' empty     '^' spike        'D' door       'F' fake door
  'P' spawn P1   '2' spawn P2  'K' purple key   'C' coin       'e' explode coin
  '=' collapse   'b' blink     'h' hide floor   '~' moving platform
  'S' spring     's' fake spike 'd' delay spike 'L' slide spike mount
  'x' chase spike 'r' reverse zone 'v' gravity zone 'W' teleport-wall trigger
  'o' bomb spawner 't' bomb trigger 'T' drop-ceiling trigger 'g' drop slab
  'B' race sabotage button
Rows 0 = ceiling, 21 = floor surface row (its TOP, y=672, is where you walk).
"""
import json
import os
import sys

W, H = 40, 22
FLOOR = 21          # row index of the walking-surface tiles
WALK = 20           # row a walker stands in (above FLOOR)

# ---------------------------------------------------------------- builders
class Builder:
    def __init__(self):
        self.g = [['.'] * W for _ in range(H)]
        for c in range(W):
            self.g[0][c] = '#'
            self.g[FLOOR][c] = '#'
        for r in range(H):
            self.g[r][0] = '#'
            self.g[r][W - 1] = '#'
        self.set(2, WALK, 'P')
        self.set(4, WALK, '2')

    def set(self, c, r, ch):
        self.g[r][c] = ch

    def hline(self, c0, c1, r, ch):
        for c in range(c0, c1 + 1):
            self.g[r][c] = ch

    def rows(self):
        return [''.join(r) for r in self.g]


def seg_flat(b, x, w=2):
    return x + w


def seg_spikes(b, x, w):
    b.hline(x, x + w - 1, WALK, '^')
    return x + w


def seg_collapse(b, x, w=4):
    b.hline(x, x + w - 1, FLOOR, '=')
    return x + w


def seg_blink(b, x, w=4):
    b.hline(x, x + w - 1, FLOOR, 'b')
    return x + w


def seg_hide(b, x, w=5):
    b.hline(x, x + w - 1, FLOOR, 'h')
    return x + w


def seg_drop(b, x, w=6):
    b.set(x, WALK, 'T')                       # trigger plate
    b.hline(x + 2, x + 1 + w, FLOOR, '.')     # pit
    b.hline(x + 2, x + 1 + w, 16, 'g')        # slab hangs at row 16
    return x + 2 + w


def seg_slide_post(b, x):
    b.set(x + 2, WALK, 'L')                   # spike mount
    b.set(x + 3, WALK, '#')                   # post you can stand on
    return x + 4


def seg_reverse(b, x, w=4):
    b.hline(x, x + w - 1, WALK, 'r')
    return x + w


SEGS = {
    'flat':     lambda b, x, p: seg_flat(b, x, p),
    'spikes':   seg_spikes,
    'collapse': seg_collapse,
    'blink':    seg_blink,
    'hide':     seg_hide,
    'drop':     seg_drop,
    'slide':    lambda b, x, p: seg_slide_post(b, x),
    'reverse':  seg_reverse,
    'chase':    lambda b, x, p: (b.set(x + 4, WALK, 'x') or x + 5),
}


def seg_gravity(b, x, key_at=None):
    b.set(x, WALK, 'v')
    b.hline(x + 2, x + 5, WALK, '^')
    if key_at is not None:
        b.set(key_at, 1, 'K')                 # grabbed while ceiling-walking
    return x + 6


def seg_bomb(b, x):
    b.set(x, WALK, 't')
    b.set(x + 6, 1, 'o')
    return x + 8


def seg_teleport(b, x):
    b.set(x, WALK, 'W')
    return x + 3


def seg_spring(b, x, key_on_ledge=False):
    b.set(x, WALK, 'S')
    b.hline(x + 2, x + 7, FLOOR, '.')         # pit
    b.hline(x + 3, x + 11, 14, '#')           # high ledge
    if key_on_ledge:
        b.set(x + 10, 13, 'K')
    return x + 9                              # floor resumes at x+8; ledge overhead is fine


def seg_delay(b, x):
    b.set(x + 2, WALK, 'd')
    return x + 3


def seg_fakespike(b, x, w=2):
    b.hline(x, x + w - 1, WALK, 's')
    return x + w


def seg_fake_real(b, x):
    b.hline(x, x + 1, WALK, 's')
    b.set(x + 2, WALK, '^')
    return x + 3


def seg_explode(b, x):
    b.set(x + 2, WALK, 'e')
    return x + 3


def seg_coins(b, x):
    b.set(x, WALK, 'C')
    b.set(x + 2, WALK, 'C')
    return x + 3


def seg_step_coin(b, x):
    b.hline(x + 1, x + 3, WALK, '#')          # 1-tile step
    b.set(x + 2, 19, 'C')
    return x + 4


def seg_moving(b, x):
    b.hline(x + 1, x + 6, FLOOR, '.')         # pit
    b.hline(x + 1, x + 3, WALK, '~')          # platform (moves +-2 tiles)
    return x + 7


def seg_sabotage(b, x):
    b.set(x + 1, WALK, 'B')
    return x + 3


SEG_FUNCS = {
    'gravity': seg_gravity, 'bomb': lambda b, x, p: seg_bomb(b, x),
    'teleport': lambda b, x, p: seg_teleport(b, x),
    'spring': lambda b, x, p: seg_spring(b, x),
    'delay': lambda b, x, p: seg_delay(b, x),
    'fakespike': seg_fakespike,
    'fake_real': lambda b, x, p: seg_fake_real(b, x),
    'explode': lambda b, x, p: seg_explode(b, x),
    'coins': lambda b, x, p: seg_coins(b, x),
    'step_coin': lambda b, x, p: seg_step_coin(b, x),
    'moving': lambda b, x, p: seg_moving(b, x),
    'sabotage': lambda b, x, p: seg_sabotage(b, x),
}

# ------------------------------------------------------------- secret keys
# (door, stage) -> (key_id, placement)
KEYS = {
    (1, 3):  (1, 'stairs_left'),
    (3, 2):  (2, 'fake_step'),
    (5, 4):  (3, 'stairs_left'),
    (7, 1):  (4, 'step_left_small'),
    (9, 3):  (5, 'gravity_ceiling'),
    (11, 2): (6, 'stairs_left'),
    (12, 4): (7, 'spring_ledge'),
    (14, 5): (8, 'door_step'),
    (16, 2): (9, 'door_stairs'),
    (16, 5): (10, 'fake_stairs'),
}


def place_key(b, kind, door, stage, fake_x, meta):
    if kind == 'stairs_left':
        b.set(1, 20, '#'); b.set(2, 19, '#'); b.set(3, 18, '#'); b.set(3, 17, 'K')
    elif kind == 'step_left_small':
        b.set(1, 20, '#'); b.set(1, 19, 'K')
    elif kind == 'door_step':
        b.set(35, 20, '#'); b.set(35, 19, 'K')
    elif kind == 'door_stairs':
        b.set(35, 20, '#'); b.set(36, 19, '#'); b.set(36, 18, 'K')
    elif kind == 'fake_step':
        b.set(fake_x - 2, 20, '#'); b.set(fake_x - 2, 19, 'K')
    elif kind == 'fake_stairs':
        b.set(fake_x - 3, 20, '#'); b.set(fake_x - 2, 19, '#'); b.set(fake_x - 2, 18, 'K')
    elif kind == 'gravity_ceiling':
        pass  # handled inside seg_gravity via key_at
    elif kind == 'spring_ledge':
        pass  # handled inside seg_spring via key_on_ledge
    else:
        raise ValueError('unknown key placement ' + kind)


# ------------------------------------------------------------------- plans
# Each stage: list of (segment, param). Doors 1-3 teach one trap; 4-14
# introduce one new trap each (+ earlier traps beside it); 15 mixes three;
# 16 mixes four and escalates. Stage 5 of every door is the boss mix.
PLANS = {
    1: [[('collapse', 4), ('spikes', 1)],
        [('spikes', 2), ('collapse', 4), ('coins', 0)],
        [('collapse', 5), ('spikes', 2)],
        [('collapse', 4), ('collapse', 4), ('spikes', 1)],
        [('spikes', 2), ('collapse', 5), ('spikes', 2), ('collapse', 4)]],
    2: [[('slide', 0), ('spikes', 1)],
        [('spikes', 2), ('slide', 0), ('coins', 0)],
        [('slide', 0), ('slide', 0), ('spikes', 2)],
        [('slide', 0), ('spikes', 3), ('slide', 0)],
        [('slide', 0), ('spikes', 2), ('slide', 0), ('spikes', 1)]],
    3: [[('spikes', 1)],
        [('collapse', 4)],
        [('spikes', 2), ('slide', 0)],
        [('collapse', 4), ('slide', 0)],
        [('spikes', 2), ('collapse', 4), ('slide', 0)]],
    4: [[('reverse', 4), ('spikes', 1)],
        [('spikes', 1), ('reverse', 5), ('collapse', 4)],
        [('reverse', 4), ('slide', 0)],
        [('spikes', 2), ('reverse', 4), ('collapse', 4)],
        [('reverse', 5), ('collapse', 4), ('slide', 0), ('spikes', 2)]],
    5: [[('drop', 6)],
        [('spikes', 2), ('drop', 6), ('coins', 0)],
        [('drop', 6), ('collapse', 4)],
        [('drop', 6), ('spikes', 2), ('drop', 6)],
        [('drop', 6), ('slide', 0), ('spikes', 2), ('drop', 6)]],
    6: [[('hide', 5), ('spikes', 1)],
        [('spikes', 2), ('hide', 5), ('coins', 0)],
        [('hide', 5), ('collapse', 4)],
        [('hide', 6), ('spikes', 2), ('slide', 0)],
        [('hide', 5), ('spikes', 2), ('hide', 5), ('slide', 0)]],
    7: [[('chase', 0), ('spikes', 1)],
        [('spikes', 2), ('chase', 0), ('coins', 0)],
        [('chase', 0), ('collapse', 4)],
        [('spikes', 1), ('chase', 0), ('chase', 0)],
        [('chase', 0), ('spikes', 2), ('slide', 0), ('chase', 0)]],
    8: [[('bomb', 0)],
        [('spikes', 1), ('bomb', 0), ('coins', 0)],
        [('bomb', 0), ('collapse', 4)],
        [('bomb', 0), ('spikes', 2), ('bomb', 0)],
        [('spikes', 2), ('bomb', 0), ('slide', 0), ('bomb', 0)]],
    9: [[('gravity', 0)],
        [('gravity', 0), ('spikes', 1)],
        [('gravity', 0), ('collapse', 4)],
        [('spikes', 1), ('gravity', 0), ('slide', 0)],
        [('gravity', 0), ('spikes', 2), ('gravity', 0), ('collapse', 4)]],
    10: [[('fakespike', 2), ('spikes', 1)],
         [('delay', 0), ('spikes', 2)],
         [('fake_real', 0), ('delay', 0), ('coins', 0)],
         [('spikes', 2), ('delay', 0), ('fakespike', 3), ('slide', 0)],
         [('delay', 0), ('spikes', 3), ('fake_real', 0), ('chase', 0)]],
    11: [[('teleport', 0), ('spikes', 1)],
         [('spikes', 2), ('teleport', 0), ('coins', 0)],
         [('teleport', 0), ('collapse', 4)],
         [('teleport', 0), ('slide', 0), ('moving', 0)],
         [('spikes', 2), ('teleport', 0), ('collapse', 4), ('teleport', 0)]],
    12: [[('spring', 0), ('coins', 0)],
         [('spikes', 1), ('spring', 0), ('spikes', 1)],
         [('spring', 0), ('slide', 0)],
         [('spring', 0), ('collapse', 4), ('spring', 0)],
         [('spring', 0), ('spikes', 2), ('slide', 0), ('spring', 0)]],
    13: [[('explode', 0), ('spikes', 1)],
         [('step_coin', 0), ('explode', 0), ('collapse', 4)],
         [('spikes', 2), ('explode', 0), ('slide', 0)],
         [('explode', 0), ('hide', 5), ('spikes', 1)],
         [('explode', 0), ('fake_real', 0), ('chase', 0), ('explode', 0)]],
    14: [[('blink', 4), ('spikes', 1)],
         [('spikes', 2), ('blink', 4), ('coins', 0)],
         [('blink', 4), ('collapse', 4)],
         [('blink', 4), ('spikes', 2), ('blink', 4)],
         [('blink', 4), ('slide', 0), ('blink', 4), ('spikes', 2)]],
    15: [[('reverse', 4), ('gravity', 0)],
         [('bomb', 0), ('chase', 0), ('collapse', 4)],
         [('gravity', 0), ('blink', 4), ('slide', 0)],
         [('reverse', 4), ('teleport', 0), ('explode', 0)],
         [('chase', 0), ('gravity', 0), ('blink', 4), ('slide', 0), ('spikes', 2)]],
    16: [[('drop', 6), ('reverse', 4), ('chase', 0)],
         [('spring', 0), ('blink', 4), ('bomb', 0)],
         [('gravity', 0), ('explode', 0), ('teleport', 0), ('slide', 0)],
         [('hide', 5), ('chase', 0), ('delay', 0), ('fakespike', 2), ('drop', 6)],
         [('collapse', 4), ('slide', 0), ('gravity', 0), ('blink', 4), ('chase', 0)]],
}

TITLES = {
    1: ['MIND THE GAP', 'KEEP MOVING', 'TRUST NOTHING', 'DOUBLE TROUBLE', 'THE LONG WAY DOWN'],
    2: ['KNOCK KNOCK', 'WALL FLOWER', 'TWICE SHY', 'THE GAUNTLET', 'SPEAR TOSS'],
    3: ['ONE OF THESE DOORS', 'DEJA VU', 'LEFT OR RIGHT?', 'GUESS AGAIN', 'THE REAL ONE'],
    4: ['BACKWARDS DAY', 'OPPOSITE DAY', 'WRONG WAY', 'MIRROR WORLD', 'LEFT IS RIGHT'],
    5: ['HEADS UP', 'MIND THE CEILING', 'BRIDGE WORK', 'DOUBLE DROP', 'SKYFALL'],
    6: ['INVISIBLE FLOOR', 'WALK OF FAITH', 'NOTHING TO SEE', 'GHOST FLOOR', 'NOW YOU SEE IT'],
    7: ['RUN', 'IT ONLY GETS WORSE', 'STICKY SITUATION', 'TAG, YOU\'RE IT', 'ROUND AND ROUND'],
    8: ['BOMB SQUAD', 'LONG FUSE', 'STAND STILL', 'TWO BOMBS', 'BOOM TOWN'],
    9: ['UP IS DOWN', 'CEILING FANS', 'GRAVITY OPTIONAL', 'FALLING UP', 'INVERSION'],
    10: ['FAKE OUT', 'AFTER YOU', 'BOY WHO CRIED SPIKE', 'HESITATION', 'CRY WOLF'],
    11: ['BRICK WALL', 'OUTTA NOWHERE', 'NOWHERE TO GO', 'WALL TO WALL', 'DEAD END?'],
    12: ['BOING', 'TOO HIGH', 'HEADROOM', 'SPRING BREAK', 'ORBITAL'],
    13: ['CHANGE IS BAD', 'GREED', 'FREE COIN?', 'LEAVE IT', 'MINT CONDITION'],
    14: ['NOW YOU DON\'T', 'BLINK', 'RHYTHM SECTION', 'STROBE', 'PHASES'],
    15: ['REMIX', 'OLD FRIENDS', 'COMBO BREAKER', 'EVERYTHING CHANGES', 'REMIX PANIC'],
    16: ['FINAL EXAM', 'GRADUATION', 'HONORS CLASS', 'THESIS DEFENSE', 'THE BIG LIE'],
}

HINTS = {
    1: 'Floor vanishes behind you. Keep moving.',
    2: 'That wall is armed. Bait it, then go.',
    3: 'Two doors. One is lying. Jump the first one.',
    4: 'Controls will swap. Press opposite.',
    5: 'Cross the trigger, then WAIT for the bridge.',
    6: 'The floor is there. Probably.',
    7: 'Jump over it. Do not let it catch you.',
    8: 'When the shadow appears on the floor: STOP.',
    9: 'Gravity flips. Walk on the ceiling over the spikes.',
    10: 'Not every spike is real. Not every pause is safe.',
    11: 'A wall will appear. Jump it or wait it out.',
    12: 'Hold toward the ledge while you fly.',
    13: 'Some coins bite back. Jump over the wrong ones.',
    14: 'Blink floor: start on a full "on" phase, then run+jump.',
    15: 'Everything you learned. Combined.',
    16: 'No new lies. Just all the old ones at once.',
}

FAKE_DOOR_STAGES = {(3, s) for s in range(1, 6)} | {(16, 5)}
SLIDE_GUARD_STAGES = {(2, 5), (16, 3)}


def apply_segment(b, name, param, door, stage, seg_index):
    if name in SEGS:
        fn = SEGS[name]
        if name in ('spikes', 'collapse', 'blink', 'hide', 'drop', 'reverse'):
            return fn(b, apply_segment.x, param)
        return fn(b, apply_segment.x, param)
    if name == 'gravity':
        key_at = None
        if (door, stage) == (9, 3) and seg_index == 0:
            key_at = apply_segment.x + 3
        return seg_gravity(b, apply_segment.x, key_at)
    if name == 'spring':
        kol = ((door, stage) == (12, 4) and seg_index == 0)
        return seg_spring(b, apply_segment.x, kol)
    fn = SEG_FUNCS[name]
    return fn(b, apply_segment.x, param)


def build_stage(door, stage):
    b = Builder()
    x = 5
    plan = PLANS[door][stage - 1]
    sabotage = 0
    fake_x = 0
    for i, (name, param) in enumerate(plan):
        apply_segment.x = x
        x = apply_segment(b, name, param, door, stage, i)
        x += 1  # 1 tile of safe floor between segments
    # Race sabotage button on quiet stages (only fires in 2P race mode).
    if (door * 5 + stage) % 2 == 0 and x <= 31 and (door, stage) not in FAKE_DOOR_STAGES:
        x = seg_sabotage(b, x + 1)
        sabotage = 1
        x += 1
    # Fake door sits 3 tiles before the real door.
    if (door, stage) in FAKE_DOOR_STAGES:
        fake_x = 34 if (door, stage) != (16, 5) else 35
        assert x <= fake_x - 2, f'D{door}S{stage}: segments end at {x}, fake door at {fake_x}'
        b.set(fake_x, 19, 'F')
        b.set(fake_x, 18, 'F')
    # Slide-spike guarding the real door.
    slide_guard = 0
    if (door, stage) in SLIDE_GUARD_STAGES:
        b.set(38, WALK, 'L')
        slide_guard = 1
    # The real door.
    b.set(37, 19, 'D')
    b.set(37, 18, 'D')
    # Secret purple key.
    key_id, key_kind = KEYS.get((door, stage), (0, ''))
    if key_id:
        if key_kind == 'fake_step':
            place_key(b, key_kind, door, stage, fake_x, None)
        elif key_kind == 'fake_stairs':
            place_key(b, key_kind, door, stage, fake_x, None)
        else:
            place_key(b, key_kind, door, stage, fake_x, None)
    title = TITLES[door][stage - 1]
    hint = HINTS[door]
    meta = (door, stage, title, hint, key_id, fake_x, slide_guard, sabotage)
    return b, meta


def build_secret():
    """Stage 81: the double-purple-door finale. Uses only known-good segments."""
    b = Builder()
    x = 5
    for name, param in [('spring', 0), ('gravity', 0), ('blink', 4), ('slide', 0), ('chase', 0)]:
        apply_segment.x = x
        x = apply_segment(b, name, param, 17, 1, 0)
        x += 1
    b.set(37, 19, 'D')
    b.set(37, 18, 'D')
    meta = (17, 1, 'THE TRUST', 'You knew all of this. Walk through.', 0, 0, 0, 0)
    return b, meta


# -------------------------------------------------------------- validation
SOLID = {'#'}
SURFACE = {'#', '=', 'b', 'h'}   # standable tops (dynamic floors count)
BLOCKING = {'#', 'g'}            # cells the body cannot enter (g = hanging slab, avoid)


def validate(b, meta, label):
    door, stage = meta[0], meta[1]
    rows = b.rows()
    errors = []
    assert len(rows) == H and all(len(r) == W for r in rows), label + ': bad dimensions'
    assert rows[0] == '#' * W and rows[H - 1][0] == '#' and rows[H - 1][W - 1] == '#', label + ': border broken'
    if rows[WALK][2] != 'P':
        errors.append(f'{label}: spawn missing')
    if 'D' not in ''.join(rows):
        errors.append(f'{label}: door missing')
    if meta[5]:  # fake door
        if rows[19][meta[5]] != 'F':
            errors.append(f'{label}: fake door missing')

    # Permissive BFS over "feet cells" (c, r) = cell the feet occupy.
    # Moves: walk sideways, jump up<=2 across<=3, fall any depth, plus the
    # two scripted specials (spring launch, gravity ceiling walk).
    def standable(c, r):
        """Can feet rest at cell (c,r)? Surface below, or ceiling above (flip)."""
        if not (0 <= c < W and 0 <= r < H):
            return False
        if rows[r][c] in BLOCKING or rows[r][c] in ('^', 's', 'd', 'e'):
            return False
        below = rows[r + 1][c] if r + 1 < H else '.'
        above = rows[r - 1][c] if r - 1 >= 0 else '.'
        if below in SURFACE or below == '~' or above == '#':
            return True
        # a dropped slab ('g' in this column) lands in the pit as a bridge
        return below == '.' and any(rows[rr][c] == 'g' for rr in range(H))

    seen = set()          # every cell the body can occupy (airborne included)
    standing = set()      # subset where feet can rest
    stack = [(2, WALK)]
    springs = [(c, WALK) for c in range(W) if rows[WALK][c] == 'S']
    gravs = [c for c in range(W) if rows[WALK][c] == 'v']
    while stack:
        c, r = stack.pop()
        if (c, r) in seen or not (0 <= c < W and 0 <= r < H):
            continue
        if rows[r][c] in BLOCKING:
            continue
        seen.add((c, r))
        if standable(c, r):
            standing.add((c, r))
        # walk / jump only originate from a standing node; falling continues freely
        if (c, r) in standing:
            for dc in (-1, 1):
                stack.append((c + dc, r))
                # jump: up 2, across up to 3, then fall
                for up in (1, 2):
                    for across in (1, 2, 3):
                        nc, nr = c + dc * across, r - up
                        if 0 <= nc < W and 0 <= nr < H and rows[nr][nc] not in BLOCKING:
                            stack.append((nc, nr))
        # fall straight down / diagonally one cell
        for dc in (0, -1, 1):
            stack.append((c + dc, r + 1))
        # spring: launch ~10 tiles up, drift +-11 cols, land on ledge/floor
        if (c, r) in standing and rows[r][c] == 'S':
            for nc in range(c - 2, c + 12):
                for nr in range(9, WALK + 1):
                    stack.append((nc, nr))
        # drop-ceiling: bait the slab, it lands in the pit as a bridge
        if (c, r) in standing:
            for tc in range(W):
                if rows[WALK][tc] == 'T' and tc <= c <= tc + 1:
                    pc = tc + 2
                    while pc < W and rows[FLOOR][pc] == '.':
                        stack.append((pc, WALK))
                        pc += 1
        # gravity: from 'v' column, ceiling walk row 1 across the spike strip
        for gc in gravs:
            if abs(c - gc) <= 1:
                for nc in range(gc, gc + 8):
                    stack.append((nc, 1))
                stack.append((gc + 7, WALK))

    def reached(chars):
        for r in range(H):
            for c in range(W):
                if rows[r][c] in chars:
                    # target cell, or the cell a body standing beside it occupies
                    if (c, r) in seen or (c, r - 1) in seen or (c, r + 1) in seen or \
                       (c - 1, r) in seen or (c + 1, r) in seen:
                        return True
        return False

    if not reached({'D'}):
        errors.append(f'{label}: door UNREACHABLE in BFS')
    if meta[4] and not reached({'K'}):
        errors.append(f'{label}: key {meta[4]} UNREACHABLE in BFS')
    return errors


# ------------------------------------------------------------------- output
def header_line(meta):
    door, stage, title, hint, key_id, fake_x, slide_guard, sabotage = meta
    return '|'.join(str(v) for v in (door, stage, title, hint, key_id, fake_x, slide_guard, sabotage))


def main():
    levels = []
    errors = []
    for door in range(1, 17):
        for stage in range(1, 6):
            b, meta = build_stage(door, stage)
            errors += validate(b, meta, f'D{door}S{stage}')
            levels.append({'meta': meta, 'map': b.rows()})
    b, meta = build_secret()
    errors += validate(b, meta, 'SECRET')
    secret = {'meta': meta, 'map': b.rows()}

    # Every trap type must be reachable somewhere.
    joined = '\n'.join('\n'.join(l['map']) for l in levels)
    required = {'=': 'collapse', 'L': 'slide_spike', 'F': 'fake_door', 'r': 'reverse',
                'g': 'drop_ceiling', 'h': 'hide_floor', 'x': 'chase_spike', 'o': 'falling_bomb',
                'v': 'gravity_flip', 's': 'fake_spike', 'W': 'teleport_wall', 'S': 'spring_pad',
                'd': 'delay_spike', 'e': 'explode_coin', 'b': 'blink_floor', '~': 'moving_platform'}
    for ch, name in required.items():
        if ch not in joined:
            errors.append(f'trap type {name} ({ch!r}) never used')

    key_ids = sorted(l['meta'][4] for l in levels if l['meta'][4])
    if key_ids != list(range(1, 11)):
        errors.append(f'key ids wrong: {key_ids}')

    if errors:
        print('VALIDATION FAILED:')
        for e in errors:
            print('  -', e)
        sys.exit(1)

    entries = []
    for l in levels:
        entries.append(header_line(l['meta']) + '\n' + '\n'.join(l['map']))
    secret_entry = header_line(secret['meta']) + '\n' + '\n'.join(secret['map'])

    gd = []
    gd.append('class_name LevelDatabase')
    gd.append('extends RefCounted')
    gd.append('## Trust Issues - all 80 stages + secret stage, stored as DATA.')
    gd.append('## Header per entry: door|stage|title|hint|key_id|fake_door_x|slide_guard|sabotage')
    gd.append('## Generated by tools/generate_levels.py - do not edit by hand.')
    gd.append('## Legend: # solid . empty ^ spike D door F fake-door P spawn 2 P2-spawn K key')
    gd.append('## C coin e explode-coin = collapse b blink h hide-floor ~ moving-platform')
    gd.append('## S spring s fake-spike d delay-spike L slide-spike x chase-spike o bomb-spawner')
    gd.append('## t bomb-trigger T drop-trigger g drop-slab r reverse v gravity W teleport B sabotage-btn')
    gd.append('')
    gd.append('const SECRET_TEXT := ' + json.dumps(secret_entry))
    gd.append('')
    gd.append('const LEVEL_TEXTS: Array[String] = [')
    for e in entries:
        gd.append('\t' + json.dumps(e) + ',')
    gd.append(']')
    gd.append('')
    gd.append('static var _cache: Array = []')
    gd.append('')
    gd.append('static func _ensure() -> void:')
    gd.append('\tif _cache.size() > 0:')
    gd.append('\t\treturn')
    gd.append('\tfor text in LEVEL_TEXTS:')
    gd.append('\t\t_cache.append(LevelData.from_text(text))')
    gd.append('')
    gd.append('static func get_all() -> Array:')
    gd.append('\t_ensure()')
    gd.append('\treturn _cache.duplicate()')
    gd.append('')
    gd.append('static func total_stages() -> int:')
    gd.append('\treturn LEVEL_TEXTS.size()')
    gd.append('')
    gd.append('static func get_level(door_number: int, stage_number: int) -> LevelData:')
    gd.append('\tif door_number == 17:')
    gd.append('\t\treturn LevelData.from_text(SECRET_TEXT)')
    gd.append('\t_ensure()')
    gd.append('\tvar idx := (door_number - 1) * 5 + (stage_number - 1)')
    gd.append('\tif idx < 0 or idx >= _cache.size():')
    gd.append('\t\treturn _cache[0]')
    gd.append('\treturn _cache[idx]')
    gd.append('')
    gd.append('static func key_levels() -> Array:')
    gd.append('\t_ensure()')
    gd.append('\tvar out: Array = []')
    gd.append('\tfor lv in _cache:')
    gd.append('\t\tif lv.key_id > 0:')
    gd.append('\t\t\tout.append(lv)')
    gd.append('\treturn out')
    gd.append('')
    gd.append('static func secret_level() -> LevelData:')
    gd.append('\treturn LevelData.from_text(SECRET_TEXT)')

    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out_gd = os.path.join(root, 'scripts', 'levels', 'LevelDatabase.gd')
    with open(out_gd, 'w') as f:
        f.write('\n'.join(gd) + '\n')

    os.makedirs(os.path.join(root, 'data', 'levels'), exist_ok=True)
    data = {'levels': [{'door': l['meta'][0], 'stage': l['meta'][1], 'title': l['meta'][2],
                         'hint': l['meta'][3], 'key_id': l['meta'][4],
                         'fake_door_x': l['meta'][5], 'slide_guard': l['meta'][6],
                         'sabotage': l['meta'][7], 'map': l['map']} for l in levels],
            'secret': {'door': 17, 'stage': 1, 'title': secret['meta'][2],
                       'hint': secret['meta'][3], 'map': secret['map']}}
    with open(os.path.join(root, 'data', 'levels', 'levels.json'), 'w') as f:
        json.dump(data, f, indent=1)

    print(f'OK: {len(levels)} stages + secret generated. Keys: {key_ids}')
    print(f'  wrote {out_gd}')
    print('  wrote data/levels/levels.json')


if __name__ == '__main__':
    main()
