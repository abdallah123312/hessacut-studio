package com.hessacut.hessacut_studio

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    companion object {
        private const val METHOD_CHANNEL = "hessacut/engine"
        private const val EVENT_CHANNEL = "hessacut/events"
        private const val REQ_PICK_MEDIA = 7101
        private const val REQ_NOTIF_PERM = 7102
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var eventSink: EventChannel.EventSink? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPickType: String = "video"
    private var analysisThread: Thread? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestNotificationPermissionIfNeeded()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Register native live preview PlatformView
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "hessacut/video_preview",
            LecturePreviewViewFactory(flutterEngine.dartExecutor.binaryMessenger),
        )

        // Stream background progress events (silence analysis + video export)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    VideoExportService.listener = { map -> sendEvent(map) }
                    // Replay last state if export is currently running
                    if (VideoExportService.isRunning) {
                        VideoExportService.lastEvent?.let { sendEvent(it) }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    VideoExportService.listener = null
                }
            })

        // Core native bridge
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickVideo" -> {
                        launchDocumentPicker("video/*", "video", result)
                    }
                    "pickImage" -> {
                        launchDocumentPicker("image/*", "image", result)
                    }
                    "pickAudio" -> {
                        launchDocumentPicker("audio/*", "audio", result)
                    }
                    "pickSrt" -> {
                        launchDocumentPicker("*/*", "srt", result)
                    }
                    "getStorageInfo" -> {
                        result.success(StorageRepository.getStorageInfo(this))
                    }
                    "saveSrtText" -> {
                        val title = call.argument<String>("title") ?: "subtitles"
                        val content = call.argument<String>("content") ?: ""
                        result.success(StorageRepository.saveSrtText(this, title, content))
                    }
                    "inspectVideo" -> {
                        val uriStr = call.argument<String>("uri")
                        if (uriStr.isNullOrBlank()) {
                            result.error("INVALID_URI", "مسار الفيديو غير صالح", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val meta = MediaMetadataHelper.inspectVideo(this, Uri.parse(uriStr), cacheDir)
                                mainHandler.post { result.success(meta) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("INSPECT_FAILED", e.localizedMessage ?: "تعذر قراءة بيانات الفيديو", null)
                                }
                            }
                        }.start()
                    }
                    "analyzeAudio" -> {
                        val uriStr = call.argument<String>("uri")
                        val frameMs = call.argument<Number>("frameMs")?.toInt() ?: 100
                        val buckets = call.argument<Number>("waveformBuckets")?.toInt() ?: 360
                        if (uriStr.isNullOrBlank()) {
                            result.error("INVALID_URI", "مسار الفيديو غير صالح", null)
                            return@setMethodCallHandler
                        }
                        analysisThread?.interrupt()
                        AudioSilenceAnalyzer.cancel()
                        analysisThread = Thread {
                            try {
                                val res = AudioSilenceAnalyzer.analyze(
                                    context = applicationContext,
                                    uri = Uri.parse(uriStr),
                                    frameMs = frameMs,
                                    waveformBuckets = buckets,
                                    onProgress = { progress, stage ->
                                        sendEvent(
                                            mapOf(
                                                "type" to "analysisProgress",
                                                "progress" to progress,
                                                "stage" to stage,
                                            )
                                        )
                                    },
                                )
                                mainHandler.post { result.success(res.toMap()) }
                            } catch (e: InterruptedException) {
                                mainHandler.post {
                                    result.error("CANCELLED", e.message ?: "تم الإلغاء", null)
                                }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("ANALYSIS_FAILED", e.localizedMessage ?: "تعذر تحليل الصوت", null)
                                }
                            }
                        }.also { it.start() }
                    }
                    "cancelAudioAnalysis" -> {
                        AudioSilenceAnalyzer.cancel()
                        result.success(true)
                    }
                    "previewTitleCard" -> {
                        @Suppress("UNCHECKED_CAST")
                        val brandingMap = call.argument<Map<String, Any?>>("branding")
                        val kind = call.argument<String>("kind") ?: "intro"
                        val cfg = BrandingConfig.fromMap(brandingMap)
                        Thread {
                            try {
                                val dir = File(cacheDir, "card_previews").apply { mkdirs() }
                                val outFile = File(dir, "${kind}_${System.currentTimeMillis()}.jpg")
                                if (kind == "outro") {
                                    OverlayBuilder.generateOutroCard(cfg, 1280, 720, outFile)
                                } else {
                                    OverlayBuilder.generateIntroCard(cfg, 1280, 720, outFile)
                                }
                                mainHandler.post { result.success(outFile.absolutePath) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("CARD_FAILED", e.localizedMessage ?: "تعذر إنشاء البطاقة", null)
                                }
                            }
                        }.start()
                    }
                    "startExport" -> {
                        val payloadJson = call.argument<String>("payloadJson")
                        if (payloadJson.isNullOrBlank()) {
                            result.error("INVALID_PAYLOAD", "بيانات التصدير غير صالحة", null)
                            return@setMethodCallHandler
                        }
                        requestNotificationPermissionIfNeeded()
                        VideoExportService.listener = { map -> sendEvent(map) }
                        VideoExportService.startExport(this, payloadJson)
                        result.success(true)
                    }
                    "cancelExport" -> {
                        VideoExportService.cancelExport(this)
                        result.success(true)
                    }
                    "isExportRunning" -> {
                        result.success(VideoExportService.isRunning)
                    }
                    "readStore" -> {
                        val key = call.argument<String>("key") ?: "default"
                        result.success(StorageRepository.readJsonFile(this, key))
                    }
                    "writeStore" -> {
                        val key = call.argument<String>("key") ?: "default"
                        val content = call.argument<String>("content") ?: "[]"
                        StorageRepository.writeJsonFile(this, key, content)
                        result.success(true)
                    }
                    "shareVideo" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        val title = call.argument<String>("title") ?: "حصة ممنتجة"
                        try {
                            StorageRepository.shareVideo(this, uri, title)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SHARE_FAILED", e.localizedMessage, null)
                        }
                    }
                    "openVideo" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        try {
                            StorageRepository.openVideo(this, uri)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_FAILED", e.localizedMessage, null)
                        }
                    }
                    "deleteExport" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        result.success(StorageRepository.deleteExport(this, uri))
                    }
                    "saveChaptersText" -> {
                        val title = call.argument<String>("title") ?: "chapters"
                        val content = call.argument<String>("content") ?: ""
                        result.success(StorageRepository.saveChaptersText(this, title, content))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun launchDocumentPicker(mimeType: String, kind: String, result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            pendingPickResult?.error("BUSY", "يوجد اختيار ملف مفتوح بالفعل", null)
        }
        pendingPickResult = result
        pendingPickType = kind
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, REQ_PICK_MEDIA)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_MEDIA) {
            val cb = pendingPickResult
            val kind = pendingPickType
            pendingPickResult = null
            if (cb == null) return

            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) {
                cb.success(null)
                return
            }

            // Persist URI permission so 1-2 hour projects remain accessible across restarts
            try {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: Exception) {
            }

            if (kind == "video") {
                Thread {
                    val meta = MediaMetadataHelper.inspectVideo(this, uri, cacheDir)
                    mainHandler.post { cb.success(meta) }
                }.start()
            } else if (kind == "srt") {
                Thread {
                    val content = try {
                        StorageRepository.readTextFromUri(this, uri)
                    } catch (_: Exception) {
                        ""
                    }
                    val name = MediaMetadataHelper.queryDisplayName(this, uri) ?: "subtitles.srt"
                    mainHandler.post {
                        cb.success(mapOf("uri" to uri.toString(), "displayName" to name, "content" to content))
                    }
                }.start()
            } else {
                cb.success(
                    mapOf(
                        "uri" to uri.toString(),
                        "displayName" to (MediaMetadataHelper.queryDisplayName(this, uri) ?: if (kind == "audio") "music.mp3" else "image.png"),
                    )
                )
            }
        }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this, Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                ActivityCompat.requestPermissions(
                    this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF_PERM
                )
            }
        }
    }

    private fun sendEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }
}
