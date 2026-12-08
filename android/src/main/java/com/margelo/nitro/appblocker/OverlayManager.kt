package com.margelo.nitro.appblocker

import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView

/** Covers a blocked app and sends the user back to the host app. Main thread only. */
class OverlayManager(private val context: Context) {
  private val windowManager = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
  private var overlay: View? = null

  fun show(packageName: String, appName: String, reason: String) {
    if (overlay == null && Settings.canDrawOverlays(context)) {
      try {
        val view = buildView(appName)
        windowManager.addView(view, layoutParams())
        overlay = view
      } catch (e: Exception) {
        Log.e(TAG, "Overlay failed", e)
      }
    }
    openHostApp(packageName, appName, reason)
  }

  fun hide() {
    val view = overlay ?: return
    overlay = null
    try {
      windowManager.removeView(view)
    } catch (e: Exception) {
      Log.e(TAG, "Overlay removal failed", e)
    }
  }

  private fun openHostApp(packageName: String, appName: String, reason: String) {
    val scheme = resource("expo_app_blocker_scheme") ?: context.packageName.replace(".", "-")
    val uri = Uri.parse("$scheme://blocked?app=${Uri.encode(appName)}&package=${Uri.encode(packageName)}&reason=$reason")
    val deepLink = Intent(Intent.ACTION_VIEW, uri).setPackage(context.packageName)
    val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
    for (intent in listOfNotNull(deepLink, launch)) {
      try {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))
        return
      } catch (e: Exception) {
        Log.w(TAG, "Could not open host app with $intent", e)
      }
    }
  }

  private fun buildView(appName: String): View {
    val density = context.resources.displayMetrics.density
    fun dp(value: Int) = (value * density).toInt()
    return LinearLayout(context).apply {
      orientation = LinearLayout.VERTICAL
      gravity = Gravity.CENTER
      setPadding(dp(32), dp(32), dp(32), dp(32))
      setBackgroundColor(color("expo_app_blocker_overlay_background", Color.WHITE))
      val iconId = context.resources.getIdentifier("expo_app_blocker_overlay_icon", "drawable", context.packageName)
      if (iconId != 0) {
        addView(ImageView(context).apply {
          setImageBitmap(BitmapFactory.decodeResource(context.resources, iconId))
          layoutParams = LinearLayout.LayoutParams(dp(96), dp(96)).apply { bottomMargin = dp(20) }
        })
      }
      addView(TextView(context).apply {
        text = BlockerState.title(context).replace("{appName}", appName)
        setTextColor(color("expo_app_blocker_overlay_title_color", Color.BLACK))
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 24f)
        setTypeface(typeface, Typeface.BOLD)
        gravity = Gravity.CENTER
        setPadding(0, 0, 0, dp(12))
      })
      addView(TextView(context).apply {
        text = BlockerState.subtitle(context).replace("{appName}", appName)
        setTextColor(color("expo_app_blocker_overlay_text_color", Color.DKGRAY))
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
        gravity = Gravity.CENTER
      })
    }
  }

  private fun layoutParams() = WindowManager.LayoutParams(
    WindowManager.LayoutParams.MATCH_PARENT,
    WindowManager.LayoutParams.MATCH_PARENT,
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
    else @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE,
    WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
    PixelFormat.TRANSLUCENT
  )

  private fun resource(name: String): String? {
    val id = context.resources.getIdentifier(name, "string", context.packageName)
    return if (id == 0) null else context.getString(id)
  }

  private fun color(name: String, fallback: Int): Int =
    resource(name)?.let { runCatching { Color.parseColor(it) }.getOrNull() } ?: fallback

  private companion object {
    const val TAG = "NitroAppBlocker"
  }
}
