package com.kptyagi.trustissues

import android.graphics.RectF
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sign
import kotlin.math.sin

/**
 * Trust Issues engine (native Kotlin port of the Godot version).
 *
 * Design rule for this port: traps have NO visual tells. Fake spikes look
 * exactly like real ones, hidden floors draw nothing, fake doors look
 * identical to the real door, delay spikes and explode coins are
 * indistinguishable from safe ground/coins, and trigger zones (reverse,
 * gravity, teleport, bombs) give no warning at all. The only way to learn
 * a room is to die in it - respawn is instant, so that is the lesson.
 * After a trap has fired, its visible effect (falling slab, flying bomb,
 * extended spike) of course renders normally.
 *
 * Physics numbers are identical to the Godot spec: run 190, accel 2400,
 * friction 3000, gravity 1400, max fall 700, jump 430 with 40% release
 * cut, coyote 0.10s, jump buffer 0.10s, dt capped at 1/30s.
 */

object Cfg {
    const val TILE = 32f
    const val LW = 1280f
    const val LH = 720f
    const val FLOOR_TOP = 672f
    const val RUN = 190f
    const val ACCEL = 2400f
    const val FRICTION = 3000f
    const val GRAV = 1400f
    const val MAX_FALL = 700f
    const val JUMP = 430f
    const val SPRING = 980f
}

class Particle(
    var x: Float, var y: Float, var vx: Float, var vy: Float,
    var life: Float, val maxLife: Float, val size: Float,
    val color: Int, val grav: Float
)

class PlayerState(val idx: Int) {
    var x = 80f
    var y = 660f
    var vx = 0f
    var vy = 0f
    var onFloor = false
    var coyote = 0f
    var jumpBuf = 0f
    var prevJump = false
    var jumpCutDone = false
    var gravityDir = 1
    var gravFlipT = 0f
    var reverseT = 0f
    var facing = 1f
    var dead = false
    var frozen = false
    var respawnT = 0f
    var runPhase = 0f
    var squashT = 0f
    var stretchT = 0f
    var touchL = false
    var touchR = false
    var touchJ = false

    fun bottom(): Float = y + 10f
    fun rect(): RectF = RectF(x - 7f, y - 10f, x + 7f, y + 10f)
}

class CollapseTile(val col: Int, val row: Int) {
    var state = 0 // 0 idle, 1 shaking-countdown, 2 gone
    var timer = 0f
    fun rect(): RectF = RectF(col * 32f, row * 32f, col * 32f + 32f, row * 32f + 32f)
    fun centerX(): Float = col * 32f + 16f
}

class BlinkSeg(val c0: Int, val c1: Int, val row: Int) {
    var on = true
    var phaseT = 0f
    fun rect(): RectF = RectF(c0 * 32f, row * 32f, (c1 + 1) * 32f, row * 32f + 32f)
}

class HideTile(val col: Int, val row: Int) {
    var revealed = false
    fun rect(): RectF = RectF(col * 32f, row * 32f, col * 32f + 32f, row * 32f + 32f)
}

class DropSlab(var cx: Float, val w: Float, var cy: Float, val triggerX: Float) {
    var state = 0 // 0 hanging, 1 falling, 2 landed (bridge)
    var vy = 0f
    fun rect(): RectF = RectF(cx - w / 2f, cy - 16f, cx + w / 2f, cy + 16f)
}

class MovingPlat(val baseCx: Float, val topY: Float, val w: Float) {
    var curX = baseCx
    var dx = 0f
    fun rect(): RectF = RectF(curX - w / 2f, topY, curX + w / 2f, topY + 14f)
}

class SlideTrap(val mx: Float, val my: Float, val dir: Int, val dist: Float, val extLen: Float) {
    var state = 0 // 0 idle, 1 extended, 2 retracting, 3 cooldown
    var len = 6f
    var timer = 0f
    fun bladeRect(): RectF {
        return if (dir < 0) RectF(mx - len, my - 3f, mx, my + 15f)
        else RectF(mx, my - 3f, mx + len, my + 15f)
    }
}

class ChaseBall(var x: Float, var y: Float) {
    var state = 0 // 0 sleeping, 1 arming, 2 rolling, 3 done
    var timer = 0f
    var vx = 0f
    var angle = 0f
}

class BombSpawner(val sx: Float, val sy: Float, val triggerX: Float) {
    var state = 0 // 0 waiting, 1 falling, 2 exploded
    var bx = 0f
    var by = 0f
    var vx = 0f
    var vy = 0f
}

class SabBomb(var x: Float, var y: Float, var vx: Float, var vy: Float, val targetIdx: Int)

class SabButton(val cx: Float) {
    var cooldown = 0f
    var holdT = 0f
    var holder = -1
    val bombs = mutableListOf<SabBomb>()
}

class DelayTrap(val cx: Float, val bottom: Float) {
    var state = 0 // 0 hidden, 1 armed, 2 extended, 3 spent
    var timer = 0f
    var ext = 0f
}

class SpringPad(val cx: Float, val bottom: Float) {
    var cooldown = 0f
    var compress = 0f
}

class TeleportTrap(val triggerCx: Float) {
    var state = 0 // 0 waiting, 1 wall up, 2 gone
    var timer = 0f
    var wallCx = 0f
    fun wallRect(): RectF = RectF(wallCx - 32f, Cfg.FLOOR_TOP - 56f, wallCx + 32f, Cfg.FLOOR_TOP)
}

class ZoneTrap(val x0: Float, val y0: Float, val w: Float, val h: Float) {
    var fired = false
    fun rect(): RectF = RectF(x0, y0, x0 + w, y0 + h)
}

