package com.tbrnsb.daily_companion

import android.appwidget.AppWidgetHostView
import android.appwidget.AppWidgetManager
import android.content.res.Configuration
import android.graphics.Rect
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.math.ceil
import kotlin.math.floor

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion = 31)
class GraphWidgetSizeTest {
    @Test
    fun dailyGraphGainsFiltersAndChartSpaceWhenHostResizes() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val widgetContext = context.createConfigurationContext(
            Configuration(context.resources.configuration).apply { fontScale = 1f }
        )
        val density = widgetContext.resources.displayMetrics.density
        val shortSize = SizeF(320f, 160f)
        val tallSize = SizeF(320f, 320f)
        val options = Bundle().apply {
            putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, arrayListOf(shortSize, tallSize))
        }
        val snapshot = JSONObject(
            """
            {
                "updatedAt": "2026-12-07T12:00:00",
                "monthSpent": 75, "monthIncome": 150,
                "graphDailyOut": [25, 40, 0, 0, 0, 0, 10],
                "graphDailyIn": [0, 0, 150, 0, 0, 0, 0]
            }
            """.trimIndent()
        )

        instrumentation.runOnMainSync {
            val host = AppWidgetHostView(widgetContext)
            host.updateAppWidget(TbrnGraphWidgetProvider().buildViews(widgetContext, 1, options, snapshot, page = 1))

            fun render(size: SizeF) {
                val width = ceil(size.width * density).toInt()
                val height = ceil(size.height * density).toInt()
                host.measure(
                    View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
                )
                host.layout(0, 0, width, height)
                val card = host.getChildAt(0)
                assertEquals(R.id.widget_v7_root, card.id)
                assertEquals(width, card.width)
                assertEquals(height, card.height)
            }

            fun bounds(view: View) = Rect().also {
                view.getDrawingRect(it)
                host.offsetDescendantRectToMyCoords(view, it)
                assertTrue("View has no visible area: ${view.contentDescription}", !it.isEmpty)
                assertTrue("View extends outside the widget: ${view.contentDescription}", Rect(0, 0, host.width, host.height).contains(it))
            }

            fun assertControl(label: String): Rect {
                val view = host.descendants().single { it.contentDescription == label }
                assertTrue("$label is not clickable", view.isClickable)
                return bounds(view).also {
                    assertTrue("$label is shorter than 44dp", it.height() >= floor(44 * density).toInt())
                }
            }

            fun assertDailyPage(): Rect {
                val text = host.descendants().filterIsInstance<TextView>().map { it.text.toString() }.toList()
                assertTrue("Daily page heading is missing", "Daily in / out" in text)
                assertTrue("Page indicator is missing", "2 of 4" in text)
                val chart = host.descendants().filterIsInstance<ImageView>()
                    .single { it.contentDescription == "Daily income and spending" }
                assertNotNull("The chart has no bitmap", chart.drawable)
                val chartBounds = bounds(chart)
                for (label in listOf("Previous chart", "Next chart")) {
                    assertTrue("$label overlaps the chart", assertControl(label).top >= chartBounds.bottom)
                }
                return chartBounds
            }

            render(shortSize)
            val shortChart = assertDailyPage()
            val filters = listOf("All, selected", "Expenses", "Income")
            assertTrue("The short card shows filters", host.descendants().none { it.contentDescription in filters })

            render(tallSize)
            val tallChart = assertDailyPage()
            assertTrue("The taller card did not grow the chart", tallChart.height() > shortChart.height())
            for (label in filters) {
                assertTrue("$label overlaps the chart", assertControl(label).bottom <= tallChart.top)
            }
        }
    }

    private fun View.descendants(): Sequence<View> = sequence {
        yield(this@descendants)
        if (this@descendants is ViewGroup) {
            for (index in 0 until childCount) yieldAll(getChildAt(index).descendants())
        }
    }
}
