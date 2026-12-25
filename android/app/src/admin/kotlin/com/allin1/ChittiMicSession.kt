package com.allin1

import android.app.*
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat

class ChittiMicSession : Service() {
    private var epoch = -1
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "STOP") {
            stopSelf()
            return START_NOT_STICKY
        }
        epoch = intent?.getIntExtra("epoch", -1) ?: -1
        val channel = "chitti_voice_session"
        val projection = intent?.getBooleanExtra("projection", false) == true
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(channel, "Chitti voice", NotificationManager.IMPORTANCE_LOW))
        }
        val stop = PendingIntent.getService(this, 0,
            Intent(this, ChittiMicSession::class.java).setAction("STOP"),
            PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(this, channel)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("Chitti voice session")
            .setContentText(if (projection) "Sharing audio and screen with Gemini" else "Microphone active across apps")
            .setOngoing(true).addAction(0, "Stop", stop).build()
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                val mic = if (Build.VERSION.SDK_INT >= 30) android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE else 0
                val video = if (projection) android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION else 0
                startForeground(4821, notification, mic or video)
            } else startForeground(4821, notification)
            if (projection) sendBroadcast(Intent("com.allin1.admin.MIC_ENDED").setPackage(packageName)
                .putExtra("epoch", epoch).putExtra("ready", true))
        }
        catch (e: RuntimeException) { stopSelf() }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        sendBroadcast(Intent("com.allin1.admin.MIC_ENDED").setPackage(packageName).putExtra("epoch", epoch))
        super.onDestroy()
    }
}
