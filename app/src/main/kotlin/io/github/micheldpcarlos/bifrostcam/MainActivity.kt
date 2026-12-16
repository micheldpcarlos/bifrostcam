package io.github.micheldpcarlos.bifrostcam

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView

class MainActivity : Activity(), SurfaceHolder.Callback {
    private lateinit var config: StreamConfig
    private lateinit var root: FrameLayout
    private lateinit var status: TextView
    private var server: StreamServer? = null
    private val dim = Runnable { setBrightness(0.01f) }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        config = StreamConfig.from(intent)

        status = TextView(this).apply {
            textSize = 16f
            setTextColor(0xFFFFFFFF.toInt())
            setShadowLayer(6f, 0f, 0f, 0xFF000000.toInt())
            setPadding(32, 32, 32, 32)
        }
        root = FrameLayout(this).apply {
            addView(status)
            setOnClickListener { wake() }
        }
        setContentView(root)

        if (hasCamera()) showPreview()
        else requestPermissions(arrayOf(Manifest.permission.CAMERA), 0)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        if (hasCamera()) showPreview() else status.setText(R.string.needs_camera)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // Opening from the launcher brings the app back without changing the stream.
        if (intent.action == Intent.ACTION_MAIN) return
        setIntent(intent)
        recreate()
    }

    override fun onResume() {
        super.onResume()
        wake()
    }

    override fun onPause() {
        root.removeCallbacks(dim)
        super.onPause()
    }

    private fun hasCamera() =
        checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    private fun showPreview() {
        val height = resources.displayMetrics.run { minOf(widthPixels, heightPixels) }
        val preview = SurfaceView(this)
        preview.holder.setFixedSize(config.width, config.height)
        preview.holder.addCallback(this)
        val width = height * config.width / config.height
        root.addView(preview, 0, FrameLayout.LayoutParams(width, height, Gravity.CENTER))
    }

    override fun surfaceCreated(holder: SurfaceHolder) = Unit

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
        if (server != null || width != config.width || height != config.height) return
        server = StreamServer(
            openStream = { CameraStream(this, config, holder.surface) },
            onStatus = { runOnUiThread { show(it) } },
        ).also { it.start() }
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        server?.stop()
        server = null
    }

    private fun show(update: StreamServer.Status) {
        status.text = when (update) {
            StreamServer.Status.Waiting -> getString(R.string.waiting)
            StreamServer.Status.Streaming -> getString(R.string.streaming, config.width, config.height, config.fps)
            is StreamServer.Status.Failed -> update.message
        }
    }

    /** Full brightness for a few seconds, then nearly off to keep the phone cool. */
    private fun wake() {
        setBrightness(WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE)
        root.removeCallbacks(dim)
        root.postDelayed(dim, 10_000)
    }

    private fun setBrightness(value: Float) {
        window.attributes = window.attributes.apply { screenBrightness = value }
    }
}
