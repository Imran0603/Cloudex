package com.bytex.cloudex

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.view.Gravity
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.URLUtil
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

/**
 * Native in-app Telegram Web session Activity for:
 * 1) One-time official Telegram login (phone OTP or QR code via web.telegram.org/k/)
 * 2) Authenticated Private Telegram channel/group media capture & download to CloudeX Cloud
 */
class TelegramWebActivity : Activity() {

    companion object {
        const val EXTRA_MODE = "mode" // "login" | "download"
        const val EXTRA_TARGET_URL = "targetUrl"

        const val RESULT_CONNECTED = "connected"
        const val RESULT_FILE_PATH = "filePath"
        const val RESULT_FILE_NAME = "filename"
        const val RESULT_MIME_TYPE = "mimeType"

        fun clearSessionCookies() {
            try {
                val cm = CookieManager.getInstance()
                cm.removeAllCookies(null)
                cm.flush()
            } catch (_: Exception) {}
            try {
                WebStorage.getInstance().deleteOrigin("https://web.telegram.org")
                WebStorage.getInstance().deleteOrigin("https://t.me")
            } catch (_: Exception) {}
        }
    }

    private lateinit var webView: WebView
    private lateinit var statusView: TextView
    private lateinit var primaryBtn: TextView
    private val mainHandler = Handler(Looper.getMainLooper())
    private var isLoginMode = true
    private var isAuthenticated = false
    private var isFinishingWithResult = false

    private val authPollRunnable = object : Runnable {
        override fun run() {
            if (isFinishing || isDestroyed) return
            checkAuthState()
            mainHandler.postDelayed(this, 1800L)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val mode = intent.getStringExtra(EXTRA_MODE) ?: "login"
        val targetUrl = intent.getStringExtra(EXTRA_TARGET_URL)?.trim() ?: ""
        isLoginMode = mode == "login"

        window.statusBarColor = Color.parseColor("#111318")
        window.navigationBarColor = Color.parseColor("#111318")

        val density = resources.displayMetrics.density
        fun dp(v: Int): Int = (v * density).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.parseColor("#111318"))
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }

        // Top Bar
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(Color.parseColor("#161920"))
            setPadding(dp(12), dp(10), dp(12), dp(10))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }

        val closeBtn = TextView(this).apply {
            text = "Tutup"
            setTextColor(Color.parseColor("#D1D5DB"))
            textSize = 14f
            setPadding(dp(10), dp(8), dp(10), dp(8))
            setOnClickListener {
                finishWithAuthStatus()
            }
        }

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            setPadding(dp(8), 0, dp(8), 0)
        }
        val titleView = TextView(this).apply {
            text = if (isLoginMode) "Log Masuk Telegram" else "Telegram Private Media"
            setTextColor(Color.WHITE)
            textSize = 15f
            setTypeface(null, Typeface.BOLD)
        }
        statusView = TextView(this).apply {
            text = if (isLoginMode) {
                "Log masuk sekali guna nombor telefon atau QR"
            } else {
                "Buka video/gambar, kemudian tekan Simpan Media"
            }
            setTextColor(Color.parseColor("#9CA3AF"))
            textSize = 11.5f
        }
        titleCol.addView(titleView)
        titleCol.addView(statusView)

        primaryBtn = TextView(this).apply {
            text = if (isLoginMode) "Selesai" else "Simpan Media"
            setTextColor(Color.WHITE)
            textSize = 13f
            setTypeface(null, Typeface.BOLD)
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#2AABEE"))
                cornerRadius = dp(10).toFloat()
            }
            setOnClickListener {
                if (isLoginMode) {
                    finishWithAuthStatus()
                } else {
                    triggerActiveMediaCapture()
                }
            }
        }

        topBar.addView(closeBtn)
        topBar.addView(titleCol)
        topBar.addView(primaryBtn)
        root.addView(topBar)

        // WebView
        webView = WebView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f,
            )
            setBackgroundColor(Color.parseColor("#111318"))
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            settings.databaseEnabled = true
            settings.mediaPlaybackRequiresUserGesture = false
            settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            settings.userAgentString =
                "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
        }

        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true)

        webView.addJavascriptInterface(TelegramJsBridge(), "CloudeXTelegramBridge")
        webView.webChromeClient = WebChromeClient()
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?,
            ): Boolean {
                val u = request?.url?.toString() ?: return false
                if (u.startsWith("tg://") || u.startsWith("intent://")) {
                    return true
                }
                return false
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                super.onPageFinished(view, url)
                checkAuthState()
                if (!isLoginMode) {
                    injectDownloadInterceptor()
                }
            }
        }

        webView.setDownloadListener { url, userAgent, contentDisposition, mimeType, _ ->
            if (url.startsWith("blob:")) {
                fetchBlobFromWebView(url, contentDisposition, mimeType)
            } else if (url.startsWith("http://") || url.startsWith("https://")) {
                downloadHttpFile(url, userAgent, contentDisposition, mimeType)
            }
        }

        root.addView(webView)
        setContentView(root)

        val initialUrl = if (isLoginMode || targetUrl.isEmpty()) {
            "https://web.telegram.org/k/"
        } else {
            resolveTelegramWebUrl(targetUrl)
        }
        webView.loadUrl(initialUrl)
        mainHandler.postDelayed(authPollRunnable, 2000L)
    }

    private fun resolveTelegramWebUrl(raw: String): String {
        return TelegramHeadlessDownloader.parseTargetUrl(raw).webUrl
    }

    private fun checkAuthState() {
        val js = """
            (function() {
              try {
                if (localStorage.getItem('user_auth')) return '1';
                for (var i = 0; i < localStorage.length; i++) {
                  var k = localStorage.key(i) || '';
                  if (k.indexOf('auth_key') !== -1 || k === 'xt_instance') {
                    var v = localStorage.getItem(k);
                    if (v && v.length > 10) return '1';
                  }
                }
              } catch(e) {}
              return '0';
            })();
        """.trimIndent()
        webView.evaluateJavascript(js) { res ->
            val authed = res != null && res.contains("1")
            if (authed && !isAuthenticated) {
                isAuthenticated = true
                statusView.text = if (isLoginMode) {
                    "Akaun Telegram disambungkan! Tekan Selesai."
                } else {
                    "Disambungkan · Buka media & tekan Simpan Media"
                }
                statusView.setTextColor(Color.parseColor("#34C759"))
            }
        }
    }

    private fun injectDownloadInterceptor() {
        val js = """
            (function() {
              if (window.__cdxTgInjected) return;
              window.__cdxTgInjected = true;
              var origClick = HTMLAnchorElement.prototype.click;
              HTMLAnchorElement.prototype.click = function() {
                try {
                  if (this.href && this.href.indexOf('blob:') === 0 && this.download) {
                    window.__cdxFetchBlob(this.href, this.download || 'telegram_media', '');
                    return;
                  }
                } catch(e) {}
                return origClick.apply(this, arguments);
              };
              window.__cdxFetchBlob = function(blobUrl, filename, mimeHint) {
                fetch(blobUrl).then(function(r) { return r.blob(); }).then(function(b) {
                  var reader = new FileReader();
                  reader.onloadend = function() {
                    if (typeof reader.result === 'string') {
                      CloudeXTelegramBridge.onCapturedDataUrl(reader.result, filename || 'telegram_media', b.type || mimeHint || '');
                    }
                  };
                  reader.readAsDataURL(b);
                }).catch(function(err) {
                  CloudeXTelegramBridge.onCaptureError('Gagal membaca media: ' + err);
                });
              };
            })();
        """.trimIndent()
        webView.evaluateJavascript(js, null)
    }

    private fun triggerActiveMediaCapture() {
        statusView.text = "Mengambil media aktif..."
        val js = """
            (function() {
              try {
                var vids = Array.from(document.querySelectorAll('video')).filter(function(v) {
                  return (v.currentSrc || v.src) && (v.readyState >= 1 || v.offsetWidth > 60);
                });
                if (vids.length > 0) {
                  vids.sort(function(a,b) { return (b.offsetWidth * b.offsetHeight) - (a.offsetWidth * a.offsetHeight); });
                  var vsrc = vids[0].currentSrc || vids[0].src;
                  if (vsrc) {
                    window.__cdxFetchBlob ? window.__cdxFetchBlob(vsrc, 'telegram_video_' + Date.now() + '.mp4', 'video/mp4') : null;
                    if (!window.__cdxFetchBlob) {
                      fetch(vsrc).then(function(r){return r.blob();}).then(function(b){
                        var fr = new FileReader();
                        fr.onloadend = function(){ CloudeXTelegramBridge.onCapturedDataUrl(fr.result, 'telegram_video_' + Date.now() + '.mp4', b.type || 'video/mp4'); };
                        fr.readAsDataURL(b);
                      });
                    }
                    return 'video';
                  }
                }
                var imgs = Array.from(document.querySelectorAll('.media-viewer-whole img, .media-viewer-movers img, img')).filter(function(im) {
                  return im.src && (im.src.indexOf('blob:') === 0 || im.src.indexOf('data:') === 0) && im.naturalWidth >= 200;
                });
                if (imgs.length > 0) {
                  imgs.sort(function(a,b) { return (b.naturalWidth * b.naturalHeight) - (a.naturalWidth * a.naturalHeight); });
                  var isrc = imgs[0].src;
                  fetch(isrc).then(function(r){return r.blob();}).then(function(b){
                    var fr = new FileReader();
                    fr.onloadend = function(){ CloudeXTelegramBridge.onCapturedDataUrl(fr.result, 'telegram_photo_' + Date.now() + '.jpg', b.type || 'image/jpeg'); };
                    fr.readAsDataURL(b);
                  });
                  return 'image';
                }
                return 'none';
              } catch(e) {
                return 'err:' + e;
              }
            })();
        """.trimIndent()
        webView.evaluateJavascript(js) { res ->
            if (res != null && res.contains("none")) {
                statusView.text = "Buka video/gambar penuh dahulu, kemudian tekan Simpan Media"
                Toast.makeText(
                    this,
                    "Sila tekan/buka video atau gambar dalam Telegram dahulu, kemudian tekan Simpan Media.",
                    Toast.LENGTH_SHORT,
                ).show()
            }
        }
    }

    private fun fetchBlobFromWebView(blobUrl: String, contentDisposition: String?, mimeType: String?) {
        val guessedName = URLUtil.guessFileName(blobUrl, contentDisposition, mimeType)
            .replace(Regex("""[^A-Za-z0-9._-]"""), "_")
        val safeUrl = blobUrl.replace("'", "\\'")
        val safeName = guessedName.replace("'", "\\'")
        val safeMime = (mimeType ?: "").replace("'", "\\'")
        val js = """
            fetch('$safeUrl').then(function(r){return r.blob();}).then(function(b){
              var fr = new FileReader();
              fr.onloadend = function() {
                CloudeXTelegramBridge.onCapturedDataUrl(fr.result, '$safeName', b.type || '$safeMime');
              };
              fr.readAsDataURL(b);
            }).catch(function(e){ CloudeXTelegramBridge.onCaptureError('' + e); });
        """.trimIndent()
        webView.evaluateJavascript(js, null)
    }

    private fun downloadHttpFile(
        url: String,
        userAgent: String?,
        contentDisposition: String?,
        mimeType: String?,
    ) {
        statusView.text = "Memuat turun fail dari Telegram..."
        val cookies = CookieManager.getInstance().getCookie(url) ?: ""
        val guessed = URLUtil.guessFileName(url, contentDisposition, mimeType)
            .replace(Regex("""[^A-Za-z0-9._-]"""), "_")
        Thread {
            try {
                val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 20000
                    readTimeout = 60000
                    if (cookies.isNotEmpty()) setRequestProperty("Cookie", cookies)
                    if (!userAgent.isNullOrEmpty()) setRequestProperty("User-Agent", userAgent)
                }
                val dir = File(cacheDir, "telegram_downloads").apply { mkdirs() }
                val outFile = File(dir, "${System.currentTimeMillis()}_$guessed")
                conn.inputStream.use { input ->
                    FileOutputStream(outFile).use { output -> input.copyTo(output) }
                }
                conn.disconnect()
                mainHandler.post {
                    finishWithCapturedFile(outFile, guessed, mimeType ?: "application/octet-stream")
                }
            } catch (e: Exception) {
                mainHandler.post {
                    statusView.text = "Gagal muat turun: ${e.message}"
                }
            }
        }.start()
    }

    private inner class TelegramJsBridge {
        @JavascriptInterface
        fun onCapturedDataUrl(dataUrl: String?, filename: String?, mimeType: String?) {
            if (dataUrl.isNullOrEmpty() || isFinishingWithResult) return
            Thread {
                try {
                    val commaIdx = dataUrl.indexOf(',')
                    val header = if (commaIdx > 0) dataUrl.substring(0, commaIdx) else ""
                    val b64 = if (commaIdx > 0) dataUrl.substring(commaIdx + 1) else dataUrl
                    val bytes = Base64.decode(b64, Base64.DEFAULT)
                    val resolvedMime = when {
                        !mimeType.isNullOrBlank() -> mimeType
                        header.contains("video/") -> "video/mp4"
                        header.contains("image/png") -> "image/png"
                        header.contains("image/webp") -> "image/webp"
                        header.contains("image/") -> "image/jpeg"
                        else -> "application/octet-stream"
                    }
                    var cleanName = (filename ?: "telegram_media")
                        .replace(Regex("""[^A-Za-z0-9._-]"""), "_")
                    if (!cleanName.contains('.')) {
                        val ext = when {
                            resolvedMime.contains("mp4") -> "mp4"
                            resolvedMime.contains("webm") -> "webm"
                            resolvedMime.contains("png") -> "png"
                            resolvedMime.contains("webp") -> "webp"
                            resolvedMime.contains("jpeg") || resolvedMime.contains("jpg") -> "jpg"
                            resolvedMime.contains("pdf") -> "pdf"
                            else -> "bin"
                        }
                        cleanName = "$cleanName.$ext"
                    }
                    val dir = File(cacheDir, "telegram_downloads").apply { mkdirs() }
                    val outFile = File(dir, "${System.currentTimeMillis()}_$cleanName")
                    FileOutputStream(outFile).use { it.write(bytes) }
                    mainHandler.post {
                        finishWithCapturedFile(outFile, cleanName, resolvedMime)
                    }
                } catch (e: Exception) {
                    mainHandler.post {
                        statusView.text = "Gagal simpan media: ${e.message}"
                    }
                }
            }.start()
        }

        @JavascriptInterface
        fun onCaptureError(msg: String?) {
            mainHandler.post {
                statusView.text = msg ?: "Gagal memuat turun media Telegram"
            }
        }
    }

    private fun finishWithCapturedFile(file: File, filename: String, mimeType: String) {
        if (isFinishingWithResult) return
        isFinishingWithResult = true
        val data = Intent().apply {
            putExtra(RESULT_CONNECTED, true)
            putExtra(RESULT_FILE_PATH, file.absolutePath)
            putExtra(RESULT_FILE_NAME, filename)
            putExtra(RESULT_MIME_TYPE, mimeType)
        }
        setResult(RESULT_OK, data)
        finish()
    }

    private fun finishWithAuthStatus() {
        if (isFinishingWithResult) return
        isFinishingWithResult = true
        val data = Intent().apply {
            putExtra(RESULT_CONNECTED, isAuthenticated)
        }
        setResult(RESULT_OK, data)
        finish()
    }

    override fun onBackPressed() {
        if (this::webView.isInitialized && webView.canGoBack()) {
            webView.goBack()
        } else {
            finishWithAuthStatus()
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacksAndMessages(null)
        try {
            webView.destroy()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
