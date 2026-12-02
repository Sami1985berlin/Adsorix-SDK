package com.adsorix.sdk

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.Build
import java.io.File

/**
 * A short report on the device, sent with a reward claim: `e` = looks like an emulator, `r` = looks rooted, `i` = not installed from a
 * store (side-loaded). The server does not give rewards for claims that report a problem. It is a signal from an honest SDK, not
 * proof: it catches farms of emulators and cheap tools, and it is one of several checks on the server.
 */
internal object DeviceIntegrity {
    fun report(context: Context): String = buildString {
        if (looksLikeEmulator()) append('e')
        if (looksRooted()) append('r')
        if (sideLoaded(context)) append('i')
    }

    fun looksLikeEmulator(): Boolean = emulatorBy(
        fingerprint = Build.FINGERPRINT.orEmpty(),
        model = Build.MODEL.orEmpty(),
        manufacturer = Build.MANUFACTURER.orEmpty(),
        brand = Build.BRAND.orEmpty(),
        device = Build.DEVICE.orEmpty(),
        product = Build.PRODUCT.orEmpty(),
        hardware = Build.HARDWARE.orEmpty(),
    )

    /** The rules apart from Android's [Build] class, so they can be tested on the development machine. */
    fun emulatorBy(
        fingerprint: String,
        model: String,
        manufacturer: String,
        brand: String,
        device: String,
        product: String,
        hardware: String,
    ): Boolean {
        val f = fingerprint.lowercase()
        val m = model.lowercase()
        val h = hardware.lowercase()
        val p = product.lowercase()
        return f.startsWith("generic") ||
            f.startsWith("unknown") ||
            f.contains("emulator") ||
            f.contains("sdk_gphone") ||
            m.contains("google_sdk") ||
            m.contains("emulator") ||
            m.contains("android sdk built for") ||
            manufacturer.equals("Genymotion", ignoreCase = true) ||
            (brand.startsWith("generic", ignoreCase = true) && device.startsWith("generic", ignoreCase = true)) ||
            p.contains("sdk_gphone") ||
            p.contains("emulator") ||
            p.contains("simulator") ||
            h.contains("goldfish") ||
            h.contains("ranchu") ||
            h.contains("vbox86")
    }

    private val SU_PATHS = listOf(
        "/system/bin/su", "/system/xbin/su", "/sbin/su", "/system/su", "/system/bin/.ext/.su",
        "/system/usr/we-need-root/su", "/data/local/xbin/su", "/data/local/bin/su", "/data/local/su",
        "/su/bin/su", "/system/app/Superuser.apk", "/system/app/SuperSU.apk",
    )

    fun looksRooted(): Boolean = rootedBy(Build.TAGS.orEmpty()) { File(it).exists() }

    fun rootedBy(buildTags: String, exists: (String) -> Boolean): Boolean =
        buildTags.contains("test-keys") || SU_PATHS.any { runCatching { exists(it) }.getOrDefault(false) }

    /** Installed by a store (any installer is named) or by an app being developed (debuggable builds are never flagged). */
    fun sideLoaded(context: Context): Boolean {
        val debuggable = context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0
        if (debuggable) return false
        return runCatching {
            val installer = if (Build.VERSION.SDK_INT >= 30) {
                context.packageManager.getInstallSourceInfo(context.packageName).installingPackageName
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getInstallerPackageName(context.packageName)
            }
            installer.isNullOrBlank()
        }.getOrDefault(false)
    }
}
