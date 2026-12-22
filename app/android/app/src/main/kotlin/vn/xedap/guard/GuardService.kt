package vn.xedap.guard

import android.Manifest
import android.annotation.SuppressLint
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.location.Location
import android.location.LocationManager
import android.media.AudioAttributes
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.speech.tts.TextToSpeech
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

/**
 * Dịch vụ chạy nền: giữ kết nối Bluetooth với xe và làm mọi việc canh xe / báo động,
 * kể cả khi màn hình tắt. Logic giống trang xedap.html.
 */
@SuppressLint("MissingPermission")
class GuardService : Service() {

    companion object {
        const val ACTION_START = "vn.xedap.guard.START"
        const val ACTION_STOP = "vn.xedap.guard.STOP"
        const val ACTION_MUTE = "vn.xedap.guard.MUTE"

        private const val CH_GUARD = "guard"
        private const val CH_ALARM = "alarm"
        private const val CH_WARN = "warn"
        private const val NOTIF_GUARD = 1
        private const val NOTIF_ALARM = 2
        private const val NOTIF_WARN = 3

        /** Dịch vụ đang chạy (null = chưa chạy) */
        var instance: GuardService? = null
            private set

        /** Màn hình chính đang mở (để bật màn hình báo động ngay) */
        var uiVisible = false

        /** Ứng dụng đang mở thì giao cho Flutter tắt hẳn (lưu chuyến đang ghi, đọc thông báo, đóng app) */
        var onShutdown: (() -> Unit)? = null

        /** Đang ghi chuyến đi (Flutter báo sang): việc nhắc tắt app để bên đó lo */
        var riding = false

        private const val ACTION_OFF_CHECK = "vn.xedap.guard.OFF_CHECK"

        /** Hàm vẽ lại giao diện, gọi trên luồng chính */
        val listeners = mutableSetOf<() -> Unit>()

        fun start(ctx: Context) {
            val i = Intent(ctx, GuardService::class.java).setAction(ACTION_START)
            ctx.startForegroundService(i)
        }

        const val EVENTS_FILE = "guard_events.jsonl"

        /** Lịch sử báo động, mới nhất trước (mỗi dòng một JSON) */
        fun readEvents(ctx: Context): List<String> = try {
            File(ctx.filesDir, EVENTS_FILE).readLines().filter { it.isNotBlank() }.reversed()
        } catch (e: Exception) {
            emptyList()
        }

        fun clearEvents(ctx: Context) {
            try { File(ctx.filesDir, EVENTS_FILE).delete() } catch (e: Exception) { }
        }
    }

    // ---------- Trạng thái cho giao diện ----------
    var connected = false       // đã nối Bluetooth
        private set
    var linked = false          // đã ghép đôi và đang nhận dữ liệu
        private set
    var guard = false           // đang canh xe
        private set
    var sleeping = false        // xe đã tắt (bấm Tắt xe từ xa / mạch báo 'Z')
        private set
    var last: Status? = null
        private set
    var rssiAvg: Int? = null
        private set
    var alarmTitle = ""
        private set
    var alarmMsg = ""
        private set
    val logLines = ArrayDeque<String>()
    lateinit var siren: Siren
        private set

    private lateinit var prefs: Prefs
    private val handler = Handler(Looper.getMainLooper())
    private var gatt: BluetoothGatt? = null
    private var chSt: BluetoothGattCharacteristic? = null
    private var chCmd: BluetoothGattCharacteristic? = null
    private var ready = false              // đã bật nhận dữ liệu (notify)
    private var setupTries = 0
    private var bondAsked = false
    private val cmdQueue = ArrayDeque<String>()
    private var writing = false

    private var rxCount = 0
    private var lastRx = 0L
    private var lostAlarmed = false
    private var manualClose = false
    private var reconnectPending = false
    private var weakCount = 0
    private var earlyWarned = false
    private var lowBattWarned = false
    private var noSensorWarned = false
    private var vibWarnAt = 0L
    private var vibQuietUntil = 0L
    private var zoneLogAt = 0L
    private var guardPendingUntil = 0L
    private var lostWhileGuard = false
    private val rssiHist = ArrayDeque<Int>()
    private var wakeLock: PowerManager.WakeLock? = null
    private var awayCount = 0
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val pendingSpeech = ArrayDeque<String>()

