package com.bytex.cloudex

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.location.Location
import android.location.LocationManager
import android.media.AudioManager
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.provider.AlarmClock
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Safe Native Android Device Control & Live GPS Location handler for CloudeX AI Agent.
 * Supports:
 * - Live GPS / Network Location (with runtime permission request)
 * - Flashlight / Torch toggle (CameraManager)
 * - Media volume control (AudioManager)
 * - Real Alarms & Timers (AlarmClock)
 * - Launch installed apps (WhatsApp, YouTube, Maps, Chrome, Telegram, Camera, etc.)
 * - Open Android Settings panels (Wi-Fi, Bluetooth, Display, Sound, Battery, Location)
 * - Live device status (Battery %, charging, volume %)
 * - Safe phone dialer (ACTION_DIAL)
 */
object DeviceAgentController {
    private const val REQ_LOCATION = 4201

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getCurrentLocation" -> getCurrentLocation(activity, result)
                "setFlashlight" -> {
                    val on = call.argument<Boolean>("on") ?: false
                    result.success(setFlashlight(activity, on))
                }
                "setVolume" -> {
                    val percent = (call.argument<Int>("percent") ?: 50).coerceIn(0, 100)
                    result.success(setVolume(activity, percent))
                }
                "setAlarm" -> {
                    val hour = (call.argument<Int>("hour") ?: 7).coerceIn(0, 23)
                    val minute = (call.argument<Int>("minute") ?: 0).coerceIn(0, 59)
                    val label = call.argument<String>("label") ?: "CloudeX AI"
                    result.success(setAlarm(activity, hour, minute, label))
                }
                "setTimer" -> {
                    val seconds = (call.argument<Int>("seconds") ?: 60).coerceAtLeast(1)
                    val label = call.argument<String>("label") ?: "CloudeX AI"
                    result.success(setTimer(activity, seconds, label))
                }
                "openApp" -> {
                    val appName = (call.argument<String>("appName") ?: "").trim().lowercase()
                    result.success(openApp(activity, appName))
                }
                "openSettings" -> {
                    val panel = (call.argument<String>("panel") ?: "main").trim().lowercase()
                    result.success(openSettings(activity, panel))
                }
                "dialNumber" -> {
                    val phone = (call.argument<String>("phone") ?: "").trim()
                    result.success(dialNumber(activity, phone))
                }
                "getDeviceStatus" -> {
                    result.success(getDeviceStatus(activity))
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("DEVICE_AGENT_ERROR", e.message ?: "Unknown device control error", null)
        }
    }

    private fun getCurrentLocation(activity: Activity, result: MethodChannel.Result) {
        val fineGranted = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val coarseGranted = ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED

        if (!fineGranted && !coarseGranted) {
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                ),
                REQ_LOCATION
            )
            result.success(mapOf("ok" to false, "needsPermission" to true))
            return
        }

        val lm = activity.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null) {
            result.success(mapOf("ok" to false, "error" to "LocationManager unavailable"))
            return
        }

        var best: Location? = null
        val providers = listOf(
            LocationManager.GPS_PROVIDER,
            LocationManager.NETWORK_PROVIDER,
            LocationManager.PASSIVE_PROVIDER
        )
        for (p in providers) {
            try {
                if (!lm.isProviderEnabled(p)) continue
                @Suppress("MissingPermission")
                val loc = lm.getLastKnownLocation(p) ?: continue
                if (best == null || loc.accuracy < best.accuracy || loc.time > best.time + 120_000) {
                    best = loc
                }
            } catch (_: Exception) {
            }
        }

        if (best != null) {
            result.success(
                mapOf(
                    "ok" to true,
                    "lat" to best.latitude,
                    "lng" to best.longitude,
                    "accuracy" to best.accuracy.toDouble(),
                    "provider" to (best.provider ?: "gps")
                )
            )
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val activeProvider = when {
                lm.isProviderEnabled(LocationManager.FUSED_PROVIDER) -> LocationManager.FUSED_PROVIDER
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
                lm.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
                else -> null
            }
            if (activeProvider == null) {
                result.success(mapOf("ok" to false, "error" to "Lokasi/GPS telefon tidak dihidupkan."))
                return
            }
            try {
                @Suppress("MissingPermission")
                lm.getCurrentLocation(activeProvider, null, activity.mainExecutor) { loc ->
                    if (loc != null) {
                        result.success(
                            mapOf(
                                "ok" to true,
                                "lat" to loc.latitude,
                                "lng" to loc.longitude,
                                "accuracy" to loc.accuracy.toDouble(),
                                "provider" to (loc.provider ?: activeProvider)
                            )
                        )
                    } else {
                        result.success(mapOf("ok" to false, "error" to "GPS tiada isyarat buat masa ini."))
                    }
                }
            } catch (_: Exception) {
                result.success(mapOf("ok" to false, "error" to "Gagal membaca GPS."))
            }
        } else {
            result.success(mapOf("ok" to false, "error" to "GPS sedang mencari isyarat. Pastikan Lokasi dihidupkan."))
        }
    }

    private fun setFlashlight(activity: Activity, on: Boolean): Boolean {
        return try {
            val cm = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            for (id in cm.cameraIdList) {
                val chars = cm.getCameraCharacteristics(id)
                val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                val facing = chars.get(CameraCharacteristics.LENS_FACING)
                if (hasFlash && facing == CameraCharacteristics.LENS_FACING_BACK) {
                    cm.setTorchMode(id, on)
                    return true
                }
            }
            false
        } catch (_: Exception) {
            false
        }
    }

    private fun setVolume(activity: Activity, percent: Int): Map<String, Any> {
        val am = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val max = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val target = ((percent / 100.0) * max).toInt().coerceIn(0, max)
        am.setStreamVolume(AudioManager.STREAM_MUSIC, target, AudioManager.FLAG_SHOW_UI)
        return mapOf("ok" to true, "percent" to percent, "level" to target, "max" to max)
    }

    private fun setAlarm(activity: Activity, hour: Int, minute: Int, label: String): Boolean {
        return try {
            val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
                putExtra(AlarmClock.EXTRA_HOUR, hour)
                putExtra(AlarmClock.EXTRA_MINUTES, minute)
                putExtra(AlarmClock.EXTRA_MESSAGE, label)
                putExtra(AlarmClock.EXTRA_SKIP_UI, false)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun setTimer(activity: Activity, seconds: Int, label: String): Boolean {
        return try {
            val intent = Intent(AlarmClock.ACTION_SET_TIMER).apply {
                putExtra(AlarmClock.EXTRA_LENGTH, seconds)
                putExtra(AlarmClock.EXTRA_MESSAGE, label)
                putExtra(AlarmClock.EXTRA_SKIP_UI, false)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openApp(activity: Activity, appName: String): Boolean {
        if (appName.contains("kamera") || appName.contains("camera")) {
            return try {
                val i = Intent(MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                activity.startActivity(i)
                true
            } catch (_: Exception) {
                false
            }
        }
        val pkgMap = mapOf(
            "whatsapp" to "com.whatsapp",
            "youtube" to "com.google.android.youtube",
            "maps" to "com.google.android.apps.maps",
            "google maps" to "com.google.android.apps.maps",
            "peta" to "com.google.android.apps.maps",
            "chrome" to "com.android.chrome",
            "telegram" to "org.telegram.messenger",
            "instagram" to "com.instagram.android",
            "tiktok" to "com.zhiliaoapp.musically",
            "spotify" to "com.spotify.music",
            "gmail" to "com.google.android.gm",
            "kalkulator" to "com.google.android.calculator",
            "calculator" to "com.google.android.calculator",
            "kalendar" to "com.google.android.calendar",
            "calendar" to "com.google.android.calendar",
            "jam" to "com.google.android.deskclock",
            "clock" to "com.google.android.deskclock"
        )
        val pkg = pkgMap.entries.firstOrNull { appName.contains(it.key) }?.value
        if (pkg != null) {
            val launch = activity.packageManager.getLaunchIntentForPackage(pkg)
            if (launch != null) {
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                activity.startActivity(launch)
                return true
            }
        }
        return false
    }

    private fun openSettings(activity: Activity, panel: String): Boolean {
        val action = when {
            panel.contains("wifi") || panel.contains("wi-fi") -> Settings.ACTION_WIFI_SETTINGS
            panel.contains("bluetooth") || panel.contains("bt") -> Settings.ACTION_BLUETOOTH_SETTINGS
            panel.contains("display") || panel.contains("skrin") || panel.contains("cerah") -> Settings.ACTION_DISPLAY_SETTINGS
            panel.contains("sound") || panel.contains("bunyi") || panel.contains("audio") -> Settings.ACTION_SOUND_SETTINGS
            panel.contains("battery") || panel.contains("bateri") -> Settings.ACTION_BATTERY_SAVER_SETTINGS
            panel.contains("location") || panel.contains("lokasi") || panel.contains("gps") -> Settings.ACTION_LOCATION_SOURCE_SETTINGS
            else -> Settings.ACTION_SETTINGS
        }
        return try {
            val intent = Intent(action).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun dialNumber(activity: Activity, phone: String): Boolean {
        if (phone.isEmpty()) return false
        return try {
            val intent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:$phone")).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun getDeviceStatus(activity: Activity): Map<String, Any> {
        val batteryIntent = activity.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = batteryIntent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batteryIntent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val batteryPct = if (level >= 0 && scale > 0) (level * 100) / scale else -1
        val status = batteryIntent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
            status == BatteryManager.BATTERY_STATUS_FULL

        val am = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val vol = am.getStreamVolume(AudioManager.STREAM_MUSIC)
        val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val volPct = ((vol * 100.0) / maxVol).toInt()

        return mapOf(
            "batteryPercent" to batteryPct,
            "isCharging" to charging,
            "mediaVolumePercent" to volPct,
            "androidSdk" to Build.VERSION.SDK_INT,
            "deviceModel" to "${Build.MANUFACTURER} ${Build.MODEL}"
        )
    }
}
