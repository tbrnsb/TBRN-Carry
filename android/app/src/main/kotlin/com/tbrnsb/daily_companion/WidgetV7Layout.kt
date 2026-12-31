package com.tbrnsb.daily_companion

import android.app.PendingIntent
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.os.Build
import android.util.TypedValue
import android.view.Gravity
import android.widget.RemoteViews
import kotlin.math.roundToInt

internal data class WidgetBox(val x: Float, val y: Float, val width: Float, val height: Float)
internal enum class WidgetAlign { START, CENTER, END }
internal enum class WidgetPack { START, CENTER, BETWEEN, EVENLY }

/** Lays out native text and touch targets against the dimensions supplied by the host. */
internal class WidgetV7Layout(
    private val context: Context,
    private val width: Float,
    private val height: Float,
) {
    private val density = context.resources.displayMetrics.density
    private val font = if (Build.VERSION.SDK_INT >= 26) {
        context.resources.getFont(R.font.widget_bricolage)
    } else Typeface.DEFAULT
    private val typefaces = mutableMapOf<Int, Typeface>()
    private val views = RemoteViews(context.packageName, R.layout.tbrn_widget_v7)

    fun dp(value: Float): Int = (value * density).roundToInt()
    private fun face(weight: Int): Typeface = typefaces.getOrPut(weight) {
        if (Build.VERSION.SDK_INT >= 28) Typeface.create(font, weight, false) else font
    }

    fun textWidth(value: String, size: Float, weight: Int): Float =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = face(weight)
            textSize = size
            if (Build.VERSION.SDK_INT >= 26) setFontVariationSettings("'wght' $weight")
            fontFeatureSettings = "tnum"
        }.measureText(value)

    fun textHeight(size: Float, weight: Int): Float =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = face(weight)
            textSize = size
            if (Build.VERSION.SDK_INT >= 26) setFontVariationSettings("'wght' $weight")
        }.fontMetrics.run { maxOf(size * 1.18f, descent - ascent + 1) }

    abstract class Node(
        val width: Float = 0f,
        val height: Float = 0f,
        var grows: Boolean = false,
    ) {
        open fun heightFor(availableWidth: Float): Float = height
        abstract fun place(box: WidgetBox)
    }

    fun text(
        value: String,
        size: Float,
        colour: Int,
        weight: Int = 400,
        align: WidgetAlign = WidgetAlign.START,
        action: PendingIntent? = null,
        description: String? = null,
        height: Float = textHeight(size, weight),
        width: Float = textWidth(value, size, weight) + 2,
    ) = object : Node(width, height) {
        override fun place(box: WidgetBox) {
            val layout = when (weight) {
                570 -> R.layout.tbrn_widget_v7_medium
                600 -> R.layout.tbrn_widget_v7_strong
                700 -> R.layout.tbrn_widget_v7_bold
                else -> R.layout.tbrn_widget_v7_label
            }
            val remote = RemoteViews(context.packageName, layout)
            remote.setTextViewText(R.id.widget_v7_leaf, value)
            remote.setTextViewTextSize(R.id.widget_v7_leaf, TypedValue.COMPLEX_UNIT_PX, size * density)
            remote.setTextColor(R.id.widget_v7_leaf, colour)
            val horizontal = when (align) {
                WidgetAlign.START -> Gravity.START
                WidgetAlign.CENTER -> Gravity.CENTER_HORIZONTAL
                WidgetAlign.END -> Gravity.END
            }
            remote.setInt(R.id.widget_v7_leaf, "setGravity", horizontal or Gravity.CENTER_VERTICAL)
            add(remote, box, action, description)
        }
    }

    fun wrappedText(value: String, size: Float, colour: Int, weight: Int, limit: Int,
                    align: WidgetAlign = WidgetAlign.START): Node = object : Node() {
        private fun lines(width: Float): List<String> {
            val words = value.split(' ')
            val result = mutableListOf<String>()
            var line = ""
            for ((index, word) in words.withIndex()) {
                val candidate = if (line.isEmpty()) word else "$line $word"
                if (line.isNotEmpty() && textWidth(candidate, size, weight) + 2 > width) {
                    result.add(line)
                    if (result.size == limit - 1) {
                        line = words.drop(index).joinToString(" ")
                        break
                    }
                    line = word
                } else {
                    line = candidate
                }
            }
            result.add(line)
            return result
        }

        override fun heightFor(availableWidth: Float): Float =
            lines(availableWidth).size * textHeight(size, weight)

        override fun place(box: WidgetBox) {
            column(lines(box.width).map { text(it, size, colour, weight, align) }, 0f).place(box)
        }
    }

    fun drawing(
        width: Float = 0f,
        height: Float = 0f,
        description: String? = null,
        action: PendingIntent? = null,
        draw: (Canvas, Float, Float) -> Unit,
    ) = object : Node(width, height) {
        override fun place(box: WidgetBox) {
            val w = dp(box.width)
            val h = dp(box.height)
            if (w < 1 || h < 1) return
            val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.scale(density, density)
            draw(canvas, w / density, h / density)
            val remote = RemoteViews(context.packageName, R.layout.tbrn_widget_v7_image)
            remote.setImageViewBitmap(R.id.widget_v7_leaf, bitmap)
            add(remote, box, action, description)
        }
    }

    private fun add(remote: RemoteViews, box: WidgetBox, action: PendingIntent?, description: String?) {
        remote.setViewPadding(
            R.id.widget_v7_slot,
            dp(box.x), dp(box.y), dp(width - box.x - box.width), dp(height - box.y - box.height),
        )
        if (action != null) remote.setOnClickPendingIntent(R.id.widget_v7_leaf, action)
        if (description != null) remote.setContentDescription(R.id.widget_v7_leaf, description)
        views.addView(R.id.widget_v7_root, remote)
    }

    fun column(
        items: List<Node>,
        gap: Float,
        pack: WidgetPack = WidgetPack.START,
        align: WidgetAlign = WidgetAlign.START,
    ) = object : Node(items.maxOfOrNull { it.width } ?: 0f) {
        override fun heightFor(availableWidth: Float): Float =
            items.sumOf { it.heightFor(availableWidth).toDouble() }.toFloat() +
                gap * (items.size - 1).coerceAtLeast(0)

        override fun place(box: WidgetBox) {
            val heights = items.map { it.heightFor(box.width) }
            val gaps = gap * (items.size - 1).coerceAtLeast(0)
            val room = (box.height - heights.sum() - gaps).coerceAtLeast(0f)
            val grow = items.count { it.grows }
            val extra = if (grow > 0) 0f else when (pack) {
                WidgetPack.BETWEEN -> room / (items.size - 1).coerceAtLeast(1)
                WidgetPack.EVENLY -> room / (items.size + 1)
                else -> 0f
            }
            var y = box.y + when {
                grow > 0 -> 0f
                pack == WidgetPack.CENTER -> room / 2
                pack == WidgetPack.EVENLY -> extra
                else -> 0f
            }
            for ((index, node) in items.withIndex()) {
                val nodeHeight = heights[index] + if (node.grows) room / grow else 0f
                val nodeWidth = if (align == WidgetAlign.CENTER && node is FixedWidth) {
                    minOf(node.width, box.width)
                } else box.width
                node.place(WidgetBox(box.x + (box.width - nodeWidth) / 2, y, nodeWidth, nodeHeight))
                y += nodeHeight + gap + extra
            }
        }
    }

    fun row(items: List<Node>, gap: Float, stretch: Boolean = false) =
        object : Node(items.sumOf { it.width.toDouble() }.toFloat() + gap * (items.size - 1)) {
            fun widths(available: Float): List<Float> {
                val grow = items.count { it.grows }
                val fixed = items.filterNot { it.grows }.sumOf { it.width.toDouble() }.toFloat()
                val remaining = (available - fixed - gap * (items.size - 1)).coerceAtLeast(0f)
                return items.map { if (it.grows) remaining / grow else minOf(it.width, available) }
            }
            override fun heightFor(availableWidth: Float): Float =
                items.zip(widths(availableWidth)).maxOfOrNull { (item, w) -> item.heightFor(w) } ?: 0f

            override fun place(box: WidgetBox) {
                var x = box.x
                for ((item, w) in items.zip(widths(box.width))) {
                    val h = if (stretch) box.height else minOf(box.height, item.heightFor(w))
                    item.place(WidgetBox(x, box.y + (box.height - h) / 2, w, h))
                    x += w + gap
                }
            }
        }

    private class FixedWidth(private val child: Node, width: Float) : Node(width, child.height) {
        override fun heightFor(availableWidth: Float): Float = child.heightFor(availableWidth)
        override fun place(box: WidgetBox) {
            val w = minOf(width, box.width)
            child.place(box.copy(x = box.x + (box.width - w) / 2, width = w))
        }
    }

    fun fixedWidth(node: Node, width: Float) = FixedWidth(node, width) as Node
    fun fill(node: Node): Node = node.apply { grows = true }

    fun withRule(node: Node, colour: Int, gap: Float): Node = object : Node(node.width) {
        override fun heightFor(availableWidth: Float): Float = gap + node.heightFor(availableWidth)
        override fun place(box: WidgetBox) {
            drawing { canvas, w, _ ->
                canvas.drawRect(0f, 0f, w, 1f, Paint().apply { color = colour })
            }.place(box.copy(height = 1f))
            node.place(box.copy(y = box.y + gap, height = box.height - gap))
        }
    }

    fun card(content: Node, pad: Float, radius: Float, surface: Int, action: PendingIntent?, art: String? = null, pigment: Int = 0): RemoteViews {
        views.removeAllViews(R.id.widget_v7_root)
        val inner = WidgetBox(pad, pad, width - pad * 2, height - pad * 2)
        if (surface != Color.TRANSPARENT) drawing { canvas, w, h ->
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = surface }
            canvas.drawRoundRect(0f, 0f, w, h, radius, radius, paint)
            if (art != null) {
                canvas.save()
                canvas.clipPath(android.graphics.Path().apply { addRoundRect(0f,0f,w,h,radius,radius,android.graphics.Path.Direction.CW) })
                val unit = minOf(w,h)/100f
                canvas.translate(w-100*unit,h-100*unit)
                canvas.scale(unit,unit)
                paint.color = pigment
                paint.alpha = 33
                when(art) {
                    "MONEY" -> {
                        canvas.translate(58f,47f)
                        canvas.rotate(-12f)
                        val slip = android.graphics.Path().apply {
                            moveTo(0f,0f); lineTo(39f,0f); lineTo(39f,62f)
                            for(i in 3 downTo 0){lineTo(i*10f+5,57f); lineTo(i*10f,62f)}
                            close()
                        }
                        canvas.drawPath(slip,paint)
                        repeat(4){i -> canvas.drawRect(6f,10f+i*8,if(i==3)20f else 33f,12f+i*8,paint)}
                        canvas.drawCircle(-4f,33f,13f,paint)
                        paint.style=Paint.Style.STROKE; paint.strokeWidth=2f
                        canvas.drawCircle(-4f,33f,9f,paint)
                    }
                    "GRAPH" -> {
                        listOf(96f,82f,87f,67f,73f,48f).forEachIndexed { i,y ->
                            canvas.drawRoundRect(18f+i*14,y,29f+i*14,107f,4f,4f,paint)
                        }
                        canvas.drawCircle(86f,41f,6f,paint)
                    }
                    "NUDGE" -> {
                        canvas.drawCircle(74f,74f,21f,paint)
                        repeat(2){i -> canvas.drawOval(-34f+i*70,80f-i*9,111f+i*70,145f-i*9,paint)}
                        canvas.translate(74f,74f)
                        repeat(12){canvas.rotate(30f);canvas.drawRoundRect(-1.5f,-34f,1.5f,-26f,2f,2f,paint)}
                    }
                }
                canvas.restore()
            }
        }.place(WidgetBox(0f, 0f, width, height))
        content.place(inner)
        views.setOnClickPendingIntent(R.id.widget_v7_root, action)
        return views
    }

    fun button(
        label: String, size: Float, foreground: Int, background: Int, border: Int,
        radius: Float, action: PendingIntent, description: String? = null, chevron: Int = 0,
    ): Node = object : Node(maxOf(44f, textWidth(label, size, 600) + 20f), 44f) {
        override fun place(box: WidgetBox) {
            val bg = drawing { canvas, w, h ->
                val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = background }
                if (background != Color.TRANSPARENT) canvas.drawRoundRect(0f, 0f, w, h, radius, radius, paint)
                if (border != Color.TRANSPARENT) {
                    paint.color = border
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = 1f
                    canvas.drawRoundRect(.5f, .5f, w - .5f, h - .5f, radius, radius, paint)
                }
                if (chevron != 0) {
                    val cx = w / 2
                    val cy = h / 2
                    paint.color = foreground
                    paint.style = Paint.Style.STROKE
                    paint.strokeWidth = 1.6f
                    paint.strokeCap = Paint.Cap.ROUND
                    paint.strokeJoin = Paint.Join.ROUND
                    canvas.drawPath(Path().apply {
                        moveTo(cx - chevron * 2, cy - 4)
                        lineTo(cx + chevron * 2, cy)
                        lineTo(cx - chevron * 2, cy + 4)
                    }, paint)
                }
            }
            bg.place(box)
            val hit = text(label, size, foreground, 600, WidgetAlign.CENTER, action, description)
            // The pending intent covers the complete 44dp control, including its edges.
            hit.place(box)
        }
    }
}