class SpikeRect(val left: Float, val bottom: Float) {
    fun hitRect(): RectF = RectF(left + 6f, bottom - 14f, left + 26f, bottom)
    fun drawLeft(): Float = left
}

class CoinItem(val x: Float, val y: Float, val explode: Boolean) {
    var taken = false
    var dead = false
}

class RoomState(val level: Level) {
    var time = 0f
    val solidStatic = BooleanArray(40 * 22)
    val collapseTiles = mutableListOf<CollapseTile>()
    val blinkSegs = mutableListOf<BlinkSeg>()
    val hideTiles = mutableListOf<HideTile>()
    val dropSlabs = mutableListOf<DropSlab>()
    val platforms = mutableListOf<MovingPlat>()
    val slides = mutableListOf<SlideTrap>()
    val chaseBalls = mutableListOf<ChaseBall>()
    val bombSpawners = mutableListOf<BombSpawner>()
    val sabButtons = mutableListOf<SabButton>()
    val delays = mutableListOf<DelayTrap>()
    val springs = mutableListOf<SpringPad>()
    val teleports = mutableListOf<TeleportTrap>()
    val reverseZones = mutableListOf<ZoneTrap>()
    val gravityZones = mutableListOf<ZoneTrap>()
    val spikes = mutableListOf<SpikeRect>()
    val fakeSpikes = mutableListOf<SpikeRect>()
    val coins = mutableListOf<CoinItem>()
    var doorX = -1f
    var fakeDoorX = -1f
    var keyX = -1f
    var keyY = -1f
    var keyTaken = false
    var spawn1 = Pair(80f, Cfg.FLOOR_TOP - 10f)
    var spawn2 = Pair(116f, Cfg.FLOOR_TOP - 10f)

    fun isStaticSolid(col: Int, row: Int): Boolean {
        if (col < 0 || col >= 40 || row < 0 || row >= 22) return false
        return solidStatic[row * 40 + col]
    }

    fun dynamicRects(): List<RectF> {
        val out = mutableListOf<RectF>()
        for (t in collapseTiles) if (t.state < 2) out.add(t.rect())
        for (s in blinkSegs) if (s.on) out.add(s.rect())
        for (t in hideTiles) out.add(t.rect())
        for (s in dropSlabs) out.add(s.rect())
        for (t in teleports) if (t.state == 1) out.add(t.wallRect())
        for (p in platforms) out.add(p.rect())
        return out
    }

    init {
        val lv = level
        // trigger columns first (for paired bomb/drop traps)
        val tCenters = mutableListOf<Float>()
        val bigTCenters = mutableListOf<Float>()
        for (r in 0 until 22) for (c in 0 until 40) {
            val ch = lv.cellAt(c, r)
            if (ch == 't') tCenters.add(c * 32f + 16f)
            if (ch == 'T') bigTCenters.add(c * 32f + 16f)
        }
        tCenters.sort()
        bigTCenters.sort()

        // static grid + single-cell objects
        for (r in 0 until 22) {
            for (c in 0 until 40) {
                val ch = lv.cellAt(c, r)
                val cx = c * 32f + 16f
                val cy = r * 32f + 16f
                val bottom = (r + 1) * 32f
                when (ch) {
                    '#' -> solidStatic[r * 40 + c] = true
                    '=' -> collapseTiles.add(CollapseTile(c, r))
                    'P' -> spawn1 = Pair(cx, bottom - 10f)
                    '2' -> spawn2 = Pair(cx, bottom - 10f)
                    'D' -> if (doorX < 0f) doorX = cx
                    'F' -> if (fakeDoorX < 0f) fakeDoorX = cx
                    '^' -> spikes.add(SpikeRect(c * 32f, bottom))
                    'd' -> delays.add(DelayTrap(cx, bottom))
                    'S' -> springs.add(SpringPad(cx, bottom))
                    'C' -> coins.add(CoinItem(cx, cy, false))
                    'e' -> coins.add(CoinItem(cx, cy, true))
                    'K' -> { keyX = cx; keyY = cy }
                    'L' -> {
                        val guard = c >= 38
                        slides.add(SlideTrap(cx, cy, -1, if (guard) 95f else 70f, if (guard) 58f else 78f))
                    }
                    'x' -> chaseBalls.add(ChaseBall(cx, bottom - 15f))
                    'o' -> {
                        var trig = cx - 96f
                        for (tx in tCenters) if (tx <= cx) trig = tx
                        bombSpawners.add(BombSpawner(cx, cy, trig))
                    }
                    'v' -> gravityZones.add(ZoneTrap(c * 32f, 0f, 32f, Cfg.LH))
                    'W' -> teleports.add(TeleportTrap(cx))
                    'B' -> sabButtons.add(SabButton(cx))
                }
            }
        }
        // fake spikes (drawn identically to real spikes, no hazard)
        for (run in runsOf('s')) {
            for (c in run.second..run.third) {
                fakeSpikes.add(SpikeRect(c * 32f, (run.first + 1) * 32f))
            }
        }
        // blink segments
        for (run in runsOf('b')) blinkSegs.add(BlinkSeg(run.second, run.third, run.first))
        // hidden floor tiles (solid, invisible until stepped on)
        for (run in runsOf('h')) {
            for (c in run.second..run.third) hideTiles.add(HideTile(c, run.first))
        }
        // drop slabs paired with T triggers by x order
        val dropRuns = runsOf('g').sortedBy { it.second }
        for (i in dropRuns.indices) {
            val run = dropRuns[i]
            val n = run.third - run.second + 1
            val cx = (run.second + run.third + 1) * 16f
            val cy = run.first * 32f + 16f
            val trig = if (i < bigTCenters.size) bigTCenters[i] else cx - n * 16f - 64f
            dropSlabs.add(DropSlab(cx, n * 32f, cy, trig))
        }
        // moving platforms
        for (run in runsOf('~')) {
            val n = run.third - run.second + 1
            val cx = (run.second + run.third + 1) * 16f
            platforms.add(MovingPlat(cx, run.first * 32f, n * 32f))
        }
        // reverse zones
        for (run in runsOf('r')) {
            val n = run.third - run.second + 1
            reverseZones.add(ZoneTrap(run.second * 32f, Cfg.FLOOR_TOP - 192f, n * 32f, 192f))
        }
    }

