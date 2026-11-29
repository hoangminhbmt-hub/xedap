package vn.xedap.guard

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.AlertDialog
import android.app.NotificationManager
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.PowerManager
import android.provider.Settings
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.SeekBar
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast

/** Màn hình chính: chọn xe, bật/tắt canh, xem số liệu, cài đặt */
@SuppressLint("MissingPermission", "SetTextI18n", "UseSwitchCompatOrMaterialCode")
class MainActivity : Activity() {

    private lateinit var prefs: Prefs
    private val handler = Handler(Looper.getMainLooper())
    private val refresh: () -> Unit = { render() }
    private var rendering = false

    // Màu giống trang web
    private val bg = Color.rgb(0x10, 0x14, 0x1C)
    private val card = Color.rgb(0x1B, 0x22, 0x2E)
    private val fg = Color.rgb(0xE8, 0xEC, 0xF2)
    private val muted = Color.rgb(0x8A, 0x96, 0xA8)
    private val ok = Color.rgb(0x2E, 0xCC, 0x71)
    private val warnC = Color.rgb(0xF3, 0x9C, 0x12)
    private val bad = Color.rgb(0xE7, 0x4C, 0x3C)

    private lateinit var tvState: TextView
    private lateinit var tvDevice: TextView
    private lateinit var swGuard: Switch
    private lateinit var tvBatt: TextView
    private lateinit var tvBattNote: TextView
    private lateinit var tvDist: TextView
    private lateinit var tvDistNote: TextView
    private lateinit var tvVib: TextView
    private lateinit var metrics: LinearLayout
    private lateinit var btnRun: Button
    private lateinit var btnSleep: Button
    private lateinit var btnSiren: Button
    private lateinit var tvFsi: TextView
    private lateinit var tvBgHint: TextView
    private lateinit var tvLog: TextView
    private lateinit var tvEarly: TextView
    private lateinit var tvVibTh: TextView
    private lateinit var tvZone: TextView
    private lateinit var sbZone: SeekBar
    private lateinit var swZone: Switch

    private val density by lazy { resources.displayMetrics.density }
    private fun dp(v: Int) = (v * density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = Prefs(this)
        window.statusBarColor = bg
        buildUi()
        askPermissions()
    }

    override fun onResume() {
        super.onResume()
        GuardService.uiVisible = true
        GuardService.listeners.add(refresh)
        handler.post(tick)
        render()
    }

    override fun onPause() {
        GuardService.uiVisible = false
        GuardService.listeners.remove(refresh)
        handler.removeCallbacks(tick)
        super.onPause()
    }

    private val tick = object : Runnable {
        override fun run() {
            render()
            handler.postDelayed(this, 1000)
        }
    }

