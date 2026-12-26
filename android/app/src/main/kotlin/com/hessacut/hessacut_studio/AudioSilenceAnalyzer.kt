package com.hessacut.hessacut_studio

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Streaming, zero-OOM audio energy analyzer designed for 1-2+ hour lecture videos.
 * Decodes PCM 16-bit audio incrementally into a compact dB envelope (100ms bins by default,
 * ~288 KB for a full 2-hour video) so threshold & silence-duration tuning is instant.
 */
object AudioSilenceAnalyzer {

    private const val TIMEOUT_US = 10_000L
    private const val DEFAULT_FRAME_MS = 100

    data class AnalysisResult(
        val durationMs: Long,
        val frameMs: Int,
        val dbLevels: List<Double>,
        val waveformPeaks: List<Double>,
        val sampleRate: Int,
        val channelCount: Int,
        val averageDb: Double,
        val peakDb: Double,
    ) {
        fun toMap(): Map<String, Any> = mapOf(
            "durationMs" to durationMs,
            "frameMs" to frameMs,
            "dbLevels" to dbLevels,
            "waveformPeaks" to waveformPeaks,
            "sampleRate" to sampleRate,
            "channelCount" to channelCount,
            "averageDb" to averageDb,
            "peakDb" to peakDb,
        )
    }

    @Volatile
    private var cancelled = false

    fun cancel() {
        cancelled = true
    }

    fun analyze(
        context: Context,
        uri: Uri,
        frameMs: Int = DEFAULT_FRAME_MS,
        waveformBuckets: Int = 360,
        onProgress: (Double, String) -> Unit,
    ): AnalysisResult {
        cancelled = false
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null

        try {
            extractor.setDataSource(context, uri, null)
            var audioTrackIndex = -1
            var audioFormat: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    audioTrackIndex = i
                    audioFormat = fmt
                    break
                }
            }
            if (audioTrackIndex < 0 || audioFormat == null) {
                throw IllegalStateException("الفيديو لا يحتوي على مسار صوتي قابل للتحليل")
            }

            val mime = audioFormat.getString(MediaFormat.KEY_MIME)!!
            val sampleRate = if (audioFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                audioFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else 44100
            val channelCount = if (audioFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                audioFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
            } else 1
            val durationUs = if (audioFormat.containsKey(MediaFormat.KEY_DURATION)) {
                audioFormat.getLong(MediaFormat.KEY_DURATION)
            } else 0L
            val durationMs = (durationUs / 1000L).coerceAtLeast(1L)

            extractor.selectTrack(audioTrackIndex)

            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(audioFormat, null, null, 0)
            codec.start()

            val bufferInfo = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false

            val samplesPerFrame = max(1, (sampleRate * frameMs) / 1000)
            var frameSumSq = 0.0
            var frameSampleCount = 0
            val dbLevels = ArrayList<Double>(((durationMs / frameMs) + 64).toInt())

            var lastReportedPct = -1
            var totalDecodedSamples = 0L
            var currentSampleRate = sampleRate
            var currentChannels = channelCount

            while (!outputDone && !cancelled) {
                if (!inputDone) {
                    val inIndex = codec.dequeueInputBuffer(TIMEOUT_US)
                    if (inIndex >= 0) {
                        val inBuf = codec.getInputBuffer(inIndex)!!
                        inBuf.clear()
                        val sampleSize = extractor.readSampleData(inBuf, 0)
                        if (sampleSize < 0) {
                            codec.queueInputBuffer(
                                inIndex, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM
                            )
                            inputDone = true
                        } else {
                            val pts = extractor.sampleTime
                            codec.queueInputBuffer(inIndex, 0, sampleSize, pts, 0)
                            extractor.advance()
                            if (durationUs > 0) {
                                val pct = ((pts.toDouble() / durationUs.toDouble()) * 100.0).toInt().coerceIn(0, 99)
                                if (pct != lastReportedPct && pct % 2 == 0) {
                                    lastReportedPct = pct
                                    onProgress(pct / 100.0, "جاري تحليل الصوت ($pct%)")
                                }
                            }
                        }
                    }
                }

                val outIndex = codec.dequeueOutputBuffer(bufferInfo, TIMEOUT_US)
                when {
                    outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        val outFmt = codec.outputFormat
                        if (outFmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                            currentSampleRate = outFmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        }
                        if (outFmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                            currentChannels = outFmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
                        }
                    }
                    outIndex >= 0 -> {
                        val outBuf = codec.getOutputBuffer(outIndex)
                        if (outBuf != null && bufferInfo.size > 0) {
                            outBuf.position(bufferInfo.offset)
                            outBuf.limit(bufferInfo.offset + bufferInfo.size)

                            val targetSamplesPerFrame = max(1, (currentSampleRate * frameMs) / 1000)
                            val shortCount = bufferInfo.size / 2
                            val frames = shortCount / currentChannels

                            for (f in 0 until frames) {
                                var monoSum = 0.0
                                for (c in 0 until currentChannels) {
                                    val lo = outBuf.get().toInt() and 0xFF
                                    val hi = outBuf.get().toInt()
                                    val sample = ((hi shl 8) or lo).toShort()
                                    monoSum += sample / 32768.0
                                }
                                val mono = monoSum / currentChannels
                                frameSumSq += mono * mono
                                frameSampleCount++
                                totalDecodedSamples++

                                if (frameSampleCount >= targetSamplesPerFrame || frameSampleCount >= samplesPerFrame) {
                                    val rms = sqrt(frameSumSq / frameSampleCount)
                                    val db = if (rms > 1e-6) {
                                        (20.0 * log10(rms)).coerceIn(-72.0, 0.0)
                                    } else {
                                        -72.0
                                    }
                                    dbLevels.add(Math.round(db * 10.0) / 10.0)
                                    frameSumSq = 0.0
                                    frameSampleCount = 0
                                }
                            }
                        }
                        codec.releaseOutputBuffer(outIndex, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            outputDone = true
                        }
                    }
                }
            }

