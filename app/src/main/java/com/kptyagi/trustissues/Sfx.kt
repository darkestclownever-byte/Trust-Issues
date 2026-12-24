package com.kptyagi.trustissues

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import java.util.Random
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/**
 * All audio is synthesized into PCM buffers at boot and played through
 * AudioTrack - no audio files, same recipes as the Godot version:
 * jump = rising square blip, death = descending saw + noise, door =
 * two-note chime, key = arpeggio, ambient = quiet looping low drone.
 */
object Sfx {

    private const val SR = 22050
    private const val SQUARE = 0
    private const val SAW = 1
    private const val SINE = 2
    private const val NOISE = 3

    private val sounds = HashMap<String, ShortArray>()
    private var sfxVol = 0.9f
    private var musicVol = 0.7f
    private var droneTrack: AudioTrack? = null

    @Volatile
    private var droneRunning = false

    fun init(music: Float, sfx: Float) {
        musicVol = music
        sfxVol = sfx
        if (sounds.isEmpty()) {
            sounds["jump"] = tone(280.0, 660.0, 0.12, SQUARE, 0.35)
            sounds["spring"] = tone(180.0, 920.0, 0.22, SQUARE, 0.35)
            sounds["death"] = tone(620.0, 70.0, 0.30, SAW, 0.55, 0.45)
            sounds["explosion"] = tone(240.0, 40.0, 0.45, NOISE, 0.8)
            sounds["door"] = melody(listOf(659.0, 988.0), 0.09, SINE, 0.5)
            sounds["key"] = melody(listOf(523.0, 659.0, 784.0, 1047.0), 0.07, SQUARE, 0.32)
            sounds["coin"] = tone(880.0, 1420.0, 0.09, SQUARE, 0.3)
            sounds["click"] = tone(760.0, 760.0, 0.045, SQUARE, 0.3)
            sounds["land"] = tone(140.0, 65.0, 0.07, SINE, 0.4)
            sounds["trap_fire"] = tone(210.0, 90.0, 0.09, SAW, 0.4)
            sounds["reverse"] = melody(listOf(440.0, 330.0, 440.0), 0.07, SQUARE, 0.32)
            sounds["flip"] = tone(300.0, 900.0, 0.18, SINE, 0.4)
            sounds["teleport"] = tone(1200.0, 200.0, 0.12, SAW, 0.35)
            sounds["win"] = melody(listOf(523.0, 659.0, 784.0, 1047.0, 1319.0), 0.10, SQUARE, 0.35)
            sounds["skip"] = melody(listOf(784.0, 523.0), 0.09, SINE, 0.4)
        }
        startDrone()
    }

    fun setSfxVolume(v: Float) { sfxVol = v.coerceIn(0f, 1f) }

    fun setMusicVolume(v: Float) {
        musicVol = v.coerceIn(0f, 1f)
        try { droneTrack?.setVolume(musicVol * 0.45f) } catch (e: Exception) { }
    }

    fun shutdown() {
        droneRunning = false
        try { droneTrack?.stop() } catch (e: Exception) { }
        try { droneTrack?.release() } catch (e: Exception) { }
        droneTrack = null
    }

    fun play(name: String) {
        val data = sounds[name] ?: return
        try {
            val track = makeTrack(data.size * 2, AudioTrack.MODE_STATIC)
            track.write(data, 0, data.size)
            track.setVolume(sfxVol)
            track.play()
            val holdMs = (data.size * 1000L / SR) + 150L
            Handler(Looper.getMainLooper()).postDelayed({
                try { track.stop() } catch (e: Exception) { }
                try { track.release() } catch (e: Exception) { }
            }, holdMs)
        } catch (e: Exception) {
            // Audio is decoration; never crash the game over a sound.
        }
    }

