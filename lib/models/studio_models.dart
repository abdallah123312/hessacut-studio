enum LectureType {
  screenRecording('screenRecording', 'تسجيل شاشة', 'شرح سلايد أو كود أو تابلت'),
  cameraWhiteboard('cameraWhiteboard', 'كاميرا وسبورة', 'تصوير مدرس أو شرح على سبورة'),
  hybrid('hybrid', 'مختلط', 'شاشة + كاميرا في نفس الحصة');

  final String key;
  final String label;
  final String subtitle;
  const LectureType(this.key, this.label, this.subtitle);

  static LectureType fromKey(String? key) {
    return LectureType.values.firstWhere(
      (e) => e.key == key,
      orElse: () => LectureType.cameraWhiteboard,
    );
  }
}

class TimeRange {
  final int startMs;
  final int endMs;
  const TimeRange({required this.startMs, required this.endMs});

  int get durationMs => (endMs - startMs).clamp(0, 1 << 30);

  Map<String, dynamic> toJson() => {'startMs': startMs, 'endMs': endMs};

  factory TimeRange.fromJson(Map<String, dynamic> json) => TimeRange(
        startMs: (json['startMs'] as num?)?.toInt() ?? 0,
        endMs: (json['endMs'] as num?)?.toInt() ?? 0,
      );
}

class SilenceInterval {
  final int startMs;
  final int endMs;
  final bool isKept;

  const SilenceInterval({
    required this.startMs,
    required this.endMs,
    this.isKept = false,
  });

  int get durationMs => (endMs - startMs).clamp(0, 1 << 30);

  SilenceInterval copyWith({int? startMs, int? endMs, bool? isKept}) =>
      SilenceInterval(
        startMs: startMs ?? this.startMs,
        endMs: endMs ?? this.endMs,
        isKept: isKept ?? this.isKept,
      );

  Map<String, dynamic> toJson() => {
        'startMs': startMs,
        'endMs': endMs,
        'isKept': isKept,
      };

  factory SilenceInterval.fromJson(Map<String, dynamic> json) =>
      SilenceInterval(
        startMs: (json['startMs'] as num?)?.toInt() ?? 0,
        endMs: (json['endMs'] as num?)?.toInt() ?? 0,
        isKept: json['isKept'] as bool? ?? false,
      );
}

class ChapterMarker {
  final String id;
  final String title;
  final int timeMs;
  final bool isAuto;

  const ChapterMarker({
    required this.id,
    required this.title,
    required this.timeMs,
    this.isAuto = false,
  });

  ChapterMarker copyWith({String? title, int? timeMs, bool? isAuto}) =>
      ChapterMarker(
        id: id,
        title: title ?? this.title,
        timeMs: timeMs ?? this.timeMs,
        isAuto: isAuto ?? this.isAuto,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'timeMs': timeMs,
        'isAuto': isAuto,
      };

  factory ChapterMarker.fromJson(Map<String, dynamic> json) => ChapterMarker(
        id: json['id'] as String? ?? 'ch_${DateTime.now().microsecondsSinceEpoch}',
        title: json['title'] as String? ?? 'فصل جديد',
        timeMs: (json['timeMs'] as num?)?.toInt() ?? 0,
        isAuto: json['isAuto'] as bool? ?? false,
      );
}

class ColorSettings {
  final bool enabled;
  final String presetId;
  final double brightness; // -0.4 .. +0.4
  final double contrast; // -0.4 .. +0.4
  final double saturation; // -0.8 .. +0.8
  final double warmth; // -0.35 .. +0.35
  final double exposure; // 0.7 .. 1.4
  final double sharpen; // 0.0 .. 1.0
  final double vignette; // 0.0 .. 0.5

  const ColorSettings({
    this.enabled = true,
    this.presetId = 'auto',
    this.brightness = 0.03,
    this.contrast = 0.08,
    this.saturation = 0.06,
    this.warmth = 0.02,
    this.exposure = 1.02,
    this.sharpen = 0.25,
    this.vignette = 0.0,
  });

  static const Map<String, ColorSettings> presets = {
    'original': ColorSettings(
      enabled: false,
      presetId: 'original',
      brightness: 0,
      contrast: 0,
      saturation: 0,
      warmth: 0,
      exposure: 1.0,
      sharpen: 0,
      vignette: 0,
    ),
    'auto': ColorSettings(
      enabled: true,
      presetId: 'auto',
      brightness: 0.04,
      contrast: 0.10,
      saturation: 0.08,
      warmth: 0.02,
      exposure: 1.03,
      sharpen: 0.28,
      vignette: 0.0,
    ),
    'screen': ColorSettings(
      enabled: true,
      presetId: 'screen',
      brightness: 0.0,
      contrast: 0.12,
      saturation: 0.10,
      warmth: -0.02,
      exposure: 1.0,
      sharpen: 0.42,
      vignette: 0.0,
    ),
    'whiteboard': ColorSettings(
      enabled: true,
      presetId: 'whiteboard',
      brightness: 0.09,
      contrast: 0.19,
      saturation: 0.04,
      warmth: -0.04,
      exposure: 1.07,
      sharpen: 0.52,
      vignette: 0.0,
    ),
    'studioWarm': ColorSettings(
      enabled: true,
      presetId: 'studioWarm',
      brightness: 0.05,
      contrast: 0.14,
      saturation: 0.14,
      warmth: 0.12,
      exposure: 1.04,
      sharpen: 0.22,
      vignette: 0.14,
    ),
    'highContrast': ColorSettings(
      enabled: true,
      presetId: 'highContrast',
      brightness: 0.04,
      contrast: 0.28,
      saturation: 0.05,
      warmth: 0.0,
      exposure: 1.04,
      sharpen: 0.58,
      vignette: 0.0,
    ),
  };

