package com.tbrnsb.daily_companion

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * One foreground service for the route and its stop detector. Cadence changes
 * reconfigure the Android request without dropping foreground-service status.
 */
class JourneyLocationService : Service() {
    private val locations by lazy { requireNotNull(getSystemService(LocationManager::class.java)) }
    private var listener: LocationListener? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (sink == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        try {
            startForeground(NOTIFICATION_ID, createNotification())
            active = this
            requestPositions()
        } catch (error: Exception) {
            reportFailure(error)
        }
        return START_NOT_STICKY
    }

    @SuppressLint("MissingPermission")
    private fun requestPositions() {
        listener?.let(locations::removeUpdates)
        val next = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                if (active !== this@JourneyLocationService || listener !== this) return
                sink?.success(
                    mapOf(
                        "latitude" to location.latitude,
                        "longitude" to location.longitude,
                        "timestamp" to location.time,
                        "accuracy" to (if (location.hasAccuracy()) location.accuracy.toDouble() else 0.0),
                        "altitude" to location.altitude,
                        "speed" to (if (location.hasSpeed()) location.speed.toDouble() else -1.0),
                        "heading" to location.bearing.toDouble(),
                        "speed_accuracy" to
                            if (Build.VERSION.SDK_INT >= 26 && location.hasSpeedAccuracy()) {
                                location.speedAccuracyMetersPerSecond.toDouble()
                            } else {
                                0.0
                            },
                    ),
                )
            }

            override fun onProviderEnabled(provider: String) = Unit
            override fun onProviderDisabled(provider: String) = Unit
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
        }
        listener = next
        val hasFine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        val useFused = Build.VERSION.SDK_INT >= 31 &&
            locations.isProviderEnabled(LocationManager.FUSED_PROVIDER)
        if (Build.VERSION.SDK_INT >= 31 && useFused) {
            val quality = if (profile == "usual" || profile == "parked") {
                LocationRequest.QUALITY_BALANCED_POWER_ACCURACY
            } else {
                LocationRequest.QUALITY_HIGH_ACCURACY
            }
            val request = LocationRequest.Builder(interval())
                .setMinUpdateIntervalMillis(interval())
                .setQuality(quality)
                .build()
            locations.requestLocationUpdates(
                LocationManager.FUSED_PROVIDER, request, mainExecutor, next,
            )
            return
        }
        val provider = if (hasFine &&
            locations.isProviderEnabled(LocationManager.GPS_PROVIDER)
        ) {
            LocationManager.GPS_PROVIDER
        } else {
            LocationManager.NETWORK_PROVIDER
        }
        locations.requestLocationUpdates(provider, interval(), 0f, next, Looper.getMainLooper())
    }

    private fun createNotification(): Notification {
        val manager = requireNotNull(getSystemService(NotificationManager::class.java))
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Journey path", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val openApp = PendingIntent.getActivity(
            this,
            NOTIFICATION_ID,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return builder
            .setSmallIcon(R.drawable.ic_stat_journey)
            .setContentTitle("Journey location active")
            .setContentText("Tap to return to TBRN Carry.")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openApp)
            .build()
    }

    private fun reportFailure(error: Exception) {
        val events = sink
        sink = null
        if (active === this) active = null
        events?.error("journey_location", error.message ?: "Location unavailable", null)
        stopSelf()
    }

    override fun onDestroy() {
        listener?.let(locations::removeUpdates)
        listener = null
        if (active === this) {
            active = null
            val events = sink
            sink = null
            events?.endOfStream()
        }
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "journey_path"
        private const val NOTIFICATION_ID = 5821
        private var sink: EventChannel.EventSink? = null
        private var active: JourneyLocationService? = null
        private var profile = "moving"

        private fun interval() = when (profile) {
            "usual" -> 120_000L
            "nearby" -> 15_000L
            "parked", "stationary" -> 25_000L
            else -> 5_000L
        }

        fun listen(context: Context, mode: String, events: EventChannel.EventSink) {
            profile = mode
            sink = events
            try {
                val intent = Intent(context, JourneyLocationService::class.java)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (error: Exception) {
                sink = null
                events.error("journey_location", error.message ?: "Location unavailable", null)
            }
        }

        fun changeCadence(mode: String) {
            // An unchanged profile re-registers a request whose fixes went quiet.
            profile = mode
            val service = active ?: return
            try {
                service.requestPositions()
            } catch (error: Exception) {
                service.reportFailure(error)
            }
        }

        fun cancel(context: Context) {
            sink = null
            active = null
            context.stopService(Intent(context, JourneyLocationService::class.java))
        }
    }
}
