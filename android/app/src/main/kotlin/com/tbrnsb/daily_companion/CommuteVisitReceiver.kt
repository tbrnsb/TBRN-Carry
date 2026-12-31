package com.tbrnsb.daily_companion

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import com.google.android.gms.location.Geofence
import com.google.android.gms.location.GeofencingEvent
import com.google.android.gms.location.GeofencingRequest
import com.google.android.gms.location.LocationServices
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

internal object CommuteBridge {
    private const val ACTION_TRANSITION = "com.tbrnsb.daily_companion.COMMUTE_TRANSITION"
    private const val PREFERENCES = "commute_place_events"
    private const val CONFIGURATION = "configuration"
    private const val VISITS = "visits"
    private const val HOME_AT = "pending_home_at"
    private const val INSIDE_HOME = "inside_home"
    private const val VISIT_CHANNEL = "commute_visits"
    private const val HOME_ID = 731051
    private const val SUGGESTION_ID = 731052
    private const val MINUTE = 60_000L
    private const val DAY = 24 * 60 * MINUTE
    private const val WEEK = 7 * DAY

    private var registeredPlaces: String? = null
    private var activityForeground = false
    private var attachedMessenger: BinaryMessenger? = null
    private var channel: MethodChannel? = null

    fun attach(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        attachedMessenger = messenger
        val bridge = MethodChannel(messenger, "com.tbrnsb.daily_companion/commutes")
        channel = bridge
        bridge.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "configure" -> {
                            val next = JSONObject(call.arguments as? String ?: "{}")
                            configure(app, next) { result.success(it) }
                        }
                        "visits" -> {
                            val visits = readVisits(app)
                            if (activityForeground) {
                                app.getSystemService(NotificationManager::class.java).cancel(SUGGESTION_ID)
                            }
                            result.success(visits.toString())
                        }
                        "ackSuggestion" -> {
                            app.getSystemService(NotificationManager::class.java).cancel(SUGGESTION_ID)
                            result.success(null)
                        }
                        "clearVisits" -> {
                            preferences(app).edit().remove(VISITS).remove(HOME_AT).commit()
                            app.getSystemService(NotificationManager::class.java).cancel(HOME_ID)
                            app.getSystemService(NotificationManager::class.java).cancel(SUGGESTION_ID)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("commute", "Commute detection is unavailable", null)
                }
            }
    }

    fun foreground(visible: Boolean) {
        activityForeground = visible
    }

    fun detach(messenger: BinaryMessenger) {
        if (attachedMessenger !== messenger) return
        channel?.setMethodCallHandler(null)
        channel = null
        attachedMessenger = null
    }

    private fun eventsChanged() {
        channel?.invokeMethod("eventsChanged", null)
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    private fun configuration(context: Context) = JSONObject(
        preferences(context).getString(CONFIGURATION, "{}") ?: "{}",
    )

    private fun objects(array: JSONArray?): List<JSONObject> =
        if (array == null) emptyList() else (0 until array.length()).mapNotNull(array::optJSONObject)

    private fun placedEvents(configuration: JSONObject): Set<String> =
        objects(configuration.optJSONArray("places")).filter { it.optBoolean("events") }
            .map { it.optString("id") }.toSet()

    private fun permission(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED &&
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                context.checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
                    PackageManager.PERMISSION_GRANTED)

    private fun configure(context: Context, next: JSONObject, done: (String) -> Unit) {
        val previous = configuration(context)
        val prefs = preferences(context)
        val nextEvents = placedEvents(next)
        val edit = prefs.edit().putString(CONFIGURATION, next.toString())
        if (nextEvents != placedEvents(previous)) {
            val retained = objects(readVisits(context)).filter { it.optString("placeId") in nextEvents }
            edit.putString(VISITS, JSONArray(retained).toString())
            context.getSystemService(NotificationManager::class.java).cancel(SUGGESTION_ID)
        }
        if (previous.has("home") || prefs.contains(HOME_AT)) {
            edit.remove(INSIDE_HOME).remove(HOME_AT)
            context.getSystemService(NotificationManager::class.java).cancel(HOME_ID)
        }
        // The receiver checks this persisted configuration before using any event,
        // including transitions queued just before the user switched detection off.
        edit.commit()
        register(context, next, done)
    }

    @Suppress("MissingPermission")
    private fun register(context: Context, config: JSONObject, done: (String) -> Unit) {
        val places = objects(config.optJSONArray("places"))
        if (places.isEmpty() && registeredPlaces == "off") {
            done("off")
            return
        }
        val flag = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val transition = PendingIntent.getBroadcast(
            context,
            73105,
            Intent(context, CommuteVisitReceiver::class.java).setAction(ACTION_TRANSITION),
            PendingIntent.FLAG_UPDATE_CURRENT or flag,
        )
        val client = LocationServices.getGeofencingClient(context)
        if (places.isEmpty() || !permission(context) || places.size > 100) {
            registeredPlaces = if (places.isEmpty()) "off" else null
            client.removeGeofences(transition).addOnCompleteListener {
                done(when {
                    places.isEmpty() -> "off"
                    places.size > 100 -> "limit"
                    else -> "permission"
                })
            }
            return
        }
        val signature = config.optJSONArray("places").toString()
        if (signature == registeredPlaces) {
            done("active")
            return
        }
        val geofences = places.map { row ->
            Geofence.Builder()
                .setRequestId(row.getString("id"))
                .setCircularRegion(row.getDouble("lat"), row.getDouble("lng"), row.getDouble("radius").toFloat())
                .setTransitionTypes(Geofence.GEOFENCE_TRANSITION_ENTER or Geofence.GEOFENCE_TRANSITION_EXIT)
                .setNotificationResponsiveness(60_000)
                .setExpirationDuration(Geofence.NEVER_EXPIRE)
                .build()
        }
        val request = GeofencingRequest.Builder()
            .setInitialTrigger(0)
            .addGeofences(geofences)
            .build()
        client.removeGeofences(transition).addOnCompleteListener {
            if (configuration(context).optJSONArray("places").toString() != signature) {
                done("off")
                return@addOnCompleteListener
            }
            try {
                client.addGeofences(request, transition).addOnCompleteListener { result ->
                    registeredPlaces = if (result.isSuccessful) signature else null
                    done(if (result.isSuccessful) "active" else "unavailable")
                }
            } catch (_: SecurityException) {
                done("permission")
            }
        }
    }

    private fun readVisits(context: Context): JSONArray {
        val prefs = preferences(context)
        val encoded = prefs.getString(VISITS, "[]") ?: "[]"
        val now = System.currentTimeMillis()
        val kept = JSONArray(objects(JSONArray(encoded)).filter {
            it.optLong("at") in (now - WEEK)..now
        })
        if (kept.toString() != encoded) prefs.edit().putString(VISITS, kept.toString()).commit()
        return kept
    }

    fun restore(context: Context, done: () -> Unit) {
        try {
            registeredPlaces = null
            // An older installation may have registered a home-only fence.
            val next = configuration(context)
            next.remove("home")
            next.put("places", JSONArray(objects(next.optJSONArray("places")).filter { it.optBoolean("events") }))
            configure(context, next) { done() }
        } catch (_: Exception) {
            done()
        }
    }

    fun receive(context: Context, intent: Intent) {
        if (intent.action != ACTION_TRANSITION || !permission(context)) return
        val event = GeofencingEvent.fromIntent(intent) ?: return
        if (event.hasError()) {
            registeredPlaces = null
            return
        }
        val entered = when (event.geofenceTransition) {
            Geofence.GEOFENCE_TRANSITION_ENTER -> true
            Geofence.GEOFENCE_TRANSITION_EXIT -> false
            else -> return
        }
        val config = configuration(context)
        val prefs = preferences(context)
        val tracked = placedEvents(config)
        val active = config.optBoolean("active")
        val now = System.currentTimeMillis()
        val at = event.triggeringLocation?.time?.takeIf { it in (now - 10 * MINUTE)..now } ?: now
        val rows = objects(readVisits(context)).toMutableList()
        var suggest = false
        for (fence in event.triggeringGeofences.orEmpty()) {
            val id = fence.requestId
            if (id !in tracked || active) continue
            // Suppress a repeated report of the same boundary transition.
            val last = rows.lastOrNull { it.optString("placeId") == id }
            if (last != null && last.optBoolean("entered") == entered &&
                at - last.optLong("at") in 0..(3 * MINUTE)) continue
            val left = rows.lastOrNull()
            if (entered && left != null && !left.optBoolean("entered") &&
                left.optString("placeId") in tracked && left.optString("placeId") != id &&
                (at - left.optLong("at")) in (3 * MINUTE)..(4 * 60 * MINUTE)) {
                suggest = true
            }
            rows.add(JSONObject().put("placeId", id).put("at", at).put("entered", entered))
        }
        prefs.edit().putString(VISITS, JSONArray(rows.sortedBy { it.optLong("at") }.takeLast(512)).toString()).commit()
        if (suggest && !activityForeground) {
            post(context, SUGGESTION_ID, "Possible journey", "Review an estimated trip")
        }
        eventsChanged()
    }

    @Suppress("MissingPermission")
    private fun post(context: Context, id: Int, title: String, text: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        val uri = Uri.parse("dailycompanion://commutes").buildUpon()
        val launch = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, uri.build())
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(
                VISIT_CHANNEL, "Commute visits", NotificationManager.IMPORTANCE_DEFAULT,
            ))
            Notification.Builder(context, VISIT_CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        manager.notify(id, builder.setSmallIcon(R.drawable.ic_stat_journey)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(launch)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .build())
    }
}

class CommuteVisitReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            val pending = goAsync()
            CommuteBridge.restore(context.applicationContext) { pending.finish() }
        } else {
            CommuteBridge.receive(context, intent)
        }
    }
}
