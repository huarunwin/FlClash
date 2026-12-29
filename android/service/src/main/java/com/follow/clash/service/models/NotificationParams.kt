package com.follow.clash.service.models

data class NotificationParams(
    val title: String = if (com.follow.clash.common.GlobalState.embedded) "华润赢" else "FlClash",
    val stopText: String = "STOP",
    val onlyStatisticsProxy: Boolean = false,
    val showStopAction: Boolean = true,
)
