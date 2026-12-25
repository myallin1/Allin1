package com.allin1

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.ImageView
import android.widget.TextView
import android.net.Uri
import android.provider.Settings
import java.util.Locale

class ChittiAccessibilityService : AccessibilityService() {

    companion object {
        @JvmField
        var instance: ChittiAccessibilityService? = null
    }

    private var windowManager: WindowManager? = null
    private var floatingBubble: ImageView? = null
    private var statusPanel: TextView? = null
    private var layoutParams: WindowManager.LayoutParams? = null
    private var statusLayoutParams: WindowManager.LayoutParams? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        serviceInfo = serviceInfo.apply {
            eventTypes = eventTypes or AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED or
                AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED or AccessibilityEvent.TYPE_VIEW_SCROLLED
        }
        setupFloatingBubble()
    }

    override fun onUnbind(intent: Intent?): Boolean {
        removeFloatingBubble()
        instance = null
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        removeFloatingBubble()
        speechRecognizer?.destroy()
        instance = null
        super.onDestroy()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        when (event?.eventType) {
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED,
            AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED,
            AccessibilityEvent.TYPE_VIEW_SCROLLED -> ChittiScreenEvents.changed()
        }
    }

    override fun onInterrupt() {
        // No-op
    }

    private fun setupFloatingBubble() {
        mainHandler.post {
            try {
                windowManager = getSystemService(Context.WINDOW_SERVICE) as WindowManager
                
                // Ensure overlay permission is granted to prevent BadTokenException crash
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                    val intent = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:$packageName")).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK
                    }
                    startActivity(intent)
                    return@post
                }
                
                val scale = resources.displayMetrics.density
                val sizePx = (58 * scale + 0.5f).toInt() // Call button size (58dp)

                floatingBubble = ImageView(this)
                
                // Try loading Chitti's WebP/GIF asset from Flutter
                try {
                    val assetManager = assets
                    val inputStream = assetManager.open("flutter_assets/assets/ai/ai_robot.webp")
                    val bitmap = BitmapFactory.decodeStream(inputStream)
                    floatingBubble?.setImageBitmap(bitmap)
                } catch (e: Exception) {
                    // Fallback to launcher icon
                    floatingBubble?.setImageResource(R.mipmap.ic_launcher)
                }

                floatingBubble?.scaleType = ImageView.ScaleType.FIT_CENTER

                // Setup layout params for drawing over other apps
                layoutParams = WindowManager.LayoutParams(
                    sizePx,
                    sizePx,
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                        WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                    } else {
                        WindowManager.LayoutParams.TYPE_PHONE
                    },
                    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
                    PixelFormat.TRANSLUCENT
                )

                layoutParams?.gravity = Gravity.TOP or Gravity.START
                layoutParams?.x = 100
                layoutParams?.y = 500

                // Touch listener for dragging and clicking
                floatingBubble?.setOnTouchListener(object : View.OnTouchListener {
                    private var initialX = 0
                    private var initialY = 0
                    private var initialTouchX = 0f
                    private var initialTouchY = 0f
                    private var isMoving = false

                    override fun onTouch(v: View?, event: MotionEvent): Boolean {
                        val lp = layoutParams ?: return false
                        when (event.action) {
                            MotionEvent.ACTION_DOWN -> {
                                initialX = lp.x
                                initialY = lp.y
                                initialTouchX = event.rawX
                                initialTouchY = event.rawY
                                isMoving = false
                                return true
                            }
                            MotionEvent.ACTION_MOVE -> {
                                val dx = (event.rawX - initialTouchX).toInt()
                                val dy = (event.rawY - initialTouchY).toInt()
                                if (Math.abs(dx) > 10 || Math.abs(dy) > 10) {
                                    isMoving = true
                                }
                                if (isMoving) {
                                    lp.x = initialX + dx
                                    lp.y = initialY + dy
                                    windowManager?.updateViewLayout(floatingBubble, lp)
                                }
                                return true
                            }
                            MotionEvent.ACTION_UP -> {
                                if (!isMoving) {
                                    v?.performClick()
                                }
                                return true
                            }
                        }
                        return false
                    }
                })

                floatingBubble?.setOnClickListener {
                    triggerVoiceListening()
                }

                windowManager?.addView(floatingBubble, layoutParams)
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private fun removeFloatingBubble() {
        mainHandler.post {
            try {
                if (statusPanel != null && windowManager != null) {
                    windowManager?.removeView(statusPanel)
                    statusPanel = null
                }
                if (floatingBubble != null && windowManager != null) {
                    windowManager?.removeView(floatingBubble)
                    floatingBubble = null
                }
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    /** Mirrors the active Chitti task outside the Flutter Activity. */
    fun setChittiStatus(status: String?) {
        mainHandler.post {
            val text = status?.trim().orEmpty()
            try {
                if (text.isEmpty()) {
                    if (statusPanel != null && windowManager != null) {
                        windowManager?.removeView(statusPanel)
                        statusPanel = null
                    }
                    return@post
                }
                if (windowManager == null ||
                    (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M &&
                        !Settings.canDrawOverlays(this))) {
                    return@post
                }
                val density = resources.displayMetrics.density
                val panel = statusPanel ?: TextView(this).also { view ->
                    view.setTextColor(Color.WHITE)
                    view.setTextSize(13f)
                    view.setPadding(
                        (14 * density).toInt(),
                        (10 * density).toInt(),
                        (14 * density).toInt(),
                        (10 * density).toInt(),
                    )
                    view.maxLines = 3
                    view.ellipsize = android.text.TextUtils.TruncateAt.END
                    view.background = GradientDrawable().apply {
                        setColor(Color.argb(232, 32, 28, 46))
                        cornerRadius = 18 * density
                        setStroke((1 * density).toInt(), Color.argb(120, 255, 120, 190))
                    }
                    view.setOnClickListener {
                        try {
                            val intent = Intent(this, MainActivity::class.java).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                                putExtra("assist_trigger", true)
                                putExtra("assist_wake", true)
                            }
                            startActivity(intent)
                        } catch (e: Exception) {
                            e.printStackTrace()
                        }
                    }
                    statusPanel = view
                    val params = WindowManager.LayoutParams(
                        (300 * density).toInt(),
                        WindowManager.LayoutParams.WRAP_CONTENT,
                        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                        } else {
                            WindowManager.LayoutParams.TYPE_PHONE
                        },
                        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                        PixelFormat.TRANSLUCENT,
                    ).apply {
                        gravity = Gravity.BOTTOM or Gravity.END
                        x = (12 * density).toInt()
                        y = (112 * density).toInt()
                    }
                    statusLayoutParams = params
                    windowManager?.addView(view, params)
                    view
                }
                panel.text = "Chitti  •  $text"
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }

    private fun triggerVoiceListening() {
        mainHandler.post {
            // Visual feedback: dim Chitti slightly to show listening mode
            floatingBubble?.alpha = 0.5f

            speechRecognizer?.destroy()
            speechRecognizer = SpeechRecognizer.createSpeechRecognizer(this)

            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault())
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }

            speechRecognizer?.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {
                    floatingBubble?.alpha = 1.0f
                }
                override fun onError(error: Int) {
                    floatingBubble?.alpha = 1.0f
                }
                override fun onResults(results: Bundle?) {
                    floatingBubble?.alpha = 1.0f
                    val voiceResults = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    if (!voiceResults.isNullOrEmpty()) {
                        val command = voiceResults[0]
                        // NEW (Aug 30 2026 — Nizam: "home page la chitti
                        // thotta yethume nadakala"). ROOT CAUSE: speech
                        // recognition here is native and works fine from
                        // any screen, but the reply it triggers
                        // (GuruOverlayService.show(), in
                        // ChittiAccessibilityBridge.onVoiceCommandReceived)
                        // is a FLUTTER overlay scoped to this app's own
                        // Activity — it can never be visible while the
                        // launcher/home screen or another app is what's
                        // actually on screen. Bringing MainActivity to the
                        // foreground FIRST, same FLAG_ACTIVITY_NEW_TASK
                        // pattern PhoneCallService already uses for calls,
                        // is what makes the answer actually visible instead
                        // of silently rendering into a backgrounded app.
                        try {
                            val launchIntent = applicationContext.packageManager
                                .getLaunchIntentForPackage(applicationContext.packageName)
                            launchIntent?.let {
                                it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                                it.putExtra("voice_command", command)
                                applicationContext.startActivity(it)
                            }
                        } catch (e: Exception) {
                            e.printStackTrace()
                        }
                        try {
                            val mainActivityClass = Class.forName("com.allin1.MainActivity")
                            val callbackField = mainActivityClass.getField("voiceCommandCallback")
                            val callback = callbackField.get(null) as? kotlin.jvm.functions.Function1<String, Unit>
                            callback?.invoke(command)
                        } catch (e: Exception) {
                            e.printStackTrace()
                        }
                    }
                }
                override fun onPartialResults(partialResults: Bundle?) {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
            })

            speechRecognizer?.startListening(intent)
        }
    }

    // Accessibility Actions
    fun performClick(text: String): Boolean {
        val rootNode = rootInActiveWindow ?: return false
        val nodes = findNodesByTextOrDescription(rootNode, text)
        if (nodes.isEmpty()) return false
        for (node in nodes) {
            if (node.isClickable) {
                node.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                return true
            }
            var parent = node.parent
            while (parent != null) {
                if (parent.isClickable) {
                    parent.performAction(AccessibilityNodeInfo.ACTION_CLICK)
                    return true
                }
                parent = parent.parent
            }
        }
        return false
    }

    /**
     * Flutter exposes Semantics labels as contentDescription on Android,
     * while many native controls expose visible text.  Search both so a
     * voice action remains stable across Flutter and native screens.
     */
    private fun findNodesByTextOrDescription(
        root: AccessibilityNodeInfo,
        query: String
    ): List<AccessibilityNodeInfo> {
        val needle = query.trim()
        if (needle.isEmpty()) return emptyList()
        val result = LinkedHashSet<AccessibilityNodeInfo>()
        root.findAccessibilityNodeInfosByText(needle)?.let { result.addAll(it) }
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val node = queue.removeFirst()
            val description = node.contentDescription?.toString().orEmpty()
            if (description.equals(needle, ignoreCase = true) ||
                description.contains(needle, ignoreCase = true)) {
                result.add(node)
            }
            for (index in 0 until node.childCount) {
                node.getChild(index)?.let(queue::addLast)
            }
        }
        return result.toList()
    }

    fun performInput(label: String, text: String): Boolean {
        val rootNode = rootInActiveWindow ?: return false
        val nodes = findNodesByTextOrDescription(rootNode, label)
        if (nodes.isEmpty()) return false
        for (node in nodes) {
            val parent = node.parent ?: continue
            for (i in 0 until parent.childCount) {
                val child = parent.getChild(i) ?: continue
                if (child.className == "android.widget.EditText" || child.isEditable) {
                    val arguments = Bundle()
                    arguments.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
                    return child.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, arguments)
                }
            }
        }
        return false
    }

    fun performScroll(direction: String): Boolean {
        val rootNode = rootInActiveWindow ?: return false
        val action = when (direction.lowercase()) {
            "down" -> AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
            "up" -> AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
            else -> AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
        }
        return rootNode.performAction(action)
    }

    fun readScreen(): String {
        val rootNode = rootInActiveWindow ?: return "Screen is empty"
        val sb = StringBuilder()
        traverseNode(rootNode, sb)
        return sb.toString()
    }

    /**
     * Returns the package currently exposed to the accessibility service.
     * Flutter uses this as a hard boundary before offering WhatsApp-specific
     * read/reply actions; generic click/type must never be mistaken for a
     * WhatsApp session.
     */
    fun activePackageName(): String =
        rootInActiveWindow?.packageName?.toString().orEmpty()

    fun isWhatsAppActive(): Boolean {
        val packageName = activePackageName()
        return packageName == "com.whatsapp" ||
            packageName == "com.whatsapp.w4b"
    }

    /**
     * NEW (Nov 11 2026 — Chitti WhatsApp Image Broadcast):
     * Shares an image+caption to a specific WhatsApp contact via
     * Android Intent.ACTION_SEND. Opens WhatsApp's share sheet
     * with the image pre-loaded and caption pre-filled, targeted
     * to the specific phone number via WhatsApp's send URL.
     * The user (or Chitti's accessibility Send tap) completes the send.
     */
    fun shareImageToWhatsApp(phone: String, caption: String, imagePath: String): Boolean {
        return try {
            val imageFile = java.io.File(imagePath)
            if (!imageFile.exists()) return false

            val uri = androidx.core.content.FileProvider.getUriForFile(
                applicationContext,
                "${applicationContext.packageName}.fileProvider",
                imageFile
            )

            val targetPackage = when {
                packageManager.getLaunchIntentForPackage("com.whatsapp.w4b") != null ->
                    "com.whatsapp.w4b"
                packageManager.getLaunchIntentForPackage("com.whatsapp") != null ->
                    "com.whatsapp"
                else -> return false
            }
            val mimeType = when (imageFile.extension.lowercase()) {
                "mp4", "mov", "mkv", "3gp", "webm", "avi" -> "video/*"
                else -> "image/*"
            }
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                `package` = targetPackage
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_TEXT, caption)
                putExtra("jid", "${phone}@s.whatsapp.net")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            applicationContext.startActivity(intent)
            true
        } catch (e: Exception) {
            e.printStackTrace()
            false
        }
    }

    /**
     * NEW (Nov 11 2026): Checks if WhatsApp is currently the foreground app.
     * Called from Flutter MethodChannel to verify before auto-tapping Send.
     */
    fun isWhatsAppForeground(): Boolean = isWhatsAppActive()

    private fun traverseNode(node: AccessibilityNodeInfo?, sb: StringBuilder) {
        if (node == null) return
        val text = node.text
        val desc = node.contentDescription
        if (!text.isNullOrEmpty()) {
            sb.append(text).append("\n")
        } else if (!desc.isNullOrEmpty()) {
            sb.append(desc).append("\n")
        }
        for (i in 0 until node.childCount) {
            traverseNode(node.getChild(i), sb)
        }
    }
}
