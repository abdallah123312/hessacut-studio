package com.hessacut.hessacut_studio

import android.content.Context
import android.opengl.GLES20
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.Contrast
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import androidx.media3.effect.HslAdjustment
import androidx.media3.effect.Presentation
import androidx.media3.effect.RgbAdjustment
import kotlin.math.abs

data class BlurRegionConfig(
    val x: Float,      // normalized 0..1 left
    val y: Float,      // normalized 0..1 top
    val width: Float,  // normalized 0..1
    val height: Float, // normalized 0..1
    val strength: Float = 0.85f,
) {
    companion object {
        fun fromList(list: List<*>?): List<BlurRegionConfig> {
            if (list == null) return emptyList()
            val out = mutableListOf<BlurRegionConfig>()
            for (item in list) {
                val map = item as? Map<*, *> ?: continue
                val x = (map["x"] as? Number)?.toFloat() ?: continue
                val y = (map["y"] as? Number)?.toFloat() ?: continue
                val w = (map["width"] as? Number)?.toFloat() ?: continue
                val h = (map["height"] as? Number)?.toFloat() ?: continue
                val s = (map["strength"] as? Number)?.toFloat() ?: 0.85f
                if (w > 0.01f && h > 0.01f) {
                    out.add(BlurRegionConfig(x, y, w, h, s.coerceIn(0.2f, 1f)))
                }
                if (out.size >= 6) break
            }
            return out
        }
    }
}

data class ColorEnhanceConfig(
    val enabled: Boolean = true,
    val brightness: Float = 0f,     // -0.5 .. +0.5
    val contrast: Float = 0f,       // -0.5 .. +0.5
    val saturation: Float = 0f,     // -1.0 .. +1.0
    val warmth: Float = 0f,         // -0.4 .. +0.4
    val exposure: Float = 1f,       // 0.6 .. 1.5
    val sharpen: Float = 0f,        // 0.0 .. 1.0 (GLSL unsharp clarity)
    val vignette: Float = 0f,       // 0.0 .. 0.6 (GLSL subtle edge vignette)
) {
    companion object {
        fun fromMap(map: Map<String, Any?>?): ColorEnhanceConfig {
            if (map == null) return ColorEnhanceConfig()
            return ColorEnhanceConfig(
                enabled = map["enabled"] as? Boolean ?: true,
                brightness = (map["brightness"] as? Number)?.toFloat() ?: 0f,
                contrast = (map["contrast"] as? Number)?.toFloat() ?: 0f,
                saturation = (map["saturation"] as? Number)?.toFloat() ?: 0f,
                warmth = (map["warmth"] as? Number)?.toFloat() ?: 0f,
                exposure = (map["exposure"] as? Number)?.toFloat() ?: 1f,
                sharpen = (map["sharpen"] as? Number)?.toFloat() ?: 0f,
                vignette = (map["vignette"] as? Number)?.toFloat() ?: 0f,
            )
        }
    }
}

@OptIn(UnstableApi::class)
object LectureEffects {

    fun buildColorEffects(
        cfg: ColorEnhanceConfig,
        blurRegions: List<BlurRegionConfig> = emptyList(),
        dipToBlackMs: Long = 0L,
        totalDurationMs: Long = 0L,
    ): List<Effect> {
        val effects = mutableListOf<Effect>()

        if (cfg.enabled) {
            val gain = (cfg.exposure.coerceIn(0.6f, 1.5f) * (1f + cfg.brightness.coerceIn(-0.45f, 0.45f))).coerceIn(0.35f, 2.0f)
            val warm = cfg.warmth.coerceIn(-0.4f, 0.4f)
            val redScale = (gain * (1f + warm * 0.30f)).coerceIn(0.25f, 2.2f)
            val greenScale = (gain * (1f + warm * 0.05f)).coerceIn(0.25f, 2.2f)
            val blueScale = (gain * (1f - warm * 0.30f)).coerceIn(0.25f, 2.2f)

            if (abs(redScale - 1f) > 0.01f || abs(greenScale - 1f) > 0.01f || abs(blueScale - 1f) > 0.01f) {
                effects.add(
                    RgbAdjustment.Builder()
                        .setRedScale(redScale)
                        .setGreenScale(greenScale)
                        .setBlueScale(blueScale)
                        .build()
                )
            }

            if (abs(cfg.contrast) > 0.01f) {
                effects.add(Contrast(cfg.contrast.coerceIn(-0.8f, 0.8f)))
            }

            if (abs(cfg.saturation) > 0.01f) {
                effects.add(
                    HslAdjustment.Builder()
                        .adjustSaturation((cfg.saturation.coerceIn(-1f, 1f) * 100f))
                        .build()
                )
            }
        }

        val sharpen = if (cfg.enabled) cfg.sharpen.coerceIn(0f, 1f) else 0f
        val vignette = if (cfg.enabled) cfg.vignette.coerceIn(0f, 0.65f) else 0f

        if (sharpen > 0.02f || vignette > 0.02f || blurRegions.isNotEmpty() || dipToBlackMs > 0L) {
            effects.add(
                SharpenVignetteEffect(
                    sharpenStrength = sharpen,
                    vignetteStrength = vignette,
                    blurRegions = blurRegions,
                    dipToBlackMs = dipToBlackMs.coerceAtLeast(0L),
                    totalDurationMs = totalDurationMs.coerceAtLeast(0L),
                )
            )
        }

        return effects
    }