    // Triple(row, colStart, colEnd) for contiguous runs of a char.
    private fun runsOf(ch: Char): List<Triple<Int, Int, Int>> {
        val out = mutableListOf<Triple<Int, Int, Int>>()
        for (r in 0 until 22) {
            var c = 0
            while (c < 40) {
                if (level.cellAt(c, r) == ch) {
                    val c0 = c
                    while (c < 40 && level.cellAt(c, r) == ch) c++
                    out.add(Triple(r, c0, c - 1))
                } else {
                    c++
                }
            }
        }
        return out
    }
}

class Engine(val save: SaveData) {

    var level: Level = Levels.get(1, 1)
    var room: RoomState = RoomState(level)
    val players = mutableListOf(PlayerState(0), PlayerState(1))

    var race = false
    var raceWins = IntArray(2)
    var attemptDeaths = 0
    var stageTime = 0f
    var coins = 0

    val particles = mutableListOf<Particle>()
    var shakeMag = 0f
    var flashA = 0f
    var hitstopT = 0f

    var banner = ""
    var bannerT = 0f
    var bannerColor = 0xFFFFFFFF.toInt()

    var clearPending = false
    var clearT = 0f
    var clearDelay = 0.9f
    var panelMode = "" // "", "true_ending", "game_complete", "race_match"

    private var pendingRespawnSingle = false

    val soundQueue = mutableListOf<String>()
    private fun sound(name: String) { soundQueue.add(name) }

    fun activeCount(): Int = if (race) 2 else 1

    fun startSingle(door: Int, stage: Int) {
        race = false
        raceWins = IntArray(2)
        loadLevel(door, stage)
    }

    fun startRace(door: Int, stage: Int) {
        race = true
        raceWins = IntArray(2)
        loadLevel(door, stage)
    }

    fun loadLevel(door: Int, stage: Int) {
        level = Levels.get(door, stage)
        room = RoomState(level)
        attemptDeaths = 0
        coins = 0
        stageTime = 0f
        clearPending = false
        clearT = 0f
        panelMode = ""
        pendingRespawnSingle = false
        hitstopT = 0f
        flashA = 0f
        shakeMag = 0f
        particles.clear()
        placePlayers()
    }

    fun spawnFor(idx: Int): Pair<Float, Float> = if (idx == 1) room.spawn2 else room.spawn1

    fun resetPlayer(p: PlayerState, spawn: Pair<Float, Float>) {
        p.x = spawn.first
        p.y = spawn.second
        p.vx = 0f
        p.vy = 0f
        p.dead = false
        p.frozen = false
        p.gravityDir = 1
        p.gravFlipT = 0f
        p.reverseT = 0f
        p.coyote = 0f
        p.jumpBuf = 0f
        p.prevJump = false
        p.jumpCutDone = false
        p.squashT = 0f
        p.stretchT = 0f
        p.onFloor = false
    }

    fun placePlayers() {
        for (i in 0 until activeCount()) {
            val p = players[i]
            resetPlayer(p, spawnFor(i))
        }
    }

    fun restartStage() {
        if (clearPending || panelMode != "") return
        room = RoomState(level)
        pendingRespawnSingle = false
        hitstopT = 0f
        placePlayers()
        stageTime = 0f
    }

    fun nextPosition(): Pair<Int, Int> {
        if (level.door == 17) return Pair(17, 1)
        if (level.stage < 5) return Pair(level.door, level.stage + 1)
        if (level.door < 16) return Pair(level.door + 1, 1)
        return Pair(16, 5)
    }

    fun isFinalStage(): Boolean = (level.door == 16 && level.stage == 5) || level.door == 17

    fun showBanner(text: String, color: Int = 0xFFFFFFFF.toInt(), dur: Float = 1.4f) {
        banner = text
        bannerColor = color
        bannerT = dur
    }

    // ------------------------------------------------------------- main loop
    fun update(dtReal: Float) {
        val dt = dtReal.coerceAtMost(1f / 30f)
        if (bannerT > 0f) bannerT -= dt
        flashA = (flashA - dt * 1.6f).coerceAtLeast(0f)
        shakeMag *= (1f - min(1f, dt * 7f))
        if (shakeMag < 0.05f) shakeMag = 0f

        // Death timers run in real time (hitstop included in the 0.35s budget).
        for (p in players) {
            if (p.dead) {
                p.respawnT += dt
                if (p.respawnT >= 0.35f) doRespawn(p)
            }
        }

        if (hitstopT > 0f) {
            hitstopT -= dt
            updateParticles(dt * 0.2f)
            return
        }

        if (clearPending) {
            clearT += dt
            updateParticles(dt)
            if (panelMode == "" && clearT >= clearDelay) advanceAfterClear()
            return
        }
        if (panelMode != "") {
            updateParticles(dt)
            return
        }

        var remaining = dt
        while (remaining > 0f) {
            val step = min(remaining, 1f / 60f)
            stepWorld(step)
            remaining -= step
            if (clearPending) break
        }
        stageTime += dt
    }

