package com.tbrnsb.daily_companion

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

private class AndroidFolder(private val context: Context, private val tree: Uri) : BackupFolder {
    private val resolver = context.contentResolver
    private val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
    override fun create(): String = checkNotNull(DocumentsContract.createDocument(
        resolver, parent, "application/json", "TBRN-Carry-${System.currentTimeMillis()}.json",
    )).toString()

    override fun read(id: String) = checkNotNull(resolver.openInputStream(Uri.parse(id)))
    override fun write(id: String) = checkNotNull(resolver.openOutputStream(Uri.parse(id), "w"))
    override fun remove(id: String) = DocumentsContract.deleteDocument(resolver, Uri.parse(id))
}

class BackupJob : JobService() {
    private var request: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        request = params
        // Always return from onStartJob before calling jobFinished.
        Handler(mainLooper).post {
            if (request === params) {
                BackupRunner.check(applicationContext) {
                    if (request === params) {
                        request = null
                        jobFinished(params, false)
                    }
                }
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        request = null
        return false // The next periodic check and foreground resume both catch up.
    }
}

/** One owner for all backup work in the app process. Reuse the UI's open
 * database whenever it exists. A cold job closes Hive before UI startup. */
internal object BackupRunner {
    const val CHANNEL = "com.tbrnsb.daily_companion/backup"
    const val GRANT = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    private const val JOB = 401802
    private val main = Handler(Looper.getMainLooper())
    private val writer = Executors.newSingleThreadExecutor()
    private var screen: MethodChannel? = null
    private var worker: FlutterEngine? = null
    private val awaiting = mutableListOf<MethodChannel.Result>()
    private var busy = false
    private var sequence = 0L
    private var ready = false
    private val lock = Any()

    private fun prefs(c: Context) = c.getSharedPreferences("backup_schedule", Context.MODE_PRIVATE)
    private fun frequency(p: SharedPreferences) =
        BackupPeriod.valueOf(p.getString("period", "DAILY") ?: "DAILY")

    fun attach(channel: MethodChannel) {
        screen = channel
        ready = false
    }

    fun detach(channel: MethodChannel) {
        if (screen === channel) {
            screen = null
            ready = false
        }
        channel.setMethodCallHandler(null)
    }

    fun awaitStorage(result: MethodChannel.Result) {
        if (worker == null) result.success(null) else awaiting.add(result)
    }

    fun status(c: Context): Map<String, Any?> {
        val p = prefs(c)
        val last = p.getLong("last", 0)
        val period = frequency(p)
        val tree = p.getString("tree", null)
        return mapOf(
            "enabled" to (tree != null), "frequency" to period.name,
            "last" to last, "next" to if (last > 0) period.next(last) else 0L,
            "folder" to tree?.let { DocumentsContract.getTreeDocumentId(Uri.parse(it)).substringAfterLast(':') },
            "failed" to p.getBoolean("failed", false), "busy" to busy,
            "extra" to p.getBoolean("extra", false),
        )
    }

    private fun schedule(c: Context) {
        val scheduler = c.getSystemService(JobScheduler::class.java)
        if (scheduler.getPendingJob(JOB) != null) return
        val job = JobInfo.Builder(JOB, ComponentName(c, BackupJob::class.java))
            .setPersisted(true).setPeriodic(6 * 60 * 60 * 1000L).build()
        check(scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS)
    }

    fun choose(c: Context, uri: Uri, period: BackupPeriod) {
        check(!busy)
        val p = prefs(c)
        val old = p.getString("tree", null)
        val tree = uri.toString()
        require(DocumentsContract.isTreeUri(uri))
        c.contentResolver.takePersistableUriPermission(uri, GRANT)
        try {
            schedule(c)
            val edit = p.edit()
            if (old != tree) edit.clear()
            check(edit.putString("tree", tree).putString("period", period.name)
                .putLong("generation", p.getLong("generation", 0) + 1).commit())
        } catch (e: Exception) {
            if (old != tree) runCatching { c.contentResolver.releasePersistableUriPermission(uri, GRANT) }
            throw e
        }
        if (old != null && old != tree) release(c, old)
    }

