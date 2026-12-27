package com.powerx.friendify

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/** Decline, from the ring screen or the call bar. Never opens the app. */
class IncomingCallActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val callId = intent.getStringExtra(MainActivity.EXTRA_CALL_ID)?.trim().orEmpty()
        if (callId.isEmpty() || intent.action != ACTION_REJECT_CALL) return

        NativeCallNotificationHelper.cancelIncomingCall(context, callId)
        Log.d(TAG, "native_call.action_received action=reject_call")

        val appContext = context.applicationContext
        val pending = goAsync()
        NativeCallReject.send(appContext, callId) { ok ->
            // No internet or similar: let the app try, if it is running or
            // opened in the next two minutes.
            if (!ok) MainActivity.queueNativeCallAction(appContext, "reject_call", callId)
            pending.finish()
        }
    }

    companion object {
        const val ACTION_ANSWER_CALL = "com.powerx.friendify.ACTION_ANSWER_CALL"
        const val ACTION_REJECT_CALL = "com.powerx.friendify.ACTION_REJECT_CALL"
        const val ACTION_HANGUP_CALL = "com.powerx.friendify.ACTION_HANGUP_CALL"
        private const val TAG = "NativeCallAction"

        fun rejectIntent(context: Context, callId: String): Intent =
            Intent(context, IncomingCallActionReceiver::class.java).apply {
                action = ACTION_REJECT_CALL
                addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
                putExtra(MainActivity.EXTRA_CALL_ID, callId)
            }
    }
}
