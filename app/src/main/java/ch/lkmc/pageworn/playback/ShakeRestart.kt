package ch.lkmc.pageworn.playback

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import ch.lkmc.pageworn.core.shake.ShakeDetector

/** Where [ShakeRestart] gets its motion: accelerations in m/s² on the three axes, as fast as a hand moves. */
interface MotionSource {
    /** Delivers samples to [onSample] until [stop]. */
    fun listen(onSample: (x: Float, y: Float, z: Float, atMs: Long) -> Unit)

    fun stop()
}

/**
 * The phone's accelerometer. Samples arrive on the thread that asked for them, the main thread
 * here, which is where the session's player may be touched.
 */
class AccelerometerSource(context: Context) : MotionSource {
    private val manager = context.getSystemService(SensorManager::class.java)
    private val sensor = manager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
    private var listener: SensorEventListener? = null

    override fun listen(onSample: (x: Float, y: Float, z: Float, atMs: Long) -> Unit) {
        val manager = manager ?: return
        val sensor = sensor ?: return
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) =
                onSample(event.values[0], event.values[1], event.values[2], event.timestamp / NANOS_PER_MILLI)

            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        this.listener = listener
        manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_UI)
    }

    override fun stop() {
        listener?.let { manager?.unregisterListener(it) }
        listener = null
    }

    private companion object {
        const val NANOS_PER_MILLI = 1_000_000L
    }
}

/**
 * Restarts the book a sleep timer stopped when the phone is shaken. The accelerometer is watched
 * only while [armed] holds, so nothing else spends battery on it.
 *
 * Android delivers sensor samples only to an app that is in the foreground or runs a foreground
 * service, and none at all while the phone is asleep, so a shake with the screen off may not be
 * heard. Any other way of starting the book takes the wait away through [armed].
 */
class ShakeRestart(
    private val motion: MotionSource,
    private val armed: () -> Boolean,
    private val restart: () -> Unit,
) {
    private val detector = ShakeDetector()
    private var listening = false

    /** Starts or stops watching, as the book comes to wait for a shake or leaves that state. */
    fun update() {
        val wanted = armed()
        if (wanted == listening) return
        listening = wanted
        if (wanted) {
            detector.startSampling()
            motion.listen(::sample)
        } else {
            motion.stop()
        }
    }

    fun release() {
        motion.stop()
        listening = false
    }

    private fun sample(x: Float, y: Float, z: Float, atMs: Long) {
        if (armed() && detector.sample(x, y, z, atMs)) restart()
    }
}
