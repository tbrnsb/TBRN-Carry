package com.tbrnsb.daily_companion

import android.app.PendingIntent
import android.content.Context
import android.graphics.Color
import android.graphics.Paint
import android.widget.RemoteViews
import com.tbrnsb.daily_companion.WidgetV7Layout.Node
import kotlin.math.roundToInt

/** The v7 layout rules. Width and height independently determine information density. */
internal class WidgetV7Board(
    context: Context,
    footprint: WidgetFootprint,
    private val kind: WidgetV7Kind,
    private val data: WidgetV7Data,
    private val open: PendingIntent,
    private val log: PendingIntent,
    private val graphPage: Int,
    private val chosenFilter: WidgetGraphFilter?,
    private val flip: (Int) -> PendingIntent,
    private val setFilter: (WidgetGraphFilter) -> PendingIntent,
) {
    private val w = footprint.size.width
    private val h = footprint.size.height
    private val c = footprint.columns
    private val r = footprint.rows
    private val slim = c == 1
    private val short = r == 1
    private val tiny = slim && short
    private val wide = c >= 3
    private val compact = w < 165
    private val scale = context.resources.configuration.fontScale
    private val boost = scale > 1.01f
    private val high = scale > 1.31f
    private val pad = if (tiny) 8f else if (slim || short) 10f else 13f
    private val gap = if (tiny) 3f else if (short) 5f else 8f
    private val iw = w - pad * 2
    private val ih = h - pad * 2
    private val fs = ((if (tiny) 10 else if (slim) 11 else 12) * scale).roundToInt().toFloat()
    private val num = run {
        val base = if (slim) 19 else if (compact) 23 else if (wide) 32 else 26
        val ratio = if (slim) 3.6f else if (compact) 5.5f else 6.4f
        val fit = minOf(base * scale, iw / ratio).roundToInt().toFloat()
        val accessible = if (boost) minOf(fit, if (slim) 19f else if (compact) 22f else 30f) else fit
        if (short) minOf(accessible, ((ih - fs * 1.25f - 3) / 1.22f).coerceAtLeast(12f)) else accessible
    }
    private val head = run {
        val base = ((if (slim) 13 else if (compact) 15 else if (wide) 20 else 17) * scale).roundToInt().toFloat()
        if (boost) minOf(base, if (wide) 23f else 17f) else base
    }
    private val icon = when {
        tiny -> 29f
        short -> 34f
        slim -> minOf(43f, iw - 4)
        r == 2 -> 35f
        else -> minOf(w * .27f, 68f)
    }
    private val colors = data.colours
    private val hidden = data.hidden
    private val layout = WidgetV7Layout(context, w, h)
    private val filter get() = chosenFilter ?: if (graphPage == 1) WidgetGraphFilter.ALL else WidgetGraphFilter.EXPENSES
    private var tileAction: PendingIntent? = open

    fun build(): RemoteViews {
        if (kind == WidgetV7Kind.OVERVIEW) island()?.let { return it }
        val body = when (kind) {
            WidgetV7Kind.OVERVIEW -> overview()
            WidgetV7Kind.MONEY -> money()
            WidgetV7Kind.GRAPH -> graph()
            WidgetV7Kind.NUDGE -> nudge()
            WidgetV7Kind.JOURNEY -> journey()
            WidgetV7Kind.BUDGET -> budget()
            WidgetV7Kind.COMMUTE -> commute()
        }
        return layout.card(body, pad, if (tiny) minOf(14f, data.radius) else data.radius, colors.surface, tileAction, if(data.illustrated) kind.name else null, colors.primary)
    }

    // The app prepares a week of artwork. The launcher chooses the local day
    // on each redraw, even when the Flutter engine isn't running.
    private fun island(): RemoteViews? {
        val forecast = data.forecast ?: return null
        val today = java.time.LocalDate.now()
        val day = forecast.optJSONObject("days")?.optJSONObject(today.toString())
            ?: forecast.optJSONObject("plain") ?: return null
        val slots = day.optJSONArray("slots")
        val minute = java.time.LocalTime.now().toSecondOfDay() / 60
        val scene = if (slots == null || slots.length() == 0) day else {
            val choice = (0 until slots.length()).lastOrNull { (slots.optJSONObject(it)?.optInt("from",1440) ?: 1440) <= minute }
            slots.optJSONObject(choice ?: (slots.length()-1)) ?: day
        }
        val encoded = forecast.optJSONArray("art")?.optString(scene.optInt("art")) ?: return null
        val image = runCatching {
            val bytes = android.util.Base64.decode(encoded, android.util.Base64.DEFAULT)
            android.graphics.BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        }.getOrNull() ?: return null
        val amount = day.optString("amount").takeIf { !hidden && it.isNotBlank() && w >= 100 && h >= 82 }
        val date = day.optString(if (w < 86) "number" else "date").ifBlank {
            today.dayOfWeek.getDisplayName(if (w < 86) java.time.format.TextStyle.SHORT else java.time.format.TextStyle.FULL, java.util.Locale.getDefault())
        }
        val caption = scene.optString("caption", day.optString("caption"))
        val title = if (w > 220 && h >= 95 && amount != null && caption.isNotBlank()) "$date   ·   $caption" else date
        val amountLabel = forecast.optString("amountLabel", "Monthly net")
        val description = if (amount == null) title else "$title. $amountLabel $amount"
        val body = layout.drawing(description = description) { canvas, width, height ->
            val rect = android.graphics.RectF(0f, 0f, width, height)
            canvas.clipPath(android.graphics.Path().apply {
                addRoundRect(rect, data.radius, data.radius, android.graphics.Path.Direction.CW)
            })
            canvas.drawColor(scene.optLong("sky").toInt())
            val strip = width / height > 2.25f
            val tall = height > width * 1.3f && height >= 135 && day.has("month")
            val left = if (strip) width * (if (amount == null) .31f else .45f) else 0f
            val art = if (strip) minOf((width - left) / 3.6f, height)
                else minOf(width / 2.4f, height * if (amount == null) .61f else .53f)
            rect.top = height - art
            rect.left = left
            canvas.save()
            if (strip) canvas.clipPath(android.graphics.Path().apply {
                addRoundRect(rect, floatArrayOf(16f,16f,0f,0f,0f,0f,0f,0f), android.graphics.Path.Direction.CW)
            })
            val bleed = maxOf(0f, (art * 3.6f - rect.width()) / 2f)
            rect.inset(-bleed, 0f)
            canvas.drawBitmap(image, null, rect, Paint(Paint.FILTER_BITMAP_FLAG))
            canvas.restore()
            val inset = minOf(16f, minOf(width, height) * .1f)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = scene.optLong("ink").toInt() }
            val space = (if (strip) height else rect.top) - inset * .5f
            val monthly = amount != null && height >= 144
            val units = (if (tall) 5 else 1) + (if (amount == null) 0 else if (monthly) 3 else 2)
            val unit = minOf(space / units, (if (amount == null) 31 else 19) * scale)
            var y = inset * .5f + (space - unit * units) / 2f
            fun line(value: String, size: Float, rows: Int = 1, bold: Boolean = true) {
                paint.typeface = if (bold) android.graphics.Typeface.DEFAULT_BOLD else android.graphics.Typeface.DEFAULT
                paint.textSize = minOf(size * scale, unit * rows * .84f)
                paint.textSize *= minOf(1f, ((if (strip) left else width) - inset * 2) / paint.measureText(value).coerceAtLeast(1f))
                canvas.drawText(value, inset, y + (rows * unit - paint.ascent() - paint.descent()) / 2, paint)
                y += unit * rows
            }
            if (tall) {
                line(day.optString("weekday"), 17f)
                line(day.optString("number"), 48f, 3)
                line(day.optString("month"), 16f)
            } else line(title, if (amount == null) 26f else 16f)
            if (amount != null) line(amount, 32f, 2)
            if (monthly) line(data.alsoMonthNet.ifBlank { amountLabel }, 13f, bold = false)
        }
        return layout.card(body, 0f, data.radius, Color.TRANSPARENT, tileAction)
    }

    private fun label(value: String, center: Boolean = false) =
        layout.text(value, fs, colors.sub, align = if (center) WidgetAlign.CENTER else WidgetAlign.START)
    private fun strong(value: String, center: Boolean = false, size: Float = fs) =
        layout.text(value, size, colors.text, 600, if (center) WidgetAlign.CENTER else WidgetAlign.START)
    private fun heading(value: String, center: Boolean = false) = strong(value, center, head)
    private fun number(value: Double, abbreviated: Boolean, center: Boolean,
                       exact: Boolean = false): Node {
        val weight = when (kind) {
            WidgetV7Kind.OVERVIEW -> 570
            WidgetV7Kind.MONEY -> 700
            else -> 600
        }
        val colour = if (value < 0 && !hidden) colors.error else colors.text
        return object : Node(height = layout.textHeight(num, weight)) {
            override fun place(box: WidgetBox) {
                val full = data.amount(value, abbreviated, exact = exact)
                val short = data.amount(value, compact = true)
                fitted(full, short, num, colour, weight,
                    if (center) WidgetAlign.CENTER else WidgetAlign.START, box)
            }
        }
    }

    private fun figure(title: String, value: Double, center: Boolean = false,
                       abbreviated: Boolean = false, numberFirst: Boolean = false,
                       exact: Boolean = false): Node {
        val caption = label(title, center)
        val amount = number(value, abbreviated, center, exact)
        return stack(if (numberFirst) listOf(amount, caption) else listOf(caption, amount),
            if (short) 2f else 4f)
    }

    private fun stack(items: List<Node>, space: Float = 4f, pack: WidgetPack = WidgetPack.START) =
        layout.column(items, space, pack)

    private fun center(items: List<Node>, space: Float = gap) = stack(items, space, WidgetPack.CENTER)
    private fun tile(items: List<Node>, spread: Boolean = false) =
        stack(items, gap, if (spread) WidgetPack.BETWEEN else WidgetPack.START)

    private fun split(left: Node, right: Node) = layout.row(listOf(flex(left), flex(right)), 12f, stretch = true)
    private fun flex(node: Node) = layout.fill(node)
    private fun fitted(full: String, short: String, size: Float, colour: Int, weight: Int,
                       align: WidgetAlign, box: WidgetBox) {
        val value = if (layout.textWidth(full, size, weight) + 2 <= box.width) full else short
        val width = layout.textWidth(value, size, weight).coerceAtLeast(1f)
        val fit = minOf(size, size * (box.width - 2).coerceAtLeast(1f) / width)
        layout.text(value, fit, colour, weight, align, description = full.takeIf { it != value }).place(box)
    }

    private fun entry(title: String, value: String, abbreviated: String = value) =
        object : Node(height = layout.textHeight(fs, 600)) {
        override fun place(box: WidgetBox) {
            val amount = object : Node(width = minOf(box.width * .66f,
                layout.textWidth(value, fs, 600) + 2), height = layout.textHeight(fs, 600)) {
                override fun place(box: WidgetBox) = fitted(value, abbreviated, fs,
                    colors.text, 600, WidgetAlign.END, box)
            }
            layout.row(listOf(flex(label(title)), amount), 5f).place(box)
        }
    }

    private fun rule(items: List<Node>) = layout.withRule(stack(items), colors.line, gap)

    private fun action(label: String, intent: PendingIntent): Node {
        tileAction = null
        return layout.button(label, fs, colors.onPrimary, colors.primary, Color.TRANSPARENT, 99f, intent)
    }

    private fun illustration(mark: WidgetMark, size: Float = icon): Node =
        layout.fixedWidth(layout.drawing(width = size, height = size) { canvas, w, h ->
            WidgetV7Charts.mark(canvas, w, h, mark,
                if (mark == WidgetMark.COIN_HAPPY) colors.green else colors.data, colors.line)
        }, size)

    private fun ranks(categories: List<WidgetV7Data.Category>, total: Double, count: Int,
                      percent: Boolean = false, dual: Boolean = false, narrow: Boolean = false): Node {
        val size = if (narrow) 10f else if (kind == WidgetV7Kind.GRAPH) minOf(fs, 14f) else fs
        val height = layout.textHeight(size, 600) + 10f
        return object : Node() {
            override fun place(box: WidgetBox) {
                val capacity = ((box.height + 5) / (height + 5)).toInt().coerceAtLeast(0)
                val entries = categories.take(minOf(count, capacity * if (dual) 2 else 1))
                val items = entries.map { category ->
                    val fraction = (category.value / total.coerceAtLeast(1.0)).coerceIn(0.0, 1.0)
                    val name = if (narrow && category.name == "Utilities") "Utility" else category.name
                    val caption = layout.text(name, size, colors.text)
                    val text = if (narrow) caption else {
                        var value = data.amount(category.value)
                        if (percent) value += " · ${(fraction * 100).roundToInt()}%"
                        val columnWidth = if (dual) (box.width - 12) / 2 else box.width
                        val valueWidth = minOf(columnWidth * .66f, layout.textWidth(value, size, 600) + 2)
                        layout.row(listOf(flex(caption),
                            layout.text(value, size, colors.text, 600, WidgetAlign.END, width = valueWidth)), 5f)
                    }
                    val bar = layout.drawing(height = 6f) { canvas, w, h ->
                        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = colors.surface2 }
                        canvas.drawRoundRect(0f, 0f, w, h, 6f, 6f, paint)
                        paint.color = category.colour
                        canvas.drawRoundRect(0f, 0f, (w * fraction).toFloat(), h, 6f, 6f, paint)
                    }
                    stack(listOf(text, bar))
                }
                val rows = if (dual) items.chunked(2).map { row ->
                    layout.row((if (row.size == 1) row + layout.drawing { _, _, _ -> } else row)
                        .map(::flex), 12f)
                } else items
                stack(rows, 5f, WidgetPack.EVENLY).place(box)
            }
        }
    }

    private fun graphBars(grouped: Boolean = false, labels: Boolean = false): Node {
        val out = if (grouped && filter == WidgetGraphFilter.INCOME) emptyList() else data.weekOut
        val incoming = if (grouped && filter != WidgetGraphFilter.EXPENSES) data.weekIn else emptyList()
        return layout.drawing(description = if (grouped) "Daily income and spending" else "Daily spending") { canvas, w, h ->
            WidgetV7Charts.bars(canvas, w, h, out, incoming, grouped, colors,
                if (labels) data.dayLabels else emptyList()) { data.axisAmount(it) }
        }
    }

    private fun week(vertical: Boolean = false): Node {
        val height = if (r < 3) 28f else minOf(if (boost && r == 3) 34f else 48f, (h * .17f).roundToInt().toFloat())
        val days = data.weekdays.mapIndexed { i, day ->
            val block = layout.drawing(width = if (vertical) 18f else 0f,
                height = if (vertical) 12f else height - 16f,
                description = "$day, ${if (data.activity[i] > 0) "logged" else "quiet"}") { canvas, w, h ->
                WidgetV7Charts.activity(canvas, w, h, data.activity[i] > 0, colors)
            }
            val caption = layout.text(day, 10f, colors.sub, align = WidgetAlign.CENTER)
            if (vertical) layout.row(listOf(block, caption), 7f) else flex(stack(listOf(block, caption)))
        }
        return if (vertical) stack(days, 5f) else layout.row(days, 4f, stretch = true)
    }

    private fun overview(): Node {
        fun net(title: String = if (slim) "Month net" else "Net · ${data.monthShort}", center: Boolean = false) =
            figure(title, data.left, center, exact = true)
        val also = data.alsoMonthNet
        return when {
            tiny || short && !wide -> center(listOf(net(center = true)))
            short -> layout.row(listOf(flex(net()), flex(
                if (also.isEmpty()) figure("Spent", data.spent) else label(also)
            )), gap)
            slim -> tile(buildList {
                add(net())
                add(if (also.isEmpty()) figure("Spent", data.spent, abbreviated = true) else label(also))
                if (r >= 3) add(figure("In", data.income, abbreviated = true))
                if (r == 4) add(label(data.monthShort))
            }, spread = true)
            r == 2 && wide && !boost -> split(
                tile(buildList {
                    add(net())
                    if (also.isNotEmpty()) add(label(also))
                    add(entry("Spent", data.amount(data.spent)))
                }, spread = true),
                stack(listOf(label("Top categories"), flex(
                    if (hidden || data.noMonth) center(listOf(label(if (hidden) "Amounts hidden" else "No transactions")))
                    else ranks(data.rank(WidgetGraphFilter.EXPENSES, overview = true), data.spent, 2)
                ))),
            )
            r == 2 -> tile(buildList {
                add(net())
                if (also.isNotEmpty()) add(label(also))
                add(rule(buildList {
                    if (!high && also.isEmpty()) add(entry(if (boost) "In" else "Income", data.amount(data.income)))
                    add(entry("Spent", data.amount(data.spent)))
                }))
            }, spread = true)
            else -> tile(buildList {
                add(net("Net · ${data.month}"))
                if (also.isNotEmpty()) add(label(also))
                add(rule(listOf(entry(if (boost) "In" else "Income", data.amount(data.income)),
                    entry(if (boost) "Out" else "Expenses", data.amount(data.spent)))))
                if (hidden || data.noMonth) add(flex(center(listOf(label(if (hidden) "Hidden" else "No data")))))
                else if (!boost) {
                    val count = if (r == 4) {
                        if (h < 320) 2 else if (compact) 3 else 4
                    } else if (h < 250) 1 else 2
                    add(flex(stack(listOf(label("Top categories"),
                        flex(ranks(data.rank(WidgetGraphFilter.EXPENSES, overview = true), data.spent, count, percent = wide))))))
                }
            }, spread = true)
        }
    }

    private fun commute(): Node {
        val route = data.commute
        val name = route.optString("name")
        val configured = name.isNotBlank()
        val status = when {
            hidden -> "Route hidden"
            configured -> name
            else -> "No saved route"
        }
        val verb = when {
            hidden -> "Open commutes"
            configured -> "Start journey"
            else -> "Choose route"
        }
        val method = route.optString("method")
        if (slim) return center(buildList {
            add(illustration(WidgetMark.ROUTE, if (short) 22f else 34f))
            if (!short) add(layout.wrappedText(if (configured) status else "Commute", head,
                colors.text, 600, 2, WidgetAlign.CENTER))
            add(strong(if (configured) "Start" else if (hidden) "Hidden" else "Choose", center = true))
        }, if (short) 3f else 6f)
        if (short) return layout.row(listOf(
            illustration(WidgetMark.ROUTE, 29f),
            flex(center(buildList {
                add(strong(if (configured) status else "Commute"))
                if (ih >= fs * 2.5f) add(label(if (configured) "Start" else verb))
            }, 2f)),
        ), 4f)

        val endpointHeight = layout.textHeight(fs, 600) + layout.textHeight(fs, 400) + 2f
        val details = configured && ih >= endpointHeight * (if (wide) 1 else 2) + 80f + 2 * layout.textHeight(fs, 400)
        val destination = route.optString("destination").ifBlank { name.substringAfter(" → ", "") }
        val origin = route.optString("origin").ifBlank { name.substringBefore(" → ", "") }
        val showEndpoints = details && origin.isNotBlank() && destination.isNotBlank()
        val subtitle = when {
            hidden -> "Open Favourite routes."
            configured -> method
            else -> "Choose a route in Favourite routes."
        }
        val summary = if (showEndpoints) {
            val endpoints = listOf(stack(listOf(label("From"), strong(origin)), 2f),
                stack(listOf(label("To"), strong(destination)), 2f))
            stack(buildList {
                add(if (wide) split(endpoints[0], endpoints[1]) else stack(endpoints, 8f))
                if (method.isNotBlank()) add(label(method))
                val room = ih - endpointHeight * (if (wide) 1 else 2) - 80f - 2 * layout.textHeight(fs, 400)
                val usual = route.optString("typical")
                val previous = route.optString("previous")
                if (usual.isNotBlank() && previous.isNotBlank() && wide && room >= endpointHeight + gap * 2) {
                    add(split(stack(listOf(label("Usual"), strong(usual)), 2f),
                        stack(listOf(label("Last time"), strong(previous)), 2f)))
                } else if (usual.isNotBlank() && room >= layout.textHeight(fs, 600) + gap) {
                    add(strong("Usual · $usual"))
                }
            }, gap)
        } else layout.row(listOf(illustration(WidgetMark.ROUTE, 32f),
            flex(stack(buildList {
                add(layout.wrappedText(status, head, colors.text, 600, if (ih < (if (high) 163f else 144f)) 1 else 2))
                if (subtitle.isNotBlank() && ih >= (if (boost) 178f else 168f) && !high) {
                    add(layout.wrappedText(subtitle, fs, colors.sub, 400, 2))
                }
            }, 4f))), gap)
        val button = ih >= (if (high) 121f else 110f)
        return if (button) tile(listOf(label("Commute"), flex(center(listOf(summary))), action(verb, open)))
        else center(listOf(summary, strong(verb)), 5f)
    }

    private fun budget(): Node {
        val plan = data.plan
        val remaining = runCatching { java.time.temporal.ChronoUnit.DAYS.between(
            java.time.LocalDate.now(), java.time.LocalDate.parse(plan.optString("until"))) }.getOrDefault(0L)
        val showButton = !slim && !short && ih >= (if (high) 109f else 91f)
        if (hidden || remaining <= 0L) {
            val status = when {
                hidden -> "Amounts hidden"
                plan.has("until") -> "Budget period ended"
                else -> "No budget data"
            }
            val body = listOf(label(if (slim || short) "Budget" else "Everyday money"),
                heading(if (slim) if (hidden) "•••" else "Open" else if (short) "Open plan" else status))
            return if (showButton) tile(listOf(flex(center(body)), action("Open money plan", open))) else center(body, if (short) 2f else gap)
        }
        val unit = plan.optString("unit")
        val amount = stack(listOf(label(if (slim || short) "Everyday" else "Everyday · $unit"),
            number(plan.optDouble("everyday", 0.0), abbreviated = false, center = false, exact = true)),
            if (short) 2f else 4f)
        val categories = plan.optJSONArray("categories")
        val progress = plan.optInt("used", -1)
        val days = if (remaining == 1L) "1 day left" else "$remaining days left"
        if (short) return if (wide) split(center(listOf(amount)), center(listOf(label(days)))) else center(listOf(amount))
        if (slim) return center(buildList {
            add(amount); add(label(days))
            if (progress >= 0 && r >= 3) add(label("$progress% used"))
        })

        fun budgetEntry(title: String, value: Double) = entry(title,
            data.amount(value, exact = true), data.amount(value, compact = true))
        val summary = stack(listOf(amount, label(days)), 3f)
        val commitments = stack(listOf(budgetEntry("Bills", plan.optDouble("bills", 0.0)),
            budgetEntry("Savings", plan.optDouble("savings", 0.0))), 4f)
        val hasCategories = (categories?.length() ?: 0) > 0
        val detail = if (hasCategories) {
            val count = if (r == 4 && !boost) 4 else if (r >= 3 && !high) 2 else 1
            stack(buildList {
                add(label(if (wide || r >= 3) "Category balances" else "Categories"))
                for (i in 0 until minOf(categories?.length() ?: 0, count)) {
                    val category = categories?.optJSONObject(i) ?: continue
                    add(budgetEntry(category.optString("name"), category.optDouble("left", 0.0)))
                }
            }, 4f)
        } else stack(listOf(label("No category budgets"), strong("Open money plan")), 4f)
        if (r == 2 && wide) return split(center(buildList {
            add(summary)
            if (progress >= 0 && ih >= (if (high) 126f else 105f)) add(label("$progress% used"))
            else if (progress < 0 && ih >= (if (high) 156f else if (boost) 142f else 118f)) add(commitments)
        }),
            center(listOf(if (hasCategories) detail else if (progress >= 0) commitments else detail)))
        if (r == 2) return center(buildList {
            add(summary)
            if (ih >= (if (high) 157f else if (boost) 145f else 112f)) add(rule(listOf(if (hasCategories) detail else commitments)))
        }, 6f)

        return tile(buildList {
            add(if (wide) split(summary, commitments) else summary)
            if (!wide && ih >= (if (high) 258f else if (boost) 237f else 213f)) add(rule(listOf(commitments)))
            if (progress >= 0 && (!high || wide) && (wide || r == 4 || !boost)) add(label("$progress% of category budgets used"))
            if (hasCategories) add(rule(listOf(detail)))
            else if (showButton && (wide || ih >= (if (high) 284f else 248f))) add(flex(center(listOf(label("No category budgets")))))
            if (showButton && !hasCategories) add(action("Open money plan", open))
        }, spread = true)
    }

    private fun money(): Node {
        val title = if (slim || short || boost) "Balance" else "All-time balance"
        fun balance(center: Boolean = false) =
            figure(title, data.balance, center, numberFirst = true, exact = true)
        val also = data.alsoTotalBalance
        val show = !hidden && data.weekOut.any { it > 0 }
        return when {
            tiny || short && !wide -> center(listOf(balance(center = true)))
            short -> layout.row(buildList {
                add(flex(center(listOf(balance()))))
                if (also.isNotEmpty()) add(flex(label(also)))
                else if (c == 4 && !boost && show) add(flex(graphBars()))
            }, gap, stretch = true)
            slim -> {
                val items = buildList {
                    add(balance(center = r == 2))
                    if (also.isNotEmpty()) add(label(also, center = r == 2))
                    if (r >= 3 && show && !boost) add(flex(graphBars()))
                    if (r == 4) add(action("Log", log))
                }
                if (r == 2) center(items) else tile(items, spread = true)
            }
            else -> tile(buildList {
                add(balance())
                if (also.isNotEmpty()) add(label(also))
                if (!hidden && (!high || also.isEmpty()) && (r >= 3 || also.isEmpty() || wide)) {
                    val daily = data.amount(data.dailyAverage, exact = true)
                    if (c == 2 && r == 2 && high && show && ih >= 5.5f * fs) {
                        add(stack(listOf(label("Per day"), object : Node(height = layout.textHeight(fs, 600)) {
                            override fun place(box: WidgetBox) = fitted(daily,
                                data.amount(data.dailyAverage, compact = true), fs, colors.text, 600, WidgetAlign.START, box)
                        }), 2f))
                    } else {
                        add(entry("Per day", daily, data.amount(data.dailyAverage, compact = true)))
                    }
                }
                if (r >= 3) add(rule(listOf(entry("In", data.amount(data.income)), entry("Out", data.amount(data.spent)))))
                if (show && !high) {
                    add(flex(if (r == 2) graphBars(labels = true)
                        else stack(listOf(label("Daily spending"), flex(graphBars(labels = true))))))
                } else if (hidden || !show) {
                    add(flex(center(listOf(label(if (hidden) "Amounts hidden" else "No spending")))))
                }
                if (r == 4) add(action(if (c == 2 || iw < 175) "Add" else "Add transaction", log))
            })
        }
    }

    private fun nudge(): Node {
        val off = data.nudgesOff
        val idle = data.idle
        val status = if (off) "Nudges off" else if (idle) "Log today" else "Logged today"
        val face = illustration(if (off || idle) WidgetMark.COIN_CALM else WidgetMark.COIN_HAPPY)
        tileAction = log
        return when {
            tiny -> center(listOf(face, label(if (off) "Off" else if (idle) "Log" else "Logged", center = true)))
            short -> layout.row(buildList {
                add(face)
                add(flex(stack(buildList {
                    add(strong(status))
                    if (wide && !high && !off) add(label(if (idle) "Add an entry" else "Tap to log"))
                })))
                if (c == 4 && !boost) add(action("Log", log))
            }, gap)
            slim -> center(buildList {
                add(face)
                add(layout.wrappedText(status, head, colors.text, 600, 2, WidgetAlign.CENTER))
                if (r >= 3 && !boost && !off) add(flex(center(buildList {
                    add(label(if (idle) "No entry yet" else if (iw < 72) "Entry saved" else "Today’s entry saved", center = true))
                    if (r == 4 && h >= 304) add(week(vertical = true))
                })))
                if (r >= 3) add(action("Log", log))
            })
            else -> {
                val message = when {
                    off || boost || c == 2 -> status
                    idle -> "No entry today"
                    else -> "Logged today"
                }
                tile(buildList {
                    add(layout.row(listOf(face, flex(if (r == 2 && c == 2) strong(status)
                        else layout.wrappedText(message,
                            when {
                                r == 2 && h >= 155 && !boost -> minOf(head, 17f)
                                r == 4 && c == 3 && w < 230 -> minOf(head, 19f)
                                else -> head
                            },
                            colors.text, 600, if (r >= 3 && !boost) 3 else 2))), gap))
                    if (!off && r == 2 && h >= 155 && !boost) add(week())
                    if (!off && r >= 3) add(flex(center(listOf(label("Logged · Last 7 days"), week()))))
                    if (!off && r == 4 && !high) add(rule(buildList {
                        add(entry("Days logged", "${data.daysLogged} / 7"))
                        if (!hidden) add(entry("Spent this week", data.amount(data.weekSpent)))
                        if (wide && !boost) add(entry("Last entry", data.lastEntry))
                    }))
                    add(action("Log now", log))
                }, spread = true)
            }
        }
    }

    private fun journey(): Node {
        val trip = data.journeyId != null
        val status = if (!trip) "No trip" else if (data.planned) "Planned" else "On trip"
        val route = illustration(WidgetMark.ROUTE,
            if (!slim && (!trip && r == 2 && boost || r == 3 && boost)) 25f else icon)
        val verb = if (trip) "Open" else "Start"
        fun elapsed(size: Float = num) = strong(data.elapsed, size = size)
        return when {
            tiny -> center(listOf(route, label(status, center = true)))
            short -> layout.row(buildList {
                add(route)
                add(flex(stack(buildList {
                    add(strong(if (trip) data.tripStatus else "No journey"))
                    if (!boost || wide) add(label(when {
                        !trip -> "Tap to start"
                        boost || data.planned -> data.elapsed
                        else -> "${data.elapsed} elapsed"
                    }))
                })))
                if (c == 4 && !boost) add(action(verb, open))
            }, gap)
            slim -> center(buildList {
                add(route); add(heading(status, center = true))
                if (trip && !(high && r == 2)) add(strong(if (high && iw < 56) data.elapsed.substringBefore(' ') else data.elapsed, true))
                if (r >= 3 && !high) add(action(verb, open))
            })
            !trip -> tile(listOf(flex(center(listOf(layout.row(listOf(
                illustration(WidgetMark.ROUTE, if (r >= 3) 36f else 26f),
                flex(heading("No active journey")),
            ), gap)))), action(if (c == 2 && high) verb else "$verb journey", open)), spread = true)
            r == 2 && wide && !boost -> split(
                tile(listOf(label(data.tripStatus), elapsed(if (c == 3) 21f else num),
                    label(if (data.planned) "Departure" else "Elapsed")), spread = true),
                tile(listOf(label("Destination"), strong(data.destination),
                    action(if (c == 3) verb else "$verb journey", open)), spread = true),
            )
            else -> {
                val facts = stack(listOf(label(data.tripStatus), elapsed()))
                tile(buildList {
                    add(if (r == 2) facts else layout.row(listOf(route, flex(facts)), gap))
                    if (r >= 3) add(flex(center(listOf(label("Destination"), heading(data.destination),
                        layout.drawing(height = 8f) { canvas, w, h ->
                            WidgetV7Charts.mark(canvas, w, h, WidgetMark.PROGRESS, colors.data, colors.line)
                        }))))
                    if (r >= 3 && !hidden && !high && (r == 4 || h >= (if (boost) 250 else 240) || !boost && c == 2)) {
                        add(rule(listOf(entry(if (c == 2) "Spent" else "Trip spending",
                            data.amount(data.tripSpent, currency = c >= 3)))))
                    }
                    add(action(if (c == 2 && boost) verb else "$verb journey", open))
                }, spread = true)
            }
        }
    }

    private fun graph(): Node {
        val names = listOf("Categories", "Daily in / out", "Balance", "Heatmap")
        val shortNames = listOf("Spend", "Daily", "Balance", "Days")
        val longNames = listOf("Where did it go?", "Daily in / out", "Running balance", "Spending days")
        val noData = when (graphPage) {
            0 -> data.rank(filter).isEmpty()
            1 -> (filter == WidgetGraphFilter.INCOME || data.weekOut.none { it > 0 }) &&
                (filter == WidgetGraphFilter.EXPENSES || data.weekIn.none { it > 0 })
            2 -> data.running.size < 2
            else -> data.spending.none { it > 0 }
        }
        if (slim || short || boost && r == 2 || ih < 86) {
            tileAction = flip(1)
            val duplicate = when {
                hidden -> "•••"
                noData -> "No data"
                graphPage == 1 -> if (slim) "7 days" else "Last 7 days"
                graphPage == 3 -> data.calendarMonth
                else -> null
            }
            return center(buildList {
                add(label(if (slim) shortNames[graphPage] else names[graphPage], center = true))
                add(if (duplicate != null) strong(duplicate, center = true)
                    else number(if (graphPage == 0) data.total(filter) else data.running.lastOrNull() ?: data.balance,
                        slim, center = true))
                if (!short) add(label("${graphPage + 1} / 4 · Next", center = true))
                if (slim && r >= 3 && !hidden && !noData && !boost) add(flex(graphBody(narrow = true)))
            }, if (short) 2f else gap)
        }

        tileAction = null
        val visibleFilter = r == 4 && wide && !boost && graphPage <= 1
        fun navigation(description: String, direction: Int) = layout.button(
            "", 20f, colors.text, Color.TRANSPARENT, colors.line, 12f, flip(direction), description, chevron = direction,
        )
        return tile(buildList {
            add(strong(if (wide) longNames[graphPage] else names[graphPage]))
            if (visibleFilter) add(layout.row(WidgetGraphFilter.entries.map { option ->
                val label = option.name.lowercase().replaceFirstChar(Char::uppercase)
                flex(layout.button(label, 11f, if (filter == option) colors.onPrimary else colors.text,
                    if (filter == option) colors.primary else Color.TRANSPARENT,
                    if (filter == option) colors.primary else colors.line, 99f,
                    setFilter(option), "$label${if (filter == option) ", selected" else ""}"))
            }, 4f))
            val emptyLabel = when (graphPage) {
                0 -> "No ${if (filter == WidgetGraphFilter.ALL) "transactions" else filter.name.lowercase()} this month"
                1 -> "No entries in this period"
                2 -> "No balance history"
                else -> "No spending this month"
            }
            add(flex(if (hidden || noData) center(listOf(label(if (hidden) "Amounts hidden" else emptyLabel, true)))
                else graphBody()))
            add(layout.row(listOf(navigation("Previous chart", -1),
                flex(layout.text("${graphPage + 1} of 4", 10f, colors.sub, align = WidgetAlign.CENTER)),
                navigation("Next chart", 1)), 4f))
        })
    }

    private fun graphBody(narrow: Boolean = false): Node = when (graphPage) {
        0 -> ranks(data.rank(if (narrow) WidgetGraphFilter.EXPENSES else filter, overview = narrow),
            data.total(if (narrow) WidgetGraphFilter.EXPENSES else filter),
            when {
                narrow -> 4
                r == 2 && c != 4 -> 2
                r >= 3 -> 8
                else -> 4
            },
            percent = !narrow && wide && !boost && r >= 3,
            dual = !narrow && r == 2 && c == 4 && h >= 155 && !boost, narrow = narrow)
        1 -> if (narrow || ih < 113f) graphBars(grouped = true, labels = !narrow) else stack(listOf(
            layout.row(buildList {
                if (filter != WidgetGraphFilter.INCOME) add(legend("Out", colors.data))
                if (filter != WidgetGraphFilter.EXPENSES) add(legend("In", colors.green))
                if (wide) add(layout.text("Last 7 days", 10f, colors.sub))
            }, 8f), flex(graphBars(grouped = true, labels = true))), 4f)
        2 -> {
            val range = (data.running.maxOrNull() ?: 0.0) - (data.running.minOrNull() ?: 0.0)
            val last = data.running.lastOrNull() ?: data.balance
            val chart = layout.drawing(description = "Running balance, latest ${data.amount(last, exact = true)}") { canvas, w, h ->
                WidgetV7Charts.balance(canvas, w, h, data.running, colors) { data.axisAmount(it, compact = range >= 1000) }
            }
            val (from, to) = data.balanceDates
            if (narrow) chart else stack(buildList {
                add(flex(chart))
                if (ih >= 112f) add(layout.row(listOf(flex(layout.text(from, 10f, colors.sub)),
                    layout.text(to, 10f, colors.sub)), 4f))
                if (r >= 3) add(entry("Latest", data.amount(last, exact = true), data.amount(last, compact = true)))
            }, 4f)
        }
        else -> {
            val chart = layout.drawing(description = "${data.calendarMonth} spending by day. Spending scale from low to high.") { canvas, w, h ->
                WidgetV7Charts.heat(canvas, w, h, data.spending, data.heatOffset, data.heatWeekdays, colors)
            }
            if (narrow || ih < 112f) chart else stack(listOf(flex(chart),
                layout.row(listOf(
                    flex(layout.text(data.calendarMonth, 10f, colors.sub)),
                    legend("Low", WidgetV7Colours.blend(colors.surface2, colors.heat, .22f)),
                    legend("High", colors.heat)), 6f)), 3f)
        }
    }

    private fun legend(value: String, colour: Int) = layout.row(listOf(
        layout.drawing(width = 9f, height = 9f) { canvas, w, h ->
            canvas.drawRoundRect(0f, 0f, w, h, 2f, 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = colour })
        }, layout.text(value, 10f, colors.sub)), 3f)
}
