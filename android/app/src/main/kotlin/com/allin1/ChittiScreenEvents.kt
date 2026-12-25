package com.allin1

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

// Main-thread invalidation pulses only. Never retain text or window nodes.
internal object ChittiScreenEvents : EventChannel.StreamHandler {
    private val handler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var pending = false
    private val notifyChange = Runnable {
        pending = false
        sink?.success(true)
    }
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }
    override fun onCancel(arguments: Any?) {
        handler.removeCallbacks(notifyChange)
        pending = false
        sink = null
    }
    fun changed() {
        if (sink != null && !pending) pending = handler.postDelayed(notifyChange, 60)
    }
}
