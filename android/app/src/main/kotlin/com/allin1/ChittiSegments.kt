package com.allin1

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel

internal class ChittiSegments(private val context: Context, private val channel: MethodChannel) {
    private var current: SpeechRecognizer? = null
    private var audio: ChittiAudioPipe? = null

    fun close() {
        val old = current
        current = null
        audio?.close()
        audio = null
        old?.destroy()
    }

    fun start(epoch: Int): Boolean {
        close()
        if (Build.VERSION.SDK_INT < 33 || !SpeechRecognizer.isRecognitionAvailable(context)) return false
        try {
            val engine = SpeechRecognizer.createSpeechRecognizer(context)
            current = engine
            engine.setRecognitionListener(object : RecognitionListener {
                private var segmented = false
                private fun emit(kind: String, data: Bundle? = null) {
                    if (current !== engine) return
                    val text = data?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                    channel.invokeMethod(kind, mapOf("epoch" to epoch, "text" to text))
                }
                private fun finish(kind: String) {
                    if (current !== engine) return
                    emit(kind)
                    close()
                }
                override fun onPartialResults(data: Bundle?) = emit("partial", data)
                override fun onSegmentResults(data: Bundle) {
                    segmented = true
                    emit("segment", data)
                }
                override fun onResults(data: Bundle?) {
                    if (!segmented) emit("segment", data)
                    finish("fallback")
                }
                override fun onEndOfSegmentedSession() = finish("restart")
                override fun onError(error: Int) = finish("fallback")
                override fun onReadyForSpeech(params: Bundle?) = emit("ready")
                override fun onBeginningOfSpeech() = Unit
                override fun onEndOfSpeech() = Unit
                override fun onRmsChanged(rmsdB: Float) = Unit
                override fun onBufferReceived(buffer: ByteArray?) = Unit
                override fun onEvent(eventType: Int, params: Bundle?) = Unit
            })
            val request = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ta-IN")
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION,
                    RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 750)
            }
            val pipe = ChittiAudioPipe {
                context.mainExecutor.execute {
                    if (current === engine) {
                        close()
                        channel.invokeMethod("fallback", mapOf("epoch" to epoch))
                    }
                }
            }
            audio = pipe
            pipe.start()
            request.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, pipe.reader)
            request.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
            request.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, 16000)
            request.putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING,
                android.media.AudioFormat.ENCODING_PCM_16BIT)
            request.putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
            engine.startListening(request)
            return true
        } catch (_: Exception) {
            close()
            return false
        }
    }
}