    fun buildPresentationEffect(
        targetWidth: Int,
        targetHeight: Int,
        shouldScale: Boolean,
        cropMode: String = "fit",
    ): Effect? {
        if (!shouldScale || targetWidth <= 0 || targetHeight <= 0) return null
        val layout = if (cropMode == "crop") {
            Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP
        } else {
            Presentation.LAYOUT_SCALE_TO_FIT
        }
        return Presentation.createForWidthAndHeight(
            targetWidth,
            targetHeight,
            layout,
        )
    }
}

/**
 * Custom OpenGL ES 2.0 fragment shader providing:
 * 1. Crisp unsharp-mask clarity (makes whiteboard markers & screen text razor sharp)
 * 2. Optional subtle studio vignette
 * 3. Up to 6 privacy Blur/Redact mask regions (hides notifications, phone numbers, chats)
 * 4. Optional smooth Dip-to-Black fade-in / fade-out transitions
 */
@OptIn(UnstableApi::class)
class SharpenVignetteEffect(
    private val sharpenStrength: Float,
    private val vignetteStrength: Float,
    private val blurRegions: List<BlurRegionConfig> = emptyList(),
    private val dipToBlackMs: Long = 0L,
    private val totalDurationMs: Long = 0L,
) : GlEffect {

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram {
        return SharpenVignetteShaderProgram(
            useHdr, sharpenStrength, vignetteStrength, blurRegions, dipToBlackMs, totalDurationMs
        )
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean {
        return sharpenStrength < 0.01f &&
            vignetteStrength < 0.01f &&
            blurRegions.isEmpty() &&
            dipToBlackMs <= 0L
    }
}

@OptIn(UnstableApi::class)
private class SharpenVignetteShaderProgram(
    useHdr: Boolean,
    private val sharpenStrength: Float,
    private val vignetteStrength: Float,
    private val blurRegions: List<BlurRegionConfig>,
    private val dipToBlackMs: Long,
    private val totalDurationMs: Long,
) : BaseGlShaderProgram(useHdr, /* inputTexturePoolCapacity= */ 1) {

    private var width = 1280
    private var height = 720
    private val glProgram: GlProgram

    companion object {
        private const val VERTEX_SHADER = """
            #version 100
            attribute vec4 aFramePosition;
            varying vec2 vTexSamplingCoord;
            void main() {
                gl_Position = aFramePosition;
                vTexSamplingCoord = aFramePosition.xy * 0.5 + 0.5;
            }
        """

        private const val FRAGMENT_SHADER = """
            #version 100
            precision mediump float;
            uniform sampler2D uTexSampler;
            uniform vec2 uTexelSize;
            uniform float uSharpen;
            uniform float uVignette;
            uniform float uFade;
            uniform int uBlurCount;
            uniform vec4 uBlurRect0;
            uniform vec4 uBlurRect1;
            uniform vec4 uBlurRect2;
            uniform vec4 uBlurRect3;
            uniform vec4 uBlurRect4;
            uniform vec4 uBlurRect5;
            uniform float uBlurStrength;
            varying vec2 vTexSamplingCoord;

            bool inRect(vec2 topUv, vec4 r) {
                return topUv.x >= r.x && topUv.x <= (r.x + r.z) &&
                       topUv.y >= r.y && topUv.y <= (r.y + r.w);
            }

            vec3 sampleBlur(vec2 uv, float radiusPx) {
                vec2 stepUv = uTexelSize * radiusPx;
                vec3 sum = vec3(0.0);
                // 3x3 weighted multi-ring blur + pixel mosaic soften
                sum += texture2D(uTexSampler, uv).rgb * 2.0;
                sum += texture2D(uTexSampler, uv + vec2(-stepUv.x, -stepUv.y)).rgb;
                sum += texture2D(uTexSampler, uv + vec2(0.0, -stepUv.y)).rgb;
                sum += texture2D(uTexSampler, uv + vec2(stepUv.x, -stepUv.y)).rgb;
                sum += texture2D(uTexSampler, uv + vec2(-stepUv.x, 0.0)).rgb;
                sum += texture2D(uTexSampler, uv + vec2(stepUv.x, 0.0)).rgb;
                sum += texture2D(uTexSampler, uv + vec2(-stepUv.x, stepUv.y)).rgb;
                sum += texture2D(uTexSampler, uv + vec2(0.0, stepUv.y)).rgb;
                sum += texture2D(uTexSampler, uv + vec2(stepUv.x, stepUv.y)).rgb;
                return sum / 10.0;
            }

            void main() {
                vec4 center = texture2D(uTexSampler, vTexSamplingCoord);
                vec3 color = center.rgb;

                if (uSharpen > 0.005) {
                    vec3 top = texture2D(uTexSampler, vTexSamplingCoord + vec2(0.0, uTexelSize.y)).rgb;
                    vec3 bottom = texture2D(uTexSampler, vTexSamplingCoord - vec2(0.0, uTexelSize.y)).rgb;
                    vec3 left = texture2D(uTexSampler, vTexSamplingCoord - vec2(uTexelSize.x, 0.0)).rgb;
                    vec3 right = texture2D(uTexSampler, vTexSamplingCoord + vec2(uTexelSize.x, 0.0)).rgb;
                    vec3 blur = (top + bottom + left + right) * 0.25;
                    color = clamp(color + (color - blur) * (uSharpen * 1.35), 0.0, 1.0);
                }

                if (uBlurCount > 0) {
                    // Convert GL bottom-left UV to standard top-left UI coordinates
                    vec2 topUv = vec2(vTexSamplingCoord.x, 1.0 - vTexSamplingCoord.y);
                    bool hit = false;
                    if (uBlurCount > 0 && inRect(topUv, uBlurRect0)) hit = true;
                    if (uBlurCount > 1 && inRect(topUv, uBlurRect1)) hit = true;
                    if (uBlurCount > 2 && inRect(topUv, uBlurRect2)) hit = true;
                    if (uBlurCount > 3 && inRect(topUv, uBlurRect3)) hit = true;
                    if (uBlurCount > 4 && inRect(topUv, uBlurRect4)) hit = true;
                    if (uBlurCount > 5 && inRect(topUv, uBlurRect5)) hit = true;
                    if (hit) {
                        float cell = max(4.0, 18.0 * uBlurStrength);
                        vec2 mosaicUv = (floor(vTexSamplingCoord / (uTexelSize * cell)) + 0.5) * (uTexelSize * cell);
                        vec3 blurred = (sampleBlur(mosaicUv, 8.0 * uBlurStrength) + sampleBlur(vTexSamplingCoord, 14.0 * uBlurStrength)) * 0.5;
                        color = mix(blurred, vec3(0.05, 0.07, 0.11), 0.22 * uBlurStrength);
                    }
                }

                if (uVignette > 0.005) {
                    vec2 d = vTexSamplingCoord - vec2(0.5);
                    float dist = length(d) * 1.4142;
                    float vig = smoothstep(0.55, 1.25, dist);
                    color *= (1.0 - vig * uVignette);
                }

                color *= uFade;
                gl_FragColor = vec4(color, center.a);
            }
        """
    }

    init {
        try {
            glProgram = GlProgram(VERTEX_SHADER, FRAGMENT_SHADER)
            glProgram.setBufferAttribute(
                "aFramePosition",
                GlUtil.getNormalizedCoordinateBounds(),
                GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE,
            )
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        width = inputWidth.coerceAtLeast(1)
        height = inputHeight.coerceAtLeast(1)
        return Size(width, height)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        try {
            val fade = computeFade(presentationTimeUs)
            glProgram.use()
            glProgram.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
            glProgram.setFloatsUniform("uTexelSize", floatArrayOf(1f / width, 1f / height))
            glProgram.setFloatUniform("uSharpen", sharpenStrength)
            glProgram.setFloatUniform("uVignette", vignetteStrength)
            glProgram.setFloatUniform("uFade", fade)
            glProgram.setIntUniform("uBlurCount", blurRegions.size.coerceAtMost(6))
            val avgStrength = if (blurRegions.isNotEmpty()) blurRegions.map { it.strength }.average().toFloat() else 0.85f
            glProgram.setFloatUniform("uBlurStrength", avgStrength)
            for (i in 0 until 6) {
                val r = blurRegions.getOrNull(i)
                val vals = if (r != null) floatArrayOf(r.x, r.y, r.width, r.height) else floatArrayOf(0f, 0f, 0f, 0f)
                glProgram.setFloatsUniform("uBlurRect$i", vals)
            }
            glProgram.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GlUtil.checkGlError()
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e, presentationTimeUs)
        }
    }

    private fun computeFade(presentationTimeUs: Long): Float {
        if (dipToBlackMs <= 0L) return 1f
        val ms = (presentationTimeUs / 1000L).coerceAtLeast(0L)
        if (ms < dipToBlackMs) {
            return (ms.toFloat() / dipToBlackMs.toFloat()).coerceIn(0f, 1f)
        }
        if (totalDurationMs > dipToBlackMs * 2) {
            val rem = totalDurationMs - ms
            if (rem in 0..dipToBlackMs) {
                return (rem.toFloat() / dipToBlackMs.toFloat()).coerceIn(0f, 1f)
            }
        }
        return 1f
    }

    override fun release() {
        super.release()
        try {
            glProgram.delete()
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
    }
}
