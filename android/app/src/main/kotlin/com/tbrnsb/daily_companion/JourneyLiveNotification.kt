package com.tbrnsb.daily_companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.net.Uri
import android.os.Build
import android.util.Log
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * The ongoing "journey in progress" card.
 *
 * Built here rather than through flutter_local_notifications because the
 * status-bar chip needs two builder flags the plugin does not expose:
 * `setShortCriticalText` and `setRequestPromotedOngoing` (Android 16). They are
 * called through reflection so the app still compiles and runs on API 35 and
 * older, where the chronometer is the visible timer.
 */
internal object JourneyLiveNotification {
    const val ID = 731001
    private const val CHANNEL = "journey_live"
    private const val TAG = "JourneyLiveNotification"

    fun show(
        context: Context,
        title: String,
        body: String,
        shortText: String,
        startedAt: Long,
        journeyId: String,
        color: Int,
    ) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL,
                "Journey in progress",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Elapsed time and packing progress for the journey you are on"
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            manager.createNotificationChannel(channel)
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        val launch = HomeWidgetLaunchIntent.getActivity(
            context,
            MainActivity::class.java,
            Uri.parse("dailycompanion://journey/$journeyId"),
        )

        builder
            .setSmallIcon(R.drawable.ic_stat_journey)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(launch)
            .setWhen(startedAt)
            .setShowWhen(true)
            .setUsesChronometer(true)
            .setOngoing(true)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setColor(color)

        // API 36: a promoted ongoing card and the text the status-bar chip
        // shows. Reflection keeps the build compatible with older SDKs.
        if (Build.VERSION.SDK_INT >= 36) {
            try {
                builder.javaClass
                    .getMethod("setShortCriticalText", String::class.java)
                    .invoke(builder, shortText)
            } catch (error: Throwable) {
                Log.d(TAG, "short critical text unavailable: ${error.message}")
            }
            try {
                builder.javaClass
                    .getMethod("setRequestPromotedOngoing", Boolean::class.javaPrimitiveType)
                    .invoke(builder, true)
            } catch (error: Throwable) {
                Log.d(TAG, "promoted ongoing unavailable: ${error.message}")
            }
        }

        manager.notify(ID, builder.build())
    }

    fun hide(context: Context) {
        context.getSystemService(NotificationManager::class.java)?.cancel(ID)
    }
}
