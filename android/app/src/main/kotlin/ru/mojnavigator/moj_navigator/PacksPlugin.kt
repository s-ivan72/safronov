package ru.mojnavigator.moj_navigator

import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Копирование больших файлов из ресурсов APK (Flutter assets) в папку приложения потоком,
 * без загрузки целиком в память (подложки карты по 10-70 МБ; на 32-битных устройствах важно).
 *
 * Канал: ru.mojnavigator/packs
 *  - copyAsset(asset: String, dest: String) -> размер файла в байтах
 *    asset: ключ Flutter-ресурса, например "assets/packs/khakassia.pmtiles".
 *    Пишет во временный файл и переименовывает: недокопированный файл не останется под нужным именем.
 */
class PacksPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var binding: FlutterPlugin.FlutterPluginBinding
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        binding = b
        channel = MethodChannel(b.binaryMessenger, "ru.mojnavigator/packs")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "copyAsset") {
            result.notImplemented()
            return
        }
        val asset = call.argument<String>("asset")
        val dest = call.argument<String>("dest")
        if (asset == null || dest == null) {
            result.error("ARGS", "нужны asset и dest", null)
            return
        }
        worker.execute {
            try {
                val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
                val out = File(dest)
                out.parentFile?.mkdirs()
                val tmp = File("$dest.part")
                binding.applicationContext.assets.open(key).use { input ->
                    tmp.outputStream().use { o -> input.copyTo(o, 256 * 1024) }
                }
                if (out.exists()) out.delete()
                if (!tmp.renameTo(out)) throw IllegalStateException("не удалось переименовать $tmp")
                val size = out.length()
                main.post { result.success(size) }
            } catch (t: Throwable) {
                DiagFiles.log(binding.applicationContext, "PacksPlugin.copyAsset($asset): $t")
                main.post { result.error("COPY", t.toString(), null) }
            }
        }
    }
}