    private fun doRespawn(p: PlayerState) {
        if (!race) {
            if (pendingRespawnSingle) {
                save.addDeath(level.door, level.stage)
                attemptDeaths++
                room = RoomState(level)
                coins = 0
                pendingRespawnSingle = false
                placePlayers()
            }
        } else {
            resetPlayer(p, spawnFor(p.idx))
        }
    }

    private fun advanceAfterClear() {
        if (race) {
            clearPending = false
            room = RoomState(level)
            coins = 0
            placePlayers()
            stageTime = 0f
            return
        }
        val nxt = nextPosition()
        loadLevel(nxt.first, nxt.second)
    }

    fun skipStage() {
        if (race || clearPending) return
        save.markCompleted(level.door, level.stage)
        clearPending = true
        clearT = 0f
        clearDelay = 0.4f
        for (p in players) p.frozen = true
        if (level.isSecret()) {
            save.trueEndingSeen = true
            panelMode = "true_ending"
            showBanner("SKIPPED. We won't tell.", 0xFF9A9AA5.toInt())
            return
        }
        if (isFinalStage()) {
            panelMode = "game_complete"
            return
        }
        showBanner("SKIPPED. We won't tell.", 0xFF9A9AA5.toInt())
    }

    fun rematch() {
        raceWins = IntArray(2)
        panelMode = ""
        clearPending = false
        room = RoomState(level)
        coins = 0
        placePlayers()
        stageTime = 0f
    }

    // --------------------------------------------------------------- events
    private fun onCleared(pIdx: Int) {
        if (clearPending) return
        clearPending = true
        clearT = 0f
        clearDelay = 0.9f
        sound("door")
        val p = players[pIdx]
        burst("sparkle", p.x, p.y)
        for (pl in players) pl.frozen = true

        if (race) {
            raceWins[pIdx]++
            if (raceWins[pIdx] >= 3) {
                panelMode = "race_match"
                if (pIdx == 0) save.addRaceMatchWin()
                sound("win")
            } else {
                showBanner("ROUND TO P" + (pIdx + 1), 0xFFFFD166.toInt(), 1.0f)
                sound("win")
            }
            return
        }

        save.markCompleted(level.door, level.stage, stageTime)
        if (level.isSecret()) {
            save.trueEndingSeen = true
            panelMode = "true_ending"
            sound("win")
            return
        }
        if (isFinalStage()) {
            panelMode = "game_complete"
            sound("win")
            return
        }
        showBanner("STAGE CLEAR!", 0xFFFFD166.toInt(), 0.9f)
        sound("win")
    }

    fun killPlayer(p: PlayerState, atX: Float, atY: Float) {
        if (p.dead || clearPending) return
        p.dead = true
        p.frozen = false
        p.respawnT = 0f
        p.vx = 0f
        p.vy = 0f
        burst("death", atX, atY)
        sound("death")
        flashA = 0.38f
        if (save.shakeEnabled) shakeMag = 6f
        hitstopT = 0.15f
        if (!race) pendingRespawnSingle = true
    }

    // ------------------------------------------------------------ particles
    fun burst(kind: String, x: Float, y: Float) {
        when (kind) {
            "explosion" -> {
                spawnParts(x, y, 26, 0xFFFF7320.toInt(), 260f, 0.7f, 5f, 500f)
                spawnParts(x, y, 14, 0xFFFFD166.toInt(), 180f, 0.45f, 4f, 200f)
                spawnParts(x, y, 10, 0xFF403F47.toInt(), 120f, 0.9f, 6f, -60f)
            }
            "death" -> {
                spawnParts(x, y, 8, 0xFFF2F2F2.toInt(), 170f, 0.5f, 4f, 420f)
                spawnParts(x, y, 6, 0xFFE63946.toInt(), 140f, 0.45f, 3f, 420f)
            }
            "key" -> {
                spawnParts(x, y, 22, 0xFF9D4EDD.toInt(), 200f, 0.7f, 4f, 60f)
                spawnParts(x, y, 8, 0xFFFFFFFF.toInt(), 120f, 0.5f, 3f, 0f)
            }
            "debris" -> spawnParts(x, y, 10, 0xFF73737D.toInt(), 130f, 0.55f, 4f, 700f)
            "dust" -> spawnParts(x, y, 7, 0xFF9E9EA8.toInt(), 70f, 0.45f, 5f, -30f)
            "puff" -> spawnParts(x, y, 8, 0xFFD9D9E0.toInt(), 55f, 0.4f, 5f, -80f)
            "sparks" -> spawnParts(x, y, 12, 0xFFFFD166.toInt(), 220f, 0.4f, 3f, 300f)
            "sparkle" -> spawnParts(x, y, 12, 0xFFFFD966.toInt(), 110f, 0.45f, 3f, 90f)
            "land_dust" -> spawnParts(x, y, 6, 0xFF9E9EA8.toInt(), 80f, 0.3f, 4f, 40f)
            else -> spawnParts(x, y, 8, 0xFFFFFFFF.toInt(), 120f, 0.4f, 3f, 300f)
        }
    }

    private fun spawnParts(x: Float, y: Float, count: Int, color: Int, speed: Float, life: Float, size: Float, grav: Float) {
        for (i in 0 until count) {
            if (particles.size >= 400) return
            val a = (Math.random() * Math.PI * 2.0).toFloat()
            val sp = speed * (0.25f + 0.75f * Math.random().toFloat())
            val l = life * (0.5f + 0.5f * Math.random().toFloat())
            particles.add(
                Particle(
                    x + (Math.random().toFloat() - 0.5f) * 6f,
                    y + (Math.random().toFloat() - 0.5f) * 6f,
                    kotlin.math.cos(a) * sp,
                    kotlin.math.sin(a) * sp - speed * 0.25f,
                    l, l, size * (0.6f + 0.7f * Math.random().toFloat()), color, grav
                )
            )
        }
    }

