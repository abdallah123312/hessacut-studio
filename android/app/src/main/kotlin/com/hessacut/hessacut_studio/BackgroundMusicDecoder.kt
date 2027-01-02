package com.hessacut.hessacut_studio

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream

/**
 * Decodes a background audio file (MP3/M4A/WAV) into a compact raw mono PCM16 file
 * at a target sample rate (e.g. 48kHz) so LectureAudioProcessor can loop & auto-duck
 * it underneath a 1-2 hour lecture with virtually zero RAM usage.
 */
object BackgroundMusicDecoder {

    private const val TIMEOUT_US = 10_000L
    private const val MAX_MUSIC_SECONDS = 240L // cap loop buffer at 4 minutes (~22 MB mono 48kHz)

    fun decodeToMonoPcm16(
        context: Context,
        uri: Uri,
        targetSampleRate: Int,
        outFile: File,
    ): File {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(context, uri, null)
            var trackIndex = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val fmt = extractor.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    trackIndex = i
                    format = fmt
                    break
                }
            }
            if (trackIndex < 0 || format == null) {
                throw IllegalStateException("ملف الموسيقى لا يحتوي على مسار صوتي صالح")
            }

            val mime = format.getString(MediaFormat.KEY_MIME)!!
            var srcRate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            } else 44100
            var srcChannels = if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
            } else 1

            extractor.selectTrack(trackIndex)
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            outFile.parentFile?.mkdirs()
            BufferedOutputStream(FileOutputStream(outFile), 32 * 1024).use { bos ->
                val maxFrames = MAX_MUSIC_SECONDS * targetSampleRate
                var writtenFrames = 0L
                val info = MediaCodec.BufferInfo()
                var inputDone = false
                var outputDone = false
                var resamplePhase = 0.0
                var prevSample = 0.0

                while (!outputDone && writtenFrames < maxFrames) {
                    if (!inputDone) {
                        val inIdx = codec.dequeueInputBuffer(TIMEOUT_US)
                        if (inIdx >= 0) {
                            val inBuf = codec.getInputBuffer(inIdx)!!
                            inBuf.clear()
                            val n = extractor.readSampleData(inBuf, 0)
                            if (n < 0) {
                                codec.queueInputBuffer(inIdx, 0, 0, 0L, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(inIdx, 0, n, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }

                    val outIdx = codec.dequeueOutputBuffer(info, TIMEOUT_US)
                    when {
                        outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            val of = codec.outputFormat
                            if (of.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                                srcRate = of.getInteger(MediaFormat.KEY_SAMPLE_RATE).coerceAtLeast(8000)
                            }
                            if (of.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                                srcChannels = of.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
                            }
                        }
                        outIdx >= 0 -> {
                            val buf = codec.getOutputBuffer(outIdx)
                            if (buf != null && info.size > 0) {
                                buf.position(info.offset)
                                buf.limit(info.offset + info.size)
                                val frames = (info.size / 2) / srcChannels
                                val ratio = srcRate.toDouble() / targetSampleRate.toDouble()
                                for (f in 0 until frames) {
                                    var sum = 0.0
                                    for (c in 0 until srcChannels) {
                                        val lo = buf.get().toInt() and 0xFF
                                        val hi = buf.get().toInt()
                                        sum += ((hi shl 8) or lo).toShort() / 32768.0
                                    }
                                    val mono = sum / srcChannels
                                    while (resamplePhase < 1.0 && writtenFrames < maxFrames) {
                                        val interp = prevSample + (mono - prevSample) * resamplePhase
                                        val s = (interp.coerceIn(-1.0, 1.0) * 32767.0).toInt().toShort()
                                        bos.write(s.toInt() and 0xFF)
                                        bos.write((s.toInt() shr 8) and 0xFF)
                                        writtenFrames++
                                        resamplePhase += ratio
                                    }
                                    resamplePhase -= 1.0
                                    prevSample = mono
                                }
                            }
                            codec.releaseOutputBuffer(outIdx, false)
                            if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                                outputDone = true
                            }
                        }
                    }
                }
            }
            return outFile
        } finally {
            try { codec?.stop() } catch (_: Exception) {}
            try { codec?.release() } catch (_: Exception) {}
            try { extractor.release() } catch (_: Exception) {}
        }
    }
}
