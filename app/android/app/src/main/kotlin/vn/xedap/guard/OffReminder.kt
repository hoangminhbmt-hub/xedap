package vn.xedap.guard

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import java.util.Calendar

/**
 * Đếm giờ app chạy nền không cần thiết. Chỉ là phép tính, không đụng tới Android nên thử được.
 * Giống class OffNag bên Dart (lib/off_nag.dart), dùng cho phần nối xe.
 */
class OffNag {
    private var from = 0L
    private var said = 0
    private var keep = false

    /** [busy]: đang canh xe / đang ghi chuyến. [using]: app đang mở trước mắt. Trả về true khi cần nhắc. */
    fun feed(now: Long, busy: Boolean, using: Boolean, min: Int): Boolean {
        if (busy) keep = false
        if (busy || using || min <= 0) { from = 0; said = 0; return false }
        if (from == 0L) from = now
        val due = dueAt(min) ?: return false
        if (now < due) return false
        said = maxOf(said + 1, ((now - from) / (min * 60_000L)).toInt()) // máy ngủ lâu: không nhắc dồn
        return true
    }

    /** Lúc nhắc tiếp theo; null = không nhắc nữa */
    fun dueAt(min: Int): Long? =
        if (from == 0L || keep || said >= MAX || min <= 0) null else from + min * 60_000L * (said + 1)

    fun minutes(now: Long): Int = if (from == 0L) 0 else ((now - from) / 60_000L).toInt()

    /** Người dùng bấm "Để chạy tiếp" */
    fun keepOn() { keep = true }

    companion object { const val MAX = 3 }
}

/** Thông báo nhắc tắt app, có nút Tắt hẳn / Để chạy tiếp */
object OffReminder {
    const val ACTION_OFF = "vn.xedap.guard.OFF_NOW"
    const val ACTION_KEEP = "vn.xedap.guard.OFF_KEEP"
    const val SAY = "Ứng dụng Hành Trình vẫn đang chạy. Nếu không dùng nữa, bạn tắt đi cho đỡ tốn pin nhé."
    private const val ID = 6
    private const val CH_DAY = "off"
    private const val CH_NIGHT = "off_night"

    /** Báo sang Flutter: người dùng bấm "Để chạy tiếp" */
    var onKeep: (() -> Unit)? = null

    /** 21 giờ đến 4 giờ: chỉ hiện thông báo, không rung, không đọc */
    fun night(): Boolean = Calendar.getInstance().get(Calendar.HOUR_OF_DAY).let { it >= 21 || it < 4 }

    fun show(ctx: Context, title: String, text: String, off: String) {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CH_DAY, "Nhắc tắt app", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(null, null)      // đã có giọng đọc
                enableVibration(true)
            }
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_NIGHT, "Nhắc tắt app (ban đêm, im lặng)", NotificationManager.IMPORTANCE_LOW)
        )
        val f = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        fun act(code: Int, a: String) =
            PendingIntent.getBroadcast(ctx, code, Intent(ctx, OffReceiver::class.java).setAction(a), f)
        val open = PendingIntent.getActivity(
            ctx, 42,
            Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), f
        )
        val n = Notification.Builder(ctx, if (night()) CH_NIGHT else CH_DAY)
            .setSmallIcon(R.drawable.ic_stat)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .addAction(Notification.Action.Builder(null as Icon?, off, act(40, ACTION_OFF)).build())
            .addAction(Notification.Action.Builder(null as Icon?, "Để chạy tiếp", act(41, ACTION_KEEP)).build())
            .build()
        try { nm.notify(ID, n) } catch (e: SecurityException) { }
    }

    fun cancel(ctx: Context) = ctx.getSystemService(NotificationManager::class.java).cancel(ID)
}

/** Hai nút trên thông báo nhắc tắt app */
class OffReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, i: Intent) {
        OffReminder.cancel(ctx)
        when (i.action) {
            // App còn sống: giao cho Flutter (lưu chuyến đang ghi rồi mới đóng)
            OffReminder.ACTION_OFF -> GuardService.onShutdown?.invoke() ?: GuardService.instance?.stopFromNotice()
            OffReminder.ACTION_KEEP -> {
                GuardService.instance?.offNag?.keepOn()
                OffReminder.onKeep?.invoke()
            }
        }
    }
}
