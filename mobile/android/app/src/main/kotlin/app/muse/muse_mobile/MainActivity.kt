package app.muse.muse_mobile

import android.app.NotificationManager
import android.app.UiModeManager
import android.content.ClipData
import android.content.ComponentName
import android.content.Intent
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** What Flutter cannot do itself: lock-screen alarms, system settings pages, ringtones, sharing. */
class MainActivity : FlutterActivity() {
    private var shared: String? = null
    private var picking: MethodChannel.Result? = null
    private var channel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) read(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        read(intent)
        if (shared != null) channel?.invokeMethod("shared", null)
    }

    private fun read(intent: Intent) {
        if (intent.action == Intent.ACTION_SEND) {
            val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT)
            shared = listOfNotNull(subject, intent.getStringExtra(Intent.EXTRA_TEXT)).joinToString("\n").ifBlank { null }
        }
        // Only a ringing alarm may appear over the lock screen; notes may not.
        if (intent.action == "SELECT_NOTIFICATION" && intent.getStringExtra("payload")?.contains("\"ring\":true") == true) overLock(true)
    }

    private fun overLock(on: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "muse/phone").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeShared" -> { result.success(shared); shared = null }
                    "alarmDone" -> {
                        val locked = getSystemService(android.app.KeyguardManager::class.java).isKeyguardLocked
                        overLock(false)
                        if (locked) moveTaskToBack(true)
                        result.success(null)
                    }
                    "xiaomi" -> result.success(listOf("xiaomi", "redmi", "poco").any { Build.MANUFACTURER.lowercase().contains(it) })
                    "name" -> result.success(Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME) ?: Build.MODEL)
                    "fullScreenOn" -> result.success(Build.VERSION.SDK_INT < 34 || getSystemService(NotificationManager::class.java).canUseFullScreenIntent())
                    "batteryOn" -> result.success(getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName))
                    "theme" -> {
                        if (Build.VERSION.SDK_INT >= 31) getSystemService(UiModeManager::class.java).setApplicationNightMode(
                            when (call.arguments) { "light" -> UiModeManager.MODE_NIGHT_NO; "dark" -> UiModeManager.MODE_NIGHT_YES; else -> UiModeManager.MODE_NIGHT_AUTO } // AUTO: like the phone
                        )
                        result.success(null)
                    }
                    "listen" -> { ListenService.start(this@MainActivity); result.success(null) }
                    "stopListening" -> result.success(stopService(Intent(this@MainActivity, ListenService::class.java)))
                    "connected" -> result.success(ListenService.connected)
                    "openNotifications" -> result.success(open(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)))
                    "openFullScreen" -> result.success(Build.VERSION.SDK_INT >= 34 && open(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, self())))
                    "openBattery" -> result.success(open(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, self())))
                    "openAutostart" -> result.success(open(Intent().setComponent(ComponentName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"))) || details())
                    "openXiaomiPermissions" -> result.success(
                        open(Intent("miui.intent.action.APP_PERM_EDITOR").setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity").putExtra("extra_pkgname", packageName)) || details()
                    )
                    "openUrl" -> {
                        val url = Uri.parse(call.arguments as String)
                        result.success(url.scheme in listOf("https", "http") && open(Intent(Intent.ACTION_VIEW, url)))
                    }
                    "sharePicture" -> {
                        // Only the last one is kept, where nothing else of the app can be read.
                        val folder = File(cacheDir, "shared").apply { deleteRecursively(); mkdirs() }
                        val file = File(folder, call.argument<String>("name")!!.replace('/', ' ')).apply { writeBytes(call.argument<ByteArray>("png")!!) }
                        val uri = FileProvider.getUriForFile(this@MainActivity, "$packageName.shared", file)
                        val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        send.clipData = ClipData.newRawUri(null, uri) // shows it in the share menu
                        result.success(open(Intent.createChooser(send, null)))
                    }
                    "forgetPictures" -> {
                        // The picker leaves its copies here: scaled_…, camera files, and one folder per picture.
                        val copy = Regex("scaled_.*|.*\\.(jpe?g|png|webp|gif|heic)|[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}", RegexOption.IGNORE_CASE)
                        cacheDir.listFiles()?.filter { copy.matches(it.name) || it.name == "shared" && call.argument<Boolean>("shared") == true }?.forEach { it.deleteRecursively() }
                        result.success(true)
                    }
                    "soundName" -> result.success(
                        try { RingtoneManager.getRingtone(this@MainActivity, Uri.parse(call.arguments as String))?.getTitle(this@MainActivity) } catch (e: Exception) { null }
                    )
                    "pickSound" -> {
                        picking?.success(null)
                        picking = result
                        @Suppress("DEPRECATION")
                        startActivityForResult(
                            Intent(RingtoneManager.ACTION_RINGTONE_PICKER)
                                .putExtra(RingtoneManager.EXTRA_RINGTONE_TYPE, RingtoneManager.TYPE_ALARM)
                                .putExtra(RingtoneManager.EXTRA_RINGTONE_SHOW_SILENT, false)
                                .putExtra(RingtoneManager.EXTRA_RINGTONE_EXISTING_URI, (call.arguments as String?)?.let(Uri::parse)), 1
                        )
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    @Deprecated("FlutterActivity has no newer hook")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 1) return
        @Suppress("DEPRECATION")
        picking?.success(data?.getParcelableExtra<Uri>(RingtoneManager.EXTRA_RINGTONE_PICKED_URI)?.toString())
        picking = null
    }

    private fun self() = Uri.parse("package:$packageName")
    private fun details() = open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, self()))
    private fun open(intent: Intent) = try { startActivity(intent); true } catch (e: Exception) { false }
}
