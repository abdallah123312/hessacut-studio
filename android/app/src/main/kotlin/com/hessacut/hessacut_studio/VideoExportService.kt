package com.hessacut.hessacut_studio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.annotation.OptIn
import androidx.core.app.NotificationCompat
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.common.util.UnstableApi
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.google.common.collect.ImmutableList
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import kotlin.math.abs

@OptIn(UnstableApi::class)
class VideoExportService : Service() {

    companion object {
        const val CHANNEL_ID = "hessacut_export_channel"
        const val NOTIFICATION_ID = 4107
        const val ACTION_START = "com.hessacut.action.START_EXPORT"
        const val ACTION_CANCEL = "com.hessacut.action.CANCEL_EXPORT"
        const val EXTRA_PAYLOAD_JSON = "payload_json"

        @Volatile
        var listener: ((Map<String, Any?>) -> Unit)? = null

        @Volatile
        var isRunning: Boolean = false

        @Volatile
        var lastEvent: Map<String, Any?>? = null

        fun startExport(context: Context, payloadJson: String) {
            val intent = Intent(context, VideoExportService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_PAYLOAD_JSON, payloadJson)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun cancelExport(context: Context) {
            val intent = Intent(context, VideoExportService::class.java).apply {
                action = ACTION_CANCEL
            }
            context.startService(intent)
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var transformer: Transformer? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var progressRunnable: Runnable? = null
    private var currentOutputFile: File? = null
    private var currentMusicPcmFile: File? = null
    private var currentTitle: String = "حصة ممنتجة"
    private var currentChaptersText: String = ""
    private var currentSrtText: String = ""
    private var originalDurationMs: Long = 0L
    private var estimatedFinalDurationMs: Long = 0L
    private var exportStartMs: Long = 0L
    private var isCancelled = false

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_CANCEL -> {
                handleCancel()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val jsonStr = intent.getStringExtra(EXTRA_PAYLOAD_JSON)
                if (jsonStr.isNullOrBlank()) {
                    emitEvent(mapOf("type" to "exportError", "message" to "بيانات التصدير غير مكتملة"))
                    stopSelf()
                    return START_NOT_STICKY
                }
                if (isRunning) {
                    emitEvent(mapOf("type" to "exportError", "message" to "يوجد تصدير قيد التشغيل بالفعل"))
                    return START_NOT_STICKY
                }
                beginExport(jsonStr)
            }
        }
        return START_NOT_STICKY
    }

    private fun beginExport(payloadJson: String) {
        isRunning = true
        isCancelled = false
        exportStartMs = System.currentTimeMillis()

        val nm = getSystemService(NotificationManager::class.java)
        startForeground(NOTIFICATION_ID, buildNotification("جاري تجهيز الحصة للتصدير...", 2))
        acquireWakeLock()

        Thread {
            try {
                val root = JSONObject(payloadJson)
                val videoUriStr = root.getString("videoUri")
                val videoUri = Uri.parse(videoUriStr)
                currentTitle = root.optString("title", "حصة ممنتجة").ifBlank { "حصة ممنتجة" }
                currentChaptersText = root.optString("chaptersText", "")
                currentSrtText = root.optString("srtText", "")
                originalDurationMs = root.optLong("originalDurationMs", 0L)
                val srcWidth = root.optInt("videoWidth", 1280).coerceAtLeast(360)
                val srcHeight = root.optInt("videoHeight", 720).coerceAtLeast(360)
                val sampleRate = root.optInt("sampleRate", 48000).coerceIn(8000, 48000)

                val targetHeight = root.optInt("targetHeight", 0) // 0 = original, 720, 1080
                val videoBitrate = root.optInt("videoBitrate", 0)
                val aspectRatio = root.optString("aspectRatio", "original")
                val cropMode = root.optString("cropMode", "fit")
                val playbackSpeed = root.optDouble("playbackSpeed", 1.0).toFloat().coerceIn(0.5f, 2.5f)
                val dipToBlackMs = root.optLong("dipToBlackMs", 0L).coerceIn(0L, 2000L)

                val outDims = computeTargetDimensions(srcWidth, srcHeight, targetHeight, aspectRatio)
                val shouldScale = targetHeight > 0 || aspectRatio != "original"

                val colorConfig = ColorEnhanceConfig.fromMap(root.optJSONObject("color")?.toMap())
                val audioConfig = AudioEnhanceConfig.fromMap(root.optJSONObject("audio")?.toMap())
                val brandingConfig = BrandingConfig.fromMap(root.optJSONObject("branding")?.toMap())
                val blurRegions = BlurRegionConfig.fromList(root.optJSONArray("blurRegions")?.toList())

                val subsObj = root.optJSONObject("subtitles")
                val burnSubs = subsObj != null && subsObj.optBoolean("enabled", false) && subsObj.optBoolean("burnIn", true)
                val subScale = subsObj?.optDouble("fontSizeScale", 1.0)?.toFloat() ?: 1.0f
                val subCues = if (burnSubs) SubtitleCueConfig.fromList(subsObj?.optJSONArray("cues")?.toList()) else emptyList()

                val keepSegments = parseSegments(root.optJSONArray("keepSegments"))
                val mainPreSpeedMs = if (keepSegments.isNotEmpty()) {
                    keepSegments.sumOf { (it.second - it.first).coerceAtLeast(0L) }
                } else {
                    originalDurationMs
                }
                val mainPostSpeedMs = (mainPreSpeedMs / playbackSpeed).toLong().coerceAtLeast(100L)
                estimatedFinalDurationMs = mainPostSpeedMs

                val exportCacheDir = File(cacheDir, "exports").apply { mkdirs() }
                val tempOut = File(exportCacheDir, "hessacut_${System.currentTimeMillis()}.mp4")
                currentOutputFile = tempOut

                // Optional background music decoding (streaming PCM16 file)
                val musicObj = root.optJSONObject("music")
                val musicEnabled = musicObj != null && musicObj.optBoolean("enabled", false)
                val musicUriStr = musicObj?.optString("audioUri", "").orEmpty()
                val musicVolume = if (musicEnabled) musicObj?.optDouble("volume", 0.22) ?: 0.22 else 0.0
                val musicDucking = musicObj?.optDouble("duckingStrength", 0.72) ?: 0.72
                var decodedMusic: File? = null
                if (musicEnabled && musicUriStr.isNotBlank() && musicVolume > 0.005) {
                    emitAndNotify("جاري تجهيز الخلفية الصوتية (Auto-Ducking)...", 4, nm)
                    try {
                        val pcmFile = File(exportCacheDir, "bgm_${System.currentTimeMillis()}.pcm")
                        decodedMusic = BackgroundMusicDecoder.decodeToMonoPcm16(
                            this, Uri.parse(musicUriStr), sampleRate, pcmFile
                        )
                        currentMusicPcmFile = decodedMusic
                    } catch (_: Exception) {
                        decodedMusic = null
                    }
                }

                emitAndNotify("جاري تجهيز الهوية البصرية والإنترو...", 7, nm)

                val sequenceItems = mutableListOf<EditedMediaItem>()
                val colorEffects = LectureEffects.buildColorEffects(
                    cfg = colorConfig,
                    blurRegions = blurRegions,
                    dipToBlackMs = dipToBlackMs,
                    totalDurationMs = mainPostSpeedMs,
                )
                val presentationEffect = LectureEffects.buildPresentationEffect(
                    outDims.first, outDims.second, shouldScale, cropMode
                )
                val overlayEffect = OverlayBuilder.buildOverlayEffect(
                    context = this,
                    cfg = brandingConfig,
                    videoWidth = outDims.first,
                    videoHeight = outDims.second,
                    forPreview = false,
                    subtitles = subCues,
                    subtitleScale = subScale,
                )

                val mainAudioProcessors = mutableListOf<AudioProcessor>()
                val mainVideoEffects = mutableListOf<Effect>()

                if (presentationEffect != null) mainVideoEffects.add(presentationEffect)
                mainVideoEffects.addAll(colorEffects)
                if (overlayEffect != null) mainVideoEffects.add(overlayEffect)

                // Speed change (preserves natural pitch!)
                if (abs(playbackSpeed - 1.0f) > 0.02f) {
                    val speedProvider = object : SpeedProvider {
                        override fun getSpeed(timeUs: Long): Float = playbackSpeed
                        override fun getNextSpeedChangeTimeUs(timeUs: Long): Long = C.TIME_UNSET
                    }
                    val speedPair = Effects.createExperimentalSpeedChangingEffect(speedProvider)
                    mainAudioProcessors.add(speedPair.first)
                    mainVideoEffects.add(speedPair.second)
                }

                if (LectureAudioProcessor.hasAnyAudioEffect(audioConfig, decodedMusic != null)) {
                    mainAudioProcessors.add(
                        LectureAudioProcessor(
                            config = audioConfig,
                            totalDurationMs = mainPostSpeedMs,
                            musicPcmFile = decodedMusic,
                            musicVolume = musicVolume,
                            musicDuckingStrength = musicDucking,
                        )
                    )
                }

                val cardVideoEffects = mutableListOf<Effect>()
                if (presentationEffect != null) cardVideoEffects.add(presentationEffect)

                val mainEffects = Effects(
                    ImmutableList.copyOf(mainAudioProcessors),
                    ImmutableList.copyOf(mainVideoEffects),
                )

                // Optional Intro
                val introClipUri = brandingConfig.introClipUri
                if (!introClipUri.isNullOrBlank()) {
                    val introItem = MediaItem.fromUri(Uri.parse(introClipUri))
                    sequenceItems.add(
                        EditedMediaItem.Builder(introItem)
                            .setEffects(Effects(ImmutableList.of(), ImmutableList.copyOf(cardVideoEffects)))
                            .build()
                    )
                } else if (brandingConfig.autoIntroEnabled) {
                    val introFile = File(exportCacheDir, "intro_card_${System.currentTimeMillis()}.jpg")
                    OverlayBuilder.generateIntroCard(brandingConfig, outDims.first, outDims.second, introFile)
                    val durMs = brandingConfig.autoIntroDurationMs.coerceIn(2000L, 10_000L)
                    val introMedia = MediaItem.Builder()
                        .setUri(Uri.fromFile(introFile))
                        .setImageDurationMs(durMs)
                        .build()
                    sequenceItems.add(
                        EditedMediaItem.Builder(introMedia)
                            .setFrameRate(30)
                            .setEffects(Effects(ImmutableList.of(), ImmutableList.copyOf(cardVideoEffects)))
                            .build()
                    )
                    estimatedFinalDurationMs += durMs
                }

                // Main Lesson (full video OR consolidated cut/trim segments)
                if (keepSegments.isEmpty()) {
                    sequenceItems.add(
                        EditedMediaItem.Builder(MediaItem.fromUri(videoUri))
                            .setEffects(mainEffects)
                            .build()
                    )
                } else {
                    for ((startMs, endMs) in keepSegments) {
                        if (endMs <= startMs + 120L) continue
                        val clipped = MediaItem.Builder()
                            .setUri(videoUri)
                            .setClippingConfiguration(
                                MediaItem.ClippingConfiguration.Builder()
                                    .setStartPositionMs(startMs)
                                    .setEndPositionMs(endMs)
                                    .build()
                            )
                            .build()
                        sequenceItems.add(
                            EditedMediaItem.Builder(clipped)
                                .setEffects(mainEffects)
                                .build()
                        )
                    }
                }

                // Optional Outro
                val outroClipUri = brandingConfig.outroClipUri
                if (!outroClipUri.isNullOrBlank()) {
                    val outroItem = MediaItem.fromUri(Uri.parse(outroClipUri))
                    sequenceItems.add(
                        EditedMediaItem.Builder(outroItem)
                            .setEffects(Effects(ImmutableList.of(), ImmutableList.copyOf(cardVideoEffects)))
                            .build()
                    )
                } else if (brandingConfig.autoOutroEnabled) {
                    val outroFile = File(exportCacheDir, "outro_card_${System.currentTimeMillis()}.jpg")
                    OverlayBuilder.generateOutroCard(brandingConfig, outDims.first, outDims.second, outroFile)
                    val durMs = brandingConfig.autoOutroDurationMs.coerceIn(2000L, 10_000L)
                    val outroMedia = MediaItem.Builder()
                        .setUri(Uri.fromFile(outroFile))
                        .setImageDurationMs(durMs)
                        .build()
                    sequenceItems.add(
                        EditedMediaItem.Builder(outroMedia)
                            .setFrameRate(30)
                            .setEffects(Effects(ImmutableList.of(), ImmutableList.copyOf(cardVideoEffects)))
                            .build()
                    )
                    estimatedFinalDurationMs += durMs
                }

                if (isCancelled) {
                    finishService()
                    return@Thread
                }

                val hasOnlyVideo = sequenceItems.size == 1 && !root.optBoolean("hasAudio", true)
                val sequence = EditedMediaItemSequence.Builder(sequenceItems).build()
                val composition = Composition.Builder(ImmutableList.of(sequence))
                    .experimentalSetForceAudioTrack(!hasOnlyVideo)
                    .build()

                mainHandler.post {
                    try {
                        val tBuilder = Transformer.Builder(this@VideoExportService)
                            .setVideoMimeType(MimeTypes.VIDEO_H264)
                            .setAudioMimeType(MimeTypes.AUDIO_AAC)
                            .addListener(object : Transformer.Listener {
                                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                                    stopProgressPolling()
                                    handleExportCompleted(tempOut, exportResult)
                                }

                                override fun onError(
                                    composition: Composition,
                                    exportResult: ExportResult,
                                    exportException: ExportException,
                                ) {
                                    stopProgressPolling()
                                    cleanupTempFiles()
                                    if (!isCancelled) {
                                        val msg = exportException.localizedMessage
                                            ?: "حدث خطأ أثناء معالجة الفيديو (${exportException.errorCodeName})"
                                        emitEvent(
                                            mapOf(
                                                "type" to "exportError",
                                                "message" to msg,
                                            )
                                        )
                                    }
                                    finishService()
                                }
                            })

                        if (videoBitrate > 0) {
                            tBuilder.setEncoderFactory(
                                androidx.media3.transformer.DefaultEncoderFactory.Builder(this@VideoExportService)
                                    .setRequestedVideoEncoderSettings(
                                        androidx.media3.transformer.VideoEncoderSettings.Builder()
                                            .setBitrate(videoBitrate)
                                            .build()
                                    )
                                    .build()
                            )
                        }

                        transformer = tBuilder.build()
                        transformer?.start(composition, tempOut.absolutePath)
                        startProgressPolling(nm)
                    } catch (e: Exception) {
                        stopProgressPolling()
                        cleanupTempFiles()
                        emitEvent(
                            mapOf(
                                "type" to "exportError",
                                "message" to (e.localizedMessage ?: "تعذر بدء محرك التصدير"),
                            )
                        )
                        finishService()
                    }
                }
            } catch (e: Exception) {
                cleanupTempFiles()
                emitEvent(
                    mapOf(
                        "type" to "exportError",
                        "message" to (e.localizedMessage ?: "تعذر تجهيز ملف الحصة للتصدير"),
                    )
                )
                finishService()
            }
        }.start()
    }

