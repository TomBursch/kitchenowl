package com.tombursch.kitchenowl

import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private var alertPlayer: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Flutter has no alert sound on Android, so finished recipe timers ring here
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.tombursch.kitchenowl/timer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startAlert" -> {
                        startAlert()
                        result.success(null)
                    }
                    "stopAlert" -> {
                        stopAlert()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Loops the alarm sound of the device at its alarm volume, like the clock app
    private fun startAlert() {
        if (alertPlayer != null) return
        val uri = listOf(
            RingtoneManager.TYPE_ALARM,
            RingtoneManager.TYPE_NOTIFICATION,
            RingtoneManager.TYPE_RINGTONE,
        ).firstNotNullOfOrNull { RingtoneManager.getDefaultUri(it) } ?: return
        val player = MediaPlayer()
        try {
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            player.setDataSource(applicationContext, uri)
            player.isLooping = true
            player.prepare()
            player.start()
            alertPlayer = player
        } catch (e: Exception) {
            // A sound that cannot be played is not worth failing for
            player.release()
        }
    }

    private fun stopAlert() {
        alertPlayer?.let {
            try {
                it.stop()
            } catch (e: IllegalStateException) {
                // Already stopped
            }
            it.release()
        }
        alertPlayer = null
    }

    override fun onDestroy() {
        stopAlert()
        super.onDestroy()
    }
}
