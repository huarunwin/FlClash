package com.follow.clash

import android.app.Application
import android.content.Context
import com.follow.clash.common.GlobalState

open class FlClashApplication : Application() {
    protected open val embedded = false

    override fun attachBaseContext(base: Context?) {
        super.attachBaseContext(base)
        GlobalState.init(this, embedded)
    }

    override fun onCreate() {
        super.onCreate()
        UsageCollector.launch()
    }
}