    private fun handleExportCompleted(tempFile: File, exportResult: ExportResult) {
        val nm = getSystemService(NotificationManager::class.java)
        emitAndNotify("جاري حفظ الفيديو في المعرض...", 97, nm)
        Thread {
            try {
                val saved = StorageRepository.saveVideoToGallery(this, tempFile, currentTitle)
                val chaptersUri = StorageRepository.saveChaptersText(this, currentTitle, currentChaptersText)
                val srtUri = StorageRepository.saveSrtText(this, currentTitle, currentSrtText)
                val elapsedSec = ((System.currentTimeMillis() - exportStartMs) / 1000L).coerceAtLeast(1L)

                emitEvent(
                    mapOf(
                        "type" to "exportComplete",
                        "uri" to saved["uri"],
                        "displayName" to saved["displayName"],
                        "folder" to saved["folder"],
                        "sizeBytes" to saved["sizeBytes"],
                        "chaptersUri" to chaptersUri,
                        "srtUri" to srtUri,
                        "durationMs" to (exportResult.durationMs.takeIf { it > 0 } ?: estimatedFinalDurationMs),
                        "originalDurationMs" to originalDurationMs,
                        "elapsedSeconds" to elapsedSec,
                    )
                )
                nm.notify(
                    NOTIFICATION_ID,
                    buildCompletedNotification("تم تصدير «$currentTitle» بنجاح", "تم الحفظ في المعرض (Movies/HessaCut)")
                )
            } catch (e: Exception) {
                emitEvent(
                    mapOf(
                        "type" to "exportError",
                        "message" to (e.localizedMessage ?: "تمت المعالجة لكن تعذر الحفظ في المعرض"),
                    )
                )
            } finally {
                cleanupTempFiles()
                finishService()
            }
        }.start()
    }

