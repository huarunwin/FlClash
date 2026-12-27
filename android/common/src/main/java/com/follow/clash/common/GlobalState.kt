package com.follow.clash.common

import android.app.ActivityManager
import android.app.Application
import android.os.Build
import android.util.Log
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

object GlobalState : CoroutineScope by CoroutineScope(SupervisorJob() + Dispatchers.Default) {
    const val NOTIFICATION_CHANNEL = "FlClash"
    const val NOTIFICATION_ID = 1
    private const val ANY_PID = 0
    private const val EVERY_EXIT_RECORD = 0

    private const val EMBEDDED_NAMESPACE = "flclash_module"

    var embedded = false
        private set

    fun scopedDirectory(base: File): File =
        if (embedded) base.resolve(EMBEDDED_NAMESPACE).apply { mkdirs() } else base

    private val storagePrefix: String
        get() = if (embedded) "$EMBEDDED_NAMESPACE." else ""

    fun scopedName(name: String): String = storagePrefix + name

    val homeDirectory: File
        get() = scopedDirectory(application.filesDir)

    val preferencePrefix: String
        get() = "flutter.$storagePrefix"

    val packageName: String
        get() = application.packageName

    val receiveBroadcastPermission: String
        get() = "$packageName.permission.RECEIVE_BROADCASTS"

    val application: Application
        get() = checkNotNull(appInstance) { "GlobalState is not initialized" }

    @Volatile
    private var appInstance: Application? = null

    fun init(application: Application, embedded: Boolean = false) {
        this.embedded = embedded
        appInstance = application
    }

    fun log(text: String) {
        Log.d("FlClash", text)
    }

    fun lastExitInfo(): Map<String, Any?>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        val manager = application.getSystemService(ActivityManager::class.java) ?: return null
        val info = runCatching {
            manager.getHistoricalProcessExitReasons(
                application.packageName,
                ANY_PID,
                EVERY_EXIT_RECORD,
            )
        }.getOrNull()?.firstOrNull { it.processName == application.packageName } ?: return null
        return mapOf(
            "reason" to info.reason,
            "timestamp" to info.timestamp,
            "description" to info.description,
        )
    }
}
