package com.church.logosbox.logosbox_app

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Application
import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * 5.26.198: 성경대학 lectures play inside LogosON through YouTube's official
 * embedded iframe player (https://www.youtube.com/embed/<id>). No media streams
 * are extracted. Playback stops when the app goes to the background and the
 * WebView is destroyed with the view, so audio never leaks.
 */
class YouTubeEmbedViewFactory(private val activity: Activity) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val videoId = params?.get("videoId") as? String ?: ""
        return YouTubeEmbedView(activity, context, videoId)
    }

    companion object {
        const val VIEW_TYPE = "logoson/youtube_embed"
    }
}

class YouTubeEmbedView(
    private val activity: Activity,
    context: Context,
    videoId: String,
) : PlatformView {
    private val container = FrameLayout(context)
    private var webView: WebView? = null
    private var destroyed = false
    private var customView: View? = null
    private var customCallback: WebChromeClient.CustomViewCallback? = null
    private var backCallback: Any? = null

    // No background playback for YouTube embeds: pause the WebView with the activity.
    private val lifecycleCallbacks = object : Application.ActivityLifecycleCallbacks {
        override fun onActivityPaused(a: Activity) {
            if (a === activity && !destroyed) webView?.onPause()
        }

        override fun onActivityResumed(a: Activity) {
            if (a === activity && !destroyed) webView?.onResume()
        }

        override fun onActivityCreated(a: Activity, b: Bundle?) {}
        override fun onActivityStarted(a: Activity) {}
        override fun onActivityStopped(a: Activity) {}
        override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
        override fun onActivityDestroyed(a: Activity) {
            if (a === activity) release()
        }
    }

    init {
        container.setBackgroundColor(Color.BLACK)
        if (isValidVideoId(videoId)) {
            val web = createWebView(context)
            webView = web
            container.addView(
                web,
                FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
            // 5.26.199: YouTube rejects embeds whose Referer is youtube.com itself
            // (Error 152-4 / 153). Use the app's own HTTPS origin instead.
            web.loadDataWithBaseURL(
                "$APP_ORIGIN/",
                embedHtml(videoId),
                "text/html",
                "UTF-8",
                null,
            )
            activity.application.registerActivityLifecycleCallbacks(lifecycleCallbacks)
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun createWebView(context: Context): WebView {
        val web = WebView(context)
        web.setBackgroundColor(Color.BLACK)
        web.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            allowFileAccess = false
            allowContentAccess = false
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        }
        runCatching {
            CookieManager.getInstance().setAcceptCookie(true)
            CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)
        }
        web.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                // Keep YouTube embed / consent pages inside the WebView; swallow
                // everything else (intent://, market://, external sites) so nothing crashes
                // and the user is not bounced out of LogosON.
                return !isAllowedInApp(request.url)
            }

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                runCatching { (view.parent as? ViewGroup)?.removeView(view) }
                runCatching { view.destroy() }
                if (webView === view) webView = null
                return true
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onShowCustomView(view: View, callback: CustomViewCallback) {
                if (customView != null) {
                    callback.onCustomViewHidden()
                    return
                }
                val decor = activity.window.decorView as? ViewGroup ?: run {
                    callback.onCustomViewHidden()
                    return
                }
                customView = view
                customCallback = callback
                view.setBackgroundColor(Color.BLACK)
                decor.addView(
                    view,
                    FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT,
                    ),
                )
                activeFullscreen = this@YouTubeEmbedView
                registerBackCallback()
                view.isFocusableInTouchMode = true
                view.requestFocus()
                view.setOnKeyListener { _, keyCode, event ->
                    if (keyCode == KeyEvent.KEYCODE_BACK) {
                        if (event.action == KeyEvent.ACTION_UP) hideCustomView()
                        true
                    } else {
                        false
                    }
                }
            }

            override fun onHideCustomView() {
                hideCustomView()
            }
        }
        return web
    }

    private fun registerBackCallback() {
        if (Build.VERSION.SDK_INT < 33) return
        runCatching {
            val cb = android.window.OnBackInvokedCallback { hideCustomView() }
            activity.onBackInvokedDispatcher.registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_OVERLAY,
                cb,
            )
            backCallback = cb
        }
    }

    private fun unregisterBackCallback() {
        val cb = backCallback ?: return
        backCallback = null
        if (Build.VERSION.SDK_INT < 33) return
        runCatching {
            activity.onBackInvokedDispatcher.unregisterOnBackInvokedCallback(
                cb as android.window.OnBackInvokedCallback,
            )
        }
    }

    private fun hideCustomView() {
        val view = customView ?: return
        customView = null
        runCatching { (view.parent as? ViewGroup)?.removeView(view) }
        val cb = customCallback
        customCallback = null
        runCatching { cb?.onCustomViewHidden() }
        if (activeFullscreen === this) activeFullscreen = null
        unregisterBackCallback()
    }

    override fun getView(): View = container

    override fun dispose() {
        release()
    }

    private fun release() {
        if (destroyed) return
        destroyed = true
        hideCustomView()
        runCatching { activity.application.unregisterActivityLifecycleCallbacks(lifecycleCallbacks) }
        val web = webView ?: return
        webView = null
        runCatching {
            web.stopLoading()
            web.loadUrl("about:blank")
            web.onPause()
            web.webChromeClient = null
            (web.parent as? ViewGroup)?.removeView(web)
            web.removeAllViews()
            web.destroy()
        }
    }

    companion object {
        /** 5.26.199: non-YouTube HTTPS origin used as the embed Referer. */
        const val APP_ORIGIN = "https://app.logoson.player"

        private val VIDEO_ID = Regex("^[A-Za-z0-9_-]{6,20}$")

        @Volatile
        private var activeFullscreen: YouTubeEmbedView? = null

        fun isValidVideoId(id: String): Boolean = VIDEO_ID.matches(id)

        /** Called from MainActivity.onBackPressed (pre-predictive back). */
        fun hideActiveFullscreen(): Boolean {
            val active = activeFullscreen ?: return false
            if (active.customView == null) {
                activeFullscreen = null
                return false
            }
            active.hideCustomView()
            return true
        }

        private fun isAllowedInApp(uri: Uri?): Boolean {
            if (uri == null) return false
            val scheme = uri.scheme?.lowercase() ?: return false
            if (scheme != "https" && scheme != "http") return false
            val host = uri.host?.lowercase() ?: return false
            return host == "youtube.com" || host.endsWith(".youtube.com") ||
                host == "youtube-nocookie.com" || host.endsWith(".youtube-nocookie.com") ||
                host == "consent.google.com"
        }

        private fun embedHtml(videoId: String): String = """
            <!DOCTYPE html>
            <html>
            <head>
            <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
            <meta name="referrer" content="strict-origin-when-cross-origin">
            <style>
              html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }
              iframe { position: absolute; inset: 0; width: 100%; height: 100%; border: 0; }
            </style>
            </head>
            <body>
            <iframe src="https://www.youtube.com/embed/$videoId?autoplay=1&amp;playsinline=1&amp;rel=0&amp;modestbranding=1&amp;fs=1&amp;enablejsapi=1&amp;origin=https%3A%2F%2Fapp.logoson.player"
              allow="autoplay; encrypted-media; fullscreen; picture-in-picture"
              allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe>
            </body>
            </html>
        """.trimIndent()
    }
}
