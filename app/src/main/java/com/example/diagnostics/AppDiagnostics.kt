package com.example.diagnostics

import android.app.Activity
import android.app.ActivityManager
import android.app.Application
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.view.FrameMetrics
import android.view.Window
import androidx.core.content.ContextCompat

internal object AppDiagnostics {
    fun install(app: Application) {
        if (!Diagnostics.enabled) return
        Diagnostics.initialize(app)
        val start = SystemClock.elapsedRealtime()
        val startup = Diagnostics.id()
        Diagnostics.measure(DiagnosticChannel.APP, "QuickiesApplication.onCreate", "process start", startup)
        if (Build.VERSION.SDK_INT >= 30) {
            Thread({
                runCatching {
                    val info = app.getSystemService(ActivityManager::class.java).getHistoricalProcessExitReasons(app.packageName, 0, 1).firstOrNull()
                    if (info != null) Diagnostics.event(DiagnosticChannel.APP, "ActivityManager.processExit",
                        "previousPid=${info.pid} exitTimeMs=${info.timestamp} reason=${info.reason} status=${info.status} pssKiB=${info.pss}", startup)
                }
            }, "quickies-exit-info").start()
        }
        val frameHandler = Handler(HandlerThread("quickies-frame-metrics").apply { start() }.looper)
        val frameListeners = mutableMapOf<Window, Window.OnFrameMetricsAvailableListener>()
        var startedActivities = 0
        var initialFrame = true
        app.registerActivityLifecycleCallbacks(object : Application.ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, saved: Bundle?) =
                log(activity, "created restored=${saved != null}")

            override fun onActivityStarted(activity: Activity) {
                startedActivities++
                log(activity, "started foregroundActivities=$startedActivities")
            }

            override fun onActivityResumed(activity: Activity) {
                log(activity, "resumed")
                val window = activity.window
                if (window in frameListeners) return
                var lastReport = SystemClock.elapsedRealtime()
                var count = 0
                var slow = 0
                var worstMs = 0L
                var droppedCallbacks = 0
                val listener = Window.OnFrameMetricsAvailableListener { _, frame, dropped ->
                    val totalMs = frame.getMetric(FrameMetrics.TOTAL_DURATION) / 1_000_000L
                    if (initialFrame) {
                        initialFrame = false
                        Diagnostics.event(DiagnosticChannel.APP, "Window.frame", "first measured frame processStartMs=${SystemClock.elapsedRealtime() - start} frameMs=$totalMs", startup)
                    }
                    count++
                    if (totalMs >= 34) slow++
                    worstMs = maxOf(worstMs, totalMs)
                    droppedCallbacks += dropped
                    val now = SystemClock.elapsedRealtime()
                    if (now - lastReport >= 10_000L) {
                        Diagnostics.event(DiagnosticChannel.APP, "Window.frames", "frames=$count slow34ms=$slow maximumFrameMs=$worstMs droppedCallbacks=$droppedCallbacks intervalMs=${now - lastReport}")
                        lastReport = now
                        count = 0
                        slow = 0
                        worstMs = 0
                        droppedCallbacks = 0
                    }
                }
                frameListeners[window] = listener
                window.addOnFrameMetricsAvailableListener(listener, frameHandler)
            }

            override fun onActivityPaused(activity: Activity) {
                frameListeners.remove(activity.window)?.let(activity.window::removeOnFrameMetricsAvailableListener)
                log(activity, "paused")
            }

            override fun onActivityStopped(activity: Activity) {
                startedActivities = (startedActivities - 1).coerceAtLeast(0)
                log(activity, "stopped foregroundActivities=$startedActivities")
            }

            override fun onActivitySaveInstanceState(activity: Activity, state: Bundle) = log(activity, "saved instance state")
            override fun onActivityDestroyed(activity: Activity) = log(activity, "destroyed finishing=${activity.isFinishing}")
        })

        ContextCompat.registerReceiver(app, object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) { shared("Screen", intent.action.orEmpty()) }
        }, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_ON)
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        }, ContextCompat.RECEIVER_NOT_EXPORTED)

        val manager = app.getSystemService(ConnectivityManager::class.java)
        runCatching {
            manager.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = shared("Network", "default available")
                override fun onLost(network: Network) = shared("Network", "default lost")
            })
        }
    }

    private fun log(activity: Activity, event: String) =
        Diagnostics.event(DiagnosticChannel.APP, activity.javaClass.simpleName, event)

    private fun shared(component: String, event: String) {
        val id = Diagnostics.id()
        DiagnosticChannel.entries.forEach { Diagnostics.measure(it, component, event, id) }
    }
}
