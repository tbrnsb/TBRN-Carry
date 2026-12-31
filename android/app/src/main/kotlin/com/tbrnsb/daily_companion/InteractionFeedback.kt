package com.tbrnsb.daily_companion

import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.os.Build
import android.os.SystemClock
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.view.HapticFeedbackConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** Attached and released with the foreground Flutter engine. */
@Suppress("DEPRECATION")
internal class InteractionFeedback(private val activity: Activity, messenger: BinaryMessenger) {
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val motor by lazy {
        val managed = if (Build.VERSION.SDK_INT >= 31) {
            activity.getSystemService(android.os.VibratorManager::class.java)?.defaultVibrator
        } else null
        managed?.takeIf { it.hasVibrator() }
            ?: (activity.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)
    }
    private val receipt = MethodChannel(messenger, "companion/receipt")
    private val touch = MethodChannel(messenger, "companion/touch")
    private val sounds = SoundPool.Builder().setMaxStreams(1)
        .setAudioAttributes(AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
        .build()
    private var loaded = false
    private var loadFailed = false
    private var released = false
    private data class Pending(val time: Long, val volume: Int, val preview: Boolean)
    private var pending: Pending? = null
    private val feed: Int
    private val adjustable get() = Build.VERSION.SDK_INT >= 26 && motor?.hasAmplitudeControl() == true
    private val mediaLevel get() = audio.getStreamVolume(AudioManager.STREAM_MUSIC)
    private val ringerOn get() = audio.ringerMode == AudioManager.RINGER_MODE_NORMAL

    init {
        sounds.setOnLoadCompleteListener { _, _, status ->
            if (!released) {
                loaded = status == 0
                loadFailed = !loaded
                val request = pending
                pending = null
                if (loaded && request != null && SystemClock.elapsedRealtime() - request.time < 1000) {
                    play(request.volume, request.preview)
                }
            }
        }
        feed = sounds.load(activity.applicationContext, R.raw.receipt_feed, 1)
        if (feed == 0) loadFailed = true
        receipt.setMethodCallHandler { call, result ->
            when (call.method) {
                "feed", "preview" -> {
                    val volume = (call.arguments as? Number)?.toInt()?.coerceIn(0, 100) ?: 100
                    val status = runCatching { play(volume, call.method == "preview") }
                        .getOrDefault("Android couldn’t play the sound.")
                    result.success(if (call.method == "preview") status else null)
                }
                else -> result.notImplemented()
            }
        }
        touch.setMethodCallHandler { call, result ->
            when (call.method) {
                "systemSettings" -> result.success(runCatching {
                    activity.startActivity(android.content.Intent(Settings.ACTION_SOUND_SETTINGS))
                    true
                }.getOrDefault(false))
                "status" -> result.success(runCatching { deviceStatus() }.getOrDefault("Device status unavailable"))
                "pulse", "preview" -> {
                    val kind = call.argument<String>("kind") ?: "tap"
                    val level = call.argument<Int>("intensity")?.coerceIn(0, 100) ?: 75
                    val direct = call.argument<Boolean>("direct") == true
                    val attempt = runCatching { pulse(kind, level, direct) }
                    if (call.method == "preview") {
                        result.success(attempt.getOrNull() ?: "Android couldn’t start vibration.")
                    } else {
                        // A muted, zero-strength or unfocused request is a
                        // deliberate stop. Only retry an actual API failure.
                        result.success(attempt.isSuccess)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun touchEnabled(): Boolean {
        // The decor view controls View feedback, not the direct vibrator service.
        // On Android 16 a CMF can report a positive intensity while the
        // separate touch switch suppresses every USAGE_TOUCH request.
        return Settings.System.getInt(
            activity.contentResolver, Settings.System.HAPTIC_FEEDBACK_ENABLED, 1
        ) == 1
    }

    private fun deviceStatus() = listOf(
        when {
            motor?.hasVibrator() != true -> "No vibrator detected"
            !touchEnabled() -> "Android touch feedback is off"
            adjustable -> "Motor detected · Android controls touch vibration"
            else -> "Strength changes pulse length"
        },
        "Media volume $mediaLevel/${audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)}",
        when {
            loadFailed -> "Printer audio unavailable"
            !loaded -> "Printer audio loading"
            !ringerOn -> "Silent mode mutes automatic prints"
            else -> "Printer audio ready"
        }
    ).joinToString(" · ")

    private fun play(volume: Int, preview: Boolean): String {
        pending = null
        if (released || !activity.hasWindowFocus()) return "Return to the app and try again."
        if (volume <= 0) return "Raise the receipt volume."
        if (mediaLevel == 0) return "Turn up your phone’s media volume."
        if (!preview && !ringerOn) return "Silent mode"
        if (loadFailed) return "Printer audio unavailable."
        if (!loaded) {
            pending = Pending(SystemClock.elapsedRealtime(), volume, preview)
            return "Loading printer audio…"
        }
        val gain = volume / 100f
        return if (sounds.play(feed, gain, gain, 1, 0, 1f) != 0) "Sound started at $volume%."
        else "Android couldn’t start playback."
    }

    private val view get() = activity.window.decorView
    private var secondTap: Runnable? = null

    // A vendor may tune the system's clicks differently from raw waveforms.
    // Use the foreground view so Android still applies the user's touch policy.
    private fun systemClick(kind: String, level: Int): Boolean {
        val effect = when {
            level <= 30 -> HapticFeedbackConstants.CLOCK_TICK
            level <= 60 -> HapticFeedbackConstants.CONTEXT_CLICK
            kind == "motor" || level >= 90 -> HapticFeedbackConstants.LONG_PRESS
            Build.VERSION.SDK_INT >= 30 && (kind == "warning" || kind == "error") ->
                HapticFeedbackConstants.REJECT
            Build.VERSION.SDK_INT >= 30 && (kind == "success" || kind == "delete") ->
                HapticFeedbackConstants.CONFIRM
            kind == "select" && Build.VERSION.SDK_INT >= 34 ->
                HapticFeedbackConstants.SEGMENT_TICK
            kind == "select" -> HapticFeedbackConstants.CONTEXT_CLICK
            else -> HapticFeedbackConstants.VIRTUAL_KEY
        }
        return view.performHapticFeedback(effect)
    }

    private fun pulse(kind: String, level: Int, direct: Boolean): String {
        if (released || !activity.hasWindowFocus()) return "Return to the app and try again."
        if (!touchEnabled()) return "Turn on Touch feedback in Android’s Vibration and haptics settings, then try again."
        if (level == 0) return "Raise haptic intensity."
        secondTap?.let { view.removeCallbacks(it) }
        secondTap = null
        val vibrator = motor?.takeIf { it.hasVibrator() }
        if ((!direct || vibrator == null) && runCatching { systemClick(kind, level) }.getOrDefault(false)) {
            if (kind == "motor") {
                secondTap = Runnable {
                    if (!released && activity.hasWindowFocus()) {
                        runCatching { systemClick(kind, level) }
                    }
                }.also { view.postDelayed(it, 230) }
            }
            return if (kind == "motor") "Two Android taps requested. If you felt nothing, try Direct pulses."
                else "Android touch feedback requested."
        }
        if (vibrator == null) return "No vibrator detected."
        // The view can decline a feedback effect. Try the motor once with
        // explicit touch usage, which is also subject to system settings.
        val strength = level / 100.0
        val baseMs = when (kind) {
            "select" -> 32
            "motor" -> 110
            "success", "delete" -> 59
            "warning", "error" -> 44
            else -> 44
        }
        val amplitudeControl = adjustable
        val duration = (baseMs * if (amplitudeControl) (.65 + .35 * strength)
            else (.35 + 1.4 * strength)).roundToInt().toLong()
        val twice = kind == "motor" || kind == "warning" || kind == "error"
        val timings = longArrayOf(0, duration, 85, duration)
        val legacy = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build()
        if (Build.VERSION.SDK_INT >= 26) {
            val amplitude = if (amplitudeControl) (115 + 140 * strength).roundToInt().coerceIn(1, 255)
                else VibrationEffect.DEFAULT_AMPLITUDE
            val effect = if (twice) {
                VibrationEffect.createWaveform(timings, intArrayOf(0, amplitude, 0, amplitude), -1)
            } else VibrationEffect.createOneShot(duration, amplitude)
            if (Build.VERSION.SDK_INT >= 33) {
                val attributes = VibrationAttributes.Builder().setUsage(VibrationAttributes.USAGE_TOUCH).build()
                vibrator.vibrate(effect, attributes)
            } else vibrator.vibrate(effect, legacy)
        } else if (twice) vibrator.vibrate(timings, -1, legacy)
        else vibrator.vibrate(duration, legacy)
        return if (kind == "motor") "Two pulses requested at $level%. If you feel nothing, check Vibration and haptics → Touch feedback in Android settings."
            else "Direct pulse requested at $level%."
    }

    fun close() {
        released = true
        secondTap?.let { view.removeCallbacks(it) }
        secondTap = null
        pending = null
        receipt.setMethodCallHandler(null)
        touch.setMethodCallHandler(null)
        sounds.setOnLoadCompleteListener(null)
        sounds.release()
    }
}
