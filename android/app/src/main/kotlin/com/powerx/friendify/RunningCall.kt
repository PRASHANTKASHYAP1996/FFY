package com.powerx.friendify

import android.content.Context
import android.os.SystemClock
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject

/** The call this phone is in, kept so Android can end it without Flutter. */
class RunningCall(val callId: String, private val uid: String, private val talkSeconds: Int) {
    private val at = SystemClock.elapsedRealtime()

    // 0 means the talk time isn't known yet: the call has only just begun.
    private fun secondsNow(): Int =
        if (talkSeconds <= 0) 0
        else talkSeconds + ((SystemClock.elapsedRealtime() - at) / 1000L).toInt()

    /**
     * Ends the call on the server. It is saved first, in the list the app
     * sends again when it opens, in case there is no internet now.
     */
    fun end(context: Context, onDone: () -> Unit) {
        val seconds = secondsNow()
        change(context) { ends ->
            if (uid.isNotEmpty()) {
                ends.put(
                    JSONObject()
                        .put("uid", uid)
                        .put("callId", callId)
                        .put("seconds", seconds)
                        .put("reason", REASON)
                        .put("savedAtMs", System.currentTimeMillis())
                )
            }
        }
        NativeCallReject.endMine(context, callId, seconds) { sent ->
            if (sent) change(context) {}
            onDone()
        }
    }

    // Takes an older entry for this call out, then lets [add] put one in.
    private fun change(context: Context, add: (JSONArray) -> Unit) {
        try {
            val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            val saved = JSONArray(prefs.getString(ENDS_KEY, "[]") ?: "[]")
            val ends = JSONArray()
            for (i in 0 until saved.length()) {
                val end = saved.optJSONObject(i) ?: continue
                if (end.optString("callId") != callId) ends.put(end)
            }
            add(ends)
            prefs.edit().putString(ENDS_KEY, ends.toString()).commit()
        } catch (e: Exception) {
            Log.w(TAG, "native_call.end_not_saved ${e.javaClass.simpleName}")
        }
    }

    companion object {
        private const val TAG = "RunningCall"
        private const val REASON = "user_end"

        // The same list as PendingCallEnds in lib/services/pending_call_ends.dart.
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val ENDS_KEY = "flutter.pending_call_ends_v1"
    }
}
