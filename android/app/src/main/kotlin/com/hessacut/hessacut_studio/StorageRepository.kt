package com.hessacut.hessacut_studio

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.File
import java.io.FileInputStream

object StorageRepository {

    private fun dataDir(context: Context): File = File(context.filesDir, "hessacut_data").apply { mkdirs() }

    fun readJsonFile(context: Context, key: String): String? {
        val file = File(dataDir(context), "${sanitizeKey(key)}.json")
        return if (file.exists()) file.readText(Charsets.UTF_8) else null
    }

    fun writeJsonFile(context: Context, key: String, content: String) {
        val file = File(dataDir(context), "${sanitizeKey(key)}.json")
        val tmp = File(dataDir(context), "${sanitizeKey(key)}.tmp")
        tmp.writeText(content, Charsets.UTF_8)
        tmp.renameTo(file)
    }

    private fun sanitizeKey(key: String): String = key.replace(Regex("[^a-zA-Z0-9_-]"), "_")

    /**
     * Checks free device storage available for exporting 1-2+ hour lecture videos.
     */
    fun getStorageInfo(context: Context): Map<String, Any> {
        val stat = StatFs(context.filesDir.absolutePath)
        val availBytes = stat.availableBytes
        val totalBytes = stat.totalBytes
        return mapOf(
            "availableBytes" to availBytes,
            "totalBytes" to totalBytes,
        )
    }

    fun readTextFromUri(context: Context, uri: Uri): String {
        return context.contentResolver.openInputStream(uri)?.use { stream ->
            stream.bufferedReader(Charsets.UTF_8).readText()
        } ?: ""
    }

    /**
     * Copies a rendered MP4 from app cache into the device's Gallery (Movies/HessaCut)
     * using scoped storage MediaStore on Android 10+.
     */
    fun saveVideoToGallery(context: Context, sourceFile: File, displayTitle: String): Map<String, Any?> {
        val safeName = displayTitle
            .replace(Regex("[\\\\/:*?\"<>|]"), "_")
            .trim()
            .ifEmpty { "HessaCut_${System.currentTimeMillis()}" }
        val fileName = if (safeName.endsWith(".mp4", ignoreCase = true)) safeName else "$safeName.mp4"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, "${Environment.DIRECTORY_MOVIES}/HessaCut")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("تعذر حفظ الفيديو في المعرض")
            resolver.openOutputStream(uri)?.use { out ->
                FileInputStream(sourceFile).use { input ->
                    input.copyTo(out, bufferSize = 64 * 1024)
                }
            }
            values.clear()
            values.put(MediaStore.Video.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return mapOf(
                "uri" to uri.toString(),
                "displayName" to fileName,
                "folder" to "Movies/HessaCut",
                "sizeBytes" to sourceFile.length(),
            )
        } else {
            @Suppress("DEPRECATION")
            val moviesDir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MOVIES),
                "HessaCut"
            ).apply { mkdirs() }
            val dest = File(moviesDir, fileName)
            sourceFile.copyTo(dest, overwrite = true)
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", dest)
            return mapOf(
                "uri" to uri.toString(),
                "path" to dest.absolutePath,
                "displayName" to fileName,
                "folder" to "Movies/HessaCut",
                "sizeBytes" to dest.length(),
            )
        }
    }

    /**
     * Saves YouTube Chapters or SRT subtitle text file to Documents/HessaCut.
     */
    fun saveDocumentText(
        context: Context,
        title: String,
        suffix: String,
        mimeType: String,
        content: String,
    ): String? {
        if (content.isBlank()) return null
        val safeName = title.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim().ifEmpty { "lesson" }
        val fileName = "${safeName}_$suffix"
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Files.FileColumns.DISPLAY_NAME, fileName)
                    put(MediaStore.Files.FileColumns.MIME_TYPE, mimeType)
                    put(MediaStore.Files.FileColumns.RELATIVE_PATH, "${Environment.DIRECTORY_DOCUMENTS}/HessaCut")
                }
                val uri = context.contentResolver.insert(MediaStore.Files.getContentUri("external"), values)
                if (uri != null) {
                    context.contentResolver.openOutputStream(uri)?.use {
                        it.write(content.toByteArray(Charsets.UTF_8))
                    }
                    return uri.toString()
                }
            }
            val file = File(dataDir(context), fileName)
            file.writeText(content, Charsets.UTF_8)
            file.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    fun saveChaptersText(context: Context, title: String, content: String): String? =
        saveDocumentText(context, title, "chapters.txt", "text/plain", content)

    fun saveSrtText(context: Context, title: String, content: String): String? =
        saveDocumentText(context, title, "subtitles.srt", "application/x-subrip", content)

    fun shareVideo(context: Context, uriString: String, title: String) {
        val uri = Uri.parse(uriString)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "video/mp4"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_TEXT, title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val chooser = Intent.createChooser(intent, "مشاركة الحصة").apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(chooser)
    }

    fun openVideo(context: Context, uriString: String) {
        val uri = Uri.parse(uriString)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "video/mp4")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    fun deleteExport(context: Context, uriString: String): Boolean {
        return try {
            val uri = Uri.parse(uriString)
            if (uri.scheme == "content") {
                context.contentResolver.delete(uri, null, null) > 0
            } else {
                File(uri.path ?: return false).delete()
            }
        } catch (_: Exception) {
            false
        }
    }
}