    private fun updateParticles(dt: Float) {
        var i = particles.size - 1
        while (i >= 0) {
            val p = particles[i]
            p.life -= dt
            if (p.life <= 0f) {
                particles.removeAt(i)
            } else {
                p.vy += p.grav * dt
                p.x += p.vx * dt
                p.y += p.vy * dt
            }
            i--
        }
    }

    // ------------------------------------------------------------ world step
    private fun stepWorld(dt: Float) {
        val r = room
        r.time += dt

        for (seg in r.blinkSegs) {
            seg.phaseT += dt
            if (seg.on && seg.phaseT >= 0.75f) { seg.on = false; seg.phaseT = 0f }
            else if (!seg.on && seg.phaseT >= 0.5f) { seg.on = true; seg.phaseT = 0f }
        }

        for (plat in r.platforms) {
            val old = plat.curX
            val period = (4f * 64f) / 70f
            plat.curX = plat.baseCx + sin(2.0 * Math.PI.toFloat() * r.time / period).toFloat() * 64f
            plat.dx = plat.curX - old
        }

        updateTrapsAmbient(dt)

        for (i in 0 until activeCount()) {
            val p = players[i]
            if (!p.dead && !p.frozen) stepPlayer(p, dt)
        }

        interactions(dt)
    }

    private fun updateTrapsAmbient(dt: Float) {
        val r = room

        for (t in r.collapseTiles) {
            if (t.state == 1) {
                t.timer -= dt
                if (t.timer <= 0f) {
                    t.state = 2
                    burst("debris", t.centerX(), (t.row + 1) * 32f)
                }
            }
        }

        for (s in r.slides) {
            when (s.state) {
                0 -> {
                    val p = nearestAlivePlayer(s.mx, s.my)
                    if (p != null) {
                        val dx = p.x - s.mx
                        val dy = p.y - s.my
                        if (dx * dx + dy * dy <= s.dist * s.dist) {
                            s.state = 1
                            s.timer = 0.85f
                            sound("trap_fire")
                            burst("dust", s.mx + s.dir * 10f, s.my + 6f)
                        }
                    }
                }
                1 -> {
                    s.timer -= dt
                    if (s.timer <= 0f) s.state = 2
                }
                2 -> if (s.len <= 8f) { s.state = 3; s.timer = 1.4f }
                3 -> {
                    s.timer -= dt
                    if (s.timer <= 0f) s.state = 0
                }
            }
            val target = if (s.state == 1) s.extLen else 6f
            val rate = 620f * dt
            s.len = when {
                s.len < target -> min(target, s.len + rate)
                s.len > target -> max(6f, s.len - rate)
                else -> s.len
            }
        }

        for (b in r.chaseBalls) {
            when (b.state) {
                0 -> {
                    val p = nearestAlivePlayer(b.x, b.y)
                    if (p != null) {
                        val dx = p.x - b.x
                        val dy = p.y - b.y
                        if (dx * dx + dy * dy < 170f * 170f) {
                            b.state = 1
                            b.timer = 0.5f
                        }
                    }
                }
                1 -> {
                    b.timer -= dt
                    if (b.timer <= 0f) {
                        b.state = 2
                        val p = nearestAlivePlayer(b.x, b.y)
                        var dir = -1f
                        if (p != null) {
                            dir = sign(p.x - b.x)
                            if (dir == 0f) dir = -1f
                        }
                        b.vx = 40f * dir
                        sound("trap_fire")
                    }
                }
                2 -> {
                    val dir = sign(b.vx)
                    val want = dir * 175f
                    b.vx = when {
                        b.vx < want -> min(want, b.vx + 280f * dt)
                        b.vx > want -> max(want, b.vx - 280f * dt)
                        else -> b.vx
                    }
                    b.x += b.vx * dt
                    b.angle += b.vx * dt / 15f
                    if (b.x < 52f || b.x > 1228f) {
                        b.state = 3
                        burst("sparks", b.x, b.y)
                        sound("land")
                    }
                }
            }
        }

        for (b in r.bombSpawners) {
            if (b.state == 1) {
                b.vy = min(b.vy + 950f * dt, 640f)
                b.bx += b.vx * dt
                b.by += b.vy * dt
                if (b.by >= Cfg.FLOOR_TOP - 8f) {
                    b.state = 2
                    explodeAt(b.bx, Cfg.FLOOR_TOP - 8f, 62f, -1)
                }
            }
        }

        for (s in r.dropSlabs) {
            if (s.state == 1) {
                s.vy = min(s.vy + 1400f * dt, 900f)
                s.cy += s.vy * dt
                if (s.cy >= Cfg.FLOOR_TOP - 16f) {
                    s.cy = Cfg.FLOOR_TOP - 16f
                    s.state = 2
                    s.vy = 0f
                    sound("land")
                    if (save.shakeEnabled) shakeMag = max(shakeMag, 3f)
                    burst("dust", s.cx, Cfg.FLOOR_TOP)
                }
            }
        }

        for (t in r.teleports) {
            if (t.state == 1) {
                t.timer -= dt
                if (t.timer <= 0f) {
                    t.state = 2
                    burst("puff", t.wallCx, Cfg.FLOOR_TOP - 28f)
                }
            }
        }

        for (d in r.delays) {
            when (d.state) {
                1 -> {
                    d.timer -= dt
                    if (d.timer <= 0f) {
                        d.state = 2
                        d.timer = 1.1f
                        sound("trap_fire")
                        burst("dust", d.cx, d.bottom - 4f)
                    }
                }
                2 -> {
                    d.timer -= dt
                    d.ext = min(1f, d.ext + dt * 7f)
                    if (d.timer <= 0f) d.state = 3
                }
                3 -> d.ext = max(0f, d.ext - dt * 5f)
            }
        }

        for (s in r.springs) {
            if (s.cooldown > 0f) s.cooldown -= dt
            if (s.compress > 0f) s.compress = max(0f, s.compress - dt * 3.2f)
        }

        for (btn in r.sabButtons) {
            if (btn.cooldown > 0f) btn.cooldown -= dt
            var i = btn.bombs.size - 1
            while (i >= 0) {
                val b = btn.bombs[i]
                b.vy = min(b.vy + 950f * dt, 620f)
                b.x += b.vx * dt
                b.y += b.vy * dt
                if (b.y >= Cfg.FLOOR_TOP - 8f) {
                    explodeAt(b.x, Cfg.FLOOR_TOP - 8f, 58f, b.targetIdx)
                    btn.bombs.removeAt(i)
                }
                i--
            }
        }
    }

