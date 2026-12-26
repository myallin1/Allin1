package com.allin1

import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import android.text.TextUtils
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val minimizeChannel = "com.allin1/minimize"
    private val accessibilityChannel = "com.allin1/accessibility"
    private val webViewPowerChannel = "com.allin1/webview_power"

    // NEW (Sep 5 2026 — Nizam: "app unwanted heating and mobile battery
    // consumption ah maximum ah disturb pannatha architecture").
    //
    // The admin app keeps its GitHub and browser tabs alive so they stay
    // where he left them. Unmounting the Flutter widget frees the
    // compositing surface, but the PAGE keeps running behind it —
    // GitHub polls for live updates, animations keep ticking — and
    // webview_flutter exposes no pause API at all.
    //
    // WebView.pauseTimers() is documented as GLOBAL ("Pauses all layout,
    // parsing, and JavaScript timers for all WebViews. This is a global
    // requests, not restricted to this WebView"), so it does not matter
    // which instance it is called on. This one throwaway instance is
    // never attached to any view hierarchy; it exists only to reach that
    // global switch without forking the plugin.
    private var powerWebView: android.webkit.WebView? = null

    companion object {
        @JvmField
        var voiceCommandCallback: ((String) -> Unit)? = null

        @JvmField
        var callStateCallback: ((String, String, String?) -> Unit)? = null

        @JvmField
        var assistTriggerCallback: (() -> Unit)? = null

        @JvmField
        var smsReceivedCallback: ((String, String) -> Unit)? = null

        // NEW (Sep 1 2026 — in-call screen): fired when the in-call
        // notification is tapped, so Flutter can open the live call UI
        // rather than dropping the admin on the app's home screen.
        @JvmField
        var openInCallScreenCallback: (() -> Unit)? = null

        // NEW (Sep 2 2026 — Nizam: "dialer ah homescreen shorcut vaiya
        // vachu pandrathu than best"). Fired when the launcher's static
        // "Dialer" shortcut (long-press the app icon) is tapped, via
        // AdminDialerShortcutActivity — see that file's header.
        @JvmField
        var openDialerScreenCallback: (() -> Unit)? = null
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        maybeWakeOverLockScreen(intent)
        maybeHandleAssistTrigger(intent)
        maybeHandleOpenInCall(intent)
        maybeHandleOpenDialer(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        maybeWakeOverLockScreen(intent)
        maybeHandleAssistTrigger(intent)
        maybeHandleOpenInCall(intent)
        maybeHandleOpenDialer(intent)

        val voiceCmd = intent.getStringExtra("voice_command")
        if (!voiceCmd.isNullOrEmpty()) {
            intent.removeExtra("voice_command")
            voiceCommandCallback?.invoke(voiceCmd)
        }
    }

    // Companion to maybeWakeOverLockScreen — the same ChittiVoiceInteractionSession
    // launch also carries this extra so Flutter opens straight into the
    // panel with the mic already listening (GuruOverlayService.show(
    // autoStartMic: true) — see ChittiAccessibilityBridge.onAssistTriggered),
    // matching what a wake-word trigger will eventually do once Picovoice
    // is wired in.
    // NEW (Sep 1 2026 — in-call screen): the in-call notification
    // launches MainActivity with this extra so Flutter can route
    // straight to the live call UI. Consumed on read so a later
    // resume does not re-open it.
    private fun maybeHandleOpenInCall(intent: Intent?) {
        val openInCall = intent?.getBooleanExtra("open_in_call_screen", false) == true ||
            intent?.getBooleanExtra("open_incoming_call", false) == true
        if (!openInCall) return
        intent?.removeExtra("open_in_call_screen")
        openInCallScreenCallback?.invoke()
    }

    private fun maybeHandleOpenDialer(intent: Intent?) {
        if (intent?.getBooleanExtra("open_dialer", false) != true) return
        intent.removeExtra("open_dialer")
        openDialerScreenCallback?.invoke()
    }

    private fun maybeHandleAssistTrigger(intent: Intent?) {
        if (intent?.getBooleanExtra("assist_trigger", false) != true) return
        intent.removeExtra("assist_trigger")
        assistTriggerCallback?.invoke()
    }

    // FIX (Aug 30 2026 — real security regression found mid-feature-build):
    // this used to run setShowWhenLocked/setTurnScreenOn/requestDismissKeyguard
    // UNCONDITIONALLY in onCreate/onNewIntent — on EVERY launch, in EVERY
    // flavor (this file is shared across customer/hero/seller/admin, not
    // admin-only). That meant a real customer opening the app from a
    // locked phone would have the app try to draw over their lock screen
    // and dismiss it, on every single launch — nothing to do with the
    // voice-assistant wake feature this was written for. Gated behind an
    // explicit "assist_wake" intent extra so ONLY the intentional
    // assistant-trigger path (ChittiVoiceInteractionSession, admin-only)
    // gets this behavior; a normal app launch/resume is untouched.
    private fun maybeWakeOverLockScreen(intent: Intent?) {
        val isAssistWake = intent?.getBooleanExtra("assist_wake", false) == true
        val isIncomingCall = intent?.getBooleanExtra("open_incoming_call", false) == true
        if (!isAssistWake && !isIncomingCall) return
        // Safe-call: the nullable-receiver check above cannot smart-cast
        // `intent` here, so a bare `intent.removeExtra(...)` is a Kotlin
        // compile error (found Oct 10 2026 — it was blocking every Android
        // build). `intent?.` keeps it a no-op when null, which cannot
        // happen past the guard anyway.
        intent?.removeExtra("assist_wake")
        intent?.removeExtra("open_incoming_call")

        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
        val km = getSystemService(android.content.Context.KEYGUARD_SERVICE) as android.app.KeyguardManager
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
            km.requestDismissKeyguard(this, null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (packageName == "com.allin1.admin") {
            val voice = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.allin1/voice_session")
            val session = Intent().setClassName(this, "com.allin1.ChittiMicSession")
            val stream = ChittiSegments(this, voice)
            var live: ChittiAudioPipe? = null
            var video: ChittiLiveVideo? = null
            var pcmTrack: android.media.AudioTrack? = null
            var pcmTrackRate = 0
            var pcmBufferedBytes = 0
            var pcmPlaying = false
            val pcmWriter = java.util.concurrent.Executors.newSingleThreadExecutor()
            io.flutter.plugin.common.EventChannel(flutterEngine.dartExecutor.binaryMessenger,
                "com.allin1/screen_events").setStreamHandler(ChittiScreenEvents)
            voice.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "start" -> {
                            session.putExtra("projection", call.argument<Boolean>("projection") == true)
                            session.putExtra("epoch", call.argument<Int>("epoch")!!)
                            if (android.os.Build.VERSION.SDK_INT >= 26) startForegroundService(session)
                            else startService(session)
                            result.success(true)
                        }
                        "live" -> {
                            val epoch = call.argument<Int>("epoch")!!
                            check(epoch == session.getIntExtra("epoch", -1))
                            val plugin = flutterEngine.plugins.get(com.cloudwebrtc.webrtc.FlutterWebRTCPlugin::class.java)
                                as com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
                            val track = plugin.getTrackForId(call.argument<String>("track")!!, null) as org.webrtc.VideoTrack
                            video?.close()
                            video = ChittiLiveVideo(track) { bytes ->
                                voice.invokeMethod(if (bytes == null) "stopped" else "video",
                                    mapOf("epoch" to epoch, "video" to bytes))
                            }.also { it.start() }
                            if (call.argument<Boolean>("videoOnly") != true) {
                                stream.close()
                                live?.close()
                                val pending = java.util.concurrent.atomic.AtomicInteger()
                                lateinit var pipe: ChittiAudioPipe
                                pipe = ChittiAudioPipe(live = { bytes ->
                                    if (pending.incrementAndGet() <= 10) {
                                        runOnUiThread {
                                            pending.decrementAndGet()
                                            if (live === pipe) voice.invokeMethod("pcm", mapOf("epoch" to epoch, "pcm" to bytes))
                                        }
                                    } else pending.decrementAndGet()
                                }) {
                                    runOnUiThread {
                                        if (live === pipe) voice.invokeMethod("stopped", mapOf("epoch" to epoch))
                                    }
                                }
                                live = pipe
                                pipe.start()
                            }
                            result.success(true)
                        }
                        "stream" -> result.success(stream.start(call.argument<Int>("epoch")!!))
                        "pcmOut" -> {
                            val pcm = call.argument<ByteArray>("pcm")
                            val rate = call.argument<Int>("sampleRate") ?: 24000
                            if (pcm != null && pcm.isNotEmpty()) {
                                pcmWriter.execute {
                                    try {
                                        if (pcmTrack == null || pcmTrackRate != rate) {
                                            runCatching { pcmTrack?.stop(); pcmTrack?.release() }
                                            val minBuf = android.media.AudioTrack.getMinBufferSize(
                                                rate,
                                                android.media.AudioFormat.CHANNEL_OUT_MONO,
                                                android.media.AudioFormat.ENCODING_PCM_16BIT
                                            ).coerceAtLeast(4096)
                                            val bufSize = maxOf(minBuf * 6, rate * 2)
                                            pcmTrack = android.media.AudioTrack.Builder()
                                                .setAudioAttributes(
                                                    android.media.AudioAttributes.Builder()
                                                        .setUsage(android.media.AudioAttributes.USAGE_VOICE_COMMUNICATION)
                                                        .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH)
                                                        .build()
                                                )
                                                .setAudioFormat(
                                                    android.media.AudioFormat.Builder()
                                                        .setEncoding(android.media.AudioFormat.ENCODING_PCM_16BIT)
                                                        .setSampleRate(rate)
                                                        .setChannelMask(android.media.AudioFormat.CHANNEL_OUT_MONO)
                                                        .build()
                                                )
                                                .setBufferSizeInBytes(bufSize)
                                                .setTransferMode(android.media.AudioTrack.MODE_STREAM)
                                                .build()
                                            pcmTrackRate = rate
                                            pcmBufferedBytes = 0
                                            pcmPlaying = false
                                        }
                                        val track = pcmTrack ?: return@execute
                                        track.write(pcm, 0, pcm.size, android.media.AudioTrack.WRITE_BLOCKING)
                                        if (!pcmPlaying) {
                                            pcmBufferedBytes += pcm.size
                                            // Pre-buffer ~150ms of 16-bit mono PCM before play() to prevent jitter stutter.
                                            val prebufferBytes = (rate * 2 * 150) / 1000
                                            if (pcmBufferedBytes >= prebufferBytes) {
                                                track.play()
                                                pcmPlaying = true
                                            }
                                        }
                                    } catch (_: Exception) {}
                                }
                            }
                            result.success(null)
                        }
                        "pcmFlush" -> {
                            pcmWriter.execute {
                                runCatching {
                                    val track = pcmTrack
                                    if (track != null && !pcmPlaying && pcmBufferedBytes > 0) {
                                        track.play()
                                        pcmPlaying = true
                                    }
                                }
                            }
                            result.success(null)
                        }
                        "pcmStop" -> {
                            pcmWriter.execute {
                                runCatching {
                                    pcmTrack?.pause()
                                    pcmTrack?.flush()
                                    pcmTrack?.stop()
                                    pcmTrack?.release()
                                }
                                pcmTrack = null
                                pcmTrackRate = 0
                                pcmBufferedBytes = 0
                                pcmPlaying = false
                            }
                            result.success(null)
                        }
                        "stop" -> {
                            video?.close()
                            video = null
                            live?.close()
                            live = null
                            stream.close()
                            pcmWriter.execute {
                                runCatching {
                                    pcmTrack?.pause()
                                    pcmTrack?.flush()
                                    pcmTrack?.stop()
                                    pcmTrack?.release()
                                }
                                pcmTrack = null
                                pcmTrackRate = 0
                                pcmBufferedBytes = 0
                                pcmPlaying = false
                            }
                            stopService(session)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) { result.error("MIC_SESSION", e.javaClass.simpleName, null) }
            }
            val receiver = object : android.content.BroadcastReceiver() {
                override fun onReceive(context: android.content.Context, intent: Intent) {
                    if (!intent.getBooleanExtra("ready", false) && intent.getIntExtra("epoch", -1) == session.getIntExtra("epoch", -2)) {
                        video?.close()
                        video = null
                        live?.close()
                        live = null
                        stream.close()
                    }
                    if (intent.getBooleanExtra("ready", false)) {
                        voice.invokeMethod("readyLive", mapOf("epoch" to intent.getIntExtra("epoch", -1)))
                        return
                    }
                    voice.invokeMethod("stopped", mapOf("epoch" to intent.getIntExtra("epoch", -1)))
                }
            }
            androidx.core.content.ContextCompat.registerReceiver(this, receiver,
                android.content.IntentFilter("com.allin1.admin.MIC_ENDED"),
                androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED)
            lifecycle.addObserver(object : androidx.lifecycle.DefaultLifecycleObserver {
                override fun onDestroy(owner: androidx.lifecycle.LifecycleOwner) {
                    ChittiScreenEvents.onCancel(null)
                    video?.close()
                    video = null
                    live?.close()
                    live = null
                    stream.close()
                    unregisterReceiver(receiver)
                    stopService(session)
                }
            })
        }

        // Minimize task channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, minimizeChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "moveTaskToBack") {
                    moveTaskToBack(true)
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }

        // WebView power channel — see powerWebView above.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, webViewPowerChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pause", "resume" -> {
                        try {
                            val wv = powerWebView ?: android.webkit.WebView(this).also {
                                powerWebView = it
                            }
                            if (call.method == "pause") {
                                wv.pauseTimers()
                            } else {
                                wv.resumeTimers()
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            // A device with no WebView provider (or one
                            // mid-update) must not take the app down over a
                            // battery optimisation.
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Accessibility & call service channel (uses Reflection for compilation decoupling)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, accessibilityChannel)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "requestCallPermissions" -> {
                    // FIX (Sep 1 2026 — Nizam: "call attend pannuna
                    // athukapram antha call ah manage panna yentha
                    // screen um ila"). POST_NOTIFICATIONS is declared in
                    // the manifest but on Android 13+ it ALSO needs a
                    // runtime grant — without it, the in-call Hang Up /
                    // Speaker notification (PhoneCallService.
                    // showInCallNotification) is silently never shown,
                    // which is exactly why no call-management UI ever
                    // appeared once Chitti became the default dialer.
                    val basePermissions = arrayOf(
                        android.Manifest.permission.READ_PHONE_STATE,
                        android.Manifest.permission.ANSWER_PHONE_CALLS,
                        android.Manifest.permission.RECORD_AUDIO,
                        android.Manifest.permission.READ_CALL_LOG,
                        android.Manifest.permission.READ_CONTACTS,
                    )
                    val permissions = if (android.os.Build.VERSION.SDK_INT >= 33) {
                        basePermissions + android.Manifest.permission.POST_NOTIFICATIONS
                    } else {
                        basePermissions
                    }
                    val toRequest = permissions.filter {
                        androidx.core.content.ContextCompat.checkSelfPermission(this, it) != android.content.pm.PackageManager.PERMISSION_GRANTED
                    }
                    if (toRequest.isNotEmpty()) {
                        androidx.core.app.ActivityCompat.requestPermissions(this, toRequest.toTypedArray(), 101)
                    }
                    result.success(true)
                }
                "checkCallPermissions" -> {
                    val readPhone = androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.READ_PHONE_STATE) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    val answerCalls = androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.ANSWER_PHONE_CALLS) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    val recordAudio = androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.RECORD_AUDIO) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    val readCallLog = androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.READ_CALL_LOG) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    val readContacts = androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.READ_CONTACTS) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    val notifications = android.os.Build.VERSION.SDK_INT < 33 || androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    result.success(mapOf(
                        "readPhone" to readPhone,
                        "answerCalls" to answerCalls,
                        "recordAudio" to recordAudio,
                        "readCallLog" to readCallLog,
                        "readContacts" to readContacts,
                        "notifications" to notifications,
                    ))
                }
                "isPermissionGranted" -> {
                    result.success(isAccessibilityServiceEnabled())
                }
                "checkOverlayPermission" -> {
                    val canDraw = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
                        Settings.canDrawOverlays(this)
                    } else {
                        true
                    }
                    result.success(canDraw)
                }
                "requestOverlayPermission" -> {
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
                        if (!Settings.canDrawOverlays(this)) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                android.net.Uri.parse("package:$packageName")
                            ).apply {
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                        }
                    }
                    result.success(true)
                }
                "getActiveCallState" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val stateField = serviceClass.getField("activeCallState")
                        val numberField = serviceClass.getField("activeCallerNumber")
                        val state = stateField.get(null) as? String
                        val number = numberField.get(null) as? String
                        if (state != null && number != null) {
                            result.success(mapOf("event" to state, "number" to number))
                        } else {
                            result.success(null)
                        }
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                // Returns the native speaker-route DIAGNOSTICS string
                // rather than a bare true (Aug 31 2026 — Nizam: "innum
                // hearing la mattum than kekuthu"). The previous version
                // returned true unconditionally even when the route
                // silently failed, which is exactly why three rounds of
                // debugging had no data to work from. Dart logs whatever
                // comes back into chitti_screening_debug_logs.
                "enableSpeakerphone" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod("enableSpeakerphone", android.content.Context::class.java)
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        method.invoke(instance, this)
                        val diagField = serviceClass.getField("lastSpeakerDiagnostics")
                        val diagnostics = diagField.get(instance) as? String ?: "unavailable"
                        result.success(diagnostics)
                    } catch (e: Exception) {
                        try {
                            val audioManager = getSystemService(android.content.Context.AUDIO_SERVICE) as android.media.AudioManager
                            audioManager.mode = android.media.AudioManager.MODE_IN_COMMUNICATION
                            audioManager.isSpeakerphoneOn = true
                        } catch (ex: Exception) {}
                        result.success("PhoneCallService unavailable (${e.message}) — AudioManager fallback only")
                    }
                }
                "resetAudioMode" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod("resetAudioMode", android.content.Context::class.java)
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        method.invoke(instance, this)
                        result.success(true)
                    } catch (e: Exception) {
                        try {
                            val audioManager = getSystemService(android.content.Context.AUDIO_SERVICE) as android.media.AudioManager
                            audioManager.mode = android.media.AudioManager.MODE_NORMAL
                            audioManager.isSpeakerphoneOn = false
                        } catch (ex: Exception) {}
                        result.success(true)
                    }
                }
                "openSettings" -> {
                    val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    startActivity(intent)
                    result.success(true)
                }
                "setChittiStatus" -> {
                    val status = call.argument<String>("status")
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod(
                                "setChittiStatus",
                                String::class.java,
                            )
                            method.invoke(service, status)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "clickElement" -> {
                    val text = call.argument<String>("text") ?: ""
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("performClick", String::class.java)
                            result.success(method.invoke(service, text) as Boolean)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "inputText" -> {
                    val label = call.argument<String>("label") ?: ""
                    val text = call.argument<String>("text") ?: ""
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("performInput", String::class.java, String::class.java)
                            result.success(method.invoke(service, label, text) as Boolean)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "scroll" -> {
                    val direction = call.argument<String>("direction") ?: "down"
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("performScroll", String::class.java)
                            result.success(method.invoke(service, direction) as Boolean)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "goBack" -> {
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("performGlobalAction", Int::class.javaPrimitiveType ?: Int::class.java)
                            result.success(method.invoke(service, android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK) as Boolean)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "goHome" -> {
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("performGlobalAction", Int::class.javaPrimitiveType ?: Int::class.java)
                            result.success(method.invoke(service, android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_HOME) as Boolean)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "readScreen" -> {
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("readScreen")
                            result.success(method.invoke(service) as String)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "activePackageName" -> {
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("activePackageName")
                            result.success(method.invoke(service) as String)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "isWhatsAppActive" -> {
                    val service = getAccessibilityServiceInstance()
                    if (service != null) {
                        try {
                            val method = service.javaClass.getMethod("isWhatsAppActive")
                            result.success(method.invoke(service) as Boolean)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        result.error("SERVICE_UNAVAILABLE", "Accessibility Service is not running", null)
                    }
                }
                "launchApp" -> {
                    val appLabel = call.argument<String>("label") ?: ""
                    val pm = packageManager
                    val normalizedLabel = appLabel.trim().lowercase()
                    // Prefer stable package IDs for the apps used by the
                    // accessibility ScreenLoop. Display labels can be
                    // localized or duplicated by OEM/Business variants, so
                    // label-only lookup was not reliable for WhatsApp.
                    val explicitPackages = when (normalizedLabel) {
                        "gemini", "google gemini", "bard" -> listOf(
                            "com.google.android.apps.bard",
                            "com.google.android.googlequicksearchbox",
                        )
                        "whatsapp" -> listOf("com.whatsapp.w4b", "com.whatsapp")
                        "chrome" -> listOf("com.android.chrome")
                        "calculator" -> listOf(
                            "com.sec.android.app.popupcalculator",
                            "com.vivo.calculator",
                            "com.android.calculator2",
                        )
                        "settings" -> listOf("com.android.settings")
                        "youtube" -> listOf("com.google.android.youtube")
                        "camera" -> listOf(
                            "com.sec.android.app.camera",
                            "com.android.camera2",
                            "com.vivo.camera",
                        )
                        "gallery" -> listOf(
                            "com.sec.android.gallery3d",
                            "com.google.android.apps.photos",
                            "com.android.gallery3d",
                        )
                        else -> emptyList()
                    }
                    var targetPackage: String? = explicitPackages.firstOrNull {
                        pm.getLaunchIntentForPackage(it) != null
                    }
                    if (targetPackage == null) {
                        val apps = pm.getInstalledApplications(0)
                        for (app in apps) {
                            val name = pm.getApplicationLabel(app).toString()
                            if (name.equals(appLabel, ignoreCase = true)) {
                                targetPackage = app.packageName
                                break
                            }
                        }
                    }
                    if (targetPackage != null) {
                        val launchIntent = pm.getLaunchIntentForPackage(targetPackage)
                        if (launchIntent != null) {
                            launchIntent.flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            startActivity(launchIntent)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "sendSms" -> {
                    val number = call.argument<String>("number") ?: ""
                    val message = call.argument<String>("message") ?: ""
                    if (number.isNotEmpty() && message.isNotEmpty()) {
                        try {
                            val smsManager = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
                                getSystemService(android.telephony.SmsManager::class.java)
                            } else {
                                @Suppress("DEPRECATION")
                                android.telephony.SmsManager.getDefault()
                            }
                            val parts = smsManager.divideMessage(message)
                            if (parts.size > 1) {
                                smsManager.sendMultipartTextMessage(number, null, parts, null, null)
                            } else {
                                smsManager.sendTextMessage(number, null, message, null, null)
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SMS_SEND_FAILED", e.message, null)
                        }
                    } else {
                        result.error("INVALID_ARGS", "Phone number and message must not be empty", null)
                    }
                }
                // NEW (Aug 31 2026 — Option A: default-dialer role for
                // real call-speaker control). Same reflection-free
                // pattern as the rest of this channel — these two are
                // plain Android APIs, no PhoneCallService involvement,
                // so no reflection decoupling is needed. Polled from
                // Flutter the same way accessibilityServiceEnabled is
                // (checked again on app resume), since the actual grant
                // happens in a system dialog this app doesn't control
                // the result of directly.
                "isDefaultDialer" -> {
                    try {
                        val telecomManager = getSystemService(android.telecom.TelecomManager::class.java)
                        result.success(telecomManager?.defaultDialerPackage == packageName)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // FIX (Sep 1 2026 — Nizam: "button-ah tap pannamudida
                // athu dummy-ya than iruku"). This used to fire
                // startActivity() and blindly return success(true) even
                // when isRoleAvailable() was false or roleManager was
                // null — exactly a silent no-op that LOOKS like a dead
                // button. Now returns a real status string Dart can show
                // (same diagnostics-over-guessing discipline as the
                // speaker-route fix), and falls back to the OS's own
                // "Default apps" settings screen — which lets the admin
                // set Chitti as Phone app manually — whenever the direct
                // role-request path isn't available or throws.
                "requestDefaultDialerRole" -> {
                    var outcome = "unknown"
                    try {
                        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                            val roleManager = getSystemService(android.app.role.RoleManager::class.java)
                            when {
                                roleManager == null -> outcome = "RoleManager unavailable on this device"
                                roleManager.isRoleHeld(android.app.role.RoleManager.ROLE_DIALER) -> {
                                    openDefaultAppsSettingsFallback()
                                    outcome = "already held — opened Default Apps settings"
                                }
                                !roleManager.isRoleAvailable(android.app.role.RoleManager.ROLE_DIALER) -> {
                                    outcome = "ROLE_DIALER not available on this device — opened Default Apps settings instead"
                                    openDefaultAppsSettingsFallback()
                                }
                                else -> {
                                    val roleIntent = roleManager.createRequestRoleIntent(android.app.role.RoleManager.ROLE_DIALER)
                                    startActivityForResult(roleIntent, 9912)
                                    outcome = "role request dialog launched"
                                }
                            }
                        } else {
                            @Suppress("DEPRECATION")
                            val changeIntent = Intent(android.telecom.TelecomManager.ACTION_CHANGE_DEFAULT_DIALER).apply {
                                putExtra(android.telecom.TelecomManager.EXTRA_CHANGE_DEFAULT_DIALER_PACKAGE_NAME, packageName)
                            }
                            startActivity(changeIntent)
                            outcome = "legacy change-dialer dialog launched (pre-Android 10)"
                        }
                    } catch (e: Exception) {
                        outcome = "threw ${e.javaClass.simpleName}: ${e.message} — opened Default Apps settings instead"
                        openDefaultAppsSettingsFallback()
                    }
                    result.success(outcome)
                }
                // NEW (Sep 1 2026 — CTO/Gemini diagnosis): routes the
                // call-screening greeting through a native TextToSpeech
                // instance configured with USAGE_VOICE_COMMUNICATION
                // (ChittiCallVoice.kt) instead of flutter_tts's
                // hardcoded media-usage attributes — see that file's
                // header for the full reasoning. Events (START/DONE/
                // ERROR) come back async via onCallVoiceEvent since
                // TTS playback isn't synchronous.
                "speakOnCallStream" -> {
                    val text = call.argument<String>("text") ?: ""
                    val locale = call.argument<String>("locale") ?: "en-US"
                    // NEW (Sep 2026 — voice pinning reaches the real
                    // call-screening greeting too): reflected via the
                    // 5-arg @JvmOverloads signature ChittiCallVoice.kt
                    // now exposes. null is a valid, common value (no
                    // voice pinned), so this stays an explicit String?
                    // reflection call rather than falling back to the
                    // old 4-arg method, which no longer needs to exist
                    // as a separate lookup path.
                    val voiceName = call.argument<String>("voiceName")
                    try {
                        val clazz = Class.forName("com.allin1.ChittiCallVoice")
                        val method = clazz.getMethod(
                            "speak",
                            android.content.Context::class.java,
                            String::class.java,
                            String::class.java,
                            Function1::class.java,
                            String::class.java,
                        )
                        val onEvent: (String) -> Unit = { event ->
                            runOnUiThread {
                                channel.invokeMethod("onCallVoiceEvent", mapOf("event" to event))
                            }
                        }
                        method.invoke(null, this, text, locale, onEvent, voiceName)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("CALL_VOICE_FAILED", e.message, null)
                    }
                }
                "stopCallVoice" -> {
                    try {
                        val clazz = Class.forName("com.allin1.ChittiCallVoice")
                        val method = clazz.getMethod("stop")
                        method.invoke(null)
                    } catch (_: Exception) {}
                    result.success(true)
                }
                // NEW (Sep 2 2026 — quick-greeting beep, see
                // ChittiCallVoice.playBeep). Blocks for the tone's
                // duration, so it runs on a background thread rather
                // than the method-channel/UI thread; result is returned
                // immediately since the Dart side doesn't need to wait
                // for the beep to actually finish playing.
                "playCallBeep" -> {
                    Thread {
                        try {
                            val clazz = Class.forName("com.allin1.ChittiCallVoice")
                            val method = clazz.getMethod("playBeep", Int::class.java)
                            method.invoke(null, 400)
                        } catch (_: Exception) {}
                    }.start()
                    result.success(true)
                }
                // NEW (Sep 1 2026 — minimal dialer, see
                // admin_dialer_screen.dart). Once this app holds
                // ROLE_DIALER the OS stops offering its own phone UI,
                // so placing/ending a call has to be possible from
                // here. placeCall() is the same system entry point
                // ChittiDialerActivity uses for tel: taps — one calling
                // path, not two.
                "placeCall" -> {
                    val number = call.argument<String>("number")?.trim() ?: ""
                    if (number.isEmpty()) {
                        result.success("No number given")
                    } else {
                        try {
                            val tm = getSystemService(android.telecom.TelecomManager::class.java)
                            val uri = android.net.Uri.fromParts("tel", number, null)
                            tm?.placeCall(uri, null)
                            result.success("Calling $number…")
                        } catch (e: SecurityException) {
                            result.success("CALL_PHONE permission not granted — allow it in app settings.")
                        } catch (e: Exception) {
                            result.success("Could not place the call: ${e.message}")
                        }
                    }
                }
                "hangUpCall" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod("hangUpActiveCall", android.content.Context::class.java)
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        method.invoke(instance, this)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // NEW (Sep 2 2026 — incoming-call screen, see
                // AdminIncomingCallScreen). Answer/decline a still-
                // RINGING call, distinct from placeCall/hangUpCall
                // above which act on an already-connected call.
                "answerIncomingCall" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod("manualAnswerCall", android.content.Context::class.java)
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        method.invoke(instance, this)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "declineIncomingCall" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod("declineRingingCall")
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        method.invoke(instance)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "toggleSpeaker" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod("toggleSpeakerOnActiveCall", android.content.Context::class.java)
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        method.invoke(instance, this)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                // Distinct from "getActiveCallState" above, which reports
                // the screening pipeline's own cached state. This one
                // reports the live Telecom call the dialer UI needs.
                "getActiveCallInfo" -> {
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod("activeCallInfo")
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        @Suppress("UNCHECKED_CAST")
                        val info = method.invoke(instance) as? Map<String, Any?>
                        result.success(info)
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "pinDialerShortcut" -> {
                    try {
                        if (!androidx.core.content.pm.ShortcutManagerCompat.isRequestPinShortcutSupported(this)) {
                            result.success("Launcher does not support pinning shortcuts. Long-press the Admin icon instead.")
                        } else {
                            val shortcutIntent = Intent(Intent.ACTION_VIEW).apply {
                                setClassName(packageName, "com.allin1.AdminDialerShortcutActivity")
                            }
                            val icon = androidx.core.graphics.drawable.IconCompat.createWithResource(
                                this,
                                applicationInfo.icon,
                            )
                            val shortcut = androidx.core.content.pm.ShortcutInfoCompat.Builder(this, "admin_dialer_pin")
                                .setShortLabel("Allin1 Dialer")
                                .setLongLabel("Open Allin1 Phone Dialer")
                                .setIcon(icon)
                                .setIntent(shortcutIntent)
                                .build()
                            val ok = androidx.core.content.pm.ShortcutManagerCompat.requestPinShortcut(this, shortcut, null)
                            result.success(if (ok) "requested" else "Could not request shortcut pin.")
                        }
                    } catch (e: Exception) {
                        result.success("Could not pin shortcut: ${e.message}")
                    }
                }
                // NEW (Sep 1 2026 — in-call screen): start/stop call
                // recording DURING a call, rather than the choice being
                // fixed when the call connected. Returns the resulting
                // state so the UI reflects what actually happened (e.g.
                // it stays off if the recorder failed to start).
                "setCallRecording" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    try {
                        val serviceClass = Class.forName("com.allin1.PhoneCallService")
                        val method = serviceClass.getMethod(
                            "setRecordingActive",
                            android.content.Context::class.java,
                            Boolean::class.javaPrimitiveType,
                        )
                        val instance = try { serviceClass.getField("INSTANCE").get(null) } catch (e: Exception) { null }
                        val nowRecording = method.invoke(instance, this, enabled) as? Boolean ?: false
                        result.success(nowRecording)
                    } catch (e: Exception) {
                        result.error("RECORDING_TOGGLE_FAILED", e.message, null)
                    }
                }
                "getRecentSms" -> {
                    try {
                        val prefs = getSharedPreferences("FlutterSharedPreferences", android.content.Context.MODE_PRIVATE)
                        val rawJson = prefs.getString("flutter.chitti_recent_sms_log", "[]") ?: "[]"
                        result.success(rawJson)
                    } catch (e: Exception) {
                        result.error("SMS_READ_FAILED", e.message, null)
                    }
                }
                // NEW (Nov 11 2026 — Chitti WhatsApp Image Broadcast):
                // Shares an image file + caption to a specific WhatsApp
                // contact via Intent.ACTION_SEND using FileProvider.
                // Delegates to ChittiAccessibilityService.shareImageToWhatsApp().
                "shareWhatsAppImage" -> {
                    val phone = call.argument<String>("phone") ?: ""
                    val caption = call.argument<String>("caption") ?: ""
                    val imagePath = call.argument<String>("imagePath") ?: ""
                    val svc = getAccessibilityServiceInstance()
                    if (svc != null) {
                        try {
                            val method = svc.javaClass.getMethod(
                                "shareImageToWhatsApp",
                                String::class.java,
                                String::class.java,
                                String::class.java
                            )
                            result.success(method.invoke(svc, phone, caption, imagePath) as Boolean)
                        } catch (e: Exception) {
                            result.error("REFLECTION_ERROR", e.message, null)
                        }
                    } else {
                        // Accessibility Service not running — fall back to a
                        // plain Intent share so the admin can still tap Send manually.
                        try {
                            val imageFile = java.io.File(imagePath)
                            if (imageFile.exists()) {
                                val uri = androidx.core.content.FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileProvider",
                                    imageFile
                                )
                                val targetPackage = when {
                                    packageManager.getLaunchIntentForPackage("com.whatsapp.w4b") != null ->
                                        "com.whatsapp.w4b"
                                    packageManager.getLaunchIntentForPackage("com.whatsapp") != null ->
                                        "com.whatsapp"
                                    else -> ""
                                }
                                if (targetPackage.isEmpty()) {
                                    result.error("WHATSAPP_NOT_INSTALLED", "WhatsApp or WhatsApp Business is not installed", null)
                                    return@setMethodCallHandler
                                }
                                val mimeType = when (imageFile.extension.lowercase()) {
                                    "mp4", "mov", "mkv", "3gp", "webm", "avi" -> "video/*"
                                    else -> "image/*"
                                }
                                val intent = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                                    type = mimeType
                                    `package` = targetPackage
                                    putExtra(android.content.Intent.EXTRA_STREAM, uri)
                                    putExtra(android.content.Intent.EXTRA_TEXT, caption)
                                    putExtra("jid", "${phone}@s.whatsapp.net")
                                    addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } else {
                                result.success(false)
                            }
                        } catch (e: Exception) {
                            result.error("SHARE_FAILED", e.message, null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // Setup listener for incoming voice commands from the floating bubble
        voiceCommandCallback = { command ->
            runOnUiThread {
                channel.invokeMethod("onVoiceCommand", mapOf("command" to command))
            }
        }

        // Setup listener for phone call state changes
        callStateCallback = { event, number, recordingPath ->
            runOnUiThread {
                channel.invokeMethod("onCallStateChanged", mapOf("event" to event, "number" to number, "recordingPath" to recordingPath))
            }
        }

        // Setup listener for the in-call notification tap
        openInCallScreenCallback = {
            runOnUiThread {
                channel.invokeMethod("onOpenInCallScreen", null)
            }
        }

        // Setup listener for the launcher's static "Dialer" shortcut
        openDialerScreenCallback = {
            runOnUiThread {
                channel.invokeMethod("onOpenDialerScreen", null)
            }
        }

        // Setup listener for the assistant-gesture trigger (ChittiVoiceInteractionSession)
        assistTriggerCallback = {
            runOnUiThread {
                channel.invokeMethod("onAssistTriggered", null)
            }
        }

        // Setup listener for incoming SMS messages
        smsReceivedCallback = { sender, body ->
            runOnUiThread {
                channel.invokeMethod("onSmsReceived", mapOf("sender" to sender, "body" to body))
            }
        }

        // Cold-start check: If MainActivity is booting while a voice command arrived from the floating bubble
        val bootVoiceCmd = intent?.getStringExtra("voice_command")
        if (!bootVoiceCmd.isNullOrEmpty()) {
            intent?.removeExtra("voice_command")
            runOnUiThread {
                channel.invokeMethod("onVoiceCommand", mapOf("command" to bootVoiceCmd))
            }
        }

        // Cold-start check: same recovery for the assist-gesture trigger —
        // onCreate() may have already run and found no listener attached
        // yet if the engine was still cold-booting.
        val bootAssistTrigger = intent?.getBooleanExtra("assist_trigger", false) == true
        if (bootAssistTrigger) {
            intent?.removeExtra("assist_trigger")
            runOnUiThread {
                channel.invokeMethod("onAssistTriggered", null)
            }
        }

        // Cold-start check: If MainActivity is booting while a call was just accepted,
        // retrieve the cached state and invoke the Dart channel immediately.
        try {
            val serviceClass = Class.forName("com.allin1.PhoneCallService")
            val stateField = serviceClass.getField("activeCallState")
            val numberField = serviceClass.getField("activeCallerNumber")
            val state = stateField.get(null) as? String
            val number = numberField.get(null) as? String
            if (state == "connected" && !number.isNullOrEmpty()) {
                stateField.set(null, null)
                runOnUiThread {
                    channel.invokeMethod("onCallStateChanged", mapOf("event" to "connected", "number" to number))
                }
            }
        } catch (e: Exception) {
            // Safe fallback for other flavors where PhoneCallService doesn't exist
        }
    }

    // NEW (Sep 1 2026 — "button dummy" fix). Manual escape hatch to the
    // OS's own "Default apps" list, which lets the admin pick Chitti as
    // the Phone app by hand regardless of why the direct RoleManager
    // request didn't fire a dialog. Location varies a little by OEM
    // skin, but this intent (added in API 24) is the standard entry
    // point on stock and most custom Android builds.
    private fun openDefaultAppsSettingsFallback() {
        try {
            val intent = Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(intent)
        } catch (e: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_SETTINGS).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK })
            } catch (_: Exception) {}
        }
    }

    private fun getAccessibilityServiceInstance(): Any? {
        return try {
            val clazz = Class.forName("com.allin1.ChittiAccessibilityService")
            val field = clazz.getField("instance")
            field.get(null)
        } catch (e: Exception) {
            null
        }
    }

    private fun isAccessibilityServiceEnabled(): Boolean {
        return try {
            val serviceClass = Class.forName("com.allin1.ChittiAccessibilityService")
            val expectedComponentName = ComponentName(this, serviceClass)
            val enabledServices = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
            val colonSplitter = TextUtils.SimpleStringSplitter(':')
            colonSplitter.setString(enabledServices)
            while (colonSplitter.hasNext()) {
                val componentNameString = colonSplitter.next()
                val enabledComponent = ComponentName.unflattenFromString(componentNameString)
                if (enabledComponent != null && enabledComponent == expectedComponentName) {
                    return true
                }
            }
            false
        } catch (e: Exception) {
            false
        }
    }

    override fun onStop() {
        super.onStop()
        try {
            android.webkit.CookieManager.getInstance().flush()
        } catch (_: Exception) {}
    }

    override fun onDestroy() {
        voiceCommandCallback = null
        callStateCallback = null
        assistTriggerCallback = null
        smsReceivedCallback = null
        openInCallScreenCallback = null
        openDialerScreenCallback = null
        super.onDestroy()
    }
}
