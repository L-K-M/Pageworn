package ch.lkmc.pageworn.core.shake

import kotlin.math.abs

/**
 * Recognises a shake in the samples of an accelerometer. A shake is [joltsNeeded] or more jolts
 * within [windowMs], each at least [minGapMs] after the one before: carrying the phone or setting
 * it down does not make three in a second, and a hand that shakes it does. Nothing counts for
 * [calmMs] after a shake, so one shake is one shake.
 *
 * A jolt is the summed change of the three axes between two samples, which is larger the faster the
 * phone moves and does not depend on how it is held.
 */
class ShakeDetector(
    private val threshold: Float = JOLT,
    private val joltsNeeded: Int = 3,
    private val windowMs: Long = WINDOW_MS,
    private val minGapMs: Long = MIN_GAP_MS,
    private val calmMs: Long = CALM_MS,
) {
    private var lastX = 0f
    private var lastY = 0f
    private var lastZ = 0f
    private var primed = false
    private var lastJoltMs: Long? = null
    private var calmUntilMs: Long? = null
    private val joltTimes = ArrayDeque<Long>()

    /** Start with a fresh baseline and keep the quiet period after a completed shake. */
    fun startSampling() {
        primed = false
        lastJoltMs = null
        joltTimes.clear()
    }

    /**
     * Feeds one acceleration in m/s², taken at [atMs] on a monotonic clock. True when this sample
     * completes a shake.
     */
    fun sample(x: Float, y: Float, z: Float, atMs: Long): Boolean {
        val moved = primed && abs(x - lastX) + abs(y - lastY) + abs(z - lastZ) >= threshold
        lastX = x
        lastY = y
        lastZ = z
        primed = true
        val lastJolt = lastJoltMs
        if (!moved || atMs < (calmUntilMs ?: Long.MIN_VALUE) || (lastJolt != null && atMs - lastJolt < minGapMs)) return false
        lastJoltMs = atMs
        joltTimes.addLast(atMs)
        while (atMs - joltTimes.first() > windowMs) joltTimes.removeFirst()
        if (joltTimes.size < joltsNeeded) return false
        joltTimes.clear()
        calmUntilMs = atMs + calmMs
        return true
    }

    private companion object {
        /** The summed change between two samples that is a jolt, in m/s². */
        const val JOLT = 13f
        const val WINDOW_MS = 1_000L
        const val MIN_GAP_MS = 120L
        const val CALM_MS = 2_000L
    }
}
