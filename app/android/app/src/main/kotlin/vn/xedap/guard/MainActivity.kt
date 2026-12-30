package vn.xedap.guard

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationManager
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import android.telephony.SmsManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** FileProvider riêng (không trùng với FileProvider của thư viện share_plus) */
class XeFileProvider : FileProvider()

/**
 * Màn hình duy nhất của app (giao diện Flutter). Lớp này là cầu nối giữa giao diện Flutter
 * và phần canh xe viết bằng Kotlin (GuardService, Siren, AlarmActivity), cùng vài việc
 * chỉ làm được bằng Android gốc: quét Bluetooth, quyền, chạy nền, chia sẻ thẳng vào từng app.
 */
@SuppressLint("MissingPermission")
class MainActivity : FlutterFragmentActivity() {

    private val handler = Handler(Looper.getMainLooper())
    private lateinit var prefs: Prefs
    private var events: EventChannel.EventSink? = null
    private var pushPosted = false
    private val listener: () -> Unit = { schedulePush() }
    private var permResult: MethodChannel.Result? = null
    private var pendingTab: String? = null
    private var heart: HeartLink? = null
    private var heartEvents: EventChannel.EventSink? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        prefs = Prefs(this)
        pendingTab = intent?.getStringExtra("tab")
        wakeForAlarm(intent)
        val messenger = engine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "xedap/guard").setMethodCallHandler(::handle)
        engine.platformViewsController.registry.registerViewFactory("xedap/learn", LearnFactory(this, messenger))
        EventChannel(messenger, "xedap/guard/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) {
                events = sink
                GuardService.listeners.add(listener)
                GuardService.onShutdown = { runOnUiThread { events?.success(mapOf("shutdown" to true)) } }
                OffReminder.onKeep = { runOnUiThread { events?.success(mapOf("offKeep" to true)) } }
                schedulePush()
            }

            override fun onCancel(args: Any?) {
                events = null
                GuardService.listeners.remove(listener)
                GuardService.onShutdown = null
                OffReminder.onKeep = null
                GuardService.riding = false
            }
        })
        val link = HeartLink(applicationContext) { heartEvents?.success(it) }
        heart = link
        EventChannel(messenger, "xedap/heart/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(args: Any?, sink: EventChannel.EventSink) { heartEvents = sink }
            override fun onCancel(args: Any?) { heartEvents = null }
        })
        MethodChannel(messenger, "xedap/heart").setMethodCallHandler { call, result ->
            when (call.method) {
                "scan" -> when {
                    !hasBtPermissions() -> result.error("perm", "Chưa cho phép Bluetooth", null)
                    adapter()?.isEnabled != true -> result.error("btoff", "Bluetooth đang tắt. Hãy bật rồi tìm lại.", null)
                    else -> link.scan { list, err ->
                        if (list != null) result.success(list) else result.error("scan", err, null)
                    }
                }
                "connect" -> {
                    if (!hasBtPermissions()) result.error("perm", "Chưa cho phép Bluetooth", null)
                    else {
                        link.connect(call.argument<String>("addr") ?: "", call.argument<String>("name") ?: "")
                        result.success(null)
                    }
                }
                "disconnect" -> { link.close(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        heartEvents = null
        GuardService.riding = false
        heart?.close()
        heart = null
        super.cleanUpFlutterEngine(engine)
    }

    override fun onResume() {
        super.onResume()
        GuardService.uiVisible = true
        schedulePush()
    }

    override fun onPause() {
        GuardService.uiVisible = false
        super.onPause()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        wakeForAlarm(intent)
        intent.getStringExtra("tab")?.let { events?.success(mapOf("openTab" to it)) }
    }

    /**
     * Báo thức đạp xe (thông báo id 8100..8199 của gói flutter_local_notifications) mở app:
     * cho hiện trên màn hình khoá và bật sáng màn hình – chỉ lúc này, xong thì tắt (alarmDone).
     */
    private fun wakeForAlarm(i: Intent?) {
        if (i?.action != "SELECT_NOTIFICATION") return
        val id = i.getIntExtra("notificationId", -1)
        if (id !in 8100..8199) return
        if (android.os.Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
    }

    /** Gộp nhiều lần thay đổi liên tiếp thành một lần gửi trạng thái sang Flutter */
    private fun schedulePush() {
        if (pushPosted) return
        pushPosted = true
        handler.postDelayed({
            pushPosted = false
            events?.success(state())
        }, 100)
    }

    // =====================================================================
    //  Trạng thái gửi sang giao diện
    // =====================================================================
    private fun state(): Map<String, Any?> {
        val s = GuardService.instance
        val st = s?.last
        return mapOf(
            "running" to (s != null),
            "connected" to (s?.connected == true),
            "linked" to (s?.linked == true),
            "guard" to (s?.guard == true),
            "sleeping" to (s?.sleeping == true),
            "siren" to (s?.siren?.playing == true),
            "alarmTitle" to (s?.alarmTitle ?: ""),
            "alarmMsg" to (s?.alarmMsg ?: ""),
            "pct" to st?.pct,
            "mv" to st?.mv,
            "flag" to st?.flag?.toString(),
            "vib" to st?.vib,
            "rssi" to s?.rssiAvg,
            "near" to (s?.ownerNear() == true),
            "addr" to prefs.deviceAddr,
            "name" to prefs.deviceName,
            "stopped" to prefs.stopped,
            "early" to prefs.early,
            "vibTh" to prefs.vibTh,
            "zoneOn" to prefs.zoneOn,
            "zone" to prefs.zone,
            "usb" to prefs.usbPower,
            "battOk" to ignoringBattery(),
            "fullScreenOk" to canFullScreen(),
            "maker" to Build.MANUFACTURER,
            "btPerm" to hasBtPermissions(),
            "btOn" to (adapter()?.isEnabled == true),
            "log" to (s?.logLines?.take(40)?.toList() ?: emptyList<String>()),
            "guardVoice" to prefs.guardVoice,
            "armAway" to prefs.armAway,
            "parkLat" to (if (prefs.parkTime > 0) prefs.parkLat else null),
            "parkLng" to (if (prefs.parkTime > 0) prefs.parkLng else null),
            "parkTime" to (if (prefs.parkTime > 0) prefs.parkTime else null),
        )
    }

    private var crashSiren: Siren? = null

    /** Gửi SMS tới từng số (tin dài tự chia nhỏ). Trả về số tin gửi được. */
    private fun sendSms(numbers: List<String>, text: String): Int {
        if (!granted(Manifest.permission.SEND_SMS)) return 0
        val sm: SmsManager = if (Build.VERSION.SDK_INT >= 31) getSystemService(SmsManager::class.java)
        else @Suppress("DEPRECATION") SmsManager.getDefault()
        var ok = 0
        for (n in numbers.map { it.trim() }.filter { it.isNotEmpty() }) {
            try {
                sm.sendMultipartTextMessage(n, null, sm.divideMessage(text), null, null)
                ok++
            } catch (e: Exception) { }
        }
        return ok
    }

    private fun callNumber(n: String): Boolean = try {
        val action = if (granted(Manifest.permission.CALL_PHONE)) Intent.ACTION_CALL else Intent.ACTION_DIAL
        startActivity(Intent(action, Uri.parse("tel:${n.trim()}")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (e: Exception) {
        false
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val s = GuardService.instance
        when (call.method) {
            "state" -> result.success(state())
            "takeTab" -> { result.success(pendingTab); pendingTab = null }
            "exitApp" -> { result.success(null); finishAndRemoveTask() }
            "alarmDone" -> {
                if (android.os.Build.VERSION.SDK_INT >= 27) {
                    setShowWhenLocked(false)
                    setTurnScreenOn(false)
                }
                result.success(null)
            }
            "start" -> {
                if (!hasBtPermissions()) { result.success(false); return }
                prefs.stopped = false
                GuardService.start(this)
                result.success(true)
            }
            "autoStart" -> {
                if (hasBtPermissions() && prefs.deviceAddr.isNotEmpty() && !prefs.stopped && s == null) {
                    GuardService.start(this)
                }
                result.success(null)
            }
            "stop" -> { s?.stopGuardService(); result.success(null) }
            "setGuard" -> result.success(
                s?.setGuard(
                    call.argument<Boolean>("on") ?: false,
                    quiet = call.argument<Boolean>("quiet") ?: false,
                    savePark = call.argument<Boolean>("savePark") ?: true,
                ) ?: false
            )
            "armAway" -> {
                prefs.armAway = call.arguments as Boolean
                if (prefs.armAway && s == null && hasBtPermissions() && prefs.deviceAddr.isNotEmpty()) {
                    prefs.stopped = false
                    GuardService.start(this)
                }
                schedulePush()
                result.success(null)
            }
            "setPark" -> {
                prefs.setPark(call.argument<Double>("lat") ?: 0.0, call.argument<Double>("lng") ?: 0.0)
                schedulePush()
                result.success(null)
            }
            "events" -> result.success(GuardService.readEvents(this))
            "riding" -> { GuardService.riding = call.arguments as Boolean; result.success(null) }
            "offPrefs" -> {
                call.argument<Int>("min")?.let { prefs.offMin = it }
                call.argument<Boolean>("say")?.let { prefs.offSay = it }
                result.success(null)
            }
            "offNotice" -> {
                OffReminder.show(this, call.argument<String>("title") ?: "",
                    call.argument<String>("text") ?: "", call.argument<String>("off") ?: "Tắt hẳn")
                result.success(null)
            }
            "offCancel" -> { OffReminder.cancel(this); result.success(null) }
            "clearEvents" -> { GuardService.clearEvents(this); result.success(null) }
            "askPerms" -> {
                val list = (call.arguments as List<*>).filterIsInstance<String>()
                val missing = list.filterNot(::granted)
                if (missing.isEmpty()) { result.success(true); return }
                permResult?.success(false)
                permResult = result
                permCheck = list
                requestPermissions(missing.toTypedArray(), 4711)
            }
            "sendSms" -> result.success(
                sendSms((call.argument<List<*>>("numbers") ?: emptyList<String>()).filterIsInstance<String>(),
                    call.argument<String>("text") ?: "")
            )
            "call" -> result.success(callNumber(call.arguments as String))
            "notify" -> {
                showNotice(call.argument<Int>("id") ?: 100, call.argument<String>("title") ?: "",
                    call.argument<String>("text") ?: "", call.argument<String>("tab") ?: "maint")
                result.success(null)
            }
            "crashSiren" -> {
                if (call.arguments as Boolean) {
                    if (crashSiren == null) crashSiren = Siren(this).also { it.start() }
                } else {
                    crashSiren?.stop()
                    crashSiren = null
                }
                result.success(null)
            }
            "mute" -> { s?.mute(); result.success(null) }
            "testSiren" -> { s?.testSiren() ?: Siren(this).start(3000); result.success(null) }
            "sleepBike" -> { s?.sleepBike(); result.success(null) }
            "scan" -> scan(result)
            "pick" -> {
                val addr = call.argument<String>("addr") ?: ""
                val name = call.argument<String>("name") ?: "XeDap"
                prefs.deviceAddr = addr
                prefs.deviceName = name
                prefs.stopped = false
                if (s != null) s.selectDevice(addr, name) else GuardService.start(this)
                result.success(null)
            }
            "setPrefs" -> {
                call.argument<Int>("early")?.let { prefs.early = it }
                call.argument<Int>("vibTh")?.let { prefs.vibTh = it }
                call.argument<Boolean>("zoneOn")?.let { prefs.zoneOn = it }
                call.argument<Int>("zone")?.let { prefs.zone = it }
                call.argument<Boolean>("usb")?.let { prefs.usbPower = it }
                call.argument<Boolean>("guardVoice")?.let { prefs.guardVoice = it }
                if (call.hasArgument("vibTh") || call.hasArgument("usb")) s?.sendSettings()
                schedulePush()
                result.success(null)
            }
            "zoneFromHere" -> result.success(s?.zoneFromHere())
            "askPermissions" -> askPermissions(result)
            "enableBt" -> {
                try {
                    @Suppress("DEPRECATION")
                    startActivityForResult(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), 2)
                } catch (e: Exception) { }
                result.success(null)
            }
            "ignoreBattery" -> { askIgnoreBattery(); result.success(null) }
            "fullScreenSetting" -> { openFullScreenSetting(); result.success(null) }
            "oemSettings" -> { openOemSettings(); result.success(null) }
            "oemSteps" -> result.success(oemSteps())
            "installed" -> {
                val pkgs = call.arguments as List<*>
                result.success(pkgs.filterIsInstance<String>().filter(::isInstalled))
            }
            "shareTo" -> result.success(
                shareTo(
                    call.argument<String>("pkg") ?: "",
                    call.argument<String>("path") ?: "",
                    call.argument<String>("mime") ?: "image/png",
                    call.argument<String>("text") ?: "",
                )
            )
            "saveImage" -> result.success(saveImage(call.argument<String>("path") ?: ""))
            else -> result.notImplemented()
        }
    }

    // =====================================================================
    //  Quét Bluetooth tìm xe (8 giây, chỉ lấy thiết bị có dịch vụ XeDap)
    // =====================================================================
    private fun adapter(): BluetoothAdapter? =
        (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter

    private fun scan(result: MethodChannel.Result) {
        if (!hasBtPermissions()) { result.error("perm", "Chưa cấp quyền Bluetooth", null); return }
        val ad = adapter() ?: run { result.error("nobt", "Máy này không có Bluetooth", null); return }
        if (!ad.isEnabled) { result.error("btoff", "Bluetooth đang tắt", null); return }
        val scanner = ad.bluetoothLeScanner ?: run { result.error("scan", "Không quét được Bluetooth", null); return }
        val found = LinkedHashMap<String, Pair<String, Int>>()
        var failed: String? = null
        val cb = object : ScanCallback() {
            override fun onScanResult(type: Int, r: ScanResult) {
                val name = r.scanRecord?.deviceName ?: r.device.name ?: "XeDap"
                found[r.device.address] = name to r.rssi
            }

            override fun onScanFailed(errorCode: Int) { failed = "Quét Bluetooth lỗi (mã $errorCode)" }
        }
        val filters = listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(Proto.SVC)).build())
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        try {
            scanner.startScan(filters, settings, cb)
        } catch (e: Exception) {
            result.error("scan", "Không quét được: ${e.message}", null); return
        }
        handler.postDelayed({
            try { scanner.stopScan(cb) } catch (e: Exception) { }
            val f = failed
            if (f != null && found.isEmpty()) result.error("scan", f, null)
            else result.success(found.map { (a, v) -> mapOf("addr" to a, "name" to v.first, "rssi" to v.second) })
        }, 8000)
    }

    // =====================================================================
    //  Quyền Bluetooth + thông báo
    // =====================================================================
    private fun btPerms(): List<String> = if (Build.VERSION.SDK_INT >= 31)
        listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
    else listOf(Manifest.permission.ACCESS_FINE_LOCATION)

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED
    private fun hasBtPermissions() = btPerms().all(::granted)

    private fun askPermissions(result: MethodChannel.Result) {
        val need = btPerms().toMutableList()
        if (Build.VERSION.SDK_INT >= 33) need.add(Manifest.permission.POST_NOTIFICATIONS)
        val missing = need.filterNot(::granted)
        if (missing.isEmpty()) { result.success(true); return }
        permResult?.success(false)
        permResult = result
        permCheck = btPerms()
        requestPermissions(missing.toTypedArray(), 4711)
    }

    /** Các quyền phải có đủ thì lần xin quyền đang chờ mới tính là thành công */
    /** Thông báo thường (nhắc bảo dưỡng…): bấm vào mở app tại [tab] */
    private fun showNotice(id: Int, title: String, text: String, tab: String) {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            android.app.NotificationChannel("maint", "Nhắc bảo dưỡng xe", NotificationManager.IMPORTANCE_HIGH)
        )
        val open = android.app.PendingIntent.getActivity(
            this, 3000 + id,
            Intent(this, MainActivity::class.java).putExtra("tab", tab)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT
        )
        val n = android.app.Notification.Builder(this, "maint")
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(android.app.Notification.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        try { nm.notify(id, n) } catch (e: SecurityException) { }
    }

    private var permCheck: List<String> = emptyList()

    override fun onRequestPermissionsResult(code: Int, perms: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, perms, results)
        if (code == 4711) {
            permResult?.success(permCheck.all(::granted))
            permResult = null
            schedulePush()
        }
    }

    // =====================================================================
    //  Chạy nền: bỏ tối ưu pin + hướng dẫn theo hãng máy
    // =====================================================================
    private fun ignoringBattery(): Boolean =
        getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)

    private fun canFullScreen(): Boolean =
        Build.VERSION.SDK_INT < 34 || getSystemService(NotificationManager::class.java).canUseFullScreenIntent()

    private fun oem(): String = Build.MANUFACTURER.lowercase()

    private fun oemSteps(): String {
        val m = oem()
        val app = "Hành Trình"
        return when {
            m.contains("xiaomi") || m.contains("redmi") || m.contains("poco") ->
                "• Cài đặt > Ứng dụng > $app > Tiết kiệm pin: chọn \"Không giới hạn\"\n" +
                    "• Cùng trang đó: bật \"Tự khởi chạy\"\n" +
                    "• Quyền khác: cho phép \"Hiện trên màn hình khoá\" và \"Hiện cửa sổ bật lên khi chạy nền\"\n" +
                    "• Mở Đa nhiệm, nhấn giữ thẻ $app > bấm biểu tượng ổ khoá"
            m.contains("samsung") ->
                "• Cài đặt > Ứng dụng > $app > Pin: chọn \"Không hạn chế\"\n" +
                    "• Cài đặt > Chăm sóc thiết bị (Pin) > Giới hạn sử dụng nền: bỏ $app khỏi \"Ứng dụng ngủ\" / \"Ngủ sâu\", thêm vào \"Ứng dụng không bao giờ ngủ\""
            m.contains("oppo") || m.contains("realme") || m.contains("oneplus") ->
                "• Cài đặt > Pin > (Thêm cài đặt) > Tối ưu hoá mức sử dụng pin > $app: \"Không tối ưu\" / \"Cho phép hoạt động nền\"\n" +
                    "• Cài đặt > Ứng dụng > $app: bật \"Tự khởi động\"\n" +
                    "• Mở Đa nhiệm, bấm menu trên thẻ $app > Khoá"
            m.contains("vivo") || m.contains("iqoo") ->
                "• Cài đặt > Pin > Tiêu thụ điện nền cao: bật cho $app\n" +
                    "• i Manager > Quản lý ứng dụng > Tự khởi động: bật $app\n" +
                    "• Mở Đa nhiệm, kéo thẻ $app xuống để khoá"
            m.contains("huawei") || m.contains("honor") ->
                "• Cài đặt > Pin > Khởi chạy ứng dụng > $app: tắt \"Quản lý tự động\", bật cả 3 mục (tự khởi chạy, khởi chạy phụ, chạy nền)\n" +
                    "• Mở Đa nhiệm, kéo thẻ $app xuống để khoá"
            else ->
                "• Cài đặt > Ứng dụng > $app > Pin: chọn \"Không hạn chế\" (hoặc \"Không tối ưu\")"
        }
    }

    @SuppressLint("BatteryLife")
    private fun askIgnoreBattery() {
        try {
            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
        } catch (e: Exception) {
            try { startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) } catch (e2: Exception) { openAppDetails() }
        }
    }

    private fun openFullScreenSetting() {
        if (Build.VERSION.SDK_INT >= 34) {
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName")))
                return
            } catch (e: Exception) { }
        }
        openAppDetails()
    }

    private fun openAppDetails() {
        try {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        } catch (e: Exception) { }
    }

    /** Mở trang "Tự khởi động" của hãng nếu có, không có thì mở trang thông tin app */
    private fun openOemSettings() {
        val m = oem()
        val comps = when {
            m.contains("xiaomi") || m.contains("redmi") || m.contains("poco") -> listOf(
                "com.miui.securitycenter/com.miui.permcenter.autostart.AutoStartManagementActivity")
            m.contains("oppo") || m.contains("realme") || m.contains("oneplus") -> listOf(
                "com.coloros.safecenter/com.coloros.safecenter.permission.startup.StartupAppListActivity",
                "com.coloros.safecenter/com.coloros.safecenter.startupapp.StartupAppListActivity",
                "com.oplus.battery/com.oplus.startupapp.view.StartupAppListActivity")
            m.contains("vivo") || m.contains("iqoo") -> listOf(
                "com.vivo.permissionmanager/com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
                "com.iqoo.secure/com.iqoo.secure.ui.phoneoptimize.BgStartUpManager")
            m.contains("huawei") || m.contains("honor") -> listOf(
                "com.huawei.systemmanager/com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
                "com.huawei.systemmanager/com.huawei.systemmanager.optimize.process.ProtectActivity")
            m.contains("samsung") -> listOf(
                "com.samsung.android.lool/com.samsung.android.sm.battery.ui.BatteryActivity")
            else -> emptyList()
        }
        for (c in comps) {
            try {
                startActivity(Intent().setComponent(ComponentName.unflattenFromString(c)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (e: Exception) { }
        }
        openAppDetails()
    }

    // =====================================================================
    //  Chia sẻ thẳng vào từng app mạng xã hội, lưu ảnh vào thư viện
    // =====================================================================
    private fun isInstalled(pkg: String): Boolean = try {
        if (Build.VERSION.SDK_INT >= 33) packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
        else @Suppress("DEPRECATION") packageManager.getPackageInfo(pkg, 0)
        true
    } catch (e: Exception) {
        false
    }

    private fun shareTo(pkg: String, path: String, mime: String, text: String): Boolean = try {
        val uri = FileProvider.getUriForFile(this, "$packageName.xedap.files", File(path))
        val i = Intent(Intent.ACTION_SEND)
            .setType(mime)
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            .setPackage(pkg)
        if (text.isNotEmpty()) i.putExtra(Intent.EXTRA_TEXT, text)
        startActivity(i)
        true
    } catch (e: Exception) {
        false
    }

    private fun saveImage(path: String): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        return try {
            val f = File(path)
            val v = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, f.name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/HanhTrinh")
            }
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v) ?: return false
            contentResolver.openOutputStream(uri)?.use { out -> f.inputStream().use { it.copyTo(out) } }
            true
        } catch (e: Exception) {
            false
        }
    }
}
