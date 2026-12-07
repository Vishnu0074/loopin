package com.example.loopin

import android.accessibilityservice.AccessibilityService
import android.os.Build
import android.view.accessibility.AccessibilityEvent
import java.lang.ref.WeakReference

class LoopinLockAccessibilityService : AccessibilityService() {
    override fun onServiceConnected() {
        super.onServiceConnected()
        activeService = WeakReference(this)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Not used; service only performs GLOBAL_ACTION_LOCK_SCREEN on request.
    }

    override fun onInterrupt() {}

    override fun onDestroy() {
        if (activeService?.get() === this) {
            activeService = null
        }
        super.onDestroy()
    }

    companion object {
        private var activeService: WeakReference<LoopinLockAccessibilityService>? = null

        fun isEnabled(): Boolean = activeService?.get() != null

        fun lockScreen(): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
            val service = activeService?.get() ?: return false
            return service.performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
        }
    }
}
