package com.kptyagi.trustissues

import android.app.Activity
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import com.google.android.gms.ads.AdError
import com.google.android.gms.ads.AdRequest
import com.google.android.gms.ads.FullScreenContentCallback
import com.google.android.gms.ads.LoadAdError
import com.google.android.gms.ads.interstitial.InterstitialAd
import com.google.android.gms.ads.interstitial.InterstitialAdLoadCallback
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Whole game in one custom View: title / door select / pause / settings
 * screens and the game itself are all Canvas-drawn with rect hit-testing,
 * and movement input is tracked per-pointer for true multi-touch.
 * Logical resolution is fixed at 1280x720 and letterboxed to the device.
 */
class GameView(context: Context) : View(context) {

    enum class Screen { TITLE, DOORS, GAME }

    private val save = SaveData(context)
    val engine = Engine(save)

    private var screen = Screen.TITLE
    private var paused = false
    private var showSettings = false
    private var doorsRace = false
    private var selectedDoor = 1

    // settings overlay state
    private var settingsNote = ""
    private var versionTaps = 0
    private var resetArmed = false
    private var resetArmUntilMs = 0L

    // loop
    private val handler = Handler(Looper.getMainLooper())
    private var lastTimeNs = 0L
    private var loopRunning = false
    private val loopRunnable = object : Runnable {
        override fun run() {
            frame()
            if (loopRunning) handler.postDelayed(this, 16L)
        }
    }

    // view transform
    private var scaleF = 1f
    private var offX = 0f
    private var offY = 0f

    // input
    private val pointerSlots = HashMap<Int, String>()
    private val kbFlags = BooleanArray(6) // P1 L/R/J, P2 L/R/J
    private val buttons = mutableListOf<Btn>()

    // paints (reused - no per-frame allocation in the hot path)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

    // Canvas of the frame currently being drawn (set at the top of onDraw).
    // Paint has no draw methods - drawing goes through Canvas - so the
    // text()/fillRect() helpers use this instead of threading a Canvas
    // parameter through every call site. All drawing happens on the UI
    // thread inside onDraw, so a single field is safe here.
    private var activeCanvas: Canvas? = null

    // ---- AdMob (Google official TEST ids - replace before publishing) ----
    private val testInterstitialAdId = "ca-app-pub-3940256099942544/1033173712"
    private var interstitialAd: InterstitialAd? = null
    private var interstitialLoading = false
    private var wasClearPending = false
    private val triPath = Path()
    private val fontMonoBold: Typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
    private val fontBold: Typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
    private val fontNormal: Typeface = Typeface.create(Typeface.DEFAULT, Typeface.NORMAL)

    data class Btn(
        val id: String, val label: String,
        val x: Float, val y: Float, val w: Float, val h: Float,
        val textColor: Int = 0xFFF2F2F2.toInt(),
        val textSize: Float = 26f,
        val ghost: Boolean = false,
        val selected: Boolean = false,
        val disabled: Boolean = false
    ) {
        fun contains(px: Float, py: Float): Boolean = px >= x && px <= x + w && py >= y && py <= y + h
    }

    init {
        isFocusable = true
        isFocusableInTouchMode = true
        selectedDoor = save.nextUnfinishedStage().first.coerceIn(1, 16)
        if (!save.isDoorUnlocked(selectedDoor)) selectedDoor = save.highestUnlockedDoor()
        Sfx.init(save.musicVolume, save.sfxVolume)
        loadInterstitial()
    }

    fun resumeLoop() {
        if (loopRunning) return
        loopRunning = true
        lastTimeNs = System.nanoTime()
        handler.post(loopRunnable)
    }

    fun pauseLoop() {
        loopRunning = false
        handler.removeCallbacks(loopRunnable)
        lastTimeNs = 0L
    }

    private fun frame() {
        val now = System.nanoTime()
        var dt = (now - lastTimeNs) / 1e9f
        lastTimeNs = now
        if (dt <= 0f) dt = 0.016f
        if (screen == Screen.GAME && !paused) {
            engine.update(dt)
        }
        // Stage cleared and the next one just loaded (engine flips
        // clearPending back to false in advanceAfterClear): interstitial
        // moment. Skipped in race mode and on end panels.
        val nowClear = engine.clearPending
        if (wasClearPending && !nowClear && engine.panelMode == "" && !engine.race) {
            showInterstitialIfReady()
        }
        wasClearPending = nowClear
        while (engine.soundQueue.isNotEmpty()) {
            val name = engine.soundQueue.removeAt(0)
            Sfx.play(name)
        }
        syncKeyboardFlags()
        invalidate()
    }

    // ------------------------------------------------------------ ads (AdMob)
    private fun loadInterstitial() {
        if (interstitialAd != null || interstitialLoading) return
        val act = context as? Activity ?: return
        interstitialLoading = true
        InterstitialAd.load(
            act, testInterstitialAdId, AdRequest.Builder().build(),
            object : InterstitialAdLoadCallback() {
                override fun onAdLoaded(ad: InterstitialAd) {
                    interstitialAd = ad
                    interstitialLoading = false
                    ad.fullScreenContentCallback = object : FullScreenContentCallback() {
                        override fun onAdDismissedFullScreenContent() {
                            paused = false
                            loadInterstitial()
                        }

                        override fun onAdFailedToShowFullScreenContent(adError: AdError) {
                            paused = false
                            loadInterstitial()
                        }
                    }
                }

                override fun onAdFailedToLoad(error: LoadAdError) {
                    interstitialAd = null
                    interstitialLoading = false
                }
            }
        )
    }

    private fun showInterstitialIfReady() {
        val ad = interstitialAd
        if (ad == null) {
            loadInterstitial()
            return
        }
        val act = context as? Activity ?: return
        interstitialAd = null
        paused = true
        try {
            ad.show(act)
        } catch (e: Exception) {
            paused = false
            loadInterstitial()
        }
    }

    // ------------------------------------------------------------ input
    private fun toLogical(sx: Float, sy: Float): Pair<Float, Float> {
        return Pair((sx - offX) / scaleF, (sy - offY) / scaleF)
    }

    private fun moveRects(): Map<String, RectF> {
        return if (engine.race) {
            mapOf(
                "P1L" to RectF(16f, 608f, 112f, 704f),
                "P1R" to RectF(122f, 608f, 218f, 704f),
                "P1J" to RectF(228f, 608f, 324f, 704f),
                "P2L" to RectF(956f, 608f, 1052f, 704f),
                "P2R" to RectF(1062f, 608f, 1158f, 704f),
                "P2J" to RectF(1168f, 608f, 1264f, 704f)
            )
        } else {
            mapOf(
                "P1L" to RectF(20f, 588f, 132f, 700f),
                "P1R" to RectF(146f, 588f, 258f, 700f),
                "P1J" to RectF(1108f, 580f, 1236f, 708f)
            )
        }
    }

    private fun slotAt(lx: Float, ly: Float): String? {
        if (screen != Screen.GAME || paused || engine.panelMode != "") return null
        for ((slot, r) in moveRects()) {
            if (lx >= r.left && lx <= r.right && ly >= r.top && ly <= r.bottom) return slot
        }
        return null
    }

