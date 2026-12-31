package com.tbrnsb.daily_companion

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Widget deep links are delivered by home_widget's ActivityAware
 * NewIntentListener, which the plugin registers; this activity must not parse
 * them a second time.
 *
 * The one thing this class adds is widget PINNING. Android does not let an app
 * place a widget itself; it can ask the launcher to show its "add this widget?"
 * prompt. `requestPinAppWidget` is the supported way, and it is only available
 * from API 26, so the caller gets `false` and shows instructions otherwise.
 */
class MainActivity : FlutterActivity() {
    private var backup: BackupBridge? = null
    private var feedback: InteractionFeedback? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (backup?.onResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        backup = BackupBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        feedback = InteractionFeedback(this, flutterEngine.dartExecutor.binaryMessenger)

        CommuteBridge.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        ReceiptTextRecognition.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, JOURNEY_POSITIONS)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    JourneyLocationService.listen(
                        applicationContext, arguments as? String ?: "moving", events,
                    )
                }

                override fun onCancel(arguments: Any?) {
                    JourneyLocationService.cancel(applicationContext)
                }
            })
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "$JOURNEY_POSITIONS/control")
            .setMethodCallHandler { call, result ->
                if (call.method == "changeCadence") {
                    JourneyLocationService.changeCadence(call.arguments as? String ?: "moving")
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.tbrnsb.daily_companion/theme_icon",
        ).setMethodCallHandler { call, result ->
            if (call.method != "setLauncherIcon") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            // NEVER throws to Dart: the icon is cosmetic, and failing here must
            // not take down a boot path. Unknown or missing names fall back to
            // Solitude, the default the manifest starts on.
            try {
                setLauncherIcon(
                    palette = call.argument<String>("palette"),
                    fixedPalette = call.argument<String>("fixedPalette"),
                    mono = call.argument<Boolean>("mono") ?: false,
                )
                result.success(true)
            } catch (_: Exception) {
                result.success(false)
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.tbrnsb.daily_companion/journey_live",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    try {
                        JourneyLiveNotification.show(
                            context = this,
                            title = call.argument<String>("title") ?: "On the way",
                            body = call.argument<String>("body") ?: "",
                            shortText = call.argument<String>("shortText") ?: "",
                            startedAt = call.argument<Long>("startedAt") ?: System.currentTimeMillis(),
                            journeyId = call.argument<String>("journeyId") ?: "",
                            color = call.argument<Int>("color") ?: 0xFFA8ADB0.toInt(),
                        )
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "hide" -> {
                    try {
                        JourneyLiveNotification.hide(this)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.tbrnsb.daily_companion/widgets",
        ).setMethodCallHandler { call, result ->
            if (call.method != "requestPin") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                result.success(false)
                return@setMethodCallHandler
            }
            val provider = call.argument<String>("provider")
            if (provider.isNullOrBlank()) {
                result.success(false)
                return@setMethodCallHandler
            }
            try {
                val component = ComponentName(this, Class.forName(provider))
                val manager = getSystemService(AppWidgetManager::class.java)
                if (manager == null || !manager.isRequestPinAppWidgetSupported) {
                    result.success(false)
                } else {
                    result.success(manager.requestPinAppWidget(component, null, null))
                }
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        CommuteBridge.foreground(true)
    }

    override fun onPause() {
        CommuteBridge.foreground(false)
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        CommuteBridge.detach(flutterEngine.dartExecutor.binaryMessenger)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        backup?.close()
        backup = null
        feedback?.close()
        feedback = null
        ReceiptTextRecognition.detach(messenger)
        EventChannel(messenger, JOURNEY_POSITIONS).setStreamHandler(null)
        MethodChannel(messenger, "$JOURNEY_POSITIONS/control").setMethodCallHandler(null)
        JourneyLocationService.cancel(applicationContext)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * Points the launcher at one of the sixteen `<activity-alias>` entries and
     * hides the other fifteen, so the home screen shows exactly one icon.
     *
     * The palette is the effective one: a fixed palette (chosen when the icon
     * does not follow the theme) wins over the live palette, and an unknown or
     * missing name falls back to Gruvbox. `mono` picks the flat silhouette
     * alias. Dart sends `fixedPalette` only while the icon is NOT following the
     * theme, so `fixedPalette ?: palette` is the whole rule here.
     *
     * Order matters: ENABLE THE TARGET FIRST. Disabling the current alias
     * before enabling the new one leaves the app with no launcher entry for
     * that window, and some launchers drop a shortcut whose component briefly
     * disappeared. DONT_KILL_APP is required — the default would kill the
     * process we are answering the Dart call from.
     *
     * The legacy default (MainActivity carrying a MAIN/LAUNCHER filter) no
     * longer exists in the manifest. Do NOT disable MainActivity itself: it is
     * the `targetActivity` of every alias, and a disabled target makes all
     * sixteen aliases unlaunchable.
     *
     * Idempotent by construction — setting an already-set state is a no-op —
     * and safe to call on every palette change and every app start.
     */
    private fun setLauncherIcon(
        palette: String?,
        fixedPalette: String?,
        mono: Boolean,
    ) {
        val live = canonicalPalette(palette) ?: "Gruvbox"
        val effective = canonicalPalette(fixedPalette) ?: live
        val suffix = if (mono) "MonoIcon" else "Icon"

        val target = ComponentName(this, "$packageName.$effective$suffix")
        val manager = packageManager

        manager.setComponentEnabledSetting(
            target,
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )

        for (base in PALETTE_ALIASES) {
            for (candidate in listOf("${base}Icon", "${base}MonoIcon")) {
                if (candidate == "$effective$suffix") continue
                manager.setComponentEnabledSetting(
                    ComponentName(this, "$packageName.$candidate"),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }

    /** The manifest-cased palette for a raw name, or null if unrecognised. */
    private fun canonicalPalette(raw: String?): String? =
        when (raw?.trim()?.lowercase(Locale.US)) {
            "solitude" -> "Solitude"
            "catppuccin" -> "Catppuccin"
            "gruvbox" -> "Gruvbox"
            "dot" -> "Dot"
            "nord" -> "Nord"
            "tokyonight" -> "TokyoNight"
            "everforest" -> "Everforest"
            "rosepine" -> "RosePine"
            else -> null
        }

    private companion object {
        const val JOURNEY_POSITIONS = "com.tbrnsb.daily_companion/journey_positions"

        /** The eight palette bases; each has a colour and a mono alias. */
        val PALETTE_ALIASES = listOf(
            "Solitude",
            "Catppuccin",
            "Gruvbox",
            "Dot",
            "Nord",
            "TokyoNight",
            "Everforest",
            "RosePine",
        )
    }
}
