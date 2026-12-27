package com.powerx.friendify

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.WindowManager
import android.window.OnBackInvokedDispatcher
import java.lang.ref.WeakReference

/**
 * The full-screen ring. Drawn by Android itself, over the lock screen, so it
 * is there the moment the call arrives and Decline works even if the rest of
 * Friendify never loads.
 */
class IncomingCallActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private var ringingCallId = ""
    private var answering = false

    override fun onCreate(savedInstanceState: Bundle?) {
        showOverLockScreen()
        super.onCreate(savedInstanceState)
        current = WeakReference(this)
        @Suppress("DEPRECATION")
        window.statusBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT
            ) { }
        }
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    // Accept or Decline are the ways out, as on a phone call.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() = Unit

    override fun onStop() {
        super.onStop()
        // The call screen is up now, so this one is no longer needed.
        if (answering) finishAndRemoveTask()
    }

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        if (current?.get() === this) current = null
        super.onDestroy()
    }

    private fun handleIntent(intent: Intent) {
        val callId = intent.getStringExtra(MainActivity.EXTRA_CALL_ID)?.trim().orEmpty()
        val callerName = intent.getStringExtra(MainActivity.EXTRA_CALLER_NAME)?.trim().orEmpty()
            .ifEmpty { NativeCallNotificationHelper.callerNameFor(callId) }
        val action = intent.getStringExtra(MainActivity.EXTRA_FRIENDIFY_ACTION)?.trim().orEmpty()

        if (callId.isEmpty()) {
            finishAndRemoveTask()
            return
        }
        when (action) {
            ACTION_SHOW_RING -> showRing(
                callId,
                callerName,
                intent.getLongExtra(EXTRA_EXPIRES_AT_MS, 0L)
            )

            "answer_call" -> answer(callId, callerName)

            else -> {
                Log.d(TAG, "native_call.action_received action=$action callIdShort=${shortId(callId)}")
                MainActivity.openWithNativeCallAction(
                    context = this,
                    action = action.ifEmpty { "open_call" },
                    callId = callId,
                    source = "native_notification"
                )
                finishAndRemoveTask()
            }
        }
    }

    private fun showRing(callId: String, callerName: String, expiresAtMs: Long) {
        if (answering && ringingCallId == callId) return
        val remainingMs = if (expiresAtMs > 0L) {
            expiresAtMs - System.currentTimeMillis()
        } else {
            DEFAULT_RING_MS
        }
        if (remainingMs <= 0L || NativeCallNotificationHelper.isRingOver(callId)) {
            Log.d(TAG, "native_call.ring_already_over callIdShort=${shortId(callId)}")
            finishAndRemoveTask()
            return
        }

        answering = false
        ringingCallId = callId
        handler.removeCallbacksAndMessages(null)
        handler.postDelayed({ closeRing("no_answer") }, remainingMs)
        setContentView(
            CallScreenViews.ring(
                context = this,
                callerName = callerName.ifEmpty { "Friendify caller" },
                onAccept = { answer(callId, callerName) },
                onDecline = { decline(callId) }
            )
        )
        Log.d(TAG, "native_call.ring_shown callIdShort=${shortId(callId)}")
    }

    private fun answer(callId: String, callerName: String) {
        if (answering && ringingCallId == callId) return
        Log.d(TAG, "native_call.action_received action=answer_call callIdShort=${shortId(callId)}")
        answering = true
        ringingCallId = callId
        handler.removeCallbacksAndMessages(null)
        setContentView(CallScreenViews.connecting(this, callerName, onEnd = null))
        NativeCallNotificationHelper.cancelIncomingCall(this, callId)
        MainActivity.openWithNativeCallAction(
            context = this,
            action = "answer_call",
            callId = callId,
            source = "native_ring",
            callerName = callerName
        )
        // Normally closed in onStop, once the call screen covers this one.
        handler.postDelayed({ finishAndRemoveTask() }, ANSWER_CLOSE_LIMIT_MS)
    }

    private fun decline(callId: String) {
        sendBroadcast(IncomingCallActionReceiver.rejectIntent(this, callId))
        finishAndRemoveTask()
    }

    private fun closeRing(reason: String) {
        if (answering || isFinishing) return
        Log.d(TAG, "native_call.ring_closed reason=$reason callIdShort=${shortId(ringingCallId)}")
        finishAndRemoveTask()
        // Also takes the alert and its sound away, not just this screen.
        NativeCallNotificationHelper.cancelIncomingCall(this, ringingCallId)
    }

    private fun showOverLockScreen() {
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
    }

    companion object {
        const val ACTION_SHOW_RING = "show_ring"
        const val EXTRA_EXPIRES_AT_MS = "expiresAtMs"
        private const val TAG = "NativeCallRing"
        private const val DEFAULT_RING_MS = 45_000L
        private const val ANSWER_CLOSE_LIMIT_MS = 10_000L

        private var current: WeakReference<IncomingCallActivity>? = null

        /** The ring for this call is over: hung up, answered or timed out. */
        fun closeFor(callId: String) {
            Handler(Looper.getMainLooper()).post {
                val ring = current?.get() ?: return@post
                if (ring.ringingCallId == callId) ring.closeRing("ended")
            }
        }

        private fun shortId(value: String): String {
            val safe = value.trim()
            if (safe.length <= 10) return safe
            return safe.take(6) + "..." + safe.takeLast(4)
        }
    }
}