    private fun startProgressPolling(nm: NotificationManager) {
        val holder = ProgressHolder()
        progressRunnable = object : Runnable {
            override fun run() {
                val t = transformer ?: return
                val state = t.getProgress(holder)
                if (state == Transformer.PROGRESS_STATE_AVAILABLE) {
                    val pct = holder.progress.coerceIn(0, 99)
                    val elapsedSec = (System.currentTimeMillis() - exportStartMs) / 1000.0
                    val etaSec = if (pct >= 3) {
                        ((elapsedSec * (100 - pct)) / pct).toLong().coerceAtLeast(0L)
                    } else -1L
                    val stage = when {
                        pct < 12 -> "تجهيز الإنترو والمقاطع..."
                        pct < 85 -> "معالجة الفيديو والصوت والتمويه والترجمة ($pct%)"
                        else -> "دمج المخرجات النهائية ($pct%)"
                    }
                    nm.notify(NOTIFICATION_ID, buildNotification(stage, pct))
                    emitEvent(
                        mapOf(
                            "type" to "exportProgress",
                            "progress" to (pct / 100.0),
                            "percent" to pct,
                            "stage" to stage,
                            "etaSeconds" to etaSec,
                        )
                    )
                }
                mainHandler.postDelayed(this, 600L)
            }
        }
        mainHandler.postDelayed(progressRunnable!!, 400L)
    }

