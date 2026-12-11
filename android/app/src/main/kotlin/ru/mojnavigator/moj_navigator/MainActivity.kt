package ru.mojnavigator.moj_navigator

import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private var frameShown = false
    private var pending: String? = null
    private val watchdog = Runnable {
        if (!frameShown) {
            showReport(
                "Flutter не показал первый кадр за 10 секунд (белый экран).\n" +
                    "Последний этап: ${DiagFiles.lastStage(applicationContext)}\n" +
                    "Устройство: ${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT}), ABI ${Build.SUPPORTED_ABIS.joinToString()}\n" +
                    "Папка диагностики: ${DiagFiles.externalPath(applicationContext)}\n\n" +
                    (pending ?: ""),
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        try {
            DiagFiles.install(applicationContext)
            pending = DiagFiles.pendingReport(applicationContext)
            DiagFiles.markLaunchStarted(applicationContext)
            DiagFiles.setStage(applicationContext, "нативный запуск (onCreate)")
        } catch (_: Throwable) {}
        super.onCreate(savedInstanceState)
        handler.postDelayed(watchdog, 10_000)
    }

    override fun onResume() {
        super.onResume()
        val p = pending
        if (p != null) {
            pending = null
            showReport("Прошлый запуск закончился проблемой.\nПапка диагностики: ${DiagFiles.externalPath(applicationContext)}\n\n$p")
        }
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        frameShown = true
        handler.removeCallbacks(watchdog)
        DiagFiles.markLaunchOk(applicationContext)
    }

    override fun onDestroy() {
        handler.removeCallbacks(watchdog)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        try {
            flutterEngine.plugins.add(ValhallaPlugin())
        } catch (t: Throwable) {
            pending = (pending ?: "") + "Ошибка подключения ValhallaPlugin: $t\n"
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.mojnavigator/diag")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "stage" -> {
                        DiagFiles.setStage(applicationContext, call.arguments?.toString() ?: "")
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun showReport(text: String) {
        if (isFinishing) return
        try {
            val tv = TextView(this).apply {
                this.text = text
                setTextIsSelectable(true)
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                setPadding(32, 16, 32, 16)
            }
            val sv = ScrollView(this).apply { addView(tv) }
            AlertDialog.Builder(this)
                .setTitle("Мой Навигатор: диагностика")
                .setView(sv)
                .setPositiveButton("Копировать") { _, _ ->
                    val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    cm.setPrimaryClip(ClipData.newPlainText("diag", text))
                    Toast.makeText(this, "Скопировано", Toast.LENGTH_SHORT).show()
                }
                .setNegativeButton("Закрыть", null)
                .show()
        } catch (_: Throwable) {}
    }
}
