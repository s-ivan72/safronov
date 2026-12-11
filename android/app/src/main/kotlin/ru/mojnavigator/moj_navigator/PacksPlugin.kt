package ru.mojnavigator.moj_navigator

import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import android.os.StatFs
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Копирование больших файлов из ресурсов APK (Flutter assets) в папку приложения потоком,
 * без загрузки целиком в память (подложки карты по 10-70 МБ; на 32-битных устройствах важно).
 *
 * Канал: ru.mojnavigator/packs
 *  - copyAsset(asset: String, dest: String) -> размер файла в байтах
 *    asset: ключ Flutter-ресурса, например "assets/packs/khakassia.pmtiles".
 *    Пишет во временный файл и переименовывает: недокопированный файл не останется под нужным именем.
 *  - freeBytes(path: String) -> свободно байт на разделе, где лежит path
 *  - sha256(path: String) -> sha256 файла (hex), считается потоком в фоне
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
        when (call.method) {
            "copyAsset" -> {}
            "freeBytes" -> {
                try {
                    val path = call.argument<String>("path") ?: binding.applicationContext.filesDir.path
                    var f = File(path)
                    while (!f.exists() && f.parentFile != null) f = f.parentFile!!
                    result.success(StatFs(f.path).availableBytes)
                } catch (t: Throwable) {
                    result.error("STATFS", t.toString(), null)
                }
                return
            }
            "sha256" -> {
                val path = call.argument<String>("path")
                if (path == null) { result.error("ARGS", "нужен path", null); return }
                worker.execute {
                    try {
                        val md = MessageDigest.getInstance("SHA-256")
                        val buf = ByteArray(256 * 1024)
                        File(path).inputStream().use { input ->
                            while (true) {
                                val n = input.read(buf)
                                if (n <= 0) break
                                md.update(buf, 0, n)
                            }
                        }
                        val hex = md.digest().joinToString("") { "%02x".format(it) }
                        main.post { result.success(hex) }
                    } catch (t: Throwable) {
                        main.post { result.error("SHA", t.toString(), null) }
                    }
                }
                return
            }
            else -> { result.notImplemented(); return }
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
