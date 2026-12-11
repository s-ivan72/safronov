package ru.mojnavigator.moj_navigator

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

/**
 * Диагностика падений: файлы crash.txt, last_stage.txt, launch_started.flag.
 * Пишем в filesDir (всегда доступен) и в getExternalFilesDir (его проще найти).
 * Каждый вызов обёрнут в try/catch: диагностика сама не должна ронять приложение.
 */
object DiagFiles {
    private var installed = false

    private fun dirs(ctx: Context): List<File> {
        val list = mutableListOf<File>()
        try { list.add(ctx.filesDir) } catch (_: Throwable) {}
        try { ctx.getExternalFilesDir(null)?.let { list.add(it) } } catch (_: Throwable) {}
        return list
    }

    fun externalPath(ctx: Context): String =
        try { ctx.getExternalFilesDir(null)?.absolutePath ?: ctx.filesDir.absolutePath } catch (_: Throwable) { "?" }

    private fun write(ctx: Context, name: String, text: String, append: Boolean = false) {
        for (d in dirs(ctx)) {
            try {
                val f = File(d, name)
                if (append) f.appendText(text) else f.writeText(text)
            } catch (_: Throwable) {}
        }
    }

    private fun read(ctx: Context, name: String): String? {
        for (d in dirs(ctx)) {
            try {
                val f = File(d, name)
                if (f.exists()) return f.readText()
            } catch (_: Throwable) {}
        }
        return null
    }

    private fun delete(ctx: Context, name: String) {
        for (d in dirs(ctx)) {
            try { File(d, name).delete() } catch (_: Throwable) {}
        }
    }

    /** Ловит любое необработанное исключение в любом Java/Kotlin-потоке и пишет стек в crash.txt. */
    fun install(ctx: Context) {
        if (installed) return
        installed = true
        val app = ctx.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                val sw = StringWriter()
                error.printStackTrace(PrintWriter(sw))
                write(
                    app, "crash.txt",
                    "Время: ${java.util.Date()}\nПоток: ${thread.name}\n" +
                        "Устройство: ${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT}), ABI ${Build.SUPPORTED_ABIS.joinToString()}\n" +
                        "Последний этап: ${lastStage(app)}\n\n$sw\n",
                    append = true,
                )
            } catch (_: Throwable) {}
            previous?.uncaughtException(thread, error)
        }
    }

    fun setStage(ctx: Context, stage: String) {
        write(ctx, "last_stage.txt", stage)
        log(ctx, "этап: $stage")
    }

    /** Журнал нативных этапов (native_log.txt), обрезается при каждом новом процессе до ~64 КБ. */
    fun log(ctx: Context, line: String) {
        val t = java.text.SimpleDateFormat("HH:mm:ss.SSS", java.util.Locale.US).format(java.util.Date())
        write(ctx, "native_log.txt", "$t $line\n", append = true)
    }

    fun logTail(ctx: Context, maxChars: Int = 3000): String {
        val s = read(ctx, "native_log.txt") ?: return "(журнал пуст)"
        return if (s.length > maxChars) "…" + s.takeLast(maxChars) else s
    }

    fun flag(ctx: Context, name: String): Boolean = read(ctx, name) != null
    fun setFlag(ctx: Context, name: String, on: Boolean) = if (on) write(ctx, name, "1") else delete(ctx, name)
    fun lastStage(ctx: Context): String = read(ctx, "last_stage.txt") ?: "(нет)"

    fun markLaunchStarted(ctx: Context) = write(ctx, "launch_started.flag", System.currentTimeMillis().toString())
    fun markLaunchOk(ctx: Context) = delete(ctx, "launch_started.flag")

    /**
     * Собирает отчёт о прошлом запуске. Вызывать до markLaunchStarted.
     * Возвращает null, если проблем не было.
     */
    fun pendingReport(ctx: Context): String? {
        val sb = StringBuilder()
        val crash = read(ctx, "crash.txt")
        if (crash != null) {
            sb.append("== Java/Kotlin-падение (crash.txt) ==\n").append(crash).append('\n')
            // Оставляем копию, чтобы файл можно было достать позже, но не показываем повторно.
            write(ctx, "crash_prev.txt", crash)
            delete(ctx, "crash.txt")
        }
        if (read(ctx, "launch_started.flag") != null) {
            sb.append("== Прошлый запуск не дошёл до первого кадра ==\n")
                .append("Последний этап: ").append(lastStage(ctx)).append('\n')
                .append("Журнал этапов:\n").append(logTail(ctx)).append('\n')
                .append("(Если вы просто закрыли приложение сразу при запуске, это сообщение ложное.)\n\n")
        }
        if (sb.isNotEmpty() && Build.VERSION.SDK_INT >= 30) {
            try {
                val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                val infos = am.getHistoricalProcessExitReasons(ctx.packageName, 0, 3)
                if (infos.isNotEmpty()) {
                    sb.append("== Как система завершала процесс (последние) ==\n")
                    for (i in infos) {
                        sb.append("причина=${i.reason} статус=${i.status} описание=${i.description}\n")
                    }
                    sb.append("(причины: 4=Java-падение, 5=нативное падение, 6=ANR, 3=нет памяти, 10=пользователь)\n\n")
                }
            } catch (_: Throwable) {}
        }
        try {
            val old = read(ctx, "native_log.txt")
            if (old != null && old.length > 65536) write(ctx, "native_log.txt", old.takeLast(16384))
        } catch (_: Throwable) {}
        return if (sb.isEmpty()) null else sb.toString()
    }
}
