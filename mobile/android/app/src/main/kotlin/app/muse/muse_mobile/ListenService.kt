package app.muse.muse_mobile

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.database.sqlite.SQLiteDatabase
import android.net.ConnectivityManager
import android.net.Network
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * Keeps one connection to Muse open, so an alarm made by ChatGPT is set on the
 * phone in seconds. Muse only says "sync"; the Dart side does the work.
 */
class ListenService : Service() {
    companion object {
        @Volatile var connected = false
        private const val CHECK_MS = 15 * 60_000L
        private const val SILENT_MS = 120_000 // Muse says something every 45 seconds

        fun start(context: Context) = try {
            context.startForegroundService(Intent(context, ListenService::class.java))
        } catch (e: Exception) { null } // Android refused from the background; opening the app starts it
    }

    private val main = Handler(Looper.getMainLooper())
    private val lock = Object()
    @Volatile private var running = true
    @Volatile private var lastHeard = SystemClock.elapsedRealtime()
    private var hurry = false
    @Volatile private var connection: HttpURLConnection? = null
    private var worker: Thread? = null
    private var engine: FlutterEngine? = null
    private var again = false
    private var network: Network? = null
    private val wake by lazy { getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "muse:sync").apply { setReferenceCounted(false) } }

    private val networks = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(new: Network) {
            if (new == network) return
            network = new
            reconnect() // the old connection died with the old network
        }
        override fun onLost(old: Network) { network = null }
    }

    override fun onBind(intent: Intent?) = null

    override fun onCreate() {
        super.onCreate()
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("connection", "Connection to Muse", NotificationManager.IMPORTANCE_MIN).apply { description = "Keeps new alarms arriving in seconds. You can hide this one."; setShowBadge(false) }
        )
        val note = Notification.Builder(this, "connection").setSmallIcon(R.drawable.ic_stat_muse).setContentTitle("Ready for new alarms").setOngoing(true)
            .setContentIntent(PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)).build()
        if (Build.VERSION.SDK_INT >= 34) startForeground(1, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE) else startForeground(1, note)
        getSystemService(ConnectivityManager::class.java).run { network = activeNetwork; registerDefaultNetworkCallback(networks) }
        worker = thread(name = "muse-listen") { listen() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // A sleeping phone does not notice a dead connection, so look now and then.
        getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, SystemClock.elapsedRealtime() + CHECK_MS, check())
        if (SystemClock.elapsedRealtime() - lastHeard > SILENT_MS) reconnect()
        return START_STICKY
    }

    private fun check() = PendingIntent.getForegroundService(this, 0, Intent(this, ListenService::class.java), PendingIntent.FLAG_IMMUTABLE)

    override fun onDestroy() {
        running = false
        connected = false
        getSystemService(AlarmManager::class.java).cancel(check())
        getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(networks)
        reconnect()
        engine?.destroy()
        engine = null
        if (wake.isHeld) wake.release()
        super.onDestroy()
    }

    /** Drops the connection and skips any waiting; the loop opens a new one. */
    private fun reconnect() {
        val old = connection
        thread { old?.disconnect() } // closing is network work, not allowed on the main thread
        synchronized(lock) { hurry = true; lock.notifyAll() }
    }

    /** What the Dart side saved: the address and the session. */
    private fun setting(key: String): String? = SQLiteDatabase.openDatabase(getDatabasePath("muse.db").path, null, SQLiteDatabase.OPEN_READONLY).use { db ->
        db.rawQuery("SELECT value FROM settings WHERE key = ?", arrayOf(key)).use { if (it.moveToFirst()) it.getString(0) else null }
    }

    private fun listen() {
        var pause = 5_000L
        while (running) {
            var began = 0L
            try {
                val server = setting("server"); val session = setting("session")
                if (server == null || session == null) { main.post { stopSelf() }; return }
                val http = URL("$server/api/phone/events").openConnection() as HttpURLConnection
                connection = http
                http.connectTimeout = 15_000
                http.readTimeout = SILENT_MS
                http.instanceFollowRedirects = false // the session is only for this address
                http.setRequestProperty("Cookie", "muse_session=$session")
                http.setRequestProperty("Accept", "text/event-stream")
                http.setRequestProperty("Accept-Encoding", "identity")
                if (http.responseCode == 401) { main.post { stopSelf() }; return } // signing in starts it again
                if (http.responseCode == 200) {
                    began = SystemClock.elapsedRealtime()
                    connected = true
                    sync() // for what changed while there was no connection
                    http.inputStream.bufferedReader().use { reader ->
                        while (running) {
                            val line = reader.readLine() ?: break
                            lastHeard = SystemClock.elapsedRealtime()
                            if (line == "data: sync") sync()
                        }
                    }
                }
            } catch (e: Exception) { /* offline, or dropped by reconnect() */ }
            connected = false
            connection?.disconnect()
            connection = null
            pause = if (began > 0 && SystemClock.elapsedRealtime() - began > 60_000) 5_000L else minOf(pause * 2, CHECK_MS)
            synchronized(lock) {
                if (running && !hurry) lock.wait(pause)
                if (hurry) { hurry = false; pause = 5_000L }
            }
            lastHeard = SystemClock.elapsedRealtime()
        }
    }

    private fun sync() {
        wake.acquire(60_000)
        main.post {
            if (engine != null) { again = true; return@post }
            if (!running) return@post
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            val next = FlutterEngine(this)
            engine = next
            val finish = Runnable { finish(next) }
            MethodChannel(next.dartExecutor.binaryMessenger, "muse/listen").setMethodCallHandler { _, result -> result.success(null); main.removeCallbacks(finish); main.post(finish) }
            main.postDelayed(finish, 55_000) // never keep the phone awake for a stuck sync
            next.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "package:muse_mobile/data/background.dart", "syncNow"))
        }
    }

    private fun finish(done: FlutterEngine) {
        if (engine !== done) return
        done.destroy()
        engine = null
        if (again) { again = false; sync() } else if (wake.isHeld) wake.release()
    }
}

/** After a restart or an update of the app. */
class ListenAgain : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (context.getDatabasePath("muse.db").exists()) ListenService.start(context)
    }
}
