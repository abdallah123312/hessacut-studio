import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/studio_models.dart';
import '../services/native_bridge.dart';
import '../services/silence_engine.dart';
import '../services/studio_store.dart';
import '../theme/studio_theme.dart';
import '../widgets/studio_components.dart';
import '../widgets/waveform_timeline.dart';
import 'export_screen.dart';

class EditorScreen extends StatefulWidget {
  final StudioStore store;
  final LectureProject project;

  const EditorScreen({
    super.key,
    required this.store,
    required this.project,
  });

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  late LectureProject _project;
  final List<LectureProject> _undoStack = [];
  int _activeTool = 0;
  bool _showOriginal = false;

  // Player state
  MethodChannel? _playerChannel;
  bool _isPlaying = false;
  int _positionMs = 0;
  double _speed = 1.0;
  Timer? _saveDebounce;

  // Manual cut state
  int? _pendingCutStartMs;
  bool _skipCutsInPreview = true;
  int _lastAutoSkipMs = -1;

  // Branding text controllers
  late TextEditingController _teacherCtrl;
  late TextEditingController _subjectCtrl;
  late TextEditingController _lessonCtrl;
  late TextEditingController _badgeCtrl;
  late TextEditingController _outroCtrl;
  late TextEditingController _outroSubCtrl;

  static const _tools = [
    (Icons.auto_fix_high_rounded, 'الذكي'),
    (Icons.content_cut_rounded, 'القص'),
    (Icons.hearing_disabled_rounded, 'الصمت'),
    (Icons.palette_outlined, 'الألوان'),
    (Icons.graphic_eq_rounded, 'الصوت'),
    (Icons.blur_on_rounded, 'التمويه'),
    (Icons.subtitles_outlined, 'الترجمة'),
    (Icons.branding_watermark_outlined, 'الهوية'),
    (Icons.aspect_ratio_rounded, 'الإخراج'),
    (Icons.bookmarks_outlined, 'الفصول'),
  ];

  @override
  void initState() {
    super.initState();
    _project = widget.project;
    _teacherCtrl = TextEditingController(text: _project.branding.teacherName);
    _subjectCtrl = TextEditingController(text: _project.branding.subjectName);
    _lessonCtrl = TextEditingController(text: _project.branding.lessonTitle);
    _badgeCtrl = TextEditingController(text: _project.branding.episodeBadge);
    _outroCtrl = TextEditingController(text: _project.branding.outroMessage);
    _outroSubCtrl = TextEditingController(text: _project.branding.outroSubtext);
    widget.store.addListener(_onStoreChange);
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    widget.store.removeListener(_onStoreChange);
    _playerChannel?.setMethodCallHandler(null);
    _teacherCtrl.dispose();
    _subjectCtrl.dispose();
    _lessonCtrl.dispose();
    _badgeCtrl.dispose();
    _outroCtrl.dispose();
    _outroSubCtrl.dispose();
    super.dispose();
  }

  void _onStoreChange() {
    if (mounted) setState(() {});
  }

  void _mutate(LectureProject updated, {bool pushUndo = true, bool syncPlayer = true}) {
    if (pushUndo) {
      _undoStack.add(_project);
      if (_undoStack.length > 18) _undoStack.removeAt(0);
    }
    setState(() => _project = updated);
    if (syncPlayer) _syncPlayerEffects();
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 450), () {
      widget.store.upsertProject(_project);
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    setState(() => _project = prev);
    _syncControllers();
    _syncPlayerEffects();
    widget.store.upsertProject(_project);
  }

  void _syncControllers() {
    _teacherCtrl.text = _project.branding.teacherName;
    _subjectCtrl.text = _project.branding.subjectName;
    _lessonCtrl.text = _project.branding.lessonTitle;
    _badgeCtrl.text = _project.branding.episodeBadge;
    _outroCtrl.text = _project.branding.outroMessage;
    _outroSubCtrl.text = _project.branding.outroSubtext;
  }

  void _onPlayerViewCreated(int viewId) {
    final ch = MethodChannel('hessacut/player_$viewId');
    _playerChannel = ch;
    ch.setMethodCallHandler((call) async {
      if (call.method == 'onState' && mounted) {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        final pos = (args['positionMs'] as num?)?.toInt() ?? 0;
        final playing = args['isPlaying'] as bool? ?? false;

        if (playing && _skipCutsInPreview && _project.hasManualEdits) {
          final trimStart = _project.trimStartMs;
          final trimEnd = _project.effectiveTrimEndMs;
          if (pos < trimStart - 150 && _lastAutoSkipMs != trimStart) {
            _lastAutoSkipMs = trimStart;
            _seekTo(trimStart);
            return;
          }
          if (trimEnd < _project.durationMs && pos >= trimEnd) {
            _playerChannel?.invokeMethod('pause');
            _seekTo(trimEnd);
            return;
          }
          for (final c in _project.manualCuts) {
            if (pos >= c.startMs && pos < c.endMs - 150 && _lastAutoSkipMs != c.endMs) {
              _lastAutoSkipMs = c.endMs;
              _seekTo(c.endMs);
              return;
            }
          }
        }

        if (pos != _positionMs || playing != _isPlaying) {
          setState(() {
            _positionMs = pos;
            _isPlaying = playing;
          });
        }
      }
    });
    _syncPlayerEffects();
  }

  void _syncPlayerEffects() {
    final ch = _playerChannel;
    if (ch == null) return;
    ch.invokeMethod('updateEffects', {
      'color': _project.color.toJson(),
      'audio': _project.audio.toJson(),
      'branding': _project.branding.toJson(),
      'blurRegions': _project.blurRegions.map((e) => e.toJson()).toList(),
      'showOriginal': _showOriginal,
    });
  }

  void _seekTo(int ms) {
    final clamped = ms.clamp(0, _project.durationMs);
    setState(() => _positionMs = clamped);
    _playerChannel?.invokeMethod('seekTo', {'positionMs': clamped});
  }

  void _togglePlay() {
    _playerChannel?.invokeMethod('togglePlay');
  }

  void _cycleSpeed() {
    const speeds = [1.0, 1.25, 1.5, 2.0];
    final next = speeds[(speeds.indexOf(_speed) + 1) % speeds.length];
    setState(() => _speed = next);
    _playerChannel?.invokeMethod('setSpeed', {'speed': next});
  }

  void _recalculateSilences({
    double? thresholdDb,
    int? minSilenceMs,
    int? paddingMs,
    bool? enabled,
  }) {
    final s = _project.silence.copyWith(
      enabled: enabled,
      thresholdDb: thresholdDb,
      minSilenceMs: minSilenceMs,
      paddingMs: paddingMs,
    );
    final updatedIntervals = s.dbLevels.isNotEmpty
        ? SilenceEngine.detectSilences(
            dbLevels: s.dbLevels,
            frameMs: s.frameMs,
            durationMs: _project.durationMs,
            thresholdDb: s.thresholdDb,
            minSilenceMs: s.minSilenceMs,
            paddingMs: s.paddingMs,
            previous: s.intervals,
          )
        : s.intervals;
    _mutate(
      _project.copyWith(silence: s.copyWith(intervals: updatedIntervals)),
      pushUndo: false,
      syncPlayer: false,
    );
  }

  Future<void> _analyzeAudio() async {
    try {
      final updated = await widget.store.runSilenceAnalysis(_project);
      if (!mounted) return;
      setState(() => _project = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم تحليل الصوت واكتشاف ${updated.silence.intervals.length} فترة صمت (توفير ${SilenceEngine.formatArabicDuration(SilenceEngine.totalCutMs(updated.silence))})',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _applySmartAutoPolish(LectureType type) async {
    final color = type == LectureType.screenRecording
        ? ColorSettings.presets['screen']!
        : type == LectureType.hybrid
            ? ColorSettings.presets['auto']!
            : ColorSettings.presets['whiteboard']!;
    final audio = type == LectureType.screenRecording
        ? AudioSettings.presets['podcast']!
        : AudioSettings.presets['classroom']!;
    final branding = _project.branding.copyWith(
      autoIntroEnabled: true,
      autoOutroEnabled: true,
      lowerThirdEnabled: true,
      lessonTitle: _project.branding.lessonTitle.trim().isEmpty
          ? _project.title
          : _project.branding.lessonTitle,
    );
    _mutate(_project.copyWith(
      lectureType: type,
      color: color,
      audio: audio,
      branding: branding,
    ));
    _syncControllers();

    if (!_project.silence.analyzed && _project.hasAudio) {
      await _analyzeAudio();
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('تم تطبيق المونتاج الذكي لوضع «${type.label}» بنجاح'),
        ),
      );
    }
  }

