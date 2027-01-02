package com.hessacut.hessacut_studio

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.sqrt
import kotlin.math.tanh

/**
 * Configuration for real-time vocal cleanup, adaptive denoise, loudness leveling,
 * and optional looping background music with automatic speech ducking.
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
    val adaptiveDenoiseEnabled: Boolean = true,
    val adaptiveDenoiseStrength: Double = 0.45, // 0.0 .. 1.0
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
                adaptiveDenoiseEnabled = map["adaptiveDenoiseEnabled"] as? Boolean ?: true,
                adaptiveDenoiseStrength = (map["adaptiveDenoiseStrength"] as? Number)?.toDouble() ?: 0.45,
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
 * 2. Adaptive noise-floor tracker & 3-band hiss/rumble expander (cuts fan/mic hiss)
 * 3. Gentle vocal presence enhancer (lifts speech intelligibility ~2.6kHz)
 * 4. Smooth noise gate (attenuates background room tone during pauses)
 * 5. Soft-knee RMS compressor + auto-leveler (balances quiet & loud explanations)
 * 6. Optional looping background music mixer with automatic speech ducking
 * 7. Master gain + soft-clip brickwall limiter (prevents digital distortion)
 */
@OptIn(UnstableApi::class)
class LectureAudioProcessor(
    @Volatile var config: AudioEnhanceConfig = AudioEnhanceConfig(),
    private val totalDurationMs: Long = 0L,
    private val musicPcmFile: File? = null,
    private val musicVolume: Double = 0.0,
    private val musicDuckingStrength: Double = 0.72,
) : BaseAudioProcessor() {

    private var sampleRate = 48000
    private var channelCount = 2

    // High-pass filter state per channel
    private var hpPrevX = DoubleArray(8)
    private var hpPrevY = DoubleArray(8)

    // Band-split states (~240 Hz low, ~2600 Hz mid, ~4800 Hz hiss)
    private var lpLowState = DoubleArray(8)
    private var lpMidState = DoubleArray(8)
    private var lpAirState = DoubleArray(8)

    // Adaptive noise floor & ducking envelopes
    private var noiseFloorRms = 0.008
    private var denoiseGain = 1.0
    private var gateEnv = 1.0
    private var compRmsSq = 0.0
    private var compGain = 1.0
    private var musicDuckEnv = 1.0

    // Streaming music reader (zero RAM bloat)
    private var musicRaf: RandomAccessFile? = null
    private var musicChunk = ByteArray(8192)
    private var musicChunkLen = 0
    private var musicChunkPos = 0

    private var processedFrames = 0L

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) {
            return AudioProcessor.AudioFormat.NOT_SET
        }
        sampleRate = inputAudioFormat.sampleRate.coerceAtLeast(8000)
        channelCount = inputAudioFormat.channelCount.coerceIn(1, 8)
        resetState()
        openMusicIfNeeded()
        return inputAudioFormat
    }

    override fun onFlush() {
        resetState()
    }

    override fun onReset() {
        resetState()
        closeMusic()
    }

    private fun resetState() {
        hpPrevX = DoubleArray(channelCount)
        hpPrevY = DoubleArray(channelCount)
        lpLowState = DoubleArray(channelCount)
        lpMidState = DoubleArray(channelCount)
        lpAirState = DoubleArray(channelCount)
        noiseFloorRms = 0.008
        denoiseGain = 1.0
        gateEnv = 1.0
        compRmsSq = 0.0
        compGain = 1.0
        musicDuckEnv = 1.0
        processedFrames = 0L
    }

    private fun openMusicIfNeeded() {
        closeMusic()
        if (musicVolume > 0.005 && musicPcmFile != null && musicPcmFile.exists() && musicPcmFile.length() > 4) {
            try {
                musicRaf = RandomAccessFile(musicPcmFile, "r")
                musicChunkLen = 0
                musicChunkPos = 0
            } catch (_: Exception) {
                musicRaf = null
            }
        }
    }

    private fun closeMusic() {
        try { musicRaf?.close() } catch (_: Exception) {}
        musicRaf = null
    }

    private fun nextMusicSample(): Double {
        val raf = musicRaf ?: return 0.0
        if (musicChunkPos + 1 >= musicChunkLen) {
            var n = raf.read(musicChunk)
            if (n <= 1) {
                raf.seek(0L)
                n = raf.read(musicChunk)
            }
            if (n <= 1) return 0.0
            musicChunkLen = n
            musicChunkPos = 0
        }
        val lo = musicChunk[musicChunkPos].toInt() and 0xFF
        val hi = musicChunk[musicChunkPos + 1].toInt()
        musicChunkPos += 2
        return ((hi shl 8) or lo).toShort() / 32768.0
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return

        val cfg = config
        val hasMusic = musicRaf != null && musicVolume > 0.005
        if (!cfg.enabled && !hasMusic) {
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

        val hpRc = 1.0 / (2.0 * PI * cfg.highPassCutoffHz.coerceIn(40.0, 220.0))
        val hpAlpha = hpRc / (hpRc + dt)

        val lowAlpha = 1.0 - exp(-2.0 * PI * 260.0 * dt)
        val midAlpha = 1.0 - exp(-2.0 * PI * 2600.0 * dt)
        val airAlpha = 1.0 - exp(-2.0 * PI * 4800.0 * dt)

        val gateThreshold = 10.0.pow(cfg.noiseGateThresholdDb.coerceIn(-60.0, -20.0) / 20.0)
        val gateFloor = 0.14
        val gateAttack = 1.0 - exp(-1.0 / (sampleRate * 0.006))
        val gateRelease = 1.0 - exp(-1.0 / (sampleRate * 0.095))

        val denoiseStr = cfg.adaptiveDenoiseStrength.coerceIn(0.0, 1.0)
        val floorRise = 1.0 - exp(-1.0 / (sampleRate * 1.4))
        val floorDrop = 1.0 - exp(-1.0 / (sampleRate * 0.06))
        val dnAttack = 1.0 - exp(-1.0 / (sampleRate * 0.015))
        val dnRelease = 1.0 - exp(-1.0 / (sampleRate * 0.12))

        val compStrength = cfg.compressorStrength.coerceIn(0.0, 1.0)
        val targetThresholdDb = -20.0 + (1.0 - compStrength) * 6.0
        val compRatio = 1.0 + compStrength * 4.5
        val makeupGain = 10.0.pow((compStrength * 3.8) / 20.0)
        val rmsAlpha = 1.0 - exp(-1.0 / (sampleRate * 0.04))
        val compAttack = 1.0 - exp(-1.0 / (sampleRate * 0.012))
        val compRelease = 1.0 - exp(-1.0 / (sampleRate * 0.16))

        val duckAttack = 1.0 - exp(-1.0 / (sampleRate * 0.025))
        val duckRelease = 1.0 - exp(-1.0 / (sampleRate * 0.45))
        val duckMinGain = (1.0 - musicDuckingStrength.coerceIn(0.0, 0.95)).coerceAtLeast(0.05)

        val masterGain = if (cfg.enabled) 10.0.pow(cfg.gainDb.coerceIn(-8.0, 14.0) / 20.0) else 1.0
        val clarityAmount = cfg.vocalClarityAmount.coerceIn(0.0, 1.0)

        for (f in 0 until frames) {
            val samples = DoubleArray(channelCount)
            var frameAbsPeak = 0.0

            for (c in 0 until channelCount) {
                var x = inputBuffer.short.toDouble() / 32768.0

                if (cfg.enabled) {
                    if (cfg.highPassEnabled) {
                        val y = hpAlpha * (hpPrevY[c] + x - hpPrevX[c])
                        hpPrevX[c] = x
                        hpPrevY[c] = y
                        x = y
                    }

                    // Band splitting for clarity EQ and adaptive hiss suppression
                    lpLowState[c] += lowAlpha * (x - lpLowState[c])
                    lpMidState[c] += midAlpha * (x - lpMidState[c])
                    lpAirState[c] += airAlpha * (x - lpAirState[c])
                    val lowBand = lpLowState[c]
                    val midHighBand = x - lpMidState[c]
                    val airHissBand = x - lpAirState[c]

                    if (cfg.vocalClarityEnabled && clarityAmount > 0.01) {
                        x = x - lowBand * (0.18 * clarityAmount) + midHighBand * (0.42 * clarityAmount)
                    }

                    if (cfg.adaptiveDenoiseEnabled && denoiseStr > 0.01) {
                        // Suppress steady high-frequency hiss more aggressively during quiet energy
                        val hissCut = (1.0 - denoiseGain) * (0.68 * denoiseStr)
                        x -= airHissBand * hissCut
                    }
                }

                samples[c] = x
                val a = abs(x)
                if (a > frameAbsPeak) frameAbsPeak = a
            }

            // Adaptive noise floor tracking
            if (cfg.enabled && cfg.adaptiveDenoiseEnabled && denoiseStr > 0.01) {
                val fCoef = if (frameAbsPeak < noiseFloorRms) floorDrop else floorRise
                noiseFloorRms += fCoef * (frameAbsPeak - noiseFloorRms)
                val snr = frameAbsPeak / noiseFloorRms.coerceAtLeast(1e-4)
                val dnTarget = if (snr > 2.4) 1.0 else (1.0 - denoiseStr * 0.65).coerceIn(0.25, 1.0)
                val dnCoef = if (dnTarget > denoiseGain) dnAttack else dnRelease
                denoiseGain += dnCoef * (dnTarget - denoiseGain)
            }

            var gain = masterGain
            if (cfg.enabled && cfg.noiseGateEnabled) {
                val targetGate = if (frameAbsPeak >= gateThreshold) 1.0 else gateFloor
                val coef = if (targetGate > gateEnv) gateAttack else gateRelease
                gateEnv += coef * (targetGate - gateEnv)
                gain *= gateEnv
            }

            if (cfg.enabled && cfg.adaptiveDenoiseEnabled && denoiseStr > 0.01) {
                gain *= (0.35 + 0.65 * denoiseGain)
            }

            if (cfg.enabled && cfg.compressorEnabled && compStrength > 0.01) {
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

            // Optional Fade In / Fade Out on main lecture track
            var fadeScale = 1.0
            if (cfg.enabled && (cfg.fadeInMs > 0L || cfg.fadeOutMs > 0L)) {
                val curMs = (processedFrames * 1000L) / sampleRate
                if (cfg.fadeInMs > 0L && curMs < cfg.fadeInMs) {
                    fadeScale *= (curMs.toDouble() / cfg.fadeInMs.toDouble()).coerceIn(0.0, 1.0)
                }
                if (cfg.fadeOutMs > 0L && totalDurationMs > 0L) {
                    val remainingMs = totalDurationMs - curMs
                    if (remainingMs in 0..cfg.fadeOutMs) {
                        fadeScale *= (remainingMs.toDouble() / cfg.fadeOutMs.toDouble()).coerceIn(0.0, 1.0)
                    }
                }
                gain *= fadeScale
            }

            // Optional looping background music with automatic speech ducking
            var musicSample = 0.0
            if (hasMusic) {
                val isSpeaking = frameAbsPeak > maxOf(gateThreshold * 1.15, noiseFloorRms * 2.2)
                val targetDuck = if (isSpeaking) duckMinGain else 1.0
                val dCoef = if (targetDuck < musicDuckEnv) duckAttack else duckRelease
                musicDuckEnv += dCoef * (targetDuck - musicDuckEnv)
                musicSample = nextMusicSample() * musicVolume.coerceIn(0.0, 0.6) * musicDuckEnv * fadeScale
            }

            for (c in 0 until channelCount) {
                var y = samples[c] * gain + musicSample
                if (abs(y) > 0.85) {
                    y = tanh(y * 1.05) * 0.96
                }
                val s = (y.coerceIn(-1.0, 1.0) * 32767.0).toInt().toShort()
                out.putShort(s)
            }
            processedFrames++
        }

        while (inputBuffer.hasRemaining()) {
            out.put(inputBuffer.get())
        }
        out.flip()
    }

    companion object {
        fun hasAnyAudioEffect(cfg: AudioEnhanceConfig, hasMusic: Boolean = false): Boolean {
            return hasMusic || (cfg.enabled && (
                cfg.highPassEnabled ||
                    cfg.noiseGateEnabled ||
                    cfg.vocalClarityEnabled ||
                    cfg.compressorEnabled ||
                    cfg.adaptiveDenoiseEnabled ||
                    abs(cfg.gainDb) > 0.05 ||
                    cfg.fadeInMs > 0L ||
                    cfg.fadeOutMs > 0L
                ))
        }
    }
}
