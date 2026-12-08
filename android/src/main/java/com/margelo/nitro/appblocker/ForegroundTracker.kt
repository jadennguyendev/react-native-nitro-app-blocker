package com.margelo.nitro.appblocker

import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.os.PowerManager

/**
 * Follows which app is in front by replaying resume/pause events incrementally, so the answer stays
 * right however long the user sits in one app, and goes null when that app pauses or the screen is off.
 */
class ForegroundTracker(context: Context) {
  private val usage = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
  private val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
  private var current: String? = null
  private var queriedUntil = System.currentTimeMillis() - BOOTSTRAP_LOOKBACK_MS

  fun foregroundPackage(): String? {
    val now = System.currentTimeMillis()
    val events = usage.queryEvents(queriedUntil, now)
    queriedUntil = now
    val event = UsageEvents.Event()
    while (events.hasNextEvent()) {
      events.getNextEvent(event)
      @Suppress("DEPRECATION")
      when (event.eventType) {
        UsageEvents.Event.MOVE_TO_FOREGROUND -> current = event.packageName
        UsageEvents.Event.MOVE_TO_BACKGROUND -> if (current == event.packageName) current = null
      }
    }
    return if (power.isInteractive) current else null
  }

  private companion object {
    const val BOOTSTRAP_LOOKBACK_MS = 60_000L
  }
}
