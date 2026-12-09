package com.example.pesa_tracker

import android.Manifest
import android.content.pm.PackageManager
import android.provider.Telephony
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pesa/sms")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") {
                    result.notImplemented()
                } else if (checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED) {
                    read(result)
                } else if (pending != null) {
                    result.success(emptyList<Any>())
                } else {
                    pending = result
                    requestPermissions(arrayOf(Manifest.permission.READ_SMS), 1)
                }
            }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        val result = pending ?: return
        pending = null
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) read(result)
        else result.error("denied", "SMS permission not granted", null)
    }

    // Only messages from the MPESA sender are ever read.
    private fun read(result: MethodChannel.Result) {
        val messages = mutableListOf<Map<String, Any>>()
        contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms.BODY, Telephony.Sms.DATE),
            "${Telephony.Sms.ADDRESS} = ?",
            arrayOf("MPESA"),
            null
        )?.use { c ->
            while (c.moveToNext()) {
                messages.add(mapOf("body" to (c.getString(0) ?: ""), "date" to c.getLong(1)))
            }
        }
        result.success(messages)
    }
}
