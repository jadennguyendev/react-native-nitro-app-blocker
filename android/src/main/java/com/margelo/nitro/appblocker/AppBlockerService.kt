package com.margelo.nitro.appblocker

import android.app.ForegroundServiceStartNotAllowedException
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

/**
 * Watches the foreground app while blocking is enforced, spends Usage Budget only while a blocked app is
 * in front, and blocks it once no budget remains. Stops itself when there is nothing to enforce.
 */
class AppBlockerService : Service() {
  private val handler = Handler(Looper.getMainLooper())
  private lateinit var tracker: ForegroundTracker
  private lateinit var overlay: OverlayManager
  private var blockedPackage: String? = null
  private var consumingSince = 0L

  // ponytail: polls UsageStats every 500 ms while enforcing; an AccessibilityService would be event-driven
  // but needs a far more invasive permission and Play policy review.
  private val poll = object : Runnable {
    override fun run() {
      tick()
      handler.postDelayed(this, POLL_INTERVAL_MS)
    }
  }

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onCreate() {
    super.onCreate()
    tracker = ForegroundTracker(this)
    overlay = OverlayManager(this)
    createChannels()
    ServiceCompat.startForeground(
      this,
      SERVICE_NOTIFICATION_ID,
      serviceNotification(),
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
    )
    handler.post(poll)
  }

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    if (intent?.action == ACTION_STATE_CHANGED) {
      consumingSince = 0L
      unblock()
    }
    return START_STICKY
  }

  override fun onDestroy() {
    handler.removeCallbacks(poll)
    overlay.hide()
    super.onDestroy()
  }

  private fun tick() {
    if (!BlockerState.isEnforcing(this)) {
      stopSelf()
      return
    }
    val foreground = tracker.foregroundPackage()
    if (foreground == null || foreground !in BlockerState.packages(this)) {
      consumingSince = 0L
      unblock()
      return
    }

    val now = System.currentTimeMillis()
    if (BlockerState.remainingMs(this, now) > 0) {
      if (consumingSince > 0) BlockerState.consume(this, now - consumingSince)
      consumingSince = now
      if (BlockerState.remainingMs(this, now) > 0) unblock() else block(foreground, REASON_EXPIRED)
      return
    }

    consumingSince = 0L
    if (blockedPackage != foreground) block(foreground, REASON_OPENED)
  }

  private fun block(packageName: String, reason: String) {
    blockedPackage = packageName
    consumingSince = 0L
    val appName = appName(packageName)
    overlay.show(packageName, appName, reason)
    notifyBlocked(appName)
    BlockerState.markPendingUnlock(this)
  }

  private fun unblock() {
    blockedPackage = null
    overlay.hide()
  }

  private fun appName(packageName: String): String = try {
    packageManager.getApplicationLabel(packageManager.getApplicationInfo(packageName, 0)).toString()
  } catch (e: Exception) {
    packageName
  }

  private fun notifyBlocked(appName: String) {
    val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return
    val notification = NotificationCompat.Builder(this, BLOCKED_CHANNEL_ID)
      .setContentTitle(BlockerState.notificationTitle(this).replace("{appName}", appName))
      .setContentText(BlockerState.notificationBody(this).replace("{appName}", appName))
      .setSmallIcon(notificationIcon())
      .setAutoCancel(true)
      .setOnlyAlertOnce(true)
      .setContentIntent(PendingIntent.getActivity(this, 0, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
      .build()
    getSystemService(NotificationManager::class.java).notify(BLOCKED_NOTIFICATION_ID, notification)
  }

  private fun serviceNotification() = NotificationCompat.Builder(this, SERVICE_CHANNEL_ID)
    .setContentTitle(string("expo_app_blocker_service_title", "App blocker"))
    .setContentText(string("expo_app_blocker_service_text", "Watching for blocked apps"))
    .setSmallIcon(notificationIcon())
    .setOngoing(true)
    .setPriority(NotificationCompat.PRIORITY_LOW)
    .build()

  private fun createChannels() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
    val manager = getSystemService(NotificationManager::class.java)
    manager.createNotificationChannel(
      NotificationChannel(SERVICE_CHANNEL_ID, string("expo_app_blocker_service_title", "App blocker"), NotificationManager.IMPORTANCE_LOW)
        .apply { setShowBadge(false) }
    )
    manager.createNotificationChannel(
      NotificationChannel(BLOCKED_CHANNEL_ID, BlockerState.notificationTitle(this), NotificationManager.IMPORTANCE_DEFAULT)
    )
  }

  private fun notificationIcon(): Int =
    resources.getIdentifier("expo_app_blocker_notification_icon", "drawable", packageName)
      .takeIf { it != 0 } ?: android.R.drawable.ic_lock_idle_lock

  private fun string(name: String, fallback: String): String =
    resources.getIdentifier(name, "string", packageName).takeIf { it != 0 }?.let(::getString) ?: fallback

  companion object {
    private const val TAG = "NitroAppBlocker"
    private const val SERVICE_CHANNEL_ID = "expo_app_blocker_service"
    private const val BLOCKED_CHANNEL_ID = "expo_app_blocker_blocked"
    private const val SERVICE_NOTIFICATION_ID = 9001
    private const val BLOCKED_NOTIFICATION_ID = 9002
    private const val POLL_INTERVAL_MS = 500L
    private const val ACTION_STATE_CHANGED = "com.margelo.nitro.appblocker.STATE_CHANGED"
    private const val REASON_OPENED = "opened"
    private const val REASON_EXPIRED = "expired"

    /** Starts, refreshes or stops the service to match [BlockerState]. Safe to call from any thread. */
    fun sync(context: Context) {
      val app = context.applicationContext
      val intent = Intent(app, AppBlockerService::class.java).setAction(ACTION_STATE_CHANGED)
      if (!BlockerState.isEnforcing(app) || !Permissions.canEnforce(app)) {
        app.stopService(intent)
        return
      }
      try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) app.startForegroundService(intent) else app.startService(intent)
      } catch (e: Exception) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && e is ForegroundServiceStartNotAllowedException) {
          Log.w(TAG, "Service start deferred until the app is in the foreground", e)
        } else {
          throw e
        }
      }
    }
  }
}
