package com.hessacut.hessacut_studio

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import android.widget.FrameLayout
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

@OptIn(UnstableApi::class)
class LecturePreviewViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val params = args as? Map<String, Any?>
        return LecturePreviewPlatformView(context, messenger, viewId, params)
    }
}

@OptIn(UnstableApi::class)
class LecturePreviewPlatformView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    params: Map<String, Any?>?,
) : PlatformView, MethodChannel.MethodCallHandler {

    private val container = FrameLayout(context)
    private val playerView = PlayerView(context)
    private val channel = MethodChannel(messenger, "hessacut/player_$viewId")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val liveAudioProcessor = LectureAudioProcessor(AudioEnhanceConfig(enabled = false))

    private var player: ExoPlayer? = null
    private var currentUri: String? = null
    private var videoWidth = 1280
    private var videoHeight = 720
    private var showOriginal = false
    private var lastColorConfig = ColorEnhanceConfig()
    private var lastBrandingConfig = BrandingConfig()
    private var lastBlurRegions: List<BlurRegionConfig> = emptyList()

    private val tickRunnable = object : Runnable {
        override fun run() {
            player?.let { p ->
                channel.invokeMethod(
                    "onState",
                    mapOf(
                        "positionMs" to p.currentPosition.coerceAtLeast(0L),
                        "durationMs" to p.duration.coerceAtLeast(0L),
                        "isPlaying" to p.isPlaying,
                        "isBuffering" to (p.playbackState == Player.STATE_BUFFERING),
                    ),
                )
            }
            mainHandler.postDelayed(this, 250L)
        }
    }

    init {
        playerView.useController = false
        playerView.resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
        container.setBackgroundColor(android.graphics.Color.parseColor("#05080D"))
        container.addView(
            playerView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
        channel.setMethodCallHandler(this)

        initPlayer()

        val initialUri = params?.get("uri") as? String
        videoWidth = (params?.get("width") as? Number)?.toInt() ?: 1280
        videoHeight = (params?.get("height") as? Number)?.toInt() ?: 720
        if (!initialUri.isNullOrBlank()) {
            loadVideo(initialUri)
        }
        mainHandler.postDelayed(tickRunnable, 250L)
    }

    private fun initPlayer() {
        val renderersFactory = object : DefaultRenderersFactory(context) {
            override fun buildAudioSink(
                context: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean,
            ): AudioSink {
                return DefaultAudioSink.Builder(context)
                    .setAudioProcessors(arrayOf(liveAudioProcessor))
                    .setEnableFloatOutput(false)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .build()
            }
        }
        player = ExoPlayer.Builder(context, renderersFactory)
            .build()
            .also { p ->
                playerView.player = p
                p.addListener(object : Player.Listener {
                    override fun onPlaybackStateChanged(playbackState: Int) {
                        if (playbackState == Player.STATE_READY) {
                            val size = p.videoSize
                            if (size.width > 0 && size.height > 0) {
                                videoWidth = size.width
                                videoHeight = size.height
                            }
                        }
                    }
                })
            }
    }

    private fun loadVideo(uriStr: String) {
        currentUri = uriStr
        val p = player ?: return
        p.setMediaItem(MediaItem.fromUri(Uri.parse(uriStr)))
        p.prepare()
        applyVideoEffects()
    }

    private fun applyVideoEffects() {
        val p = player ?: return
        try {
            if (showOriginal) {
                p.setVideoEffects(emptyList())
                return
            }
            val effects = mutableListOf<Effect>()
            effects.addAll(
                LectureEffects.buildColorEffects(
                    cfg = lastColorConfig,
                    blurRegions = lastBlurRegions,
                )
            )
            OverlayBuilder.buildOverlayEffect(
                context, lastBrandingConfig, videoWidth, videoHeight, forPreview = true
            )?.let { effects.add(it) }
            p.setVideoEffects(effects)
        } catch (_: Exception) {
            // Keep playback smooth even if an older GPU rejects a shader preview
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val p = player
        when (call.method) {
            "load" -> {
                val uri = call.argument<String>("uri")
                if (!uri.isNullOrBlank()) loadVideo(uri)
                result.success(true)
            }
            "play" -> {
                p?.play()
                result.success(true)
            }
            "pause" -> {
                p?.pause()
                result.success(true)
            }
            "togglePlay" -> {
                if (p != null) {
                    if (p.isPlaying) p.pause() else p.play()
                }
                result.success(p?.isPlaying ?: false)
            }
            "seekTo" -> {
                val ms = call.argument<Number>("positionMs")?.toLong() ?: 0L
                p?.seekTo(ms.coerceAtLeast(0L))
                result.success(true)
            }
            "setSpeed" -> {
                val speed = call.argument<Number>("speed")?.toFloat() ?: 1.0f
                p?.setPlaybackSpeed(speed.coerceIn(0.5f, 3.0f))
                result.success(true)
            }
            "updateEffects" -> {
                @Suppress("UNCHECKED_CAST")
                val colorMap = call.argument<Map<String, Any?>>("color")
                @Suppress("UNCHECKED_CAST")
                val audioMap = call.argument<Map<String, Any?>>("audio")
                @Suppress("UNCHECKED_CAST")
                val brandingMap = call.argument<Map<String, Any?>>("branding")
                val blurList = call.argument<List<*>>("blurRegions")
                showOriginal = call.argument<Boolean>("showOriginal") ?: false

                lastColorConfig = ColorEnhanceConfig.fromMap(colorMap)
                lastBrandingConfig = BrandingConfig.fromMap(brandingMap)
                lastBlurRegions = BlurRegionConfig.fromList(blurList)

                val audioCfg = AudioEnhanceConfig.fromMap(audioMap)
                liveAudioProcessor.config = if (showOriginal) {
                    audioCfg.copy(enabled = false)
                } else {
                    audioCfg
                }
                applyVideoEffects()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    override fun getView(): View = container

    override fun dispose() {
        mainHandler.removeCallbacks(tickRunnable)
        channel.setMethodCallHandler(null)
        player?.release()
        player = null
    }
}
