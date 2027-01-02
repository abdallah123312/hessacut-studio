import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/studio_models.dart';
import 'native_bridge.dart';
import 'silence_engine.dart';

class ExportJobState {
  final bool isRunning;
  final double progress;
  final int percent;
  final String stage;
  final int etaSeconds;
  final String? errorMessage;
  final bool completed;
  final ExportedRecord? result;

  const ExportJobState({
    this.isRunning = false,
    this.progress = 0,
    this.percent = 0,
    this.stage = '',
    this.etaSeconds = -1,
    this.errorMessage,
    this.completed = false,
    this.result,
  });

  ExportJobState copyWith({
    bool? isRunning,
    double? progress,
    int? percent,
    String? stage,
    int? etaSeconds,
    String? errorMessage,
    bool? completed,
    ExportedRecord? result,
    bool clearError = false,
  }) =>
      ExportJobState(
        isRunning: isRunning ?? this.isRunning,
        progress: progress ?? this.progress,
        percent: percent ?? this.percent,
        stage: stage ?? this.stage,
        etaSeconds: etaSeconds ?? this.etaSeconds,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        completed: completed ?? this.completed,
        result: result ?? this.result,
      );
}

class StudioStore extends ChangeNotifier {
  static const _projectsKey = 'projects_v1';
  static const _kitsKey = 'brand_kits_v1';
  static const _exportsKey = 'exports_v1';

  List<LectureProject> projects = [];
  List<BrandKit> brandKits = [];
  List<ExportedRecord> exports = [];
  bool initialized = false;

  // Live analysis progress
  bool isAnalyzing = false;
  double analysisProgress = 0;
  String analysisStage = '';

  // Live export state
  ExportJobState exportState = const ExportJobState();
  LectureProject? _activeExportProject;

  StreamSubscription<Map<String, dynamic>>? _eventSub;

