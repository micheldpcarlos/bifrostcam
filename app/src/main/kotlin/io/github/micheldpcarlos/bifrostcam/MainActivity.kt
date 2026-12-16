package io.github.micheldpcarlos.bifrostcam

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.TextView

class MainActivity : Activity(), SurfaceHolder.Callback {
    private lateinit var config: StreamConfig
    private lateinit var root: FrameLayout
    private lateinit var status: TextView
    private var server: StreamServer? = null
    private var awake = false
    private var streaming = false
    private val sleep = Runnable {
        awake = false
        update()
    }

    @Volatile
    private var stream: CameraStream? = null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        config = StreamConfig.from(intent)

        status = TextView(this).apply {
            textSize = 16f
            gravity = Gravity.CENTER
            setTextColor(0xFF9E9E9E.toInt())
            setBackgroundColor(0xFF000000.toInt())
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
        root.removeCallbacks(sleep)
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
            openStream = { CameraStream(this, config, holder.surface).also { stream = it } },
            onStatus = { runOnUiThread { show(it) } },
        ).also { it.start() }
    }

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        server?.stop()
        server = null
    }

    private fun show(now: StreamServer.Status) {
        val fps = stream?.fps
        streaming = now == StreamServer.Status.Streaming
        if (!streaming) stream = null
        update()
        status.text = when (now) {
            StreamServer.Status.Waiting -> getString(R.string.waiting)
            StreamServer.Status.Streaming -> getString(R.string.streaming, config.width, config.height, fps ?: config.fps)
            is StreamServer.Status.Failed -> now.message
        }
    }

    /** Shows the preview for a few seconds, then a dim black screen to keep the phone cool. */
    private fun wake() {
        awake = true
        update()
        root.removeCallbacks(sleep)
        root.postDelayed(sleep, 10_000)
    }

    private fun update() {
        val preview = awake && streaming
        // The status covers the preview. Hiding the preview itself would destroy its surface.
        status.visibility = if (preview) View.INVISIBLE else View.VISIBLE
        stream?.showPreview(preview)
        window.attributes = window.attributes.apply {
            screenBrightness = if (awake) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else 0.05f
        }
    }
}
