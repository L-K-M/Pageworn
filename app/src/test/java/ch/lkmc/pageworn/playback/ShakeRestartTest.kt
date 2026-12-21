package ch.lkmc.pageworn.playback

import com.google.common.truth.Truth.assertThat
import org.junit.Test

/** When the accelerometer is watched for a shake, and what a shake then does. */
class ShakeRestartTest {
    private val motion = FakeMotion()
    private var waiting = false
    private var restarts = 0
    private val restart = ShakeRestart(motion, { waiting }, { restarts++ })

    @Test
    fun nothingIsWatchedUntilABookWaitsForAShake() {
        restart.update()

        assertThat(motion.listening).isFalse()
    }

    @Test
    fun aWaitingBookIsWatchedAndAShakeRestartsItOnce() {
        waiting = true
        restart.update()

        assertThat(motion.listening).isTrue()
        shake(from = 0)

        assertThat(restarts).isEqualTo(1)
    }

    @Test
    fun aShakeWithoutAWaitingBookRestartsNothing() {
        // The wait ended a moment ago and the sensor is still delivering.
        waiting = true
        restart.update()
        waiting = false

        shake(from = 0)

        assertThat(restarts).isEqualTo(0)
    }

    @Test
    fun thePhoneGoingQuietRestartsNothing() {
        waiting = true
        restart.update()

        for (at in 0L..3_000L step 60) motion.send(0f, 0f, 9.81f, at)

        assertThat(restarts).isEqualTo(0)
    }

    @Test
    fun anotherActionStopsTheWatch() {
        waiting = true
        restart.update()
        waiting = false
        restart.update()

        assertThat(motion.listening).isFalse()
        assertThat(motion.stops).isEqualTo(1)

        // Asking again while nothing waits neither starts nor stops a second time.
        restart.update()
        assertThat(motion.stops).isEqualTo(1)
    }

    @Test
    fun releasingStopsTheWatch() {
        waiting = true
        restart.update()

        restart.release()

        assertThat(motion.listening).isFalse()
    }

    /** Three jolts 200 ms apart, with the phone at rest between them. */
    private fun shake(from: Long) {
        motion.send(0f, 0f, 9.81f, from)
        for (jolt in 0 until 3) {
            val at = from + 200L * jolt + 60
            motion.send(25f, 0f, 9.81f, at)
            motion.send(0f, 0f, 9.81f, at + 60)
        }
    }

    private class FakeMotion : MotionSource {
        var listening = false
            private set
        var stops = 0
            private set
        private var onSample: ((Float, Float, Float, Long) -> Unit)? = null

        override fun listen(onSample: (x: Float, y: Float, z: Float, atMs: Long) -> Unit) {
            listening = true
            this.onSample = onSample
        }

        override fun stop() {
            listening = false
            stops++
            onSample = null
        }

        fun send(x: Float, y: Float, z: Float, atMs: Long) {
            onSample?.invoke(x, y, z, atMs)
        }
    }
}