  void _openExport() {
    widget.store.upsertProject(_project);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ExportScreen(
          store: widget.store,
          project: _project,
          onProjectChanged: (p) {
            setState(() => _project = p);
            widget.store.upsertProject(p);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedMs = SilenceEngine.totalRemovedMs(_project);
    final hasIntro = _project.branding.autoIntroEnabled ||
        (_project.branding.introClipUri?.isNotEmpty ?? false);
    final hasOutro = _project.branding.autoOutroEnabled ||
        (_project.branding.outroClipUri?.isNotEmpty ?? false);

    return Scaffold(
      backgroundColor: StudioColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            // Top Studio Header
            _buildTopBar(),

            // Video Preview Stage
            _buildPreviewStage(),

            const SizedBox(height: 6),

            // Transport Bar
            _buildTransportBar(savedMs),

            const SizedBox(height: 6),

            // Interactive Waveform Timeline
            WaveformTimeline(
              durationMs: _project.durationMs,
              positionMs: _positionMs,
              peaks: _project.silence.waveformPeaks,
              silences: _project.silence.intervals,
              silenceEnabled: _project.silence.enabled,
              chapters: _project.chapters,
              hasIntro: hasIntro,
              hasOutro: hasOutro,
              trimStartMs: _project.trimStartMs,
              trimEndMs: _project.effectiveTrimEndMs,
              manualCuts: _project.manualCuts,
              pendingCutStartMs: _pendingCutStartMs,
              onSeek: _seekTo,
            ),

            const SizedBox(height: 8),

            // Active Tool Panel
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: StudioColors.bgElevated,
                  border: Border(top: BorderSide(color: StudioColors.border)),
                ),
                child: IndexedStack(
                  index: _activeTool,
                  children: [
                    _buildSmartTab(),
                    _buildManualCutTab(),
                    _buildSilenceTab(),
                    _buildColorTab(),
                    _buildAudioTab(),
                    _buildBlurTab(),
                    _buildSubtitlesTab(),
                    _buildBrandingTab(),
                    _buildFormatSpeedTab(),
                    _buildChaptersTab(),
                  ],
                ),
              ),
            ),

            // Bottom Tool Dock
            _buildToolDock(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              widget.store.upsertProject(_project);
              Navigator.of(context).pop();
            },
          ),
          Expanded(
            child: GestureDetector(
              onTap: _renameProjectDialog,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          _project.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: StudioColors.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.edit_outlined,
                          size: 13, color: StudioColors.textMuted),
                    ],
                  ),
                  Text(
                    '${_project.lectureType.label} • ${SilenceEngine.formatArabicDuration(_project.durationMs)}',
                    style: const TextStyle(
                        color: StudioColors.textSecondary, fontSize: 10.5),
                  ),
                ],
              ),
            ),
          ),
          if (_undoStack.isNotEmpty)
            IconButton(
              tooltip: 'تراجع',
              icon: const Icon(Icons.undo_rounded, size: 20),
              onPressed: _undo,
            ),
          // Before / After Toggle
          InkWell(
            onTap: () {
              setState(() => _showOriginal = !_showOriginal);
              _syncPlayerEffects();
            },
            borderRadius: BorderRadius.circular(9),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: _showOriginal
                    ? StudioColors.amber.withValues(alpha: 0.2)
                    : StudioColors.cardSoft,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: _showOriginal ? StudioColors.amber : StudioColors.border,
                ),
              ),
              child: Text(
                _showOriginal ? 'الأصل' : 'المعدّل',
                style: TextStyle(
                  color: _showOriginal ? StudioColors.amber : StudioColors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: StudioColors.primary,
              foregroundColor: StudioColors.bg,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: Size.zero,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: _openExport,
            child: const Text('تصدير',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewStage() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      height: 196,
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF05080D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: StudioColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (Platform.isAndroid)
            AndroidView(
              viewType: 'hessacut/video_preview',
              creationParams: {
                'uri': _project.videoUri,
                'width': _project.width,
                'height': _project.height,
              },
              creationParamsCodec: const StandardMessageCodec(),
              onPlatformViewCreated: _onPlayerViewCreated,
            )
          else
            const Center(
              child: Text(
                'معاينة الفيديو تعمل مباشرة على أجهزة أندرويد',
                style: TextStyle(color: StudioColors.textSecondary, fontSize: 12),
              ),
            ),

          // Tap overlay for play/pause
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _togglePlay,
            ),
          ),

          // Top status pill
          Positioned(
            top: 8,
            right: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _showOriginal
                      ? StudioColors.amber.withValues(alpha: 0.7)
                      : StudioColors.primary.withValues(alpha: 0.7),
                  width: 0.8,
                ),
              ),
              child: Text(
                _showOriginal ? 'عرض الأصل قبل التعديل' : 'معاينة مباشرة بعد التحسين',
                style: TextStyle(
                  color: _showOriginal ? StudioColors.amber : StudioColors.primary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),

          // Big pause indicator
          if (!_isPlaying)
            Center(
              child: IgnorePointer(
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                  ),
                  child: const Icon(Icons.play_arrow_rounded,
                      color: Colors.white, size: 30),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTransportBar(int savedMs) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          IconButton.filledTonal(
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: StudioColors.card,
              foregroundColor: StudioColors.textPrimary,
            ),
            onPressed: () => _seekTo(_positionMs - 10000),
            icon: const Icon(Icons.replay_10_rounded, size: 18),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: StudioColors.primary,
              foregroundColor: StudioColors.bg,
            ),
            onPressed: _togglePlay,
            icon: Icon(_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 20),
          ),
          const SizedBox(width: 6),
          IconButton.filledTonal(
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(
              backgroundColor: StudioColors.card,
              foregroundColor: StudioColors.textPrimary,
            ),
            onPressed: () => _seekTo(_positionMs + 10000),
            icon: const Icon(Icons.forward_10_rounded, size: 18),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: _cycleSpeed,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: StudioColors.card,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: StudioColors.border),
              ),
              child: Text(
                '${_speed}x',
                style: const TextStyle(
                  color: StudioColors.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const Spacer(),
          if (savedMs > 0)
            StudioPillBadge(
              label: 'توفير ${SilenceEngine.formatArabicDuration(savedMs)}',
              color: StudioColors.emerald,
              icon: Icons.content_cut_rounded,
            ),
        ],
      ),
    );
  }

  // ===================== TAB 1: SMART AUTO POLISH =====================
  Widget _buildSmartTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const StudioSectionHeader(
          title: 'المونتاج الذكي بضغطة واحدة',
          subtitle: 'اختر طبيعة الحصة لتطبيق أفضل إعدادات الألوان والصوت والحدة والإنترو وتقطيع الصمت تلقائياً',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _ModeCard(
              type: LectureType.screenRecording,
              selected: _project.lectureType == LectureType.screenRecording,
              icon: Icons.desktop_windows_rounded,
              color: StudioColors.sky,
              onTap: () => _applySmartAutoPolish(LectureType.screenRecording),
            ),
            const SizedBox(width: 8),
            _ModeCard(
              type: LectureType.cameraWhiteboard,
              selected: _project.lectureType == LectureType.cameraWhiteboard,
              icon: Icons.videocam_rounded,
              color: StudioColors.amber,
              onTap: () => _applySmartAutoPolish(LectureType.cameraWhiteboard),
            ),
            const SizedBox(width: 8),
            _ModeCard(
              type: LectureType.hybrid,
              selected: _project.lectureType == LectureType.hybrid,
              icon: Icons.layers_rounded,
              color: StudioColors.primary,
              onTap: () => _applySmartAutoPolish(LectureType.hybrid),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Quick Apply Brand Kit
        if (widget.store.brandKits.isNotEmpty) ...[
          const Text(
            'تطبيق قالب هوية جاهز:',
            style: TextStyle(
              color: StudioColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: widget.store.brandKits.map((kit) {
              final accent = StudioColors.hexToColor(kit.branding.accentColorHex);
              return PresetChipButton(
                label: kit.name,
                selected: false,
                icon: Icons.style_rounded,
                color: accent,
                onTap: () {
                  _mutate(_project.copyWith(
                    lectureType: kit.defaultType,
                    color: kit.color,
                    audio: kit.audio,
                    branding: kit.branding.copyWith(
                      lessonTitle: _project.branding.lessonTitle.trim().isEmpty
                          ? _project.title
                          : _project.branding.lessonTitle,
                    ),
                  ));
                  _syncControllers();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('تم تطبيق قالب «${kit.name}»')),
                  );
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
        ],

        // Quick Pipeline Status
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'حالة خط المونتاج للحصة',
                style: TextStyle(
                  color: StudioColors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StudioPillBadge(
                    label: _project.silence.analyzed
                        ? 'تم تحليل الصمت (${_project.silence.intervals.length})'
                        : 'تحليل الصمت قيد الانتظار',
                    color: _project.silence.analyzed
                        ? StudioColors.emerald
                        : StudioColors.textMuted,
                    icon: Icons.content_cut_rounded,
                  ),
                  StudioPillBadge(
                    label: _project.color.enabled
                        ? 'ألوان: ${ColorSettings.presetLabels[_project.color.presetId] ?? "مخصص"}'
                        : 'ألوان أصلية',
                    color: _project.color.enabled
                        ? StudioColors.sky
                        : StudioColors.textMuted,
                    icon: Icons.palette_outlined,
                  ),
                  StudioPillBadge(
                    label: _project.audio.enabled
                        ? 'صوت: ${AudioSettings.presetLabels[_project.audio.presetId] ?? "مخصص"}'
                        : 'صوت أصلي',
                    color: _project.audio.enabled
                        ? StudioColors.primary
                        : StudioColors.textMuted,
                    icon: Icons.graphic_eq_rounded,
                  ),
                  StudioPillBadge(
                    label: _project.branding.autoIntroEnabled ||
                            (_project.branding.introClipUri?.isNotEmpty ?? false)
                        ? 'مقدمة مفعّلة'
                        : 'بدون مقدمة',
                    color: StudioColors.amber,
                    icon: Icons.play_circle_outline_rounded,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===================== TAB 2: MANUAL CUT & TRIM =====================
  Widget _buildManualCutTab() {
    final trimStart = _project.trimStartMs;
    final trimEnd = _project.effectiveTrimEndMs;
    final removedMs = SilenceEngine.totalRemovedMs(_project);
    final finalMs = (_project.durationMs - removedMs).clamp(0, _project.durationMs);
    final sortedCuts = [..._project.manualCuts]
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    final hasTrim = trimStart > 0 || trimEnd < _project.durationMs;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StudioSectionHeader(
          title: 'القص اليدوي وتشذيب الحصة',
          subtitle: 'قص أي خطأ أو جزء زائد بدقة، أو حدّد بداية ونهاية الحصة مباشرة',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('تخطي بالمعاينة',
                  style: TextStyle(color: StudioColors.textSecondary, fontSize: 10.5)),
              const SizedBox(width: 4),
              Switch(
                value: _skipCutsInPreview,
                onChanged: (v) => setState(() {
                  _skipCutsInPreview = v;
                  _lastAutoSkipMs = -1;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Live Summary
        Row(
          children: [
            _MiniBadgeBox(
              label: 'مقاطع مقصوصة',
              value: '${sortedCuts.length}',
              color: const Color(0xFFFB923C),
            ),
            const SizedBox(width: 8),
            _MiniBadgeBox(
              label: 'إجمالي المحذوف',
              value: removedMs > 0 ? SilenceEngine.formatArabicDuration(removedMs) : '—',
              color: StudioColors.rose,
            ),
            const SizedBox(width: 8),
            _MiniBadgeBox(
              label: 'المدة النهائية',
              value: SilenceEngine.formatArabicDuration(finalMs),
              color: StudioColors.emerald,
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Mark-In / Mark-Out quick cut card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _pendingCutStartMs != null
                  ? const Color(0xFFFB923C)
                  : StudioColors.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.content_cut_rounded,
                      color: Color(0xFFFB923C), size: 17),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'قص مقطع من وسط الحصة',
                      style: TextStyle(
                        color: StudioColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: StudioColors.sky,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _showAddManualCutByTimeDialog,
                    icon: const Icon(Icons.keyboard_outlined, size: 15),
                    label: const Text('بالوقت', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
              if (_pendingCutStartMs != null) ...[
                const SizedBox(height: 6),
                Text(
                  'تم تحديد بداية القص عند ${SilenceEngine.formatTimestamp(_pendingCutStartMs!)} — حرّك المؤشر لنهاية الجزء ثم اضغط "إنهاء القص".',
                  style: const TextStyle(color: Color(0xFFFB923C), fontSize: 11.5),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _pendingCutStartMs == null
                            ? const Color(0xFFF97316)
                            : StudioColors.cardSoft,
                        foregroundColor: _pendingCutStartMs == null
                            ? StudioColors.bg
                            : StudioColors.textPrimary,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: () {
                        setState(() => _pendingCutStartMs = _positionMs);
                      },
                      icon: const Icon(Icons.first_page_rounded, size: 18),
                      label: Text(
                        _pendingCutStartMs == null
                            ? 'بداية القص (${SilenceEngine.formatTimestamp(_positionMs)})'
                            : 'تغيير البداية (${SilenceEngine.formatTimestamp(_pendingCutStartMs!)})',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _pendingCutStartMs != null
                            ? StudioColors.emerald
                            : StudioColors.cardSoft,
                        foregroundColor: _pendingCutStartMs != null
                            ? StudioColors.bg
                            : StudioColors.textMuted,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: _pendingCutStartMs == null
                          ? null
                          : () {
                              final a = _pendingCutStartMs!;
                              final b = _positionMs;
                              final start = a < b ? a : b;
                              final end = a < b ? b : a;
                              if (end - start < 300) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text('اختر مقطعاً لا يقل عن نصف ثانية')),
                                );
                                return;
                              }
                              _addManualCut(start, end);
                              setState(() => _pendingCutStartMs = null);
                            },
                      icon: const Icon(Icons.last_page_rounded, size: 18),
                      label: const Text(
                        'إنهاء القص هنا',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
              if (_pendingCutStartMs != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _pendingCutStartMs = null),
                    child: const Text('إلغاء التحديد',
                        style: TextStyle(color: StudioColors.rose, fontSize: 11.5)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Trim Start / End card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: hasTrim
                    ? StudioColors.sky.withValues(alpha: 0.5)
                    : StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.crop_rounded, color: StudioColors.sky, size: 17),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'تشذيب بداية ونهاية الحصة (Trim)',
                      style: TextStyle(
                        color: StudioColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (hasTrim)
                    TextButton(
                      onPressed: () => _mutate(
                        _project.copyWith(trimStartMs: 0, trimEndMs: 0),
                        syncPlayer: false,
                      ),
                      child: const Text('إعادة الكل',
                          style: TextStyle(color: StudioColors.rose, fontSize: 11.5)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'النطاق المعتمد: ${SilenceEngine.formatTimestamp(trimStart)} ← ${SilenceEngine.formatTimestamp(trimEnd)}',
                style: const TextStyle(color: StudioColors.sky, fontSize: 11.5),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: StudioColors.sky,
                        side: BorderSide(color: StudioColors.sky.withValues(alpha: 0.5)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () {
                        if (_positionMs >= trimEnd - 1000) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('نقطة البداية يجب أن تكون قبل النهاية')),
                          );
                          return;
                        }
                        _mutate(_project.copyWith(trimStartMs: _positionMs),
                            syncPlayer: false);
                      },
                      icon: const Icon(Icons.skip_next_rounded, size: 16),
                      label: const Text('احذف ما قبل المؤشر',
                          style: TextStyle(fontSize: 11)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: StudioColors.sky,
                        side: BorderSide(color: StudioColors.sky.withValues(alpha: 0.5)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () {
                        if (_positionMs <= trimStart + 1000) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('نقطة النهاية يجب أن تكون بعد البداية')),
                          );
                          return;
                        }
                        _mutate(_project.copyWith(trimEndMs: _positionMs),
                            syncPlayer: false);
                      },
                      icon: const Icon(Icons.skip_previous_rounded, size: 16),
                      label: const Text('احذف ما بعد المؤشر',
                          style: TextStyle(fontSize: 11)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Manual cuts list
        if (sortedCuts.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'لم تضف أي مقاطع للقص اليدوي بعد — استخدم الأزرار بالأعلى أو "بالوقت" لكتابة الدقيقة والثانية مباشرة.',
                textAlign: TextAlign.center,
                style: TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
              ),
            ),
          )
        else ...[
          const Text(
            'المقاطع المحددة للقص (اضغط للقفز إليها):',
            style: TextStyle(color: StudioColors.textSecondary, fontSize: 11.5),
          ),
          const SizedBox(height: 6),
          ...sortedCuts.map((c) => Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: StudioColors.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: const Color(0xFFFB923C).withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => _seekTo(c.startMs),
                      child: Row(
                        children: [
                          const Icon(Icons.play_arrow_rounded,
                              color: Color(0xFFFB923C), size: 16),
                          const SizedBox(width: 4),
                          Text(
                            '${SilenceEngine.formatTimestamp(c.startMs)} ← ${SilenceEngine.formatTimestamp(c.endMs)}',
                            style: const TextStyle(
                              color: StudioColors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '(${SilenceEngine.formatArabicDuration(c.durationMs)})',
                      style: const TextStyle(
                          color: StudioColors.textMuted, fontSize: 11),
                    ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'إلغاء القص',
                      icon: const Icon(Icons.undo_rounded,
                          size: 18, color: StudioColors.rose),
                      onPressed: () {
                        final next = [..._project.manualCuts]
                          ..removeWhere((e) =>
                              e.startMs == c.startMs && e.endMs == c.endMs);
                        _mutate(_project.copyWith(manualCuts: next),
                            syncPlayer: false);
                      },
                    ),
                  ],
                ),
              )),
        ],
      ],
    );
  }

  void _addManualCut(int startMs, int endMs) {
    final s = startMs.clamp(0, _project.durationMs);
    final e = endMs.clamp(0, _project.durationMs);
    if (e <= s + 250) return;
    final next = [..._project.manualCuts, TimeRange(startMs: s, endMs: e)]
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    _lastAutoSkipMs = -1;
    _mutate(_project.copyWith(manualCuts: next), syncPlayer: false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم إضافة قص من ${SilenceEngine.formatTimestamp(s)} إلى ${SilenceEngine.formatTimestamp(e)}',
          ),
        ),
      );
    }
  }

  Future<void> _showAddManualCutByTimeDialog() async {
    final fromCtrl = TextEditingController(text: SilenceEngine.formatTimestamp(_positionMs));
    final toCtrl = TextEditingController(
      text: SilenceEngine.formatTimestamp((_positionMs + 30000).clamp(0, _project.durationMs)),
    );
    String? errorMsg;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: StudioColors.card,
          title: const Text('قص مقطع بالوقت المحدد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'اكتب التوقيت بصيغة mm:ss أو hh:mm:ss (مثلاً 42:10 أو 1:05:30)',
                style: TextStyle(color: StudioColors.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: fromCtrl,
                decoration: const InputDecoration(labelText: 'من (البداية)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: toCtrl,
                decoration: const InputDecoration(labelText: 'إلى (النهاية)'),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(errorMsg!,
                    style: const TextStyle(color: StudioColors.rose, fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final a = SilenceEngine.parseTimestamp(fromCtrl.text);
                final b = SilenceEngine.parseTimestamp(toCtrl.text);
                if (a == null || b == null) {
                  setS(() => errorMsg = 'صيغة الوقت غير صحيحة');
                  return;
                }
                if (b <= a || b > _project.durationMs) {
                  setS(() => errorMsg = 'تأكد أن النهاية بعد البداية وداخل مدة الحصة');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('قص المقطع'),
            ),
          ],
        ),
      ),
    );

    if (ok == true) {
      final a = SilenceEngine.parseTimestamp(fromCtrl.text);
      final b = SilenceEngine.parseTimestamp(toCtrl.text);
      if (a != null && b != null && b > a) {
        _addManualCut(a, b);
      }
    }
  }

  // ===================== TAB 3: SILENCE CUTTER =====================
  Widget _buildSilenceTab() {
    final s = _project.silence;
    final cutCount = s.intervals.where((e) => !e.isKept).length;
    final savedMs = SilenceEngine.totalCutMs(s);
    final newDurMs = (_project.durationMs - savedMs).clamp(0, _project.durationMs);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StudioSectionHeader(
          title: 'قص فترات السكوت تلقائياً',
          subtitle: 'يحلل الصوت بالبث بدون استهلاك رام حتى لو الحصة ساعتين',
          trailing: Switch(
            value: s.enabled,
            onChanged: (v) => _recalculateSilences(enabled: v),
          ),
        ),
        const SizedBox(height: 10),

        // Analyze button / progress
        if (widget.store.isAnalyzing)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: StudioColors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StudioColors.primary.withValues(alpha: 0.4)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.store.analysisStage,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: NativeBridge.cancelAudioAnalysis,
                      child: const Text('إلغاء', style: TextStyle(color: StudioColors.rose)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: widget.store.analysisProgress.clamp(0.02, 1.0),
                    minHeight: 6,
                  ),
                ),
              ],
            ),
          )
        else
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: s.analyzed ? StudioColors.cardSoft : StudioColors.primary,
                foregroundColor: s.analyzed ? StudioColors.textPrimary : StudioColors.bg,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _analyzeAudio,
              icon: Icon(s.analyzed ? Icons.refresh_rounded : Icons.analytics_rounded),
              label: Text(
                s.analyzed ? 'إعادة تحليل صوت الحصة' : 'تحليل صوت الحصة واكتشاف الصمت',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),

        const SizedBox(height: 12),

        // Instant summary row
        if (s.analyzed) ...[
          Row(
            children: [
              _MiniBadgeBox(label: 'فترات القطع', value: '$cutCount', color: StudioColors.rose),
              const SizedBox(width: 8),
              _MiniBadgeBox(
                label: 'الوقت المُوفَّر',
                value: SilenceEngine.formatArabicDuration(savedMs),
                color: StudioColors.emerald,
              ),
              const SizedBox(width: 8),
              _MiniBadgeBox(
                label: 'المدة الجديدة',
                value: SilenceEngine.formatArabicDuration(newDurMs),
                color: StudioColors.primary,
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],

        // Instant sliders (recalculate in <5ms from cached envelope!)
        StudioSliderTile(
          label: 'حساسية الصمت (dB)',
          valueLabel: '${s.thresholdDb.toStringAsFixed(0)} dB',
          value: s.thresholdDb,
          min: -50,
          max: -18,
          divisions: 32,
          onChanged: (v) => _recalculateSilences(thresholdDb: v),
        ),
        StudioSliderTile(
          label: 'أقل مدة سكوت للقص',
          valueLabel: '${(s.minSilenceMs / 1000).toStringAsFixed(1)} ث',
          value: s.minSilenceMs.toDouble(),
          min: 400,
          max: 4500,
          divisions: 41,
          onChanged: (v) => _recalculateSilences(minSilenceMs: v.round()),
        ),
        StudioSliderTile(
          label: 'هامش أمان حول الكلام',
          valueLabel: '${s.paddingMs} ms',
          value: s.paddingMs.toDouble(),
          min: 40,
          max: 420,
          divisions: 19,
          onChanged: (v) => _recalculateSilences(paddingMs: v.round()),
        ),

        if (s.intervals.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'أطول فترات السكوت (اضغط للإبقاء أو القص أو القفز إليها):',
            style: const TextStyle(color: StudioColors.textSecondary, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          ...s.intervals.take(25).map((iv) {
            final idx = s.intervals.indexOf(iv);
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: StudioColors.card,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: iv.isKept
                      ? StudioColors.amber.withValues(alpha: 0.4)
                      : StudioColors.border,
                ),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => _seekTo(iv.startMs),
                    child: Text(
                      '${SilenceEngine.formatTimestamp(iv.startMs)} ← ${SilenceEngine.formatTimestamp(iv.endMs)}',
                      style: const TextStyle(
                        color: StudioColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '(${(iv.durationMs / 1000).toStringAsFixed(1)} ث)',
                    style: const TextStyle(color: StudioColors.textMuted, fontSize: 11),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: () {
                      final next = [...s.intervals];
                      next[idx] = iv.copyWith(isKept: !iv.isKept);
                      _mutate(
                        _project.copyWith(silence: s.copyWith(intervals: next)),
                        syncPlayer: false,
                      );
                    },
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: (iv.isKept ? StudioColors.amber : StudioColors.rose)
                            .withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        iv.isKept ? 'مُبقى' : 'سيُقص',
                        style: TextStyle(
                          color: iv.isKept ? StudioColors.amber : StudioColors.rose,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  // ===================== TAB 3: COLOR & CLARITY =====================
  Widget _buildColorTab() {
    final c = _project.color;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StudioSectionHeader(
          title: 'تصحيح الألوان وحدّة السبورة',
          subtitle: 'معاينة فورية مباشرة على الفيديو قبل التصدير',
          trailing: Switch(
            value: c.enabled,
            onChanged: (v) => _mutate(_project.copyWith(color: c.copyWith(enabled: v))),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: ColorSettings.presets.entries.map((e) {
            return PresetChipButton(
              label: ColorSettings.presetLabels[e.key] ?? e.key,
              selected: c.presetId == e.key,
              onTap: () => _mutate(_project.copyWith(color: e.value)),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        StudioSliderTile(
          label: 'الإضاءة (Brightness)',
          valueLabel: '${(c.brightness * 100).round()}%',
          value: c.brightness,
          min: -0.4,
          max: 0.4,
          onChanged: (v) => _mutate(
              _project.copyWith(color: c.copyWith(enabled: true, presetId: 'custom', brightness: v)),
              pushUndo: false),
        ),
        StudioSliderTile(
          label: 'التباين (Contrast)',
          valueLabel: '${(c.contrast * 100).round()}%',
          value: c.contrast,
          min: -0.4,
          max: 0.4,
          onChanged: (v) => _mutate(
              _project.copyWith(color: c.copyWith(enabled: true, presetId: 'custom', contrast: v)),
              pushUndo: false),
        ),
        StudioSliderTile(
          label: 'التشبّع اللوني (Saturation)',
          valueLabel: '${(c.saturation * 100).round()}%',
          value: c.saturation,
          min: -0.8,
          max: 0.8,
          onChanged: (v) => _mutate(
              _project.copyWith(color: c.copyWith(enabled: true, presetId: 'custom', saturation: v)),
              pushUndo: false),
        ),
        StudioSliderTile(
          label: 'دفء الألوان (Temperature)',
          valueLabel: '${(c.warmth * 100).round()}%',
          value: c.warmth,
          min: -0.35,
          max: 0.35,
          accentColor: StudioColors.amber,
          onChanged: (v) => _mutate(
              _project.copyWith(color: c.copyWith(enabled: true, presetId: 'custom', warmth: v)),
              pushUndo: false),
        ),
        StudioSliderTile(
          label: 'حدّة الخط والنصوص (GLSL Sharpen)',
          valueLabel: '${(c.sharpen * 100).round()}%',
          value: c.sharpen,
          min: 0.0,
          max: 1.0,
          accentColor: StudioColors.sky,
          onChanged: (v) => _mutate(
              _project.copyWith(color: c.copyWith(enabled: true, presetId: 'custom', sharpen: v)),
              pushUndo: false),
        ),
        StudioSliderTile(
          label: 'التظليل السينمائي للأطراف (Vignette)',
          valueLabel: '${(c.vignette * 100).round()}%',
          value: c.vignette,
          min: 0.0,
          max: 0.5,
          onChanged: (v) => _mutate(
              _project.copyWith(color: c.copyWith(enabled: true, presetId: 'custom', vignette: v)),
              pushUndo: false),
        ),
      ],
    );
  }

  // ===================== TAB 4: AUDIO STUDIO =====================
  Widget _buildAudioTab() {
    final a = _project.audio;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StudioSectionHeader(
          title: 'هندسة صوت الاستوديو',
          subtitle: 'إزالة الضوضاء والهمهمة وموازنة صوت الشرح تلقائياً',
          trailing: Switch(
            value: a.enabled,
            onChanged: (v) => _mutate(_project.copyWith(audio: a.copyWith(enabled: v))),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: AudioSettings.presets.entries.map((e) {
            return PresetChipButton(
              label: AudioSettings.presetLabels[e.key] ?? e.key,
              selected: a.presetId == e.key,
              onTap: () => _mutate(_project.copyWith(audio: e.value)),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        _ToggleRow(
          title: 'فلتر قطع الهمهمة (تكييف / مروحة / خبطات)',
          value: a.highPassEnabled,
          onChanged: (v) => _mutate(
              _project.copyWith(audio: a.copyWith(enabled: true, presetId: 'custom', highPassEnabled: v))),
        ),
        _ToggleRow(
          title: 'بوابة عزل الضوضاء أثناء السكوت (Noise Gate)',
          value: a.noiseGateEnabled,
          onChanged: (v) => _mutate(
              _project.copyWith(audio: a.copyWith(enabled: true, presetId: 'custom', noiseGateEnabled: v))),
        ),
        StudioSliderTile(
          label: 'وضوح وإبراز صوت المدرس (Vocal Clarity)',
          valueLabel: '${(a.vocalClarityAmount * 100).round()}%',
          value: a.vocalClarityAmount,
          min: 0.0,
          max: 1.0,
          onChanged: (v) => _mutate(
              _project.copyWith(audio: a.copyWith(enabled: true, presetId: 'custom', vocalClarityEnabled: v > 0.02, vocalClarityAmount: v)),
              pushUndo: false),
        ),
        StudioSliderTile(
          label: 'موازن علو الصوت الذكي (Compressor)',
          valueLabel: '${(a.compressorStrength * 100).round()}%',
          value: a.compressorStrength,
          min: 0.0,
          max: 1.0,
          accentColor: StudioColors.sky,
          onChanged: (v) => _mutate(
              _project.copyWith(audio: a.copyWith(enabled: true, presetId: 'custom', compressorEnabled: v > 0.02, compressorStrength: v)),
              pushUndo: false),
        ),
        StudioSliderTile(
          label: 'تضخيم الصوت العام (Master Gain)',
          valueLabel: '${a.gainDb >= 0 ? "+" : ""}${a.gainDb.toStringAsFixed(1)} dB',
          value: a.gainDb,
          min: -4.0,
          max: 10.0,
          accentColor: StudioColors.amber,
          onChanged: (v) => _mutate(
              _project.copyWith(audio: a.copyWith(enabled: true, presetId: 'custom', gainDb: v)),
              pushUndo: false),
        ),
        const Divider(height: 20),
        _ToggleRow(
          title: 'عزل ضوضاء متكيّف (Adaptive Hiss Denoise)',
          value: a.adaptiveDenoiseEnabled,
          onChanged: (v) => _mutate(_project.copyWith(
              audio: a.copyWith(enabled: true, presetId: 'custom', adaptiveDenoiseEnabled: v))),
        ),
        if (a.adaptiveDenoiseEnabled)
          StudioSliderTile(
            label: 'قوة عزل الهسهسة والمروحة',
            valueLabel: '${(a.adaptiveDenoiseStrength * 100).round()}%',
            value: a.adaptiveDenoiseStrength,
            min: 0.1,
            max: 1.0,
            accentColor: StudioColors.emerald,
            onChanged: (v) => _mutate(
                _project.copyWith(
                    audio: a.copyWith(enabled: true, presetId: 'custom', adaptiveDenoiseStrength: v)),
                pushUndo: false),
          ),
        const Divider(height: 20),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ToggleRow(
                title: 'خلفية صوتية هادية + Auto-Ducking',
                value: _project.music.enabled,
                onChanged: (v) => _mutate(
                  _project.copyWith(music: _project.music.copyWith(enabled: v)),
                  syncPlayer: false,
                ),
              ),
              const Text(
                'تنخفض الموسيقى تلقائياً وقت كلام المدرس وتعود بلطف في الفواصل والإنترو.',
                style: TextStyle(color: StudioColors.textSecondary, fontSize: 11),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final res = await NativeBridge.pickAudio();
                        if (res == null) return;
                        _mutate(
                          _project.copyWith(
                            music: _project.music.copyWith(
                              enabled: true,
                              audioUri: res['uri'] as String,
                              displayName: res['displayName'] as String?,
                            ),
                          ),
                          syncPlayer: false,
                        );
                      },
                      icon: const Icon(Icons.music_note_rounded, size: 16),
                      label: Text(
                        _project.music.displayName ?? 'اختر ملف صوتي (MP3/M4A)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  if (_project.music.audioUri != null)
                    IconButton(
                      onPressed: () => _mutate(
                        _project.copyWith(
                          music: _project.music.copyWith(
                            enabled: false,
                            audioUri: null,
                            displayName: null,
                          ),
                        ),
                        syncPlayer: false,
                      ),
                      icon: const Icon(Icons.close_rounded, color: StudioColors.rose, size: 18),
                    ),
                ],
              ),
              if (_project.music.enabled && _project.music.audioUri != null) ...[
                StudioSliderTile(
                  label: 'مستوى الخلفية الصوتية',
                  valueLabel: '${(_project.music.volume * 100).round()}%',
                  value: _project.music.volume,
                  min: 0.05,
                  max: 0.55,
                  accentColor: StudioColors.amber,
                  onChanged: (v) => _mutate(
                    _project.copyWith(music: _project.music.copyWith(volume: v)),
                    pushUndo: false,
                    syncPlayer: false,
                  ),
                ),
                StudioSliderTile(
                  label: 'قوة الخفض وقت الكلام (Ducking)',
                  valueLabel: '${(_project.music.duckingStrength * 100).round()}%',
                  value: _project.music.duckingStrength,
                  min: 0.2,
                  max: 0.95,
                  onChanged: (v) => _mutate(
                    _project.copyWith(music: _project.music.copyWith(duckingStrength: v)),
                    pushUndo: false,
                    syncPlayer: false,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ===================== TAB 6: PRIVACY BLUR MASKS =====================
  Widget _buildBlurTab() {
    final regions = _project.blurRegions;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StudioSectionHeader(
          title: 'تغطية وتمويه الخصوصية (Blur)',
          subtitle: 'أخفِ الإشعارات أو أرقام الهاتف أو أي جزء في تسجيل الشاشة بـ GLSL Blur حقيقي (حتى 6 مناطق)',
          trailing: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StudioColors.primary,
              foregroundColor: StudioColors.bg,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: regions.length >= 6
                ? null
                : () {
                    final r = BlurRegion(
                      id: 'blur_${DateTime.now().millisecondsSinceEpoch}',
                      label: 'منطقة تمويه ${regions.length + 1}',
                      x: 0.08 + (regions.length * 0.04) % 0.3,
                      y: 0.06 + (regions.length * 0.08) % 0.4,
                      width: 0.30,
                      height: 0.14,
                      strength: 0.85,
                    );
                    _mutate(_project.copyWith(blurRegions: [...regions, r]));
                  },
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('إضافة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ),
        const SizedBox(height: 12),
        if (regions.isEmpty)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'لا توجد مناطق تمويه حالياً. اضغط «إضافة» لإخفاء أي جزء يظهر في الفيديو مباشرةً.',
                textAlign: TextAlign.center,
                style: TextStyle(color: StudioColors.textMuted, fontSize: 12),
              ),
            ),
          )
        else
          ...regions.map((r) {
            void updateRegion(BlurRegion next) {
              final list = _project.blurRegions
                  .map((e) => e.id == r.id ? next : e)
                  .toList();
              _mutate(_project.copyWith(blurRegions: list), pushUndo: false);
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: StudioColors.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: StudioColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.blur_on_rounded, color: StudioColors.sky, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          r.label,
                          style: const TextStyle(
                              color: StudioColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline_rounded, color: StudioColors.rose, size: 18),
                        onPressed: () {
                          final next = _project.blurRegions.where((e) => e.id != r.id).toList();
                          _mutate(_project.copyWith(blurRegions: next));
                        },
                      ),
                    ],
                  ),
                  StudioSliderTile(
                    label: 'أفقي (X)',
                    valueLabel: '${(r.x * 100).round()}%',
                    value: r.x,
                    min: 0.0,
                    max: 0.9,
                    onChanged: (v) => updateRegion(r.copyWith(x: v)),
                  ),
                  StudioSliderTile(
                    label: 'رأسي (Y)',
                    valueLabel: '${(r.y * 100).round()}%',
                    value: r.y,
                    min: 0.0,
                    max: 0.9,
                    onChanged: (v) => updateRegion(r.copyWith(y: v)),
                  ),
                  StudioSliderTile(
                    label: 'العرض',
                    valueLabel: '${(r.width * 100).round()}%',
                    value: r.width,
                    min: 0.06,
                    max: 0.95,
                    accentColor: StudioColors.sky,
                    onChanged: (v) => updateRegion(r.copyWith(width: v)),
                  ),
                  StudioSliderTile(
                    label: 'الارتفاع',
                    valueLabel: '${(r.height * 100).round()}%',
                    value: r.height,
                    min: 0.05,
                    max: 0.65,
                    accentColor: StudioColors.sky,
                    onChanged: (v) => updateRegion(r.copyWith(height: v)),
                  ),
                  StudioSliderTile(
                    label: 'قوة التمويه',
                    valueLabel: '${(r.strength * 100).round()}%',
                    value: r.strength,
                    min: 0.25,
                    max: 1.0,
                    accentColor: StudioColors.amber,
                    onChanged: (v) => updateRegion(r.copyWith(strength: v)),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  // ===================== TAB 7: ARABIC SUBTITLES & SRT =====================
  Widget _buildSubtitlesTab() {
    final sub = _project.subtitles;
    final sorted = [...sub.cues]..sort((a, b) => a.startMs.compareTo(b.startMs));

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StudioSectionHeader(
          title: 'الترجمة والكابشن العربي (SRT)',
          subtitle: 'استورد ملف .srt أو أضف سطوراً يدوياً مع حرق عربي RTL على الفيديو وتصدير ملف SRT',
          trailing: Switch(
            value: sub.enabled,
            onChanged: (v) => _mutate(
              _project.copyWith(subtitles: sub.copyWith(enabled: v)),
              syncPlayer: false,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: StudioColors.primary,
                foregroundColor: StudioColors.bg,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                final res = await NativeBridge.pickSrt();
                if (res == null) return;
                final parsed = SilenceEngine.parseSrt(res['content'] as String? ?? '');
                if (parsed.isEmpty) {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('الملف لا يحتوي على سطور SRT صالحة')),
                  );
                  return;
                }
                _mutate(
                  _project.copyWith(
                    subtitles: sub.copyWith(enabled: true, cues: parsed),
                  ),
                  syncPlayer: false,
                );
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('تم استيراد ${parsed.length} سطر ترجمة بنجاح')),
                );
              },
              icon: const Icon(Icons.upload_file_rounded, size: 17),
              label: const Text('استيراد SRT', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
            OutlinedButton.icon(
              onPressed: _showAddSubtitleDialog,
              icon: const Icon(Icons.add_comment_outlined, size: 16),
              label: Text('إضافة عند ${SilenceEngine.formatTimestamp(_positionMs)}',
                  style: const TextStyle(fontSize: 12)),
            ),
            if (sorted.isNotEmpty)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: StudioColors.amber,
                  side: BorderSide(color: StudioColors.amber.withValues(alpha: 0.6)),
                ),
                onPressed: () async {
                  final mapped = SilenceEngine.mapCuesToEditedTimeline(_project);
                  final srt = SilenceEngine.formatSrt(mapped.isNotEmpty ? mapped : sorted);
                  await Clipboard.setData(ClipboardData(text: srt));
                  await NativeBridge.saveSrtText(_project.title, srt);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('تم نسخ وتصدير ملف SRT داخل Documents/HessaCut')),
                  );
                },
                icon: const Icon(Icons.save_alt_rounded, size: 16),
                label: const Text('تصدير SRT', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
        const SizedBox(height: 10),
        _ToggleRow(
          title: 'حرق الترجمة العربية على الفيديو أثناء التصدير',
          value: sub.burnIn,
          onChanged: (v) => _mutate(
            _project.copyWith(subtitles: sub.copyWith(burnIn: v)),
            syncPlayer: false,
          ),
        ),
        StudioSliderTile(
          label: 'حجم خط الترجمة',
          valueLabel: '${(sub.fontSizeScale * 100).round()}%',
          value: sub.fontSizeScale,
          min: 0.75,
          max: 1.45,
          onChanged: (v) => _mutate(
            _project.copyWith(subtitles: sub.copyWith(fontSizeScale: v)),
            pushUndo: false,
            syncPlayer: false,
          ),
        ),
        const SizedBox(height: 6),
        if (sorted.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'لا توجد سطور ترجمة بعد. استورد ملف .srt أو أضف سطوراً عند أي لحظة في الحصة.',
              textAlign: TextAlign.center,
              style: TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
            ),
          )
        else
          ...sorted.take(40).map((c) => Container(
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: StudioColors.card,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: StudioColors.border),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => _seekTo(c.startMs),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: StudioColors.sky.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          SilenceEngine.formatTimestamp(c.startMs),
                          style: const TextStyle(color: StudioColors.sky, fontSize: 10.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        c.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: StudioColors.textPrimary, fontSize: 12),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, color: StudioColors.rose, size: 17),
                      onPressed: () {
                        final next = sub.cues.where((e) => e.id != c.id).toList();
                        _mutate(
                          _project.copyWith(subtitles: sub.copyWith(cues: next)),
                          syncPlayer: false,
                        );
                      },
                    ),
                  ],
                ),
              )),
      ],
    );
  }

  Future<void> _showAddSubtitleDialog() async {
    final textCtrl = TextEditingController();
    final durCtrl = TextEditingController(text: '4');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.card,
        title: Text('إضافة ترجمة عند ${SilenceEngine.formatTimestamp(_positionMs)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: textCtrl,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'نص الترجمة بالعربي'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: durCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'مدة الظهور (بالثواني)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إضافة')),
        ],
      ),
    );
    if (ok == true && textCtrl.text.trim().isNotEmpty) {
      final durSec = (int.tryParse(durCtrl.text.trim()) ?? 4).clamp(1, 20);
      final cue = SubtitleCue(
        id: 'cue_${DateTime.now().millisecondsSinceEpoch}',
        startMs: _positionMs,
        endMs: (_positionMs + durSec * 1000).clamp(0, _project.durationMs),
        text: textCtrl.text.trim(),
      );
      _mutate(
        _project.copyWith(
          subtitles: _project.subtitles.copyWith(
            enabled: true,
            cues: [..._project.subtitles.cues, cue],
          ),
        ),
        syncPlayer: false,
      );
    }
  }

  // ===================== TAB 9: SPEED, ASPECT RATIO, REELS & TRANSITIONS =====================
  Widget _buildFormatSpeedTab() {
    final finalMs = SilenceEngine.finalEditedDurationMs(_project);
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const StudioSectionHeader(
          title: 'السرعة والأبعاد والانتقالات',
          subtitle: 'عدّل سرعة الحصة مع الحفاظ على طبيعة الصوت، أو جهّزها كفيديو Reels / Shorts 9:16',
        ),
        const SizedBox(height: 12),

        // Global Lecture Speed
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.speed_rounded, color: StudioColors.primary, size: 18),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text('سرعة الحصة النهائية (مع نبرة صوت طبيعية)',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                  StudioPillBadge(
                    label: SilenceEngine.formatArabicDuration(finalMs),
                    color: StudioColors.emerald,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [0.85, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0].map((sp) {
                  return PresetChipButton(
                    label: '${sp}x',
                    selected: (_project.playbackSpeed - sp).abs() < 0.02,
                    onTap: () {
                      setState(() => _speed = sp);
                      _playerChannel?.invokeMethod('setSpeed', {'speed': sp});
                      _mutate(_project.copyWith(playbackSpeed: sp), syncPlayer: false);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Aspect Ratio & Reels Crop
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.aspect_ratio_rounded, color: StudioColors.sky, size: 18),
                  SizedBox(width: 6),
                  Text('أبعاد الفيديو (يوتيوب / Reels / تيك توك)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  ('original', 'الأصلية'),
                  ('16:9', '16:9 يوتيوب'),
                  ('9:16', '9:16 ريلز'),
                  ('1:1', '1:1 مربع'),
                ].map((e) {
                  return PresetChipButton(
                    label: e.$2,
                    selected: _project.aspectRatio == e.$1,
                    color: StudioColors.sky,
                    onTap: () => _mutate(_project.copyWith(aspectRatio: e.$1), syncPlayer: false),
                  );
                }).toList(),
              ),
              if (_project.aspectRatio != 'original') ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  children: [
                    ('fit', 'احتواء كامل (Fit)'),
                    ('crop', 'ملء وقص (Crop)'),
                  ].map((e) {
                    return PresetChipButton(
                      label: e.$2,
                      selected: _project.cropMode == e.$1,
                      color: StudioColors.amber,
                      onTap: () => _mutate(_project.copyWith(cropMode: e.$1), syncPlayer: false),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Dip-to-Black Transition
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.gradient_rounded, color: StudioColors.amber, size: 18),
                  SizedBox(width: 6),
                  Text('انتقال الدخول والخروج (Dip-to-Black)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                children: [
                  (0, 'بدون'),
                  (500, '0.5 ث'),
                  (900, '0.9 ث'),
                  (1400, '1.4 ث'),
                ].map((e) {
                  return PresetChipButton(
                    label: e.$2,
                    selected: _project.dipToBlackMs == e.$1,
                    color: StudioColors.amber,
                    onTap: () => _mutate(_project.copyWith(dipToBlackMs: e.$1), syncPlayer: false),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===================== TAB 8: INTRO / OUTRO / BRANDING =====================
  Widget _buildBrandingTab() {
    final b = _project.branding;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const StudioSectionHeader(
          title: 'الإنترو والخاتمة والهوية البصرية',
          subtitle: 'ارفع فيديو إنترو جاهز أو خلّي التطبيق يولّد بطاقة عربية احترافية باسمك وعنوان الحصة',
        ),
        const SizedBox(height: 12),

        // Intro & Outro switches + pickers
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            children: [
              _ToggleRow(
                title: 'بطاقة مقدمة (Intro) عربية تلقائية',
                value: b.autoIntroEnabled,
                onChanged: (v) =>
                    _mutate(_project.copyWith(branding: b.copyWith(autoIntroEnabled: v))),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final res = await NativeBridge.pickVideo();
                        if (res == null) return;
                        _mutate(_project.copyWith(
                          branding: b.copyWith(
                            introClipUri: res['uri'] as String,
                            introClipName: res['displayName'] as String?,
                          ),
                        ));
                      },
                      icon: const Icon(Icons.video_file_outlined, size: 16),
                      label: Text(
                        b.introClipName ?? 'أو اختر فيديو إنترو',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'معاينة البطاقة',
                    onPressed: () => _previewGeneratedCard('intro'),
                    icon: const Icon(Icons.remove_red_eye_outlined, size: 18),
                  ),
                  if (b.introClipUri != null)
                    IconButton(
                      onPressed: () => _mutate(_project.copyWith(
                          branding: b.copyWith(introClipUri: null, introClipName: null))),
                      icon: const Icon(Icons.close_rounded, color: StudioColors.rose, size: 18),
                    ),
                ],
              ),
              const Divider(height: 18),
              _ToggleRow(
                title: 'بطاقة خاتمة (Outro) عربية تلقائية',
                value: b.autoOutroEnabled,
                onChanged: (v) =>
                    _mutate(_project.copyWith(branding: b.copyWith(autoOutroEnabled: v))),
              ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final res = await NativeBridge.pickVideo();
                        if (res == null) return;
                        _mutate(_project.copyWith(
                          branding: b.copyWith(
                            outroClipUri: res['uri'] as String,
                            outroClipName: res['displayName'] as String?,
                          ),
                        ));
                      },
                      icon: const Icon(Icons.video_file_outlined, size: 16),
                      label: Text(
                        b.outroClipName ?? 'أو اختر فيديو أوترو',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'معاينة الخاتمة',
                    onPressed: () => _previewGeneratedCard('outro'),
                    icon: const Icon(Icons.remove_red_eye_outlined, size: 18),
                  ),
                  if (b.outroClipUri != null)
                    IconButton(
                      onPressed: () => _mutate(_project.copyWith(
                          branding: b.copyWith(outroClipUri: null, outroClipName: null))),
                      icon: const Icon(Icons.close_rounded, color: StudioColors.rose, size: 18),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Text details
        TextField(
          controller: _lessonCtrl,
          decoration: const InputDecoration(labelText: 'عنوان الحصة'),
          onChanged: (v) =>
              _mutate(_project.copyWith(branding: b.copyWith(lessonTitle: v)), pushUndo: false),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _teacherCtrl,
                decoration: const InputDecoration(labelText: 'اسم المدرس'),
                onChanged: (v) => _mutate(
                    _project.copyWith(branding: b.copyWith(teacherName: v)),
                    pushUndo: false),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _subjectCtrl,
                decoration: const InputDecoration(labelText: 'المادة'),
                onChanged: (v) => _mutate(
                    _project.copyWith(branding: b.copyWith(subjectName: v)),
                    pushUndo: false),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _badgeCtrl,
          decoration: const InputDecoration(labelText: 'شارة الحلقة (مثلاً: الوحدة 3 • المحاضرة 2)'),
          onChanged: (v) => _mutate(
              _project.copyWith(branding: b.copyWith(episodeBadge: v)),
              pushUndo: false),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _outroCtrl,
          decoration: const InputDecoration(labelText: 'رسالة الخاتمة'),
          onChanged: (v) => _mutate(
              _project.copyWith(branding: b.copyWith(outroMessage: v)),
              pushUndo: false),
        ),
        const SizedBox(height: 12),

        // Accent color picker
        const Text('لون الهوية',
            style: TextStyle(color: StudioColors.textSecondary, fontSize: 12)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          children: StudioColors.accentPalette.map((col) {
            final hex = StudioColors.colorToHex(col);
            final sel = hex == b.accentColorHex;
            return GestureDetector(
              onTap: () => _mutate(_project.copyWith(branding: b.copyWith(accentColorHex: hex))),
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: col,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: sel ? Colors.white : Colors.transparent,
                    width: 2.5,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),

        // Logo / Watermark section
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'الشعار / العلامة المائية (Logo)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                  if (b.logoUri != null)
                    TextButton(
                      onPressed: () => _mutate(_project.copyWith(
                          branding: b.copyWith(logoUri: null, logoName: null))),
                      child: const Text('إزالة', style: TextStyle(color: StudioColors.rose)),
                    ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final res = await NativeBridge.pickImage();
                  if (res == null) return;
                  _mutate(_project.copyWith(
                    branding: b.copyWith(
                      logoUri: res['uri'] as String,
                      logoName: res['displayName'] as String?,
                    ),
                  ));
                },
                icon: const Icon(Icons.image_outlined, size: 17),
                label: Text(b.logoName ?? 'اختر صورة اللوجو (PNG شفاف أفضل)'),
              ),
              if (b.logoUri != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    ('topLeft', 'أعلى اليسار'),
                    ('topRight', 'أعلى اليمين'),
                    ('bottomLeft', 'أسفل اليسار'),
                    ('bottomRight', 'أسفل اليمين'),
                  ]
                      .map((e) => PresetChipButton(
                            label: e.$2,
                            selected: b.logoCorner == e.$1,
                            onTap: () => _mutate(
                                _project.copyWith(branding: b.copyWith(logoCorner: e.$1))),
                          ))
                      .toList(),
                ),
                StudioSliderTile(
                  label: 'حجم اللوجو',
                  valueLabel: '${(b.logoScale * 100).round()}%',
                  value: b.logoScale,
                  min: 0.06,
                  max: 0.28,
                  onChanged: (v) => _mutate(
                      _project.copyWith(branding: b.copyWith(logoScale: v)),
                      pushUndo: false),
                ),
                StudioSliderTile(
                  label: 'شفافية اللوجو',
                  valueLabel: '${(b.logoOpacity * 100).round()}%',
                  value: b.logoOpacity,
                  min: 0.15,
                  max: 1.0,
                  onChanged: (v) => _mutate(
                      _project.copyWith(branding: b.copyWith(logoOpacity: v)),
                      pushUndo: false),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Lower-third banner
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ToggleRow(
                title: 'شريط اسم المدرس بداية الحصة (Lower-Third)',
                value: b.lowerThirdEnabled,
                onChanged: (v) =>
                    _mutate(_project.copyWith(branding: b.copyWith(lowerThirdEnabled: v))),
              ),
              if (b.lowerThirdEnabled) ...[
                Wrap(
                  spacing: 6,
                  children: [
                    ('glass', 'زجاجي'),
                    ('accentBar', 'شريط أنيق'),
                    ('minimalPill', 'كبسولة'),
                  ]
                      .map((e) => PresetChipButton(
                            label: e.$2,
                            selected: b.lowerThirdStyle == e.$1,
                            onTap: () => _mutate(_project.copyWith(
                                branding: b.copyWith(lowerThirdStyle: e.$1))),
                          ))
                      .toList(),
                ),
                StudioSliderTile(
                  label: 'مدة ظهور الشريط',
                  valueLabel: '${(b.lowerThirdDurationMs / 1000).round()} ث',
                  value: b.lowerThirdDurationMs.toDouble(),
                  min: 3000,
                  max: 20000,
                  divisions: 17,
                  onChanged: (v) => _mutate(
                      _project.copyWith(
                          branding: b.copyWith(lowerThirdDurationMs: v.round())),
                      pushUndo: false),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ===================== TAB 6: CHAPTERS =====================
  Widget _buildChaptersTab() {
    final sorted = [..._project.chapters]..sort((a, b) => a.timeMs.compareTo(b.timeMs));
    final ytText = SilenceEngine.formatYouTubeChapters(_project);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        StudioSectionHeader(
          title: 'فصول الحصة (YouTube Chapters)',
          subtitle: 'التوقيتات تُحسب تلقائياً بعد قص الصمت وإضافة الإنترو',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: StudioColors.primary,
                  foregroundColor: StudioColors.bg,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                ),
                onPressed: _addChapterAtPlayhead,
                icon: const Icon(Icons.add_location_alt_outlined, size: 17),
                label: Text(
                  'إضافة عند ${SilenceEngine.formatTimestamp(_positionMs)}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () {
                if (_project.silence.intervals.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('حلّل الصوت أولاً لاقتراح الفصول تلقائياً')),
                  );
                  return;
                }
                final suggested = SilenceEngine.suggestChapters(
                  silences: _project.silence.intervals,
                  durationMs: _project.durationMs,
                );
                _mutate(_project.copyWith(chapters: suggested), syncPlayer: false);
              },
              icon: const Icon(Icons.auto_awesome_rounded, size: 16),
              label: const Text('اقتراح', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...sorted.map((ch) => Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: StudioColors.card,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: StudioColors.border),
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => _seekTo(ch.timeMs),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: StudioColors.amber.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        SilenceEngine.formatTimestamp(ch.timeMs),
                        style: const TextStyle(
                          color: StudioColors.amber,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ch.title,
                      style: const TextStyle(
                          color: StudioColors.textPrimary, fontSize: 13),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    onPressed: () => _renameChapterDialog(ch),
                  ),
                  if (ch.timeMs > 0)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded,
                          size: 17, color: StudioColors.rose),
                      onPressed: () {
                        final next = [..._project.chapters]
                          ..removeWhere((e) => e.id == ch.id);
                        _mutate(_project.copyWith(chapters: next), syncPlayer: false);
                      },
                    ),
                ],
              ),
            )),
        if (ytText.isNotEmpty) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: StudioColors.amber,
              side: BorderSide(color: StudioColors.amber.withValues(alpha: 0.55)),
            ),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: ytText));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('تم نسخ فصول اليوتيوب جاهزة للوصف')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('نسخ قائمة فصول اليوتيوب'),
          ),
        ],
      ],
    );
  }

  Widget _buildToolDock() {
    return Container(
      height: 64,
      decoration: const BoxDecoration(
        color: StudioColors.bg,
        border: Border(top: BorderSide(color: StudioColors.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: List.generate(_tools.length, (i) {
            final sel = i == _activeTool;
            return InkWell(
              onTap: () => setState(() => _activeTool = i),
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 66,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: sel
                            ? StudioColors.primary.withValues(alpha: 0.16)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _tools[i].$1,
                        size: 20,
                        color: sel ? StudioColors.primary : StudioColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _tools[i].$2,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: sel ? StudioColors.primary : StudioColors.textSecondary,
                        fontSize: 10.5,
                        fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Future<void> _previewGeneratedCard(String kind) async {
    try {
      final path = await NativeBridge.previewTitleCard(
        branding: _project.branding.toJson(),
        kind: kind,
      );
      if (path == null || !mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: StudioColors.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  kind == 'outro' ? 'معاينة بطاقة الخاتمة' : 'معاينة بطاقة المقدمة',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(path), fit: BoxFit.contain),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذرت المعاينة: $e')));
    }
  }

  Future<void> _renameProjectDialog() async {
    final ctrl = TextEditingController(text: _project.title);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.card,
        title: const Text('تعديل اسم الحصة'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      _mutate(_project.copyWith(title: ctrl.text.trim()), syncPlayer: false);
    }
  }

  Future<void> _addChapterAtPlayhead() async {
    final ctrl = TextEditingController(text: 'محور جديد');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.card,
        title: Text('إضافة فصل عند ${SilenceEngine.formatTimestamp(_positionMs)}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'عنوان الفصل'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إضافة')),
        ],
      ),
    );
    if (ok == true) {
      final ch = ChapterMarker(
        id: 'ch_${DateTime.now().millisecondsSinceEpoch}',
        title: ctrl.text.trim().isEmpty ? 'فصل جديد' : ctrl.text.trim(),
        timeMs: _positionMs,
      );
      _mutate(_project.copyWith(chapters: [..._project.chapters, ch]), syncPlayer: false);
    }
  }

  Future<void> _renameChapterDialog(ChapterMarker ch) async {
    final ctrl = TextEditingController(text: ch.title);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.card,
        title: const Text('تعديل عنوان الفصل'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      final next = _project.chapters
          .map((e) => e.id == ch.id ? e.copyWith(title: ctrl.text.trim()) : e)
          .toList();
      _mutate(_project.copyWith(chapters: next), syncPlayer: false);
    }
  }
}

class _ModeCard extends StatelessWidget {
  final LectureType type;
  final bool selected;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ModeCard({
    required this.type,
    required this.selected,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.16) : StudioColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? color : StudioColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? color : StudioColors.textSecondary, size: 22),
              const SizedBox(height: 6),
              Text(
                type.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? color : StudioColors.textPrimary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniBadgeBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniBadgeBox({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.11),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
            Text(
              label,
              style: const TextStyle(color: StudioColors.textSecondary, fontSize: 9.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _ToggleRow({required this.title, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: StudioColors.textPrimary,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}
