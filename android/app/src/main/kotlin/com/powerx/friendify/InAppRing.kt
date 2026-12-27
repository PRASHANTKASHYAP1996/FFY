package com.powerx.friendify

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.util.Log

/**
 * Rings while Friendify's own incoming card is on screen. If the person leaves
 * the app before answering, the normal call alert takes over, so the ring is
 * never lost. Main thread only.
 */
object InAppRing {
    private const val TAG = "NativeCallInApp"
    private const val MAX_RING_MS = 60_000L
    private const val LOOP_CHECK_MS = 1_000L
    private val VIBRATION_PATTERN = longArrayOf(0L, 450L, 250L, 450L, 250L, 700L, 800L)

    private val handler = Handler(Looper.getMainLooper())
    private var call: NativeIncomingCallData? = null
    private var handedOver: NativeIncomingCallData? = null
    private var ringtone: Ringtone? = null
    private var vibrator: Vibrator? = null

    fun start(context: Context, incoming: NativeIncomingCallData) {
        val appContext = context.applicationContext
        if (NativeCallNotificationHelper.isRingOver(incoming.callId)) return
        if (call?.callId == incoming.callId) return
        silence()
        call = incoming
        handedOver = null
        // The card is on screen now, so the call alert makes way for it.
        NativeCallNotificationHelper.withdrawAlert(appContext, incoming.callId)

        val leftMs = if (incoming.expiresAtMs > 0L) {
            incoming.expiresAtMs - System.currentTimeMillis()
        } else {
            MAX_RING_MS
        }
        if (leftMs <= 0L) return
        handler.postDelayed({ stop(incoming.callId) }, leftMs.coerceAtMost(MAX_RING_MS))
        playSound(appContext)
        vibrate(appContext)
        Log.d(TAG, "native_call.in_app_ring_started")
    }

    fun stop(callId: String) {
        if (handedOver?.callId == callId.trim()) handedOver = null
        if (call?.callId != callId.trim()) return
        call = null
        silence()
        Log.d(TAG, "native_call.in_app_ring_stopped")
    }

    /** Friendify left the screen while a call was still ringing. */
    fun handOver(context: Context) {
        val ringing = call ?: return
        call = null
        silence()
        if (NativeCallNotificationHelper.isRingOver(ringing.callId) ||
            NativeCallNotificationHelper.activeOngoingCallId(context).isNotEmpty()
        ) return
        Log.d(TAG, "native_call.in_app_ring_handed_over")
        handedOver = ringing
        NativeCallNotificationHelper.postIncomingCall(context.applicationContext, ringing)
    }

    /** Back in Friendify with the call still ringing: only the card rings. */
    fun takeBack(context: Context) {
        val ringing = handedOver ?: return
        if (!MainActivity.isVisibleToUser(context)) return
        handedOver = null
        start(context, ringing)
    }

    private fun silence() {
        handler.removeCallbacksAndMessages(null)
        try {
            ringtone?.stop()
        } catch (_: Throwable) {
        }
        ringtone = null
        try {
            vibrator?.cancel()
        } catch (_: Throwable) {
        }
        vibrator = null
    }

    private fun ringAttributes(): AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    private fun ringerMode(context: Context): Int =
        (context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager)?.ringerMode
            ?: AudioManager.RINGER_MODE_NORMAL

    // Do Not Disturb set to let nothing (or only alarms) through.
    private fun isFullySilenced(context: Context): Boolean {
        val manager =
            context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
        val filter = manager?.currentInterruptionFilter ?: return false
        return filter == NotificationManager.INTERRUPTION_FILTER_NONE ||
            filter == NotificationManager.INTERRUPTION_FILTER_ALARMS
    }

    private fun playSound(context: Context) {
        if (ringerMode(context) != AudioManager.RINGER_MODE_NORMAL) return
        if (isFullySilenced(context)) return
        try {
            val tone = RingtoneManager.getRingtone(
                context,
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ) ?: return
            tone.audioAttributes = ringAttributes()
            ringtone = tone
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                tone.isLooping = true
            } else {
                handler.postDelayed(object : Runnable {
                    override fun run() {
                        val current = ringtone ?: return
                        if (!current.isPlaying) current.play()
                        handler.postDelayed(this, LOOP_CHECK_MS)
                    }
                }, LOOP_CHECK_MS)
            }
            tone.play()
        } catch (error: Throwable) {
            Log.d(TAG, "native_call.in_app_ring_sound_failed ${error.javaClass.simpleName}")
        }
    }

    @Suppress("DEPRECATION")
    private fun vibrate(context: Context) {
        if (ringerMode(context) == AudioManager.RINGER_MODE_SILENT) return
        if (isFullySilenced(context)) return
        val device = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
        if (!device.hasVibrator()) return
        vibrator = device
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                device.vibrate(
                    VibrationEffect.createWaveform(VIBRATION_PATTERN, 0),
                    ringAttributes()
                )
            } else {
                device.vibrate(VIBRATION_PATTERN, 0, ringAttributes())
            }
        } catch (error: Throwable) {
            Log.d(TAG, "native_call.in_app_ring_vibrate_failed ${error.javaClass.simpleName}")
        }
    }
}
