package io.github.micheldpcarlos.bifrostcam

import java.io.ByteArrayOutputStream
import java.io.OutputStream

/** Wraps H.264 access units (Annex B) in a single-programme MPEG transport stream. */
class TsMuxer(private val out: OutputStream) {
    private val counters = HashMap<Int, Int>()

    fun write(accessUnit: ByteArray, ptsUs: Long, keyFrame: Boolean) {
        val clock = ptsUs * 9 / 100
        val pes = pesHeader(clock, accessUnit.size + DELIMITER.size) + DELIMITER + accessUnit
        val buffer = ByteArrayOutputStream(pes.size + pes.size / 40 + 3 * PACKET)

        // Repeated at every key frame so a reader can join at any of them.
        if (keyFrame) {
            buffer.table(PAT_PID, PAT)
            buffer.table(PMT_PID, PMT)
        }
        var offset = buffer.packet(pes, 0, clock, keyFrame)
        while (offset < pes.size) offset = buffer.packet(pes, offset, null, false)

        out.write(buffer.toByteArray())
    }

    private fun pesHeader(pts: Long, payloadSize: Int): ByteArray {
        // A known length lets the reader decode the frame now instead of waiting for the next one.
        // Zero means "unbounded", for frames too big for the 16-bit field.
        val length = (payloadSize + 8).let { if (it > 0xFFFF) 0 else it }
        return bytes(
            0, 0, 1, 0xE0, length shr 8, length,
            0x84, 0x80, 5,
            0x21 or ((pts shr 29).toInt() and 0x0E),
            (pts shr 22).toInt(),
            (pts shr 14).toInt() or 1,
            (pts shr 7).toInt(),
            (pts shl 1).toInt() or 1,
        )
    }

    private fun ByteArrayOutputStream.packet(pes: ByteArray, offset: Int, pcr: Long?, keyFrame: Boolean): Int {
        val clockField = if (pcr == null) 0 else 8
        val size = minOf(PAYLOAD - clockField, pes.size - offset)
        val adaptation = PAYLOAD - size

        header(VIDEO_PID, start = offset == 0, adaptation = adaptation > 0)
        if (adaptation > 0) write(adaptation - 1)
        if (adaptation > 1) {
            write((if (pcr != null) 0x10 else 0) or (if (keyFrame) 0x40 else 0))
            if (pcr != null) {
                write((pcr shr 25).toInt())
                write((pcr shr 17).toInt())
                write((pcr shr 9).toInt())
                write((pcr shr 1).toInt())
                write(((pcr and 1).toInt() shl 7) or 0x7E)
                write(0)
            }
            repeat(adaptation - maxOf(clockField, 2)) { write(0xFF) }
        }
        write(pes, offset, size)
        return offset + size
    }

    private fun ByteArrayOutputStream.table(pid: Int, section: ByteArray) {
        header(pid, start = true, adaptation = false)
        write(0)
        write(section, 0, section.size)
        repeat(PAYLOAD - 1 - section.size) { write(0xFF) }
    }

    private fun ByteArrayOutputStream.header(pid: Int, start: Boolean, adaptation: Boolean) {
        val counter = counters[pid] ?: 0
        counters[pid] = (counter + 1) and 0x0F
        write(0x47)
        write((if (start) 0x40 else 0) or (pid shr 8))
        write(pid)
        write((if (adaptation) 0x30 else 0x10) or counter)
    }

    companion object {
        const val PACKET = 188
        private const val PAYLOAD = 184
        private const val PAT_PID = 0
        private const val PMT_PID = 0x1000
        const val VIDEO_PID = 0x100

        private val DELIMITER = bytes(0, 0, 0, 1, 9, 0xF0)
        private val PAT = withCrc(bytes(0x00, 0xB0, 13, 0, 1, 0xC1, 0, 0, 0, 1, 0xF0, 0x00))
        private val PMT = withCrc(
            bytes(0x02, 0xB0, 18, 0, 1, 0xC1, 0, 0, 0xE1, 0x00, 0xF0, 0, 0x1B, 0xE1, 0x00, 0xF0, 0),
        )

        private fun bytes(vararg values: Int) = ByteArray(values.size) { values[it].toByte() }

        private fun withCrc(section: ByteArray): ByteArray {
            var crc = -1
            for (byte in section) {
                crc = crc xor (byte.toInt() shl 24)
                repeat(8) { crc = if (crc < 0) (crc shl 1) xor 0x04C11DB7 else crc shl 1 }
            }
            return section + bytes(crc shr 24, crc shr 16, crc shr 8, crc)
        }
    }
}
