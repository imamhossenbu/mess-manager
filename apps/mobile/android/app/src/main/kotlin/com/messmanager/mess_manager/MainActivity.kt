package com.messmanager.mess_manager

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createPushChannels()
    }

    // send-push names one of these; users can tune each in Android's app settings.
    private fun createPushChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(NotificationManager::class.java) ?: return
        nm.createNotificationChannel(
            NotificationChannel("chat", "Chat message", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "মেসের group chat-এর নতুন message"
            }
        )
        nm.createNotificationChannel(
            NotificationChannel("general", "মেসের খবর", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "বাজার, notice, deposit, duty, poll, mention"
            }
        )
    }
}
