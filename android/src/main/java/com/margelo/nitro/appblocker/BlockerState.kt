package com.margelo.nitro.appblocker

import android.content.Context
import android.content.SharedPreferences
import java.util.Calendar

/**
 * The one owner of Android blocker state. Shared by the JS-facing module and the service, which run in
 * the same process on different threads, so every read-modify-write is synchronized.
 */
object BlockerState {
  private const val PREFS = "expo_app_blocker_v2"
  private const val KEY_PACKAGES = "packages"
  private const val KEY_ACTIVE = "active"
  private const val KEY_REMAINING_MS = "remaining_ms"
  private const val KEY_EXPIRES_AT = "expires_at"
  private const val KEY_PENDING_UNLOCK = "pending_unlock"
  private const val KEY_TITLE = "title"
  private const val KEY_SUBTITLE = "subtitle"
  private const val KEY_NOTIFICATION_TITLE = "notification_title"
  private const val KEY_NOTIFICATION_BODY = "notification_body"

  @Volatile var pendingUnlockListener: (() -> Unit)? = null

  private fun prefs(context: Context): SharedPreferences =
    context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

  fun packages(context: Context): Set<String> = prefs(context).getStringSet(KEY_PACKAGES, emptySet()) ?: emptySet()

  fun isActive(context: Context): Boolean = prefs(context).getBoolean(KEY_ACTIVE, false)

  fun isEnforcing(context: Context): Boolean = isActive(context) && packages(context).isNotEmpty()

  @Synchronized
  fun setConfiguration(context: Context, packages: Set<String>, active: Boolean) {
    val editor = prefs(context).edit().putStringSet(KEY_PACKAGES, packages).putBoolean(KEY_ACTIVE, active)
    if (!active) editor.putLong(KEY_REMAINING_MS, 0)
    editor.commit()
  }

  fun remainingMs(context: Context, now: Long = System.currentTimeMillis()): Long {
    val prefs = prefs(context)
    if (now >= prefs.getLong(KEY_EXPIRES_AT, 0)) return 0
    return prefs.getLong(KEY_REMAINING_MS, 0).coerceAtLeast(0)
  }

  @Synchronized
  fun grant(context: Context, minutes: Int, now: Long = System.currentTimeMillis()) {
    prefs(context).edit()
      .putLong(KEY_REMAINING_MS, minutes.coerceAtLeast(1) * 60_000L)
      .putLong(KEY_EXPIRES_AT, nextMidnight(now))
      .commit()
  }

  @Synchronized
  fun consume(context: Context, elapsedMs: Long) {
    if (elapsedMs <= 0) return
    val remaining = remainingMs(context)
    if (remaining > 0) prefs(context).edit().putLong(KEY_REMAINING_MS, (remaining - elapsedMs).coerceAtLeast(0)).commit()
  }

  @Synchronized
  fun clearBudget(context: Context) {
    prefs(context).edit().putLong(KEY_REMAINING_MS, 0).commit()
  }

  @Synchronized
  fun markPendingUnlock(context: Context) {
    prefs(context).edit().putBoolean(KEY_PENDING_UNLOCK, true).commit()
    pendingUnlockListener?.invoke()
  }

  @Synchronized
  fun consumePendingUnlock(context: Context): Boolean {
    val pending = prefs(context).getBoolean(KEY_PENDING_UNLOCK, false)
    if (pending) prefs(context).edit().putBoolean(KEY_PENDING_UNLOCK, false).commit()
    return pending
  }

  fun setText(context: Context, text: ShieldText) {
    prefs(context).edit()
      .putString(KEY_TITLE, text.title)
      .putString(KEY_SUBTITLE, text.subtitle)
      .putString(KEY_NOTIFICATION_TITLE, text.notificationTitle)
      .putString(KEY_NOTIFICATION_BODY, text.notificationBody)
      .apply()
  }

  fun title(context: Context): String = prefs(context).getString(KEY_TITLE, null) ?: "App blocked"
  fun subtitle(context: Context): String = prefs(context).getString(KEY_SUBTITLE, null) ?: "{appName} is blocked."
  fun notificationTitle(context: Context): String = prefs(context).getString(KEY_NOTIFICATION_TITLE, null) ?: title(context)
  fun notificationBody(context: Context): String = prefs(context).getString(KEY_NOTIFICATION_BODY, null) ?: subtitle(context)

  private fun nextMidnight(now: Long): Long = Calendar.getInstance().apply {
    timeInMillis = now
    add(Calendar.DAY_OF_YEAR, 1)
    set(Calendar.HOUR_OF_DAY, 0)
    set(Calendar.MINUTE, 0)
    set(Calendar.SECOND, 0)
    set(Calendar.MILLISECOND, 0)
  }.timeInMillis
}
