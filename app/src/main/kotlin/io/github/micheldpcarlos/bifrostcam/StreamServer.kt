package io.github.micheldpcarlos.bifrostcam

import android.net.LocalServerSocket
import android.net.LocalSocket
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.util.Log
import java.io.FileDescriptor
import java.io.IOException

/**
 * Serves one reader at a time on a local socket that only `adb forward` can reach.
 * The camera runs only while a reader is connected.
 */
class StreamServer(
    private val openStream: () -> CameraStream,
    private val onStatus: (Status) -> Unit,
) {
    sealed interface Status {
        data object Waiting : Status
        data object Streaming : Status
        data class Failed(val message: String) : Status
    }

    private val socket = LocalServerSocket("bifrostcam")
    private val thread = Thread(::serve, "server")

    @Volatile
    private var running = true

    @Volatile
    private var client: LocalSocket? = null

    fun start() = thread.start()

    fun stop() {
        running = false
        // close() alone doesn't wake a thread blocked in accept() or write().
        shutdown(socket.fileDescriptor)
        client?.let { shutdown(it.fileDescriptor) }
        thread.join(5_000)
        socket.close()
    }

    private fun serve() {
        onStatus(Status.Waiting)
        while (running) {
            val peer = try {
                socket.accept()
            } catch (e: IOException) {
                if (running) Log.e(TAG, "Stopped listening", e)
                return
            }
            client = peer
            peer.use { if (isAdb(it)) stream(it) }
            client = null
        }
    }

    private fun stream(peer: LocalSocket) {
        try {
            openStream().use {
                onStatus(Status.Streaming)
                it.pump(peer.outputStream) { running }
            }
            onStatus(Status.Waiting)
        } catch (e: IOException) {
            Log.i(TAG, "Reader disconnected")
            onStatus(Status.Waiting)
        } catch (e: Exception) {
            Log.e(TAG, "Stream failed", e)
            onStatus(Status.Failed(e.message ?: e.toString()))
        }
    }

    /** Any app on the phone can connect to a local socket, so turn away everything but adb. */
    private fun isAdb(peer: LocalSocket) =
        peer.peerCredentials.uid.let { it == SHELL_UID || it == ROOT_UID }

    private fun shutdown(fd: FileDescriptor?) {
        try {
            if (fd != null) Os.shutdown(fd, OsConstants.SHUT_RDWR)
        } catch (e: ErrnoException) {
            Log.d(TAG, "Socket was already closed")
        }
    }

    private companion object {
        const val TAG = "BifrostCam"
        const val ROOT_UID = 0
        const val SHELL_UID = 2000
    }
}
