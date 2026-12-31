package com.tbrnsb.daily_companion

import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest
import java.time.Instant
import java.time.ZoneId

internal enum class BackupPeriod {
    DAILY, WEEKLY, MONTHLY;

    fun next(last: Long, zone: ZoneId = ZoneId.systemDefault()): Long {
        val date = Instant.ofEpochMilli(last).atZone(zone)
        return when (this) {
            DAILY -> date.plusDays(1)
            WEEKLY -> date.plusWeeks(1)
            MONTHLY -> date.plusMonths(1)
        }.toInstant().toEpochMilli()
    }
}

internal interface BackupFolder {
    fun create(): String
    fun read(id: String): InputStream
    fun write(id: String): OutputStream
    fun remove(id: String): Boolean
}

internal data class VerifiedCopy(val id: String, val hash: String)

/** Never open the user's last good file for writing. A storage provider can
 * fail after truncation, or report success while returning incomplete data.
 * Retire the previous document only after readback AND durable bookkeeping. */
internal class BackupRotation(private val folder: BackupFolder) {
    private fun digest(stream: InputStream, out: OutputStream? = null): String {
        val sha = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(65536)
        var size = 0L
        stream.use {
            while (true) {
                val n = it.read(buffer)
                if (n < 0) break
                sha.update(buffer, 0, n)
                out?.write(buffer, 0, n)
                size += n
            }
        }
        check(size > 0)
        return sha.digest().joinToString("") { "%02x".format(it) }
    }

    /** A false result means the new file is safe and an older copy may remain. */
    fun save(source: () -> InputStream, previous: VerifiedCopy?, commit: (VerifiedCopy) -> Boolean): Boolean {
        val id = folder.create()
        check(id != previous?.id)
        try {
            val hash = folder.write(id).use { digest(source(), it) }
            check(digest(folder.read(id)) == hash)
            check(commit(VerifiedCopy(id, hash)))
        } catch (error: Exception) {
            runCatching { folder.remove(id) }
            throw error
        }
        if (previous == null) return true
        return try {
            // Leave manually edited files alone, even with the original name.
            digest(folder.read(previous.id)) == previous.hash && folder.remove(previous.id)
        } catch (_: java.io.FileNotFoundException) {
            true
        } catch (_: Exception) {
            false
        }
    }
}
