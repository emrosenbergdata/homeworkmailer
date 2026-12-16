package com.emrosenbergdata.homeworkmailer

import android.net.DnsResolver
import android.os.Build
import android.os.StatFs
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Free and total space on the storage the app's files live on.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "homeworkmailer/storage")
            .setMethodCallHandler { call, result ->
                if (call.method == "space") {
                    try {
                        val stat = StatFs(filesDir.absolutePath)
                        result.success(mapOf("free" to stat.availableBytes, "total" to stat.totalBytes))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        // Mail-server (MX) lookup for an email domain, using the phone's own
        // DNS. Returns the raw DNS answer, or null if it can't be done.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "homeworkmailer/dns")
            .setMethodCallHandler { call, result ->
                val domain = call.argument<String>("domain")
                if (call.method != "mx" || domain == null) {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                    result.success(null)
                } else {
                    try {
                        DnsResolver.getInstance().rawQuery(
                            null, domain, DnsResolver.CLASS_IN, 15 /* MX */,
                            DnsResolver.FLAG_EMPTY, mainExecutor, null,
                            object : DnsResolver.Callback<ByteArray> {
                                override fun onAnswer(answer: ByteArray, rcode: Int) {
                                    result.success(answer)
                                }

                                override fun onError(error: DnsResolver.DnsException) {
                                    result.success(null)
                                }
                            },
                        )
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
            }
    }
}
