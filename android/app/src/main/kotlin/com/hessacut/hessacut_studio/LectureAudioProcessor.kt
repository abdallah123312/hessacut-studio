package com.hessacut.hessacut_studio

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tanh

/**
 * Configuration for real-time vocal cleanup & loudness leveling during both
 * live preview (ExoPlayer) and final export (Media3 Transformer).
 */
data class AudioEnhanceConfig(
    val enabled: Boolean = false,
    val highPassEnabled: Boolean = true,
    val highPassCutoffHz: Double = 85.0,
    val noiseGateEnabled: Boolean = true,
    val noiseGateThresholdDb: Double = -42.0,
    val vocalClarityEnabled: Boolean = true,
    val vocalClarityAmount: Double = 0.5, // 0.0 .. 1.0
    val compressorEnabled: Boolean = true,
    val compressorStrength: Double = 0.6, // 0.0 .. 1.0
    val gainDb: Double = 0.0, // -6 .. +12 dB
    val fadeInMs: Long = 0L,
    val fadeOutMs: Long = 0L,
) {
    companion object {
        fun fromMap(map: Map<String, Any?>?): AudioEnhanceConfig {
            if (map == null) return AudioEnhanceConfig()
            return AudioEnhanceConfig(
                enabled = map["enabled"] as? Boolean ?: false,
                highPassEnabled = map["highPassEnabled"] as? Boolean ?: true,
                highPassCutoffHz = (map["highPassCutoffHz"] as? Number)?.toDouble() ?: 85.0,
                noiseGateEnabled = map["noiseGateEnabled"] as? Boolean ?: true,
                noiseGateThresholdDb = (map["noiseGateThresholdDb"] as? Number)?.toDouble() ?: -42.0,
                vocalClarityEnabled = map["vocalClarityEnabled"] as? Boolean ?: true,
                vocalClarityAmount = (map["vocalClarityAmount"] as? Number)?.toDouble() ?: 0.5,
                compressorEnabled = map["compressorEnabled"] as? Boolean ?: true,
                compressorStrength = (map["compressorStrength"] as? Number)?.toDouble() ?: 0.6,
                gainDb = (map["gainDb"] as? Number)?.toDouble() ?: 0.0,
                fadeInMs = (map["fadeInMs"] as? Number)?.toLong() ?: 0L,
                fadeOutMs = (map["fadeOutMs"] as? Number)?.toLong() ?: 0L,
            )
        }
    }
}

/**
 * Streaming PCM 16-bit audio DSP chain optimized for long Arabic lecture recordings:
 * 1. First-order high-pass filter (removes AC hum, fan rumble, desk thuds)
 * 2. Gentle vocal presence enhancer (lifts speech intelligibility ~2.8kHz)
 * 3. Smooth noise gate (attenuates hiss during quiet pauses without clipping words)
 * 4. Soft-knee RMS compressor + auto-leveler (balances quiet & loud explanations)
 * 5. Master gain + soft-clip brickwall limiter (prevents digital distortion)
 */
