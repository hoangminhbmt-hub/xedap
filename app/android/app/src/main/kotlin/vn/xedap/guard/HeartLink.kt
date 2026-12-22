package vn.xedap.guard

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import android.os.SystemClock
import java.util.UUID

/**
 * Dây đeo ngực đo nhịp tim (XOSS, Magene, Polar…) theo chuẩn nhịp tim Bluetooth chung.
 * Tách hẳn khỏi phần canh xe (GuardService). Gói nhịp tim gửi nguyên sang Flutter để giải mã.
 *
 * Luôn quét thấy dây rồi mới nối (không nối thẳng bằng địa chỉ): dây đeo thường dùng địa chỉ
 * kiểu "random", Android nối bằng địa chỉ suông có thể không bao giờ thấy.
 */
@SuppressLint("MissingPermission")
class HeartLink(private val ctx: Context, private val emit: (Map<String, Any?>) -> Unit) {

    companion object {
        val SVC: UUID = UUID.fromString("0000180d-0000-1000-8000-00805f9b34fb")
        val HR: UUID = UUID.fromString("00002a37-0000-1000-8000-00805f9b34fb")
        val BAT_SVC: UUID = UUID.fromString("0000180f-0000-1000-8000-00805f9b34fb")
        val BAT: UUID = UUID.fromString("00002a19-0000-1000-8000-00805f9b34fb")
        // Dây không khai dịch vụ nhịp tim trong tín hiệu phát: nhận theo tên
        val NAMES = Regex("xoss|magene|h303|h64|polar|heart|hrm|coospo|tickr|cycplus|igpsport", RegexOption.IGNORE_CASE)
        const val FAST_MS = 60_000L      // quét nhanh lúc đầu, sau đó quét tiết kiệm pin
        const val RESCAN_MS = 300_000L   // Android hạ cấp lần quét quá dài -> quét lại mỗi 5 phút
        const val SILENT_MS = 20_000L    // đang nối mà im quá 20 giây -> nối lại
    }

    private val handler = Handler(Looper.getMainLooper())
    private var addr = ""
    private var name = ""
    private var wanted = false
    private var gatt: BluetoothGatt? = null
    private var finder: ScanCallback? = null
    private var searchFrom = 0L
    private var lastScan = 0L
    private var lastData = 0L
    private var state = "off"

