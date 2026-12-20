package com.example.courier_app

import android.content.Intent
import android.net.Uri
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        // Keep storage operations serialized across activity recreation.
        private val storageQueue = Executors.newSingleThreadExecutor()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.kerbwise.courier/device")
            .setMethodCallHandler { call, result ->
                if ((call.method == "write" || call.method == "dial") && call.arguments !is String) {
                    val message = if (call.method == "write") "Invalid storage data." else "Invalid phone number."
                    result.error("device_error", message, null)
                    return@setMethodCallHandler
                }
                if (call.method == "read" || call.method == "write") {
                    storageQueue.execute {
                        try {
                            val file = AtomicFile(File(filesDir, "courier.json"))
                            val value = if (call.method == "read") {
                                try {
                                    file.openRead().bufferedReader().use { it.readText() }
                                } catch (_: FileNotFoundException) { null }
                            } else {
                                val stream = file.startWrite()
                                try {
                                    stream.write((call.arguments as String).toByteArray(Charsets.UTF_8))
                                    file.finishWrite(stream)
                                } catch (e: Exception) {
                                    file.failWrite(stream)
                                    throw e
                                }
                                null
                            }
                            runOnUiThread { result.success(value) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("device_error", "Device storage unavailable.", null) }
                        }
                    }
                    return@setMethodCallHandler
                }
                try {
                    when (call.method) {
                        "dial" -> {
                            startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", call.arguments as String, null)))
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("device_error", "Could not open the phone app.", null)
                }
            }
    }
}