    private fun explodeAt(x: Float, y: Float, radius: Float, onlyIdx: Int) {
        burst("explosion", x, y)
        sound("explosion")
        if (save.shakeEnabled) shakeMag = max(shakeMag, 3f)
        for (i in 0 until activeCount()) {
            if (onlyIdx >= 0 && i != onlyIdx) continue
            val p = players[i]
            if (p.dead) continue
            val dx = p.x - x
            val dy = p.y - y
            if (dx * dx + dy * dy < radius * radius) killPlayer(p, x, y)
        }
    }

    fun nearestAlivePlayer(x: Float, y: Float): PlayerState? {
        var best: PlayerState? = null
        var bestD = Float.MAX_VALUE
        for (i in 0 until activeCount()) {
            val p = players[i]
            if (p.dead) continue
            val dx = p.x - x
            val dy = p.y - y
            val d = dx * dx + dy * dy
            if (d < bestD) { bestD = d; best = p }
        }
        return best
    }

    // --------------------------------------------------------------- player
    private fun stepPlayer(p: PlayerState, dt: Float) {
        val r = room

        // ride moving platforms
        if (p.onFloor) {
            for (plat in r.platforms) {
                val pr = plat.rect()
                if (abs(p.bottom() - pr.top) < 3f && p.x + 7f > pr.left && p.x - 7f < pr.right) {
                    p.x += plat.dx
                }
            }
        }

        if (p.reverseT > 0f) p.reverseT -= dt
        if (p.gravFlipT > 0f) {
            p.gravFlipT -= dt
            if (p.gravFlipT <= 0f) {
                p.gravityDir = 1
                p.gravFlipT = 0f
            }
        }
        if (p.squashT > 0f) p.squashT -= dt
        if (p.stretchT > 0f) p.stretchT -= dt

        var ix = 0f
        if (p.touchL) ix -= 1f
        if (p.touchR) ix += 1f
        if (p.reverseT > 0f) ix = -ix
        val jumpHeld = p.touchJ

        if (p.onFloor) p.coyote = 0.10f else p.coyote = max(0f, p.coyote - dt)
        if (jumpHeld && !p.prevJump) p.jumpBuf = 0.10f else p.jumpBuf = max(0f, p.jumpBuf - dt)

        p.vy += Cfg.GRAV * p.gravityDir.toFloat() * dt
        p.vy = if (p.gravityDir > 0) min(p.vy, Cfg.MAX_FALL) else max(p.vy, -Cfg.MAX_FALL)

        if (ix != 0f) {
            val want = ix * Cfg.RUN
            p.vx = when {
                p.vx < want -> min(want, p.vx + Cfg.ACCEL * dt)
                p.vx > want -> max(want, p.vx - Cfg.ACCEL * dt)
                else -> p.vx
            }
        } else {
            p.vx = when {
                p.vx > 0f -> max(0f, p.vx - Cfg.FRICTION * dt)
                p.vx < 0f -> min(0f, p.vx + Cfg.FRICTION * dt)
                else -> p.vx
            }
        }

        if (!jumpHeld && p.prevJump && !p.jumpCutDone) {
            val rising = p.vy * p.gravityDir.toFloat() < 0f
            if (rising) {
                p.vy *= 0.4f
                p.jumpCutDone = true
            }
        }

        if (p.jumpBuf > 0f && (p.onFloor || p.coyote > 0f)) {
            p.vy = -Cfg.JUMP * p.gravityDir.toFloat()
            p.jumpBuf = 0f
            p.coyote = 0f
            p.jumpCutDone = false
            p.stretchT = 0.12f
            sound("jump")
        }

        val fallSpeed = abs(p.vy)
        val wasFloor = p.onFloor

        moveAxisX(p, dt)
        moveAxisY(p, dt)

        if (p.onFloor && !wasFloor) {
            p.squashT = 0.12f
            if (fallSpeed > 140f) sound("land")
            if (fallSpeed > 250f) burst("land_dust", p.x, p.bottom())
        }

        p.prevJump = jumpHeld
        if (ix != 0f) p.facing = ix
        else if (abs(p.vx) > 8f) p.facing = sign(p.vx)
        if (p.onFloor && abs(p.vx) > 12f) p.runPhase += dt * abs(p.vx) * 0.055f

        if (p.y > 790f) {
            killPlayer(p, p.x.coerceIn(20f, 1260f), 700f)
        }
    }

