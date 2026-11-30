package io.github.suyh1.record_everything

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.text.TextUtils
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.ArrayDeque
import kotlin.math.abs
import kotlin.math.roundToInt

class BookOverlayBridge(private val activity: Activity) {
    private var attachedChannel: MethodChannel? = null

    fun detach() {
        attachedChannel?.setMethodCallHandler(null)
        if (ReadingWindow.listener?.get() === attachedChannel) ReadingWindow.listener = null
        attachedChannel = null
    }

    fun configure(engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "record_everything/book_overlay")
        attachedChannel = channel
        ReadingWindow.listener = WeakReference(channel)
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "state" -> {
                        val allowed = Settings.canDrawOverlays(activity)
                        if (!allowed && ReadingWindow.bookId != null) ReadingWindow.close()
                        result.success(mapOf(
                            "allowed" to allowed,
                            "bookId" to ReadingWindow.bookId,
                        ))
                    }
                    "permission" -> {
                        activity.startActivity(Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:" + activity.packageName)))
                        result.success(null)
                    }
                    "show" -> {
                        val id = call.argument<Number>("bookId")?.toLong()
                        val title = call.argument<String>("title")
                        if (id == null || title.isNullOrBlank() || !Settings.canDrawOverlays(activity)) {
                            result.success(false)
                        } else {
                            ReadingWindow.show(activity, id, title)
                            result.success(true)
                        }
                    }
                    "close" -> { ReadingWindow.close(); result.success(null) }
                    "take" -> result.success(ReadingWindow.pending.pollFirst())
                    else -> result.notImplemented()
                }
            } catch (failure: RuntimeException) {
                result.error("overlay", failure.localizedMessage, null)
            }
        }
        receive(activity.intent)
    }

    fun receive(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND || intent.type?.startsWith("text/") != true) return
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() ?: return
        // Relaunching an existing activity must not create the same draft twice.
        intent.removeExtra(Intent.EXTRA_TEXT)
        if (!Settings.canDrawOverlays(activity) && ReadingWindow.bookId != null) {
            ReadingWindow.close()
        }
        if (text.isNotBlank()) ReadingWindow.enqueue("share", ReadingWindow.bookId, text)
    }
}

/** Application-context window survives hiding the activity. Android removes it when the process exits. */
private object ReadingWindow {
    var listener: WeakReference<MethodChannel>? = null
    val pending = ArrayDeque<Map<String, Any?>>()
    var bookId: Long? = null
        private set
    private var view: View? = null
    private var manager: WindowManager? = null

    fun enqueue(action: String, id: Long?, text: String? = null) {
        pending.addLast(mapOf("action" to action, "bookId" to id, "text" to text))
        listener?.get()?.invokeMethod("pending", null)
    }

    fun close() {
        view?.let {
            try {
                manager?.removeViewImmediate(it)
            } catch (_: IllegalArgumentException) {
                // Android may already have removed the window after permission revocation.
            }
        }
        manager = null
        view = null
        bookId = null
    }

    @Suppress("DEPRECATION")
    fun show(activity: Activity, id: Long, title: String) {
        close()
        val app = activity.applicationContext
        val context = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val display = activity.display ?: activity.windowManager.defaultDisplay
            app.createDisplayContext(display)
                .createWindowContext(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY, null)
        } else {
            app
        }
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        fun dp(n: Int) = (n * context.resources.displayMetrics.density).roundToInt()
        val panel = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(4), dp(2), dp(4), dp(2))
            elevation = dp(5).toFloat()
            background = GradientDrawable().apply {
                setColor(Color.rgb(250, 249, 246))
                cornerRadius = dp(12).toFloat()
                setStroke(dp(1), Color.rgb(180, 175, 167))
            }
        }
        val handle = TextView(context).apply {
            text = title
            contentDescription = "《$title》阅读悬浮窗，轻点折叠或展开，拖动移动"
            gravity = Gravity.CENTER
            textSize = 15f
            maxWidth = dp(200)
            minWidth = dp(96)
            minHeight = dp(48)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setTextColor(Color.rgb(32, 33, 36))
        }
        panel.addView(handle)
        val actions = LinearLayout(context).apply { orientation = LinearLayout.HORIZONTAL }
        panel.addView(actions)
        fun button(label: String, activate: () -> Unit) {
            actions.addView(Button(context, null, android.R.attr.borderlessButtonStyle).apply {
                text = label
                textSize = 13f
                isAllCaps = false
                minWidth = dp(48)
                minimumWidth = dp(48)
                minHeight = dp(48)
                setPadding(dp(5), 0, dp(5), 0)
                setTextColor(Color.rgb(133, 54, 35))
                setOnClickListener { activate() }
            })
        }
        fun open(action: String) {
            try {
                // The system only brings the app forward on an explicit tap.
                val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                    ?: throw IllegalStateException("没有应用入口")
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                context.startActivity(launch)
                enqueue(action, id)
                actions.visibility = View.GONE
            } catch (_: RuntimeException) {
                Toast.makeText(context, "无法打开阅读记录，请从应用图标返回。", Toast.LENGTH_SHORT).show()
            }
        }
        button("摘录") { open("excerpt") }
        button("计时") { open("timer") }
        button("关闭") { close() }

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT, WindowManager.LayoutParams.WRAP_CONTENT,
            if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.LEFT
            x = dp(8)
            y = dp(96)
        }
        fun moveIntoBounds(x: Int, y: Int) {
            val minX: Int
            val minY: Int
            val maxX: Int
            val maxY: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val windowMetrics = wm.currentWindowMetrics
                val insets = windowMetrics.windowInsets.getInsetsIgnoringVisibility(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
                )
                val bounds = windowMetrics.bounds
                minX = insets.left
                minY = insets.top
                maxX = (bounds.width() - insets.right - panel.width).coerceAtLeast(minX)
                maxY = (bounds.height() - insets.bottom - panel.height).coerceAtLeast(minY)
            } else {
                val metrics = context.resources.displayMetrics
                minX = 0
                minY = 0
                maxX = (metrics.widthPixels - panel.width).coerceAtLeast(0)
                maxY = (metrics.heightPixels - panel.height).coerceAtLeast(0)
            }
            params.x = x.coerceIn(minX, maxX)
            params.y = y.coerceIn(minY, maxY)
            if (panel.isAttachedToWindow) {
                try {
                    wm.updateViewLayout(panel, params)
                } catch (_: IllegalArgumentException) {
                    close()
                }
            }
        }
        panel.addOnLayoutChangeListener { _, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
            if (right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop) {
                panel.post { if (panel.isAttachedToWindow) moveIntoBounds(params.x, params.y) }
            }
        }
        handle.setOnClickListener {
            actions.visibility = if (actions.visibility == View.VISIBLE) View.GONE else View.VISIBLE
        }
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var dragging = false
        handle.setOnTouchListener { v, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = event.rawX; downY = event.rawY
                    startX = params.x; startY = params.y
                    dragging = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (abs(dx) + abs(dy) > dp(6)) dragging = true
                    if (dragging) {
                        moveIntoBounds(startX + dx.roundToInt(), startY + dy.roundToInt())
                    }
                    true
                }
                MotionEvent.ACTION_UP -> { if (!dragging) v.performClick(); true }
                MotionEvent.ACTION_CANCEL -> true
                else -> false
            }
        }
        wm.addView(panel, params)
        view = panel
        manager = wm
        bookId = id
    }
}
