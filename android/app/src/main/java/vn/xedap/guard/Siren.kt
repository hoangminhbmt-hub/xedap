package vn.xedap.guard

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

/**
 * Còi báo động trên điện thoại: phát bằng kênh BÁO THỨC (vẫn kêu khi máy để im lặng/rung),
 * đẩy âm lượng báo thức lên tối đa trong lúc hú, rung liên tục.
 */
class Siren(private val ctx: Context) {
    private val audio = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val handler = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null
    private var tone: ToneGenerator? = null
    private var savedVolume = -1
    private var stopAt: Runnable? = null

    val playing: Boolean get() = player != null || tone != null

    private fun vibrator(): Vibrator =
        if (Build.VERSION.SDK_INT >= 31)
            (ctx.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
        else
            @Suppress("DEPRECATION") (ctx.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator)

    /** Hú còi; durationMs > 0 thì tự tắt sau khoảng đó (dùng cho nút Thử còi) */
    fun start(durationMs: Long = 0) {
        if (!playing) {
            try {
                savedVolume = audio.getStreamVolume(AudioManager.STREAM_ALARM)
                audio.setStreamVolume(AudioManager.STREAM_ALARM, audio.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
            } catch (e: Exception) {
                savedVolume = -1  // chế độ Không làm phiền có thể chặn đổi âm lượng
            }
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            player = try {
                MediaPlayer().apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ALARM)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build()
                    )
                    setDataSource(ctx, uri)
                    isLooping = true
                    prepare()
                    start()
                }
            } catch (e: Exception) {
                null
            }
            if (player == null) {
                // Không có nhạc báo thức: dùng tiếng bíp khẩn cấp
                tone = try {
                    ToneGenerator(AudioManager.STREAM_ALARM, 100).apply {
                        startTone(ToneGenerator.TONE_CDMA_EMERGENCY_RINGBACK)
                    }
                } catch (e: Exception) {
                    null
                }
            }
            try {
                vibrator().vibrate(VibrationEffect.createWaveform(longArrayOf(0, 800, 300), 0))
            } catch (e: Exception) {
            }
        }
        stopAt?.let { handler.removeCallbacks(it) }
        stopAt = null
        if (durationMs > 0) {
            val r = Runnable { stop() }
            stopAt = r
            handler.postDelayed(r, durationMs)
        }
    }

    fun stop() {
        stopAt?.let { handler.removeCallbacks(it) }
        stopAt = null
        try { player?.stop() } catch (e: Exception) { }
        player?.release()
        player = null
        try { tone?.stopTone() } catch (e: Exception) { }
        tone?.release()
        tone = null
        try { vibrator().cancel() } catch (e: Exception) { }
        if (savedVolume >= 0) {
            try { audio.setStreamVolume(AudioManager.STREAM_ALARM, savedVolume, 0) } catch (e: Exception) { }
            savedVolume = -1
        }
    }

    /** Cảnh báo nhẹ: rung ngắn + 1 tiếng bíp */
    fun beep() {
        try {
            vibrator().vibrate(VibrationEffect.createWaveform(longArrayOf(0, 300, 150, 300), -1))
        } catch (e: Exception) {
        }
        try {
            val t = ToneGenerator(AudioManager.STREAM_ALARM, 80)
            t.startTone(ToneGenerator.TONE_PROP_BEEP2, 400)
            handler.postDelayed({ t.release() }, 600)
        } catch (e: Exception) {
        }
    }
}