    private fun overlappingSolids(px: Float, py: Float): List<RectF> {
        val r = room
        val left = px - 7f
        val right = px + 7f
        val top = py - 10f
        val bottom = py + 10f
        val out = mutableListOf<RectF>()
        val c0 = floor(left / 32f).toInt()
        val c1 = floor((right - 0.001f) / 32f).toInt()
        val r0 = floor(top / 32f).toInt()
        val r1 = floor((bottom - 0.001f) / 32f).toInt()
        for (row in r0..r1) {
            for (col in c0..c1) {
                if (r.isStaticSolid(col, row)) {
                    out.add(RectF(col * 32f, row * 32f, col * 32f + 32f, row * 32f + 32f))
                }
            }
        }
        for (dr in r.dynamicRects()) {
            if (dr.left < right && dr.right > left && dr.top < bottom && dr.bottom > top) {
                out.add(dr)
            }
        }
        return out
    }

    private fun moveAxisX(p: PlayerState, dt: Float) {
        if (p.vx == 0f) return
        p.x += p.vx * dt
        val hits = overlappingSolids(p.x, p.y)
        if (hits.isEmpty()) return
        if (p.vx > 0f) {
            var m = Float.MAX_VALUE
            for (h in hits) if (h.left < m) m = h.left
            p.x = m - 7.001f
        } else {
            var m = -Float.MAX_VALUE
            for (h in hits) if (h.right > m) m = h.right
            p.x = m + 7.001f
        }
        p.vx = 0f
    }

    private fun moveAxisY(p: PlayerState, dt: Float) {
        p.y += p.vy * dt
        val hits = overlappingSolids(p.x, p.y)
        val wasVy = p.vy
        p.onFloor = false
        if (hits.isEmpty()) return
        if (wasVy > 0f) {
            var m = Float.MAX_VALUE
            for (h in hits) if (h.top < m) m = h.top
            p.y = m - 10f
            p.vy = 0f
            if (p.gravityDir == 1) p.onFloor = true
        } else if (wasVy < 0f) {
            var m = -Float.MAX_VALUE
            for (h in hits) if (h.bottom > m) m = h.bottom
            p.y = m + 10f
            p.vy = 0f
            if (p.gravityDir == -1) p.onFloor = true
        } else {
            // Standing penetration (e.g. platform pushed into us): resolve
            // against the nearest surface in the gravity direction.
            if (p.gravityDir == 1) {
                var m = Float.MAX_VALUE
                for (h in hits) if (h.top < m) m = h.top
                p.y = m - 10f
                p.onFloor = true
            } else {
                var m = -Float.MAX_VALUE
                for (h in hits) if (h.bottom > m) m = h.bottom
                p.y = m + 10f
                p.onFloor = true
            }
        }
    }

    // ----------------------------------------------------------- interactions
    private fun rectsOverlap(a: RectF, b: RectF): Boolean =
        a.left < b.right && a.right > b.left && a.top < b.bottom && a.bottom > b.top

    private fun circleRectOverlap(cx: Float, cy: Float, rad: Float, rect: RectF): Boolean {
        val nx = cx.coerceIn(rect.left, rect.right)
        val ny = cy.coerceIn(rect.top, rect.bottom)
        val dx = cx - nx
        val dy = cy - ny
        return dx * dx + dy * dy <= rad * rad
    }

    private fun standingOnTile(p: PlayerState, col: Int, row: Int): Boolean {
        val top = row * 32f
        return abs(p.bottom() - top) < 3f && p.x + 7f > col * 32f && p.x - 7f < col * 32f + 32f
    }

