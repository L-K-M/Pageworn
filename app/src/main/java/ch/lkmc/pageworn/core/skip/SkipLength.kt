package ch.lkmc.pageworn.core.skip

/** Which way a skip key moves the place. */
enum class SkipDirection { BACK, FORWARD }

/**
 * How far one tap of a skip key moves the place. These are the lengths Settings offers; each has a
 * drawn numeral for the keys, made by `scripts/skip_inlays.py`.
 */
enum class SkipLength(val seconds: Int) {
    FIVE(5),
    TEN(10),
    FIFTEEN(15),
    THIRTY(30),
    FORTY_FIVE(45),
    SIXTY(60),
    ;

    val millis: Long get() = seconds * MILLIS_PER_SECOND

    companion object {
        fun ofSeconds(seconds: Int): SkipLength? = entries.firstOrNull { it.seconds == seconds }

        private const val MILLIS_PER_SECOND = 1_000L
    }
}

/**
 * The listener's two skip lengths. Every surface skips by them: the player's keys, the widgets,
 * the notification and lock screen, headsets, the car, and the scrubbers' accessibility actions.
 */
data class SkipLengths(val back: SkipLength = SkipLength.FIFTEEN, val forward: SkipLength = SkipLength.THIRTY) {
    operator fun get(direction: SkipDirection): SkipLength = when (direction) {
        SkipDirection.BACK -> back
        SkipDirection.FORWARD -> forward
    }

    fun with(direction: SkipDirection, length: SkipLength): SkipLengths = when (direction) {
        SkipDirection.BACK -> copy(back = length)
        SkipDirection.FORWARD -> copy(forward = length)
    }
}

/**
 * What a skip is called wherever it is named: the keys' descriptions, the notification and car
 * buttons, and the accessibility actions. "Back 15 seconds".
 */
fun SkipDirection.label(length: SkipLength): String = when (this) {
    SkipDirection.BACK -> "Back ${length.seconds} seconds"
    SkipDirection.FORWARD -> "Forward ${length.seconds} seconds"
}
