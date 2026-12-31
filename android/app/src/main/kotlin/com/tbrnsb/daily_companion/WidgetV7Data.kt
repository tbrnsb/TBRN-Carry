package com.tbrnsb.daily_companion

import android.appwidget.AppWidgetManager
import android.content.Context
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import org.json.JSONArray
import org.json.JSONObject
import java.text.DecimalFormat
import java.text.DecimalFormatSymbols
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

enum class WidgetV7Kind(val defaultColumns: Int = 2) {
    OVERVIEW, MONEY, GRAPH(4), NUDGE, JOURNEY, BUDGET, COMMUTE,
}

/** Hosts report dp and can return different exact dimensions for each orientation. */
internal data class WidgetFootprint(val columns: Int, val rows: Int, val size: SizeF) {
    companion object {
        fun from(size: SizeF): WidgetFootprint {
            // The widget API leaves cell counts to the launcher. The midpoint
            // between reference spans is a better fallback than a lower bound.
            fun span(dp: Float) = (dp / 80f).roundToInt().coerceIn(1, 4)
            return WidgetFootprint(span(size.width), span(size.height), size)
        }

        @Suppress("DEPRECATION")
        fun reported(options: Bundle, kind: WidgetV7Kind): List<SizeF> {
            if (Build.VERSION.SDK_INT >= 31) {
                val sizes = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                val usable = sizes.orEmpty().filter { it.width > 0 && it.height > 0 }.distinct()
                if (usable.isNotEmpty()) return usable
            }
            val minW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            val minH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
            val maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, minW)
            val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, minH)
            return listOf(SizeF(minW.toFloat(), maxH.toFloat()), SizeF(maxW.toFloat(), minH.toFloat()))
                .filter { it.width > 0 && it.height > 0 }.distinct()
                .ifEmpty { listOf(SizeF(kind.defaultColumns * 80f, 160f)) }
        }
    }
}

internal class WidgetV7Colours(private val context: Context, snapshot: JSONObject) {
    private val roles = snapshot.optJSONObject("widgetPalette") ?: JSONObject()
    private val legacy = snapshot.optJSONObject("theme") ?: JSONObject()
    private fun systemColour(attr: Int, fallback: Int): Int {
        val value = TypedValue()
        if (!context.theme.resolveAttribute(attr, value, true)) return fallback
        return if (value.type in TypedValue.TYPE_FIRST_COLOR_INT..TypedValue.TYPE_LAST_COLOR_INT) {
            value.data
        } else fallback
    }
    private fun colour(key: String, old: String, fallback: Int): Int =
        WidgetFormat.color(roles.optString(key), WidgetFormat.color(legacy.optString(old), fallback))

    val surface = colour("surface", "background", systemColour(android.R.attr.colorBackground, Color.WHITE))
    val text = colour("text", "foreground", systemColour(android.R.attr.textColorPrimary, Color.BLACK))
    val sub = colour("sub", "secondary", text)
    val line = colour("line", "line", blend(surface, text, .25f))
    val surface2 = colour("surface2", "surface2", blend(surface, text, .12f))
    val primary = colour("primary", "accent", text)
    val onPrimary = colour("onPrimary", "onAccent", surface)
    val data = colour("data", "money", primary)
    val heat = colour("heat", "money", data)
    val green = colour("green", "nudgeAccent", data)
    val error = colour("error", "error", text)

    companion object {
        fun blend(a: Int, b: Int, f: Float): Int {
            fun channel(x: Int, y: Int) = (x + (y - x) * f).roundToInt()
            return Color.rgb(
                channel(Color.red(a), Color.red(b)),
                channel(Color.green(a), Color.green(b)),
                channel(Color.blue(a), Color.blue(b)),
            )
        }
    }
}

internal enum class WidgetGraphFilter { ALL, EXPENSES, INCOME }

internal class WidgetV7Data(private val snapshot: JSONObject, val colours: WidgetV7Colours, style: JSONObject? = null) {
    data class Category(val name: String, val value: Double, val colour: Int)

