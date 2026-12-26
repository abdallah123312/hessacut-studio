package com.hessacut.hessacut_studio

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max

object MediaMetadataHelper {

    fun inspectVideo(context: Context, uri: Uri, cacheDir: File): Map<String, Any?> {
        val result = mutableMapOf<String, Any?>()
        result["uri"] = uri.toString()
        result["displayName"] = queryDisplayName(context, uri) ?: "حصة جديدة.mp4"
        result["sizeBytes"] = queryFileSize(context, uri)

        val retriever = MediaMetadataRetriever()
        var width = 0
        var height = 0
        var rotation = 0
        var durationMs = 0L
        var bitrate = 0L
        var mimeType = "video/mp4"
        var hasAudio = false
        var sampleRate = 48000
        var channelCount = 2

        try {
            retriever.setDataSource(context, uri)
            durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            width = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: 0
            height = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: 0
            rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            bitrate = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_BITRATE)?.toLongOrNull() ?: 0L
            mimeType = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_MIMETYPE) ?: "video/mp4"
            hasAudio = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO)?.equals("yes", ignoreCase = true) == true

            // Extract thumbnail safely at ~3 seconds (or 10% of duration)
            val thumbTimeUs = max(0L, minOf(3_000_000L, durationMs * 100L))
            val frame = retriever.getFrameAtTime(thumbTimeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                ?: retriever.getFrameAtTime(0L, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            if (frame != null) {
                val thumbFile = saveThumbnail(frame, cacheDir, uri.toString().hashCode().toString())
                result["thumbnailPath"] = thumbFile.absolutePath
                frame.recycle()
            }
        } catch (_: Exception) {
            // Fallback gracefully with whatever metadata we obtained
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }

        // Inspect audio track details via MediaExtractor
        var extractor: MediaExtractor? = null
        try {
            extractor = MediaExtractor()
            extractor.setDataSource(context, uri, null)
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (mime.startsWith("audio/")) {
                    hasAudio = true
                    if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                        sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    }
                    if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                        channelCount = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    }
                    break
                }
            }
        } catch (_: Exception) {
        } finally {
            try {
                extractor?.release()
            } catch (_: Exception) {
            }
        }

        val effectiveWidth = if (rotation == 90 || rotation == 270) height else width
        val effectiveHeight = if (rotation == 90 || rotation == 270) width else height

        result["durationMs"] = durationMs
        result["width"] = effectiveWidth
        result["height"] = effectiveHeight
        result["rawWidth"] = width
        result["rawHeight"] = height
        result["rotation"] = rotation
        result["bitrate"] = bitrate
        result["mimeType"] = mimeType
        result["hasAudio"] = hasAudio
        result["sampleRate"] = sampleRate
        result["channelCount"] = channelCount
        return result
    }

    private fun saveThumbnail(bitmap: Bitmap, cacheDir: File, key: String): File {
        val dir = File(cacheDir, "thumbnails").apply { mkdirs() }
        val file = File(dir, "thumb_${key.replace("-", "n")}.jpg")
        val maxW = 640
        val scaled = if (bitmap.width > maxW) {
            val h = (bitmap.height * (maxW.toFloat() / bitmap.width)).toInt().coerceAtLeast(1)
            Bitmap.createScaledBitmap(bitmap, maxW, h, true)
        } else {
            bitmap
        }
        FileOutputStream(file).use { out ->
            scaled.compress(Bitmap.CompressFormat.JPEG, 82, out)
        }
        if (scaled !== bitmap) scaled.recycle()
        return file
    }

    fun queryDisplayName(context: Context, uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        return try {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) cursor.getString(idx) else null
                } else null
            }
        } catch (_: Exception) {
            null
        }
    }

    fun queryFileSize(context: Context, uri: Uri): Long {
        if (uri.scheme == "file") {
            return File(uri.path ?: return 0L).length()
        }
        return try {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (idx >= 0 && !cursor.isNull(idx)) cursor.getLong(idx) else 0L
                } else 0L
            } ?: 0L
        } catch (_: Exception) {
            0L
        }
    }
}
