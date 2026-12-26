package com.appdam.flawless

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.graphics.Path
import android.view.accessibility.AccessibilityEvent

/** Touches the screen for the computer, only while the screen is shared. */
class ControlService : AccessibilityService() {
    companion object {
        private var running: ControlService? = null

        fun input(action: String, points: List<Double>, ms: Int) {
            val service = running ?: return
            // No sharing, no control.
            val screen = ScreenService.screen() ?: return
            when (action) {
                "back" -> service.performGlobalAction(GLOBAL_ACTION_BACK)
                "home" -> service.performGlobalAction(GLOBAL_ACTION_HOME)
                "recents" -> service.performGlobalAction(GLOBAL_ACTION_RECENTS)
                "gesture" -> service.gesture(screen, points, ms)
            }
        }
    }

    override fun onServiceConnected() {
        running = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {}

    override fun onInterrupt() {}

    override fun onDestroy() {
        running = null
        super.onDestroy()
    }

    /** [points] are x, y pairs from 0 to 1 inside the video picture. */
    private fun gesture(screen: SharedScreen, points: List<Double>, ms: Int) {
        if (points.size < 2) return
        // The picture is centred in the video, with bars if the shapes differ.
        val scale = minOf(
            screen.videoWidth.toDouble() / screen.width,
            screen.videoHeight.toDouble() / screen.height,
        )
        val left = (screen.videoWidth - screen.width * scale) / 2
        val top = (screen.videoHeight - screen.height * scale) / 2
        fun x(value: Double) = ((value * screen.videoWidth - left) / scale)
            .coerceIn(0.0, screen.width - 1.0).toFloat()
        fun y(value: Double) = ((value * screen.videoHeight - top) / scale)
            .coerceIn(0.0, screen.height - 1.0).toFloat()

        val path = Path()
        path.moveTo(x(points[0]), y(points[1]))
        for (i in 2 until points.size - 1 step 2) path.lineTo(x(points[i]), y(points[i + 1]))
        val duration = ms.coerceIn(1, 10_000).toLong()
        val stroke = GestureDescription.StrokeDescription(path, 0, duration)
        dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
    }
}
