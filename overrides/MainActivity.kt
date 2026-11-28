package com.qinglan.beisong_app

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 青岚背书 Android 入口。
 *
 * 关键能力：接收微信 / QQ / 文件管理器通过 SEND、SEND_MULTIPLE、VIEW
 * 分享过来的文本或文件，把 content:// 复制成 cacheDir 下的真实文件，
 * 再通过 MethodChannel 交给 Flutter 导入页。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "qinglan/share"
    private var channel: MethodChannel? = null
    private val pendingFiles = mutableListOf<String>()
    private var pendingText: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent, true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialShared" -> result.success(
                    mapOf(
                        "files" to ArrayList(pendingFiles),
                        "text" to pendingText
                    )
                )
                "clearPending" -> {
                    pendingFiles.clear()
                    pendingText = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent, false)
    }

    @Suppress("DEPRECATION")
    private fun handleIntent(intent: Intent?, initial: Boolean) {
        if (intent == null) return
        when (intent.action) {
            Intent.ACTION_SEND -> {
                val type = intent.type ?: ""
                if (type.startsWith("text/")) {
                    val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                    if (!text.isNullOrBlank()) pendingText = text
                } else {
                    val uri = intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                    if (uri != null) {
                        copyUri(uri)?.let { path -> pendingFiles.add(path) }
                    }
                }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                val uris = intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM) as? ArrayList<Uri>
                if (uris != null) {
                    for (uri in uris) {
                        copyUri(uri)?.let { path -> pendingFiles.add(path) }
                    }
                }
            }
            Intent.ACTION_VIEW -> {
                val uri = intent.data
                if (uri != null) {
                    copyUri(uri)?.let { path -> pendingFiles.add(path) }
                }
            }
        }
        if (!initial && (pendingFiles.isNotEmpty() || pendingText != null)) {
            channel?.invokeMethod(
                "sharedFiles",
                mapOf(
                    "files" to ArrayList(pendingFiles),
                    "text" to pendingText
                )
            )
        }
    }

    private fun copyUri(uri: Uri): String? {
        return try {
            val rawName = queryDisplayName(uri) ?: "shared_${System.currentTimeMillis()}.bin"
            val safeName = rawName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            val target = File(cacheDir, "shared_${System.currentTimeMillis()}_$safeName")
            contentResolver.openInputStream(uri)?.use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            }
            if (target.exists() && target.length() > 0) target.absolutePath else null
        } catch (_: Exception) {
            null
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) cursor.getString(index) else null
                } else null
            }
        } catch (_: Exception) {
            null
        }
    }
}
