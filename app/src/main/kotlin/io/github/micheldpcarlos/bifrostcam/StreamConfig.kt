package io.github.micheldpcarlos.bifrostcam

import android.content.Intent

data class StreamConfig(
    val front: Boolean,
    val width: Int,
    val height: Int,
    /** The most to ask of the camera, which may manage less. */
    val fps: Int,
    val bitrate: Int,
    val ev: Float,
    /** Fixed focus distance in dioptres (1 / metres), or null for autofocus. */
    val focus: Float?,
) {
    companion object {
        fun from(intent: Intent) = StreamConfig(
            front = intent.getStringExtra("camera") == "front",
            width = intent.getIntExtra("width", 1920),
            height = intent.getIntExtra("height", 1080),
            fps = intent.getIntExtra("fps", 60),
            bitrate = intent.getIntExtra("bitrate", 12_000_000),
            ev = intent.getFloatExtra("ev", 0f),
            focus = if (intent.hasExtra("focus")) intent.getFloatExtra("focus", 0f) else null,
        )
    }
}