    private val nm by lazy { getSystemService(NotificationManager::class.java) }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        prefs = Prefs(this)
        siren = Siren(this)
        initTts()
        createChannels()
        registerReceiver(btReceiver, IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED))
        val f = IntentFilter(ACTION_OFF_CHECK)
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(offCheckReceiver, f, Context.RECEIVER_NOT_EXPORTED)
        else @Suppress("UnspecifiedRegisterReceiverFlag") registerReceiver(offCheckReceiver, f)
        handler.post(tick)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                // Nút "Tắt hẳn" trên thông báo
                val ui = onShutdown
                if (ui != null) ui() else {
                    stopFromNotice()
                }
                return START_NOT_STICKY
            }
            ACTION_MUTE -> {
                mute()
                return START_STICKY
            }
        }
        if (!goForeground()) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (gatt == null && !reconnectPending) connect()
        return START_STICKY
    }

    override fun onDestroy() {
        instance = null
        handler.removeCallbacksAndMessages(null)
        try { unregisterReceiver(btReceiver) } catch (e: Exception) { }
        try { unregisterReceiver(offCheckReceiver) } catch (e: Exception) { }
        setOffAlarm(null)
        if (offShown) OffReminder.cancel(this)
        closeGatt()
        siren.stop()
        releaseWakeLock()
        nm.cancel(NOTIF_ALARM)
        try { tts?.shutdown() } catch (e: Exception) { }
        tts = null
        notifyUi()
        super.onDestroy()
    }

    // =====================================================================
    //  Giọng nói tiếng Việt (phát qua tai nghe Bluetooth nếu đang kết nối)
    // =====================================================================
    private fun initTts() {
        tts = TextToSpeech(this) { st ->
            handler.post {
                val t = tts ?: return@post
                if (st == TextToSpeech.SUCCESS) {
                    try {
                        t.language = Locale("vi", "VN")
                        t.setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                .build()
                        )
                    } catch (e: Exception) { }
                    ttsReady = true
                    while (pendingSpeech.isNotEmpty()) speak(pendingSpeech.removeFirst())
                }
            }
        }
    }

    fun speak(text: String) {
        if (!prefs.guardVoice) return
        if (!ttsReady) {
            if (pendingSpeech.size < 5) pendingSpeech.addLast(text)
            return
        }
        try { tts?.speak(text, TextToSpeech.QUEUE_ADD, null, "g${System.nanoTime()}") } catch (e: Exception) { }
    }

    // =====================================================================
    //  Vị trí đỗ xe + lịch sử báo động
    // =====================================================================
    @SuppressLint("MissingPermission")
    fun savePark() {
        if (checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) return
        val lm = getSystemService(LocationManager::class.java) ?: return
        fun store(l: Location?) {
            if (l == null) return
            prefs.setPark(l.latitude, l.longitude)
            notifyUi()
        }
        val last = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER, LocationManager.PASSIVE_PROVIDER)
            .mapNotNull { try { lm.getLastKnownLocation(it) } catch (e: Exception) { null } }
            .maxByOrNull { it.time }
        if (last != null && System.currentTimeMillis() - last.time < 120_000) store(last)
        if (Build.VERSION.SDK_INT >= 30) {
            try {
                lm.getCurrentLocation(LocationManager.GPS_PROVIDER, null, mainExecutor) { l -> store(l ?: last) }
            } catch (e: Exception) { store(last) }
        } else {
            store(last)
        }
    }

    private fun addEvent(kind: String, title: String, msg: String) {
        try {
            val o = JSONObject()
                .put("t", System.currentTimeMillis())
                .put("k", kind)
                .put("title", title)
                .put("msg", msg)
            if (prefs.parkTime > 0) o.put("lat", prefs.parkLat).put("lng", prefs.parkLng)
            val f = File(filesDir, EVENTS_FILE)
            f.appendText(o.toString() + "\n")
            val lines = f.readLines()
            if (lines.size > 300) f.writeText(lines.takeLast(200).joinToString("\n", postfix = "\n"))
        } catch (e: Exception) { }
    }

    // =====================================================================
    //  Thông báo
    // =====================================================================
    private fun createChannels() {
        nm.createNotificationChannel(
            NotificationChannel(CH_GUARD, "Đang canh xe (chạy nền)", NotificationManager.IMPORTANCE_LOW).apply {
                setShowBadge(false)
            }
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_ALARM, "Báo động", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null)           // còi do app tự phát (kênh báo thức)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_WARN, "Cảnh báo nhẹ", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
    }

    private fun pi(code: Int, intent: Intent, activity: Boolean): PendingIntent {
        val f = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        return if (activity) PendingIntent.getActivity(this, code, intent, f)
        else PendingIntent.getService(this, code, intent, f)
    }

    private fun openAppIntent() = pi(10, Intent(this, MainActivity::class.java).putExtra("tab", "guard")
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), true)

    private fun guardNotification(): Notification {
        val title = when {
            guard && linked -> "🔒 Đang canh xe"
            linked -> "Đã kết nối – chưa canh"
            sleeping -> "😴 Xe đã tắt – bật lại công tắc để dùng"
            prefs.deviceAddr.isEmpty() -> "Chưa chọn xe"
            else -> "Đang tìm xe… (bật công tắc xe)"
        }
        val text = last?.let { s ->
            val r = rssiAvg
            (if (r != null) "${distWord(r)} ${distText(r)}" else "") + (if (s.vib != null) " · rung ${s.vib}" else "")
        } ?: "Mở app để xem chi tiết"
        val b = Notification.Builder(this, CH_GUARD)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppIntent())
            .addAction(Notification.Action.Builder(null as Icon?, "⏻ Tắt hẳn",
                pi(11, Intent(this, GuardService::class.java).setAction(ACTION_STOP), false)).build())
        if (siren.playing) {
            b.addAction(Notification.Action.Builder(null as Icon?, "🔇 Tắt âm thanh",
                pi(12, Intent(this, GuardService::class.java).setAction(ACTION_MUTE), false)).build())
        }
        return b.build()
    }

    private fun goForeground(): Boolean = try {
        val n = guardNotification()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIF_GUARD, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(NOTIF_GUARD, n)
        }
        true
    } catch (e: Exception) {
        addLog("Không chạy nền được: ${e.message}")
        false
    }

    private fun updateNotification() {
        try { nm.notify(NOTIF_GUARD, guardNotification()) } catch (e: Exception) { }
    }

    // =====================================================================
    //  Báo động / cảnh báo
    // =====================================================================
    private fun raiseAlarm(title: String, msg: String, say: String? = null) {
        alarmTitle = title
        alarmMsg = msg
        siren.start()
        addLog("⚠️ $msg")
        addEvent("alarm", title, msg)
        speak(say ?: msg)
        val full = pi(13, Intent(this, AlarmActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), true)
        val n = Notification.Builder(this, CH_ALARM)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle(title)
            .setContentText(msg)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setFullScreenIntent(full, true)     // màn hình tắt/khoá: bật thẳng màn hình báo động
            .setContentIntent(full)
            .setAutoCancel(true)
            .addAction(Notification.Action.Builder(null as Icon?, "🔇 TẮT ÂM THANH",
                pi(14, Intent(this, GuardService::class.java).setAction(ACTION_MUTE), false)).build())
            .build()
        try { nm.notify(NOTIF_ALARM, n) } catch (e: Exception) { }
        if (uiVisible) {
            try {
                startActivity(Intent(this, AlarmActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } catch (e: Exception) { }
        }
        updateNotification()
        notifyUi()
    }

    /** Tắt âm thanh lần này nhưng vẫn giữ canh */
    fun mute() {
        if (siren.playing) addLog("🔇 Đã tắt âm thanh (vẫn canh xe nếu đang bật)")
        siren.stop()
        nm.cancel(NOTIF_ALARM)
        updateNotification()
        notifyUi()
    }

    /** Cảnh báo nhẹ. say: câu đọc qua tai nghe; event: ghi vào lịch sử báo động */
    private fun warn(msg: String, say: String? = null, event: String? = null) {
        addLog("🔔 $msg")
        if (say != null) speak(say)
        if (event != null) addEvent(event, event, msg)
        siren.beep()
        val n = Notification.Builder(this, CH_WARN)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle("Canh xe")
            .setContentText(msg)
            .setStyle(Notification.BigTextStyle().bigText(msg))
            .setContentIntent(openAppIntent())
            .setAutoCancel(true)
            .build()
        try { nm.notify(NOTIF_WARN, n) } catch (e: Exception) { }
    }

    private fun lostAlarm(reason: String) {
        if (lostAlarmed || manualClose || sleeping || !guard) return
        lostAlarmed = true
        raiseAlarm("🚨 MẤT KẾT NỐI", "$reason Xe có thể đã bị dắt đi!",
            "Mất kết nối với xe! Xe có thể đã bị dắt đi!")
    }

    fun testSiren() {
        if (siren.playing) siren.stop() else siren.start(3000)
        notifyUi()
    }

    // =====================================================================
    //  Nhật ký & giao diện
    // =====================================================================
    private val timeFmt = SimpleDateFormat("HH:mm:ss", Locale.getDefault())

    fun addLog(msg: String) {
        logLines.addFirst("${timeFmt.format(Date())}  $msg")
        while (logLines.size > 100) logLines.removeLast()
        notifyUi()
    }

    private fun notifyUi() {
        for (l in listeners.toList()) l()
    }

    // =====================================================================
    //  Canh xe
    // =====================================================================
    /** Bật/tắt canh từ người dùng. Trả về false nếu chưa kết nối được để bật canh. */
    fun setGuard(on: Boolean, quiet: Boolean = false, savePark: Boolean = true): Boolean {
        if (on && !linked) {
            warn("Chưa kết nối với xe – chưa bật canh được")
            return false
        }
        prefs.armAway = false
        awayCount = 0
        if (on && savePark) savePark()
        if (!quiet) speak(if (on) "Đã bật canh xe." else "Đã tắt canh xe.")
        setGuardLocal(on)
        weakCount = 0; earlyWarned = false; lostAlarmed = false
        vibWarnAt = 0; vibQuietUntil = 0
        addLog(if (on) "Bật canh xe" else "Tắt canh xe")
        if (linked) {
            guardPendingUntil = SystemClock.elapsedRealtime() + 3000  // chờ mạch xác nhận
            send(if (on) "ARM" else "DISARM")
        }
        return true
    }

    private fun setGuardLocal(on: Boolean) {
        guard = on
        if (on) acquireWakeLock() else releaseWakeLock()
        updateNotification()
        notifyUi()
    }

    /** Tắt xe từ xa: mạch ngủ, chỉ chạy lại khi tắt công tắc rồi bật lại */
    fun sleepBike() {
        if (!linked) return
        sleeping = true
        setGuardLocal(false)
        vibWarnAt = 0; weakCount = 0; earlyWarned = false
        send("SLEEP")
        addLog("😴 Đã gửi lệnh tắt xe. Muốn dùng lại: tắt công tắc rồi bật lại.")
    }

    fun ownerNear(): Boolean {
        val r = rssiAvg ?: return false
        return prefs.zoneOn && rssiHist.isNotEmpty() && r > prefs.zone
    }

    /** Lấy tín hiệu trung bình hiện tại làm ranh giới vùng an toàn; trả về giá trị đặt hoặc null */
    fun zoneFromHere(): Int? {
        if (rssiHist.size < 3) return null
        val v = (rssiAvg ?: return null).coerceIn(-95, -50)
        prefs.zone = v
        prefs.zoneOn = true
        addLog("📍 Đã đặt ranh giới vùng an toàn: $v dBm (${distText(v)}). Xa hơn chỗ này thì rung mới báo.")
        return v
    }

    fun sendSettings() {
        if (!linked) return
        send("VIB:${prefs.vibTh}")
        send(if (prefs.usbPower) "SRC:USB" else "SRC:NIMH")
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(PowerManager::class.java)
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "xedap:guard").apply {
            setReferenceCounted(false)
            acquire(24 * 60 * 60 * 1000L)
        }
    }

    private fun releaseWakeLock() {
        try { if (wakeLock?.isHeld == true) wakeLock?.release() } catch (e: Exception) { }
        wakeLock = null
    }

    // =====================================================================
    //  Nhắc tắt app: nối (hoặc đang tìm) xe mà không canh, app không mở
    // =====================================================================
    val offNag = OffNag()
    private var offShown = false
    private var offAlarmAt: Long? = null

    /** Tắt hẳn từ nút trên thông báo khi giao diện không còn chạy */
    fun stopFromNotice() {
        speak("Đã tắt hẳn Hành Trình. Ứng dụng không còn chạy nền.")
        stopGuardService(if (ttsReady && prefs.guardVoice) 3500L else 0L)
    }

    private fun offCheck(now: Long) {
        val busy = guard || prefs.armAway || riding
        val min = prefs.offMin
        if (offNag.feed(now, busy, uiVisible, min)) {
            offShown = true
            val m = offNag.minutes(now)
            OffReminder.show(
                this, "Tắt app cho đỡ tốn pin?",
                if (linked) "App nối với xe $m phút rồi mà không canh xe."
                else "App chạy nền $m phút rồi mà chưa nối được với xe.",
                "Tắt hẳn",
            )
            if (prefs.offSay && ttsReady && !OffReminder.night()) {
                try { tts?.speak(OffReminder.SAY, TextToSpeech.QUEUE_ADD, null, "off$now") } catch (e: Exception) { }
            }
            addLog("Nhắc tắt app cho đỡ tốn pin")
        } else if (offShown && (busy || uiVisible)) {
            offShown = false
            if (!riding) OffReminder.cancel(this)
        }
        setOffAlarm(offNag.dueAt(min))
    }

    /** Màn hình tắt thì bộ đếm mỗi giây có thể ngủ theo máy: hẹn hệ thống đánh thức đúng lúc cần nhắc */
    private fun setOffAlarm(at: Long?) {
        if (at == offAlarmAt) return
        offAlarmAt = at
        val am = getSystemService(AlarmManager::class.java) ?: return
        val p = PendingIntent.getBroadcast(this, 43, Intent(ACTION_OFF_CHECK).setPackage(packageName),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        try {
            if (at == null) am.cancel(p)
            else am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at + 500, p)
        } catch (e: Exception) { }
    }

    private val offCheckReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) = offCheck(SystemClock.elapsedRealtime())
    }

    // Mỗi giây: phát hiện mất tín hiệu sớm hơn sự kiện ngắt kết nối
    private val tick = object : Runnable {
        override fun run() {
            val now = SystemClock.elapsedRealtime()
            if (connected && rxCount > 0 && !sleeping && now - lastRx > Proto.STALE_MS) {
                lostAlarm("Không nhận được tín hiệu từ xe.")
            }
            offCheck(now)
            handler.postDelayed(this, 1000)
        }
    }

    // =====================================================================
    //  Xử lý gói trạng thái (giống onStatus() của trang web)
    // =====================================================================
    private fun onStatusText(text: String) {
        val s = Status.parse(text) ?: return
        val now = SystemClock.elapsedRealtime()
        lastRx = now
        lostAlarmed = false
        if (++rxCount == 1) {
            linked = true
            if (sleeping) {
                sleeping = false
                warn("Xe đã bật lại và kết nối")
            }
            addLog("Đã ghép đôi, đang nhận dữ liệu từ xe")
            sendSettings()  // mạch dùng cùng ngưỡng rung và loại nguồn với app
        }
        last = s

        // Mạch là nơi giữ trạng thái canh: công tắc "Canh xe" đi theo mạch
        s.guard?.let { g ->
            if (now > guardPendingUntil && !sleeping) {
                val want = g != 'D'
                if (guard != want) {
                    setGuardLocal(want)
                    if (!want && lostWhileGuard) warn("Xe đã tắt rồi bật lại nên không còn canh – bật lại Canh xe nếu cần")
                    else addLog(if (want) "Mạch đang canh xe – đã bật Canh xe" else "Mạch không canh – đã tắt Canh xe")
                }
            }
            lostWhileGuard = false
        }

        val r = s.rssi
        if (r != 0) {
            rssiHist.addLast(r)
            while (rssiHist.size > Proto.RSSI_AVG_N) rssiHist.removeFirst()
            rssiAvg = rssiHist.average().roundToInt()
        }

        // Tự bật canh khi người dùng rời xa xe (chọn sau khi kết thúc chuyến đi)
        val avg = rssiAvg
        if (prefs.armAway && !guard && !sleeping && avg != null && rssiHist.size >= 3) {
            if (avg <= prefs.zone) {
                if (++awayCount >= 5) {
                    setGuard(true, quiet = true, savePark = false)
                    addLog("🚶 Bạn đã rời xa xe – đã tự bật canh xe")
                    speak("Bạn đã rời xa xe. Đã tự bật canh xe.")
                }
            } else {
                awayCount = 0
            }
        }

        // Cảnh báo sớm: tín hiệu yếu liên tục vài giây khi đang canh
        val early = prefs.early
        if (guard && r != 0 && r <= early) {
            if (++weakCount >= Proto.EARLY_COUNT && !earlyWarned) {
                earlyWarned = true
                warn("Xe đang ra xa (tín hiệu $r dBm)", "Chú ý! Xe đang ra xa!", "Xe ra xa")
            }
        } else {
            weakCount = 0
            if (r > early + 5) earlyWarned = false
        }

        // Rung: lần 1 cảnh báo nhẹ, rung tiếp trong 15 giây -> hú còi
        s.vib?.let { v ->
            val vth = prefs.vibTh
            if (guard && v >= vth && ownerNear()) {
                vibWarnAt = 0  // đang ở gần: không tính rung này
                if (now - zoneLogAt > 10000) {
                    zoneLogAt = now
                    addLog("Rung mức $v khi bạn ở gần xe (${rssiAvg} dBm) – bỏ qua")
                }
            } else if (guard && v >= vth && now > vibQuietUntil) {
                if (vibWarnAt != 0L && now - vibWarnAt < Proto.VIB_WINDOW_MS) {
                    vibWarnAt = 0
                    vibQuietUntil = now + 30000  // không hú lặp lại mỗi giây
                    raiseAlarm("🚨 BÁO ĐỘNG", "Xe đang bị di chuyển / rung mạnh (mức $v)!",
                        "Báo động! Xe đang bị di chuyển!")
                } else {
                    vibWarnAt = now
                    vibQuietUntil = now + 3000  // lần rung sau ít nhất 3 giây mới tính là lần 2
                    warn("Xe bị rung (mức $v)", "Chú ý! Xe đang bị rung!", "Xe bị rung")
                }
            }
        }

        when (s.flag) {
            'Z' -> if (!sleeping) {
                sleeping = true
                setGuardLocal(false)
                vibWarnAt = 0; weakCount = 0; earlyWarned = false
                addLog("😴 Xe đã tắt. Muốn dùng lại: tắt công tắc rồi bật lại.")
            }
            'N' -> if (!noSensorWarned) {
                noSensorWarned = true
                warn("Không thấy cảm biến rung – không báo được khi xe bị rung")
            }
            'L' -> if (!lowBattWarned && !prefs.usbPower) {
                lowBattWarned = true
                warn("Pin trên xe yếu, hãy sạc pin sớm", "Pin trên xe yếu, hãy sạc pin sớm.")
            }
            'S' -> {
                setGuardLocal(false)
                raiseAlarm("🔋 PIN CẠN", "Pin trên xe đã cạn, thiết bị tắt để bảo vệ pin. Đã tự tắt canh xe để không báo nhầm.",
                    "Pin trên xe đã cạn. Đã tắt canh xe.")
            }
            '-' -> {
                noSensorWarned = false
                if (s.pct > 30) lowBattWarned = false
            }
        }
        updateNotification()
        notifyUi()
    }

    // =====================================================================
    //  Bluetooth
    // =====================================================================
    private fun adapter(): BluetoothAdapter? =
        (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter

    /** Chọn xe mới (từ màn hình chính) */
    fun selectDevice(addr: String, name: String) {
        prefs.deviceAddr = addr
        prefs.deviceName = name
        manualClose = true
        closeGatt()
        sleeping = false
        resetLink()
        connect()
    }

    private fun connect() {
        reconnectPending = false
        val addr = prefs.deviceAddr
        if (addr.isEmpty()) {
            notifyUi(); updateNotification()
            return
        }
        val ad = adapter()
        if (ad == null || !ad.isEnabled) {
            addLog("Bluetooth đang tắt – bật Bluetooth để kết nối với xe")
            notifyUi(); updateNotification()
            return  // btReceiver sẽ kết nối lại khi Bluetooth bật
        }
        manualClose = false
        val dev = try { ad.getRemoteDevice(addr) } catch (e: Exception) { null } ?: return
        // autoConnect = true: Android tự nối khi xe phát tín hiệu (bật công tắc), kể cả lúc màn hình tắt
        gatt = try {
            dev.connectGatt(this, true, gattCb, BluetoothDevice.TRANSPORT_LE)
        } catch (e: SecurityException) {
            addLog("Thiếu quyền Bluetooth – mở app để cấp quyền")
            null
        }
        notifyUi(); updateNotification()
    }

    private fun scheduleReconnect(delayMs: Long) {
        if (reconnectPending) return
        reconnectPending = true
        handler.postDelayed({ if (reconnectPending) connect() }, delayMs)
    }

    private fun resetLink() {
        connected = false
        linked = false
        ready = false
        chSt = null
        chCmd = null
        rxCount = 0
        setupTries = 0
        bondAsked = false
        cmdQueue.clear()
        writing = false
        rssiHist.clear()
        rssiAvg = null
    }

    private fun closeGatt() {
        val g = gatt
        gatt = null
        try { g?.disconnect() } catch (e: Exception) { }
        try { g?.close() } catch (e: Exception) { }
        resetLink()
    }

    private fun onDisconnected() {
        val wasConnected = connected
        try { gatt?.close() } catch (e: Exception) { }
        gatt = null
        resetLink()
        if (manualClose) {
            notifyUi(); updateNotification()
            return
        }
        if (sleeping) {
            addLog("Xe đã tắt – app sẽ tự kết nối lại khi bật lại công tắc")
        } else if (wasConnected) {
            addLog("Mất kết nối")
            if (guard) lostWhileGuard = true
            if (prefs.armAway && !guard) {
                prefs.armAway = false
                warn("Mất kết nối trước khi kịp tự bật canh xe",
                    "Mất kết nối với xe trước khi kịp bật canh. Hãy kiểm tra xe.")
            }
            lostAlarm("Mất kết nối Bluetooth với xe.")
        }
        notifyUi(); updateNotification()
        scheduleReconnect(1500)
    }

    /** Dừng hẳn chạy nền (nút "Tắt hẳn"); [extraDelay]: chờ đọc xong câu thông báo */
    fun stopGuardService(extraDelay: Long = 0L) {
        prefs.stopped = true
        prefs.armAway = false
        if (linked && guard) send("DISARM")
        handler.postDelayed({
            manualClose = true
            closeGatt()
            siren.stop()
            releaseWakeLock()
            guard = false
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }, maxOf(extraDelay, if (linked) 600L else 0L))
    }

    // ---------- Các bước sau khi nối: đọc trạng thái (để điện thoại hỏi PIN) -> bật notify ----------
    private fun retrySetup(step: () -> Unit) {
        if (++setupTries > 30) {
            addLog("⚠ Chưa ghép đôi được với xe. Thử: Chọn xe lại, nhập đúng PIN khi được hỏi.")
            return
        }
        handler.postDelayed({ if (gatt != null && connected) step() }, 2000)
    }

    private fun isAuthError(status: Int) = status == 5 || status == 8 || status == 15 || status == 137

    private fun askBondIfNeeded(status: Int) {
        val dev = gatt?.device ?: return
        if (isAuthError(status) && !bondAsked && dev.bondState == BluetoothDevice.BOND_NONE) {
            bondAsked = true
            addLog("Ghép đôi với xe: nhập mã PIN khi điện thoại hỏi")
            try { dev.createBond() } catch (e: Exception) { }
        }
    }

    private fun readStatus() {
        val g = gatt ?: return
        val c = chSt ?: return
        val ok = try { g.readCharacteristic(c) } catch (e: Exception) { false }
        if (!ok) retrySetup(::readStatus)
    }

    @Suppress("DEPRECATION")
    private fun enableNotify() {
        val g = gatt ?: return
        val c = chSt ?: return
        try { g.setCharacteristicNotification(c, true) } catch (e: Exception) { }
        val d = c.getDescriptor(Proto.CCCD)
        if (d == null) {
            ready = true
            return
        }
        val v = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
        val ok = try {
            if (Build.VERSION.SDK_INT >= 33) g.writeDescriptor(d, v) == 0
            else { d.value = v; g.writeDescriptor(d) }
        } catch (e: Exception) { false }
        if (!ok) retrySetup(::enableNotify)
    }

    // ---------- Gửi lệnh (lần lượt từng lệnh) ----------
    fun send(cmd: String) {
        cmdQueue.addLast(cmd)
        writeNext()
    }

    @Suppress("DEPRECATION")
    private fun writeNext() {
        if (writing || !ready) return
        val g = gatt ?: return
        val c = chCmd ?: return
        val cmd = cmdQueue.removeFirstOrNull() ?: return
        val bytes = cmd.toByteArray(Charsets.UTF_8)
        val ok = try {
            if (Build.VERSION.SDK_INT >= 33) {
                g.writeCharacteristic(c, bytes, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) == 0
            } else {
                c.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                c.value = bytes
                g.writeCharacteristic(c)
            }
        } catch (e: Exception) { false }
        if (ok) {
            writing = true
            addLog("→ $cmd")
            // Phòng khi không có phản hồi: 3 giây sau cho gửi lệnh tiếp
            handler.postDelayed({ if (writing) { writing = false; writeNext() } }, 3000)
        } else {
            cmdQueue.addFirst(cmd)
            handler.postDelayed({ writeNext() }, 500)
        }
    }

    // ---------- Sự kiện Bluetooth (chạy trên luồng Bluetooth -> chuyển sang luồng chính) ----------
    private val gattCb = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            handler.post {
                if (g != gatt) return@post
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    connected = true
                    addLog("Đã nối Bluetooth với xe")
                    handler.postDelayed({ if (g == gatt) g.discoverServices() }, 300)
                    notifyUi(); updateNotification()
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    onDisconnected()
                }
            }
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            handler.post {
                if (g != gatt) return@post
                val svc = g.getService(Proto.SVC)
                if (svc == null) {
                    addLog("⚠ Thiết bị này không phải xe XeDap (không thấy dịch vụ)")
                    return@post
                }
                chSt = svc.getCharacteristic(Proto.ST)
                chCmd = svc.getCharacteristic(Proto.CMD)
                setupTries = 0
                readStatus()
            }
        }

        @Deprecated("Android < 13")
        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            if (Build.VERSION.SDK_INT >= 33) return  // Android 13+ dùng hàm mới bên dưới (tránh xử lý 2 lần)
            @Suppress("DEPRECATION") val v = c.value ?: ByteArray(0)
            onRead(g, v, status)
        }

        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) {
            onRead(g, value, status)
        }

        private fun onRead(g: BluetoothGatt, value: ByteArray, status: Int) {
            handler.post {
                if (g != gatt) return@post
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    val t = String(value, Charsets.UTF_8)
                    if (t.contains(',')) onStatusText(t)
                    setupTries = 0
                    enableNotify()
                } else {
                    askBondIfNeeded(status)
                    retrySetup(::readStatus)
                }
            }
        }

        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
            handler.post {
                if (g != gatt) return@post
                if (status == BluetoothGatt.GATT_SUCCESS) {
                    ready = true
                    writeNext()
                } else {
                    askBondIfNeeded(status)
                    retrySetup(::enableNotify)
                }
            }
        }

        @Deprecated("Android < 13")
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT >= 33) return
            @Suppress("DEPRECATION") val v = c.value ?: return
            val t = String(v, Charsets.UTF_8)
            handler.post { if (g == gatt) onStatusText(t) }
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            val t = String(value, Charsets.UTF_8)
            handler.post { if (g == gatt) onStatusText(t) }
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            handler.post {
                if (g != gatt) return@post
                writing = false
                if (status != BluetoothGatt.GATT_SUCCESS) addLog("Lỗi gửi lệnh (mã $status)")
                writeNext()
            }
        }
    }

    // Bluetooth của điện thoại bật/tắt
    private val btReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            when (intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, -1)) {
                BluetoothAdapter.STATE_ON -> {
                    addLog("Bluetooth đã bật")
                    if (gatt == null) scheduleReconnect(1000)
                }
                BluetoothAdapter.STATE_TURNING_OFF, BluetoothAdapter.STATE_OFF -> {
                    if (gatt != null || connected) {
                        val wasLinked = connected
                        try { gatt?.close() } catch (e: Exception) { }
                        gatt = null
                        resetLink()
                        reconnectPending = false
                        if (wasLinked && guard && !sleeping) {
                            lostWhileGuard = true
                            lostAlarm("Bluetooth của điện thoại bị tắt.")
                        }
                        notifyUi(); updateNotification()
                    }
                }
            }
        }
    }
}
