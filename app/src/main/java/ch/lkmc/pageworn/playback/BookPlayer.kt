package ch.lkmc.pageworn.playback

import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import ch.lkmc.pageworn.core.skip.SkipLengths

/**
 * Presents one book to every system surface. Media3 maps a headset's Next to [seekToNext],
 * Previous to [seekToPrevious] and a Bluetooth double press of Play/Pause to [seekToNext]. With one
 * book item, Next would do nothing and Previous would restart the book, so both are reported as
 * available and turned into the forward and back skips, matching the player's own keys.
 *
 * The skips are the listener's [SkipLengths], read when a skip happens: ExoPlayer fixes its own
 * increments when it is built, so they are not used.
 */
class BookPlayer(
    player: Player,
    private val beforePlay: () -> Unit = {},
    /** Play or Pause while a sleep timer fades the book out: true when that kept it playing. */
    private val keepPlayingDuringFade: () -> Boolean = { false },
    private val skipLengths: () -> SkipLengths = { SkipLengths() },
) : ForwardingPlayer(player) {

    /** Every way of starting playback (keys, headset, notification, car) passes through here. */
    override fun play() {
        if (!playWhenReady) beforePlay() else keepPlayingDuringFade()
        super.play()
    }

    override fun setPlayWhenReady(playWhenReady: Boolean) {
        when {
            playWhenReady && !this.playWhenReady -> beforePlay()
            playWhenReady -> keepPlayingDuringFade()
            keepPlayingDuringFade() -> return
        }
        super.setPlayWhenReady(playWhenReady)
    }

    override fun pause() {
        if (keepPlayingDuringFade()) return
        super.pause()
    }


    override fun getAvailableCommands(): Player.Commands = adjust(super.getAvailableCommands())

    private fun adjust(commands: Player.Commands): Player.Commands =
        commands.buildUpon()
            .addAll(
                Player.COMMAND_SEEK_TO_NEXT,
                Player.COMMAND_SEEK_TO_PREVIOUS,
                Player.COMMAND_SEEK_BACK,
                Player.COMMAND_SEEK_FORWARD,
            )
            .removeAll(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM)
            .build()

    // The forwarding player passes the wrapped player's command events through unchanged, and the
    // session forwards those to controllers; correct them on the way.
    private val wrappers = HashMap<Player.Listener, Player.Listener>()

    override fun addListener(listener: Player.Listener) {
        val wrapped = CommandAdjustingListener(listener, ::adjust)
        synchronized(wrappers) { wrappers[listener] = wrapped }
        super.addListener(wrapped)
    }

    override fun removeListener(listener: Player.Listener) {
        val wrapped = synchronized(wrappers) { wrappers.remove(listener) } ?: listener
        super.removeListener(wrapped)
    }

    /** The listener chose other skip lengths: the session passes them on to its controllers. */
    fun skipLengthsChanged() {
        val back = seekBackIncrement
        val forward = seekForwardIncrement
        for (listener in synchronized(wrappers) { wrappers.values.toList() }) {
            listener.onSeekBackIncrementChanged(back)
            listener.onSeekForwardIncrementChanged(forward)
        }
    }

    override fun getSeekBackIncrement(): Long = skipLengths().back.millis

    override fun getSeekForwardIncrement(): Long = skipLengths().forward.millis

    override fun isCommandAvailable(command: Int): Boolean = availableCommands.contains(command)

    override fun seekToNext() = seekForward()

    override fun seekToPrevious() = seekBack()

    override fun hasNextMediaItem(): Boolean = false

    override fun hasPreviousMediaItem(): Boolean = false

    override fun getRepeatMode(): Int = Player.REPEAT_MODE_OFF

    override fun setRepeatMode(repeatMode: Int) {
        // Repeat stays off: a book ends in its finished state.
    }

    override fun seekBack() {
        seekTo((currentPosition - seekBackIncrement).coerceAtLeast(0L))
    }

    override fun seekForward() {
        val duration = duration
        val target = currentPosition + seekForwardIncrement
        seekTo(if (duration > 0) target.coerceAtMost(duration) else target)
    }
}
