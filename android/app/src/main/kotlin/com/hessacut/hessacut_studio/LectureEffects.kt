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

    fun buildColorEffects(cfg: ColorEnhanceConfig): List<Effect> {
        if (!cfg.enabled) return emptyList()
        val effects = mutableListOf<Effect>()

        // Brightness + Warmth + Exposure via RgbAdjustment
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

        // Contrast
        if (abs(cfg.contrast) > 0.01f) {
            effects.add(Contrast(cfg.contrast.coerceIn(-0.8f, 0.8f)))
        }

        // Saturation (-100 .. +100 in HslAdjustment)
        if (abs(cfg.saturation) > 0.01f) {
            effects.add(
                HslAdjustment.Builder()
                    .adjustSaturation((cfg.saturation.coerceIn(-1f, 1f) * 100f))
                    .build()
            )
        }

        // Custom GLSL clarity/sharpen + vignette shader (awesome for whiteboards & screen text)
        if (cfg.sharpen > 0.02f || cfg.vignette > 0.02f) {
            effects.add(
                SharpenVignetteEffect(
                    sharpenStrength = cfg.sharpen.coerceIn(0f, 1f),
                    vignetteStrength = cfg.vignette.coerceIn(0f, 0.65f),
                )
            )
        }

        return effects
    }

    fun buildPresentationEffect(targetWidth: Int, targetHeight: Int, shouldScale: Boolean): Effect? {
        if (!shouldScale || targetWidth <= 0 || targetHeight <= 0) return null
        return Presentation.createForWidthAndHeight(
            targetWidth,
            targetHeight,
            Presentation.LAYOUT_SCALE_TO_FIT,
        )
    }
}

/**
 * Custom OpenGL ES 2.0 fragment shader providing crisp unsharp-mask clarity
 * (makes marker writing on whiteboards and code/slides razor sharp) and
 * an optional subtle studio vignette.
 */
@OptIn(UnstableApi::class)
class SharpenVignetteEffect(
    private val sharpenStrength: Float,
    private val vignetteStrength: Float,
) : GlEffect {

    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram {
        return SharpenVignetteShaderProgram(context, useHdr, sharpenStrength, vignetteStrength)
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean {
        return sharpenStrength < 0.01f && vignetteStrength < 0.01f
    }
}

@OptIn(UnstableApi::class)
private class SharpenVignetteShaderProgram(
    context: Context,
    useHdr: Boolean,
    private val sharpenStrength: Float,
    private val vignetteStrength: Float,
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
            varying vec2 vTexSamplingCoord;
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
                if (uVignette > 0.005) {
                    vec2 d = vTexSamplingCoord - vec2(0.5);
                    float dist = length(d) * 1.4142;
                    float vig = smoothstep(0.55, 1.25, dist);
                    color *= (1.0 - vig * uVignette);
                }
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
            glProgram.use()
            glProgram.setSamplerTexIdUniform("uTexSampler", inputTexId, 0)
            glProgram.setFloatsUniform("uTexelSize", floatArrayOf(1f / width, 1f / height))
            glProgram.setFloatUniform("uSharpen", sharpenStrength)
            glProgram.setFloatUniform("uVignette", vignetteStrength)
            glProgram.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GlUtil.checkGlError()
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e, presentationTimeUs)
        }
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
