package com.tbrnsb.daily_companion

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Access is granted by the user for one directory. No storage-wide permission. */
internal class BackupBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val context = activity.applicationContext
    private val channel = MethodChannel(messenger, BackupRunner.CHANNEL)
    private var pending: MethodChannel.Result? = null
    private var period = BackupPeriod.DAILY

    init {
        BackupRunner.attach(channel)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "awaitStorage" -> BackupRunner.awaitStorage(result)
                    "check" -> {
                        BackupRunner.resume(context)
                        result.success(null)
                    }
                    "status" -> result.success(BackupRunner.status(context))
                    "choose" -> {
                        check(pending == null)
                        period = BackupPeriod.valueOf(call.arguments as String)
                        pending = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(
                            BackupRunner.GRANT or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
                        )
                        activity.startActivityForResult(intent, PICK_FOLDER)
                    }
                    "frequency" -> {
                        BackupRunner.setFrequency(context, BackupPeriod.valueOf(call.arguments as String))
                        BackupRunner.check(context) { result.success(BackupRunner.status(context)) }
                    }
                    "save" -> BackupRunner.check(context, true) { result.success(BackupRunner.status(context)) }
                    "disable" -> {
                        BackupRunner.disable(context)
                        result.success(BackupRunner.status(context))
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                if (pending === result) pending = null
                result.error("backup", "Could not update the backup schedule.", null)
            }
        }
    }

    fun onResult(code: Int, response: Int, data: Intent?): Boolean {
        if (code != PICK_FOLDER) return false
        val result = pending ?: return true
        pending = null
        val folder = data?.data
        if (response != Activity.RESULT_OK || folder == null) {
            result.success(BackupRunner.status(context))
            return true
        }
        try {
            BackupRunner.choose(context, folder, period)
            BackupRunner.check(context, true) { result.success(BackupRunner.status(context)) }
        } catch (_: Exception) {
            result.error("folder", "Choose a writable folder that permits ongoing access.", null)
        }
        return true
    }

    fun close() {
        pending?.error("cancelled", "Folder selection closed.", null)
        pending = null
        BackupRunner.detach(channel)
    }

    private companion object {
        const val PICK_FOLDER = 28419
    }
}
