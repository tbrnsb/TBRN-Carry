package com.tbrnsb.daily_companion

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import kotlin.math.ceil

internal enum class WidgetMark { COIN_HAPPY, COIN_CALM, ROUTE, PROGRESS }

internal object WidgetV7Charts {
    fun mark(canvas: Canvas, width: Float, height: Float, mark: WidgetMark, colour: Int, line: Int) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = colour
            style = Paint.Style.STROKE
            strokeWidth = 2.3f
            strokeJoin = Paint.Join.ROUND
            strokeCap = Paint.Cap.ROUND
        }
        if (mark == WidgetMark.PROGRESS) {
            val y = height / 2
            paint.color = line
            paint.strokeWidth = 2f
            canvas.drawLine(15f, y, width - 15f, y, paint)
            paint.color = colour
            paint.strokeWidth = 1.5f
            canvas.drawCircle(4f, y, 3.25f, paint)
            paint.style = Paint.Style.FILL
            canvas.drawCircle(width - 4f, y, 4f, paint)
            return
        }
        canvas.save()
        canvas.scale(width / 40f, height / 40f)
        if (mark == WidgetMark.ROUTE) {
            canvas.drawCircle(9f, 29f, 4f, paint)
            canvas.drawCircle(30f, 10f, 4f, paint)
            canvas.drawPath(Path().apply {
                moveTo(13f, 29f)
                lineTo(20f, 29f)
                cubicTo(27f, 29f, 27f, 19f, 20f, 19f)
                lineTo(19f, 19f)
                cubicTo(12f, 19f, 12f, 9f, 19f, 9f)
                lineTo(26f, 9f)
            }, paint)
        } else {
            canvas.drawCircle(20f, 20f, 17f, paint)
            canvas.drawLine(14f, 14f, 14f, 17f, paint)
            canvas.drawLine(26f, 14f, 26f, 17f, paint)
            if (mark == WidgetMark.COIN_HAPPY) {
                canvas.drawPath(Path().apply {
                    moveTo(13f, 23f)
                    quadTo(20f, 31f, 27f, 23f)
                }, paint)
            } else {
                canvas.drawLine(14f, 24f, 26f, 24f, paint)
            }
        }
        canvas.restore()
    }

    fun activity(canvas: Canvas, w: Float, h: Float, active: Boolean, colours: WidgetV7Colours) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        if (active) {
            paint.color = colours.green
            canvas.drawRoundRect(0f, 0f, w, h, 5f, 5f, paint)
        } else {
            paint.color = colours.sub
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 1f
            paint.pathEffect = DashPathEffect(floatArrayOf(3f, 3f), 0f)
            canvas.drawRoundRect(.5f, .5f, w - .5f, h - .5f, 5f, 5f, paint)
        }
    }

    fun bars(canvas: Canvas, w: Float, h: Float, out: List<Double>, incoming: List<Double>,
             grouped: Boolean, colours: WidgetV7Colours, dates: List<String>,
             format: (Double) -> String) {
        val peak = (out + incoming).maxOrNull()?.coerceAtLeast(1.0) ?: 1.0
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 10f; color = colours.sub }
        val peakLabel = format(peak)
        val withAxis = dates.isNotEmpty() && w >= 120f && h >= 43f
        val axis = if (withAxis) minOf(w * .4f, paint.measureText(peakLabel) + 6f) else 0f
        val withDates = dates.isNotEmpty() && w >= 86f && h >= 28f
        val step = (w - axis + 6) / 7
        val column = step - 6
        val bottom = h - if (withDates) 15f else .5f
        val top = if (withAxis) 7f else 0f
        if (column <= 0 || bottom <= 0) return
        val width = minOf(27f, column * if (grouped) .38f else .65f)
        if (withAxis) {
            axisText(canvas, peakLabel, 0f, 10f, axis - 4, paint)
            axisText(canvas, "0", 0f, bottom + 3f, axis - 4, paint)
            paint.color = colours.line
            canvas.drawLine(axis, top, w, top, paint)
        }
        val spacing = if (out.isNotEmpty() && incoming.isNotEmpty()) (width + 2) / 2 else 0f
        val corners = floatArrayOf(3f, 3f, 3f, 3f, 0f, 0f, 0f, 0f)
        val path = Path()
        fun bar(center: Float, value: Double, colour: Int, alpha: Int) {
            if (value <= 0) return
            val tall = minOf(bottom - top, maxOf(1f, (value / peak * (bottom - top)).toFloat()))
            paint.color = colour
            paint.alpha = alpha
            path.reset()
            path.addRoundRect(RectF(center - width / 2, bottom - tall, center + width / 2, bottom),
                corners, Path.Direction.CW)
            canvas.drawPath(path, paint)
        }
        for (index in 0..6) {
            val x = axis + index * step
            paint.color = colours.sub
            paint.strokeWidth = 1f
            canvas.drawLine(x, bottom, x + column, bottom, paint)
            val center = x + column / 2
            if (out.isNotEmpty()) bar(center - spacing, out[index], colours.data, 220)
            if (incoming.isNotEmpty()) bar(center + spacing, incoming[index], colours.green, 255)
            if (withDates) {
                paint.color = colours.sub
                paint.textAlign = Paint.Align.CENTER
                axisText(canvas, dates[index], center, h - 2, column + 4, paint)
                paint.textAlign = Paint.Align.LEFT
            }
        }
    }

    private fun axisText(canvas: Canvas, text: String, x: Float, baseline: Float, width: Float, paint: Paint) {
        val original = paint.textSize
        paint.textSize = original * minOf(1f, width / paint.measureText(text).coerceAtLeast(1f))
        canvas.drawText(text, x, baseline, paint)
        paint.textSize = original
    }

    fun balance(canvas: Canvas, w: Float, h: Float, series: List<Double>, colours: WidgetV7Colours,
                format: (Double) -> String) {
        if (series.size < 2 || h < 20) return
        val low = series.min()
        val high = series.max()
        val range = high - low
        fun y(value: Double) = if (range == 0.0) h / 2 else 8 + ((high - value) / range * (h - 16)).toFloat()
        val ticks = if (range == 0.0) listOf(low) else if (h >= 54 && low < 0 && high > 0 &&
            y(0.0) > 21 && y(0.0) < h - 21) listOf(high, 0.0, low) else listOf(high, low)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 10f; strokeWidth = 1f }
        val axis = minOf(w * .45f, ticks.maxOf { paint.measureText(format(it)) } + 6f)
        for (tick in ticks) {
            paint.color = colours.sub
            axisText(canvas, format(tick), 0f, y(tick) + 3f, axis - 4, paint)
            paint.color = colours.line
            canvas.drawLine(axis, y(tick), w - 3, y(tick), paint)
        }
        paint.strokeWidth = 2.3f
        paint.style = Paint.Style.STROKE
        paint.strokeCap = Paint.Cap.ROUND
        paint.strokeJoin = Paint.Join.ROUND
        paint.color = if (series.last() < 0) colours.error else colours.data
        canvas.drawPath(Path().apply {
            moveTo(axis, y(series.first()))
            for (index in 1..series.lastIndex) {
                lineTo(axis + index * (w - axis - 3) / series.lastIndex, y(series[index]))
            }
        }, paint)
    }

    fun heat(canvas: Canvas, w: Float, h: Float, values: List<Double>, offset: Int,
             weekdays: List<String>, colours: WidgetV7Colours) {
        val rows = (offset + values.size + 6) / 7
        if (rows <= 0) return
        val width = (w - 18) / 7
        val spacing = if (h >= 85) 3f else 2f
        val height = minOf(28f, (h - 14 - (rows - 1) * spacing) / rows)
        if (width <= 0 || height <= 0) return
        val startY = (h - (rows * (height + spacing) - spacing) - 14) / 2 + 14
        val peak = values.maxOrNull() ?: 0.0
        val ramp = floatArrayOf(0f, .22f, .45f, .72f, 1f)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 10f; textAlign = Paint.Align.CENTER }
        paint.color = colours.sub
        weekdays.forEachIndexed { index, day ->
            axisText(canvas, if (width >= 23) day else day.take(1),
                index * (width + 3) + width / 2, startY - 4, width, paint)
        }
        for ((day, value) in values.withIndex()) {
            val index = day + offset
            val level = if (value <= 0 || peak <= 0) 0 else ceil(value / peak * 4).toInt().coerceIn(1, 4)
            paint.color = WidgetV7Colours.blend(colours.surface2, colours.heat, ramp[level])
            val x = index % 7 * (width + 3)
            val y = startY + index / 7 * (height + spacing)
            canvas.drawRoundRect(x, y, x + width, y + height, 3f, 3f, paint)
            if (height >= 12f && width >= 13f) {
                paint.color = if (Color.luminance(paint.color) > .179f) Color.BLACK else Color.WHITE
                paint.textSize = minOf(10f, height - 4)
                canvas.drawText((day + 1).toString(), x + width / 2, y + height / 2 + paint.textSize * .33f, paint)
            }
        }
    }
}