    private fun syncKeyboardFlags() {
        for (i in 0..1) {
            val p = engine.players[i]
            val base = i * 3
            val touchL = pointerSlots.values.contains("P" + (i + 1) + "L")
            val touchR = pointerSlots.values.contains("P" + (i + 1) + "R")
            val touchJ = pointerSlots.values.contains("P" + (i + 1) + "J")
            p.touchL = touchL || kbFlags[base]
            p.touchR = touchR || kbFlags[base + 1]
            p.touchJ = touchJ || kbFlags[base + 2]
        }
    }

    override fun onTouchEvent(event: MotionEvent): Boolean {
        val action = event.actionMasked
        when (action) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                val idx = event.actionIndex
                val pid = event.getPointerId(idx)
                val pt = toLogical(event.getX(idx), event.getY(idx))
                handleDown(pt, pid)
            }
            MotionEvent.ACTION_MOVE -> {
                for (i in 0 until event.pointerCount) {
                    val pid = event.getPointerId(i)
                    if (pointerSlots.containsKey(pid)) {
                        val pt = toLogical(event.getX(i), event.getY(i))
                        val slot = slotAt(pt.first, pt.second)
                        if (slot != null) pointerSlots[pid] = slot else pointerSlots.remove(pid)
                    }
                }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                val idx = event.actionIndex
                pointerSlots.remove(event.getPointerId(idx))
            }
            MotionEvent.ACTION_CANCEL -> pointerSlots.clear()
        }
        syncKeyboardFlags()
        return true
    }

    private fun handleDown(pt: Pair<Float, Float>, pid: Int) {
        // UI buttons first (topmost = last added wins)
        for (i in buttons.indices.reversed()) {
            val b = buttons[i]
            if (!b.disabled && b.contains(pt.first, pt.second)) {
                onButton(b.id)
                return
            }
        }
        val slot = slotAt(pt.first, pt.second)
        if (slot != null) pointerSlots[pid] = slot
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        syncKeyboardFlags()
        when (keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> kbFlags[0] = true
            KeyEvent.KEYCODE_DPAD_RIGHT -> kbFlags[1] = true
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_SPACE -> kbFlags[2] = true
            KeyEvent.KEYCODE_A -> kbFlags[3] = true
            KeyEvent.KEYCODE_D -> kbFlags[4] = true
            KeyEvent.KEYCODE_W -> kbFlags[5] = true
            KeyEvent.KEYCODE_ESCAPE, KeyEvent.KEYCODE_BACK -> {
                if (screen == Screen.GAME && !showSettings && engine.panelMode == "") {
                    paused = !paused
                }
                return true
            }
            else -> return super.onKeyDown(keyCode, event)
        }
        syncKeyboardFlags()
        return true
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean {
        when (keyCode) {
            KeyEvent.KEYCODE_DPAD_LEFT -> kbFlags[0] = false
            KeyEvent.KEYCODE_DPAD_RIGHT -> kbFlags[1] = false
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_SPACE -> kbFlags[2] = false
            KeyEvent.KEYCODE_A -> kbFlags[3] = false
            KeyEvent.KEYCODE_D -> kbFlags[4] = false
            KeyEvent.KEYCODE_W -> kbFlags[5] = false
            else -> return super.onKeyUp(keyCode, event)
        }
        syncKeyboardFlags()
        return true
    }

    // ------------------------------------------------------------ buttons
    private fun onButton(id: String) {
        Sfx.play("click")
        when (id) {
            "pause" -> paused = true
            "resume" -> paused = false
            "restart" -> { paused = false; engine.restartStage() }
            "quit_doors" -> { paused = false; engine.panelMode = ""; screen = Screen.DOORS }
            "pause_settings" -> showSettings = true
            "skip" -> engine.skipStage()
            "panel_primary" -> {
                if (engine.panelMode == "race_match") {
                    engine.rematch()
                } else {
                    engine.panelMode = ""
                    screen = Screen.TITLE
                }
            }
            "panel_secondary" -> {
                val wasRace = engine.panelMode == "race_match"
                engine.panelMode = ""
                screen = if (wasRace) Screen.TITLE else Screen.DOORS
            }
            "title_play" -> { doorsRace = false; screen = Screen.DOORS }
            "title_race" -> { doorsRace = true; screen = Screen.DOORS }
            "title_continue" -> {
                val n = save.nextUnfinishedStage()
                engine.startSingle(n.first, n.second)
                screen = Screen.GAME
                paused = false
            }
            "title_settings" -> showSettings = true
            "title_secret" -> { engine.startSingle(17, 1); screen = Screen.GAME }
            "set_close" -> showSettings = false
            "set_music" -> cycleVolume(true)
            "set_sfx" -> cycleVolume(false)
            "set_shake" -> save.shakeEnabled = !save.shakeEnabled
            "set_reset" -> onResetTapped()
            "set_version" -> onVersionTapped()
            "set_secret" -> { showSettings = false; engine.startSingle(17, 1); screen = Screen.GAME }
            "back_title" -> screen = Screen.TITLE
            "play_door" -> launch(selectedDoor, firstUnfinishedOf(selectedDoor))
            "secret_door" -> { engine.startSingle(17, 1); screen = Screen.GAME }
            else -> {
                if (id.startsWith("door_")) {
                    val d = id.substring(5).toIntOrNull() ?: 1
                    if (doorsRace || save.isDoorUnlocked(d)) selectedDoor = d
                } else if (id.startsWith("stage_")) {
                    val s = id.substring(6).toIntOrNull() ?: 1
                    launch(selectedDoor, s)
                }
            }
        }
    }

    private fun launch(door: Int, stage: Int) {
        if (doorsRace) engine.startRace(door, stage) else engine.startSingle(door, stage)
        screen = Screen.GAME
        paused = false
    }

    private fun firstUnfinishedOf(door: Int): Int {
        var f = 1
        for (s in 1..5) {
            if (s == f && save.isCompleted(door, s)) f++
        }
        return min(f, 5)
    }

    private fun cycleVolume(music: Boolean) {
        val steps = listOf(0f, 0.35f, 0.7f, 0.9f, 1f)
        val cur = if (music) save.musicVolume else save.sfxVolume
        var next = 0f
        for (v in steps) {
            if (v > cur + 0.01f) { next = v; break }
        }
        if (music) {
            save.musicVolume = next
            Sfx.setMusicVolume(next)
        } else {
            save.sfxVolume = next
            Sfx.setSfxVolume(next)
        }
    }

    private fun onResetTapped() {
        val now = System.currentTimeMillis()
        if (!resetArmed || now > resetArmUntilMs) {
            resetArmed = true
            resetArmUntilMs = now + 3000L
            return
        }
        save.resetAll()
        Sfx.setMusicVolume(save.musicVolume)
        Sfx.setSfxVolume(save.sfxVolume)
        resetArmed = false
        versionTaps = 0
        settingsNote = ""
        selectedDoor = 1
    }

    private fun onVersionTapped() {
        versionTaps++
        if (versionTaps < 5) return
        versionTaps = 0
        if (save.allKeysFound()) {
            save.secretRevealed = true
            settingsNote = "Secret stage revealed. You earned this."
            Sfx.play("key")
        } else {
            settingsNote = "Nope. Keys found: " + save.keyCount() + "/10."
        }
    }

    // ------------------------------------------------------------ drawing
    private fun cfg(color: Int, size: Float, align: Paint.Align = Paint.Align.CENTER,
                    bold: Boolean = true, mono: Boolean = false) {
        paint.color = color
        paint.style = Paint.Style.FILL
        paint.textSize = size
        paint.textAlign = align
        paint.typeface = when {
            mono && bold -> fontMonoBold
            bold -> fontBold
            else -> fontNormal
        }
        paint.alpha = 255
    }

    private fun text(s: String, x: Float, y: Float, size: Float, color: Int,
                     align: Paint.Align = Paint.Align.CENTER, bold: Boolean = true, mono: Boolean = false) {
        cfg(color, size, align, bold, mono)
        activeCanvas?.drawText(s, x, y, paint)
    }

    private fun fillRect(x: Float, y: Float, w: Float, h: Float, color: Int) {
        paint.style = Paint.Style.FILL
        paint.color = color
        paint.alpha = 255
        activeCanvas?.drawRect(x, y, x + w, y + h, paint)
    }

    private fun addBtn(id: String, label: String, x: Float, y: Float, w: Float, h: Float,
                       textColor: Int = 0xFFF2F2F2.toInt(), textSize: Float = 26f,
                       ghost: Boolean = false, selected: Boolean = false, disabled: Boolean = false) {
        buttons.add(Btn(id, label, x, y, w, h, textColor, textSize, ghost, selected, disabled))
    }

    private fun drawBtn(canvas: Canvas, b: Btn) {
        val r = RectF(b.x, b.y, b.x + b.w, b.y + b.h)
        if (!b.ghost) {
            paint.style = Paint.Style.FILL
            paint.color = if (b.disabled) 0xFF141419.toInt() else 0xFF23232B.toInt()
            paint.alpha = 255
            canvas.drawRoundRect(r, 10f, 10f, paint)
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = if (b.selected) 4f else 2f
            paint.color = if (b.selected) 0xFFFFD166.toInt() else 0xFF6B6B78.toInt()
            canvas.drawRoundRect(r, 10f, 10f, paint)
            paint.style = Paint.Style.FILL
            paint.strokeWidth = 1f
        }
        val lines = b.label.split("\n")
        val col = if (b.disabled) 0xFF8C8C96.toInt() else b.textColor
        if (lines.size == 1) {
            text(lines[0], b.x + b.w / 2f, b.y + b.h / 2f + b.textSize * 0.36f, b.textSize, col)
        } else {
            var ly = b.y + b.h / 2f - b.textSize * 0.55f * (lines.size - 1)
            for (line in lines) {
                text(line, b.x + b.w / 2f, ly + b.textSize * 0.36f, b.textSize, col)
                ly += b.textSize * 1.25f
            }
        }
    }

    private fun panel(canvas: Canvas, x: Float, y: Float, w: Float, h: Float) {
        val r = RectF(x, y, x + w, y + h)
        paint.style = Paint.Style.FILL
        paint.color = 0xE617172B.toInt()
        paint.alpha = 255
        canvas.drawRoundRect(r, 12f, 12f, paint)
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 2f
        paint.color = 0xFF6B6B78.toInt()
        canvas.drawRoundRect(r, 12f, 12f, paint)
        paint.style = Paint.Style.FILL
        paint.strokeWidth = 1f
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val vw = width.toFloat()
        val vh = height.toFloat()
        if (vw <= 0f || vh <= 0f) return
        activeCanvas = canvas
        scaleF = min(vw / Cfg.LW, vh / Cfg.LH)
        offX = (vw - Cfg.LW * scaleF) / 2f
        offY = (vh - Cfg.LH * scaleF) / 2f

        canvas.drawColor(0xFF0D0D0F.toInt())
        buttons.clear()

        canvas.save()
        canvas.translate(offX, offY)
        canvas.scale(scaleF, scaleF)
        canvas.clipRect(0f, 0f, Cfg.LW, Cfg.LH)

        when (screen) {
            Screen.TITLE -> drawTitle(canvas)
            Screen.DOORS -> drawDoors(canvas)
            Screen.GAME -> drawGameScreen(canvas)
        }
        if (showSettings) drawSettings(canvas)

        drawVignette(canvas)
        canvas.restore()
        activeCanvas = null
    }

    private fun drawVignette(canvas: Canvas) {
        paint.style = Paint.Style.FILL
        val steps = 14
        for (i in 0 until steps) {
            val t = i.toFloat() / steps
            val inset = t * 40f
            val a = (0.14f * (1f - t * t) * 255f).toInt()
            if (a <= 2) continue
            paint.color = 0xFF000000.toInt()
            paint.alpha = a
            canvas.drawRect(inset, inset, Cfg.LW - inset, inset + 3f, paint)
            canvas.drawRect(inset, Cfg.LH - inset - 3f, Cfg.LW - inset, Cfg.LH - inset, paint)
            canvas.drawRect(inset, inset, inset + 3f, Cfg.LH - inset, paint)
            canvas.drawRect(Cfg.LW - inset - 3f, inset, Cfg.LW - inset, Cfg.LH - inset, paint)
        }
        paint.alpha = 255
    }

    // ------------------------------------------------------------ title
    private fun drawTitle(canvas: Canvas) {
        fillRect(0f, 0f, Cfg.LW, Cfg.LH, 0xFF0D0D0F.toInt())
        paint.style = Paint.Style.FILL
        paint.color = 0xFFFFFFFF.toInt()
        paint.alpha = 8
        var gx = 0f
        while (gx < Cfg.LW) { canvas.drawRect(gx, 0f, gx + 1f, Cfg.LH, paint); gx += 32f }
        var gy = 0f
        while (gy < Cfg.LH) { canvas.drawRect(0f, gy, Cfg.LW, gy + 1f, paint); gy += 32f }
        paint.alpha = 255

        val floorY = Cfg.LH - 56f
        fillRect(0f, floorY, Cfg.LW, 5f, 0xFF55555F.toInt())
        fillRect(0f, floorY + 5f, Cfg.LW, 56f, 0xFF23232A.toInt())
        drawDoorShape(canvas, Cfg.LW * 0.5f - 180f, floorY, 0f)
        drawDoorShape(canvas, Cfg.LW * 0.5f + 180f, floorY, 0f)
        // little player deciding between two identical doors
        val px = Cfg.LW * 0.5f
        fillRect(px - 7f, floorY - 22f, 14f, 20f, 0xFFF2F2F2.toInt())
        fillRect(px - 1f, floorY - 16f, 2f, 3f, 0xFF0D0D0F.toInt())
        fillRect(px + 3f, floorY - 16f, 2f, 3f, 0xFF0D0D0F.toInt())

        text("TRUST ISSUES", Cfg.LW / 2f, 150f, 92f, 0xFFF2F2F2.toInt())
        text("a platformer you can't trust", Cfg.LW / 2f, 198f, 30f, 0xFFFFD166.toInt())

        var y = 246f
        val bx = (Cfg.LW - 360f) / 2f
        addBtn("title_play", "PLAY", bx, y, 360f, 64f, textSize = 30f); y += 78f
        if (save.completedCount() > 0) {
            val n = save.nextUnfinishedStage()
            addBtn("title_continue", "CONTINUE  DOOR " + n.first + "-" + n.second, bx, y, 360f, 56f, textSize = 23f); y += 70f
        }
        addBtn("title_race", "2 PLAYER RACE", bx, y, 360f, 60f, textSize = 27f); y += 74f
        addBtn("title_settings", "SETTINGS", bx, y, 360f, 58f, textSize = 25f); y += 72f
        if (save.allKeysFound() || save.secretRevealed) {
            addBtn("title_secret", "SECRET STAGE", bx, y, 360f, 54f, textColor = 0xFF9D4EDD.toInt(), textSize = 24f); y += 68f
        }
        for (b in buttons) drawBtn(canvas, b)

        if (save.keyCount() > 0) {
            text("PURPLE KEYS: " + save.keyCount() + " / 10", Cfg.LW / 2f, y + 18f, 20f, 0xFF9D4EDD.toInt())
        }
        text("not a troll game.  (it is.)", Cfg.LW / 2f, Cfg.LH - 14f, 17f, 0xFF8C8C96.toInt(), bold = false)
        text("v1.0.0", Cfg.LW - 16f, Cfg.LH - 64f, 15f, 0xFF595963.toInt(), Paint.Align.RIGHT, bold = false)
    }

    private fun drawDoorShape(canvas: Canvas, bottomCx: Float, bottomY: Float, openAmt: Float) {
        val w = 46f
        val h = 66f
        val x = bottomCx - w / 2f
        val y = bottomY - h
        fillRect(x, y, w, h, 0xFF292115.toInt())
        val shrink = w * openAmt.coerceIn(0f, 1f) * 0.8f
        fillRect(x + 5f, y + 5f, w - 10f - shrink, h - 8f, 0xFFFFD166.toInt())
        fillRect(x + 10f, y + 13f, (w - 10f - shrink) - 10f, h - 24f, 0xFFCC8A33.toInt())
        paint.style = Paint.Style.FILL
        paint.color = 0xFF26201A.toInt()
        canvas.drawCircle(x + w - shrink - 12f, bottomY - 30f, 3.5f, paint)
    }

    // ------------------------------------------------------------ doors
    private fun drawDoors(canvas: Canvas) {
        fillRect(0f, 0f, Cfg.LW, Cfg.LH, 0xFF0D0D0F.toInt())
        val title = if (doorsRace) "SELECT A DOOR  (2P RACE)" else "SELECT A DOOR"
        text(title, Cfg.LW / 2f, 54f, 40f, 0xFFF2F2F2.toInt())
        text("Keys: " + save.keyCount() + "/10      Stages cleared: " + save.completedCount() + "/80      Total deaths: " + save.totalDeaths(),
            Cfg.LW / 2f, 88f, 20f, 0xFF8C8C96.toInt(), bold = false)

        for (d in 1..16) {
            val col = (d - 1) % 4
            val row = (d - 1) / 4
            val x = 48f + col * (148f + 14f)
            val y = 120f + row * (104f + 14f)
            val unlocked = doorsRace || save.isDoorUnlocked(d)
            var cleared = 0
            for (s in 1..5) if (save.isCompleted(d, s)) cleared++
            val label = if (!unlocked) "DOOR " + d + "\nLOCKED"
                else "DOOR " + d + "\n" + cleared + "/5" + if (cleared == 5) "  *" else ""
            addBtn("door_" + d, label, x, y, 148f, 104f, textSize = 24f,
                selected = d == selectedDoor, disabled = !unlocked)
        }

        panel(canvas, 790f, 120f, 446f, 500f)
        text("DOOR " + selectedDoor, 790f + 223f, 168f, 30f, 0xFFF2F2F2.toInt())
        var sy = 186f
        for (s in 1..5) {
            val lv = Levels.get(selectedDoor, s)
            val parts = mutableListOf<String>()
            parts.add("STAGE " + s)
            if (save.isCompleted(selectedDoor, s)) parts.add("[CLEAR]")
            val deaths = save.getDeaths(selectedDoor, s)
            if (deaths > 0) parts.add("deaths " + deaths)
            val best = save.getBestTime(selectedDoor, s)
            if (best >= 0f) parts.add(formatTime(best))
            if (lv.keyId > 0) {
                parts.add(if (save.hasKey(lv.keyId)) "[KEY " + lv.keyId + " GOT]" else "[KEY ?]")
            }
            val keyColor = lv.keyId > 0 && !save.hasKey(lv.keyId)
            addBtn("stage_" + s, parts.joinToString("   "), 814f, sy, 398f, 46f,
                textColor = if (keyColor) 0xFFD8B3FF.toInt() else 0xFFF2F2F2.toInt(), textSize = 20f)
            sy += 54f
        }
        val playStage = firstUnfinishedOf(selectedDoor)
        val playLabel = if (doorsRace) "START RACE (STAGE " + playStage + ")" else "PLAY STAGE " + playStage
        addBtn("play_door", playLabel, 814f, 480f, 398f, 54f, textSize = 25f)
        if (save.allKeysFound() || save.secretRevealed) {
            addBtn("secret_door", "??  SECRET DOOR  ??", 814f, 544f, 398f, 52f,
                textColor = 0xFF9D4EDD.toInt(), textSize = 23f)
        }
        addBtn("back_title", "< TITLE", 48f, 640f, 200f, 54f, textSize = 23f)

        val how = if (doorsRace)
            "First to the door wins the round. Best of 5. Any door is open in race."
        else
            "Clear stage 5 to unlock the next door. Purple keys hide in 10 stages."
        text(how, 760f, 668f, 19f, 0xFF8C8C96.toInt(), bold = false)

        for (b in buttons) drawBtn(canvas, b)
    }

    // ------------------------------------------------------------ settings
    private fun drawSettings(canvas: Canvas) {
        fillRect(0f, 0f, Cfg.LW, Cfg.LH, 0xC4000000.toInt())
        val px = (Cfg.LW - 540f) / 2f
        val py = 92f
        panel(canvas, px, py, 540f, 536f)
        text("SETTINGS", Cfg.LW / 2f, py + 52f, 34f, 0xFFF2F2F2.toInt())

        var y = py + 78f
        addBtn("set_music", "MUSIC  " + (save.musicVolume * 100f).toInt() + "%", px + 30f, y, 480f, 48f, textSize = 22f); y += 60f
        addBtn("set_sfx", "SFX  " + (save.sfxVolume * 100f).toInt() + "%", px + 30f, y, 480f, 48f, textSize = 22f); y += 60f
        addBtn("set_shake", "SCREEN SHAKE: " + if (save.shakeEnabled) "ON" else "OFF", px + 30f, y, 480f, 48f, textSize = 22f); y += 64f

        val armedNow = resetArmed && System.currentTimeMillis() <= resetArmUntilMs
        if (resetArmed && !armedNow) resetArmed = false
        addBtn("set_reset", if (armedNow) "TAP AGAIN TO ERASE EVERYTHING" else "RESET SAVE DATA",
            px + 30f, y, 480f, 48f, textSize = if (armedNow) 19f else 22f); y += 60f

        if (save.secretRevealed || save.allKeysFound()) {
            addBtn("set_secret", "PLAY SECRET STAGE", px + 30f, y, 480f, 52f,
                textColor = 0xFF9D4EDD.toInt(), textSize = 23f); y += 64f
        }
        if (settingsNote.isNotEmpty()) {
            text(settingsNote, Cfg.LW / 2f, y + 16f, 18f, 0xFF9D4EDD.toInt(), bold = false)
            y += 28f
        }
        addBtn("set_version", "Trust Issues  v1.0.0", px + 30f, y, 480f, 34f,
            textColor = 0xFF8C8C96.toInt(), textSize = 17f, ghost = true); y += 44f
        addBtn("set_close", "CLOSE", px + 30f, y, 480f, 52f, textSize = 24f)

        // settings buttons were appended after screen buttons; draw only the new tail
        val start = buttons.size - 7
        for (i in max(0, start) until buttons.size) drawBtn(canvas, buttons[i])
    }

    // ------------------------------------------------------------ game
    private fun drawGameScreen(canvas: Canvas) {
        drawRoom(canvas)
        drawParticles(canvas)
        for (i in 0 until engine.activeCount()) drawPlayer(canvas, engine.players[i])
        drawHud(canvas)

        if (engine.panelMode != "") {
            drawEndPanel(canvas)
        } else if (paused) {
            drawPause(canvas)
        } else {
            drawTouchControls(canvas)
        }
    }

    private fun drawRoom(canvas: Canvas) {
        val r = engine.room
        fillRect(0f, 0f, Cfg.LW, Cfg.LH, 0xFF0D0D0F.toInt())
        paint.style = Paint.Style.FILL
        paint.color = 0xFFFFFFFF.toInt()
        paint.alpha = 7
        var px = 0f
        while (px < Cfg.LW) { canvas.drawRect(px, 0f, px + 1f, Cfg.LH, paint); px += 128f }
        paint.alpha = 255

        // static tiles
        for (row in 0 until 22) {
            for (col in 0 until 40) {
                if (r.isStaticSolid(col, row)) drawTile(canvas, col * 32f, row * 32f, !r.isStaticSolid(col, row - 1))
            }
        }
        // dynamic floors - collapse/blink/hide look exactly like normal tiles
        for (t in r.collapseTiles) {
            if (t.state < 2) drawTile(canvas, t.col * 32f, t.row * 32f, true)
        }
        for (seg in r.blinkSegs) {
            if (seg.on) {
                for (c in seg.c0..seg.c1) drawTile(canvas, c * 32f, seg.row * 32f, true)
            }
            // while off: absolutely nothing is drawn
        }
        for (t in r.hideTiles) {
            if (t.revealed) drawTile(canvas, t.col * 32f, t.row * 32f, true)
            // while hidden: no shimmer, no outline, nothing
        }

        // drop slabs (visible objects, chains to the ceiling)
        for (s in r.dropSlabs) {
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 2f
            paint.color = 0xFF73737D.toInt()
            for (i in 1..3) {
                val cx = s.cx - s.w / 2f + s.w * i.toFloat() / 4f
                canvas.drawLine(cx, 32f, cx, s.cy - 16f, paint)
            }
            paint.style = Paint.Style.FILL
            paint.strokeWidth = 1f
            val rect = s.rect()
            fillRect(rect.left, rect.top, s.w, 32f, 0xFF4C4752.toInt())
            fillRect(rect.left, rect.top, s.w, 4f, 0xFF7A7384.toInt())
            fillRect(rect.left, rect.bottom - 4f, s.w, 4f, 0xFF2E2B33.toInt())
        }

        // moving platforms
        for (plat in r.platforms) {
            paint.style = Paint.Style.FILL
            paint.color = 0xFF8C8C96.toInt()
            paint.alpha = 120
            var tx = plat.baseCx - 64f
            while (tx <= plat.baseCx + 64f) {
                canvas.drawCircle(tx, plat.topY + 7f, 1.6f, paint)
                tx += 12f
            }
            paint.alpha = 255
            val rect = plat.rect()
            fillRect(rect.left, rect.top, plat.w, 14f, 0xFF4D808C.toInt())
            fillRect(rect.left, rect.top, plat.w, 4f, 0xFF73ADD9.toInt())
            fillRect(rect.left, rect.bottom - 3f, plat.w, 3f, 0xFF2E4D54.toInt())
        }

        // teleport walls (appear without warning; faintly wrong shade is the only cue)
        for (t in r.teleports) {
            if (t.state != 1) continue
            val rect = t.wallRect()
            fillRect(rect.left, rect.top, rect.width(), rect.height(), 0xFF4C4561.toInt())
            fillRect(rect.left, rect.top, rect.width(), 3f, 0xFF6B6399.toInt())
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 2f
            paint.color = 0xFF292733.toInt()
            for (rowI in 0..2) {
                val yy = rect.top + 18f + rowI * 18f
                if (yy < rect.bottom) canvas.drawLine(rect.left + 2f, yy, rect.right - 2f, yy, paint)
            }
            paint.style = Paint.Style.FILL
            paint.strokeWidth = 1f
        }

        // spikes: real and fake are pixel-identical (fake = no hitbox only)
        for (s in r.spikes) drawSpikes(canvas, s.drawLeft(), s.bottom, 22f)
        for (s in r.fakeSpikes) drawSpikes(canvas, s.drawLeft(), s.bottom, 22f)
        // delay spikes: nothing drawn until they erupt
        for (d in r.delays) {
            if (d.ext > 0.02f) drawSpikes(canvas, d.cx - 16f, d.bottom, 24f * d.ext)
        }

        // slide spike mounts: plain grey blocks, blade only visible while firing
        for (s in r.slides) {
            fillRect(s.mx - 9f, s.my - 18f, 18f, 36f, 0xFF33333B.toInt())
            fillRect(s.mx - 9f, s.my - 18f, 18f, 4f, 0xFF73737D.toInt())
            if (s.len > 6f) {
                val tipX = s.mx + s.dir * s.len
                val baseY = s.my + 6f
                fillRect(min(s.mx, tipX), baseY - 5f, abs(tipX - s.mx), 10f, 0xFF9E9EA8.toInt())
                var fx = s.dir * 10f
                while (abs(fx) < s.len - 4f) {
                    triPath.reset()
                    triPath.moveTo(s.mx + fx - s.dir * 7f, baseY - 4f)
                    triPath.lineTo(s.mx + fx, baseY - 12f)
                    triPath.lineTo(s.mx + fx - s.dir * 7f, baseY + 4f)
                    triPath.close()
                    paint.style = Paint.Style.FILL
                    paint.color = 0xFFE63946.toInt()
                    canvas.drawPath(triPath, paint)
                    fx += s.dir * 16f
                }
            }
        }

        // chase balls: a spiked ball sitting there. Asleep or awake, no tells.
        for (b in r.chaseBalls) {
            if (b.state == 3) continue
            for (i in 0 until 8) {
                val a = b.angle + (2.0 * Math.PI * i / 8.0).toFloat()
                val tipX = b.x + cos(a) * 23f
                val tipY = b.y + sin(a) * 23f
                val b1x = b.x + cos(a - 0.24f) * 15f
                val b1y = b.y + sin(a - 0.24f) * 15f
                val b2x = b.x + cos(a + 0.24f) * 15f
                val b2y = b.y + sin(a + 0.24f) * 15f
                triPath.reset()
                triPath.moveTo(b1x, b1y)
                triPath.lineTo(tipX, tipY)
                triPath.lineTo(b2x, b2y)
                triPath.close()
                paint.style = Paint.Style.FILL
                paint.color = 0xFFE63946.toInt()
                canvas.drawPath(triPath, paint)
            }
            paint.color = 0xFF3D3D47.toInt()
            canvas.drawCircle(b.x, b.y, 15f, paint)
            paint.color = 0xFF575763.toInt()
            canvas.drawCircle(b.x - 3f, b.y - 3f, 9f, paint)
        }

        // bomb spawners + falling bombs (no shadow, no landing marker)
        for (b in r.bombSpawners) {
            fillRect(b.sx - 16f, b.sy - 16f, 32f, 18f, 0xFF38383F.toInt())
            fillRect(b.sx - 16f, b.sy + 0f, 32f, 3f, 0xFFB82E3A.toInt())
            if (b.state == 1) drawBomb(canvas, b.bx, b.by, r.time)
        }

        // sabotage buttons + their bombs (race only)
        for (btn in r.sabButtons) {
            val ready = engine.race && btn.cooldown <= 0f
            fillRect(btn.cx - 22f, Cfg.FLOOR_TOP - 4f, 44f, 4f, 0xFF52525C.toInt())
            val col = if (ready) 0xFFE63946.toInt() else 0xFF665C61.toInt()
            fillRect(btn.cx - 18f, Cfg.FLOOR_TOP - 12f, 36f, 9f, col)
            for (b in btn.bombs) drawBomb(canvas, b.x, b.y, r.time)
        }

        // spring pads (the pad itself is an object; its absurd launch is the surprise)
        for (s in r.springs) {
            val squash = 1f - 0.55f * s.compress
            val springH = 14f * squash
            fillRect(s.cx - 17f, s.bottom - 4f, 34f, 4f, 0xFF595963.toInt())
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 2.5f
            paint.color = 0xFFBFBFBF.toInt()
            var lx = s.cx - 12f
            var ly = s.bottom - 4f
            for (i in 0 until 3) {
                val nx = lx + 8f
                val ny = ly - springH * 0.33f
                canvas.drawLine(lx, ly, nx, ny, paint)
                lx = nx + 8f
                ly = ny - springH * 0.01f
                canvas.drawLine(nx, ny, lx, ly, paint)
            }
            paint.style = Paint.Style.FILL
            paint.strokeWidth = 1f
            val topY = s.bottom - 4f - springH - 5f
            fillRect(s.cx - 17f, topY, 34f, 6f, 0xFFE63946.toInt())
            triPath.reset()
            triPath.moveTo(s.cx - 6f, topY + 4f)
            triPath.lineTo(s.cx, topY - 1f)
            triPath.lineTo(s.cx + 6f, topY + 4f)
            triPath.close()
            paint.color = 0xFFFFFFFF.toInt()
            canvas.drawPath(triPath, paint)
        }

        // coins: safe and exploding coins are drawn identically
        for (c in r.coins) {
            if (c.taken || c.dead) continue
            drawCoin(canvas, c.x, c.y, r.time * 3f)
        }

        // purple key: faint shimmer only when a player is close (secret hunting aid)
        if (engine.level.keyId > 0 && !r.keyTaken && r.keyX > 0f) {
            val owned = save.hasKey(engine.level.keyId)
            var alpha = 0.14f
            if (!owned) {
                val p = engine.nearestAlivePlayer(r.keyX, r.keyY)
                if (p != null) {
                    val dx = p.x - r.keyX
                    val dy = p.y - r.keyY
                    val d = kotlin.math.sqrt(dx * dx + dy * dy)
                    alpha = (1.15f - d / 150f).coerceIn(0.18f, 1f)
                }
            }
            drawKey(canvas, r.keyX, r.keyY + sin(r.time * 2.2f) * 2f, alpha)
        }

        // doors: real and fake are the same drawing (only the hitboxes differ)
        val openAmt = if (engine.clearPending) (engine.clearT / 0.4f).coerceIn(0f, 1f) else 0f
        if (r.fakeDoorX > 0f) drawDoorShape(canvas, r.fakeDoorX, Cfg.FLOOR_TOP, 0f)
        if (r.doorX > 0f) {
            if (engine.level.isSecret()) {
                drawPurpleDoor(canvas, r.doorX, Cfg.FLOOR_TOP, openAmt)
            } else {
                drawDoorShape(canvas, r.doorX, Cfg.FLOOR_TOP, openAmt)
            }
        }
    }

    private fun drawPurpleDoor(canvas: Canvas, cx: Float, bottomY: Float, openAmt: Float) {
        val w = 46f
        val h = 66f
        val x = cx - w / 2f
        val y = bottomY - h
        fillRect(x, y, w, h, 0xFF9D4EDD.toInt())
        val shrink = w * openAmt.coerceIn(0f, 1f) * 0.8f
        fillRect(x + 5f, y + 5f, w - 10f - shrink, h - 8f, 0xFFB877E8.toInt())
        fillRect(cx - 2f, y + 4f, 4f, h - 8f, 0xFF9D4EDD.toInt())
        paint.style = Paint.Style.FILL
        paint.color = 0xFF26201A.toInt()
        canvas.drawCircle(x + w - shrink - 12f, bottomY - 30f, 3.5f, paint)
        canvas.drawCircle(x + 12f, bottomY - 30f, 3.5f, paint)
    }

    private fun drawTile(canvas: Canvas, x: Float, y: Float, exposedTop: Boolean) {
        fillRect(x, y, 32f, 32f, 0xFF3A3A42.toInt())
        if (exposedTop) fillRect(x, y, 32f, 3f, 0xFF52525C.toInt())
        fillRect(x, y + 29f, 32f, 3f, 0xFF26262C.toInt())
    }

    private fun drawSpikes(canvas: Canvas, left: Float, bottom: Float, h: Float) {
        paint.style = Paint.Style.FILL
        paint.color = 0xFFE63946.toInt()
        triPath.reset()
        triPath.moveTo(left, bottom)
        triPath.lineTo(left + 8f, bottom - h)
        triPath.lineTo(left + 16f, bottom)
        triPath.lineTo(left + 24f, bottom - h)
        triPath.lineTo(left + 32f, bottom)
        triPath.close()
        canvas.drawPath(triPath, paint)
    }

    private fun drawBomb(canvas: Canvas, x: Float, y: Float, t: Float) {
        paint.style = Paint.Style.FILL
        paint.color = 0xFF141417.toInt()
        canvas.drawCircle(x, y, 12f, paint)
        paint.color = 0xFF595963.toInt()
        canvas.drawCircle(x - 4f, y - 4f, 4f, paint)
        paint.strokeStyle()
        paint.strokeWidth = 2f
        paint.color = 0xFFFFC14D.toInt()
        val sx = x + 2f + sin(t * 31f) * 3f
        canvas.drawLine(x, y - 15f, sx, y - 20f, paint)
        paint.style = Paint.Style.FILL
        canvas.drawCircle(sx, y - 20f, 2.6f, paint)
        paint.strokeWidth = 1f
    }

    private fun drawCoin(canvas: Canvas, x: Float, y: Float, spin: Float) {
        val squish = abs(cos(spin)) * 0.7f + 0.3f
        paint.style = Paint.Style.FILL
        paint.color = 0xFFD98A1F.toInt()
        canvas.drawOval(RectF(x - 11f, y - 11f, x + 11f, y + 11f), paint)
        paint.color = 0xFFFFD166.toInt()
        canvas.drawOval(RectF(x - 11f * squish, y - 8.5f, x + 11f * squish, y + 8.5f), paint)
        paint.color = 0xFFFFE29A.toInt()
        canvas.drawOval(RectF(x - 5f * squish, y - 5f, x + 5f * squish, y + 5f), paint)
    }

    private fun drawKey(canvas: Canvas, x: Float, y: Float, alphaF: Float) {
        val a = (alphaF * 255f).toInt().coerceIn(0, 255)
        paint.style = Paint.Style.FILL
        paint.color = 0xFF9D4EDD.toInt()
        paint.alpha = a / 4
        canvas.drawCircle(x, y, 17f, paint)
        paint.alpha = a
        canvas.drawCircle(x - 6f, y, 6.5f, paint)
        paint.color = 0xFF0D0D12.toInt()
        canvas.drawCircle(x - 6f, y, 3f, paint)
        paint.color = 0xFF9D4EDD.toInt()
        canvas.drawRect(x - 3f, y - 2.5f, x + 12f, y + 2.5f, paint)
        canvas.drawRect(x + 8f, y + 2.5f, x + 12f, y + 8.5f, paint)
        canvas.drawRect(x + 3f, y + 2.5f, x + 7f, y + 7.5f, paint)
        paint.alpha = 255
    }

    private fun drawParticles(canvas: Canvas) {
        paint.style = Paint.Style.FILL
        for (p in engine.particles) {
            val frac = (p.life / p.maxLife).coerceIn(0f, 1f)
            val s = p.size * (0.4f + 0.6f * frac)
            paint.color = p.color
            paint.alpha = (frac * 255f).toInt().coerceIn(0, 255)
            canvas.drawRect(p.x - s / 2f, p.y - s / 2f, p.x + s / 2f, p.y + s / 2f, paint)
        }
        paint.alpha = 255
    }

    private fun drawPlayer(canvas: Canvas, p: PlayerState) {
        if (p.dead) return
        var body = if (p.idx == 0) 0xFFF2F2F2.toInt() else 0xFF9EE0FF.toInt()
        if (p.reverseT > 0f) body = blendColor(body, 0xFF73BFFF.toInt(), 0.55f)

        var sx = 1f
        var sy = 1f
        if (p.stretchT > 0f) {
            val k = (p.stretchT / 0.12f).coerceIn(0f, 1f)
            sy = 1f + 0.22f * k
            sx = 1f - 0.15f * k
        } else if (p.squashT > 0f) {
            val k = (p.squashT / 0.12f).coerceIn(0f, 1f)
            sy = 1f - 0.30f * k
            sx = 1f + 0.25f * k
        }

        canvas.save()
        canvas.translate(p.x, p.y)
        canvas.scale(sx, sy)

        val legCol = blendColor(body, 0xFF000000.toInt(), 0.3f)
        var legL = 0f
        var legR = 0f
        val running = p.onFloor && abs(p.vx) > 12f
        if (!p.onFloor) { legL = -0.5f; legR = 0.5f }
        else if (running) {
            val phase = (p.runPhase.toInt() % 2)
            legL = if (phase == 0) 1f else -0.5f
            legR = if (phase == 0) -0.5f else 1f
        }
        val footY = if (p.onFloor) 8f else 6f
        fillRect(-5f + legL, footY, 4f, 2f, legCol)
        fillRect(1f + legR, footY, 4f, 2f, blendColor(legCol, 0xFF000000.toInt(), 0.2f))

        fillRect(-7f, -10f, 14f, 19f, body)
        fillRect(-7f, -10f, 14f, 2f, blendColor(body, 0xFFFFFFFF.toInt(), 0.12f))
        fillRect(-7f, 8f, 14f, 1f, blendColor(body, 0xFF000000.toInt(), 0.25f))
        if (p.idx == 1) {
            fillRect(-7f, -10f, 14f, 4f, 0xFF3385D6.toInt())
        } else {
            fillRect(-7f, -10f, 14f, 2f, 0xFFBF404C.toInt())
        }
        val ex = 2f * p.facing
        val ey = (p.vy * 0.004f).coerceIn(-1.5f, 1.5f) * p.gravityDir.toFloat()
        fillRect(-4f + ex, -4f + ey, 2f, 3f, 0xFF0D0D12.toInt())
        fillRect(2f + ex, -4f + ey, 2f, 3f, 0xFF0D0D12.toInt())

        canvas.restore()
    }

    private fun blendColor(c1: Int, c2: Int, t: Float): Int {
        val r = (((c1 shr 16) and 0xFF) * (1f - t) + ((c2 shr 16) and 0xFF) * t).toInt()
        val g = (((c1 shr 8) and 0xFF) * (1f - t) + ((c2 shr 8) and 0xFF) * t).toInt()
        val b = (((c1 shr 0) and 0xFF) * (1f - t) + ((c2 shr 0) and 0xFF) * t).toInt()
        return (0xFF shl 24) or (r shl 16) or (g shl 8) or b
    }

    private fun Paint.strokeStyle() {
        style = Paint.Style.STROKE
    }

    private fun drawHud(canvas: Canvas) {
        val lv = engine.level
        text(lv.label(), 18f, 36f, 30f, 0xFFF2F2F2.toInt(), Paint.Align.LEFT)
        // NOTE: no stage title/hint line - nothing in this port tells you what's coming.

        text(formatTime(engine.stageTime), Cfg.LW - 18f, 34f, 26f, 0xFFF2F2F2.toInt(), Paint.Align.RIGHT)
        text("DEATHS " + save.getDeaths(lv.door, lv.stage), Cfg.LW - 18f, 62f, 20f, 0xFFFFD166.toInt(), Paint.Align.RIGHT)
        text("COINS " + engine.coins, Cfg.LW - 18f, 88f, 20f, 0xFFFFD166.toInt(), Paint.Align.RIGHT)
        text("KEYS " + save.keyCount() + "/10", Cfg.LW - 18f, 114f, 20f, 0xFF9D4EDD.toInt(), Paint.Align.RIGHT)

        if (engine.race) {
            text("P1 " + pips(engine.raceWins[0]) + "  vs  " + pips(engine.raceWins[1]) + " P2",
                Cfg.LW / 2f, 36f, 24f, 0xFFF2F2F2.toInt())
        }

        // pause button
        addBtn("pause", "II", Cfg.LW - 64f, 138f, 52f, 52f, textSize = 22f)
        drawBtn(canvas, buttons.last())

        // skip button after 5 attempt deaths
        if (!engine.race && engine.attemptDeaths >= 5 && !engine.clearPending) {
            addBtn("skip", "SKIP STAGE (" + engine.attemptDeaths + ")", 520f, 496f, 240f, 58f, textSize = 23f)
            drawBtn(canvas, buttons.last())
        }

        if (engine.bannerT > 0f) {
            val a = (engine.bannerT / 0.4f).coerceIn(0f, 1f)
            paint.alpha = (a * 255f).toInt().coerceIn(0, 255)
            cfg(engine.bannerColor, 44f)
            paint.alpha = (a * 255f).toInt().coerceIn(0, 255)
            canvas.drawText(engine.banner, Cfg.LW / 2f, 140f, paint)
            paint.alpha = 255
        }

        if (engine.flashA > 0f) {
            paint.style = Paint.Style.FILL
            paint.color = 0xFFE63946.toInt()
            paint.alpha = (engine.flashA * 255f).toInt().coerceIn(0, 255)
            canvas.drawRect(0f, 0f, Cfg.LW, Cfg.LH, paint)
            paint.alpha = 255
        }
    }

    private fun pips(wins: Int): String {
        val sb = StringBuilder()
        for (i in 0 until 5) sb.append(if (i < wins) "[X]" else "[ ]")
        return sb.toString()
    }

    private fun drawTouchControls(canvas: Canvas) {
        val rects = moveRects()
        for ((slot, r) in rects) {
            val pressed = pointerSlots.values.contains(slot)
            val isP2 = slot.startsWith("P2")
            paint.style = Paint.Style.FILL
            paint.color = if (pressed) 0xB3E63946.toInt() else 0x69191924.toInt()
            canvas.drawRoundRect(r, 16f, 16f, paint)
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 2f
            paint.color = if (isP2) 0xFFBFE9FF.toInt() else 0xFFFFFFFF.toInt()
            paint.alpha = 120
            canvas.drawRoundRect(r, 16f, 16f, paint)
            paint.style = Paint.Style.FILL
            paint.alpha = 235
            val label = when (slot.substring(2)) {
                "L" -> "<"
                "R" -> ">"
                else -> "JUMP"
            }
            val size = if (label == "JUMP") 24f else 36f
            text(label, r.centerX(), r.centerY() + size * 0.36f, size,
                if (isP2) 0xFFBFE9FF.toInt() else 0xFFFFFFFF.toInt())
            paint.alpha = 255
            paint.strokeWidth = 1f
        }
        if (engine.race) {
            text("P1", 170f, 596f, 18f, 0xFFF2F2F2.toInt())
            text("P2", 1110f, 596f, 18f, 0xFFBFE9FF.toInt())
        }
    }

    private fun drawPause(canvas: Canvas) {
        fillRect(0f, 0f, Cfg.LW, Cfg.LH, 0xB3000000.toInt())
        val px = (Cfg.LW - 340f) / 2f
        val py = (Cfg.LH - 360f) / 2f
        panel(canvas, px, py, 340f, 360f)
        text("PAUSED", Cfg.LW / 2f, py + 52f, 34f, 0xFFF2F2F2.toInt())
        var y = py + 76f
        addBtn("resume", "RESUME", px + 30f, y, 280f, 54f, textSize = 25f); y += 66f
        addBtn("restart", "RESTART STAGE", px + 30f, y, 280f, 54f, textSize = 25f); y += 66f
        addBtn("pause_settings", "SETTINGS", px + 30f, y, 280f, 54f, textSize = 25f); y += 66f
        addBtn("quit_doors", "QUIT TO DOORS", px + 30f, y, 280f, 54f, textSize = 25f)
        for (b in buttons) drawBtn(canvas, b)
    }

    private fun drawEndPanel(canvas: Canvas) {
        fillRect(0f, 0f, Cfg.LW, Cfg.LH, 0x99000000.toInt())
        val px = (Cfg.LW - 540f) / 2f
        val py = (Cfg.LH - 440f) / 2f
        panel(canvas, px, py, 540f, 440f)
        val mode = engine.panelMode
        val lines = mutableListOf<String>()
        var title = ""
        var primary = "NEXT >"
        var secondary = "DOOR SELECT"
        when (mode) {
            "true_ending" -> {
                title = "TRUE ENDING"
                lines.add("The double-purple door closes behind you.")
                lines.add("")
                lines.add("Total deaths: " + save.totalDeaths())
                lines.add("Purple keys: " + save.keyCount() + "/10")
                lines.add("Best time here: " + formatTime(save.getBestTime(17, 1)))
                lines.add("")
                lines.add("Thanks for playing TRUST ISSUES.")
                lines.add("You trusted nothing. It worked.")
                primary = "TITLE"
            }
            "game_complete" -> {
                title = "YOU BEAT TRUST ISSUES!"
                if (save.completedCount() >= 80) lines.add("All 80 doors cleared!")
                else lines.add("All 16 doors cleared!")
                if (save.allKeysFound()) lines.add("The SECRET DOOR (17) is open in door select.")
                else lines.add(save.keyCount().toString() + "/10 purple keys found...")
                lines.add("")
                lines.add("Total deaths: " + save.totalDeaths())
                lines.add("Stages cleared: " + save.completedCount() + "/80")
                primary = "TITLE"
            }
            "race_match" -> {
                val winner = if (engine.raceWins[0] >= 3) 1 else 2
                title = "P" + winner + " WINS THE MATCH!"
                lines.add("P1 " + engine.raceWins[0] + " - " + engine.raceWins[1] + " P2")
                lines.add("Best of 5 rounds on Door " + engine.level.door + "-" + engine.level.stage + ".")
                primary = "REMATCH"
                secondary = "TITLE"
            }
        }
        text(title, Cfg.LW / 2f, py + 62f, if (mode == "race_match") 36f else 40f, 0xFFFFD166.toInt())
        var ly = py + 110f
        for (line in lines) {
            if (line.isNotEmpty()) text(line, Cfg.LW / 2f, ly, 22f, 0xFFB8B8C2.toInt(), bold = false)
            ly += 30f
        }
        addBtn("panel_primary", primary, px + 40f, py + 290f, 460f, 56f, textSize = 26f)
        addBtn("panel_secondary", secondary, px + 40f, py + 356f, 460f, 54f, textSize = 26f)
        for (b in buttons) drawBtn(canvas, b)
    }
}
