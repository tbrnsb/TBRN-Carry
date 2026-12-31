package com.tbrnsb.daily_companion

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.Rect
import android.os.Bundle
import android.util.Log
import android.util.SizeF
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONObject
import kotlin.math.roundToInt

/** Temporary on-device evidence harness. It binds the installed providers through AppWidgetHost. */
class WidgetEvidenceActivity : Activity() {
    private lateinit var host: AppWidgetHost
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val snapshot = filesDir.resolve("v7-fixture.json").readText()
        val kind = intent.getStringExtra("kind") ?: "Overview"
        val cw = intent.getIntExtra("columns", 2)
        val ch = intent.getIntExtra("rows", 2)
        val width = cw * 80
        val height = ch * 80
        if (intent.getBooleanExtra("audit", false)) {
            setContentView(TextView(this).apply { text = "Auditing widgets…" })
            Thread { audit(JSONObject(snapshot)) }.start()
            return
        }
        getSharedPreferences("HomeWidgetPreferences", MODE_PRIVATE).edit().putString("snapshot", snapshot).commit()
        val manager = AppWidgetManager.getInstance(this)
        host = AppWidgetHost(this, 7106)
        host.deleteHost()
        val id = host.allocateAppWidgetId()
        val options = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, width)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, width)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, height)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, height)
            putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, arrayListOf(SizeF(width.toFloat(), height.toFloat())))
        }
        check(manager.bindAppWidgetIdIfAllowed(id, ComponentName(packageName, "$packageName.Tbrn${kind}WidgetProvider"), options))
        val view = host.createView(this, id, manager.getAppWidgetInfo(id))
        host.startListening()
        view.setPadding(0, 0, 0, 0)
        val display = LinearLayout(this).apply {
            gravity = Gravity.CENTER
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.rgb(225, 225, 225))
        }
        display.addView(TextView(this).apply {
            text = "$kind · $cw × $ch"
            gravity = Gravity.CENTER
            setTextColor(Color.BLACK)
            textSize = 15f
            setPadding(0, 0, 0, dp(10))
        })
        display.addView(view, LinearLayout.LayoutParams(dp(width), dp(height)))
        setContentView(display)
    }

    override fun onDestroy() {
        if (::host.isInitialized) host.stopListening()
        super.onDestroy()
    }

    private fun audit(normal: JSONObject) {
        val pending = PendingIntent.getActivity(this, 0, Intent(this, javaClass), PendingIntent.FLAG_IMMUTABLE)
        val quiet = JSONObject().apply {
            put("widgetPalette", normal.getJSONObject("widgetPalette"))
            put("updatedAt", normal.getString("updatedAt"))
        }
        val redacted = JSONObject(normal.toString()).apply { put("hideAmounts", true) }
        val results = mutableListOf<String>()
        for ((state, snapshot) in listOf("normal" to normal, "empty" to quiet, "private" to redacted)) {
            for (scale in listOf(1.0f, 1.3f, 1.6f)) {
                val scaled = createConfigurationContext(Configuration(resources.configuration).apply { fontScale = scale })
                val data = WidgetV7Data(snapshot, WidgetV7Colours(scaled, snapshot))
                for (kind in WidgetV7Kind.entries) for (width in 1..4) for (height in 1..4) {
                    for (page in 0..(if (kind == WidgetV7Kind.GRAPH) 3 else 0)) {
                        val size = WidgetFootprint.from(SizeF(width * 80f, height * 80f))
                        val frame = WidgetV7Board(scaled, size, kind, data, pending, pending, page,
                            null, { pending }, { pending }).build().apply(scaled, FrameLayout(scaled)) as ViewGroup
                        val w = dp(80 * width)
                        val h = dp(80 * height)
                        frame.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                            View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
                        frame.layout(0, 0, w, h)
                        val leaves = mutableListOf<Pair<Rect, TextView>>()
                        val prefix = "$kind ${width}x$height $state $scale page=$page"
                        for (childIndex in 0 until frame.childCount) {
                            val parent = frame.getChildAt(childIndex) as? ViewGroup ?: continue
                            val child = parent.getChildAt(0) as? TextView ?: continue
                            val rect = Rect(child.left, child.top, child.right, child.bottom)
                            if (!Rect(0, 0, w, h).contains(rect)) results.add("$prefix outside: ${child.text} $rect")
                            if (child.isClickable && (rect.width() < dp(44) - 1 || rect.height() < dp(44) - 1))
                                results.add("$prefix small control ${child.text} $rect")
                            if (child.layout != null && child.layout.height > rect.height())
                                results.add("$prefix text height ${child.text}: ${child.layout.height} > ${rect.height()}")
                            for ((previous, other) in leaves) {
                                if (Rect.intersects(previous, rect)) results.add("$prefix intersects ${child.text} and ${other.text}")
                            }
                            leaves.add(rect to child)
                        }
                    }
                }
            }
        }
        filesDir.resolve("v7-audit.log").writeText(results.joinToString("\n"))
        Log.i("WidgetEvidence", "1,152 Android layout variants checked. Failures: ${results.size}")
        runOnUiThread { setContentView(TextView(this).apply { text = "Android evidence: ${results.size} failures" }) }
    }

    private fun dp(value: Int) = (value * resources.displayMetrics.density).roundToInt()
}