            if (cancelled) {
                throw InterruptedException("تم إلغاء تحليل الصوت")
            }

            // Flush final partial frame
            if (frameSampleCount > 0) {
                val rms = sqrt(frameSumSq / frameSampleCount)
                val db = if (rms > 1e-6) (20.0 * log10(rms)).coerceIn(-72.0, 0.0) else -72.0
                dbLevels.add(Math.round(db * 10.0) / 10.0)
            }

            val actualDurationMs = max(
                durationMs,
                if (currentSampleRate > 0) (totalDecodedSamples * 1000L) / currentSampleRate else durationMs
            )

            // Build normalized waveform peaks for the timeline scrubber (0.0 -> 1.0)
            val peaks = buildWaveformPeaks(dbLevels, waveformBuckets)
            val avgDb = if (dbLevels.isNotEmpty()) dbLevels.average() else -60.0
            val maxDb = dbLevels.maxOrNull() ?: -60.0

            onProgress(1.0, "اكتمل تحليل الصوت بنجاح")

            return AnalysisResult(
                durationMs = actualDurationMs,
                frameMs = frameMs,
                dbLevels = dbLevels,
                waveformPeaks = peaks,
                sampleRate = currentSampleRate,
                channelCount = currentChannels,
                averageDb = Math.round(avgDb * 10.0) / 10.0,
                peakDb = Math.round(maxDb * 10.0) / 10.0,
            )
        } finally {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            try {
                extractor.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun buildWaveformPeaks(dbLevels: List<Double>, buckets: Int): List<Double> {
        if (dbLevels.isEmpty()) return List(buckets.coerceAtLeast(1)) { 0.05 }
        val count = buckets.coerceIn(60, 720)
        val out = ArrayList<Double>(count)
        val size = dbLevels.size
        for (i in 0 until count) {
            val start = ((i.toLong() * size) / count).toInt().coerceIn(0, size - 1)
            val end = (((i + 1).toLong() * size) / count).toInt().coerceIn(start + 1, size)
            var peakDb = -72.0
            for (j in start until end) {
                val v = dbLevels[j]
                if (v > peakDb) peakDb = v
            }
            // Map -58 dB .. -3 dB cleanly into 0.06 .. 1.0
            val norm = ((peakDb + 58.0) / 55.0).coerceIn(0.05, 1.0)
            out.add(Math.round(norm * 1000.0) / 1000.0)
        }
        return out
    }
}
