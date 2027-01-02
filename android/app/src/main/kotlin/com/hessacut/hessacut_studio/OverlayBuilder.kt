package com.hessacut.hessacut_studio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.net.Uri
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.OverlaySettings
import androidx.media3.effect.TextureOverlay
import com.google.common.collect.ImmutableList
import java.io.File
import java.io.FileOutputStream

data class BrandingConfig(
    val autoIntroEnabled: Boolean = false,
    val autoIntroDurationMs: Long = 3500L,
    val autoOutroEnabled: Boolean = false,
    val autoOutroDurationMs: Long = 4000L,
    val introClipUri: String? = null,
    val outroClipUri: String? = null,
    val teacherName: String = "",
    val subjectName: String = "",
    val lessonTitle: String = "",
    val episodeBadge: String = "",
    val outroMessage: String = "شكراً لمتابعتكم • بالتوفيق في دراستكم",
    val outroSubtext: String = "لا تنسَ الاشتراك وتفعيل الجرس ليصلك كل جديد",
    val accentColorHex: String = "#14B8A6",
    val logoUri: String? = null,
    val logoCorner: String = "topLeft", // topLeft, topRight, bottomLeft, bottomRight
    val logoScale: Float = 0.14f,       // 0.06 .. 0.30
    val logoOpacity: Float = 0.85f,     // 0.15 .. 1.0
    val lowerThirdEnabled: Boolean = false,
    val lowerThirdStyle: String = "glass", // glass, accentBar, minimalPill
    val lowerThirdDurationMs: Long = 7000L,
) {
    companion object {
        fun fromMap(map: Map<String, Any?>?): BrandingConfig {
            if (map == null) return BrandingConfig()
            return BrandingConfig(
                autoIntroEnabled = map["autoIntroEnabled"] as? Boolean ?: false,
                autoIntroDurationMs = (map["autoIntroDurationMs"] as? Number)?.toLong() ?: 3500L,
                autoOutroEnabled = map["autoOutroEnabled"] as? Boolean ?: false,
                autoOutroDurationMs = (map["autoOutroDurationMs"] as? Number)?.toLong() ?: 4000L,
                introClipUri = (map["introClipUri"] as? String)?.takeIf { it.isNotBlank() },
                outroClipUri = (map["outroClipUri"] as? String)?.takeIf { it.isNotBlank() },
                teacherName = (map["teacherName"] as? String) ?: "",
                subjectName = (map["subjectName"] as? String) ?: "",
                lessonTitle = (map["lessonTitle"] as? String) ?: "",
                episodeBadge = (map["episodeBadge"] as? String) ?: "",
                outroMessage = (map["outroMessage"] as? String)?.takeIf { it.isNotBlank() }
                    ?: "شكراً لمتابعتكم • بالتوفيق في دراستكم",
                outroSubtext = (map["outroSubtext"] as? String)?.takeIf { it.isNotBlank() }
                    ?: "لا تنسَ الاشتراك وتفعيل الجرس ليصلك كل جديد",
                accentColorHex = (map["accentColorHex"] as? String)?.takeIf { it.isNotBlank() } ?: "#14B8A6",
                logoUri = (map["logoUri"] as? String)?.takeIf { it.isNotBlank() },
                logoCorner = (map["logoCorner"] as? String) ?: "topLeft",
                logoScale = (map["logoScale"] as? Number)?.toFloat() ?: 0.14f,
                logoOpacity = (map["logoOpacity"] as? Number)?.toFloat() ?: 0.85f,
                lowerThirdEnabled = map["lowerThirdEnabled"] as? Boolean ?: false,
                lowerThirdStyle = (map["lowerThirdStyle"] as? String) ?: "glass",
                lowerThirdDurationMs = (map["lowerThirdDurationMs"] as? Number)?.toLong() ?: 7000L,
            )
        }
    }
}

