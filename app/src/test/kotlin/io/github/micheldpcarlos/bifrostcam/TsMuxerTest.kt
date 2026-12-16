package io.github.micheldpcarlos.bifrostcam

import java.io.ByteArrayOutputStream
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class TsMuxerTest {
    @Test
    fun `every frame size survives the round trip`() {
        // Covers every way the last packet can be padded, plus a frame too big for the length field.
        for (size in (1..400) + 70_000) {
            val frame = ByteArray(size) { (it * 31).toByte() }
            val packets = mux { write(frame, 1_000_000, keyFrame = true) }
            val pes = packets.filter { pid(it) == TsMuxer.VIDEO_PID }.flatMap { payload(it).asList() }.toByteArray()

            val length = (pes[4].toInt() and 0xFF shl 8) or (pes[5].toInt() and 0xFF)
            assertEquals(if (size > 65_000) 0 else pes.size - 6, length)
            assertArrayEquals(frame, pes.copyOfRange(14 + 6, pes.size))
        }
    }

    @Test
    fun `continuity counters have no gaps`() {
        val packets = mux { repeat(40) { write(ByteArray(1_000), it * 33_333L, keyFrame = it % 10 == 0) } }
        for ((_, stream) in packets.groupBy(::pid)) {
            stream.forEachIndexed { i, packet -> assertEquals(i % 16, packet[3].toInt() and 0x0F) }
        }
    }

    private fun mux(block: TsMuxer.() -> Unit): List<ByteArray> {
        val out = ByteArrayOutputStream()
        TsMuxer(out).block()
        val bytes = out.toByteArray()
        assertEquals(0, bytes.size % TsMuxer.PACKET)
        return bytes.asList().chunked(TsMuxer.PACKET) { it.toByteArray() }
            .onEach { assertEquals(0x47.toByte(), it[0]) }
    }

    private fun pid(packet: ByteArray) = (packet[1].toInt() and 0x1F shl 8) or (packet[2].toInt() and 0xFF)

    private fun payload(packet: ByteArray): ByteArray {
        val hasAdaptation = packet[3].toInt() and 0x20 != 0
        val start = if (hasAdaptation) 5 + (packet[4].toInt() and 0xFF) else 4
        return packet.copyOfRange(start, packet.size)
    }
}
