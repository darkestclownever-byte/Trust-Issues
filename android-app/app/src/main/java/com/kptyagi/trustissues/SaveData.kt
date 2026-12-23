package com.kptyagi.trustissues

import android.content.Context

/** Persists settings, per-stage deaths/clears/best times, purple keys,
 *  secret reveal and race wins in SharedPreferences (user://save.cfg equivalent). */
class SaveData(context: Context) {

    private val prefs = context.applicationContext.getSharedPreferences(
        "trust_issues_save", Context.MODE_PRIVATE
    )

    var musicVolume: Float
        get() = prefs.getFloat("music_volume", 0.7f)
        set(v) { prefs.edit().putFloat("music_volume", v.coerceIn(0f, 1f)).apply() }

    var sfxVolume: Float
        get() = prefs.getFloat("sfx_volume", 0.9f)
        set(v) { prefs.edit().putFloat("sfx_volume", v.coerceIn(0f, 1f)).apply() }

    var shakeEnabled: Boolean
        get() = prefs.getBoolean("shake_enabled", true)
        set(v) { prefs.edit().putBoolean("shake_enabled", v).apply() }

    var secretRevealed: Boolean
        get() = prefs.getBoolean("secret_revealed", false)
        set(v) { prefs.edit().putBoolean("secret_revealed", v).apply() }

    var trueEndingSeen: Boolean
        get() = prefs.getBoolean("true_ending_seen", false)
        set(v) { prefs.edit().putBoolean("true_ending_seen", v).apply() }

    var raceMatchesWon: Int
        get() = prefs.getInt("race_matches_won", 0)
        set(v) { prefs.edit().putInt("race_matches_won", v).apply() }

    private fun stageKey(prefix: String, door: Int, stage: Int): String = prefix + door + "_" + stage

    fun addDeath(door: Int, stage: Int): Int {
        val n = getDeaths(door, stage) + 1
        prefs.edit().putInt(stageKey("deaths_", door, stage), n).apply()
        return n
    }

    fun getDeaths(door: Int, stage: Int): Int = prefs.getInt(stageKey("deaths_", door, stage), 0)

    fun totalDeaths(): Int {
        var t = 0
        for (d in 1..16) for (s in 1..5) t += getDeaths(d, s)
        return t
    }

    fun markCompleted(door: Int, stage: Int, timeSec: Float = -1f) {
        val e = prefs.edit().putBoolean(stageKey("done_", door, stage), true)
        if (timeSec >= 0f) {
            val prev = getBestTime(door, stage)
            if (prev < 0f || timeSec < prev) e.putFloat(stageKey("best_", door, stage), timeSec)
        }
        e.apply()
    }

    fun isCompleted(door: Int, stage: Int): Boolean = prefs.getBoolean(stageKey("done_", door, stage), false)

    fun completedCount(): Int {
        var n = 0
        for (d in 1..16) for (s in 1..5) if (isCompleted(d, s)) n++
        return n
    }

    fun getBestTime(door: Int, stage: Int): Float = prefs.getFloat(stageKey("best_", door, stage), -1f)

    fun highestUnlockedDoor(): Int {
        var u = 1
        for (d in 1..15) if (isCompleted(d, 5)) u = d + 1
        return u
    }

    fun isDoorUnlocked(door: Int): Boolean = door <= 1 || door <= highestUnlockedDoor()

    fun nextUnfinishedStage(): Pair<Int, Int> {
        for (d in 1..16) for (s in 1..5) if (!isCompleted(d, s)) return Pair(d, s)
        return Pair(16, 5)
    }

    // Purple keys are a 10-bit mask (key ids 1..10).
    private var keysMask: Int
        get() = prefs.getInt("keys_mask", 0)
        set(v) { prefs.edit().putInt("keys_mask", v).apply() }

    fun collectKey(keyId: Int): Boolean {
        if (keyId <= 0 || hasKey(keyId)) return false
        keysMask = keysMask or (1 shl (keyId - 1))
        return true
    }

    fun hasKey(keyId: Int): Boolean = keyId in 1..10 && (keysMask and (1 shl (keyId - 1))) != 0

    fun keyCount(): Int = Integer.bitCount(keysMask)

    fun allKeysFound(): Boolean = keyCount() >= 10

    fun addRaceMatchWin() { raceMatchesWon = raceMatchesWon + 1 }

    fun resetAll() { prefs.edit().clear().apply() }
}

fun formatTime(sec: Float): String {
    if (sec < 0f) return "--:--"
    val total = sec.toInt()
    val tenth = ((sec - total) * 10f).toInt()
    return "%d:%02d.%d".format(total / 60, total % 60, tenth)
}
