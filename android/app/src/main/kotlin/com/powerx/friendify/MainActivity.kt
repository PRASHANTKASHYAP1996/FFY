package com.powerx.friendify

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import com.pravera.flutter_foreground_task.service.ForegroundServiceManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.lang.ref.WeakReference

class MainActivity : FlutterActivity() {
    private val lockScreenHandler = Handler(Looper.getMainLooper())
    private var showingOverLockScreen = false
    private var startedOnScreen = false
    private var connectingCover: View? = null
    private var answerBegunFor = ""
    private var resumedOnScreen = false
    private var pendingUnlock: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        activityStartedInProcess = true
        current = WeakReference(this)
        NativeCallNotificationHelper.createChannels(applicationContext)
        // When Android rebuilds this screen (after the app was closed, or from
        // Recents) it hands back the intent from the last launch. Its call
        // action already ran then, so it must not run again.
        val reopened = savedInstanceState != null ||
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        // But a call answered just now, while Android had closed the app, is
        // waiting in storage: that one still has to open over the lock screen.
        val launch = if (reopened) waitingAnswerIntent(this) else intent
        // Before the screen is created, so the lock screen never flashes up.
        allowOverLockScreenForCall(launch)
        super.onCreate(savedInstanceState)
        beginAnswer(launch)
        if (!reopened) storeNativeCallActionFromIntent(intent)
        deliverPendingActions(this)
    }

    override fun onStart() {
        super.onStart()
        startedOnScreen = true
    }

    override fun onResume() {
        super.onResume()
        resumedOnScreen = true
        runPendingUnlock()
        InAppRing.takeBack(applicationContext)
    }

    override fun onPause() {
        resumedOnScreen = false
        super.onPause()
    }

    override fun onStop() {
        startedOnScreen = false
        super.onStop()
        if (!isChangingConfigurations) InAppRing.handOver(applicationContext)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        allowOverLockScreenForCall(intent)
        beginAnswer(intent)
        storeNativeCallActionFromIntent(intent)
        deliverPendingActions(this)
    }

    // The app was swiped away during a call. Flutter is gone, so Android ends
    // the call. The services stop last: they keep the app alive until the
    // server knows.
    private fun leaveRunningCall(call: RunningCall) {
        runningCall = null
        micServiceOnlyRinging = false
        ringingCallToCancel = ""
        val app = applicationContext
        call.end(app) {
            OngoingCallService.stop(app, call.callId)
            stopMicService(app)
            // The voice connection holds the microphone until the process
            // ends; nothing else can reach it without Flutter.
            Handler(Looper.getMainLooper()).postDelayed({
                if (current?.get() == null) Process.killProcess(Process.myPid())
            }, CLOSE_AFTER_CALL_MS)
        }
    }

    private fun rememberRunningCall(args: Map<String, Any?>, callId: String) {
        runningCall = RunningCall(
            callId,
            args["uid"]?.toString()?.trim().orEmpty(),
            (args["talkSeconds"] as? Number)?.toInt() ?: 0
        )
    }

    // The app was swiped away before a call had started. Nothing is left that
    // could cancel it or stop the microphone service later. The service stops
    // last: without it Android may close the app before the cancel is sent.
    private fun leaveRingingCall() {
        if (!micServiceOnlyRinging) return
        micServiceOnlyRinging = false
        val callId = ringingCallToCancel
        ringingCallToCancel = ""
        val app = applicationContext
        if (callId.isEmpty()) {
            stopMicService(app)
        } else {
            NativeCallReject.cancelMine(app, callId) { stopMicService(app) }
        }
    }

    private fun stopMicService(app: Context) {
        // Opened again meanwhile: the app looks after the service itself.
        if (current?.get() != null) return
        try {
            ForegroundServiceManager().stop(app)
        } catch (e: Exception) {
            Log.w(TAG, "native_call.ringing_mic_stop_failed ${e.javaClass.simpleName}")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nativeBridgeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NATIVE_BRIDGE_CHANNEL
        ).apply {
            setMethodCallHandler(::handleNativeBridgeCall)
        }
        deliverPendingActions(this)
    }

    override fun onDestroy() {
        lockScreenHandler.removeCallbacksAndMessages(null)
        pendingUnlock?.success(false)
        pendingUnlock = null
        if (current?.get() === this) current = null
        if (isFinishing) runningCall?.let(::leaveRunningCall) ?: leaveRingingCall()
        super.onDestroy()
    }

    // One rule for the lock screen: Friendify shows over it only while a call
    // screen is showing. An answered call turns it on here; the app then says
    // "call screen visible" or "call screen gone" (setCallOverLockScreen).
    // If the app never says either, it is turned off again by itself.
    private fun allowOverLockScreenForCall(intent: Intent?) {
        val action = intent?.getStringExtra(EXTRA_FRIENDIFY_ACTION)?.trim().orEmpty()
        val callId = intent?.getStringExtra(EXTRA_CALL_ID)?.trim().orEmpty()
        if (callId.isEmpty()) return
        val answered = action == "answer_call" && callId != answerBegunFor
        val reopened = action == ACTION_OPEN_CALL &&
            NativeCallNotificationHelper.activeOngoingCallId(this) == callId
        if (!answered && !reopened) return
        setOverLockScreen(true, "call_$action")
        lockScreenHandler.removeCallbacksAndMessages(null)
        lockScreenHandler.postDelayed(
            { onCallScreenVisibility(false, "no_call_screen") },
            LOCK_SCREEN_FALLBACK_MS
        )
    }

    // Answered: cover the app with "Connecting…" at once. Flutter's own call
    // screen takes over as soon as it is ready.
    private fun beginAnswer(intent: Intent?) {
        val action = intent?.getStringExtra(EXTRA_FRIENDIFY_ACTION)?.trim().orEmpty()
        val callId = intent?.getStringExtra(EXTRA_CALL_ID)?.trim().orEmpty()
        if (action != "answer_call" || callId.isEmpty() || callId == answerBegunFor) return
        answerBegunFor = callId

        val name = intent?.getStringExtra(EXTRA_CALLER_NAME)?.trim().orEmpty()
            .ifEmpty { NativeCallNotificationHelper.callerNameFor(callId) }
        removeConnectingCover()
        val cover = CallScreenViews.connecting(this, name) {
            queueNativeCallAction(applicationContext, "hangup_call", callId)
            setOverLockScreen(false, "ended_while_connecting")
        }
        addContentView(
            cover,
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )
        cover.requestApplyInsets()
        connectingCover = cover
    }

    // Android can't ask for the microphone over the lock screen, so the app
    // asks here for the phone to be unlocked first. Android only listens to a
    // screen that is showing, so it waits for that.
    private fun runPendingUnlock() {
        if (!resumedOnScreen) return
        val result = pendingUnlock ?: return
        pendingUnlock = null
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            keyguard?.isKeyguardLocked != true
        ) {
            result.success(true)
            return
        }
        Log.d(TAG, "call_lock_screen.unlock_needed reason=microphone")
        var answered = false
        fun finish(unlocked: Boolean) {
            if (answered) return
            answered = true
            Log.d(TAG, "call_lock_screen.unlock_result unlocked=$unlocked")
            result.success(unlocked)
        }
        keyguard.requestDismissKeyguard(
            this,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = finish(true)
                override fun onDismissCancelled() = finish(false)
                override fun onDismissError() = finish(false)
            }
        )
    }

    private fun removeConnectingCover() {
        val cover = connectingCover ?: return
        connectingCover = null
        (cover.parent as? ViewGroup)?.removeView(cover)
    }

    private fun onCallScreenVisibility(visible: Boolean, reason: String) {
        lockScreenHandler.removeCallbacksAndMessages(null)
        // The lock screen goes back first, so nothing else shows over it.
        if (!visible) setOverLockScreen(false, reason)
        removeConnectingCover()
    }

    private fun setOverLockScreen(enabled: Boolean, reason: String) {
        if (showingOverLockScreen == enabled) return
        showingOverLockScreen = enabled
        runOnUiThread {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                setShowWhenLocked(enabled)
                setTurnScreenOn(enabled)
            } else {
                @Suppress("DEPRECATION")
                val flags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                if (enabled) window.addFlags(flags) else window.clearFlags(flags)
            }
            Log.d(TAG, "call_lock_screen.${if (enabled) "shown" else "hidden"} reason=$reason")
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        nativeBridgeChannel?.setMethodCallHandler(null)
        nativeBridgeChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // A one-way hash of this phone's Android ID. The raw ID never leaves the
    // phone; the hash only lets the server see two accounts share a phone.
    private fun deviceKey(): String? {
        val id = android.provider.Settings.Secure.getString(
            contentResolver,
            android.provider.Settings.Secure.ANDROID_ID,
        )?.trim().orEmpty()
        if (id.isEmpty()) return null
        val bytes = java.security.MessageDigest.getInstance("SHA-256")
            .digest("friendify-device:$id".toByteArray(Charsets.UTF_8))
        return bytes.joinToString("") { "%02x".format(it) }
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val power = getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
            ?: return true
        return power.isIgnoringBatteryOptimizations(packageName)
    }

    private fun packageUri(): android.net.Uri = android.net.Uri.parse("package:$packageName")

    private fun tryStart(intent: Intent): Boolean {
        return try {
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    // Android 14+: the "Full screen notifications" page for Friendify.
    private fun openFullScreenCallSettings(): Boolean {
        if (Build.VERSION.SDK_INT >= 34 &&
            tryStart(Intent(android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, packageUri()))
        ) return true
        return tryStart(
            Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
        ) || tryStart(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri()))
    }

    // Android's own "Let app always run in background?" box.
    @android.annotation.SuppressLint("BatteryLife")
    private fun requestRunInBackground(): Boolean {
        if (isIgnoringBatteryOptimizations()) return true
        return tryStart(
            Intent(android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri())
        ) || tryStart(Intent(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }

    private fun handleNativeBridgeCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "consumePendingNativeCallActions" -> result.success(consumePendingActions(this))
            "deviceKey" -> result.success(deviceKey())
            "setMicServiceOnlyRinging" -> {
                micServiceOnlyRinging = call.argument<Boolean>("onlyRinging") == true
                ringingCallToCancel = call.argument<String>("cancelCallId")?.trim().orEmpty()
                result.success(null)
            }
            "getFullScreenCallPermissionStatus" -> {
                result.success(NativeCallNotificationHelper.fullScreenPermissionStatus(this))
            }
            "startOngoingCallNotification" -> {
                val args = mapFrom(call.arguments)
                val callId = args[EXTRA_CALL_ID]?.toString()?.trim().orEmpty()
                val displayName = args["displayName"]?.toString()?.trim().orEmpty()
                if (callId.isNotEmpty()) {
                    rememberRunningCall(args, callId)
                    result.success(OngoingCallService.start(this, callId, displayName))
                } else {
                    result.success(false)
                }
            }
            "refreshOngoingCall" -> {
                val args = mapFrom(call.arguments)
                val callId = args[EXTRA_CALL_ID]?.toString()?.trim().orEmpty()
                if (callId.isNotEmpty()) rememberRunningCall(args, callId)
                result.success(NativeCallNotificationHelper.refreshOngoingCallActive(this, callId))
            }
            "stopOngoingCallNotification" -> {
                val args = mapFrom(call.arguments)
                val callId = args[EXTRA_CALL_ID]?.toString()?.trim().orEmpty()
                if (callId.isEmpty() || runningCall?.callId == callId) runningCall = null
                result.success(OngoingCallService.stop(this, callId))
            }
            "cancelIncomingCallNotification" -> {
                val args = mapFrom(call.arguments)
                val callId = args[EXTRA_CALL_ID]?.toString()?.trim().orEmpty()
                if (callId.isNotEmpty()) {
                    NativeCallNotificationHelper.cancelIncomingCall(this, callId)
                }
                result.success(true)
            }
            "startInAppRing" -> {
                val args = mapFrom(call.arguments)
                val callId = args[EXTRA_CALL_ID]?.toString()?.trim().orEmpty()
                if (callId.isNotEmpty() && isVisibleToUser(this)) {
                    InAppRing.start(
                        this,
                        NativeIncomingCallData(
                            callId = callId,
                            callerId = "",
                            callerName = args[EXTRA_CALLER_NAME]?.toString()?.trim().orEmpty()
                                .ifEmpty { "Friendify caller" },
                            receiverId = "",
                            expiresAtMs = (args["expiresAtMs"] as? Number)?.toLong() ?: 0L,
                            channelId = ""
                        )
                    )
                }
                result.success(true)
            }
            "stopInAppRing" -> {
                InAppRing.stop(mapFrom(call.arguments)[EXTRA_CALL_ID]?.toString().orEmpty())
                result.success(true)
            }
            "unlockForCall" -> {
                pendingUnlock?.success(false)
                pendingUnlock = result
                runPendingUnlock()
            }
            "getCallReachStatus" -> {
                result.success(
                    mapOf(
                        "fullScreen" to (NativeCallNotificationHelper.fullScreenPermissionStatus(this) != "Not allowed"),
                        "battery" to isIgnoringBatteryOptimizations()
                    )
                )
            }
            "openFullScreenCallSettings" -> result.success(openFullScreenCallSettings())
            "requestRunInBackground" -> result.success(requestRunInBackground())
            "setCallOverLockScreen" -> {
                val args = mapFrom(call.arguments)
                val enabled = args["enabled"] as? Boolean ?: false
                // "true" only confirms that a call screen is up. Showing over
                // the lock screen always starts from the ring itself.
                onCallScreenVisibility(enabled, "call_screen_gone")
                result.success(true)
            }
            "setCallKeepScreenOn" -> {
                val args = mapFrom(call.arguments)
                val enabled = args["enabled"] as? Boolean ?: false
                val owner = args["owner"]?.toString()?.trim().orEmpty().ifEmpty { "call" }
                runOnUiThread {
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        Log.d(TAG, "call_wake_lock.enabled owner=$owner")
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        Log.d(TAG, "call_wake_lock.released owner=$owner")
                    }
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun storeNativeCallActionFromIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.getStringExtra(EXTRA_FRIENDIFY_ACTION)?.trim().orEmpty()
        val callId = intent.getStringExtra(EXTRA_CALL_ID)?.trim().orEmpty()
        val source = intent.getStringExtra(EXTRA_SOURCE)?.trim().orEmpty()

        if (action.isEmpty() || callId.isEmpty()) return
        storePendingAction(this, action, callId, source.ifEmpty { "native_intent" })
    }

    companion object {
        const val EXTRA_FRIENDIFY_ACTION = "friendify_action"
        const val EXTRA_CALL_ID = "callId"
        const val EXTRA_CALLER_NAME = "callerName"
        const val EXTRA_SOURCE = "source"

        private const val ACTION_OPEN_CALL = "open_call"
        private const val TAG = "NativeCallBridge"
        private const val NATIVE_BRIDGE_CHANNEL = "friendify/native_call_bridge"
        private const val NATIVE_ACTION_PREFS = "friendify_native_call_actions"
        private const val KEY_PENDING_ACTIONS = "pendingActions"
        private const val KEY_STORED_AT_MS = "storedAtMs"
        private const val PENDING_ACTION_RETENTION_MS = 2L * 60L * 1000L
        private const val LOCK_SCREEN_FALLBACK_MS = 30L * 1000L

        private val pendingActions = LinkedHashMap<String, HashMap<String, String>>()
        private val deliveredActionKeys = LinkedHashSet<String>()
        private var nativeBridgeChannel: MethodChannel? = null
        private var activityStartedInProcess = false
        private var micServiceOnlyRinging = false
        private var ringingCallToCancel = ""
        private var runningCall: RunningCall? = null
        private const val CLOSE_AFTER_CALL_MS = 1500L
        private var current: WeakReference<MainActivity>? = null

        fun hasStartedInProcess(): Boolean = activityStartedInProcess

        /** Really on screen, not just open behind the lock screen. */
        fun isVisibleToUser(context: Context): Boolean {
            val activity = current?.get() ?: return false
            if (!activity.startedOnScreen) return false
            val power = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (power?.isInteractive == false) return false
            val keyguard =
                context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            return keyguard?.isKeyguardLocked != true || activity.showingOverLockScreen
        }

        /** Hands an action to the app without opening it. */
        fun queueNativeCallAction(context: Context, action: String, callId: String) {
            val appContext = context.applicationContext
            if (storePendingAction(appContext, action, callId.trim(), "native_notification")) {
                deliverPendingActions(appContext)
            }
        }

        fun openWithNativeCallAction(
            context: Context,
            action: String,
            callId: String,
            source: String,
            callerName: String = ""
        ) {
            val safeAction = action.trim()
            val safeCallId = callId.trim()
            if (safeAction.isEmpty() || safeCallId.isEmpty()) return

            val stored = storePendingAction(
                context.applicationContext,
                safeAction,
                safeCallId,
                source.trim().ifEmpty { "native_notification" }
            )
            if (!stored) return

            val intent = Intent(context, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
                putExtra(EXTRA_FRIENDIFY_ACTION, safeAction)
                putExtra(EXTRA_CALL_ID, safeCallId)
                putExtra(EXTRA_CALLER_NAME, callerName.trim())
                putExtra(EXTRA_SOURCE, source.trim().ifEmpty { "native_notification" })
            }
            // Already open in the background: Android would hold this intent
            // back until the phone is unlocked, so prepare that screen now.
            current?.get()?.takeIf { !it.isFinishing && !it.isDestroyed }?.let {
                it.allowOverLockScreenForCall(intent)
                it.beginAnswer(intent)
            }
            context.startActivity(intent)
            deliverPendingActions(context.applicationContext)
        }

        private fun storePendingAction(
            context: Context?,
            action: String,
            callId: String,
            source: String
        ): Boolean {
            loadPersistedPendingActions(context)
            val key = actionKey(action, callId)
            // Going back to a running call can be asked for any number of times.
            if (action == ACTION_OPEN_CALL) pendingActions.remove(key)
            if (deliveredActionKeys.contains(key)) {
                Log.d(TAG, "native_call.action_duplicate_ignored callIdShort=${shortId(callId)}")
                return false
            }
            if (pendingActions.containsKey(key)) {
                Log.d(TAG, "native_call.action_duplicate_ignored callIdShort=${shortId(callId)}")
                return false
            }

            pendingActions[key] = hashMapOf(
                "action" to action,
                EXTRA_CALL_ID to callId,
                EXTRA_CALLER_NAME to NativeCallNotificationHelper.callerNameFor(callId),
                EXTRA_SOURCE to source,
                KEY_STORED_AT_MS to System.currentTimeMillis().toString()
            )
            persistPendingActions(context)
            Log.d(TAG, "native_call.action_pending_stored callIdShort=${shortId(callId)}")
            return true
        }

        private fun deliverPendingActions(context: Context?) {
            val channel = nativeBridgeChannel ?: return
            loadPersistedPendingActions(context)
            val actions = pendingActions.values.toList()
            for (action in actions) {
                val actionName = action["action"].orEmpty()
                val callId = action[EXTRA_CALL_ID].orEmpty()
                val key = actionKey(actionName, callId)
                channel.invokeMethod(
                    "nativeCallAction",
                    action,
                    object : MethodChannel.Result {
                        override fun success(result: Any?) {
                            removePendingAction(context, key)
                            rememberDelivered(actionName, callId)
                            Log.d(
                                TAG,
                                "native_call.action_delivered_once callIdShort=${shortId(callId)}"
                            )
                        }

                        override fun error(
                            errorCode: String,
                            errorMessage: String?,
                            errorDetails: Any?
                        ) {
                            Log.d(
                                TAG,
                                "NativeCallBridge: action delivery deferred callIdShort=${shortId(callId)}"
                            )
                        }

                        override fun notImplemented() {
                            Log.d(
                                TAG,
                                "NativeCallBridge: action delivery not implemented callIdShort=${shortId(callId)}"
                            )
                        }
                    }
                )
            }
        }

        private fun consumePendingActions(context: Context?): List<Map<String, String>> {
            loadPersistedPendingActions(context)
            val actions = pendingActions.values.map { HashMap(it) }
            for (action in actions) {
                val actionName = action["action"].orEmpty()
                val callId = action[EXTRA_CALL_ID].orEmpty()
                rememberDelivered(actionName, callId)
                Log.d(TAG, "native_call.action_delivered_once callIdShort=${shortId(callId)}")
            }
            pendingActions.clear()
            persistPendingActions(context)
            return actions
        }

        private fun rememberDelivered(action: String, callId: String) {
            if (action != ACTION_OPEN_CALL) deliveredActionKeys.add(actionKey(action, callId))
        }

        /** A call answered moments ago that the app has not picked up yet. */
        private fun waitingAnswerIntent(context: Context): Intent? {
            loadPersistedPendingActions(context)
            val answer = pendingActions.values.lastOrNull { it["action"] == "answer_call" }
                ?: return null
            return Intent()
                .putExtra(EXTRA_FRIENDIFY_ACTION, "answer_call")
                .putExtra(EXTRA_CALL_ID, answer[EXTRA_CALL_ID].orEmpty())
                .putExtra(EXTRA_CALLER_NAME, answer[EXTRA_CALLER_NAME].orEmpty())
        }

        private fun removePendingAction(context: Context?, key: String) {
            pendingActions.remove(key)
            persistPendingActions(context)
        }

        private fun loadPersistedPendingActions(context: Context?) {
            val prefsContext = context?.applicationContext ?: return
            val raw = prefsContext.getSharedPreferences(NATIVE_ACTION_PREFS, Context.MODE_PRIVATE)
                .getString(KEY_PENDING_ACTIONS, "[]")
                .orEmpty()
            if (raw.isBlank()) return

            var changed = false
            try {
                val now = System.currentTimeMillis()
                val actions = JSONArray(raw)
                for (index in 0 until actions.length()) {
                    val item = actions.optJSONObject(index) ?: continue
                    val action = item.optString("action").trim()
                    val callId = item.optString(EXTRA_CALL_ID).trim()
                    val source = item.optString(EXTRA_SOURCE).trim().ifEmpty {
                        "native_notification"
                    }
                    val storedAtMs = item.optLong(KEY_STORED_AT_MS, 0L)
                    if (action.isEmpty() || callId.isEmpty()) {
                        changed = true
                        continue
                    }
                    if (storedAtMs <= 0L || now - storedAtMs > PENDING_ACTION_RETENTION_MS) {
                        changed = true
                        continue
                    }

                    val key = actionKey(action, callId)
                    if (deliveredActionKeys.contains(key) || pendingActions.containsKey(key)) {
                        continue
                    }
                    pendingActions[key] = hashMapOf(
                        "action" to action,
                        EXTRA_CALL_ID to callId,
                        EXTRA_CALLER_NAME to item.optString(EXTRA_CALLER_NAME).trim(),
                        EXTRA_SOURCE to source,
                        KEY_STORED_AT_MS to storedAtMs.toString()
                    )
                }
            } catch (_: Throwable) {
                pendingActions.clear()
                changed = true
            }

            if (changed) persistPendingActions(prefsContext)
        }

        private fun persistPendingActions(context: Context?) {
            val prefsContext = context?.applicationContext ?: return
            val actions = JSONArray()
            pendingActions.values.forEach { action ->
                actions.put(JSONObject().apply {
                    put("action", action["action"].orEmpty())
                    put(EXTRA_CALL_ID, action[EXTRA_CALL_ID].orEmpty())
                    put(EXTRA_CALLER_NAME, action[EXTRA_CALLER_NAME].orEmpty())
                    put(EXTRA_SOURCE, action[EXTRA_SOURCE].orEmpty())
                    put(KEY_STORED_AT_MS, action[KEY_STORED_AT_MS].orEmpty())
                })
            }
            prefsContext.getSharedPreferences(NATIVE_ACTION_PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_PENDING_ACTIONS, actions.toString())
                .apply()
        }

        private fun actionKey(action: String, callId: String): String {
            return "${action.trim()}::${callId.trim()}"
        }

        private fun mapFrom(value: Any?): Map<String, Any?> {
            if (value !is Map<*, *>) return emptyMap()
            return value.entries.associate { entry ->
                entry.key.toString() to entry.value
            }
        }

        private fun shortId(value: String): String {
            val safe = value.trim()
            if (safe.length <= 10) return safe
            return safe.take(6) + "..." + safe.takeLast(4)
        }
    }
}
