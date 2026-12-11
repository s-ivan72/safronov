package ru.mojnavigator.moj_navigator

import android.app.Application
import android.content.Context

/**
 * Самая ранняя точка приложения. Здесь (до любых провайдеров и до Flutter) ставим ловушку падений
 * и забираем отчёт о прошлом запуске, чтобы LauncherActivity показала его нативным текстом.
 */
class DiagApp : Application() {
    companion object {
        @Volatile var pendingReport: String? = null
    }

    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        try {
            DiagFiles.install(this)
            pendingReport = DiagFiles.pendingReport(this)
            DiagFiles.log(this, "--- процесс запущен (Application.attachBaseContext)")
        } catch (_: Throwable) {}
    }
}
