package com.daike.shell_video_app

import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Rect
import android.os.Build
import android.util.Log
import com.itgsa.animation.sharedview.ViewAnimationConfig
import com.itgsa.animation.sharedview.ViewAnimationListener
import com.itgsa.animation.sharedview.ViewAnimationManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 主入口 Activity。
 *
 * 除了正常承载 Flutter 主界面外，还通过 MethodChannel 暴露金标联盟
 * SharedView Kit（一镜到底 / 无缝共享元素转场）的启动能力：
 * 由 Flutter 侧传入卡片截图、屏幕坐标与圆角，原生直接调用
 * ViewAnimationManager.makeViewAnimationOptions(bitmap, ...) 拉起
 * SharedViewDetailActivity，实现列表卡片 → 详情页的系统级无缝转场。
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val TAG = "ShellVideoSharedView"
        internal const val CHANNEL = "com.daike.shell_video_app/shared_view"

        private val systemProperties by lazy {
            runCatching {
                Class.forName("android.os.SystemProperties").getMethod("get", String::class.java)
            }.getOrNull()
        }

        private fun systemProperty(name: String): String = runCatching {
            systemProperties?.invoke(null, name) as? String
        }.getOrDefault("").orEmpty()

        /** 机型市场名：小米 / HyperOS 的 ro.product.marketname（如 Xiaomi Pad 6 Pro），兜底 Build.MODEL */
        private fun marketName(): String {
            val m = systemProperty("ro.product.marketname")
            return if (m.isNotBlank()) m else (Build.MODEL ?: "")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.daike.shell_video_app/device_profile")
            .setMethodCallHandler { call, result ->
                if (call.method == "profile") {
                    try {
                        val cfg = resources.configuration
                        result.success(mapOf(
                            "marketName" to marketName(),
                            "model" to (Build.MODEL ?: ""),
                            "brand" to (Build.BRAND ?: ""),
                            "manufacturer" to (Build.MANUFACTURER ?: ""),
                            "device" to (Build.DEVICE ?: ""),
                            "characteristics" to systemProperty("ro.build.characteristics"),
                            "smallestWidthDp" to cfg.smallestScreenWidthDp,
                            "widthDp" to cfg.screenWidthDp,
                            "heightDp" to cfg.screenHeightDp,
                            "sdkInt" to Build.VERSION.SDK_INT,
                        ))
                    } catch (t: Throwable) {
                        result.error("E", t.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> {
                        val supported = try {
                            val protocol = ViewAnimationManager.isViewAnimationSupported()
                            Log.i(TAG, "isViewAnimationSupported protocol=$protocol")
                            protocol > 0
                        } catch (t: Throwable) {
                            Log.w(TAG, "isViewAnimationSupported failed", t)
                            false
                        }
                        result.success(supported)
                    }

                    "diagnostics" -> {
                        val info = try {
                            val protocol = ViewAnimationManager.isViewAnimationSupported()
                            val extras = ViewAnimationManager.getViewAnimationExtras()
                            "protocol=$protocol, kit=${ViewAnimationManager.KIT_VERSION_NAME}, " +
                                "sdk=${ViewAnimationManager.SDK_VERSION_NAME}, extras=${extras ?: "null"}"
                        } catch (t: Throwable) {
                            "error=${t.javaClass.simpleName}: ${t.message}"
                        }
                        Log.i(TAG, "diagnostics: $info")
                        result.success(info)
                    }

                    "start" -> {
                        try {
                            val kind = call.argument<String>("kind") ?: ""
                            val payload = call.argument<String>("payload") ?: "{}"
                            val rectValues = call.argument<List<*>>("rect")
                            val radius = (call.argument<Number>("radius") ?: 0).toFloat()
                            val png = call.argument<ByteArray>("png")

                            if (kind.isEmpty() || rectValues == null || rectValues.size != 4 || png == null || png.isEmpty()) {
                                Log.w(TAG, "start rejected: invalid args kind=$kind rect=$rectValues png=${png?.size}")
                                result.success(false)
                                return@setMethodCallHandler
                            }

                            val protocol = ViewAnimationManager.isViewAnimationSupported()
                            if (protocol <= 0) {
                                Log.w(TAG, "start rejected: protocol=$protocol")
                                result.success(false)
                                return@setMethodCallHandler
                            }

                            val bounds = Rect(
                                (rectValues[0] as Number).toInt(),
                                (rectValues[1] as Number).toInt(),
                                (rectValues[2] as Number).toInt(),
                                (rectValues[3] as Number).toInt(),
                            )
                            val bitmap = BitmapFactory.decodeByteArray(png, 0, png.size)
                            if (bitmap == null || bounds.width() <= 0 || bounds.height() <= 0) {
                                Log.w(TAG, "start rejected: bitmap=$bitmap bounds=$bounds")
                                result.success(false)
                                return@setMethodCallHandler
                            }
                            Log.i(TAG, "start: kind=$kind bounds=$bounds radius=$radius bitmap=${bitmap.width}x${bitmap.height}")

                            val config = ViewAnimationConfig()
                                .setRadius(radius.coerceAtLeast(0f))
                            val bundle = config.toBundle()
                            val listener = object : ViewAnimationListener {
                                override fun onAnimationStart(animMode: Int) {
                                    Log.i(TAG, "shared view animation start, mode=$animMode")
                                }

                                override fun onAnimationCancel(animMode: Int) {
                                    Log.i(TAG, "shared view animation cancel, mode=$animMode")
                                }

                                override fun onAnimationEnd(animMode: Int) {
                                    Log.i(TAG, "shared view animation end, mode=$animMode")
                                }
                            }
                            val options = ViewAnimationManager.makeViewAnimationOptions(
                                bitmap,
                                bounds,
                                radius.coerceAtLeast(0f),
                                bundle,
                                listener,
                            )
                            if (options == null) {
                                Log.w(TAG, "makeViewAnimationOptions returned null, fallback to normal page push")
                                result.success(false)
                                return@setMethodCallHandler
                            }

                            val intent = Intent(this@MainActivity, SharedViewDetailActivity::class.java).apply {
                                putExtra(SharedViewDetailActivity.EXTRA_KIND, kind)
                                putExtra(SharedViewDetailActivity.EXTRA_PAYLOAD, payload)
                                putExtra(SharedViewDetailActivity.EXTRA_LEFT, bounds.left)
                                putExtra(SharedViewDetailActivity.EXTRA_TOP, bounds.top)
                                putExtra(SharedViewDetailActivity.EXTRA_RIGHT, bounds.right)
                                putExtra(SharedViewDetailActivity.EXTRA_BOTTOM, bounds.bottom)
                                putExtra(SharedViewDetailActivity.EXTRA_RADIUS, radius.coerceAtLeast(0f))
                            }
                            startActivity(intent, options.toBundle())
                            Log.i(TAG, "startActivity(SharedViewDetailActivity) with shared options OK")
                            result.success(true)
                        } catch (t: Throwable) {
                            Log.w(TAG, "start shared view transition failed", t)
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }
}