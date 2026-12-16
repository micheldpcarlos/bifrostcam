package io.github.micheldpcarlos.bifrostcam

import android.annotation.SuppressLint
import android.content.Context
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.util.Range
import android.view.Surface
import java.io.Closeable
import java.io.OutputStream
import java.util.concurrent.CompletableFuture
import java.util.concurrent.TimeUnit
import kotlin.math.roundToInt

/**
 * The camera feeding a hardware H.264 encoder, from construction until [close].
 * Frames only go to [preview] too while [showPreview] asks for them.
 */
class CameraStream(context: Context, private val config: StreamConfig, private val preview: Surface) : Closeable {
    private val manager = context.getSystemService(CameraManager::class.java)
    private val thread = HandlerThread("camera").apply { start() }
    private val handler = Handler(thread.looper)
    private val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
    private lateinit var rate: Range<Int>
    val fps get() = rate.upper
    private var input: Surface? = null
    private var camera: CameraDevice? = null
    private lateinit var session: CameraCaptureSession
    private lateinit var streamOnly: CaptureRequest
    private lateinit var withPreview: CaptureRequest

    @Volatile
    private var failure: String? = null

    init {
        try {
            start()
        } catch (e: Exception) {
            close()
            throw e
        }
    }

    private fun start() {
        val facing = if (config.front) CameraMetadata.LENS_FACING_FRONT else CameraMetadata.LENS_FACING_BACK
        val id = manager.cameraIdList.firstOrNull {
            manager.getCameraCharacteristics(it)[CameraCharacteristics.LENS_FACING] == facing
        } ?: error("This phone has no such camera")
        val traits = manager.getCameraCharacteristics(id)

        val modes = traits[CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP]!!
        val sizes = modes.getOutputSizes(MediaCodec::class.java)
        val size = sizes.firstOrNull { it.width == config.width && it.height == config.height }
            ?: error("Unsupported size. Try one of: " + sizes.joinToString())
        rate = rate(traits, modes.getOutputMinFrameDuration(MediaCodec::class.java, size))

        encoder.configure(videoFormat(), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val target = encoder.createInputSurface().also { input = it }
        encoder.start()

        val device = open(id)
        session = createSession(device, listOf(target, preview))
        streamOnly = request(device, traits, listOf(target))
        withPreview = request(device, traits, listOf(target, preview))
        session.setRepeatingRequest(streamOnly, null, handler)
    }

    /** Switches between requests of the same session, so the stream carries on. */
    fun showPreview(show: Boolean) {
        try {
            session.setRepeatingRequest(if (show) withPreview else streamOnly, null, handler)
        } catch (e: IllegalStateException) {
            Log.d("BifrostCam", "The camera was already closed")
        } catch (e: CameraAccessException) {
            Log.w("BifrostCam", "Couldn't switch the preview", e)
        }
    }

    /**
     * The fastest rate up to the requested one that the camera manages at this size. Of the ranges
     * ending there it takes the narrowest, so dim light can't drop the frame rate.
     */
    private fun rate(traits: CameraCharacteristics, minFrameNanos: Long): Range<Int> {
        val rates: Array<Range<Int>> = traits[CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES]!!
        // Rounded, because 30 fps is often listed as 33333333 ns or slightly more.
        val limit = if (minFrameNanos > 0) (1e9 / minFrameNanos).roundToInt() else Int.MAX_VALUE
        return rates.filter { it.upper <= minOf(config.fps, limit) }
            .maxWithOrNull(compareBy({ it.upper }, { it.lower }))
            ?: error("Unsupported frame rate. Try one of: " + rates.map { it.upper }.distinct().joinToString())
    }

    private fun videoFormat() =
        MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, config.width, config.height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, config.bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            setInteger(MediaFormat.KEY_PRIORITY, 0)
            setInteger(MediaFormat.KEY_LATENCY, 1)
            // Phones default to Baseline, which looks worse at the same bitrate.
            highProfile()?.let {
                setInteger(MediaFormat.KEY_PROFILE, it.profile)
                setInteger(MediaFormat.KEY_LEVEL, it.level)
            }
        }

    private fun highProfile() =
        encoder.codecInfo.getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC).profileLevels
            .filter { it.profile == MediaCodecInfo.CodecProfileLevel.AVCProfileHigh }
            .maxByOrNull { it.level }

    @SuppressLint("MissingPermission") // MainActivity only starts the server once it is granted.
    private fun open(id: String): CameraDevice {
        val opened = CompletableFuture<CameraDevice>()
        manager.openCamera(id, object : CameraDevice.StateCallback() {
            override fun onOpened(device: CameraDevice) {
                camera = device
                opened.complete(device)
            }

            override fun onDisconnected(device: CameraDevice) = fail("Another app took the camera")

            override fun onError(device: CameraDevice, code: Int) = fail("Camera error $code")

            private fun fail(message: String) {
                failure = message
                opened.completeExceptionally(IllegalStateException(message))
            }
        }, handler)
        return opened.get(5, TimeUnit.SECONDS)
    }

    @Suppress("DEPRECATION") // The replacement needs Android 9.
    private fun createSession(device: CameraDevice, targets: List<Surface>): CameraCaptureSession {
        val configured = CompletableFuture<CameraCaptureSession>()
        device.createCaptureSession(targets, object : CameraCaptureSession.StateCallback() {
            override fun onConfigured(session: CameraCaptureSession) {
                configured.complete(session)
            }

            override fun onConfigureFailed(session: CameraCaptureSession) {
                configured.completeExceptionally(IllegalStateException("The camera rejected this configuration"))
            }
        }, handler)
        return configured.get(5, TimeUnit.SECONDS)
    }

    private fun request(device: CameraDevice, traits: CameraCharacteristics, targets: List<Surface>) =
        device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
            targets.forEach(::addTarget)

            set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, rate)

            val step = traits[CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP]!!.toFloat()
            if (step > 0) {
                val limits = traits[CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE]!!
                set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, limits.clamp((config.ev / step).roundToInt()))
            }

            val focusModes = traits[CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES]!!
            if (config.focus != null) {
                val closest = traits[CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE] ?: 0f
                set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_OFF)
                set(CaptureRequest.LENS_FOCUS_DISTANCE, config.focus.coerceIn(0f, closest))
            } else if (CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_VIDEO in focusModes) {
                set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_VIDEO)
            }
        }.build()

    /** Writes video to [out] until [running] turns false or the reader goes away. */
    fun pump(out: OutputStream, running: () -> Boolean) {
        val muxer = TsMuxer(out)
        val info = MediaCodec.BufferInfo()
        var parameterSets = ByteArray(0)
        var firstPts = -1L
        var lastFrame = System.nanoTime()

        while (running()) {
            failure?.let { error(it) }
            val index = encoder.dequeueOutputBuffer(info, 100_000)
            if (index < 0) {
                check(System.nanoTime() - lastFrame < 5_000_000_000) { "The camera stopped sending frames" }
                continue
            }
            lastFrame = System.nanoTime()

            val data = ByteArray(info.size)
            encoder.getOutputBuffer(index)!!.apply { position(info.offset) }.get(data)
            encoder.releaseOutputBuffer(index, false)

            if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                parameterSets = data
                continue
            }
            if (firstPts < 0) firstPts = info.presentationTimeUs
            val keyFrame = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
            muxer.write(if (keyFrame) parameterSets + data else data, info.presentationTimeUs - firstPts, keyFrame)
        }
    }

    override fun close() {
        camera?.close()
        encoder.release()
        input?.release()
        thread.quitSafely()
    }
}