  static const Map<String, String> presetLabels = {
    'original': 'الأصلي',
    'auto': 'ذكي متوازن',
    'screen': 'تسجيل شاشة',
    'whiteboard': 'سبورة وكاميرا',
    'studioWarm': 'استوديو دافئ',
    'highContrast': 'تباين قراءة',
    'custom': 'مخصص',
  };

  ColorSettings copyWith({
    bool? enabled,
    String? presetId,
    double? brightness,
    double? contrast,
    double? saturation,
    double? warmth,
    double? exposure,
    double? sharpen,
    double? vignette,
  }) =>
      ColorSettings(
        enabled: enabled ?? this.enabled,
        presetId: presetId ?? this.presetId,
        brightness: brightness ?? this.brightness,
        contrast: contrast ?? this.contrast,
        saturation: saturation ?? this.saturation,
        warmth: warmth ?? this.warmth,
        exposure: exposure ?? this.exposure,
        sharpen: sharpen ?? this.sharpen,
        vignette: vignette ?? this.vignette,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'presetId': presetId,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'warmth': warmth,
        'exposure': exposure,
        'sharpen': sharpen,
        'vignette': vignette,
      };

  factory ColorSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ColorSettings();
    return ColorSettings(
      enabled: json['enabled'] as bool? ?? true,
      presetId: json['presetId'] as String? ?? 'auto',
      brightness: (json['brightness'] as num?)?.toDouble() ?? 0.03,
      contrast: (json['contrast'] as num?)?.toDouble() ?? 0.08,
      saturation: (json['saturation'] as num?)?.toDouble() ?? 0.06,
      warmth: (json['warmth'] as num?)?.toDouble() ?? 0.02,
      exposure: (json['exposure'] as num?)?.toDouble() ?? 1.02,
      sharpen: (json['sharpen'] as num?)?.toDouble() ?? 0.25,
      vignette: (json['vignette'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class AudioSettings {
  final bool enabled;
  final String presetId;
  final bool highPassEnabled;
  final double highPassCutoffHz;
  final bool noiseGateEnabled;
  final double noiseGateThresholdDb;
  final bool vocalClarityEnabled;
  final double vocalClarityAmount;
  final bool compressorEnabled;
  final double compressorStrength;
  final double gainDb;
  final bool adaptiveDenoiseEnabled;
  final double adaptiveDenoiseStrength; // 0.0 .. 1.0
  final int fadeInMs;
  final int fadeOutMs;

  const AudioSettings({
    this.enabled = true,
    this.presetId = 'podcast',
    this.highPassEnabled = true,
    this.highPassCutoffHz = 85,
    this.noiseGateEnabled = true,
    this.noiseGateThresholdDb = -42,
    this.vocalClarityEnabled = true,
    this.vocalClarityAmount = 0.55,
    this.compressorEnabled = true,
    this.compressorStrength = 0.60,
    this.gainDb = 1.5,
    this.adaptiveDenoiseEnabled = true,
    this.adaptiveDenoiseStrength = 0.45,
    this.fadeInMs = 300,
    this.fadeOutMs = 600,
  });

  static const Map<String, AudioSettings> presets = {
    'original': AudioSettings(
      enabled: false,
      presetId: 'original',
      highPassEnabled: false,
      noiseGateEnabled: false,
      vocalClarityEnabled: false,
      compressorEnabled: false,
      gainDb: 0,
      fadeInMs: 0,
      fadeOutMs: 0,
    ),
    'cleanMic': AudioSettings(
      enabled: true,
      presetId: 'cleanMic',
      highPassEnabled: true,
      highPassCutoffHz: 90,
      noiseGateEnabled: true,
      noiseGateThresholdDb: -40,
      vocalClarityEnabled: true,
      vocalClarityAmount: 0.42,
      compressorEnabled: true,
      compressorStrength: 0.45,
      gainDb: 1.0,
      fadeInMs: 250,
      fadeOutMs: 500,
    ),
    'podcast': AudioSettings(
      enabled: true,
      presetId: 'podcast',
      highPassEnabled: true,
      highPassCutoffHz: 95,
      noiseGateEnabled: true,
      noiseGateThresholdDb: -42,
      vocalClarityEnabled: true,
      vocalClarityAmount: 0.68,
      compressorEnabled: true,
      compressorStrength: 0.72,
      gainDb: 2.2,
      fadeInMs: 300,
      fadeOutMs: 600,
    ),
    'classroom': AudioSettings(
      enabled: true,
      presetId: 'classroom',
      highPassEnabled: true,
      highPassCutoffHz: 115,
      noiseGateEnabled: true,
      noiseGateThresholdDb: -36,
      vocalClarityEnabled: true,
      vocalClarityAmount: 0.78,
      compressorEnabled: true,
      compressorStrength: 0.85,
      gainDb: 4.0,
      fadeInMs: 350,
      fadeOutMs: 700,
    ),
  };

  static const Map<String, String> presetLabels = {
    'original': 'الأصلي',
    'cleanMic': 'عزل ضوضاء خفيف',
    'podcast': 'استوديو بودكاست',
    'classroom': 'قاعة محاضرات',
    'custom': 'مخصص',
  };

  AudioSettings copyWith({
    bool? enabled,
    String? presetId,
    bool? highPassEnabled,
    double? highPassCutoffHz,
    bool? noiseGateEnabled,
    double? noiseGateThresholdDb,
    bool? vocalClarityEnabled,
    double? vocalClarityAmount,
    bool? compressorEnabled,
    double? compressorStrength,
    double? gainDb,
    bool? adaptiveDenoiseEnabled,
    double? adaptiveDenoiseStrength,
    int? fadeInMs,
    int? fadeOutMs,
  }) =>
      AudioSettings(
        enabled: enabled ?? this.enabled,
        presetId: presetId ?? this.presetId,
        highPassEnabled: highPassEnabled ?? this.highPassEnabled,
        highPassCutoffHz: highPassCutoffHz ?? this.highPassCutoffHz,
        noiseGateEnabled: noiseGateEnabled ?? this.noiseGateEnabled,
        noiseGateThresholdDb: noiseGateThresholdDb ?? this.noiseGateThresholdDb,
        vocalClarityEnabled: vocalClarityEnabled ?? this.vocalClarityEnabled,
        vocalClarityAmount: vocalClarityAmount ?? this.vocalClarityAmount,
        compressorEnabled: compressorEnabled ?? this.compressorEnabled,
        compressorStrength: compressorStrength ?? this.compressorStrength,
        gainDb: gainDb ?? this.gainDb,
        adaptiveDenoiseEnabled:
            adaptiveDenoiseEnabled ?? this.adaptiveDenoiseEnabled,
        adaptiveDenoiseStrength:
            adaptiveDenoiseStrength ?? this.adaptiveDenoiseStrength,
        fadeInMs: fadeInMs ?? this.fadeInMs,
        fadeOutMs: fadeOutMs ?? this.fadeOutMs,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'presetId': presetId,
        'highPassEnabled': highPassEnabled,
        'highPassCutoffHz': highPassCutoffHz,
        'noiseGateEnabled': noiseGateEnabled,
        'noiseGateThresholdDb': noiseGateThresholdDb,
        'vocalClarityEnabled': vocalClarityEnabled,
        'vocalClarityAmount': vocalClarityAmount,
        'compressorEnabled': compressorEnabled,
        'compressorStrength': compressorStrength,
        'gainDb': gainDb,
        'adaptiveDenoiseEnabled': adaptiveDenoiseEnabled,
        'adaptiveDenoiseStrength': adaptiveDenoiseStrength,
        'fadeInMs': fadeInMs,
        'fadeOutMs': fadeOutMs,
      };

  factory AudioSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AudioSettings();
    return AudioSettings(
      enabled: json['enabled'] as bool? ?? true,
      presetId: json['presetId'] as String? ?? 'podcast',
      highPassEnabled: json['highPassEnabled'] as bool? ?? true,
      highPassCutoffHz: (json['highPassCutoffHz'] as num?)?.toDouble() ?? 85,
      noiseGateEnabled: json['noiseGateEnabled'] as bool? ?? true,
      noiseGateThresholdDb:
          (json['noiseGateThresholdDb'] as num?)?.toDouble() ?? -42,
      vocalClarityEnabled: json['vocalClarityEnabled'] as bool? ?? true,
      vocalClarityAmount:
          (json['vocalClarityAmount'] as num?)?.toDouble() ?? 0.55,
      compressorEnabled: json['compressorEnabled'] as bool? ?? true,
      compressorStrength:
          (json['compressorStrength'] as num?)?.toDouble() ?? 0.60,
      gainDb: (json['gainDb'] as num?)?.toDouble() ?? 1.5,
      adaptiveDenoiseEnabled: json['adaptiveDenoiseEnabled'] as bool? ?? true,
      adaptiveDenoiseStrength:
          (json['adaptiveDenoiseStrength'] as num?)?.toDouble() ?? 0.45,
      fadeInMs: (json['fadeInMs'] as num?)?.toInt() ?? 300,
      fadeOutMs: (json['fadeOutMs'] as num?)?.toInt() ?? 600,
    );
  }
}

class SilenceSettings {
  final bool enabled;
  final double thresholdDb; // -50 .. -18
  final int minSilenceMs; // 400 .. 5000
  final int paddingMs; // 50 .. 500
  final int mergeGapMs; // 150 .. 800
  final int frameMs;
  final bool analyzed;
  final double averageDb;
  final double peakDb;
  final List<double> dbLevels;
  final List<double> waveformPeaks;
  final List<SilenceInterval> intervals;

  const SilenceSettings({
    this.enabled = true,
    this.thresholdDb = -34.0,
    this.minSilenceMs = 950,
    this.paddingMs = 160,
    this.mergeGapMs = 300,
    this.frameMs = 100,
    this.analyzed = false,
    this.averageDb = -28.0,
    this.peakDb = -3.0,
    this.dbLevels = const [],
    this.waveformPeaks = const [],
    this.intervals = const [],
  });

  SilenceSettings copyWith({
    bool? enabled,
    double? thresholdDb,
    int? minSilenceMs,
    int? paddingMs,
    int? mergeGapMs,
    int? frameMs,
    bool? analyzed,
    double? averageDb,
    double? peakDb,
    List<double>? dbLevels,
    List<double>? waveformPeaks,
    List<SilenceInterval>? intervals,
  }) =>
      SilenceSettings(
        enabled: enabled ?? this.enabled,
        thresholdDb: thresholdDb ?? this.thresholdDb,
        minSilenceMs: minSilenceMs ?? this.minSilenceMs,
        paddingMs: paddingMs ?? this.paddingMs,
        mergeGapMs: mergeGapMs ?? this.mergeGapMs,
        frameMs: frameMs ?? this.frameMs,
        analyzed: analyzed ?? this.analyzed,
        averageDb: averageDb ?? this.averageDb,
        peakDb: peakDb ?? this.peakDb,
        dbLevels: dbLevels ?? this.dbLevels,
        waveformPeaks: waveformPeaks ?? this.waveformPeaks,
        intervals: intervals ?? this.intervals,
      );

  Map<String, dynamic> toJson({bool includeRawEnvelope = true}) => {
        'enabled': enabled,
        'thresholdDb': thresholdDb,
        'minSilenceMs': minSilenceMs,
        'paddingMs': paddingMs,
        'mergeGapMs': mergeGapMs,
        'frameMs': frameMs,
        'analyzed': analyzed,
        'averageDb': averageDb,
        'peakDb': peakDb,
        'waveformPeaks': waveformPeaks,
        'intervals': intervals.map((e) => e.toJson()).toList(),
        if (includeRawEnvelope && dbLevels.length <= 90000) 'dbLevels': dbLevels,
      };

  factory SilenceSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SilenceSettings();
    return SilenceSettings(
      enabled: json['enabled'] as bool? ?? true,
      thresholdDb: (json['thresholdDb'] as num?)?.toDouble() ?? -34.0,
      minSilenceMs: (json['minSilenceMs'] as num?)?.toInt() ?? 950,
      paddingMs: (json['paddingMs'] as num?)?.toInt() ?? 160,
      mergeGapMs: (json['mergeGapMs'] as num?)?.toInt() ?? 300,
      frameMs: (json['frameMs'] as num?)?.toInt() ?? 100,
      analyzed: json['analyzed'] as bool? ?? false,
      averageDb: (json['averageDb'] as num?)?.toDouble() ?? -28.0,
      peakDb: (json['peakDb'] as num?)?.toDouble() ?? -3.0,
      dbLevels: (json['dbLevels'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          const [],
      waveformPeaks: (json['waveformPeaks'] as List?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          const [],
      intervals: (json['intervals'] as List?)
              ?.map((e) =>
                  SilenceInterval.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
    );
  }
}

class BrandingSettings {
  final bool autoIntroEnabled;
  final int autoIntroDurationMs;
  final bool autoOutroEnabled;
  final int autoOutroDurationMs;
  final String? introClipUri;
  final String? introClipName;
  final String? outroClipUri;
  final String? outroClipName;
  final String teacherName;
  final String subjectName;
  final String lessonTitle;
  final String episodeBadge;
  final String outroMessage;
  final String outroSubtext;
  final String accentColorHex;
  final String? logoUri;
  final String? logoName;
  final String logoCorner; // topLeft, topRight, bottomLeft, bottomRight
  final double logoScale;
  final double logoOpacity;
  final bool lowerThirdEnabled;
  final String lowerThirdStyle; // glass, accentBar, minimalPill
  final int lowerThirdDurationMs;

  const BrandingSettings({
    this.autoIntroEnabled = true,
    this.autoIntroDurationMs = 3500,
    this.autoOutroEnabled = true,
    this.autoOutroDurationMs = 4000,
    this.introClipUri,
    this.introClipName,
    this.outroClipUri,
    this.outroClipName,
    this.teacherName = '',
    this.subjectName = '',
    this.lessonTitle = '',
    this.episodeBadge = '',
    this.outroMessage = 'شكراً لمتابعتكم • بالتوفيق في دراستكم',
    this.outroSubtext = 'لا تنسَ الاشتراك وتفعيل الجرس ليصلك كل جديد',
    this.accentColorHex = '#14B8A6',
    this.logoUri,
    this.logoName,
    this.logoCorner = 'topLeft',
    this.logoScale = 0.14,
    this.logoOpacity = 0.85,
    this.lowerThirdEnabled = true,
    this.lowerThirdStyle = 'glass',
    this.lowerThirdDurationMs = 7000,
  });

  BrandingSettings copyWith({
    bool? autoIntroEnabled,
    int? autoIntroDurationMs,
    bool? autoOutroEnabled,
    int? autoOutroDurationMs,
    Object? introClipUri = _sentinel,
    Object? introClipName = _sentinel,
    Object? outroClipUri = _sentinel,
    Object? outroClipName = _sentinel,
    String? teacherName,
    String? subjectName,
    String? lessonTitle,
    String? episodeBadge,
    String? outroMessage,
    String? outroSubtext,
    String? accentColorHex,
    Object? logoUri = _sentinel,
    Object? logoName = _sentinel,
    String? logoCorner,
    double? logoScale,
    double? logoOpacity,
    bool? lowerThirdEnabled,
    String? lowerThirdStyle,
    int? lowerThirdDurationMs,
  }) =>
      BrandingSettings(
        autoIntroEnabled: autoIntroEnabled ?? this.autoIntroEnabled,
        autoIntroDurationMs: autoIntroDurationMs ?? this.autoIntroDurationMs,
        autoOutroEnabled: autoOutroEnabled ?? this.autoOutroEnabled,
        autoOutroDurationMs: autoOutroDurationMs ?? this.autoOutroDurationMs,
        introClipUri: introClipUri == _sentinel
            ? this.introClipUri
            : introClipUri as String?,
        introClipName: introClipName == _sentinel
            ? this.introClipName
            : introClipName as String?,
        outroClipUri: outroClipUri == _sentinel
            ? this.outroClipUri
            : outroClipUri as String?,
        outroClipName: outroClipName == _sentinel
            ? this.outroClipName
            : outroClipName as String?,
        teacherName: teacherName ?? this.teacherName,
        subjectName: subjectName ?? this.subjectName,
        lessonTitle: lessonTitle ?? this.lessonTitle,
        episodeBadge: episodeBadge ?? this.episodeBadge,
        outroMessage: outroMessage ?? this.outroMessage,
        outroSubtext: outroSubtext ?? this.outroSubtext,
        accentColorHex: accentColorHex ?? this.accentColorHex,
        logoUri: logoUri == _sentinel ? this.logoUri : logoUri as String?,
        logoName: logoName == _sentinel ? this.logoName : logoName as String?,
        logoCorner: logoCorner ?? this.logoCorner,
        logoScale: logoScale ?? this.logoScale,
        logoOpacity: logoOpacity ?? this.logoOpacity,
        lowerThirdEnabled: lowerThirdEnabled ?? this.lowerThirdEnabled,
        lowerThirdStyle: lowerThirdStyle ?? this.lowerThirdStyle,
        lowerThirdDurationMs: lowerThirdDurationMs ?? this.lowerThirdDurationMs,
      );

  Map<String, dynamic> toJson() => {
        'autoIntroEnabled': autoIntroEnabled,
        'autoIntroDurationMs': autoIntroDurationMs,
        'autoOutroEnabled': autoOutroEnabled,
        'autoOutroDurationMs': autoOutroDurationMs,
        'introClipUri': introClipUri,
        'introClipName': introClipName,
        'outroClipUri': outroClipUri,
        'outroClipName': outroClipName,
        'teacherName': teacherName,
        'subjectName': subjectName,
        'lessonTitle': lessonTitle,
        'episodeBadge': episodeBadge,
        'outroMessage': outroMessage,
        'outroSubtext': outroSubtext,
        'accentColorHex': accentColorHex,
        'logoUri': logoUri,
        'logoName': logoName,
        'logoCorner': logoCorner,
        'logoScale': logoScale,
        'logoOpacity': logoOpacity,
        'lowerThirdEnabled': lowerThirdEnabled,
        'lowerThirdStyle': lowerThirdStyle,
        'lowerThirdDurationMs': lowerThirdDurationMs,
      };

  factory BrandingSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const BrandingSettings();
    return BrandingSettings(
      autoIntroEnabled: json['autoIntroEnabled'] as bool? ?? true,
      autoIntroDurationMs:
          (json['autoIntroDurationMs'] as num?)?.toInt() ?? 3500,
      autoOutroEnabled: json['autoOutroEnabled'] as bool? ?? true,
      autoOutroDurationMs:
          (json['autoOutroDurationMs'] as num?)?.toInt() ?? 4000,
      introClipUri: json['introClipUri'] as String?,
      introClipName: json['introClipName'] as String?,
      outroClipUri: json['outroClipUri'] as String?,
      outroClipName: json['outroClipName'] as String?,
      teacherName: json['teacherName'] as String? ?? '',
      subjectName: json['subjectName'] as String? ?? '',
      lessonTitle: json['lessonTitle'] as String? ?? '',
      episodeBadge: json['episodeBadge'] as String? ?? '',
      outroMessage: json['outroMessage'] as String? ??
          'شكراً لمتابعتكم • بالتوفيق في دراستكم',
      outroSubtext: json['outroSubtext'] as String? ??
          'لا تنسَ الاشتراك وتفعيل الجرس ليصلك كل جديد',
      accentColorHex: json['accentColorHex'] as String? ?? '#14B8A6',
      logoUri: json['logoUri'] as String?,
      logoName: json['logoName'] as String?,
      logoCorner: json['logoCorner'] as String? ?? 'topLeft',
      logoScale: (json['logoScale'] as num?)?.toDouble() ?? 0.14,
      logoOpacity: (json['logoOpacity'] as num?)?.toDouble() ?? 0.85,
      lowerThirdEnabled: json['lowerThirdEnabled'] as bool? ?? true,
      lowerThirdStyle: json['lowerThirdStyle'] as String? ?? 'glass',
      lowerThirdDurationMs:
          (json['lowerThirdDurationMs'] as num?)?.toInt() ?? 7000,
    );
  }
}

class ExportSettings {
  final int targetHeight; // 0 = original, 720, 1080
  final String quality; // fast, balanced, high

  const ExportSettings({
    this.targetHeight = 1080,
    this.quality = 'balanced',
  });

  int bitrateFor(int width, int height) {
    final effectiveH = targetHeight > 0 ? targetHeight : height.clamp(360, 2160);
    if (effectiveH >= 1080) {
      return switch (quality) {
        'fast' => 4_200_000,
        'high' => 9_000_000,
        _ => 6_200_000,
      };
    } else if (effectiveH >= 720) {
      return switch (quality) {
        'fast' => 2_500_000,
        'high' => 5_500_000,
        _ => 3_800_000,
      };
    }
    return 2_200_000;
  }

  ExportSettings copyWith({int? targetHeight, String? quality}) =>
      ExportSettings(
        targetHeight: targetHeight ?? this.targetHeight,
        quality: quality ?? this.quality,
      );

  Map<String, dynamic> toJson() => {
        'targetHeight': targetHeight,
        'quality': quality,
      };

  factory ExportSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ExportSettings();
    return ExportSettings(
      targetHeight: (json['targetHeight'] as num?)?.toInt() ?? 1080,
      quality: json['quality'] as String? ?? 'balanced',
    );
  }
}

class BrandKit {
  final String id;
  final String name;
  final LectureType defaultType;
  final ColorSettings color;
  final AudioSettings audio;
  final BrandingSettings branding;
  final double defaultSilenceDb;
  final int defaultMinSilenceMs;

  const BrandKit({
    required this.id,
    required this.name,
    this.defaultType = LectureType.cameraWhiteboard,
    this.color = const ColorSettings(),
    this.audio = const AudioSettings(),
    this.branding = const BrandingSettings(),
    this.defaultSilenceDb = -34.0,
    this.defaultMinSilenceMs = 950,
  });

  BrandKit copyWith({
    String? name,
    LectureType? defaultType,
    ColorSettings? color,
    AudioSettings? audio,
    BrandingSettings? branding,
    double? defaultSilenceDb,
    int? defaultMinSilenceMs,
  }) =>
      BrandKit(
        id: id,
        name: name ?? this.name,
        defaultType: defaultType ?? this.defaultType,
        color: color ?? this.color,
        audio: audio ?? this.audio,
        branding: branding ?? this.branding,
        defaultSilenceDb: defaultSilenceDb ?? this.defaultSilenceDb,
        defaultMinSilenceMs: defaultMinSilenceMs ?? this.defaultMinSilenceMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'defaultType': defaultType.key,
        'color': color.toJson(),
        'audio': audio.toJson(),
        'branding': branding.toJson(),
        'defaultSilenceDb': defaultSilenceDb,
        'defaultMinSilenceMs': defaultMinSilenceMs,
      };

  factory BrandKit.fromJson(Map<String, dynamic> json) => BrandKit(
        id: json['id'] as String? ?? 'kit_${DateTime.now().microsecondsSinceEpoch}',
        name: json['name'] as String? ?? 'قالب مدرس',
        defaultType: LectureType.fromKey(json['defaultType'] as String?),
        color: ColorSettings.fromJson(
            json['color'] == null ? null : Map<String, dynamic>.from(json['color'] as Map)),
        audio: AudioSettings.fromJson(
            json['audio'] == null ? null : Map<String, dynamic>.from(json['audio'] as Map)),
        branding: BrandingSettings.fromJson(
            json['branding'] == null ? null : Map<String, dynamic>.from(json['branding'] as Map)),
        defaultSilenceDb: (json['defaultSilenceDb'] as num?)?.toDouble() ?? -34.0,
        defaultMinSilenceMs: (json['defaultMinSilenceMs'] as num?)?.toInt() ?? 950,
      );
}

class BlurRegion {
  final String id;
  final String label;
  final double x; // normalized 0..1 left
  final double y; // normalized 0..1 top
  final double width; // normalized 0..1
  final double height; // normalized 0..1
  final double strength; // 0.2 .. 1.0

  const BlurRegion({
    required this.id,
    this.label = 'منطقة تعتيم',
    this.x = 0.08,
    this.y = 0.06,
    this.width = 0.30,
    this.height = 0.14,
    this.strength = 0.85,
  });

  BlurRegion copyWith({
    String? label,
    double? x,
    double? y,
    double? width,
    double? height,
    double? strength,
  }) =>
      BlurRegion(
        id: id,
        label: label ?? this.label,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        strength: strength ?? this.strength,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'strength': strength,
      };

  factory BlurRegion.fromJson(Map<String, dynamic> json) => BlurRegion(
        id: json['id'] as String? ?? 'blur_${DateTime.now().microsecondsSinceEpoch}',
        label: json['label'] as String? ?? 'منطقة تعتيم',
        x: (json['x'] as num?)?.toDouble() ?? 0.08,
        y: (json['y'] as num?)?.toDouble() ?? 0.06,
        width: (json['width'] as num?)?.toDouble() ?? 0.30,
        height: (json['height'] as num?)?.toDouble() ?? 0.14,
        strength: (json['strength'] as num?)?.toDouble() ?? 0.85,
      );
}

class SubtitleCue {
  final String id;
  final int startMs;
  final int endMs;
  final String text;

  const SubtitleCue({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.text,
  });

  SubtitleCue copyWith({int? startMs, int? endMs, String? text}) => SubtitleCue(
        id: id,
        startMs: startMs ?? this.startMs,
        endMs: endMs ?? this.endMs,
        text: text ?? this.text,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
      };

  factory SubtitleCue.fromJson(Map<String, dynamic> json) => SubtitleCue(
        id: json['id'] as String? ?? 'sub_${DateTime.now().microsecondsSinceEpoch}',
        startMs: (json['startMs'] as num?)?.toInt() ?? 0,
        endMs: (json['endMs'] as num?)?.toInt() ?? 0,
        text: json['text'] as String? ?? '',
      );
}

class SubtitleSettings {
  final bool enabled;
  final bool burnIn;
  final double fontSizeScale; // 0.7 .. 1.5
  final List<SubtitleCue> cues;

  const SubtitleSettings({
    this.enabled = false,
    this.burnIn = true,
    this.fontSizeScale = 1.0,
    this.cues = const [],
  });

  SubtitleSettings copyWith({
    bool? enabled,
    bool? burnIn,
    double? fontSizeScale,
    List<SubtitleCue>? cues,
  }) =>
      SubtitleSettings(
        enabled: enabled ?? this.enabled,
        burnIn: burnIn ?? this.burnIn,
        fontSizeScale: fontSizeScale ?? this.fontSizeScale,
        cues: cues ?? this.cues,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'burnIn': burnIn,
        'fontSizeScale': fontSizeScale,
        'cues': cues.map((e) => e.toJson()).toList(),
      };

  factory SubtitleSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SubtitleSettings();
    return SubtitleSettings(
      enabled: json['enabled'] as bool? ?? false,
      burnIn: json['burnIn'] as bool? ?? true,
      fontSizeScale: (json['fontSizeScale'] as num?)?.toDouble() ?? 1.0,
      cues: (json['cues'] as List?)
              ?.map((e) =>
                  SubtitleCue.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList() ??
          const [],
    );
  }
}

class MusicSettings {
  final bool enabled;
  final String? audioUri;
  final String? displayName;
  final double volume; // 0.0 .. 0.6
  final double duckingStrength; // 0.0 .. 0.95 (how much to drop during speech)

  const MusicSettings({
    this.enabled = false,
    this.audioUri,
    this.displayName,
    this.volume = 0.22,
    this.duckingStrength = 0.72,
  });

  MusicSettings copyWith({
    bool? enabled,
    Object? audioUri = _sentinel,
    Object? displayName = _sentinel,
    double? volume,
    double? duckingStrength,
  }) =>
      MusicSettings(
        enabled: enabled ?? this.enabled,
        audioUri: audioUri == _sentinel ? this.audioUri : audioUri as String?,
        displayName:
            displayName == _sentinel ? this.displayName : displayName as String?,
        volume: volume ?? this.volume,
        duckingStrength: duckingStrength ?? this.duckingStrength,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'audioUri': audioUri,
        'displayName': displayName,
        'volume': volume,
        'duckingStrength': duckingStrength,
      };

  factory MusicSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const MusicSettings();
    return MusicSettings(
      enabled: json['enabled'] as bool? ?? false,
      audioUri: json['audioUri'] as String?,
      displayName: json['displayName'] as String?,
      volume: (json['volume'] as num?)?.toDouble() ?? 0.22,
      duckingStrength: (json['duckingStrength'] as num?)?.toDouble() ?? 0.72,
    );
  }
}

class LectureProject {
  final String id;
  final String title;
  final String videoUri;
  final String displayName;
  final String? thumbnailPath;
  final int durationMs;
  final int width;
  final int height;
  final int sizeBytes;
  final bool hasAudio;
  final LectureType lectureType;
  final ColorSettings color;
  final AudioSettings audio;
  final SilenceSettings silence;
  final BrandingSettings branding;
  final ExportSettings exportSettings;
  final List<ChapterMarker> chapters;
  final int trimStartMs;
  final int trimEndMs; // 0 means full durationMs
  final List<TimeRange> manualCuts;
  final List<BlurRegion> blurRegions;
  final SubtitleSettings subtitles;
  final MusicSettings music;
  final double playbackSpeed; // 0.75 .. 2.0 (preserves natural pitch)
  final String aspectRatio; // original, 16:9, 9:16, 1:1
  final String cropMode; // fit, crop
  final int dipToBlackMs; // 0 = off, 400..1500
  final int updatedAtMs;

  const LectureProject({
    required this.id,
    required this.title,
    required this.videoUri,
    required this.displayName,
    this.thumbnailPath,
    required this.durationMs,
    required this.width,
    required this.height,
    required this.sizeBytes,
    this.hasAudio = true,
    this.lectureType = LectureType.cameraWhiteboard,
    this.color = const ColorSettings(),
    this.audio = const AudioSettings(),
    this.silence = const SilenceSettings(),
    this.branding = const BrandingSettings(),
    this.exportSettings = const ExportSettings(),
    this.chapters = const [],
    this.trimStartMs = 0,
    this.trimEndMs = 0,
    this.manualCuts = const [],
    this.blurRegions = const [],
    this.subtitles = const SubtitleSettings(),
    this.music = const MusicSettings(),
    this.playbackSpeed = 1.0,
    this.aspectRatio = 'original',
    this.cropMode = 'fit',
    this.dipToBlackMs = 0,
    required this.updatedAtMs,
  });

  bool get isPortrait =>
      aspectRatio == '9:16' || (aspectRatio == 'original' && height > width);
  int get effectiveTrimEndMs =>
      (trimEndMs > 0 && trimEndMs <= durationMs) ? trimEndMs : durationMs;
  bool get hasManualEdits =>
      trimStartMs > 0 ||
      (trimEndMs > 0 && trimEndMs < durationMs) ||
      manualCuts.isNotEmpty;

  LectureProject copyWith({
    String? title,
    String? thumbnailPath,
    int? durationMs,
    int? width,
    int? height,
    int? sizeBytes,
    bool? hasAudio,
    LectureType? lectureType,
    ColorSettings? color,
    AudioSettings? audio,
    SilenceSettings? silence,
    BrandingSettings? branding,
    ExportSettings? exportSettings,
    List<ChapterMarker>? chapters,
    int? trimStartMs,
    int? trimEndMs,
    List<TimeRange>? manualCuts,
    List<BlurRegion>? blurRegions,
    SubtitleSettings? subtitles,
    MusicSettings? music,
    double? playbackSpeed,
    String? aspectRatio,
    String? cropMode,
    int? dipToBlackMs,
    int? updatedAtMs,
  }) =>
      LectureProject(
        id: id,
        title: title ?? this.title,
        videoUri: videoUri,
        displayName: displayName,
        thumbnailPath: thumbnailPath ?? this.thumbnailPath,
        durationMs: durationMs ?? this.durationMs,
        width: width ?? this.width,
        height: height ?? this.height,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        hasAudio: hasAudio ?? this.hasAudio,
        lectureType: lectureType ?? this.lectureType,
        color: color ?? this.color,
        audio: audio ?? this.audio,
        silence: silence ?? this.silence,
        branding: branding ?? this.branding,
        exportSettings: exportSettings ?? this.exportSettings,
        chapters: chapters ?? this.chapters,
        trimStartMs: trimStartMs ?? this.trimStartMs,
        trimEndMs: trimEndMs ?? this.trimEndMs,
        manualCuts: manualCuts ?? this.manualCuts,
        blurRegions: blurRegions ?? this.blurRegions,
        subtitles: subtitles ?? this.subtitles,
        music: music ?? this.music,
        playbackSpeed: playbackSpeed ?? this.playbackSpeed,
        aspectRatio: aspectRatio ?? this.aspectRatio,
        cropMode: cropMode ?? this.cropMode,
        dipToBlackMs: dipToBlackMs ?? this.dipToBlackMs,
        updatedAtMs: updatedAtMs ?? DateTime.now().millisecondsSinceEpoch,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'videoUri': videoUri,
        'displayName': displayName,
        'thumbnailPath': thumbnailPath,
        'durationMs': durationMs,
        'width': width,
        'height': height,
        'sizeBytes': sizeBytes,
        'hasAudio': hasAudio,
        'lectureType': lectureType.key,
        'color': color.toJson(),
        'audio': audio.toJson(),
        'silence': silence.toJson(),
        'branding': branding.toJson(),
        'exportSettings': exportSettings.toJson(),
        'chapters': chapters.map((e) => e.toJson()).toList(),
        'trimStartMs': trimStartMs,
        'trimEndMs': trimEndMs,
        'manualCuts': manualCuts.map((e) => e.toJson()).toList(),
        'blurRegions': blurRegions.map((e) => e.toJson()).toList(),
        'subtitles': subtitles.toJson(),
        'music': music.toJson(),
        'playbackSpeed': playbackSpeed,
        'aspectRatio': aspectRatio,
        'cropMode': cropMode,
        'dipToBlackMs': dipToBlackMs,
        'updatedAtMs': updatedAtMs,
      };

  factory LectureProject.fromJson(Map<String, dynamic> json) => LectureProject(
        id: json['id'] as String? ?? 'proj_${DateTime.now().microsecondsSinceEpoch}',
        title: json['title'] as String? ?? 'حصة جديدة',
        videoUri: json['videoUri'] as String? ?? '',
        displayName: json['displayName'] as String? ?? 'video.mp4',
        thumbnailPath: json['thumbnailPath'] as String?,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        width: (json['width'] as num?)?.toInt() ?? 1280,
        height: (json['height'] as num?)?.toInt() ?? 720,
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        hasAudio: json['hasAudio'] as bool? ?? true,
        lectureType: LectureType.fromKey(json['lectureType'] as String?),
        color: ColorSettings.fromJson(
            json['color'] == null ? null : Map<String, dynamic>.from(json['color'] as Map)),
        audio: AudioSettings.fromJson(
            json['audio'] == null ? null : Map<String, dynamic>.from(json['audio'] as Map)),
        silence: SilenceSettings.fromJson(
            json['silence'] == null ? null : Map<String, dynamic>.from(json['silence'] as Map)),
        branding: BrandingSettings.fromJson(
            json['branding'] == null ? null : Map<String, dynamic>.from(json['branding'] as Map)),
        exportSettings: ExportSettings.fromJson(
            json['exportSettings'] == null ? null : Map<String, dynamic>.from(json['exportSettings'] as Map)),
        chapters: (json['chapters'] as List?)
                ?.map((e) =>
                    ChapterMarker.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        trimStartMs: (json['trimStartMs'] as num?)?.toInt() ?? 0,
        trimEndMs: (json['trimEndMs'] as num?)?.toInt() ?? 0,
        manualCuts: (json['manualCuts'] as List?)
                ?.map((e) =>
                    TimeRange.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        blurRegions: (json['blurRegions'] as List?)
                ?.map((e) =>
                    BlurRegion.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList() ??
            const [],
        subtitles: SubtitleSettings.fromJson(json['subtitles'] == null
            ? null
            : Map<String, dynamic>.from(json['subtitles'] as Map)),
        music: MusicSettings.fromJson(json['music'] == null
            ? null
            : Map<String, dynamic>.from(json['music'] as Map)),
        playbackSpeed: (json['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
        aspectRatio: json['aspectRatio'] as String? ?? 'original',
        cropMode: json['cropMode'] as String? ?? 'fit',
        dipToBlackMs: (json['dipToBlackMs'] as num?)?.toInt() ?? 0,
        updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      );
}

class ExportedRecord {
  final String id;
  final String title;
  final String uri;
  final String displayName;
  final String folder;
  final int sizeBytes;
  final int durationMs;
  final int originalDurationMs;
  final int elapsedSeconds;
  final String? chaptersText;
  final int createdAtMs;

  const ExportedRecord({
    required this.id,
    required this.title,
    required this.uri,
    required this.displayName,
    required this.folder,
    required this.sizeBytes,
    required this.durationMs,
    required this.originalDurationMs,
    required this.elapsedSeconds,
    this.chaptersText,
    required this.createdAtMs,
  });

  int get savedMs => (originalDurationMs - durationMs).clamp(0, originalDurationMs);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'uri': uri,
        'displayName': displayName,
        'folder': folder,
        'sizeBytes': sizeBytes,
        'durationMs': durationMs,
        'originalDurationMs': originalDurationMs,
        'elapsedSeconds': elapsedSeconds,
        'chaptersText': chaptersText,
        'createdAtMs': createdAtMs,
      };

  factory ExportedRecord.fromJson(Map<String, dynamic> json) => ExportedRecord(
        id: json['id'] as String? ?? 'exp_${DateTime.now().microsecondsSinceEpoch}',
        title: json['title'] as String? ?? 'حصة ممنتجة',
        uri: json['uri'] as String? ?? '',
        displayName: json['displayName'] as String? ?? 'lesson.mp4',
        folder: json['folder'] as String? ?? 'Movies/HessaCut',
        sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
        originalDurationMs: (json['originalDurationMs'] as num?)?.toInt() ?? 0,
        elapsedSeconds: (json['elapsedSeconds'] as num?)?.toInt() ?? 0,
        chaptersText: json['chaptersText'] as String?,
        createdAtMs: (json['createdAtMs'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      );
}

const Object _sentinel = Object();
