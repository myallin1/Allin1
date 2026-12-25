package com.allin1

import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import org.webrtc.VideoFrame
import org.webrtc.VideoSink
import org.webrtc.VideoTrack
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

// Sample the running projection directly. No file, frame queue or per-turn capture.
internal class ChittiLiveVideo(private val track: VideoTrack,
    private val deliver: (ByteArray?) -> Unit) : VideoSink {
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val busy = AtomicBoolean()
    @Volatile private var closed = false
    @Volatile private var next = 0L
    fun start() = track.addSink(this)
    fun close() {
        closed = true
        runCatching { track.removeSink(this) }
        worker.shutdown()
    }
    override fun onFrame(frame: VideoFrame) {
        val now = SystemClock.elapsedRealtime()
        if (closed || now < next || !busy.compareAndSet(false, true)) return
        next = now + 1000
        frame.retain()
        try {
            worker.execute {
                val bytes = try { if (closed) null else encode(frame) }
                    catch (_: Exception) { null }
                    finally { frame.release() }
                main.post {
                    busy.set(false)
                    if (!closed) deliver(bytes)
                }
            }
        } catch (_: java.util.concurrent.RejectedExecutionException) {
            frame.release()
        }
    }
    private fun encode(frame: VideoFrame): ByteArray {
        val src = frame.buffer
        val scale = minOf(1.0, 896.0 / maxOf(src.width, src.height))
        val w = (src.width * scale).toInt() and -2
        val h = (src.height * scale).toInt() and -2
        val scaled = src.cropAndScale(0, 0, src.width, src.height, w, h)
        val planes = try { checkNotNull(scaled.toI420()) } finally { scaled.release() }
        val pixels = ByteArray(w * h * 3 / 2)
        try {
            val y = planes.dataY
            val u = planes.dataU
            val v = planes.dataV
            for (row in 0 until h) {
                y.position(row * planes.strideY)
                y.get(pixels, row * w, w)
            }
            var index = w * h
            for (row in 0 until h / 2) for (col in 0 until w / 2) {
                pixels[index++] = v.get(row * planes.strideV + col)
                pixels[index++] = u.get(row * planes.strideU + col)
            }
        } finally { planes.release() }
        val output = ByteArrayOutputStream()
        check(YuvImage(pixels, ImageFormat.NV21, w, h, null)
            .compressToJpeg(Rect(0, 0, w, h), 74, output))
        return output.toByteArray()
    }
}
