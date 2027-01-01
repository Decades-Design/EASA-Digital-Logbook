package com.decadesdesign.logbook

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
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
        answerFeedback(flutterEngine)
    }

    /** For lib/ui/feedback/phone.dart. */
    private fun answerFeedback(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logbook/feedback")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openEmail" ->
                        result.success(openEmail(Uri.parse(call.arguments as String)))
                    "device" ->
                        result.success(
                            mapOf(
                                "Device" to "${Build.MANUFACTURER} ${Build.MODEL}",
                                "Android" to "${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
                            ),
                        )
                    else -> result.notImplemented()
                }
            }
    }

    /** Only email apps answer SENDTO. False if there is none. */
    private fun openEmail(email: Uri): Boolean =
        try {
            startActivity(Intent(Intent.ACTION_SENDTO, email))
            true
        } catch (_: ActivityNotFoundException) {
            false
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