    private fun stopProgressPolling() {
        progressRunnable?.let { mainHandler.removeCallbacks(it) }
        progressRunnable = null
    }

    private fun handleCancel() {
        isCancelled = true
        stopProgressPolling()
        mainHandler.post {
            try { transformer?.cancel() } catch (_: Exception) {}
            cleanupTempFiles()
            emitEvent(mapOf("type" to "exportCancelled"))
            finishService()
        }
    }

    private fun cleanupTempFiles() {
        try {
            currentOutputFile?.delete()
            currentMusicPcmFile?.delete()
            File(cacheDir, "exports").listFiles()?.forEach { f ->
                if (f.name.startsWith("intro_card_") || f.name.startsWith("outro_card_") || f.name.startsWith("bgm_")) {
                    f.delete()
                }
            }
        } catch (_: Exception) {}
    }

    private fun emitAndNotify(stage: String, pct: Int, nm: NotificationManager) {
        nm.notify(NOTIFICATION_ID, buildNotification(stage, pct))
        emitEvent(
            mapOf(
                "type" to "exportProgress",
                "progress" to (pct / 100.0),
                "percent" to pct,
                "stage" to stage,
                "etaSeconds" to -1L,
            )
        )
    }

    private fun emitEvent(map: Map<String, Any?>) {
        lastEvent = map
        mainHandler.post { listener?.invoke(map) }
    }

