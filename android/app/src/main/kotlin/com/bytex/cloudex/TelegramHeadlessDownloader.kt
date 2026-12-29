package com.bytex.cloudex

import android.annotation.SuppressLint
import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.URLUtil
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URLEncoder
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Invisible offscreen Telegram Web K downloader.
 * Uses the user's existing authenticated WebView session (from one-time login)
 * to jump directly to a private post (`t.me/c/<channel>/<post>`) and stream
 * the media file directly to local cache without opening Telegram UI.
 */
object TelegramHeadlessDownloader {

    private val mainHandler = Handler(Looper.getMainLooper())

    data class ParsedTarget(
        val webUrl: String,
        val channelId: String?,
        val msgId: String?,
    )

    fun parseTargetUrl(raw: String): ParsedTarget {
        val trimmed = raw.trim()
        val privMatch = Regex(
            """(?:t\.me|telegram\.me|telegram\.dog)/c/(\d+)(?:/(\d+))?""",
            RegexOption.IGNORE_CASE,
        ).find(trimmed)
        if (privMatch != null) {
            val chatId = privMatch.groupValues[1]
            val msgId = privMatch.groupValues.getOrNull(2)?.takeIf { it.isNotBlank() }
            val tgAddr = if (msgId != null) {
                "tg://privatepost?channel=$chatId&post=$msgId"
            } else {
                "tg://privatepost?channel=$chatId"
            }
            val encoded = URLEncoder.encode(tgAddr, "UTF-8")
            return ParsedTarget(
                webUrl = "https://web.telegram.org/k/#?tgaddr=$encoded",
                channelId = chatId,
                msgId = msgId,
            )
        }

        val pubMatch = Regex(
            """(?:t\.me|telegram\.me|telegram\.dog)/([A-Za-z0-9_]{3,})(?:/(\d+))?""",
            RegexOption.IGNORE_CASE,
        ).find(trimmed)
        if (pubMatch != null) {
            val user = pubMatch.groupValues[1]
            val msgId = pubMatch.groupValues.getOrNull(2)?.takeIf { it.isNotBlank() }
            if (!user.equals("joinchat", ignoreCase = true) && !user.startsWith("+")) {
                val tgAddr = if (msgId != null) {
                    "tg://resolve?domain=$user&post=$msgId"
                } else {
                    "tg://resolve?domain=$user"
                }
                val encoded = URLEncoder.encode(tgAddr, "UTF-8")
                return ParsedTarget(
                    webUrl = "https://web.telegram.org/k/#?tgaddr=$encoded",
                    channelId = user,
                    msgId = msgId,
                )
            }
        }

        return ParsedTarget(
            webUrl = "https://web.telegram.org/k/",
            channelId = null,
            msgId = null,
        )
    }

