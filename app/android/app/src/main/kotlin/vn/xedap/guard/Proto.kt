package vn.xedap.guard

import java.util.UUID

/** Giao thức Bluetooth của mạch XeDap (firmware/XeDap/XeDap.ino) – giống trang xedap.html */
object Proto {
    val SVC: UUID = UUID.fromString("6e7a1001-3c2b-4b8e-9a1f-58c5e1a0b001")
    val ST: UUID = UUID.fromString("6e7a1002-3c2b-4b8e-9a1f-58c5e1a0b001")   // trạng thái (notify)
    val CMD: UUID = UUID.fromString("6e7a1003-3c2b-4b8e-9a1f-58c5e1a0b001")  // lệnh (write)
    val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")

    const val STALE_MS = 6000L        // không nhận dữ liệu quá 6 giây = mất tín hiệu
    const val EARLY_COUNT = 3         // tín hiệu yếu liên tục 3 giây mới cảnh báo "ra xa"
    const val VIB_WINDOW_MS = 15000L  // rung lần 2 trong 15 giây sau lần 1 -> hú còi
    const val RSSI_AVG_N = 5          // trung bình 5 lần đo (5 giây)
    const val USB_WEAK_MV = 4300      // nguồn USB tụt dưới mức này = cục pin sắp hết
}

/** Gói trạng thái "pin%,mV,rssi,cờ,rung,canh", vd "87,5400,-62,-,12,A" */
data class Status(
    val pct: Int,
    val mv: Int,
    val rssi: Int,
    val flag: Char,
    val vib: Int?,
    val guard: Char?,
) {
    companion object {
        fun parse(text: String): Status? {
            val p = text.trim().split(',')
            if (p.size < 4) return null
            return Status(
                pct = p[0].trim().toIntOrNull() ?: -1,
                mv = p[1].trim().toIntOrNull() ?: 0,
                rssi = p[2].trim().toIntOrNull() ?: 0,
                flag = p[3].trim().firstOrNull() ?: '-',
                vib = p.getOrNull(4)?.trim()?.toIntOrNull(),
                guard = p.getOrNull(5)?.trim()?.firstOrNull(),
            )
        }
    }
}

/** Ước lượng khoảng cách rất thô theo tín hiệu (giống trang web) */
fun distText(r: Int): String = when {
    r > -60 -> "~1–2 m"
    r > -65 -> "~2–3 m"
    r > -70 -> "~3–5 m"
    r > -75 -> "~5–8 m"
    r > -80 -> "~8–12 m"
    r > -85 -> "~12–15 m"
    else -> "> 15 m"
}

fun distWord(r: Int): String = when {
    r > -60 -> "Rất gần"
    r > -75 -> "Gần"
    r > -88 -> "Xa"
    else -> "Rất xa"
}
