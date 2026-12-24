package com.saddam.sbd

import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth (অ্যাপ লকের ফিঙ্গারপ্রিন্ট)-এর জন্য FragmentActivity দরকার।
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var pendingLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingLink = intent?.data?.toString()
        // "SBD শেয়ার করুন": Android শেয়ার শিটে লেখা পাঠানো।
        // আইডি লিংক (sbd://user/...) Dart-এ পাঠানো।
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sbd/share")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "shareText" -> {
                    val text = call.argument<String>("text") ?: ""
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, text)
                    }
                    startActivity(Intent.createChooser(intent, "SBD শেয়ার করুন"))
                    result.success(true)
                }
                "getDeviceName" -> result.success(
                    listOf(Build.MANUFACTURER, Build.MODEL)
                        .filter { it.isNotBlank() }
                        .joinToString(" ")
                )
                "getPendingLink" -> {
                    result.success(pendingLink)
                    pendingLink = null
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = intent.data?.toString()
        if (link != null) {
            pendingLink = link
            channel?.invokeMethod("onLink", link)
        }
    }
}
