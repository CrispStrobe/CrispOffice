package com.crispstrobe.crispoffice

import android.app.KeyguardManager
import android.app.admin.DevicePolicyManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.util.Xml
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import org.xmlpull.v1.XmlPullParser
import org.xmlpull.v1.XmlPullParserException

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crispoffice/font-catalog")
            .setMethodCallHandler { call, result ->
                if (call.method == "availableFamilies") {
                    result.success(namedFontFamilies())
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "crispoffice/exchange-policy")
            .setMethodCallHandler { call, result ->
                val seconds = (call.arguments as? Number)?.toInt()
                if (seconds == null || seconds <= 0 || seconds >= 9999) {
                    result.error("invalid_timeout", null, null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "checkInactivityLock" -> result.success(androidInactivityLockCompliant(seconds))
                    "applyInactivityLock" -> {
                        if (androidInactivityLockCompliant(seconds)) {
                            result.success(true)
                        } else {
                            openAndroidLockSettings()
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun isDeviceSecure(): Boolean {
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager ?: return false
        return keyguard.isDeviceSecure
    }

    /// Verifies Android screen lock and screen-off timeout conservatively.
    private fun androidInactivityLockCompliant(maxSeconds: Int): Boolean {
        if (!isDeviceSecure()) return false
        val screenOffMs = try {
            Settings.System.getInt(contentResolver, Settings.System.SCREEN_OFF_TIMEOUT).toLong()
        } catch (_: Settings.SettingNotFoundException) {
            return false
        } catch (_: SecurityException) {
            return false
        }
        if (screenOffMs <= 0L || screenOffMs >= Int.MAX_VALUE.toLong()) return false
        val dpmMaxMs = try {
            (getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager)
                ?.getMaximumTimeToLock(null) ?: 0L
        } catch (_: SecurityException) {
            0L
        }
        val effectiveIdleMs = if (dpmMaxMs in 1 until screenOffMs) dpmMaxMs else screenOffMs
        val lockAfterMs = try {
            Settings.Secure.getLong(
                contentResolver,
                "lock_screen_lock_after_timeout",
                5000L,
            ).coerceAtLeast(0L)
        } catch (_: SecurityException) {
            5000L
        }
        return effectiveIdleMs + lockAfterMs <= maxSeconds.toLong() * 1000L
    }

    private fun openAndroidLockSettings() {
        val preferred = if (!isDeviceSecure()) {
            Settings.ACTION_SECURITY_SETTINGS
        } else {
            Settings.ACTION_DISPLAY_SETTINGS
        }
        for (action in listOf(preferred, Settings.ACTION_SETTINGS)) {
            try {
                startActivity(Intent(action))
                return
            } catch (_: ActivityNotFoundException) {
                // Fall back to top-level Settings if the specific page is unavailable.
            } catch (_: SecurityException) {
                // Keep falling back if the vendor blocks the direct settings action.
            }
        }
    }

    private fun namedFontFamilies(): List<String> {
        val names = linkedSetOf<String>()
        // Flutter's Android font manager resolves the named families and aliases
        // from Android's font configuration. Font files alone have no such names.
        for (path in listOf(
            "/system/etc/fonts.xml",
            "/product/etc/fonts_customization.xml",
            "/vendor/etc/fonts.xml",
        )) {
            try {
                File(path).inputStream().use { stream ->
                    val parser = Xml.newPullParser()
                    parser.setInput(stream, null)
                    while (parser.next() != XmlPullParser.END_DOCUMENT) {
                        if (parser.eventType == XmlPullParser.START_TAG &&
                            (parser.name == "family" || parser.name == "alias")
                        ) {
                            parser.getAttributeValue(null, "name")?.let(names::add)
                        }
                    }
                }
            } catch (_: IOException) {
                // Optional product and vendor catalogs may be absent.
            } catch (_: XmlPullParserException) {
                // Keep catalog entries already found on this device.
            } catch (_: SecurityException) {
                // Some device builds restrict access to optional catalogs.
            }
        }
        return names.toList()
    }
}