    private fun makeTrack(bufferBytes: Int, mode: Int): AudioTrack {
        return AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_GAME)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(SR)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setBufferSizeInBytes(bufferBytes)
            .setTransferMode(mode)
            .build()
    }

    private fun startDrone() {
        if (droneRunning) return
        val data = makeDrone()
        try {
            val track = makeTrack(data.size * 2, AudioTrack.MODE_STREAM)
            droneTrack = track
            track.setVolume(musicVol * 0.45f)
            track.play()
            droneRunning = true
            thread(start = true, isDaemon = true, name = "trust-drone") {
                try {
                    while (droneRunning) {
                        val w = track.write(data, 0, data.size)
                        if (w < 0) break
                    }
                } catch (e: Exception) {
                    // shutting down
                }
            }
        } catch (e: Exception) {
            droneRunning = false
        }
    }

    private fun waveValue(wave: Int, phaseCycles: Double, rng: Random, noiseState: DoubleArray): Double {
        val frac = phaseCycles - floor(phaseCycles)
        return when (wave) {
            SQUARE -> if (frac < 0.5) 1.0 else -1.0
            SAW -> 2.0 * frac - 1.0
            SINE -> sin(2.0 * PI * phaseCycles)
            NOISE -> {
                val white = rng.nextDouble() * 2.0 - 1.0
                noiseState[0] += (white - noiseState[0]) * 0.35
                noiseState[0]
            }
            else -> 0.0
        }
    }

    private fun clampSample(v: Double): Short {
        val c = v.coerceIn(-1.0, 1.0) * 32767.0
        return c.toInt().coerceIn(-32768, 32767).toShort()
    }

    private fun tone(f0: Double, f1: Double, dur: Double, wave: Int, vol: Double, noiseMix: Double = 0.0): ShortArray {
        val frames = maxOf(1, (SR * dur).toInt())
        val data = ShortArray(frames)
        val rng = Random(12345)
        val noiseState = doubleArrayOf(0.0)
        var phase = 0.0
        for (i in 0 until frames) {
            val t = i.toDouble() / maxOf(1, frames - 1).toDouble()
            val freq = f0 + (f1 - f0) * t
            phase += freq / SR
            var s = waveValue(wave, phase, rng, noiseState)
            if (noiseMix > 0.0) {
                val n = waveValue(NOISE, phase * 1.7, rng, noiseState)
                s = s * (1.0 - noiseMix) + n * noiseMix
            }
            val env = min(1.0, t * 30.0) * (1.0 - t).pow(1.4)
            data[i] = clampSample(s * vol * env)
        }
        return data
    }

    private fun melody(notes: List<Double>, durEach: Double, wave: Int, vol: Double): ShortArray {
        val noteFrames = maxOf(1, (SR * durEach).toInt())
        val frames = noteFrames * notes.size
        val data = ShortArray(frames)
        val rng = Random(999)
        val noiseState = doubleArrayOf(0.0)
        var phase = 0.0
        for (i in 0 until frames) {
            val idx = min(notes.size - 1, i / noteFrames)
            val local = (i - idx * noteFrames).toDouble() / maxOf(1, noteFrames - 1).toDouble()
            phase += notes[idx] / SR
            val s = waveValue(wave, phase, rng, noiseState)
            val env = min(1.0, local * 18.0) * (1.0 - local).pow(1.1)
            data[i] = clampSample(s * vol * env)
        }
        return data
    }

    private fun makeDrone(): ShortArray {
        val frames = SR * 4
        val data = ShortArray(frames)
        for (i in 0 until frames) {
            val t = i.toDouble() / SR
            var s = sin(2.0 * PI * 55.0 * t) + 0.6 * sin(2.0 * PI * 110.0 * t) + 0.35 * sin(2.0 * PI * 165.0 * t)
            s *= 0.85 + 0.15 * sin(2.0 * PI * 0.25 * t)
            data[i] = clampSample(s * 0.14)
        }
        return data
    }

    // (cos imported for parity with the Godot recipes; kept out of the hot path)
    private fun unusedCos(x: Double): Double = cos(x)
}
