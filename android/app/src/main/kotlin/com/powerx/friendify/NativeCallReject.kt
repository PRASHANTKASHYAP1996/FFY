package com.powerx.friendify

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.firebase.appcheck.FirebaseAppCheck
import com.google.firebase.appcheck.playintegrity.PlayIntegrityAppCheckProviderFactory
import com.google.firebase.functions.FirebaseFunctions
import com.google.firebase.functions.FirebaseFunctionsException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Tells the server a call was declined, straight from Android. The caller's
 * phone stops ringing even when Friendify itself never opens. The same for a
 * call this phone started, when Friendify was closed while it rang, and for a
 * running call when Friendify is swiped away.
 */
object NativeCallReject {
    private const val TAG = "NativeCallReject"
    private const val TOTAL_LIMIT_MS = 8500L
    private const val RETRY_BEFORE_MS = 4000L
    private val appCheckReady = AtomicBoolean(false)

    private class Request(
        val function: String,
        val data: Map<String, Any>,
        val refusedMessage: String,
        // What to send when the call was answered at that very moment.
        val ifAnswered: Request? = null
    )

    fun send(context: Context, callId: String, onDone: (Boolean) -> Unit) = run(
        context,
        Request(
            "rejectIncomingCall_v1",
            mapOf("callId" to callId, "rejectedReason" to "callee_reject"),
            "Only ringing calls can be rejected"
        ),
        onDone
    )

    fun cancelMine(context: Context, callId: String, onDone: (Boolean) -> Unit) = run(
        context,
        Request(
            "cancelOutgoingCall_v1",
            mapOf("callId" to callId, "reason" to "caller_cancel"),
            "Only ringing calls can be cancelled",
            ifAnswered = Request(
                "endCallAuthoritative_v1",
                mapOf("callId" to callId, "reason" to "user_end", "endedSeconds" to 0),
                "Only live calls can be ended"
            )
        ),
        onDone
    )

    fun endMine(context: Context, callId: String, seconds: Int, onDone: (Boolean) -> Unit) = run(
        context,
        Request(
            "endCallAuthoritative_v1",
            mapOf("callId" to callId, "reason" to "user_end", "endedSeconds" to seconds),
            "Only live calls can be ended"
        ),
        onDone
    )

    private fun run(context: Context, request: Request, onDone: (Boolean) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        val finished = AtomicBoolean(false)
        fun finish(ok: Boolean, reason: String) {
            if (!finished.compareAndSet(false, true)) return
            Log.d(TAG, "native_call.reject_done ok=$ok reason=$reason")
            main.post { onDone(ok) }
        }

        main.postDelayed({ finish(false, "timeout") }, TOTAL_LIMIT_MS)
        val startedAt = SystemClock.elapsedRealtime()
        try {
            prepareAppCheck(context)
            attempt(request, startedAt, retriesLeft = 1, onResult = ::finish)
        } catch (error: Throwable) {
            finish(false, error.javaClass.simpleName)
        }
    }

    private fun attempt(
        request: Request,
        startedAt: Long,
        retriesLeft: Int,
        onResult: (Boolean, String) -> Unit
    ) {
        FirebaseFunctions.getInstance("us-central1")
            .getHttpsCallable(request.function)
            .apply { setTimeout(TOTAL_LIMIT_MS, TimeUnit.MILLISECONDS) }
            .call(request.data)
            .addOnSuccessListener { onResult(true, "sent") }
            .addOnFailureListener { error ->
                val code = (error as? FirebaseFunctionsException)?.code
                val refused = error.message == request.refusedMessage
                val alreadyOver =
                    code == FirebaseFunctionsException.Code.NOT_FOUND || refused
                val inTime = SystemClock.elapsedRealtime() - startedAt < RETRY_BEFORE_MS
                when {
                    refused && request.ifAnswered != null ->
                        attempt(request.ifAnswered, startedAt, retriesLeft, onResult)
                    alreadyOver -> onResult(true, "already_over")
                    retriesLeft > 0 && inTime ->
                        attempt(request, startedAt, retriesLeft - 1, onResult)
                    else -> onResult(false, code?.name ?: error.javaClass.simpleName)
                }
            }
    }

    // The server only accepts the genuine app. When Friendify is closed,
    // Flutter has not switched this check on yet, so do it here.
    private fun prepareAppCheck(context: Context) {
        val debuggable =
            (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (debuggable || MainActivity.hasStartedInProcess()) return
        if (!appCheckReady.compareAndSet(false, true)) return
        FirebaseAppCheck.getInstance().installAppCheckProviderFactory(
            PlayIntegrityAppCheckProviderFactory.getInstance()
        )
    }
}