    @SuppressLint("SetJavaScriptEnabled")
    fun download(
        activity: Activity,
        rawUrl: String,
        result: MethodChannel.Result,
    ) {
        val target = parseTargetUrl(rawUrl)
        val finished = AtomicBoolean(false)
        val activeStreams = ConcurrentHashMap<String, Pair<File, FileOutputStream>>()
        val activeMeta = ConcurrentHashMap<String, Pair<String, String>>()

        mainHandler.post {
            if (activity.isFinishing || activity.isDestroyed) {
                if (finished.compareAndSet(false, true)) {
                    result.success(mapOf("error" to "Activity unavailable"))
                }
                return@post
            }

            val rootView = activity.window?.decorView as? ViewGroup
            if (rootView == null) {
                if (finished.compareAndSet(false, true)) {
                    result.success(mapOf("error" to "Window unavailable"))
                }
                return@post
            }

            var webView: WebView? = null
            var timeoutRunnable: Runnable? = null

            fun cleanupWebView() {
                timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
                for ((_, pair) in activeStreams) {
                    try {
                        pair.second.close()
                    } catch (_: Exception) {}
                }
                activeStreams.clear()
                activeMeta.clear()
                mainHandler.post {
                    try {
                        webView?.let { wv ->
                            wv.stopLoading()
                            (wv.parent as? ViewGroup)?.removeView(wv)
                            wv.removeAllViews()
                            wv.destroy()
                        }
                    } catch (_: Exception) {}
                    webView = null
                }
            }

            fun complete(payload: Map<String, Any?>) {
                if (!finished.compareAndSet(false, true)) return
                cleanupWebView()
                mainHandler.post {
                    try {
                        result.success(payload)
                    } catch (_: Exception) {}
                }
            }

            fun inferExtension(mime: String): String {
                val m = mime.lowercase()
                return when {
                    m.contains("mp4") -> "mp4"
                    m.contains("webm") -> "webm"
                    m.contains("quicktime") || m.contains("mov") -> "mov"
                    m.contains("mpeg") || m.contains("mp3") -> "mp3"
                    m.contains("ogg") || m.contains("opus") -> "ogg"
                    m.contains("jpeg") || m.contains("jpg") -> "jpg"
                    m.contains("png") -> "png"
                    m.contains("webp") -> "webp"
                    m.contains("gif") -> "gif"
                    m.contains("pdf") -> "pdf"
                    else -> "mp4"
                }
            }

            fun sanitizeName(rawName: String, mime: String): String {
                val base = rawName.ifBlank { "telegram_private_${target.msgId ?: System.currentTimeMillis()}" }
                    .replace(Regex("[^a-zA-Z0-9._-]"), "_")
                return if (base.contains('.')) base else "$base.${inferExtension(mime)}"
            }

            val bridge = object {
                @JavascriptInterface
                fun onNeedsLogin() {
                    complete(
                        mapOf(
                            "connected" to false,
                            "needsLogin" to true,
                            "error" to "Sesi Telegram tamat tempoh. Sila log masuk semula.",
                        ),
                    )
                }

                @JavascriptInterface
                fun beginTransfer(transferId: String, filename: String, mimeType: String) {
                    if (finished.get()) return
                    try {
                        val dir = File(activity.cacheDir, "telegram_captures").apply { mkdirs() }
                        val safeName = sanitizeName(filename, mimeType)
                        val outFile = File(dir, "${System.currentTimeMillis()}_$safeName")
                        val fos = FileOutputStream(outFile)
                        activeStreams[transferId] = Pair(outFile, fos)
                        activeMeta[transferId] = Pair(safeName, mimeType.ifBlank { "application/octet-stream" })
                    } catch (e: Exception) {
                        complete(
                            mapOf(
                                "connected" to true,
                                "needsInteractive" to true,
                                "error" to "Gagal cipta fail sementara: ${e.message}",
                            ),
                        )
                    }
                }

                @JavascriptInterface
                fun appendChunk(transferId: String, base64Chunk: String) {
                    if (finished.get()) return
                    try {
                        val pair = activeStreams[transferId] ?: return
                        val bytes = Base64.decode(base64Chunk, Base64.DEFAULT)
                        pair.second.write(bytes)
                    } catch (e: Exception) {
                        complete(
                            mapOf(
                                "connected" to true,
                                "needsInteractive" to true,
                                "error" to "Gagal tulis media: ${e.message}",
                            ),
                        )
                    }
                }

                @JavascriptInterface
                fun finishTransfer(transferId: String) {
                    if (finished.get()) return
                    val pair = activeStreams.remove(transferId) ?: return
                    val meta = activeMeta.remove(transferId)
                    try {
                        pair.second.flush()
                        pair.second.close()
                        val file = pair.first
                        if (file.exists() && file.length() > 0L) {
                            complete(
                                mapOf(
                                    "connected" to true,
                                    "filePath" to file.absolutePath,
                                    "filename" to (meta?.first ?: file.name),
                                    "mimeType" to (meta?.second ?: "application/octet-stream"),
                                ),
                            )
                        } else {
                            complete(
                                mapOf(
                                    "connected" to true,
                                    "needsInteractive" to true,
                                    "error" to "Fail media kosong.",
                                ),
                            )
                        }
                    } catch (e: Exception) {
                        complete(
                            mapOf(
                                "connected" to true,
                                "needsInteractive" to true,
                                "error" to "Gagal muktamadkan fail: ${e.message}",
                            ),
                        )
                    }
                }

                @JavascriptInterface
                fun onFail(reason: String, needsInteractive: Boolean) {
                    complete(
                        mapOf(
                            "connected" to true,
                            "needsInteractive" to needsInteractive,
                            "error" to reason,
                        ),
                    )
                }
            }

            val msgIdEscaped = (target.msgId ?: "").replace("'", "")
            val channelIdEscaped = (target.channelId ?: "").replace("'", "")
            val autoJs = """
                (function() {
                  if (window.__cdxHeadlessTgStarted) return;
                  window.__cdxHeadlessTgStarted = true;
                  var TARGET_MID = '$msgIdEscaped';
                  var TARGET_CID = '$channelIdEscaped';
                  var transferStarted = false;
                  var clickedBubble = false;
                  var triedDirectHash = false;
                  var startTs = Date.now();

                  function hasAuth() {
                    try {
                      if (localStorage.getItem('user_auth')) return true;
                      for (var i = 0; i < localStorage.length; i++) {
                        var k = localStorage.key(i) || '';
                        if (k.indexOf('auth_key') !== -1 || k === 'xt_instance') {
                          var v = localStorage.getItem(k);
                          if (v && v.length > 10) return true;
                        }
                      }
                    } catch(e) {}
                    return false;
                  }

                  async function streamUrlToBridge(url, filenameHint, mimeHint) {
                    if (transferStarted) return;
                    transferStarted = true;
                    var tid = 'tg_' + Date.now() + '_' + Math.floor(Math.random() * 10000);
                    try {
                      var resp = await fetch(url, { credentials: 'include' });
                      if (!resp.ok) throw new Error('HTTP ' + resp.status);
                      var blob = await resp.blob();
                      if (!blob || blob.size === 0) throw new Error('Empty media blob');
                      var mime = blob.type || mimeHint || 'video/mp4';
                      var fname = filenameHint || ('telegram_private_' + (TARGET_MID || Date.now()));
                      CloudeXTelegramHeadlessBridge.beginTransfer(tid, fname, mime);
                      var chunkSize = 512 * 1024;
                      for (var offset = 0; offset < blob.size; offset += chunkSize) {
                        var slice = blob.slice(offset, Math.min(offset + chunkSize, blob.size));
                        var buf = await slice.arrayBuffer();
                        var bytes = new Uint8Array(buf);
                        var binary = '';
                        var step = 8192;
                        for (var j = 0; j < bytes.length; j += step) {
                          binary += String.fromCharCode.apply(null, bytes.subarray(j, j + step));
                        }
                        CloudeXTelegramHeadlessBridge.appendChunk(tid, btoa(binary));
                      }
                      CloudeXTelegramHeadlessBridge.finishTransfer(tid);
                    } catch (err) {
                      transferStarted = false;
                      CloudeXTelegramHeadlessBridge.onFail('Gagal muat turun media: ' + err, true);
                    }
                  }

                  // Intercept programmatic anchor downloads triggered by Telegram Web K
                  var origClick = HTMLAnchorElement.prototype.click;
                  HTMLAnchorElement.prototype.click = function() {
                    try {
                      if (!transferStarted && this.href && (this.href.indexOf('blob:') === 0 || this.href.indexOf('stream/') !== -1)) {
                        streamUrlToBridge(this.href, this.download || '', '');
                        return;
                      }
                    } catch(e) {}
                    return origClick.apply(this, arguments);
                  };

                  function findTargetBubble() {
                    if (TARGET_MID) {
                      var exact = document.querySelector('[data-mid="' + TARGET_MID + '"]');
                      if (exact) return exact;
                    }
                    var highlighted = document.querySelector('.bubble.is-highlighted');
                    if (highlighted) return highlighted;
                    return null;
                  }

                  function scanAndCapture() {
                    if (transferStarted) return;
                    var elapsed = Date.now() - startTs;

                    if (elapsed > 4500 && !hasAuth()) {
                      var signPage = document.querySelector('.page-sign, .input-field-phone, .auth-image');
                      if (signPage) {
                        CloudeXTelegramHeadlessBridge.onNeedsLogin();
                        return;
                      }
                    }

                    // 1. Check active media viewer (if clicking the bubble opened the full-res viewer)
                    var viewerVideo = document.querySelector('.media-viewer-whole video');
                    if (viewerVideo && (viewerVideo.currentSrc || viewerVideo.src)) {
                      var vsrc = viewerVideo.currentSrc || viewerVideo.src;
                      if (vsrc.indexOf('blob:') === 0 || vsrc.indexOf('stream/') !== -1 || vsrc.indexOf('http') === 0) {
                        streamUrlToBridge(vsrc, 'telegram_video_' + (TARGET_MID || Date.now()) + '.mp4', 'video/mp4');
                        return;
                      }
                    }

                    var bubble = findTargetBubble();
                    if (!bubble) {
                      // Fallback navigation for Telegram Web K if tgaddr didn't open the private chat yet
                      if (!triedDirectHash && elapsed > 5000 && TARGET_CID) {
                        triedDirectHash = true;
                        try {
                          if (/^\d+$/.test(TARGET_CID)) {
                            window.location.hash = '#-' + TARGET_CID;
                          } else {
                            window.location.hash = '#@' + TARGET_CID;
                          }
                        } catch(e) {}
                      }
                      return;
                    }

                    // 2. Check if bubble already has a playable video src
                    var vid = bubble.querySelector('video');
                    if (vid && (vid.currentSrc || vid.src)) {
                      var bsrc = vid.currentSrc || vid.src;
                      if (bsrc.indexOf('blob:') === 0 || bsrc.indexOf('stream/') !== -1 || bsrc.indexOf('http') === 0) {
                        streamUrlToBridge(bsrc, 'telegram_video_' + (TARGET_MID || Date.now()) + '.mp4', 'video/mp4');
                        return;
                      }
                    }

                    // 3. Check if bubble has a document/file container
                    var docEl = bubble.querySelector('.document-container, .document');
                    if (docEl && !clickedBubble) {
                      clickedBubble = true;
                      var dlBtn = docEl.querySelector('.document-ico, .btn-circle, .document-thumb') || docEl;
                      try { dlBtn.click(); } catch(e) {}
                      return;
                    }

                    // 4. Trigger media viewer / video loader inside the target bubble once
                    if (!clickedBubble) {
                      var trigger = bubble.querySelector('.video-play, .btn-circle, .media-photo, .attachment, .media-container');
                      if (trigger) {
                        clickedBubble = true;
                        try { trigger.click(); } catch(e) {}
                        return;
                      }
                    }

                    // 5. Full-res image in media viewer after clicking thumbnail
                    var viewerImg = document.querySelector('.media-viewer-whole img.media-viewer-aspecter, .media-viewer-whole img.thumbnail');
                    if (viewerImg && viewerImg.src && (viewerImg.src.indexOf('blob:') === 0 || viewerImg.src.indexOf('http') === 0) && viewerImg.naturalWidth > 120) {
                      streamUrlToBridge(viewerImg.src, 'telegram_photo_' + (TARGET_MID || Date.now()) + '.jpg', 'image/jpeg');
                      return;
                    }

                    // 6. Fallback: direct photo inside target bubble after 7s if no video appeared
                    if (elapsed > 7000) {
                      var imgs = bubble.querySelectorAll('img');
                      var bestImg = null;
                      var bestArea = 0;
                      for (var k = 0; k < imgs.length; k++) {
                        var im = imgs[k];
                        if (!im.src || im.src.indexOf('data:') === 0) continue;
                        var area = (im.naturalWidth || im.width || 0) * (im.naturalHeight || im.height || 0);
                        if (area > bestArea && area > 20000) {
                          bestArea = area;
                          bestImg = im;
                        }
                      }
                      if (bestImg) {
                        streamUrlToBridge(bestImg.src, 'telegram_photo_' + (TARGET_MID || Date.now()) + '.jpg', 'image/jpeg');
                        return;
                      }
                    }
                  }

                  setInterval(scanAndCapture, 650);
                })();
            """.trimIndent()

            val density = activity.resources.displayMetrics.density
            val vpW = (390 * density).toInt().coerceAtLeast(720)
            val vpH = (844 * density).toInt().coerceAtLeast(1280)
            val wv = WebView(activity).apply {
                // Full mobile viewport size positioned offscreen so Telegram Web K's
                // virtualized message list & IntersectionObserver render bubbles and load media!
                alpha = 0.01f
                translationX = 10000f
                isFocusable = false
                isFocusableInTouchMode = false
                isClickable = false
                layoutParams = ViewGroup.LayoutParams(vpW, vpH)
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.databaseEnabled = true
                settings.mediaPlaybackRequiresUserGesture = false
                settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
                settings.userAgentString =
                    "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"
            }
            webView = wv

            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(wv, true)
            wv.addJavascriptInterface(bridge, "CloudeXTelegramHeadlessBridge")
            wv.webChromeClient = WebChromeClient()
            wv.webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(
                    view: WebView?,
                    request: WebResourceRequest?,
                ): Boolean {
                    val u = request?.url?.toString() ?: return false
                    return u.startsWith("tg://") || u.startsWith("intent://")
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    super.onPageFinished(view, url)
                    try {
                        view?.evaluateJavascript(autoJs, null)
                    } catch (_: Exception) {}
                }
            }

            wv.setDownloadListener { url, userAgent, contentDisposition, mimeType, _ ->
                if (finished.get()) return@setDownloadListener
                val guessedName = URLUtil.guessFileName(url, contentDisposition, mimeType)
                if (url.startsWith("blob:")) {
                    val safeUrl = url.replace("'", "\\'")
                    val safeName = guessedName.replace("'", "\\'")
                    val safeMime = mimeType.replace("'", "\\'")
                    wv.evaluateJavascript(
                        """
                        (async function(){
                          try {
                            var r = await fetch('$safeUrl');
                            var b = await r.blob();
                            var tid = 'dl_' + Date.now();
                            CloudeXTelegramHeadlessBridge.beginTransfer(tid, '$safeName', b.type || '$safeMime');
                            var cs = 512 * 1024;
                            for (var o = 0; o < b.size; o += cs) {
                              var ab = await b.slice(o, Math.min(o + cs, b.size)).arrayBuffer();
                              var u8 = new Uint8Array(ab);
                              var bin = '';
                              for (var i = 0; i < u8.length; i += 8192) {
                                bin += String.fromCharCode.apply(null, u8.subarray(i, i + 8192));
                              }
                              CloudeXTelegramHeadlessBridge.appendChunk(tid, btoa(bin));
                            }
                            CloudeXTelegramHeadlessBridge.finishTransfer(tid);
                          } catch(e) {
                            CloudeXTelegramHeadlessBridge.onFail('Gagal muat turun: ' + e, true);
                          }
                        })();
                        """.trimIndent(),
                        null,
                    )
                } else if (url.startsWith("http://") || url.startsWith("https://")) {
                    Thread {
                        try {
                            val dir = File(activity.cacheDir, "telegram_captures").apply { mkdirs() }
                            val safeName = sanitizeName(guessedName, mimeType)
                            val outFile = File(dir, "${System.currentTimeMillis()}_$safeName")
                            val conn = (URL(url).openConnection() as HttpURLConnection).apply {
                                instanceFollowRedirects = true
                                connectTimeout = 15000
                                readTimeout = 60000
                                if (userAgent.isNotBlank()) setRequestProperty("User-Agent", userAgent)
                                val cookie = CookieManager.getInstance().getCookie(url)
                                if (!cookie.isNullOrBlank()) setRequestProperty("Cookie", cookie)
                            }
                            conn.inputStream.use { inp ->
                                FileOutputStream(outFile).use { out -> inp.copyTo(out) }
                            }
                            complete(
                                mapOf(
                                    "connected" to true,
                                    "filePath" to outFile.absolutePath,
                                    "filename" to safeName,
                                    "mimeType" to mimeType.ifBlank { "application/octet-stream" },
                                ),
                            )
                        } catch (e: Exception) {
                            complete(
                                mapOf(
                                    "connected" to true,
                                    "needsInteractive" to true,
                                    "error" to "Gagal muat turun HTTP: ${e.message}",
                                ),
                            )
                        }
                    }.start()
                }
            }

            rootView.addView(wv)
            wv.loadUrl(target.webUrl)

            timeoutRunnable = Runnable {
                complete(
                    mapOf(
                        "connected" to true,
                        "needsInteractive" to true,
                        "error" to "Media tidak ditemui secara automatik. Pastikan anda sudah menyertai saluran/kumpulan private tersebut.",
                    ),
                )
            }
            mainHandler.postDelayed(timeoutRunnable!!, 45000L)
        }
    }
}
