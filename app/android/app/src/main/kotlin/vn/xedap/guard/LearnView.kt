package vn.xedap.guard

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.VibrationEffect
import android.os.Vibrator
import android.speech.tts.TextToSpeech
import android.view.View
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.Toast
import androidx.annotation.Keep
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.util.Locale

/** Đăng ký ô "Học đường trước" cho giao diện Flutter (AndroidView 'xedap/learn') */
class LearnFactory(private val act: Activity, private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, id: Int, args: Any?): PlatformView =
        LearnView(act, MethodChannel(messenger, "xedap/learn/$id"), args as? Map<*, *> ?: emptyMap<String, Any>())
}

/**
 * Phần đạp thử trên bản đồ: trang web nằm sẵn trong app (assets/hocban), không liên quan tới canh xe
 * và ghi hành trình. Nằm trong một màn Flutter nên màn khoá, báo động vẫn che lên trên được.
 */
@SuppressLint("SetJavaScriptEnabled")
class LearnView(private val act: Activity, private val ch: MethodChannel, args: Map<*, *>) : PlatformView {
    private val box = FrameLayout(act)
    private var web: WebView? = null
    private var tts: TextToSpeech? = null
    @Volatile private var ttsOk = false
    private val url = Uri.parse("https://$HOST/index.html").buildUpon()
        .appendQueryParameter("hanhtrinh", "1")
        .appendQueryParameter("kg", "${args["kg"] ?: ""}")
        .appendQueryParameter("chu", "${args["chu"] ?: 1}")
        .appendQueryParameter("mo", if (args["saved"] == true) "luu" else "")
        .build().toString()

    init {
        open()
        tts = TextToSpeech(act.applicationContext) { st ->
            val r = if (st == TextToSpeech.SUCCESS) tts?.setLanguage(Locale("vi", "VN")) else null
            ttsOk = r != null && r != TextToSpeech.LANG_MISSING_DATA && r != TextToSpeech.LANG_NOT_SUPPORTED
        }
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                // Nút quay lại: trang tự lùi một bước (true), hoặc đang ở màn đầu (false)
                "back" -> web?.evaluateJavascript("!!(window.appBack && window.appBack())") { result.success(it == "true") }
                    ?: result.success(false)
                "pause" -> {
                    web?.evaluateJavascript("dispatchEvent(new Event('apppause'))", null)
                    tts?.stop()
                    web?.onPause()
                    result.success(null)
                }
                "resume" -> { web?.onResume(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun open() {
        val w = WebView(act)
        w.setBackgroundColor(0xffeef1ea.toInt())
        w.overScrollMode = View.OVER_SCROLL_NEVER
        w.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = false
            textZoom = 100
            userAgentString = "$userAgentString HocBanDoDapXe/1.0"
        }
        w.webViewClient = Client()
        w.addJavascriptInterface(May(), "MayAndroid")
        box.addView(w, FrameLayout.LayoutParams(-1, -1))
        web = w
        w.loadUrl(url)
    }

    override fun getView(): View = box

    override fun dispose() {
        ch.setMethodCallHandler(null)
        tts?.shutdown()
        tts = null
        box.removeAllViews()
        web?.destroy()
        web = null
    }

    private inner class Client : WebViewClient() {
        override fun shouldInterceptRequest(v: WebView, q: WebResourceRequest): WebResourceResponse? {
            if (q.url.host != HOST) return null
            val p = q.url.path?.drop(1).orEmpty().ifEmpty { "index.html" }
            return try {
                val m = when (p.substringAfterLast('.')) {
                    "html" -> "text/html"
                    "js" -> "text/javascript"
                    "css" -> "text/css"
                    "woff2" -> "font/woff2"
                    else -> "application/octet-stream"
                }
                WebResourceResponse(m, if (m.startsWith("text/")) "utf-8" else null, act.assets.open("hocban/$p"))
                    .apply { responseHeaders = mapOf("Cache-Control" to "no-cache") }
            } catch (_: IOException) {
                WebResourceResponse("text/plain", "utf-8", 404, "Not Found", null, ByteArrayInputStream(ByteArray(0)))
            }
        }

        override fun shouldOverrideUrlLoading(v: WebView, q: WebResourceRequest): Boolean {
            if (q.url.host == HOST) return false
            if (q.url.scheme == "https") try { act.startActivity(Intent(Intent.ACTION_VIEW, q.url)) } catch (_: Exception) {}
            return true
        }

        /** Nhân web bị tắt (hết bộ nhớ): mở lại trang, không để kéo cả app (đang canh xe) tắt theo */
        override fun onRenderProcessGone(v: WebView, d: RenderProcessGoneDetail): Boolean {
            if (v === web) {
                box.removeAllViews()
                v.destroy()
                web = null
                box.post { if (tts != null) open() }
            }
            return true
        }
    }

    /** Các việc trang web nhờ điện thoại làm */
    @Keep
    private inner class May {
        @JavascriptInterface fun rung(ms: Int) {
            val v = act.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
            if (v.hasVibrator()) v.vibrate(VibrationEffect.createOneShot(ms.coerceIn(1, 1000).toLong(), VibrationEffect.DEFAULT_AMPLITUDE))
        }

        @JavascriptInterface fun noi(t: String) {
            if (ttsOk) tts?.speak(t, TextToSpeech.QUEUE_FLUSH, null, "hocban")
        }

        @JavascriptInterface fun dong() = box.post { ch.invokeMethod("close", null) }.let { }

        @JavascriptInterface fun danDuong(name: String, lat: Double, lng: Double) =
            box.post { ch.invokeMethod("nav", mapOf("name" to name, "lat" to lat, "lng" to lng)) }.let { }

        @JavascriptInterface fun chiaSe(name: String, text: String) = act.runOnUiThread {
            try {
                val f = File(File(act.cacheDir, "share").apply { mkdirs() }, name.replace(Regex("[^A-Za-z0-9._-]"), "_"))
                f.writeText(text)
                val u = FileProvider.getUriForFile(act, "${act.packageName}.xedap.files", f)
                val i = Intent(Intent.ACTION_SEND).setType("application/gpx+xml").putExtra(Intent.EXTRA_STREAM, u)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                i.clipData = ClipData.newRawUri("", u)
                act.startActivity(Intent.createChooser(i, "Gửi đường đi"))
            } catch (e: Exception) {
                Toast.makeText(act, "Chưa gửi được: ${e.message}", Toast.LENGTH_LONG).show()
            }
        }
    }

    private companion object { const val HOST = "hocbando.local" }
}
