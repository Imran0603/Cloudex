package com.bytex.cloudex

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.view.MotionEvent
import android.view.View
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Native Android interactive WebView PlatformView for CloudeX AI Chat.
 * Renders AI-generated HTML5, CSS3, Three.js WebGL2, 2D Canvas games,
 * SVG graphics, and web apps directly inside chat bubbles and fullscreen modal.
 */
class InlineWebPreviewViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val creationParams = args as? Map<String, Any?>
        val html = creationParams?.get("html") as? String ?: ""
        return InlineWebPreviewView(context, html)
    }
}

@SuppressLint("SetJavaScriptEnabled", "ClickableViewAccessibility")
class InlineWebPreviewView(
    context: Context,
    initialHtml: String,
) : PlatformView {

    private val webView: WebView = object : WebView(context) {
        override fun onTouchEvent(event: MotionEvent?): Boolean {
            // Allow dragging 3D scenes, playing games, and scrolling inside the preview
            // without the outer Flutter chat ListView stealing touch gestures.
            parent?.requestDisallowInterceptTouchEvent(true)
            return super.onTouchEvent(event)
        }
    }

    init {
        webView.setBackgroundColor(Color.parseColor("#0B1020"))
        webView.setLayerType(View.LAYER_TYPE_HARDWARE, null)
        webView.webChromeClient = WebChromeClient()
        webView.webViewClient = WebViewClient()

        webView.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            databaseEnabled = true
            allowFileAccess = true
            allowContentAccess = true
            mediaPlaybackRequiresUserGesture = false
            useWideViewPort = true
            loadWithOverviewMode = true
            builtInZoomControls = false
            displayZoomControls = false
            mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
            cacheMode = WebSettings.LOAD_DEFAULT
        }

        if (initialHtml.isNotBlank()) {
            webView.loadDataWithBaseURL(
                "https://cloudex.bytex.work/",
                initialHtml,
                "text/html",
                "UTF-8",
                null
            )
        }
    }

    override fun getView(): View = webView

    override fun dispose() {
        try {
            webView.stopLoading()
            webView.loadUrl("about:blank")
            webView.clearHistory()
            webView.removeAllViews()
            webView.destroy()
        } catch (_: Exception) {
        }
    }
}
