package com.tbrnsb.daily_companion

import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.*
import org.junit.Test

class BackupRotationTest {
    private val files = mutableMapOf<String, ByteArray>()
    private var number = 0
    private var truncate = false
    private var rejectDelete = false
    private val folder = object : BackupFolder {
        override fun create(): String = (++number).toString()
        override fun read(id: String) = files[id]?.inputStream() ?: throw FileNotFoundException()
        override fun write(id: String) = object : ByteArrayOutputStream() {
            override fun close() {
                files[id] = toByteArray().let { if (truncate) it.copyOf(1) else it }
            }
        }
        override fun remove(id: String): Boolean = !rejectDelete && files.remove(id) != null
    }
    private var previous: VerifiedCopy? = null
    private fun save(body: String, commit: Boolean = true) =
        BackupRotation(folder).save({ body.byteInputStream() }, previous) {
            if (commit) previous = it
            commit
        }

    @Test fun rollingCopyKeepsOnlyLatestAfterReadback() {
        assertTrue(save("first"))
        assertTrue(save("second"))
        assertEquals(1, files.size)
        assertEquals("second", files.getValue(previous!!.id).decodeToString())
    }

    @Test fun truncatedOrEmptyOutputLeavesPreviousFile() {
        save("good")
        truncate = true
        assertThrows(IllegalStateException::class.java) { save("incomplete") }
        truncate = false
        assertThrows(IllegalStateException::class.java) { save("") }
        assertEquals("good", files.values.single().decodeToString())
    }

    @Test fun lostAccessAndFailedCommitKeepPreviousData() {
        save("good")
        assertThrows(IllegalStateException::class.java) { save("bad", false) }
        assertThrows(SecurityException::class.java) {
            BackupRotation(folder).save({ throw SecurityException() }, previous) { true }
        }
        assertEquals("good", files.values.single().decodeToString())
    }

    @Test fun preservesUserChangesAndReportsExtraFiles() {
        save("previous")
        files[previous!!.id] = "my changes".toByteArray()
        assertFalse(save("new"))
        assertEquals(2, files.size)
        assertEquals("my changes", files.getValue("1").decodeToString())
        rejectDelete = true
        assertFalse(save("latest"))
        assertEquals("latest", files.getValue(previous!!.id).decodeToString())
    }

    @Test fun missingOldCopyCanBeRecreated() {
        save("previous")
        files.clear()
        assertTrue(save("new"))
        assertEquals("new", files.values.single().decodeToString())
    }

    @Test fun localCalendarHandlesMonthEndsLeapYearsAndClockChanges() {
        fun time(date: String, zone: ZoneId) =
            LocalDateTime.parse(date).atZone(zone).toInstant().toEpochMilli()
        val np = ZoneId.of("Asia/Kathmandu")
        val ny = ZoneId.of("America/New_York")
        val cases = listOf(
            Triple(BackupPeriod.DAILY, "2026-03-07T15:15", "2026-03-08T15:15"),
            Triple(BackupPeriod.WEEKLY, "2026-12-30T13:05", "2027-01-06T13:05"),
            Triple(BackupPeriod.MONTHLY, "2028-01-31T02:00", "2028-02-29T02:00"),
            Triple(BackupPeriod.MONTHLY, "2027-01-31T23:00", "2027-02-28T23:00"),
        )
        for (zone in listOf(np, ny)) for ((period, from, to) in cases) {
            assertEquals(time(to, zone), period.next(time(from, zone), zone))
        }
    }
}
