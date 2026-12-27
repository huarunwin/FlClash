package com.follow.clash.common

import android.content.ComponentName

object Components {
    const val PACKAGE_NAME = "com.follow.clash"

    val mainActivity: ComponentName
        get() = if (GlobalState.embedded) {
            checkNotNull(GlobalState.application.packageManager.getLaunchIntentForPackage(GlobalState.packageName)?.component)
        } else {
            ComponentName(GlobalState.packageName, "${PACKAGE_NAME}.MainActivity")
        }

    val quickActionActivity =
        ComponentName(GlobalState.packageName, "${PACKAGE_NAME}.QuickActionActivity")

    val serviceBroadcastReceiver =
        ComponentName(GlobalState.packageName, "${PACKAGE_NAME}.ServiceBroadcastReceiver")

    val bootRestoreReceiver =
        ComponentName(GlobalState.packageName, "${PACKAGE_NAME}.BootRestoreReceiver")
}
