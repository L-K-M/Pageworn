package ch.lkmc.pageworn.core.shake

import com.google.common.truth.Truth.assertThat
import org.junit.Test

/** What counts as a shake in an accelerometer's samples (a shake restarts a book a sleep timer stopped). */
class ShakeDetectorTest {
    private val detector = ShakeDetector()

    @Test
    fun aPhoneAtRestIsNoShake() {
        assertThat(feed(fromMs = 0, toMs = 1_000, jolts = 0)).isFalse()
    }

    @Test
    fun theFirstSampleOnlySetsTheBaseline() {
        // Nothing moved before it, so a large first reading is not a jolt.
        assertThat(detector.sample(30f, 0f, 9.81f, 0)).isFalse()
        assertThat(detector.sample(-30f, 0f, 9.81f, 200)).isFalse()
    }

    @Test
    fun carryingThePhoneIsNoShake() {
        // A hand moves the phone by a few m/s² between samples, far below a jolt.
        var shook = false
        for (at in 0L..2_000L step STEP_MS) {
            val carried = if ((at / STEP_MS) % 2 == 0L) 0f else 4f
            shook = detector.sample(carried, 0f, 9.81f, at) || shook
        }

        assertThat(shook).isFalse()
    }

    @Test
    fun threeJoltsWithinASecondAreAShake() {
        assertThat(feed(fromMs = 0, toMs = 1_000)).isTrue()
    }

    @Test
    fun twoJoltsAreNoShake() {
        assertThat(feed(fromMs = 0, toMs = 1_000, jolts = 2)).isFalse()
    }

    @Test
    fun threeJoltsSpreadOverTwoSecondsAreNoShake() {
        assertThat(feed(fromMs = 0, toMs = 2_000, gapMs = 700)).isFalse()
    }

    @Test
    fun oneShakeIsOneShake() {
        assertThat(feed(fromMs = 0, toMs = 1_000)).isTrue()
        // The hand keeps going, and the phone is put down.
        assertThat(feed(fromMs = 1_000, toMs = 1_900)).isFalse()

        // After the calm, the next shake is its own.
        assertThat(feed(fromMs = 4_000, toMs = 5_000)).isTrue()
    }

    @Test
    fun joltsCloserTogetherThanAHandCanShakeDoNotCount() {
        assertThat(detector.sample(0f, 0f, 9.81f, 0)).isFalse()
        assertThat(detector.sample(25f, 0f, 9.81f, 60)).isFalse()
        assertThat(detector.sample(0f, 0f, 9.81f, 90)).isFalse()
        // 60 ms after the first jolt, and then 120 ms after it: a knock, not a shake.
        assertThat(detector.sample(25f, 0f, 9.81f, 120)).isFalse()
        assertThat(detector.sample(0f, 0f, 9.81f, 150)).isFalse()
        assertThat(detector.sample(25f, 0f, 9.81f, 180)).isFalse()
        assertThat(detector.sample(0f, 0f, 9.81f, 210)).isFalse()
    }

    /**
     * Feeds samples every [STEP_MS] from [fromMs] to [toMs]: [jolts] of them jolts [gapMs] apart,
     * the rest at rest. Reports whether any of them completed a shake.
     */    private fun feed(fromMs: Long, toMs: Long, jolts: Int = 3, gapMs: Long = 200): Boolean {
        val joltAt = (0 until jolts).map { fromMs + it * gapMs }
        var shook = false
        var at = fromMs
        while (at <= toMs) {
            shook = detector.sample(if (at in joltAt) 25f else 0f, 0f, 9.81f, at) || shook
            at += STEP_MS
        }
        return shook
    }

    private companion object {
        const val STEP_MS = 50L
    }
}
