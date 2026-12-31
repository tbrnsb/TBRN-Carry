package com.tbrnsb.daily_companion

import android.content.Context
import android.graphics.ImageDecoder
import android.graphics.Rect
import android.net.Uri
import android.os.Build
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File

internal object ReceiptTextRecognition {
    private const val CHANNEL = "com.tbrnsb.daily_companion/receipt"
    private const val MAX_IMAGE_EDGE = 2560

    fun attach(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL, StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                if (call.method == "readLines") {
                    readLines(context, call.arguments as? String, result)
                } else {
                    result.notImplemented()
                }
            }
    }

    fun detach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(null)
    }

    private fun readLines(context: Context, path: String?, result: MethodChannel.Result) {
        val imageFile = runCatching {
            val cache = context.cacheDir.canonicalFile
            path?.let { File(it).canonicalFile }?.takeIf {
                it.path.startsWith(cache.path + File.separator) && it.isFile
            }
        }.getOrNull()
        if (imageFile == null) {
            result.error("receipt_image", "The receipt image could not be opened.", null)
            return
        }

        val image = try {
            readImage(context, imageFile)
        } catch (_: Exception) {
            imageFile.delete()
            result.error("receipt_image", "The receipt image could not be opened.", null)
            return
        }
        val recognizer = try {
            TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        } catch (_: Exception) {
            imageFile.delete()
            result.error("receipt_unavailable", "Receipt scanning is unavailable.", null)
            return
        }

        try {
            recognizer.process(image).addOnCompleteListener { task ->
                recognizer.close()
                imageFile.delete()
                if (task.isSuccessful) {
                    result.success(readingOrder(task.result))
                } else {
                    result.error("receipt_scan", "The receipt could not be read.", null)
                }
            }
        } catch (_: Exception) {
            recognizer.close()
            imageFile.delete()
            result.error("receipt_scan", "The receipt could not be read.", null)
        }
    }

    private fun readImage(context: Context, file: File): InputImage {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            return InputImage.fromFilePath(context, Uri.fromFile(file))
        }
        // ImageDecoder applies EXIF rotation as it decodes and limits the
        // size in memory before ML Kit sees a high-resolution photo.
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val (width, height) = info.size.run { width to height }
            val longest = maxOf(width, height)
            if (longest > MAX_IMAGE_EDGE) {
                val scale = MAX_IMAGE_EDGE.toDouble() / longest
                decoder.setTargetSize(
                    (width * scale).toInt().coerceAtLeast(1),
                    (height * scale).toInt().coerceAtLeast(1),
                )
            }
        }
        return InputImage.fromBitmap(bitmap, 0)
    }

    private data class PositionedLine(val text: String, val bounds: Rect)

    private fun readingOrder(recognized: Text): List<String> {
        val lines = recognized.textBlocks.flatMap { block ->
            block.lines.mapNotNull { line ->
                line.boundingBox?.let { PositionedLine(line.text, it) }
            }
        }.sortedBy { it.bounds.centerY() }
        if (lines.isEmpty()) return recognized.text.lines()

        // ML Kit can put the label and right-aligned price in separate blocks.
        // Join text on the same printed row before looking for a total.
        val rows = mutableListOf<MutableList<PositionedLine>>()
        for (line in lines) {
            val row = rows.lastOrNull()
            val previous = row?.firstOrNull()?.bounds
            if (row != null && previous != null && sameRow(line.bounds, previous)) {
                row.add(line)
            } else {
                rows.add(mutableListOf(line))
            }
        }
        return rows.map { row ->
            row.sortedBy { it.bounds.left }.joinToString(" ") { it.text }
        }
    }

    private fun sameRow(a: Rect, b: Rect): Boolean {
        val overlap = minOf(a.bottom, b.bottom) - maxOf(a.top, b.top)
        return overlap > minOf(a.height(), b.height()) / 2 &&
            (a.right <= b.left || b.right <= a.left)
    }
}