    val illustrated = style?.optBoolean("illustrated") == true
    val forecast = snapshot.optJSONObject("island")
    val hidden = snapshot.optBoolean("hideAmounts") || style?.optBoolean("hidden") == true
    val radius = (style?.optInt("radius", 18) ?: 18).coerceIn(8, 28).toFloat()
    val plan = if (hidden) JSONObject() else snapshot.optJSONObject("plan") ?: JSONObject()
    val commute = if (hidden) JSONObject() else snapshot.optJSONObject("commute") ?: JSONObject()
    val balance = snapshot.number("totalBalance")
    val spent = snapshot.number("monthSpent")
    val income = snapshot.number("monthIncome")
    val left = snapshot.number("monthNet")
    val dailyAverage = snapshot.number("dailyAverage")
    val alsoTotalBalance = if (hidden) "" else snapshot.optString("alsoTotalBalance")
    val alsoMonthNet = if (hidden) "" else snapshot.optString("alsoMonthNet")
    val noMonth = spent == 0.0 && income == 0.0
    val date = runCatching { LocalDate.parse(snapshot.optString("updatedAt").take(10)) }
        .getOrElse { LocalDate.now() }
    val month = snapshot.optString("monthLabel").ifBlank {
        date.format(DateTimeFormatter.ofPattern("MMMM"))
    }
    val monthShort: String = snapshot.optString("monthShort").ifBlank { date.format(DateTimeFormatter.ofPattern("MMM")) }
    private val days = snapshot.optInt("daysLeft", 0)
    val daysLeft = "$days ${if (days == 1) "day" else "days"}"
    val running = snapshot.series("runningBalance")
    val spending = snapshot.series("graphMonthSpent")
    val weekIn = snapshot.series("graphRecentIn").takeIf { it.size == 7 } ?: week(snapshot.series("graphDailyIn"))
    val weekOut = snapshot.series("graphRecentOut").takeIf { it.size == 7 } ?: week(snapshot.series("graphDailyOut"))
    private fun week(values: List<Double>) = List(7) { index -> values.getOrElse(date.dayOfMonth - 7 + index) { 0.0 } }
    private val weekDates = List(7) { date.minusDays((6 - it).toLong()) }
    val weekdays = weekDates.map { it.format(DateTimeFormatter.ofPattern("EEEEE")) }
    val dayLabels = weekDates.map { it.dayOfMonth.toString() }
    val heatWeekdays = java.time.DayOfWeek.values().map {
        it.getDisplayName(java.time.format.TextStyle.SHORT, Locale.getDefault())
    }
    val calendarMonth: String = date.format(DateTimeFormatter.ofPattern("MMMM"))
    val balanceDates: Pair<String, String> get() {
        val format = DateTimeFormatter.ofPattern("MMM d")
        return date.minusDays((running.size - 1).coerceAtLeast(0).toLong()).format(format) to date.format(format)
    }
    val heatOffset: Int = date.withDayOfMonth(1).dayOfWeek.value - 1
    val activity = List(7) { snapshot.optJSONArray("nudgeActivity")?.optDouble(it, 0.0) ?: 0.0 }
    val idle = activity.last() <= 0
    val nudgesOff = snapshot.optBoolean("nudgeOff")
    val daysLogged = activity.count { it > 0 }
    val weekSpent = snapshot.number("nudgeWeekSpent")
    val lastEntry = snapshot.optString("lastEntryLabel").ifBlank { WidgetFormat.shortDate(snapshot.optJSONArray("transactions")
        ?.optJSONObject(0)?.optString("date")).ifBlank { "None" } }

    val journey = snapshot.optJSONObject("journey")
    val journeyId: String? = journey?.optString("id")?.takeIf { it.isNotBlank() }
    val destination = if (hidden) "Journey" else journey?.optString("destination")?.ifBlank { journey.optString("title") }
        ?.ifBlank { "Journey" }.orEmpty()
    private val start = journey?.nullableString("startDate")
    private val end = journey?.nullableString("endDate")
    val planned = start != null && !WidgetFormat.isStarted(start)
    val tripStatus = if (planned) "Planned" else "On the way"
    val elapsed = when {
        planned -> snapshot.optString("journeyDateLabel").ifBlank { WidgetFormat.shortDate(start) }
        start == null -> "Ready"
        else -> WidgetFormat.durationShort(start, end)
    }
    val tripSpent = journey?.number("spend") ?: 0.0

    fun rank(filter: WidgetGraphFilter, overview: Boolean = false): List<Category> {
        val name = filter.name.lowercase(Locale.ROOT)
        val rows = snapshot.optJSONObject("widgetRanks")?.optJSONArray(name)
            ?: if (overview) snapshot.optJSONArray("donut") else snapshot.optJSONArray("graphRank")
        return (0 until (rows?.length() ?: 0)).mapNotNull { i ->
            rows?.optJSONObject(i)?.let {
                Category(it.optString("label"), it.number("amount"),
                    WidgetFormat.color(it.optString("colour"), colours.data))
            }
        }
    }

    fun total(filter: WidgetGraphFilter) = when (filter) {
        WidgetGraphFilter.EXPENSES -> spent
        WidgetGraphFilter.INCOME -> income
        WidgetGraphFilter.ALL -> spent + income
    }

    fun axisAmount(value: Double, compact: Boolean = true): String {
        if (compact && abs(value) >= 1000) return amount(value, compact = true)
        val formatter = DecimalFormat("#,##0.##", DecimalFormatSymbols(Locale.US))
        formatter.negativePrefix = "−"
        return formatter.format(value)
    }

    fun amount(value: Double, compact: Boolean = false, currency: Boolean = false,
               exact: Boolean = false): String {
        if (hidden) return "•••"
        val sign = if (value < 0) "−" else ""
        val magnitude = abs(value)
        if (compact && magnitude >= 1000) {
            val (unit, suffix) = when {
                magnitude >= 1e15 -> 1e15 to "q"
                magnitude >= 1e12 -> 1e12 to "t"
                magnitude >= 1e9 -> 1e9 to "b"
                magnitude >= 1e6 -> 1e6 to "m"
                else -> 1e3 to "k"
            }
            val formatter = DecimalFormat("0.#", DecimalFormatSymbols(Locale.US))
            return sign + formatter.format(magnitude / unit) + suffix
        }
        val symbol = snapshot.optString("currencySymbol", "Rs. ")
        val after = snapshot.optBoolean("currencySymbolAfter")
        val style = snapshot.optString("numberStyle", "auto")
        if (exact) return sign + WidgetFormat.money(magnitude, symbol, style, false, after)
        val formatted = WidgetFormat.money(kotlin.math.floor(magnitude + .5), symbol, style, false, after)
        val unsigned = if (after) formatted.removeSuffix(" ${symbol.trim()}") else formatted.removePrefix(symbol)
        val integral = unsigned.substringBefore(if (style == "spaceComma") ',' else '.')
        if (!currency) return sign + integral
        return if (after) "$sign$integral ${symbol.trim()}" else "$sign$symbol$integral"
    }

    private fun JSONObject.series(name: String): List<Double> =
        (optJSONArray(name) ?: JSONArray()).let { values ->
            List(values.length()) { values.optDouble(it, 0.0).takeIf(Double::isFinite) ?: 0.0 }
        }

    private fun JSONObject.number(name: String): Double = optDouble(name, 0.0).takeIf(Double::isFinite) ?: 0.0
    private fun JSONObject.nullableString(name: String): String? = if (isNull(name)) null else optString(name)
}
