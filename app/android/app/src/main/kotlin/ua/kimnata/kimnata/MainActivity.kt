package ua.kimnata.kimnata

import android.content.Intent
import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Файл, який чекає, доки людина вибере місце.
    private var pendingBytes: ByteArray? = null
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Викликає android_system_controller.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kimnata/screen")
            .setMethodCallHandler { call, result ->
                if (call.method == "keepOn") {
                    if (call.arguments == true) {
                        window.addFlags(FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        // Викликає file_saver.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kimnata/files")
            .setMethodCallHandler { call, result ->
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                val mimeType = call.argument<String>("mimeType")
                if (call.method != "saveFile") {
                    result.notImplemented()
                } else if (name == null || bytes == null || mimeType !in SAVE_TYPES || pendingResult != null) {
                    result.error("save_failed", null, null)
                } else {
                    pendingBytes = bytes
                    pendingResult = result
                    // Системне вікно саме дає доступ до одного вибраного файлу,
                    // тому дозвіл на всю пам'ять телефона не потрібен.
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(mimeType)
                        .putExtra(Intent.EXTRA_TITLE, name)
                    startActivityForResult(intent, SAVE_REQUEST)
                }
            }
    }

    @Deprecated("Новий спосіб потребує іншого базового класу, ніж FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE_REQUEST) return
        val result = pendingResult
        val bytes = pendingBytes
        pendingResult = null
        pendingBytes = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null || bytes == null) {
            result?.success(false)
            return
        }
        try {
            contentResolver.openOutputStream(uri, "wt")!!.use { it.write(bytes) }
            result?.success(true)
        } catch (error: Exception) {
            result?.error("save_failed", error.message, null)
        }
    }

    private companion object {
        const val SAVE_REQUEST = 1
        // Застосунок зберігає лише таблиці CSV, малюнки дошки й шаблони.
        val SAVE_TYPES = setOf("text/csv", "image/png", "application/json")
    }
}
