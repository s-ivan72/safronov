package ru.mojnavigator.moj_navigator

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Обычный (не Flutter) экран запуска: чёрный фон, белый текст «Запуск…».
 * Тяжёлую работу Flutter делаем здесь по этапам и пишем каждый этап на экран и в файл:
 *  1) загрузка libflutter.so (в фоне, с таймером);
 *  2) инициализация FlutterLoader (асинхронно, с таймером);
 *  3) создание движка и регистрация плагинов;
 *  4) запуск Dart-кода;
 *  5) переход в MainActivity (Flutter-экран).
 * Если этап завис, экран это покажет. Если процесс умер, при следующем запуске покажем отчёт.
 */
class LauncherActivity : Activity() {
    companion object {
        const val ENGINE_ID = "main"
        const val BUILD_LABEL = "0.1.2-diag2"
        const val STAGE_TIMEOUT_MS = 20_000L
    }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var status: TextView
    private lateinit var buttons: LinearLayout
    private val text = StringBuilder()
    private var currentStage = ""
    private var stageStarted = 0L
    private var stageToken = 0
    private var stopped = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        buildUi()
        line("Мой Навигатор $BUILD_LABEL")
        line("Запуск…")
        line(deviceInfo())
        val pending = DiagApp.pendingReport
        DiagApp.pendingReport = null
        if (pending != null) {
            line("")
            line("ПРОШЛЫЙ ЗАПУСК ЗАКОНЧИЛСЯ ПРОБЛЕМОЙ:")
            line(pending)
            showButtons()
        } else {
            startPipeline()
        }
    }

    override fun onDestroy() {
        stopped = true
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    // ---------- этапы ----------

    private fun startPipeline() {
        buttons.removeAllViews()
        buttons.visibility = android.view.View.GONE
        DiagFiles.markLaunchStarted(applicationContext)
        if (FlutterEngineCache.getInstance().contains(ENGINE_ID)) {
            line("Движок Flutter уже запущен, открываю экран")
            openFlutter()
            return
        }
        stage("1/5 загрузка libflutter.so")
        Thread {
            try {
                System.loadLibrary("flutter")
                main.post { if (!stopped) stage2() }
            } catch (t: Throwable) {
                main.post { fail("libflutter.so не загрузилась", t) }
            }
        }.start()
    }

    private fun stage2() {
        stage("2/5 инициализация FlutterLoader (libapp.so, ресурсы)")
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationCompleteAsync(applicationContext, null, main) {
                if (!stopped) stage3()
            }
        } catch (t: Throwable) {
            fail("FlutterLoader", t)
        }
    }

    private fun stage3() {
        stage("3/5 создание движка и регистрация плагинов")
        // Даём экрану перерисоваться, потом делаем работу на главном потоке.
        main.post {
            try {
                val engine = FlutterEngine(applicationContext)
                try {
                    engine.plugins.add(ValhallaPlugin())
                } catch (t: Throwable) {
                    line("ValhallaPlugin не подключился: $t")
                }
                try {
                    engine.plugins.add(PacksPlugin())
                } catch (t: Throwable) {
                    line("PacksPlugin не подключился: $t")
                }
                installDiagChannel(engine)
                FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
                stage4(engine)
            } catch (t: Throwable) {
                fail("создание FlutterEngine", t)
            }
        }
    }

    private fun stage4(engine: FlutterEngine) {
        stage("4/5 запуск Dart-кода")
        main.post {
            try {
                engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
                stage("5/5 открываю экран Flutter")
                openFlutter()
            } catch (t: Throwable) {
                fail("запуск Dart", t)
            }
        }
    }

    private fun openFlutter() {
        stageToken++ // таймер этапа больше не нужен
        DiagFiles.setStage(applicationContext, "MainActivity: открытие (ожидание первого кадра)")
        startActivity(Intent(this, MainActivity::class.java))
        finish()
        overridePendingTransition(0, 0)
    }

    private fun installDiagChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "ru.mojnavigator/diag")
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

    private fun stage(name: String) {
        currentStage = name
        stageStarted = SystemClock.elapsedRealtime()
        DiagFiles.setStage(applicationContext, "запуск: $name")
        line("… $name")
        val token = ++stageToken
        main.postDelayed({
            if (!stopped && token == stageToken) {
                line("")
                line("ЗАВИС ЭТАП: $currentStage (больше ${STAGE_TIMEOUT_MS / 1000} с)")
                line("Можно подождать: если этап закончится, приложение откроется само.")
                showButtons()
            }
        }, STAGE_TIMEOUT_MS)
    }

    private fun fail(what: String, t: Throwable) {
        stageToken++
        val trace = android.util.Log.getStackTraceString(t)
        DiagFiles.log(applicationContext, "ОШИБКА $what: $trace")
        line("")
        line("ОШИБКА на этапе «$currentStage»: $what")
        line(trace)
        showButtons()
    }

    // ---------- интерфейс ----------

    private fun deviceInfo(): String {
        val ai = applicationInfo
        val extract = (ai.flags and ApplicationInfo.FLAG_EXTRACT_NATIVE_LIBS) != 0
        val texture = DiagFiles.flag(applicationContext, "render_texture.flag")
        return "Устройство: ${Build.MANUFACTURER} ${Build.MODEL}\n" +
            "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})\n" +
            "ABI устройства: ${Build.SUPPORTED_ABIS.joinToString()}\n" +
            "Папка библиотек: ${ai.nativeLibraryDir}\n" +
            "extractNativeLibs: $extract\n" +
            "Режим отрисовки: ${if (texture) "TextureView" else "SurfaceView (обычный)"}\n" +
            "Папка диагностики: ${DiagFiles.externalPath(applicationContext)}"
    }

    private fun buildUi() {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(Color.BLACK)
            setPadding(32, 48, 32, 32)
        }
        buttons = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            visibility = android.view.View.GONE
        }
        status = TextView(this).apply {
            setTextColor(Color.WHITE)
            textSize = 13f
            typeface = Typeface.MONOSPACE
            setTextIsSelectable(true)
        }
        val scroll = ScrollView(this).apply { addView(status) }
        root.addView(buttons)
        root.addView(
            scroll,
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f),
        )
        setContentView(root)
    }

    private fun showButtons() {
        buttons.removeAllViews()
        buttons.visibility = android.view.View.VISIBLE
        fun add(label: String, action: () -> Unit) {
            buttons.addView(Button(this).apply { text = label; setOnClickListener { action() } })
        }
        add("Копировать текст") {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("diag", text.toString()))
            Toast.makeText(this, "Скопировано", Toast.LENGTH_SHORT).show()
        }
        add("Запустить (обычный режим)") {
            DiagFiles.setFlag(applicationContext, "render_texture.flag", false)
            line("\n=== повторный запуск, SurfaceView ===")
            startPipeline()
        }
        add("Запустить (TextureView, если экран пустой)") {
            DiagFiles.setFlag(applicationContext, "render_texture.flag", true)
            line("\n=== повторный запуск, TextureView ===")
            startPipeline()
        }
    }

    private fun line(s: String) {
        text.append(s).append('\n')
        if (::status.isInitialized) status.text = text
    }
}
