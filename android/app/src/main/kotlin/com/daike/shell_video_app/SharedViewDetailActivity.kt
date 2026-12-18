package com.daike.shell_video_app

import android.content.Intent
import android.graphics.Rect
import android.os.Bundle
import android.util.Base64
import android.util.Log
import com.itgsa.animation.sharedview.ViewAnimationConfig
import com.itgsa.animation.sharedview.ViewAnimationManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * 一镜到底（SharedView Kit）目标页宿主。
 *
 * 独立的 FlutterActivity 使用专用 Dart 入口 sharedViewMain，只承载
 * 目标页面（合成台等），从而让金标联盟 SharedView Kit 的 Activity 级
 * 共享元素转场生效。退出时先调用 overrideViewAnimationTransition
 * 刷新返回 bounds / 圆角，再 finish 回主 Activity。
 */
class SharedViewDetailActivity : FlutterActivity() {
    companion object {
        private const val TAG = "ShellVideoSharedView"
        internal const val CHANNEL = "com.daike.shell_video_app/shared_view_host"
        const val EXTRA_KIND = "sv_kind"
        const val EXTRA_PAYLOAD = "sv_payload"
        const val EXTRA_LEFT = "sv_left"
        const val EXTRA_TOP = "sv_top"
        const val EXTRA_RIGHT = "sv_right"
        const val EXTRA_BOTTOM = "sv_bottom"
        const val EXTRA_RADIUS = "sv_radius"
    }

    private var overrideDone = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.i(TAG, "SharedViewDetailActivity onCreate kind=${intent?.getStringExtra(EXTRA_KIND)}")
    }

    override fun getDartEntrypointFunctionName(): String = "sharedViewMain"

    override fun getInitialRoute(): String {
        val intent = intent
        val bounds = JSONArray()
        bounds.put(intent.getIntExtra(EXTRA_LEFT, 0))
        bounds.put(intent.getIntExtra(EXTRA_TOP, 0))
        bounds.put(intent.getIntExtra(EXTRA_RIGHT, 0))
        bounds.put(intent.getIntExtra(EXTRA_BOTTOM, 0))
        val json = JSONObject().apply {
            put("kind", intent.getStringExtra(EXTRA_KIND) ?: "")
            put("payload", intent.getStringExtra(EXTRA_PAYLOAD) ?: "{}")
            put("bounds", bounds)
            put("radius", intent.getFloatExtra(EXTRA_RADIUS, 0f).toDouble())
        }
        val encoded = Base64.encodeToString(
            json.toString().toByteArray(Charsets.UTF_8),
            Base64.URL_SAFE or Base64.NO_WRAP,
        )
        return "/sharedview/$encoded"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "finish" -> {
                        finish()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun finish() {
        applyBackOverride()
        super.finish()
    }

    /**
     * 返回前按共享规范刷新返回动画参数。异常不得阻断 finish，否则页面会卡死。
     */
    private fun applyBackOverride() {
        if (overrideDone) return
        overrideDone = true
        try {
            if (ViewAnimationManager.isViewAnimationSupported() <= 0) return
            val intent = intent ?: return
            val bounds = Rect(
                intent.getIntExtra(EXTRA_LEFT, 0),
                intent.getIntExtra(EXTRA_TOP, 0),
                intent.getIntExtra(EXTRA_RIGHT, 0),
                intent.getIntExtra(EXTRA_BOTTOM, 0),
            )
            if (bounds.width() <= 0 || bounds.height() <= 0) return
            val radius = intent.getFloatExtra(EXTRA_RADIUS, 0f).coerceAtLeast(0f)
            val config = ViewAnimationConfig()
                .setRadius(radius)
                .setBounds(bounds)
            ViewAnimationManager.overrideViewAnimationTransition(this, config.toBundle())
            Log.i(TAG, "finish override applied bounds=$bounds radius=$radius")
        } catch (t: Throwable) {
            Log.w(TAG, "overrideViewAnimationTransition failed, skip", t)
        }
    }
}