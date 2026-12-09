package com.wanospace.wanomaps_viewer

import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import java.util.Locale
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var ttsReady = false

    private fun say(text: String, lang: String) {
        val t = tts ?: return
        if (!ttsReady) return
        t.language = Locale.forLanguageTag(lang)
        t.speak(text, TextToSpeech.QUEUE_ADD, null, "wanomaps")
    }

    override fun onDestroy() {
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Spoken route guidance through the phone's own text-to-speech engine (works offline).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wanomaps/voice").setMethodCallHandler { call, result ->
            val text = call.argument<String>("text") ?: ""
            val lang = call.argument<String>("lang") ?: "en"
            if (tts == null) {
                tts = TextToSpeech(applicationContext) { status ->
                    ttsReady = status == TextToSpeech.SUCCESS
                    say(text, lang) // the first sentence waits for the engine to start
                }
            } else {
                say(text, lang)
            }
            result.success(null)
        }
        // Battery optimisation: some phones stop GPS with the screen locked even with the tracking
        // notification. Only the system dialog changes it, so the user decides.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wanomaps/power").setMethodCallHandler { call, result ->
            when (call.method) {
                "unrestricted" -> {
                    val pm = getSystemService(POWER_SERVICE) as PowerManager
                    result.success(pm.isIgnoringBatteryOptimizations(packageName))
                }
                "ask" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
                    } catch (e: Exception) {
                        startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
