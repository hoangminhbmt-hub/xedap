package vn.xedap.guard

import android.app.Activity
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/** Màn hình báo động đỏ: hiện cả khi máy đang khoá / màn hình tắt */
class AlarmActivity : Activity() {

    private lateinit var tvTitle: TextView
    private lateinit var tvMsg: TextView
    private val refresh: () -> Unit = { render() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        val d = resources.displayMetrics.density
        fun dp(v: Int) = (v * d).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.rgb(0xB7, 0x1C, 0x1C))
            setPadding(dp(24), dp(24), dp(24), dp(24))
        }
        tvTitle = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 34f
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        tvMsg = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 20f
            gravity = Gravity.CENTER
            setPadding(0, dp(20), 0, dp(40))
        }
        val mute = Button(this).apply {
            text = "🔇 TẮT ÂM THANH"
            textSize = 22f
            setTextColor(Color.rgb(0xB7, 0x1C, 0x1C))
            setBackgroundColor(Color.WHITE)
            setPadding(dp(16), dp(20), dp(16), dp(20))
            setOnClickListener { GuardService.instance?.mute() }
        }
        val close = Button(this).apply {
            text = "Mở app"
            textSize = 18f
            setOnClickListener {
                GuardService.instance?.mute()
                startActivity(android.content.Intent(this@AlarmActivity, MainActivity::class.java).putExtra("tab", "guard"))
                finish()
            }
        }
        val lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
        root.addView(tvTitle, lp)
        root.addView(tvMsg, lp)
        root.addView(mute, lp)
        root.addView(close, LinearLayout.LayoutParams(lp).apply { topMargin = dp(16) })
        setContentView(root)
        render()
    }

    private fun render() {
        val s = GuardService.instance
        tvTitle.text = s?.alarmTitle?.ifEmpty { null } ?: "🚨 BÁO ĐỘNG"
        tvMsg.text = (s?.alarmMsg ?: "") +
            if (s?.siren?.playing == true) "" else "\n\n(Đã tắt âm thanh)"
    }

    override fun onResume() {
        super.onResume()
        GuardService.listeners.add(refresh)
        render()
    }

    override fun onPause() {
        GuardService.listeners.remove(refresh)
        super.onPause()
    }

    override fun onNewIntent(intent: android.content.Intent?) {
        super.onNewIntent(intent)
        render()
    }

    @Deprecated("Dùng nút trên màn hình")
    override fun onBackPressed() {
        // Bấm Quay lại = tắt âm thanh rồi đóng (không để còi kêu mà không thấy màn hình)
        GuardService.instance?.mute()
        @Suppress("DEPRECATION")
        super.onBackPressed()
    }
}
