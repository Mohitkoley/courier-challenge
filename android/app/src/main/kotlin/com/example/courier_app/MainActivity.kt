package com.example.courier_app

import android.content.Intent
import android.net.Uri
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileNotFoundException

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.kerbwise.courier/device")
            .setMethodCallHandler { call, result ->
                try {
                    val file = AtomicFile(File(filesDir, "courier.json"))
                    when (call.method) {
                        "read" -> {
                            val value = try {
                                file.openRead().bufferedReader().use { it.readText() }
                            } catch (_: FileNotFoundException) { null }
                            result.success(value)
                        }
                        "write" -> {
                            val stream = file.startWrite()
                            try {
                                stream.write((call.arguments as String).toByteArray(Charsets.UTF_8))
                                file.finishWrite(stream)
                            } catch (e: Exception) {
                                file.failWrite(stream)
                                throw e
                            }
                            result.success(null)
                        }
                        "dial" -> {
                            startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", call.arguments as String, null)))
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("device_error", e.message, null)
                }
            }
    }
}