    // =====================================================================
    //  Giao diện (tạo bằng code, không cần thư viện)
    // =====================================================================
    private fun cardBox(): LinearLayout = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(14), dp(12), dp(14), dp(12))
        background = GradientDrawable().apply { setColor(card); cornerRadius = dp(12).toFloat() }
        layoutParams = LinearLayout.LayoutParams(-1, -2).apply { bottomMargin = dp(12) }
    }

    private fun text(s: String = "", size: Float = 15f, color: Int = fg, bold: Boolean = false) =
        TextView(this).apply {
            text = s
            textSize = size
            setTextColor(color)
            if (bold) typeface = Typeface.DEFAULT_BOLD
        }

    private fun button(s: String, onClick: () -> Unit) = Button(this).apply {
        text = s
        isAllCaps = false
        textSize = 15f
        setOnClickListener { onClick() }
        layoutParams = LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(6) }
    }

    private fun slider(max: Int, progress: Int, onChange: (Int) -> Unit, onDone: () -> Unit = {}) =
        SeekBar(this).apply {
            this.max = max
            this.progress = progress
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(s: SeekBar, p: Int, fromUser: Boolean) { if (fromUser) onChange(p) }
                override fun onStartTrackingTouch(s: SeekBar) {}
                override fun onStopTrackingTouch(s: SeekBar) { onDone() }
            })
        }

    private fun buildUi() {
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(16), dp(16), dp(32))
        }
        val scroll = ScrollView(this).apply {
            setBackgroundColor(bg)
            addView(col)
        }

        col.addView(text("🚲 XeDap Guard", 24f, fg, true))
        tvState = text("", 16f, muted).apply { setPadding(0, dp(4), 0, dp(12)) }
        col.addView(tvState)

        // --- Xe + canh ---
        val c1 = cardBox()
        tvDevice = text("", 15f, muted)
        c1.addView(tvDevice)
        c1.addView(button("🔍 Chọn xe") { scanForBike() })
        swGuard = Switch(this).apply {
            text = "🔒 Canh xe"
            textSize = 20f
            setTextColor(fg)
            typeface = Typeface.DEFAULT_BOLD
            setPadding(0, dp(14), 0, dp(6))
            setOnCheckedChangeListener { _, on ->
                if (rendering) return@setOnCheckedChangeListener
                val s = GuardService.instance
                if (s == null || !s.setGuard(on)) {
                    if (on) toast("Chưa kết nối với xe – bật công tắc xe và chờ kết nối")
                    render()
                }
            }
        }
        c1.addView(swGuard)
        col.addView(c1)

        // --- Số liệu ---
        metrics = cardBox()
        tvBatt = text("Nguồn: —", 17f, fg, true)
        tvBattNote = text("", 13f, muted)
        tvDist = text("Khoảng cách: —", 17f, fg, true).apply { setPadding(0, dp(10), 0, 0) }
        tvDistNote = text("", 13f, muted)
        tvVib = text("Rung: —", 17f, fg, true).apply { setPadding(0, dp(10), 0, 0) }
        metrics.addView(tvBatt); metrics.addView(tvBattNote)
        metrics.addView(tvDist); metrics.addView(tvDistNote)
        metrics.addView(tvVib)
        col.addView(metrics)

        // --- Nút ---
        val c2 = cardBox()
        btnSleep = button("🔌 Tắt xe từ xa") { confirmSleep() }
        btnSiren = button("🔊 Thử còi (3 giây)") { GuardService.instance?.testSiren() ?: Siren(this).start(3000) }
        btnRun = button("") { toggleRun() }
        c2.addView(btnSleep); c2.addView(btnSiren); c2.addView(btnRun)
        col.addView(c2)

        // --- Chạy nền ---
        val c3 = cardBox()
        c3.addView(text("Chạy nền khi tắt màn hình", 16f, fg, true))
        tvBgHint = text("", 13f, muted).apply { setPadding(0, dp(4), 0, 0) }
        c3.addView(tvBgHint)
        tvFsi = text("⚠ Chưa cho phép hiện màn hình báo động khi máy khoá – bấm nút dưới để bật", 13f, warnC).apply {
            setPadding(0, dp(6), 0, 0)
        }
        c3.addView(tvFsi)
        c3.addView(button("📖 Hướng dẫn cho máy ${Build.MANUFACTURER}") { showBgGuide() })
        col.addView(c3)

        // --- Cài đặt ---
        val c4 = cardBox()
        c4.addView(text("Cài đặt", 16f, fg, true))

        c4.addView(text("Loại nguồn trên xe", 14f, muted).apply { setPadding(0, dp(10), 0, 0) })
        val rg = RadioGroup(this).apply { orientation = RadioGroup.VERTICAL }
        val rbUsb = RadioButton(this).apply { id = View.generateViewId(); text = "Pin 5V qua cổng USB (cục sạc dự phòng)"; setTextColor(fg) }
        val rbNimh = RadioButton(this).apply { id = View.generateViewId(); text = "4 pin NiMH (đo được %)"; setTextColor(fg) }
        rg.addView(rbUsb); rg.addView(rbNimh)
        rg.check(if (prefs.usbPower) rbUsb.id else rbNimh.id)
        rg.setOnCheckedChangeListener { _, id ->
            prefs.usbPower = id == rbUsb.id
            GuardService.instance?.sendSettings()
            render()
        }
        c4.addView(rg)

        tvEarly = text("", 14f, muted).apply { setPadding(0, dp(12), 0, 0) }
        c4.addView(tvEarly)
        c4.addView(slider(40, prefs.early + 100, { p -> prefs.early = p - 100; renderSettings() }))

        tvVibTh = text("", 14f, muted).apply { setPadding(0, dp(12), 0, 0) }
        c4.addView(tvVibTh)
        c4.addView(slider(29, prefs.vibTh - 1, { p -> prefs.vibTh = p + 1; renderSettings() }) {
            GuardService.instance?.sendSettings()
        })

        swZone = Switch(this).apply {
            text = "Vùng an toàn: ở gần xe thì rung không báo"
            setTextColor(fg)
            isChecked = prefs.zoneOn
            setPadding(0, dp(14), 0, 0)
            setOnCheckedChangeListener { _, on -> prefs.zoneOn = on; renderSettings() }
        }
        c4.addView(swZone)
        tvZone = text("", 14f, muted).apply { setPadding(0, dp(6), 0, 0) }
        c4.addView(tvZone)
        sbZone = slider(45, prefs.zone + 95, { p -> prefs.zone = p - 95; renderSettings() })
        c4.addView(sbZone)
        c4.addView(button("📍 Lấy vị trí hiện tại làm ranh giới") {
            val v = GuardService.instance?.zoneFromHere()
            if (v == null) toast("Cần kết nối với xe vài giây trước")
            else { sbZone.progress = v + 95; swZone.isChecked = true; renderSettings() }
        })
        col.addView(c4)

        // --- Nhật ký ---
        val c5 = cardBox()
        c5.addView(text("Nhật ký", 16f, fg, true))
        tvLog = text("", 12f, muted).apply { setPadding(0, dp(6), 0, 0); typeface = Typeface.MONOSPACE }
        c5.addView(tvLog)
        col.addView(c5)

        setContentView(scroll)
        renderSettings()
    }

    private fun renderSettings() {
        val e = prefs.early
        tvEarly.text = "Báo \"xe đang ra xa\" khi tín hiệu yếu hơn: $e dBm (${distText(e)})"
        tvVibTh.text = "Ngưỡng rung để báo: ${prefs.vibTh} (càng nhỏ càng nhạy)"
        val z = prefs.zone
        tvZone.text = if (prefs.zoneOn) "Ranh giới: $z dBm (${distText(z)}) – gần hơn chỗ này thì rung bỏ qua"
        else "Đang tắt: mọi lần rung đều tính"
        sbZone.isEnabled = prefs.zoneOn
    }

    private fun render() {
        val s = GuardService.instance
        rendering = true
        val hasDev = prefs.deviceAddr.isNotEmpty()
        tvDevice.text = if (hasDev) "Xe: ${prefs.deviceName} (${prefs.deviceAddr})" else "Chưa chọn xe – bấm Chọn xe"

        val (state, color) = when {
            s == null -> (if (hasDev) "⏸ Chưa chạy nền – bấm \"Chạy nền canh xe\"" else "Chưa chọn xe") to muted
            s.siren.playing && s.alarmMsg.isNotEmpty() -> "🚨 ${s.alarmTitle}" to bad
            s.guard && s.linked -> "🔒 Đang canh xe" to ok
            s.linked -> "✅ Đã kết nối – chưa canh" to fg
            s.sleeping -> "😴 Xe đã tắt – tắt công tắc rồi bật lại để dùng" to muted
            s.connected -> "🔑 Đang ghép đôi… (nhập PIN nếu được hỏi)" to warnC
            !hasDev -> "Chưa chọn xe" to muted
            else -> "📡 Đang tìm xe… (bật công tắc trên xe)" to warnC
        }
        tvState.text = state
        tvState.setTextColor(color)

        swGuard.isChecked = s?.guard == true
        swGuard.isEnabled = s != null && (s.linked || s.guard)

        val st = s?.last
        metrics.alpha = if (s?.linked == true) 1f else 0.4f
        if (s == null || st == null) {
            tvBatt.text = "Nguồn: —"; tvBattNote.text = ""
            tvDist.text = "Khoảng cách: —"; tvDistNote.text = ""
            tvVib.text = "Rung: —"
        } else {
            val v = "%.2fV".format(st.mv / 1000.0)
            when {
                st.pct < 0 -> { tvBatt.text = "Nguồn: không đo"; tvBatt.setTextColor(fg); tvBattNote.text = "" }
                prefs.usbPower -> {
                    val weak = st.mv < Proto.USB_WEAK_MV
                    tvBatt.text = if (weak) "Nguồn: Điện yếu" else "Nguồn: Có điện ✓"
                    tvBatt.setTextColor(if (weak) warnC else fg)
                    tvBattNote.text = "$v · dưới 5V là bình thường · % xem trên đèn cục pin"
                }
                else -> {
                    tvBatt.text = "Pin: ${st.pct}% · $v"
                    tvBatt.setTextColor(if (st.pct <= 20) bad else fg)
                    tvBattNote.text = ""
                }
            }
            val r = s.rssiAvg
            if (r != null) {
                tvDist.text = "Khoảng cách: ${distWord(r)} ${distText(r)}"
                tvDistNote.text = "tín hiệu trung bình $r dBm" + if (s.ownerNear()) " · trong vùng an toàn" else ""
            }
            tvVib.text = "Rung: ${st.vib ?: "—"}  (ngưỡng ${prefs.vibTh})"
        }

        btnSleep.isEnabled = s?.linked == true
        btnSiren.text = if (s?.siren?.playing == true) "🔇 Tắt còi" else "🔊 Thử còi (3 giây)"
        btnRun.text = if (s == null) "▶ Chạy nền canh xe" else "⏹ Dừng chạy nền"
        btnRun.isEnabled = s != null || hasDev

        tvFsi.visibility = if (canFullScreen()) View.GONE else View.VISIBLE
        tvBgHint.text = if (ignoringBattery())
            "✓ Đã bỏ tối ưu pin. Nhớ: không vuốt tắt app trong Đa nhiệm khi đang canh."
        else "⚠ Chưa bỏ tối ưu pin – máy có thể tắt app khi tắt màn hình. Bấm Hướng dẫn bên dưới."

        tvLog.text = s?.logLines?.take(30)?.joinToString("\n") ?: ""
        rendering = false
    }

    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_LONG).show()

    // =====================================================================
    //  Nút
    // =====================================================================
    private fun toggleRun() {
        val s = GuardService.instance
        if (s != null) {
            AlertDialog.Builder(this)
                .setTitle("Dừng chạy nền?")
                .setMessage("App sẽ ngắt kết nối và KHÔNG canh xe nữa cho đến khi bạn bấm Chạy nền lại.")
                .setPositiveButton("Dừng") { _, _ -> s.stopGuardService() }
                .setNegativeButton("Huỷ", null)
                .show()
        } else {
            startGuard()
        }
    }

    private fun startGuard() {
        if (!hasBtPermissions()) { askPermissions(); return }
        prefs.stopped = false
        GuardService.start(this)
        handler.postDelayed({ render() }, 300)
    }

    private fun confirmSleep() {
        AlertDialog.Builder(this)
            .setTitle("Tắt xe từ xa?")
            .setMessage("Mạch trên xe sẽ ngủ hẳn để tiết kiệm pin. Muốn dùng lại phải tắt công tắc trên xe rồi bật lại.")
            .setPositiveButton("Tắt xe") { _, _ -> GuardService.instance?.sleepBike() }
            .setNegativeButton("Huỷ", null)
            .show()
    }

    // =====================================================================
    //  Tìm xe (quét Bluetooth 8 giây, chỉ lấy thiết bị có dịch vụ XeDap)
    // =====================================================================
    private fun scanForBike() {
        if (!hasBtPermissions()) { askPermissions(); return }
        val ad = (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
        if (ad == null) { toast("Máy này không có Bluetooth"); return }
        if (!ad.isEnabled) { askEnableBt(); return }
        val scanner = ad.bluetoothLeScanner ?: run { toast("Không quét được Bluetooth"); return }
        val found = LinkedHashMap<String, Pair<String, Int>>()
        val cb = object : ScanCallback() {
            override fun onScanResult(type: Int, r: ScanResult) {
                val name = r.scanRecord?.deviceName ?: r.device.name ?: "XeDap"
                found[r.device.address] = name to r.rssi
            }
            override fun onScanFailed(errorCode: Int) {
                runOnUiThread { toast("Quét Bluetooth lỗi (mã $errorCode)") }
            }
        }
        val filters = listOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(Proto.SVC)).build())
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        val wait = AlertDialog.Builder(this)
            .setTitle("Đang tìm xe…")
            .setMessage("Bật công tắc trên xe và để điện thoại gần xe.")
            .setCancelable(false)
            .show()
        try { scanner.startScan(filters, settings, cb) } catch (e: Exception) {
            wait.dismiss(); toast("Không quét được: ${e.message}"); return
        }
        handler.postDelayed({
            try { scanner.stopScan(cb) } catch (e: Exception) { }
            wait.dismiss()
            if (isFinishing) return@postDelayed
            if (found.isEmpty()) {
                AlertDialog.Builder(this)
                    .setTitle("Không thấy xe")
                    .setMessage("• Bật công tắc trên xe (đèn mạch sáng)\n• Để điện thoại cách xe dưới 5 m\n• Nếu trang web đang kết nối với xe, đóng trang web lại\n" +
                        (if (Build.VERSION.SDK_INT <= 30) "• Bật Vị trí (GPS) của điện thoại – Android cũ cần để quét Bluetooth\n" else "") +
                        "rồi bấm Chọn xe lại.")
                    .setPositiveButton("OK", null)
                    .show()
                return@postDelayed
            }
            val list = found.entries.toList()
            val labels = list.map { (a, v) -> "${v.first}  ($a, ${v.second} dBm)" }.toTypedArray()
            AlertDialog.Builder(this)
                .setTitle("Chọn xe")
                .setItems(labels) { _, i -> pickBike(list[i].key, list[i].value.first) }
                .setNegativeButton("Huỷ", null)
                .show()
        }, 8000)
    }

    private fun pickBike(addr: String, name: String) {
        prefs.deviceAddr = addr
        prefs.deviceName = name
        prefs.stopped = false
        toast("Đã chọn $name. Nếu điện thoại hỏi mã PIN, nhập mã PIN của xe.")
        val s = GuardService.instance
        if (s != null) s.selectDevice(addr, name) else GuardService.start(this)
        handler.postDelayed({ render() }, 300)
    }

    // =====================================================================
    //  Quyền
    // =====================================================================
    private fun btPerms(): List<String> = if (Build.VERSION.SDK_INT >= 31)
        listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
    else listOf(Manifest.permission.ACCESS_FINE_LOCATION)

    private fun granted(p: String) = checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    private fun hasBtPermissions() = btPerms().all(::granted)

    private fun askPermissions() {
        val need = btPerms().toMutableList()
        if (Build.VERSION.SDK_INT >= 33) need.add(Manifest.permission.POST_NOTIFICATIONS)
        val missing = need.filterNot(::granted)
        if (missing.isEmpty()) afterPermissions()
        else requestPermissions(missing.toTypedArray(), 1)
    }

    override fun onRequestPermissionsResult(code: Int, perms: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, perms, results)
        if (!hasBtPermissions()) {
            AlertDialog.Builder(this)
                .setTitle("Cần quyền Bluetooth")
                .setMessage("App cần quyền \"Thiết bị ở gần\" (Bluetooth) để kết nối với xe. Vào Cài đặt app > Quyền để cho phép.")
                .setPositiveButton("Mở cài đặt") { _, _ -> openAppDetails() }
                .setNegativeButton("Để sau", null)
                .show()
            return
        }
        if (Build.VERSION.SDK_INT >= 33 && !granted(Manifest.permission.POST_NOTIFICATIONS)) {
            toast("Chưa cho phép thông báo – báo động khi tắt màn hình có thể không hiện")
        }
        afterPermissions()
    }

    private fun afterPermissions() {
        val ad = (getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter
        if (ad != null && !ad.isEnabled) askEnableBt()
        // Tự chạy nền lại nếu đã chọn xe và người dùng chưa bấm Dừng
        if (prefs.deviceAddr.isNotEmpty() && !prefs.stopped && GuardService.instance == null) {
            GuardService.start(this)
        }
        if (!ignoringBattery() && prefs.deviceAddr.isNotEmpty()) {
            handler.postDelayed({ if (!isFinishing) showBgGuide() }, 800)
        }
    }

    @Suppress("DEPRECATION")
    private fun askEnableBt() {
        try { startActivityForResult(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), 2) } catch (e: Exception) {
            toast("Hãy bật Bluetooth")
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
        return when {
            m.contains("xiaomi") || m.contains("redmi") || m.contains("poco") ->
                "• Cài đặt > Ứng dụng > XeDap Guard > Tiết kiệm pin: chọn \"Không giới hạn\"\n" +
                    "• Cùng trang đó: bật \"Tự khởi chạy\"\n" +
                    "• Quyền khác: cho phép \"Hiện trên màn hình khoá\" và \"Hiện cửa sổ bật lên khi chạy nền\"\n" +
                    "• Mở Đa nhiệm, nhấn giữ thẻ XeDap Guard > bấm biểu tượng ổ khoá"
            m.contains("samsung") ->
                "• Cài đặt > Ứng dụng > XeDap Guard > Pin: chọn \"Không hạn chế\"\n" +
                    "• Cài đặt > Chăm sóc thiết bị (Pin) > Giới hạn sử dụng nền: bỏ XeDap Guard khỏi \"Ứng dụng ngủ\" / \"Ngủ sâu\", thêm vào \"Ứng dụng không bao giờ ngủ\""
            m.contains("oppo") || m.contains("realme") || m.contains("oneplus") ->
                "• Cài đặt > Pin > (Thêm cài đặt) > Tối ưu hoá mức sử dụng pin > XeDap Guard: \"Không tối ưu\" / \"Cho phép hoạt động nền\"\n" +
                    "• Cài đặt > Ứng dụng > XeDap Guard: bật \"Tự khởi động\"\n" +
                    "• Mở Đa nhiệm, bấm menu trên thẻ XeDap Guard > Khoá"
            m.contains("vivo") || m.contains("iqoo") ->
                "• Cài đặt > Pin > Tiêu thụ điện nền cao: bật cho XeDap Guard\n" +
                    "• i Manager > Quản lý ứng dụng > Tự khởi động: bật XeDap Guard\n" +
                    "• Mở Đa nhiệm, kéo thẻ XeDap Guard xuống để khoá"
            m.contains("huawei") || m.contains("honor") ->
                "• Cài đặt > Pin > Khởi chạy ứng dụng > XeDap Guard: tắt \"Quản lý tự động\", bật cả 3 mục (tự khởi chạy, khởi chạy phụ, chạy nền)\n" +
                    "• Mở Đa nhiệm, kéo thẻ XeDap Guard xuống để khoá"
            else ->
                "• Cài đặt > Ứng dụng > XeDap Guard > Pin: chọn \"Không hạn chế\" (hoặc \"Không tối ưu\")"
        }
    }

    private fun showBgGuide() {
        val msg = (if (ignoringBattery()) "✓ Đã bỏ tối ưu pin.\n\n" else "1) Bấm \"Bỏ tối ưu pin\" rồi chọn Cho phép.\n\n") +
            "2) Máy ${Build.MANUFACTURER} cần thêm:\n${oemSteps()}\n\n" +
            (if (!canFullScreen()) "3) Cho phép \"Thông báo toàn màn hình\" để màn hình báo động bật lên khi máy khoá.\n\n" else "") +
            "Khi đang canh xe: không vuốt tắt app trong Đa nhiệm. Bấm \"Thử còi\" để chắc âm lượng đủ to."
        val b = AlertDialog.Builder(this)
            .setTitle("Chạy nền khi tắt màn hình")
            .setMessage(msg)
            .setNegativeButton("Cài đặt app") { _, _ -> openOemSettings() }
        if (!ignoringBattery()) b.setPositiveButton("Bỏ tối ưu pin") { _, _ -> askIgnoreBattery() }
        else if (!canFullScreen()) b.setPositiveButton("Thông báo toàn màn hình") { _, _ -> openFullScreenSetting() }
        else b.setPositiveButton("Xong", null)
        b.setNeutralButton("Đóng", null)
        b.show()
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
        } catch (e: Exception) { toast("Mở Cài đặt > Ứng dụng > XeDap Guard") }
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
}