    private fun finishService() {
        isRunning = false
        transformer = null
        releaseWakeLock()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_DETACH)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    private fun acquireWakeLock() {
        try {
            val pm = getSystemService(PowerManager::class.java)
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "HessaCut::ExportWakeLock").apply {
                acquire(3 * 60 * 60 * 1000L)
            }
        } catch (_: Exception) {}
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
        wakeLock = null
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "تصدير فيديوهات الحصص",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "إشعارات تقدم مونتاج وتصدير الحصص الطويلة"
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun buildNotification(stage: String, percent: Int): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val openPi = PendingIntent.getActivity(
            this, 0, openIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val cancelIntent = Intent(this, VideoExportService::class.java).apply { action = ACTION_CANCEL }
        val cancelPi = PendingIntent.getService(
            this, 1, cancelIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("مونتاج الحصة • $currentTitle")
            .setContentText(stage)
            .setProgress(100, percent.coerceIn(0, 100), false)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPi)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "إلغاء", cancelPi)
            .build()
    }

    private fun buildCompletedNotification(title: String, body: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val openPi = PendingIntent.getActivity(
            this, 2, openIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setContentIntent(openPi)
            .build()
    }

    private fun parseSegments(arr: JSONArray?): List<Pair<Long, Long>> {
        if (arr == null || arr.length() == 0) return emptyList()
        val list = mutableListOf<Pair<Long, Long>>()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val start = obj.optLong("startMs", -1L)
            val end = obj.optLong("endMs", -1L)
            if (start >= 0L && end > start + 100L) {
                list.add(start to end)
            }
        }
        return list
    }

    private fun computeTargetDimensions(
        srcW: Int,
        srcH: Int,
        targetHeight: Int,
        aspectRatio: String,
    ): Pair<Int, Int> {
        val baseSize = if (targetHeight > 0) targetHeight else minOf(srcW, srcH).coerceIn(480, 1080)
        return when (aspectRatio) {
            "9:16" -> {
                val w = ensureEven(if (targetHeight >= 1080) 1080 else 720)
                val h = ensureEven((w * 16) / 9)
                w to h
            }
            "16:9" -> {
                val h = ensureEven(if (targetHeight >= 1080) 1080 else 720)
                val w = ensureEven((h * 16) / 9)
                w to h
            }
            "1:1" -> {
                val s = ensureEven(baseSize.coerceIn(720, 1080))
                s to s
            }
            else -> {
                if (targetHeight <= 0) return ensureEven(srcW) to ensureEven(srcH)
                val isPortrait = srcH > srcW
                val aspect = srcW.toDouble() / srcH.toDouble()
                if (isPortrait) {
                    val w = ensureEven(targetHeight)
                    val h = ensureEven((w / aspect).toInt())
                    w to h
                } else {
                    val h = ensureEven(targetHeight)
                    val w = ensureEven((h * aspect).toInt())
                    w to h
                }
            }
        }
    }

    private fun ensureEven(v: Int): Int = if (v % 2 == 0) v else (v - 1).coerceAtLeast(2)

    private fun JSONObject?.toMap(): Map<String, Any?>? {
        if (this == null) return null
        val map = mutableMapOf<String, Any?>()
        val keys = keys()
        while (keys.hasNext()) {
            val k = keys.next()
            val v = opt(k)
            map[k] = when (v) {
                JSONObject.NULL -> null
                is JSONObject -> v.toMap()
                is JSONArray -> v.toList()
                else -> v
            }
        }
        return map
    }

    private fun JSONArray?.toList(): List<Any?> {
        if (this == null) return emptyList()
        val list = mutableListOf<Any?>()
        for (i in 0 until length()) {
            val v = opt(i)
            list.add(
                when (v) {
                    JSONObject.NULL -> null
                    is JSONObject -> v.toMap()
                    is JSONArray -> v.toList()
                    else -> v
                }
            )
        }
        return list
    }
}
