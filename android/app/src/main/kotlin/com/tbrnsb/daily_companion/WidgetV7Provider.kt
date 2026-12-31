package com.tbrnsb.daily_companion

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONObject

/** Shares lifecycle and data plumbing across the five existing provider components. */
abstract class WidgetV7Provider(private val kind: WidgetV7Kind) : HomeWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray, widgetData: SharedPreferences) {
        val snapshot = snapshot(widgetData)
        for (id in ids) render(context, manager, id, manager.getAppWidgetOptions(id), widgetData, snapshot)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        super.onAppWidgetOptionsChanged(context, manager, id, options)
        val prefs = prefs(context)
        render(context, manager, id, options, prefs, snapshot(prefs))
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (kind != WidgetV7Kind.GRAPH || intent.action != GRAPH_CONTROL) {
            super.onReceive(context, intent)
            return
        }
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val manager = AppWidgetManager.getInstance(context)
        if (manager.getAppWidgetInfo(id)?.provider != ComponentName(context, javaClass)) return
        val prefs = prefs(context)
        val page = intent.getIntExtra("page", -1)
        val selected = WidgetGraphFilter.entries.firstOrNull { it.name == intent.getStringExtra("filter") }
        val edit = prefs.edit()
        if (page in 0..3) edit.putInt(pageKey(id), page)
        if (selected != null) edit.putString(filterKey(id), selected.name)
        edit.apply()
        render(context, manager, id, manager.getAppWidgetOptions(id), prefs, snapshot(prefs))
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        super.onDeleted(context, ids)
        if (kind == WidgetV7Kind.GRAPH) {
            val edit = prefs(context).edit()
            for (id in ids) edit.remove(pageKey(id)).remove(filterKey(id))
            edit.apply()
        }
    }

    private fun render(context: Context, manager: AppWidgetManager, id: Int, options: Bundle,
                       prefs: SharedPreferences, snapshot: JSONObject) {
        val page = prefs.getInt(pageKey(id), 0).coerceIn(0, 3)
        val filter = WidgetGraphFilter.entries.firstOrNull { it.name == prefs.getString(filterKey(id), null) }
        manager.updateAppWidget(id, buildViews(context, id, options, snapshot, page, filter))
    }

    internal fun buildViews(
        context: Context, id: Int, options: Bundle, snapshot: JSONObject,
        page: Int, filter: WidgetGraphFilter? = null,
    ): RemoteViews {
        val style = snapshot.optJSONObject("styles")?.optJSONObject(kind.name.lowercase(java.util.Locale.ROOT))
        val palette = if (style?.has("widgetPalette") == true) style else snapshot
        val data = WidgetV7Data(snapshot, WidgetV7Colours(context, palette), style)
        fun link(route: String) = HomeWidgetLaunchIntent.getActivity(
            context, MainActivity::class.java, Uri.parse("dailycompanion://$route"),
        )
        val open = link(when (kind) {
            WidgetV7Kind.OVERVIEW -> "overview"
            WidgetV7Kind.BUDGET -> "plan"
            WidgetV7Kind.COMMUTE -> data.commute.optString("id").takeIf { it.isNotBlank() }
                ?.let { "commutes/start/${Uri.encode(it)}" } ?: "commutes"
            WidgetV7Kind.JOURNEY -> data.journeyId?.let { "journey/${Uri.encode(it)}" } ?: "start-journey"
            else -> "transactions"
        })
        val log = link("add-expense")

        val boards = WidgetFootprint.reported(options, kind).associateWith { size ->
            WidgetV7Board(context, WidgetFootprint.from(size), kind, data, open, log, page, filter,
                flip = { direction ->
                    val next = (page + direction + 4) % 4
                    control(context, id, "page/$next") { putExtra("page", next) }
                },
                setFilter = { selected ->
                    control(context, id, "filter/${selected.name}") { putExtra("filter", selected.name) }
                },
            ).build()
        }
        return when {
            boards.size == 1 -> boards.values.first()
            Build.VERSION.SDK_INT >= 31 -> RemoteViews(boards)
            else -> RemoteViews(boards.values.last(), boards.values.first())
        }
    }

    private fun control(context: Context, id: Int, control: String, configure: Intent.() -> Unit): PendingIntent {
        val intent = Intent(context, javaClass)
            .setAction(GRAPH_CONTROL)
            .setData(Uri.parse("dailycompanion://widget-graph/$id/$control"))
            .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            .apply(configure)
        return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun snapshot(prefs: SharedPreferences): JSONObject =
        prefs.getString("snapshot", null)?.let { runCatching { JSONObject(it) }.getOrNull() } ?: JSONObject()

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)

    companion object {
        private const val GRAPH_CONTROL = "com.tbrnsb.daily_companion.WIDGET_GRAPH_CONTROL"
        private fun pageKey(id: Int) = "graph_page_$id"
        private fun filterKey(id: Int) = "graph_filter_$id"
    }
}