  Future<void> init() async {
    if (initialized) return;
    try {
      final pJson = await NativeBridge.readStore(_projectsKey);
      if (pJson != null && pJson.isNotEmpty) {
        final decoded = jsonDecode(pJson) as List;
        projects = decoded
            .map((e) => LectureProject.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList()
          ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
      }
      final kJson = await NativeBridge.readStore(_kitsKey);
      if (kJson != null && kJson.isNotEmpty) {
        final decoded = jsonDecode(kJson) as List;
        brandKits = decoded
            .map((e) => BrandKit.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
      final eJson = await NativeBridge.readStore(_exportsKey);
      if (eJson != null && eJson.isNotEmpty) {
        final decoded = jsonDecode(eJson) as List;
        exports = decoded
            .map((e) => ExportedRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList()
          ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      }
    } catch (_) {
      // Safe fallback when running in widget tests or fresh install
    }

    if (brandKits.isEmpty) {
      brandKits = _defaultBrandKits();
      await _persistKits();
    }

    _listenNativeEvents();
    initialized = true;
    notifyListeners();
  }

  void _listenNativeEvents() {
    try {
      _eventSub?.cancel();
      _eventSub = NativeBridge.events.listen((event) {
        final type = event['type'] as String?;
        switch (type) {
          case 'analysisProgress':
            isAnalyzing = true;
            analysisProgress = (event['progress'] as num?)?.toDouble() ?? 0;
            analysisStage = event['stage'] as String? ?? 'جاري تحليل الصوت...';
            notifyListeners();
            break;
          case 'exportProgress':
            exportState = exportState.copyWith(
              isRunning: true,
              completed: false,
              clearError: true,
              progress: (event['progress'] as num?)?.toDouble() ?? 0,
              percent: (event['percent'] as num?)?.toInt() ?? 0,
              stage: event['stage'] as String? ?? 'جاري التصدير...',
              etaSeconds: (event['etaSeconds'] as num?)?.toInt() ?? -1,
            );
            notifyListeners();
            break;
          case 'exportComplete':
            final proj = _activeExportProject;
            final chaptersText =
                proj != null ? SilenceEngine.formatYouTubeChapters(proj) : '';
            final record = ExportedRecord(
              id: 'exp_${DateTime.now().millisecondsSinceEpoch}',
              title: proj?.title ?? (event['displayName'] as String? ?? 'حصة ممنتجة'),
              uri: event['uri'] as String? ?? '',
              displayName: event['displayName'] as String? ?? 'lesson.mp4',
              folder: event['folder'] as String? ?? 'Movies/HessaCut',
              sizeBytes: (event['sizeBytes'] as num?)?.toInt() ?? 0,
              durationMs: (event['durationMs'] as num?)?.toInt() ?? 0,
              originalDurationMs: (event['originalDurationMs'] as num?)?.toInt() ?? 0,
              elapsedSeconds: (event['elapsedSeconds'] as num?)?.toInt() ?? 0,
              chaptersText: chaptersText.isEmpty ? null : chaptersText,
              createdAtMs: DateTime.now().millisecondsSinceEpoch,
            );
            exports.insert(0, record);
            _persistExports();
            exportState = ExportJobState(
              isRunning: false,
              progress: 1.0,
              percent: 100,
              stage: 'تم حفظ الحصة في المعرض بنجاح',
              completed: true,
              result: record,
            );
            notifyListeners();
            break;
          case 'exportError':
            exportState = ExportJobState(
              isRunning: false,
              progress: 0,
              percent: 0,
              stage: 'فشل التصدير',
              errorMessage: event['message'] as String? ?? 'حدث خطأ غير متوقع',
            );
            notifyListeners();
            break;
          case 'exportCancelled':
            exportState = const ExportJobState(
              isRunning: false,
              stage: 'تم إلغاء التصدير',
            );
            notifyListeners();
            break;
        }
      });
    } catch (_) {}
  }

  // Stats for Dashboard
  int get totalMinutesSaved {
    var ms = exports.fold<int>(0, (s, e) => s + e.savedMs);
    if (ms == 0) {
      ms = projects.fold<int>(0, (s, p) => s + SilenceEngine.totalRemovedMs(p));
    }
    return (ms / 60000).round();
  }

  int get totalExportBytes => exports.fold<int>(0, (s, e) => s + e.sizeBytes);

  Future<LectureProject?> importNewLecture({
    required LectureType initialType,
    BrandKit? kit,
  }) async {
    final meta = await NativeBridge.pickVideo();
    if (meta == null) return null;

    final rawName = (meta['displayName'] as String? ?? 'حصة جديدة.mp4');
    final cleanTitle = rawName.replaceAll(RegExp(r'\.[^.]+$'), '').replaceAll('_', ' ');
    final id = 'proj_${DateTime.now().millisecondsSinceEpoch}';

    final defaultColor = kit?.color ??
        (initialType == LectureType.screenRecording
            ? ColorSettings.presets['screen']!
            : ColorSettings.presets['whiteboard']!);
    final defaultAudio = kit?.audio ?? AudioSettings.presets['podcast']!;
    final defaultBranding = (kit?.branding ?? const BrandingSettings()).copyWith(
      lessonTitle: cleanTitle,
    );

    final project = LectureProject(
      id: id,
      title: cleanTitle,
      videoUri: meta['uri'] as String,
      displayName: rawName,
      thumbnailPath: meta['thumbnailPath'] as String?,
      durationMs: (meta['durationMs'] as num?)?.toInt() ?? 0,
      width: (meta['width'] as num?)?.toInt() ?? 1280,
      height: (meta['height'] as num?)?.toInt() ?? 720,
      sizeBytes: (meta['sizeBytes'] as num?)?.toInt() ?? 0,
      hasAudio: meta['hasAudio'] as bool? ?? true,
      lectureType: initialType,
      color: defaultColor,
      audio: defaultAudio,
      silence: SilenceSettings(
        enabled: true,
        thresholdDb: kit?.defaultSilenceDb ?? -34.0,
        minSilenceMs: kit?.defaultMinSilenceMs ?? 950,
      ),
      branding: defaultBranding,
      chapters: const [
        ChapterMarker(
          id: 'ch_start',
          title: 'المقدمة وبداية الشرح',
          timeMs: 0,
          isAuto: true,
        ),
      ],
      updatedAtMs: DateTime.now().millisecondsSinceEpoch,
    );

    projects.insert(0, project);
    await _persistProjects();
    notifyListeners();
    return project;
  }

  Future<void> upsertProject(LectureProject project) async {
    final idx = projects.indexWhere((p) => p.id == project.id);
    if (idx >= 0) {
      projects[idx] = project;
    } else {
      projects.insert(0, project);
    }
    projects.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    await _persistProjects();
    notifyListeners();
  }

  Future<void> deleteProject(String id) async {
    projects.removeWhere((p) => p.id == id);
    await _persistProjects();
    notifyListeners();
  }

  Future<LectureProject> runSilenceAnalysis(LectureProject project) async {
    isAnalyzing = true;
    analysisProgress = 0.02;
    analysisStage = 'جاري فحص المسار الصوتي للحصة...';
    notifyListeners();
    try {
      final res = await NativeBridge.analyzeAudio(
        uri: project.videoUri,
        frameMs: project.silence.frameMs,
        waveformBuckets: 320,
      );
      final dbLevels = (res['dbLevels'] as List? ?? [])
          .map((e) => (e as num).toDouble())
          .toList();
      final peaks = (res['waveformPeaks'] as List? ?? [])
          .map((e) => (e as num).toDouble())
          .toList();
      final analyzedDur = (res['durationMs'] as num?)?.toInt() ?? project.durationMs;
      final avgDb = (res['averageDb'] as num?)?.toDouble() ?? -28.0;
      final peakDb = (res['peakDb'] as num?)?.toDouble() ?? -3.0;

      // Smart adaptive default threshold relative to lecture average volume
      final suggestedDb = (avgDb - 8.0).clamp(-46.0, -24.0);
      final effectiveThreshold = project.silence.analyzed
          ? project.silence.thresholdDb
          : (suggestedDb * 2).round() / 2.0;

      final intervals = SilenceEngine.detectSilences(
        dbLevels: dbLevels,
        frameMs: project.silence.frameMs,
        durationMs: analyzedDur,
        thresholdDb: effectiveThreshold,
        minSilenceMs: project.silence.minSilenceMs,
        paddingMs: project.silence.paddingMs,
      );

      final chapters = project.chapters.length <= 1
          ? SilenceEngine.suggestChapters(
              silences: intervals,
              durationMs: analyzedDur,
            )
          : project.chapters;

      final updated = project.copyWith(
        durationMs: analyzedDur,
        silence: project.silence.copyWith(
          analyzed: true,
          thresholdDb: effectiveThreshold,
          averageDb: avgDb,
          peakDb: peakDb,
          dbLevels: dbLevels,
          waveformPeaks: peaks,
          intervals: intervals,
        ),
        chapters: chapters,
      );
      await upsertProject(updated);
      return updated;
    } finally {
      isAnalyzing = false;
      analysisProgress = 0;
      analysisStage = '';
      notifyListeners();
    }
  }

  Future<void> startExport(LectureProject project) async {
    _activeExportProject = project;
    final hasAnyCut = (project.silence.enabled && project.silence.intervals.isNotEmpty) ||
        project.hasManualEdits;
    final rawKeeps = SilenceEngine.buildKeepSegments(
      durationMs: project.durationMs,
      silences: project.silence.intervals,
      silenceTrimEnabled: project.silence.enabled,
      mergeGapMs: project.silence.mergeGapMs,
      trimStartMs: project.trimStartMs,
      trimEndMs: project.trimEndMs,
      manualCuts: project.manualCuts,
    );
    final keeps = SilenceEngine.consolidateKeepSegments(rawKeeps, maxSegments: 220);
    final chaptersText = SilenceEngine.formatYouTubeChapters(project);
    final mappedCues = project.subtitles.enabled
        ? SilenceEngine.mapCuesToEditedTimeline(project)
        : const <SubtitleCue>[];
    final srtText = mappedCues.isNotEmpty ? SilenceEngine.formatSrt(mappedCues) : '';

    final payload = {
      'videoUri': project.videoUri,
      'title': project.title,
      'videoWidth': project.width,
      'videoHeight': project.height,
      'hasAudio': project.hasAudio,
      'originalDurationMs': project.durationMs,
      'targetHeight': project.exportSettings.targetHeight,
      'videoBitrate':
          project.exportSettings.bitrateFor(project.width, project.height),
      'aspectRatio': project.aspectRatio,
      'cropMode': project.cropMode,
      'playbackSpeed': project.playbackSpeed,
      'dipToBlackMs': project.dipToBlackMs,
      'keepSegments': hasAnyCut ? keeps.map((e) => e.toJson()).toList() : [],
      'color': project.color.toJson(),
      'audio': project.audio.toJson(),
      'branding': project.branding.toJson(),
      'blurRegions': project.blurRegions.map((e) => e.toJson()).toList(),
      'music': project.music.toJson(),
      'subtitles': {
        'enabled': project.subtitles.enabled,
        'burnIn': project.subtitles.burnIn,
        'fontSizeScale': project.subtitles.fontSizeScale,
        'cues': mappedCues.map((e) => e.toJson()).toList(),
      },
      'chaptersText': chaptersText,
      'srtText': srtText,
    };

    exportState = const ExportJobState(
      isRunning: true,
      progress: 0.02,
      percent: 2,
      stage: 'جاري تشغيل محرك التصدير في الخلفية...',
    );
    notifyListeners();
    await NativeBridge.startExport(payload);
  }

  Future<void> cancelExport() async {
    await NativeBridge.cancelExport();
  }

  void resetExportState() {
    exportState = const ExportJobState();
    notifyListeners();
  }

  // Brand Kits
  Future<void> saveBrandKit(BrandKit kit) async {
    final idx = brandKits.indexWhere((k) => k.id == kit.id);
    if (idx >= 0) {
      brandKits[idx] = kit;
    } else {
      brandKits.insert(0, kit);
    }
    await _persistKits();
    notifyListeners();
  }

  Future<void> deleteBrandKit(String id) async {
    brandKits.removeWhere((k) => k.id == id);
    await _persistKits();
    notifyListeners();
  }

  Future<void> deleteExportRecord(ExportedRecord record, {bool deleteFile = false}) async {
    if (deleteFile) {
      await NativeBridge.deleteExport(record.uri);
    }
    exports.removeWhere((e) => e.id == record.id);
    await _persistExports();
    notifyListeners();
  }

  Future<void> _persistProjects() async {
    try {
      await NativeBridge.writeStore(
        _projectsKey,
        jsonEncode(projects.map((p) => p.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _persistKits() async {
    try {
      await NativeBridge.writeStore(
        _kitsKey,
        jsonEncode(brandKits.map((k) => k.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> _persistExports() async {
    try {
      await NativeBridge.writeStore(
        _exportsKey,
        jsonEncode(exports.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  List<BrandKit> _defaultBrandKits() => [
        BrandKit(
          id: 'kit_whiteboard',
          name: 'قالب السبورة والكاميرا',
          defaultType: LectureType.cameraWhiteboard,
          color: ColorSettings.presets['whiteboard']!,
          audio: AudioSettings.presets['classroom']!,
          branding: const BrandingSettings(
            teacherName: 'أ. اسم المدرس',
            subjectName: 'المادة الدراسية',
            accentColorHex: '#14B8A6',
            lowerThirdStyle: 'glass',
          ),
          defaultSilenceDb: -34,
          defaultMinSilenceMs: 900,
        ),
        BrandKit(
          id: 'kit_screen',
          name: 'قالب تسجيل الشاشة والسلايدز',
          defaultType: LectureType.screenRecording,
          color: ColorSettings.presets['screen']!,
          audio: AudioSettings.presets['podcast']!,
          branding: const BrandingSettings(
            teacherName: 'أ. اسم المدرس',
            subjectName: 'شرح أونلاين',
            accentColorHex: '#38BDF8',
            lowerThirdStyle: 'accentBar',
          ),
          defaultSilenceDb: -36,
          defaultMinSilenceMs: 850,
        ),
      ];

  @override
  void dispose() {
    _eventSub?.cancel();
    super.dispose();
  }
}
