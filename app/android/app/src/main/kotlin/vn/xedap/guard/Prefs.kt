package vn.xedap.guard

import android.content.Context
import android.content.SharedPreferences

/** Cài đặt lưu trên điện thoại (giống các ô Cài đặt của trang web) */
class Prefs(ctx: Context) {
    private val sp: SharedPreferences = ctx.getSharedPreferences("xedap", Context.MODE_PRIVATE)

    /** Địa chỉ Bluetooth của xe đã chọn ("" = chưa chọn) */
    var deviceAddr: String
        get() = sp.getString("addr", "") ?: ""
        set(v) = sp.edit().putString("addr", v).apply()

    var deviceName: String
        get() = sp.getString("name", "XeDap") ?: "XeDap"
        set(v) = sp.edit().putString("name", v).apply()

    /** Cảnh báo "ra xa" khi tín hiệu yếu hơn (dBm) */
    var early: Int
        get() = sp.getInt("early", -85)
        set(v) = sp.edit().putInt("early", v).apply()

    /** Ngưỡng rung để báo (1 mức = 10 mg) */
    var vibTh: Int
        get() = sp.getInt("vibTh", 5)
        set(v) = sp.edit().putInt("vibTh", v).apply()

    /** Vùng an toàn: bạn ở gần (tín hiệu mạnh hơn ngưỡng) thì rung không báo */
    var zoneOn: Boolean
        get() = sp.getBoolean("zoneOn", true)
        set(v) = sp.edit().putBoolean("zoneOn", v).apply()

    var zone: Int
        get() = sp.getInt("zone", -72)
        set(v) = sp.edit().putInt("zone", v).apply()

    /** Nguồn 5V qua USB (true) hay 4 pin NiMH (false) */
    var usbPower: Boolean
        get() = sp.getBoolean("usb", true)
        set(v) = sp.edit().putBoolean("usb", v).apply()

    /** Đọc thông báo canh xe bằng giọng nói (qua tai nghe nếu đang kết nối) */
    var guardVoice: Boolean
        get() = sp.getBoolean("guardVoice", true)
        set(v) = sp.edit().putBoolean("guardVoice", v).apply()

    /** Chờ người dùng rời xa xe rồi tự bật canh (chọn sau khi kết thúc chuyến đi) */
    var armAway: Boolean
        get() = sp.getBoolean("armAway", false)
        set(v) = sp.edit().putBoolean("armAway", v).apply()

    /** Vị trí đỗ xe lần cuối (parkTime = 0: chưa có) */
    var parkLat: Double
        get() = java.lang.Double.longBitsToDouble(sp.getLong("parkLat", 0))
        set(v) = sp.edit().putLong("parkLat", java.lang.Double.doubleToRawLongBits(v)).apply()

    var parkLng: Double
        get() = java.lang.Double.longBitsToDouble(sp.getLong("parkLng", 0))
        set(v) = sp.edit().putLong("parkLng", java.lang.Double.doubleToRawLongBits(v)).apply()

    var parkTime: Long
        get() = sp.getLong("parkTime", 0)
        set(v) = sp.edit().putLong("parkTime", v).apply()

    fun setPark(lat: Double, lng: Double) {
        parkLat = lat
        parkLng = lng
        parkTime = System.currentTimeMillis()
    }

    /** Nhắc tắt app khi nối xe mà không canh, sau bấy nhiêu phút (0 = tắt) */
    var offMin: Int
        get() = sp.getInt("offMin", 30)
        set(v) = sp.edit().putInt("offMin", v).apply()

    /** Đọc to lời nhắc tắt app */
    var offSay: Boolean
        get() = sp.getBoolean("offSay", true)
        set(v) = sp.edit().putBoolean("offSay", v).apply()

    /** Người dùng đã bấm "Dừng chạy nền" */
    var stopped: Boolean
        get() = sp.getBoolean("stopped", false)
        set(v) = sp.edit().putBoolean("stopped", v).apply()
}
