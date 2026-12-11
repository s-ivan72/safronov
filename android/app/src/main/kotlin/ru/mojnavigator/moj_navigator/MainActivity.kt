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
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache

/**
 * Экран Flutter. Движок обычно уже создан и запущен в LauncherActivity (кэш "main").
 * Таймер 10 с ставится ДО super.onCreate: если Flutter не нарисует кадр, покажем диалог.
 */
class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private var frameShown = false
    private val watchdog = Runnable {
        if (!frameShown) {
            DiagFiles.log(applicationContext, "MainActivity: нет первого кадра за 10 с")
            showReport(
                "Flutter не показал первый кадр за 10 секунд.\n" +
                    "Последний этап: ${DiagFiles.lastStage(applicationContext)}\n" +
                    "Режим отрисовки: ${if (useTexture()) "TextureView" else "SurfaceView"}\n" +
                    "Устройство: ${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT}), ABI ${Build.SUPPORTED_ABIS.joinToString()}\n\n" +
                    "Попробуйте: закрыть приложение, открыть снова и нажать «Запустить (TextureView)».\n\n" +
                    "Журнал этапов:\n${DiagFiles.logTail(applicationContext)}",
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        handler.postDelayed(watchdog, 10_000)
        DiagFiles.log(applicationContext, "MainActivity.onCreate (до super)")
        super.onCreate(savedInstanceState)
        DiagFiles.log(applicationContext, "MainActivity.onCreate (после super)")
    }

    override fun getCachedEngineId(): String? =
        if (FlutterEngineCache.getInstance().contains(LauncherActivity.ENGINE_ID)) LauncherActivity.ENGINE_ID
        else super.getCachedEngineId()

    override fun getRenderMode(): RenderMode =
        if (useTexture()) RenderMode.texture else super.getRenderMode()

    private fun useTexture() = DiagFiles.flag(applicationContext, "render_texture.flag")

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        frameShown = true
        handler.removeCallbacks(watchdog)
        DiagFiles.log(applicationContext, "MainActivity: первый кадр Flutter показан")
        DiagFiles.markLaunchOk(applicationContext)
    }

    override fun onDestroy() {
        handler.removeCallbacks(watchdog)
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Запасной путь (движок без кэша): подключаем плагин, если его ещё нет.
        try {
            if (!flutterEngine.plugins.has(ValhallaPlugin::class.java)) {
                flutterEngine.plugins.add(ValhallaPlugin())
            }
            if (!flutterEngine.plugins.has(PacksPlugin::class.java)) {
                flutterEngine.plugins.add(PacksPlugin())
            }
        } catch (t: Throwable) {
            DiagFiles.log(applicationContext, "ValhallaPlugin: $t")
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