    fun setFrequency(c: Context, period: BackupPeriod) {
        val p = prefs(c)
        check(p.contains("tree"))
        schedule(c)
        check(p.edit().putString("period", period.name).commit())
    }

    private fun release(c: Context, tree: String) {
        runCatching { c.contentResolver.releasePersistableUriPermission(Uri.parse(tree), GRANT) }
    }

    fun disable(c: Context) {
        val p = prefs(c)
        val old = p.getString("tree", null) ?: return
        synchronized(lock) {
            check(p.edit().clear().putLong("generation", p.getLong("generation", 0) + 1).commit())
        }
        c.getSystemService(JobScheduler::class.java).cancel(JOB)
        release(c, old)
    }

    fun resume(c: Context) {
        ready = true
        if (prefs(c).contains("tree")) {
            runCatching { schedule(c) }.onFailure { prefs(c).edit().putBoolean("failed", true).apply() }
            check(c) {}
        }
    }

    fun check(c: Context, force: Boolean = false, done: () -> Unit) {
        val p = prefs(c)
        val tree = p.getString("tree", null) ?: return done()
        val last = p.getLong("last", 0)
        if (busy || (!force && last > 0 && System.currentTimeMillis() < frequency(p).next(last))) return done()
        val foreground = screen
        if (foreground != null && !ready) return done()
        busy = true
        val session = ++sequence
        val generation = p.getLong("generation", 0)
        val prior = p.getString("document", null)?.let { VerifiedCopy(it, p.getString("digest", "") ?: "") }

        fun finish(ok: Boolean, extra: Boolean = false) {
            if (generation == p.getLong("generation", 0)) {
                p.edit().putBoolean("failed", !ok).putBoolean("extra", extra).apply()
            }
            busy = false
            done()
        }

        var received = false
        fun publish(path: String?) {
            if (received || sequence != session) return
            received = true
            worker?.destroy()
            worker = null
            awaiting.forEach { it.success(null) }
            awaiting.clear()
            if (path == null) return finish(false)
            writer.execute {
                val file = File(path)
                val saved = runCatching {
                    check(file.parentFile?.canonicalFile == c.cacheDir.canonicalFile)
                    check(file.name == "companion-auto-stage.json")
                    try {
                        check(generation == p.getLong("generation", 0))
                        BackupRotation(AndroidFolder(c, Uri.parse(tree))).save(file::inputStream, prior) { copy ->
                            synchronized(lock) {
                                generation == p.getLong("generation", 0) &&
                                    p.edit().putString("document", copy.id).putString("digest", copy.hash)
                                        .putLong("last", System.currentTimeMillis()).putBoolean("failed", false).commit()
                            }
                        }
                    } finally {
                        file.delete()
                    }
                }
                main.post { finish(saved.isSuccess, saved.getOrNull() == false) }
            }
        }

        // An activity may disappear during export. Never leave the process
        // waiting forever for a platform reply from a dead engine.
        main.postDelayed({ if (!received) publish(null) }, 120_000)
        try {
            if (foreground != null) {
                foreground.invokeMethod("snapshot", null, object : MethodChannel.Result {
                    override fun success(result: Any?) = publish(result as? String)
                    override fun error(code: String, message: String?, details: Any?) = publish(null)
                    override fun notImplemented() = publish(null)
                })
            } else {
                val engine = FlutterEngine(c)
                worker = engine
                MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
                    if (call.method == "snapshotReady") {
                        result.success(null)
                        main.post { publish(call.arguments as? String) }
                    } else result.notImplemented()
                }
                val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
                engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(bundle, "backupJob"))
            }
        } catch (_: Exception) {
            publish(null)
        }
    }
}
