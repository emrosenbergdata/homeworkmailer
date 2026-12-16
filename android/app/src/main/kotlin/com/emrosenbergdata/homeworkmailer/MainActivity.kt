package com.emrosenbergdata.homeworkmailer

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
    }
}
