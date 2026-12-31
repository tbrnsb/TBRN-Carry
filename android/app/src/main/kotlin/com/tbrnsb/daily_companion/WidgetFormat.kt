package com.tbrnsb.daily_companion

import android.appwidget.AppWidgetManager
import android.graphics.Color
import android.os.Bundle
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.text.SimpleDateFormat
import java.util.Locale

/**
 * The formatting rules shared by the two widget providers.
 *
 * The snapshot carries the app's currency prefix, its number style and its theme
 * hexes. The widget has no BuildContext, no intl and no Flutter engine, so this
 * is the one place those facts become Android text.
 */
internal object WidgetFormat {
    /**
     * True when the launcher has not reported a size yet.
     *
     * `onUpdate` runs once when the widget is added, and on that first pass
     * OPTION_APPWIDGET_MIN_WIDTH/HEIGHT can both be 0. Each provider treats
     * that first pass as its own default size (2x2 for Nudge/Overview/Money/
     * Journey, 4x2 for Graph), never as 4x2 by reflex.
     */
    fun sizeUnspecified(options: Bundle): Boolean =
        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) <= 0 &&
            options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) <= 0

    /**
     * The corner radius the board gives a placed card.
     *
     * The theme supplies its 2-/4-row radius: Dot 32, Gruvbox 18, every other
     * palette 22. A one-row card (placed height up to 90 dp) uses `r + 2`, and
     * a card the launcher has squeezed under 60 dp uses 20 — the closest pair
     * to `h / 2` at that size. A zero height means "not measured yet", which
     * keeps the theme radius rather than falling into the narrow bucket.
     */
    fun radius(themeRadius: Int, heightDp: Int): Int {
        if (heightDp in 1 until 60) return 20
        val base = when (themeRadius) {
            32 -> 32
            18 -> 18
            else -> 22
        }
        return if (heightDp in 1..90) base + 2 else base
    }

    /** The transparent rounded clip painted behind the full-bleed surface. */
    fun clipRes(themeRadius: Int, heightDp: Int): Int =
        when (radius(themeRadius, heightDp)) {
            18 -> R.drawable.widget_clip_r18
            20 -> R.drawable.widget_clip_r20
            24 -> R.drawable.widget_clip_r24
            32 -> R.drawable.widget_clip_r32
            34 -> R.drawable.widget_clip_r34
            else -> R.drawable.widget_clip_r22
        }

    /** The 2 dp white ring the provider tints with the snapshot's `line`. */
    fun ringRes(themeRadius: Int, heightDp: Int): Int =
        when (radius(themeRadius, heightDp)) {
            18 -> R.drawable.widget_ring_r18
            20 -> R.drawable.widget_ring_r20
            24 -> R.drawable.widget_ring_r24
            32 -> R.drawable.widget_ring_r32
            34 -> R.drawable.widget_ring_r34
            else -> R.drawable.widget_ring_r22
        }

    fun color(hex: String?, fallback: Int): Int {
        if (hex.isNullOrBlank()) return fallback
        return try {
            Color.parseColor(hex)
        } catch (_: IllegalArgumentException) {
            fallback
        }
    }

    /**
     * Money in the app's own shape, or bullets when privacy is on.
     *
     * [symbolAfter] places the mark after the figure with one space, matching
     * `AppFormat.money`: `1,234.50 $`. The prefix rupees (`Rs. `, `₹`) pass
     * false and read `Rs. 1,234.50`.
     *
     * Number styles `auto` and `indian` use the Indian lakh/crore pattern
     * (`12,34,567.89`). `auto` does so only when the symbol is a prefix rupee;
     * for every suffix currency it falls through to three-digit grouping.
     */
    fun money(
        value: Double,
        symbol: String,
        style: String,
        hideAmounts: Boolean,
        symbolAfter: Boolean = false,
    ): String {
        if (hideAmounts) {
            return if (symbolAfter) "•••• " + symbol.trim() else symbol + "••••"
        }
        val symbols = DecimalFormatSymbols(Locale.US)
        if (style.startsWith("space")) {
            symbols.groupingSeparator = '\u00A0'
        }
        if (style == "spaceComma") {
            symbols.decimalSeparator = ','
        }
        val prefixRupee = !symbolAfter &&
            (symbol.contains("₹") || symbol.contains("Rs"))
        val indian = style == "indian" || (style == "auto" && prefixRupee)
        val noDecimals = style == "commaDotNoDecimals"
        // Java's DecimalFormat does NOT implement multi-size grouping: the
        // pattern "#,##,##0.00" still prints "1,234,567.89". Indian grouping is
        // therefore applied by hand below from a plain, ungrouped number.
        val pattern = when {
            indian && noDecimals -> "#0"
            indian -> "#0.00"
            noDecimals -> "#,##0"
            else -> "#,##0.00"
        }
        val formatted = DecimalFormat(pattern, symbols).format(value)
        val text = if (indian) {
            groupIndian(formatted, symbols.decimalSeparator, symbols.minusSign)
        } else {
            formatted
        }
        return if (symbolAfter) "$text ${symbol.trim()}" else symbol + text
    }

    /**
     * Re-groups a plain formatted number in the Indian lakh/crore shape.
     *
     * The last group is three digits and every group to its left is two:
     * `1234567.89` -> `12,34,567.89`, `123456.78` -> `1,23,456.78`. The sign and
     * the decimal part are carried through unchanged, including a comma decimal
     * separator if a caller ever supplies one.
     */
    private fun groupIndian(
        formatted: String,
        decimalSeparator: Char,
        minusSign: Char,
    ): String {
        val negative = formatted.startsWith(minusSign)
        val unsigned = if (negative) formatted.substring(1) else formatted
        val decimal = unsigned.indexOf(decimalSeparator)
        val whole = if (decimal >= 0) unsigned.substring(0, decimal) else unsigned
        val fraction = if (decimal >= 0) unsigned.substring(decimal) else ""
        if (whole.length <= 3) return formatted

        val groups = mutableListOf<String>()
        var end = whole.length
        groups.add(whole.substring(end - 3, end))
        end -= 3
        while (end > 0) {
            val start = maxOf(0, end - 2)
            groups.add(whole.substring(start, end))
            end = start
        }
        groups.reverse()
        val sign = if (negative) minusSign.toString() else ""
        return sign + groups.joinToString(",") + fraction
    }

    /** A short date from the ISO timestamp the snapshot stores. */
    /**
     * "Tomorrow, 07:30" for the Journey widget's departure line.
     *
     * Today and the two neighbouring days get a word; anything further out
     * gets a short date. An unreadable timestamp returns an empty string so the
     * card can hide the line rather than print a broken one.
     */
    fun departure(iso: String?): String {
        val start = parseLocal(iso) ?: return ""
        val dayFormat = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val today = dayFormat.format(java.util.Date())
        val tomorrow = dayFormat.format(
            java.util.Date(System.currentTimeMillis() + 24L * 60L * 60L * 1000L),
        )
        val yesterday = dayFormat.format(
            java.util.Date(System.currentTimeMillis() - 24L * 60L * 60L * 1000L),
        )
        val prefix = when (dayFormat.format(start)) {
            today -> "Today"
            tomorrow -> "Tomorrow"
            yesterday -> "Yesterday"
            else -> SimpleDateFormat("MMM d", Locale.getDefault()).format(start)
        }
        val time = SimpleDateFormat("HH:mm", Locale.getDefault()).format(start)
        return "$prefix, $time"
    }

    /**
     * The lower-case relative day the Nudge 4x4 uses: `today`, `tomorrow`,
     * `yesterday`, or a short date for anything further out. An unreadable
     * timestamp returns an empty string so the row can omit the day.
     */
    fun relativeDayLower(iso: String?): String {
        val start = parseLocal(iso) ?: return ""
        val dayFormat = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val today = dayFormat.format(java.util.Date())
        val tomorrow = dayFormat.format(
            java.util.Date(System.currentTimeMillis() + 24L * 60L * 60L * 1000L),
        )
        val yesterday = dayFormat.format(
            java.util.Date(System.currentTimeMillis() - 24L * 60L * 60L * 1000L),
        )
        return when (dayFormat.format(start)) {
            today -> "today"
            tomorrow -> "tomorrow"
            yesterday -> "yesterday"
            else -> SimpleDateFormat("MMM d", Locale.getDefault()).format(start)
        }
    }

    /** True once the trip's start instant has passed. */
    fun isStarted(iso: String?): Boolean {
        val start = parseLocal(iso) ?: return false
        return start.time <= System.currentTimeMillis()
    }

    /** "2h 14m" from two local ISO timestamps, or now when the end is null. */
    fun durationShort(startIso: String?, endIso: String?): String {        val start = parseLocal(startIso) ?: return ""
        val end = parseLocal(endIso) ?: java.util.Date()
        val minutes = ((end.time - start.time) / 60000L).coerceAtLeast(0L)
        return when {
            minutes >= 24 * 60 -> "${minutes / (24 * 60)}d ${(minutes % (24 * 60)) / 60}h"
            minutes >= 60 -> "${minutes / 60}h ${minutes % 60}m"
            else -> "${minutes}m"
        }
    }

    private fun parseLocal(iso: String?): java.util.Date? {
        if (iso == null || iso.length < 19) return null
        return try {
            SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).parse(iso.take(19))
        } catch (_: Exception) {
            null
        }
    }

    fun shortDate(iso: String?): String {
        if (iso.isNullOrBlank()) return ""
        return try {
            val day = iso.take(10)
            val parsed = SimpleDateFormat("yyyy-MM-dd", Locale.US).parse(day)
            if (parsed == null) day else SimpleDateFormat("MMM d", Locale.getDefault()).format(parsed)
        } catch (_: Exception) {
            iso.take(10)
        }
    }
}
