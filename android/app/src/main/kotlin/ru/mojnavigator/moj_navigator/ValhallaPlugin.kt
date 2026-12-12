package ru.mojnavigator.moj_navigator

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.valhalla.valhalla.Valhalla
import com.valhalla.config.models.ValhallaConfig
import com.valhalla.valhalla.config.ValhallaConfigFactory
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Мост Flutter <-> Valhalla (io.github.rallista:valhalla-mobile).
 *
 * Канал: ru.mojnavigator/valhalla
 *  - init(tilesTar: String)   - запускает движок на tar-экстракте тайлов (пеший лимит 2000 км)
 *  - route(request: String)   - JSON запроса Valhalla /route, возвращает JSON ответа (строка)
 *  - close()                  - освобождает движок
 *
 * Нативная библиотека Valhalla грузится лениво: только при первом "init" (построение маршрута)
 * или по явному "selfTest". При регистрации плагина ничего тяжёлого не делается.
 *
 * Движок строится долго, поэтому один экземпляр на всё время работы; вызовы идут в фоновом потоке.
 * Код написан по исходникам valhalla-mobile 0.6.6 (Valhalla(context, config), routeRaw(json), close()).
 */
class ValhallaPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        /** Лимит пешего маршрута, м (по прямой между точками). Было 250 км (значение Valhalla по умолчанию). */
        const val PEDESTRIAN_MAX_DISTANCE_M = 2_000_000
    }

    private lateinit var channel: MethodChannel
    private lateinit var appContext: Context
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var valhalla: Valhalla? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "ru.mojnavigator/valhalla")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        worker.execute { closeEngine() }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            try {
                when (call.method) {
                    "init" -> {
                        val tar = call.argument<String>("tilesTar")
                            ?: throw IllegalArgumentException("tilesTar is required")
                        closeEngine()
                        if (!java.io.File(tar).canRead()) throw java.io.FileNotFoundException("нет файла тайлов: $tar")
                        valhalla = Valhalla(appContext, configFor(tar))
                        reply { result.success(null) }
                    }
                    "route" -> {
                        val request = call.argument<String>("request")
                            ?: throw IllegalArgumentException("request is required")
                        val engine = valhalla ?: throw IllegalStateException("Valhalla is not initialised")
                        val json = engine.routeRaw(request)
                        reply { result.success(json) }
                    }
                    "ping" -> {
                        // Проверка, что плагин подключён. Библиотеку Valhalla НЕ грузит.
                        reply { result.success("ok") }
                    }
                    "selfTest" -> {
                        // Только проверка: нативная библиотека Valhalla загружается без падения.
                        System.loadLibrary("valhalla-wrapper")
                        reply { result.success(null) }
                    }
                    "close" -> {
                        closeEngine()
                        reply { result.success(null) }
                    }
                    else -> reply { result.notImplemented() }
                }
            } catch (e: Throwable) {
                // Throwable, а не Exception: UnsatisfiedLinkError и OutOfMemoryError иначе роняют приложение.
                val trace = android.util.Log.getStackTraceString(e)
                reply { result.error("VALHALLA_ERROR", "${e.javaClass.name}: ${e.message}", trace) }
            }
        }
    }

    /**
     * Конфиг по умолчанию valhalla-mobile 0.6.6, указанный на tar, с поднятым лимитом пешего маршрута:
     * по умолчанию service_limits.pedestrian.max_distance = 250 км (проверяется по прямой между точками),
     * из-за этого дальние пешие маршруты не строились вовсе.
     */
    private fun configFor(tar: String): ValhallaConfig {
        val base = ValhallaConfigFactory.usingTileExtract(tar)
        val limits = base.serviceLimits ?: return base
        val ped = limits.pedestrian ?: return base
        return base.copy(serviceLimits = limits.copy(pedestrian = ped.copy(maxDistance = PEDESTRIAN_MAX_DISTANCE_M)))
    }

    private fun closeEngine() {
        valhalla?.close()
        valhalla = null
    }

    private fun reply(block: () -> Unit) = main.post(block)
}
