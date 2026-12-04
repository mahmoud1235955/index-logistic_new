package com.example.index_logistic

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: Pair<ByteArray, MethodChannel.Result>? = null
    private val exportRequest = 17061

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "index_logistics/private_pdf")
            .setMethodCallHandler { call, result ->
                if (call.method != "save" && call.method != "saveReceipt") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val receipt = call.method == "saveReceipt"
                val bytes = call.arguments as? ByteArray
                if (bytes == null || bytes.size !in 10..2097152 || pending != null) {
                    result.error("EXPORT_UNAVAILABLE", null, null)
                    return@setMethodCallHandler
                }
                pending = Pair(bytes, result)
                try {
                    startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = if (receipt) "text/csv" else "application/pdf"
                        putExtra(Intent.EXTRA_TITLE, if (receipt) "index-payment-receipt.csv" else "claim-evidence.pdf")
                    }, exportRequest)
                } catch (_: Exception) {
                    pending = null
                    bytes.fill(0)
                    result.error("EXPORT_UNAVAILABLE", null, null)
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != exportRequest) return
        val (bytes, result) = pending ?: return
        pending = null
        val destination = data?.data
        if (resultCode != Activity.RESULT_OK || destination == null) {
            bytes.fill(0)
            result.success(false)
            return
        }
        Thread {
            try {
                val stream = contentResolver.openOutputStream(destination)
                    ?: throw IllegalStateException()
                stream.use { it.write(bytes) }
                runOnUiThread { result.success(true) }
            } catch (_: Exception) {
                runOnUiThread { result.error("EXPORT_UNAVAILABLE", null, null) }
            } finally {
                bytes.fill(0)
            }
        }.start()
    }

    override fun onDestroy() {
        pending?.let { (bytes, result) ->
            bytes.fill(0)
            result.success(false)
        }
        pending = null
        super.onDestroy()
    }
}