data class SubtitleCueConfig(
    val startMs: Long,
    val endMs: Long,
    val text: String,
) {
    companion object {
        fun fromList(list: List<*>?): List<SubtitleCueConfig> {
            if (list == null) return emptyList()
            val out = mutableListOf<SubtitleCueConfig>()
            for (item in list) {
                val map = item as? Map<*, *> ?: continue
                val start = (map["startMs"] as? Number)?.toLong() ?: continue
                val end = (map["endMs"] as? Number)?.toLong() ?: continue
                val text = (map["text"] as? String)?.trim().orEmpty()
                if (end > start && text.isNotEmpty()) {
                    out.add(SubtitleCueConfig(start, end, text))
                }
            }
            return out.sortedBy { it.startMs }
        }
    }
}

@OptIn(UnstableApi::class)
object OverlayBuilder {

    private fun parseAccent(hex: String): Int {
        return try {
            Color.parseColor(hex)
        } catch (_: Exception) {
            Color.parseColor("#14B8A6")
        }
    }

    /**
     * Generates a sleek, broadcast-quality Arabic RTL Intro Title Card image
     * saved to cacheDir so Media3 can use it directly as an intro clip.
     */
    fun generateIntroCard(
        cfg: BrandingConfig,
        width: Int,
        height: Int,
        outFile: File,
    ): File {
        val w = width.coerceIn(640, 1920)
        val h = height.coerceIn(360, 1920)
        val isPortrait = h > w
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val accent = parseAccent(cfg.accentColorHex)

        drawStudioBackground(canvas, w, h, accent)

        val unit = minOf(w, h).toFloat()
        val pad = unit * 0.085f
        val centerX = w / 2f

        // Top subtle badge (episode / subject)
        val badgeText = listOf(cfg.subjectName.trim(), cfg.episodeBadge.trim())
            .filter { it.isNotEmpty() }
            .joinToString("  •  ")
            .ifEmpty { "درس تعليمي متكامل" }

        val badgePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = accent
            textSize = unit * 0.040f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val badgeWidth = badgePaint.measureText(badgeText) + unit * 0.09f
        val badgeHeight = unit * 0.085f
        val badgeTop = if (isPortrait) h * 0.31f else h * 0.24f
        val badgeRect = RectF(centerX - badgeWidth / 2f, badgeTop, centerX + badgeWidth / 2f, badgeTop + badgeHeight)
        val pillBg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(38, Color.red(accent), Color.green(accent), Color.blue(accent))
        }
        val pillStroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(135, Color.red(accent), Color.green(accent), Color.blue(accent))
            style = Paint.Style.STROKE
            strokeWidth = (unit * 0.003f).coerceAtLeast(2f)
        }
        canvas.drawRoundRect(badgeRect, badgeHeight / 2f, badgeHeight / 2f, pillBg)
        canvas.drawRoundRect(badgeRect, badgeHeight / 2f, badgeHeight / 2f, pillStroke)
        val fm = badgePaint.fontMetrics
        val badgeTextY = badgeRect.centerY() - (fm.ascent + fm.descent) / 2f
        val badgeX = centerX - badgePaint.measureText(badgeText) / 2f
        canvas.drawText(badgeText, badgeX, badgeTextY, badgePaint)

        // Main Lesson Title (RTL StaticLayout)
        val title = cfg.lessonTitle.trim().ifEmpty { "ملخص وشرح الحصة" }
        val titlePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = unit * (if (isPortrait) 0.082f else 0.095f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setShadowLayer(unit * 0.02f, 0f, unit * 0.006f, Color.argb(160, 0, 0, 0))
        }
        val maxTextW = (w - pad * 2f).toInt().coerceAtLeast(200)
        val titleLayout = StaticLayout.Builder.obtain(title, 0, title.length, titlePaint, maxTextW)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setLineSpacing(0f, 1.15f)
            .setMaxLines(3)
            .build()

        val titleTop = badgeRect.bottom + unit * 0.065f
        canvas.save()
        canvas.translate(pad, titleTop)
        titleLayout.draw(canvas)
        canvas.restore()

        // Accent divider line
        val dividerY = titleTop + titleLayout.height + unit * 0.055f
        val dividerW = unit * 0.22f
        val dividerPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                centerX - dividerW / 2f, dividerY,
                centerX + dividerW / 2f, dividerY,
                intArrayOf(Color.TRANSPARENT, accent, Color.parseColor("#F59E0B"), Color.TRANSPARENT),
                floatArrayOf(0f, 0.3f, 0.7f, 1f),
                Shader.TileMode.CLAMP
            )
            strokeWidth = (unit * 0.008f).coerceAtLeast(4f)
            strokeCap = Paint.Cap.ROUND
        }
        canvas.drawLine(centerX - dividerW / 2f, dividerY, centerX + dividerW / 2f, dividerY, dividerPaint)

        // Teacher Name
        val teacher = cfg.teacherName.trim().ifEmpty { "تقديم فريق التدريس" }
        val teacherPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#CBD5E1")
            textSize = unit * 0.052f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.NORMAL)
        }
        val teacherLayout = StaticLayout.Builder.obtain(teacher, 0, teacher.length, teacherPaint, maxTextW)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setMaxLines(1)
            .build()
        canvas.save()
        canvas.translate(pad, dividerY + unit * 0.048f)
        teacherLayout.draw(canvas)
        canvas.restore()

        saveBitmapJpeg(bmp, outFile)
        bmp.recycle()
        return outFile
    }

    /**
     * Generates a polished Arabic RTL Outro Card.
     */
    fun generateOutroCard(
        cfg: BrandingConfig,
        width: Int,
        height: Int,
        outFile: File,
    ): File {
        val w = width.coerceIn(640, 1920)
        val h = height.coerceIn(360, 1920)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val accent = parseAccent(cfg.accentColorHex)

        drawStudioBackground(canvas, w, h, accent)

        val unit = minOf(w, h).toFloat()
        val pad = unit * 0.09f
        val maxTextW = (w - pad * 2f).toInt().coerceAtLeast(200)
        val centerX = w / 2f

        val mainText = cfg.outroMessage.trim()
        val mainPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = unit * 0.072f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setShadowLayer(unit * 0.015f, 0f, unit * 0.005f, Color.argb(140, 0, 0, 0))
        }
        val mainLayout = StaticLayout.Builder.obtain(mainText, 0, mainText.length, mainPaint, maxTextW)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setLineSpacing(0f, 1.2f)
            .setMaxLines(3)
            .build()

        val mainTop = (h - mainLayout.height) / 2f - unit * 0.06f
        canvas.save()
        canvas.translate(pad, mainTop)
        mainLayout.draw(canvas)
        canvas.restore()

        val subText = cfg.outroSubtext.trim()
        val subPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#CBD5E1")
            textSize = unit * 0.040f
        }
        val subLayout = StaticLayout.Builder.obtain(subText, 0, subText.length, subPaint, maxTextW)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setMaxLines(2)
            .build()
        val subTop = mainTop + mainLayout.height + unit * 0.065f
        canvas.save()
        canvas.translate(pad, subTop)
        subLayout.draw(canvas)
        canvas.restore()

        // Teacher chip at bottom
        if (cfg.teacherName.isNotBlank()) {
            val chipPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = accent
                textSize = unit * 0.036f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            }
            val label = cfg.teacherName.trim()
            val tw = chipPaint.measureText(label)
            val y = subTop + subLayout.height + unit * 0.085f
            canvas.drawText(label, centerX - tw / 2f, y, chipPaint)
        }

        // Bottom accent bar
        val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, h.toFloat(), w.toFloat(), h.toFloat(),
                intArrayOf(accent, Color.parseColor("#F59E0B"), Color.parseColor("#38BDF8")),
                null, Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(0f, h - unit * 0.018f, w.toFloat(), h.toFloat(), barPaint)

        saveBitmapJpeg(bmp, outFile)
        bmp.recycle()
        return outFile
    }

    private fun drawStudioBackground(canvas: Canvas, w: Int, h: Int, accent: Int) {
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, w.toFloat(), h.toFloat(),
                intArrayOf(Color.parseColor("#070B12"), Color.parseColor("#0F172A"), Color.parseColor("#0B242B")),
                floatArrayOf(0f, 0.55f, 1f),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), bgPaint)

        // Subtle radial glow
        val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                w * 0.78f, h * 0.22f, maxOf(w, h) * 0.55f,
                intArrayOf(Color.argb(65, Color.red(accent), Color.green(accent), Color.blue(accent)), Color.TRANSPARENT),
                null, Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), glow)

        val amberGlow = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(
                w * 0.18f, h * 0.85f, maxOf(w, h) * 0.45f,
                intArrayOf(Color.argb(42, 245, 158, 11), Color.TRANSPARENT),
                null, Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(0f, 0f, w.toFloat(), h.toFloat(), amberGlow)

        // Architectural subtle frame lines
        val gridPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(18, 255, 255, 255)
            strokeWidth = 1.5f
            style = Paint.Style.STROKE
        }
        val m = minOf(w, h) * 0.045f
        canvas.drawRoundRect(RectF(m, m, w - m, h - m), m * 0.5f, m * 0.5f, gridPaint)
    }

    /**
     * Builds the OverlayEffect containing the user's Logo/Watermark and/or Arabic Lower-Third banner.
     */
    fun buildOverlayEffect(
        context: Context,
        cfg: BrandingConfig,
        videoWidth: Int,
        videoHeight: Int,
        forPreview: Boolean = false,
        subtitles: List<SubtitleCueConfig> = emptyList(),
        subtitleScale: Float = 1.0f,
    ): OverlayEffect? {
        val overlays = mutableListOf<TextureOverlay>()

        // 1. Logo / Watermark overlay
        if (!cfg.logoUri.isNullOrBlank()) {
            loadBitmapFromUri(context, Uri.parse(cfg.logoUri), 512)?.let { rawBmp ->
                val (anchorX, anchorY) = when (cfg.logoCorner) {
                    "topRight" -> 0.91f to 0.88f
                    "bottomLeft" -> -0.91f to -0.84f
                    "bottomRight" -> 0.91f to -0.84f
                    else -> -0.91f to 0.88f // topLeft
                }
                val (frameAnchorX, frameAnchorY) = when (cfg.logoCorner) {
                    "topRight" -> 1f to 1f
                    "bottomLeft" -> -1f to -1f
                    "bottomRight" -> 1f to -1f
                    else -> -1f to 1f
                }
                val scale = cfg.logoScale.coerceIn(0.06f, 0.35f) * 2.1f
                val settings = OverlaySettings.Builder()
                    .setAlphaScale(cfg.logoOpacity.coerceIn(0.15f, 1.0f))
                    .setScale(scale, scale)
                    .setBackgroundFrameAnchor(anchorX, anchorY)
                    .setOverlayFrameAnchor(frameAnchorX, frameAnchorY)
                    .build()
                overlays.add(BitmapOverlay.createStaticBitmapOverlay(rawBmp, settings))
            }
        }

        // 2. Arabic RTL Lower-Third Title Banner
        if (cfg.lowerThirdEnabled && (cfg.teacherName.isNotBlank() || cfg.lessonTitle.isNotBlank())) {
            val bannerBmp = renderLowerThirdBitmap(cfg, videoWidth.coerceAtLeast(640))
            val showDurationUs = cfg.lowerThirdDurationMs.coerceIn(2000L, 60_000L) * 1000L
            val settings = OverlaySettings.Builder()
                .setAlphaScale(0.96f)
                .setBackgroundFrameAnchor(0.92f, -0.82f)
                .setOverlayFrameAnchor(1f, -1f)
                .build()

            if (forPreview) {
                overlays.add(BitmapOverlay.createStaticBitmapOverlay(bannerBmp, settings))
            } else {
                overlays.add(object : BitmapOverlay() {
                    private val emptyBmp = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888)
                    override fun getBitmap(presentationTimeUs: Long): Bitmap {
                        return if (presentationTimeUs <= showDurationUs) bannerBmp else emptyBmp
                    }

                    override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
                        return if (presentationTimeUs <= showDurationUs) {
                            settings
                        } else {
                            OverlaySettings.Builder().setAlphaScale(0f).build()
                        }
                    }
                })
            }
        }

        // 3. Burn-in Arabic RTL Subtitles
        if (subtitles.isNotEmpty() && !forPreview) {
            val safeW = videoWidth.coerceAtLeast(640)
            val safeH = videoHeight.coerceAtLeast(360)
            val subSettings = OverlaySettings.Builder()
                .setAlphaScale(0.98f)
                .setBackgroundFrameAnchor(0f, -0.84f)
                .setOverlayFrameAnchor(0f, -1f)
                .build()
            val hiddenSettings = OverlaySettings.Builder().setAlphaScale(0f).build()
            overlays.add(object : BitmapOverlay() {
                private val emptyBmp = Bitmap.createBitmap(2, 2, Bitmap.Config.ARGB_8888)
                private var cachedCueIndex = -1
                private var cachedBmp: Bitmap? = null

                private fun findCueIndex(timeMs: Long): Int {
                    var lo = 0
                    var hi = subtitles.size - 1
                    while (lo <= hi) {
                        val mid = (lo + hi) ushr 1
                        val c = subtitles[mid]
                        when {
                            timeMs < c.startMs -> hi = mid - 1
                            timeMs > c.endMs -> lo = mid + 1
                            else -> return mid
                        }
                    }
                    return -1
                }

                override fun getBitmap(presentationTimeUs: Long): Bitmap {
                    val idx = findCueIndex((presentationTimeUs / 1000L).coerceAtLeast(0L))
                    if (idx < 0) return emptyBmp
                    if (idx != cachedCueIndex || cachedBmp == null) {
                        cachedBmp?.recycle()
                        cachedBmp = renderSubtitleBitmap(subtitles[idx].text, safeW, safeH, subtitleScale)
                        cachedCueIndex = idx
                    }
                    return cachedBmp ?: emptyBmp
                }

                override fun getOverlaySettings(presentationTimeUs: Long): OverlaySettings {
                    val idx = findCueIndex((presentationTimeUs / 1000L).coerceAtLeast(0L))
                    return if (idx >= 0) subSettings else hiddenSettings
                }
            })
        }

        return if (overlays.isNotEmpty()) {
            OverlayEffect(ImmutableList.copyOf(overlays))
        } else {
            null
        }
    }

    private fun renderSubtitleBitmap(text: String, videoWidth: Int, videoHeight: Int, scale: Float): Bitmap {
        val unit = minOf(videoWidth, videoHeight).toFloat()
        val fontSize = (unit * 0.044f * scale.coerceIn(0.7f, 1.5f)).coerceIn(22f, 76f)
        val maxTextW = (videoWidth * 0.84f).toInt().coerceAtLeast(240)
        val tp = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = fontSize
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            setShadowLayer(4f, 0f, 2f, Color.argb(180, 0, 0, 0))
        }
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, tp, maxTextW)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setLineSpacing(0f, 1.18f)
            .setMaxLines(3)
            .build()

        var maxLineW = 0f
        for (i in 0 until layout.lineCount) {
            maxLineW = maxOf(maxLineW, layout.getLineWidth(i))
        }
        val padH = (fontSize * 0.72f).toInt().coerceAtLeast(18)
        val padV = (fontSize * 0.38f).toInt().coerceAtLeast(10)
        val bmpW = (maxLineW.toInt() + padH * 2).coerceIn(120, videoWidth)
        val bmpH = (layout.height + padV * 2).coerceIn(48, (videoHeight * 0.35f).toInt().coerceAtLeast(80))
        val bmp = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(188, 8, 12, 20)
        }
        canvas.drawRoundRect(RectF(0f, 0f, bmpW.toFloat(), bmpH.toFloat()), padV * 1.1f, padV * 1.1f, bgPaint)
        canvas.save()
        canvas.translate(((bmpW - maxTextW) / 2f), padV.toFloat())
        layout.draw(canvas)
        canvas.restore()
        return bmp
    }

    private fun renderLowerThirdBitmap(cfg: BrandingConfig, targetVideoWidth: Int): Bitmap {
        val accent = parseAccent(cfg.accentColorHex)
        val w = (targetVideoWidth * 0.56f).toInt().coerceIn(360, 1020)
        val h = (w * 0.21f).toInt().coerceIn(92, 200)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)

        val rect = RectF(4f, 4f, w - 4f, h - 4f)
        val radius = when (cfg.lowerThirdStyle) {
            "minimalPill" -> h / 2f
            "accentBar" -> h * 0.14f
            else -> h * 0.22f
        }

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = when (cfg.lowerThirdStyle) {
                "minimalPill" -> Color.argb(215, 11, 15, 23)
                "accentBar" -> Color.argb(230, 15, 23, 42)
                else -> Color.argb(200, 13, 20, 34)
            }
        }
        canvas.drawRoundRect(rect, radius, radius, bgPaint)

        // Subtle border for glass style
        if (cfg.lowerThirdStyle == "glass") {
            val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.argb(95, Color.red(accent), Color.green(accent), Color.blue(accent))
                style = Paint.Style.STROKE
                strokeWidth = 2.5f
            }
            canvas.drawRoundRect(rect, radius, radius, border)
        }

        // Right-side Arabic RTL accent bar
        val barWidth = (h * 0.09f).coerceAtLeast(8f)
        val barPath = Path().apply {
            addRoundRect(
                RectF(w - barWidth - 10f, 16f, w - 10f, h - 16f),
                barWidth / 2f, barWidth / 2f, Path.Direction.CW
            )
        }
        val barPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = accent }
        canvas.drawPath(barPath, barPaint)

        val textPadRight = barWidth + 28f
        val textMaxW = (w - textPadRight - 22f).toInt().coerceAtLeast(100)

        val primary = cfg.teacherName.trim().ifEmpty { cfg.lessonTitle.trim() }
        val secondary = if (cfg.teacherName.isNotBlank()) {
            listOf(cfg.subjectName.trim(), cfg.lessonTitle.trim()).filter { it.isNotEmpty() }.joinToString(" • ")
        } else {
            cfg.subjectName.trim()
        }

        val pPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textSize = h * 0.30f
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val pLayout = StaticLayout.Builder.obtain(primary, 0, primary.length, pPaint, textMaxW)
            .setAlignment(Layout.Alignment.ALIGN_OPPOSITE)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setMaxLines(1)
            .build()

        val sPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#94A3B8")
            textSize = h * 0.21f
        }
        val hasSec = secondary.isNotEmpty()
        val sTopOffset = if (hasSec) h * 0.20f else h * 0.31f

        canvas.save()
        canvas.translate(16f, sTopOffset)
        pLayout.draw(canvas)
        canvas.restore()

        if (hasSec) {
            val sLayout = StaticLayout.Builder.obtain(secondary, 0, secondary.length, sPaint, textMaxW)
                .setAlignment(Layout.Alignment.ALIGN_OPPOSITE)
                .setTextDirection(TextDirectionHeuristics.RTL)
                .setMaxLines(1)
                .build()
            canvas.save()
            canvas.translate(16f, sTopOffset + pLayout.height + h * 0.04f)
            sLayout.draw(canvas)
            canvas.restore()
        }

        return bmp
    }

    private fun loadBitmapFromUri(context: Context, uri: Uri, maxDim: Int): Bitmap? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, bounds)
            }
            var sample = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / sample > maxDim) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            context.contentResolver.openInputStream(uri)?.use {
                BitmapFactory.decodeStream(it, null, opts)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun saveBitmapJpeg(bmp: Bitmap, file: File) {
        file.parentFile?.mkdirs()
        FileOutputStream(file).use { out ->
            bmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
        }
    }
}