@OptIn(UnstableApi::class)
class LectureAudioProcessor(
    @Volatile var config: AudioEnhanceConfig = AudioEnhanceConfig(),
    private val totalDurationMs: Long = 0L,
) : BaseAudioProcessor() {

    private var sampleRate = 48000
    private var channelCount = 2

    // High-pass filter state per channel
    private var hpPrevX = DoubleArray(8)
    private var hpPrevY = DoubleArray(8)

    // Vocal clarity (simple high-shelf / presence state via 1-pole split)
    private var lpLowState = DoubleArray(8)
    private var lpMidState = DoubleArray(8)

    // Envelope followers
    private var gateEnv = 1.0
    private var compRmsSq = 0.0
    private var compGain = 1.0

    private var processedFrames = 0L

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        sampleRate = inputAudioFormat.sampleRate.coerceAtLeast(8000)
        channelCount = inputAudioFormat.channelCount.coerceIn(1, 8)
        resetState()
        return inputAudioFormat
    }

    override fun onFlush() {
        resetState()
    }

    override fun onReset() {
        resetState()
    }

    private fun resetState() {
        hpPrevX = DoubleArray(channelCount)
        hpPrevY = DoubleArray(channelCount)
        lpLowState = DoubleArray(channelCount)
        lpMidState = DoubleArray(channelCount)
        gateEnv = 1.0
        compRmsSq = 0.0
        compGain = 1.0
        processedFrames = 0L
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return

        val cfg = config
        if (!cfg.enabled) {
            val out = replaceOutputBuffer(remaining)
            out.put(inputBuffer)
            out.flip()
            return
        }

        val out = replaceOutputBuffer(remaining)
        out.order(ByteOrder.LITTLE_ENDIAN)
        inputBuffer.order(ByteOrder.LITTLE_ENDIAN)

        val frames = remaining / (2 * channelCount)
        val dt = 1.0 / sampleRate

        // High-pass coefficient
        val hpRc = 1.0 / (2.0 * PI * cfg.highPassCutoffHz.coerceIn(40.0, 220.0))
        val hpAlpha = hpRc / (hpRc + dt)

        // Low/presence crossover coefficients (~280 Hz & ~2600 Hz)
        val lowAlpha = 1.0 - exp(-2.0 * PI * 280.0 * dt)
        val midAlpha = 1.0 - exp(-2.0 * PI * 2600.0 * dt)

        // Noise gate parameters
        val gateThreshold = 10.0.pow(cfg.noiseGateThresholdDb.coerceIn(-60.0, -20.0) / 20.0)
        val gateFloor = 0.14 // Gentle reduction (~ -17 dB) so room sounds natural
        val gateAttack = 1.0 - exp(-1.0 / (sampleRate * 0.006))
        val gateRelease = 1.0 - exp(-1.0 / (sampleRate * 0.095))

        // Compressor / auto-leveler parameters
        val compStrength = cfg.compressorStrength.coerceIn(0.0, 1.0)
        val targetThresholdDb = -20.0 + (1.0 - compStrength) * 6.0
        val compRatio = 1.0 + compStrength * 4.5
        val makeupGain = 10.0.pow((compStrength * 3.8) / 20.0)
        val rmsAlpha = 1.0 - exp(-1.0 / (sampleRate * 0.04))
        val compAttack = 1.0 - exp(-1.0 / (sampleRate * 0.012))
        val compRelease = 1.0 - exp(-1.0 / (sampleRate * 0.16))

        val masterGain = 10.0.pow(cfg.gainDb.coerceIn(-8.0, 14.0) / 20.0)
        val clarityAmount = cfg.vocalClarityAmount.coerceIn(0.0, 1.0)

        for (f in 0 until frames) {
            val samples = DoubleArray(channelCount)
            var frameAbsPeak = 0.0

            // 1. Read & apply per-channel filtering
            for (c in 0 until channelCount) {
                var x = inputBuffer.short.toDouble() / 32768.0

                if (cfg.highPassEnabled) {
                    val y = hpAlpha * (hpPrevY[c] + x - hpPrevX[c])
                    hpPrevX[c] = x
                    hpPrevY[c] = y
                    x = y
                }

                if (cfg.vocalClarityEnabled && clarityAmount > 0.01) {
                    lpLowState[c] += lowAlpha * (x - lpLowState[c])
                    lpMidState[c] += midAlpha * (x - lpMidState[c])
                    val lowBand = lpLowState[c]
                    val highBand = x - lpMidState[c]
                    // Slight mud trim around <280Hz + presence lift >2.6kHz
                    x = x - lowBand * (0.18 * clarityAmount) + highBand * (0.42 * clarityAmount)
                }

                samples[c] = x
                val a = abs(x)
                if (a > frameAbsPeak) frameAbsPeak = a
            }

            // 2. Smooth Noise Gate
            var gain = masterGain
            if (cfg.noiseGateEnabled) {
                val targetGate = if (frameAbsPeak >= gateThreshold) 1.0 else gateFloor
                val coef = if (targetGate > gateEnv) gateAttack else gateRelease
                gateEnv += coef * (targetGate - gateEnv)
                gain *= gateEnv
            }

            // 3. RMS Soft Compressor + Auto Makeup
            if (cfg.compressorEnabled && compStrength > 0.01) {
                compRmsSq += rmsAlpha * (frameAbsPeak * frameAbsPeak - compRmsSq)
                val rms = sqrt(compRmsSq).coerceAtLeast(1e-6)
                val levelDb = 20.0 * kotlin.math.log10(rms)
                val desiredGain = if (levelDb > targetThresholdDb) {
                    val overDb = levelDb - targetThresholdDb
                    val reducedOverDb = overDb / compRatio
                    val gainReductionDb = overDb - reducedOverDb
                    10.0.pow(-gainReductionDb / 20.0)
                } else {
                    1.0
                }
                val coef = if (desiredGain < compGain) compAttack else compRelease
                compGain += coef * (desiredGain - compGain)
                gain *= compGain * makeupGain
            }

            // 4. Optional Fade In / Fade Out
            if (cfg.fadeInMs > 0L || cfg.fadeOutMs > 0L) {
                val curMs = (processedFrames * 1000L) / sampleRate
                if (cfg.fadeInMs > 0L && curMs < cfg.fadeInMs) {
                    gain *= (curMs.toDouble() / cfg.fadeInMs.toDouble()).coerceIn(0.0, 1.0)
                }
                if (cfg.fadeOutMs > 0L && totalDurationMs > 0L) {
                    val remainingMs = totalDurationMs - curMs
                    if (remainingMs in 0..cfg.fadeOutMs) {
                        gain *= (remainingMs.toDouble() / cfg.fadeOutMs.toDouble()).coerceIn(0.0, 1.0)
                    }
                }
            }

            // 5. Soft limiter & write PCM16
            for (c in 0 until channelCount) {
                var y = samples[c] * gain
                // Smooth soft-clip above ~0.88 to keep peaks broadcast-clean
                if (abs(y) > 0.85) {
                    y = tanh(y * 1.05) * 0.96
                }
                val s = (y.coerceIn(-1.0, 1.0) * 32767.0).toInt().toShort()
                out.putShort(s)
            }
            processedFrames++
        }

        // Copy any trailing odd bytes defensively
        while (inputBuffer.hasRemaining()) {
            out.put(inputBuffer.get())
        }
        out.flip()
    }

    companion object {
        fun hasAnyAudioEffect(cfg: AudioEnhanceConfig): Boolean {
            return cfg.enabled && (
                cfg.highPassEnabled ||
                    cfg.noiseGateEnabled ||
                    cfg.vocalClarityEnabled ||
                    cfg.compressorEnabled ||
                    abs(cfg.gainDb) > 0.05 ||
                    cfg.fadeInMs > 0L ||
                    cfg.fadeOutMs > 0L
                )
        }
    }
}
