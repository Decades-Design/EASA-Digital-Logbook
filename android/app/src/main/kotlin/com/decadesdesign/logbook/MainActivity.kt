package com.decadesdesign.logbook

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import com.google.android.gms.auth.blockstore.Blockstore
import com.google.android.gms.auth.blockstore.DeleteBytesRequest
import com.google.android.gms.auth.blockstore.RetrieveBytesRequest
import com.google.android.gms.auth.blockstore.StoreBytesData
import com.google.android.gms.tasks.Task
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        answerKeyBackup(flutterEngine)
        answerEmail(flutterEngine)
    }

    /** For lib/ui/settings/open_email.dart. SENDTO is only answered by email apps. */
    private fun answerEmail(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logbook/email")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    startActivity(Intent(Intent.ACTION_SENDTO, Uri.parse(call.arguments as String)))
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                }
            }
    }

    /** For GoogleKeyBackup in lib/data/sync/online/key_backup.dart. */
    private fun answerKeyBackup(flutterEngine: FlutterEngine) {
        val store = Blockstore.getClient(this)
        val name = "syncing key"
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logbook/key_backup")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Without a screen lock Google could read what it backs up.
                    "isSafe" -> store.isEndToEndEncryptionAvailable.answer(result) { it }
                    "read" ->
                        store
                            .retrieveBytes(
                                RetrieveBytesRequest.Builder().setKeys(listOf(name)).build(),
                            ).answer(result) { it.blockstoreDataMap[name]?.bytes }
                    "write" ->
                        store
                            .storeBytes(
                                StoreBytesData
                                    .Builder()
                                    .setKey(name)
                                    .setBytes(call.arguments as ByteArray)
                                    .setShouldBackupToCloud(true)
                                    .build(),
                            ).answer(result) { null }
                    "delete" ->
                        store
                            .deleteBytes(
                                DeleteBytesRequest.Builder().setKeys(listOf(name)).build(),
                            ).answer(result) { null }
                    else -> result.notImplemented()
                }
            }
    }

    /** Also fails on a phone without Google's services. The app does without then. */
    private fun <T> Task<T>.answer(
        result: MethodChannel.Result,
        value: (T) -> Any?,
    ) {
        addOnSuccessListener { result.success(value(it)) }
        addOnFailureListener { result.error("key_backup", it.message, null) }
    }
}