    private fun interactions(dt: Float) {
        val r = room

        // sabotage buttons (race only): stand 0.25s to drop a bomb on the opponent
        if (race) {
            for (btn in r.sabButtons) {
                var standing: PlayerState? = null
                if (btn.cooldown <= 0f) {
                    val zone = RectF(btn.cx - 20f, Cfg.FLOOR_TOP - 18f, btn.cx + 20f, Cfg.FLOOR_TOP)
                    for (i in 0 until activeCount()) {
                        val p = players[i]
                        if (!p.dead && rectsOverlap(p.rect(), zone)) { standing = p; break }
                    }
                }
                if (standing != null) {
                    if (btn.holder == standing.idx) btn.holdT += dt
                    else { btn.holder = standing.idx; btn.holdT = 0f }
                    if (btn.holdT >= 0.25f) {
                        btn.cooldown = 3f
                        btn.holdT = 0f
                        btn.holder = -1
                        sound("trap_fire")
                        val opp = players[1 - standing.idx]
                        if (!opp.dead) {
                            btn.bombs.add(SabBomb(opp.x, 44f, sign(opp.vx) * 40f, 0f, opp.idx))
                        }
                        burst("dust", btn.cx, Cfg.FLOOR_TOP - 10f)
                    }
                } else {
                    btn.holder = -1
                    btn.holdT = 0f
                }
            }
        }

        for (i in 0 until activeCount()) {
            val p = players[i]
            if (p.dead || p.frozen) continue
            val pr = p.rect()

            // real door wins (frozen check above prevents post-clear retrigger)
            if (r.doorX > 0f && rectsOverlap(pr, RectF(r.doorX - 17f, Cfg.FLOOR_TOP - 130f, r.doorX + 17f, Cfg.FLOOR_TOP))) {
                onCleared(p.idx)
                return
            }

            // fake door: identical look, kill zone is only its lower 44px
            if (r.fakeDoorX > 0f && rectsOverlap(pr, RectF(r.fakeDoorX - 14f, Cfg.FLOOR_TOP - 44f, r.fakeDoorX + 14f, Cfg.FLOOR_TOP))) {
                killPlayer(p, p.x, p.y)
                continue
            }

            // real spikes
            var died = false
            for (s in r.spikes) {
                if (rectsOverlap(pr, s.hitRect())) { killPlayer(p, p.x, p.y); died = true; break }
            }
            if (died) continue

            // fake spikes do nothing - by design they are indistinguishable

            // delay spikes (lethal only while extended)
            for (d in r.delays) {
                if (d.state == 2 && d.ext > 0.65f) {
                    val kr = RectF(d.cx - 13f, d.bottom - 24f * d.ext, d.cx + 13f, d.bottom)
                    if (rectsOverlap(pr, kr)) { killPlayer(p, p.x, p.y); died = true; break }
                }
            }
            if (died) continue

            // slide blades
            for (s in r.slides) {
                if (s.len > 24f && rectsOverlap(pr, s.bladeRect())) { killPlayer(p, p.x, p.y); died = true; break }
            }
            if (died) continue

            // chase balls
            for (b in r.chaseBalls) {
                if (b.state != 3 && circleRectOverlap(b.x, b.y, 15f, pr)) { killPlayer(p, p.x, p.y); died = true; break }
            }
            if (died) continue

            // falling slab crush
            for (s in r.dropSlabs) {
                if (s.state == 1 && rectsOverlap(pr, s.rect())) { killPlayer(p, p.x, p.y); died = true; break }
            }
            if (died) continue

            // coins (safe) and explode coins (identical look, fatal pickup)
            for (c in r.coins) {
                if (c.taken || c.dead) continue
                if (circleRectOverlap(c.x, c.y, 15f, pr)) {
                    if (c.explode) {
                        c.dead = true
                        burst("explosion", c.x, c.y)
                        sound("explosion")
                        if (save.shakeEnabled) shakeMag = max(shakeMag, 3f)
                        killPlayer(p, c.x, c.y)
                        died = true
                        break
                    } else {
                        c.taken = true
                        coins++
                        sound("coin")
                        burst("sparkle", c.x, c.y)
                    }
                }
            }
            if (died) continue

            // purple key
            if (level.keyId > 0 && !r.keyTaken && r.keyX > 0f && circleRectOverlap(r.keyX, r.keyY, 18f, pr)) {
                r.keyTaken = true
                val isNew = save.collectKey(level.keyId)
                sound("key")
                burst("key", r.keyX, r.keyY)
                if (isNew && save.allKeysFound()) {
                    showBanner("ALL 10 KEYS FOUND!", 0xFF9D4EDD.toInt(), 2.2f)
                } else {
                    showBanner("PURPLE KEY " + save.keyCount() + "/10", 0xFF9D4EFF.toInt(), 1.4f)
                }
            }

            // spring pads
            for (s in r.springs) {
                if (s.cooldown <= 0f && p.vy > -220f) {
                    val zone = RectF(s.cx - 18f, s.bottom - 26f, s.cx + 18f, s.bottom)
                    if (rectsOverlap(pr, zone)) {
                        p.vy = -Cfg.SPRING * p.gravityDir.toFloat()
                        p.jumpCutDone = true
                        p.coyote = 0f
                        p.jumpBuf = 0f
                        p.stretchT = 0.12f
                        s.cooldown = 0.6f
                        s.compress = 1f
                        sound("spring")
                        burst("dust", s.cx, s.bottom - 6f)
                        break
                    }
                }
            }

            // grounded tile triggers
            if (p.onFloor) {
                for (t in r.collapseTiles) {
                    if (t.state == 0 && standingOnTile(p, t.col, t.row)) {
                        t.state = 1
                        t.timer = 0.15f
                    }
                }
                for (t in r.hideTiles) {
                    if (!t.revealed && standingOnTile(p, t.col, t.row)) {
                        t.revealed = true
                        burst("puff", t.col * 32f + 16f, t.row * 32f)
                    }
                }
                for (d in r.delays) {
                    if (d.state == 0) {
                        val col = (d.cx / 32f).toInt()
                        val row = (d.bottom / 32f).toInt() - 1
                        if (standingOnTile(p, col, row)) {
                            d.state = 1
                            d.timer = 0.4f
                            sound("click")
                        }
                    }
                }
            }

            // invisible trigger zones - no banner, no glow, no arrows
            for (z in r.reverseZones) {
                if (!z.fired && rectsOverlap(pr, z.rect())) {
                    z.fired = true
                    p.reverseT = 1.5f
                    sound("reverse")
                    break
                }
            }
            for (z in r.gravityZones) {
                if (!z.fired && rectsOverlap(pr, z.rect())) {
                    z.fired = true
                    p.gravityDir = -1
                    p.gravFlipT = 1.2f
                    p.coyote = 0.10f
                    sound("flip")
                    burst("puff", p.x, p.y)
                    break
                }
            }

            // teleport walls appear without warning
            for (t in r.teleports) {
                if (t.state == 0 && p.x >= t.triggerCx - 6f) {
                    t.state = 1
                    t.timer = 2.2f
                    t.wallCx = (t.triggerCx + 128f).coerceIn(80f, 1160f)
                    sound("teleport")
                    burst("dust", t.wallCx, Cfg.FLOOR_TOP - 26f)
                    break
                }
            }

            // drop-ceiling triggers
            for (s in r.dropSlabs) {
                if (s.state == 0 && p.x >= s.triggerX) {
                    s.state = 1
                    s.vy = 0f
                    sound("trap_fire")
                    break
                }
            }

            // bomb spawner triggers
            for (b in r.bombSpawners) {
                if (b.state == 0 && p.x >= b.triggerX) {
                    b.state = 1
                    b.bx = b.sx
                    b.by = b.sy + 18f
                    b.vx = 125f
                    b.vy = 0f
                    break
                }
            }
        }
    }
}
