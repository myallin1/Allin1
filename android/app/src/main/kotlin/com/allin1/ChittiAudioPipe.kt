package com.allin1

import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.ParcelFileDescriptor
import android.system.Os
import android.system.OsConstants
import java.io.Closeable

// In-memory mono PCM, never persisted. A stalled recognizer cannot keep
// recording indefinitely: a full pipe closes the stream.
internal class ChittiAudioPipe(private val live: ((ByteArray) -> Unit)? = null, private val onFailure: () -> Unit) : Closeable {
    private val ends = ParcelFileDescriptor.createPipe()
    val reader get() = ends[0]
    private val sink = ParcelFileDescriptor.AutoCloseOutputStream(ends[1])
    @Volatile private var closed = false
    private var source: AudioRecord? = null
    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null

    @android.annotation.SuppressLint("MissingPermission")
    fun start() {
        val fd = ends[1].fileDescriptor
        Os.fcntlInt(fd, OsConstants.F_SETFL, Os.fcntlInt(fd, OsConstants.F_GETFL, 0) or OsConstants.O_NONBLOCK)
        val mono = AudioFormat.CHANNEL_IN_MONO
        val pcm = AudioFormat.ENCODING_PCM_16BIT
        // In live duplex mode, VOICE_COMMUNICATION enables hardware echo
        // cancellation so speaker playback of Gemini's voice does not feed
        // back into the mic and trigger self-interruption ("cut-cut-cut").
        val audioSource = if (live != null) {
            MediaRecorder.AudioSource.VOICE_COMMUNICATION
        } else {
            MediaRecorder.AudioSource.VOICE_RECOGNITION
        }
        val recorder = AudioRecord(audioSource,
            16000, mono, pcm, maxOf(6400, AudioRecord.getMinBufferSize(16000, mono, pcm)))
        source = recorder
        if (live != null) {
            runCatching {
                if (AcousticEchoCanceler.isAvailable()) {
                    aec = AcousticEchoCanceler.create(recorder.audioSessionId)?.apply {
                        enabled = true
                    }
                }
            }
            runCatching {
                if (NoiseSuppressor.isAvailable()) {
                    ns = NoiseSuppressor.create(recorder.audioSessionId)?.apply {
                        enabled = true
                    }
                }
            }
        }
        recorder.startRecording()
        check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
        kotlin.concurrent.thread(name = "ChittiVoicePCM", isDaemon = true) {
            val frame = ByteArray(640)
            try {
                while (!closed) {
                    val count = recorder.read(frame, 0, frame.size)
                    if (count <= 0 || closed) break
                    if (live != null) live.invoke(frame.copyOf(count)) else sink.write(frame, 0, count)
                }
            } catch (_: java.io.IOException) {
                // Remote recognizer closed its input or stopped consuming.
            } finally {
                if (!closed) onFailure()
                close()
            }
        }
    }

    @Synchronized override fun close() {
        if (closed) return
        closed = true
        runCatching { aec?.release() }
        aec = null
        runCatching { ns?.release() }
        ns = null
        runCatching { source?.stop() }
        source?.release()
        runCatching { sink.close() }
        runCatching { reader.close() }
    }
}