    private fun adapter(): BluetoothAdapter? =
        (ctx.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter

    private fun set(s: String) {
        state = s
        emit(mapOf("st" to s))
    }

    // ---------- Tìm dây đeo (8 giây) ----------
    fun scan(done: (List<Map<String, Any?>>?, String?) -> Unit) {
        val scanner = adapter()?.takeIf { it.isEnabled }?.bluetoothLeScanner
            ?: return done(null, "Bluetooth đang tắt")
        val found = LinkedHashMap<String, Map<String, Any?>>()
        var failed: String? = null
        val cb = object : ScanCallback() {
            override fun onScanResult(type: Int, r: ScanResult) {
                val n = r.scanRecord?.deviceName ?: r.device.name ?: ""
                val isHr = r.scanRecord?.serviceUuids?.any { it.uuid == SVC } == true
                if (isHr || NAMES.containsMatchIn(n)) {
                    found[r.device.address] = mapOf(
                        "addr" to r.device.address,
                        "name" to n.ifEmpty { "Dây đeo tim" },
                        "rssi" to r.rssi,
                    )
                }
            }

            override fun onScanFailed(code: Int) { failed = "Quét Bluetooth lỗi (mã $code)" }
        }
        try {
            scanner.startScan(null, settings(ScanSettings.SCAN_MODE_LOW_LATENCY), cb)
        } catch (e: Exception) {
            return done(null, "Không quét được Bluetooth")
        }
        handler.postDelayed({
            try { scanner.stopScan(cb) } catch (e: Exception) { }
            if (found.isEmpty() && failed != null) done(null, failed)
            else done(found.values.sortedByDescending { it["rssi"] as Int }, null)
        }, 8000)
    }

    private fun settings(mode: Int) = ScanSettings.Builder().setScanMode(mode).build()

    // ---------- Giữ kết nối ----------
    fun connect(a: String, n: String) {
        if (wanted && a == addr) { emit(mapOf("st" to state)); return }
        close()
        addr = a
        name = n
        wanted = true
        searchFrom = SystemClock.elapsedRealtime()
        search()
    }

    fun close() {
        wanted = false
        handler.removeCallbacksAndMessages(TOKEN)
        stopFinder()
        dropGatt()
        set("off")
    }

    private val TOKEN = Any()
    private fun later(ms: Long, f: () -> Unit) =
        handler.postAtTime({ if (wanted) f() }, TOKEN, SystemClock.uptimeMillis() + ms)

    private fun stopFinder() {
        val f = finder ?: return
        finder = null
        try { adapter()?.bluetoothLeScanner?.stopScan(f) } catch (e: Exception) { }
    }

    private fun dropGatt() {
        val g = gatt ?: return
        gatt = null
        try { g.disconnect() } catch (e: Exception) { }
        try { g.close() } catch (e: Exception) { }
    }

    private fun search() {
        handler.removeCallbacksAndMessages(TOKEN)
        stopFinder()
        dropGatt()
        val scanner = adapter()?.takeIf { it.isEnabled }?.bluetoothLeScanner
        if (scanner == null) {
            set("btoff")
            later(5000, ::search)
            return
        }
        val now = SystemClock.elapsedRealtime()
        // Android chỉ cho bắt đầu quét 5 lần trong 30 giây
        val wait = 7000 - (now - lastScan)
        if (lastScan > 0 && wait > 0) { set("search"); later(wait, ::search); return }
        lastScan = now
        val cb = object : ScanCallback() {
            override fun onScanResult(type: Int, r: ScanResult) {
                handler.post {
                    if (finder !== this || !wanted || r.device.address != addr) return@post
                    stopFinder()
                    open(r.device)
                }
            }

            override fun onScanFailed(code: Int) {
                handler.post { if (finder === this) { finder = null; later(30_000, ::search) } }
            }
        }
        val filters = mutableListOf(ScanFilter.Builder().setServiceUuid(ParcelUuid(SVC)).build())
        if (name.isNotEmpty()) filters.add(ScanFilter.Builder().setDeviceName(name).build())
        val fast = now - searchFrom < FAST_MS
        finder = cb
        try {
            scanner.startScan(
                filters,
                settings(if (fast) ScanSettings.SCAN_MODE_LOW_LATENCY else ScanSettings.SCAN_MODE_LOW_POWER),
                cb,
            )
        } catch (e: SecurityException) {
            finder = null
            set("perm")
            return
        } catch (e: Exception) {
            finder = null
            later(30_000, ::search)
        }
        set("search")
        if (finder != null) later(if (fast) FAST_MS else RESCAN_MS, ::search)
    }

    private fun open(dev: BluetoothDevice) {
        handler.removeCallbacksAndMessages(TOKEN)
        set("connecting")
        lastData = SystemClock.elapsedRealtime()
        gatt = try {
            dev.connectGatt(ctx, false, cb, BluetoothDevice.TRANSPORT_LE)
        } catch (e: Exception) { null }
        later(5000, ::watch)
    }

    /** Nối dở dang hoặc dây im lặng: bỏ, tìm lại từ đầu */
    private fun watch() {
        if (gatt == null || SystemClock.elapsedRealtime() - lastData > SILENT_MS) retry()
        else later(5000, ::watch)
    }

    private fun retry() {
        searchFrom = SystemClock.elapsedRealtime()
        search()
    }

    @Suppress("DEPRECATION")
    private fun subscribe(g: BluetoothGatt) {
        val c = g.getService(SVC)?.getCharacteristic(HR)
        val d = c?.getDescriptor(Proto.CCCD)
        if (c == null || d == null) { set("nohr"); return }
        try {
            g.setCharacteristicNotification(c, true)
            val v = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            if (Build.VERSION.SDK_INT >= 33) g.writeDescriptor(d, v)
            else { d.value = v; g.writeDescriptor(d) }
        } catch (e: Exception) { }
    }

    private fun onHr(g: BluetoothGatt, v: ByteArray) = handler.post {
        if (g !== gatt) return@post
        lastData = SystemClock.elapsedRealtime()
        if (state != "on") set("on")
        emit(mapOf("hr" to v))
    }

    private fun onBattery(g: BluetoothGatt, v: ByteArray, status: Int) = handler.post {
        if (g === gatt && status == BluetoothGatt.GATT_SUCCESS && v.isNotEmpty())
            emit(mapOf("bat" to (v[0].toInt() and 0xFF)))
    }

    // Sự kiện đến trên luồng Bluetooth -> chuyển hết sang luồng chính
    private val cb = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, s: Int) {
            handler.post {
                if (g !== gatt) return@post
                if (s == BluetoothProfile.STATE_CONNECTED) {
                    handler.postDelayed({ if (g === gatt) g.discoverServices() }, 300)
                } else if (s == BluetoothProfile.STATE_DISCONNECTED && wanted) retry()
            }
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            handler.post { if (g === gatt) subscribe(g) }
        }

        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
            handler.post {
                if (g !== gatt) return@post
                val c = g.getService(BAT_SVC)?.getCharacteristic(BAT) ?: return@post
                try { g.readCharacteristic(c) } catch (e: Exception) { }
            }
        }

        // Android 13+ dùng hàm có [value]; hàm cũ bỏ qua để không xử lý 2 lần
        @Deprecated("Android < 13")
        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT < 33) c.value?.let { onHr(g, it.copyOf()) }
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            onHr(g, value)
        }

        @Deprecated("Android < 13")
        @Suppress("DEPRECATION")
        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            if (Build.VERSION.SDK_INT < 33) c.value?.let { onBattery(g, it.copyOf(), status) }
        }

        override fun onCharacteristicRead(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) {
            onBattery(g, value, status)
        }
    }
}
