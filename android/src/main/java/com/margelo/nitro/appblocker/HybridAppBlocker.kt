package com.margelo.nitro.appblocker

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.provider.Settings
import android.util.Base64
import com.margelo.nitro.NitroModules
import com.margelo.nitro.core.Promise
import com.margelo.nitro.core.resolved
import java.io.ByteArrayOutputStream

class HybridAppBlocker : HybridAppBlockerSpec() {
  private val context: Context
    get() = NitroModules.applicationContext ?: throw IllegalStateException("React context is not ready")

  init {
    NitroModules.applicationContext?.let(AppBlockerService::sync)
  }

  override fun getAuthorization(): Authorization =
    if (Permissions.canEnforce(context)) Authorization.GRANTED else Authorization.DENIED

  override fun requestAuthorization(): Promise<Authorization> {
    val context = context
    val settings = when {
      !Permissions.hasUsageAccess(context) -> Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
      !Permissions.hasOverlay(context) ->
        Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:${context.packageName}"))
      else -> null
    }
    settings?.let { context.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    return Promise.resolved(getAuthorization())
  }

  override fun presentPicker(): Promise<Array<BlockItem>?> =
    Promise.rejected(UnsupportedOperationException("presentPicker is iOS only; use getInstalledApps"))

  override fun getInstalledApps(): Promise<Array<InstalledApp>> = Promise.async {
    val pm = context.packageManager
    val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
    pm.queryIntentActivities(launcher, 0)
      .map { it.activityInfo.applicationInfo }
      .filter { it.packageName != context.packageName }
      .distinctBy { it.packageName }
      .map { info ->
        InstalledApp(
          packageName = info.packageName,
          name = pm.getApplicationLabel(info).toString(),
          iconBase64 = runCatching { iconBase64(pm.getApplicationIcon(info)) }.getOrNull()
        )
      }
      .sortedBy { it.name.lowercase() }
      .toTypedArray()
  }

  override fun setConfiguration(configuration: BlockConfiguration): Promise<Unit> {
    val packages = configuration.items.filter { it.type == BlockItemType.APP }.map { it.token }.toSet()
    BlockerState.setConfiguration(context, packages, configuration.isActive)
    AppBlockerService.sync(context)
    return Promise.resolved()
  }

  override fun getConfiguration(): BlockConfiguration? {
    val packages = BlockerState.packages(context)
    if (packages.isEmpty() && !BlockerState.isActive(context)) return null
    return BlockConfiguration(
      items = packages.map { BlockItem(BlockItemType.APP, it) }.toTypedArray(),
      isActive = BlockerState.isActive(context)
    )
  }

  override fun clear(): Promise<Unit> {
    BlockerState.setConfiguration(context, emptySet(), false)
    AppBlockerService.sync(context)
    return Promise.resolved()
  }

  override fun grantUsageBudget(minutes: Double): Promise<Unit> {
    if (!BlockerState.isEnforcing(context)) return Promise.rejected(IllegalStateException("No active block configuration"))
    BlockerState.grant(context, Math.round(minutes).toInt())
    AppBlockerService.sync(context)
    return Promise.resolved()
  }

  override fun relock(): Promise<Unit> {
    BlockerState.clearBudget(context)
    AppBlockerService.sync(context)
    return Promise.resolved()
  }

  override fun getRemainingUsageSeconds(): Double = (BlockerState.remainingMs(context) / 1000).toDouble()

  override fun consumePendingUnlock(): Boolean = BlockerState.consumePendingUnlock(context)

  override fun setShieldText(text: ShieldText) = BlockerState.setText(context, text)

  override fun setPendingUnlockListener(listener: (() -> Unit)?) {
    BlockerState.pendingUnlockListener = listener
  }

  private fun iconBase64(drawable: android.graphics.drawable.Drawable): String {
    val bitmap = Bitmap.createBitmap(ICON_SIZE, ICON_SIZE, Bitmap.Config.ARGB_8888)
    drawable.setBounds(0, 0, ICON_SIZE, ICON_SIZE)
    drawable.draw(Canvas(bitmap))
    val out = ByteArrayOutputStream()
    bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
    return Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)
  }

  private companion object {
    const val ICON_SIZE = 64
  }
}
