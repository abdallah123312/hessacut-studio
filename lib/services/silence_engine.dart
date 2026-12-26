import '../models/studio_models.dart';

/// Fast, pure-Dart silence interval calculator, keep-segment builder,
/// chapter timestamp mapper, and YouTube formatter for 1-2+ hour lectures.
class SilenceEngine {
  /// Recomputes silence intervals from the cached dB envelope in milliseconds.
  static List<SilenceInterval> detectSilences({
    required List<double> dbLevels,
    required int frameMs,
    required int durationMs,
    required double thresholdDb,
    required int minSilenceMs,
    required int paddingMs,
    List<SilenceInterval> previous = const [],
  }) {
    if (dbLevels.isEmpty || frameMs <= 0 || durationMs <= 0) return const [];

    final prevKept = previous.where((e) => e.isKept).toList();
    final raw = <SilenceInterval>[];
    int? silentStartIdx;

    for (var i = 0; i < dbLevels.length; i++) {
      final isSilent = dbLevels[i] <= thresholdDb;
      if (isSilent && silentStartIdx == null) {
        silentStartIdx = i;
      } else if (!isSilent && silentStartIdx != null) {
        _appendIfLongEnough(
          raw,
          silentStartIdx,
          i,
          frameMs,
          durationMs,
          minSilenceMs,
          paddingMs,
          prevKept,
        );
        silentStartIdx = null;
      }
    }
    if (silentStartIdx != null) {
      _appendIfLongEnough(
        raw,
        silentStartIdx,
        dbLevels.length,
        frameMs,
        durationMs,
        minSilenceMs,
        paddingMs,
        prevKept,
      );
    }
    return raw;
  }

  static void _appendIfLongEnough(
    List<SilenceInterval> out,
    int startIdx,
    int endIdx,
    int frameMs,
    int durationMs,
    int minSilenceMs,
    int paddingMs,
    List<SilenceInterval> prevKept,
  ) {
    final rawStart = startIdx * frameMs;
    final rawEnd = (endIdx * frameMs).clamp(0, durationMs);
    if (rawEnd - rawStart < minSilenceMs) return;

    // Apply breathing padding so speech attacks & tails are never clipped
    final startMs = rawStart == 0 ? 0 : (rawStart + paddingMs);
    final endMs = rawEnd >= durationMs ? durationMs : (rawEnd - paddingMs);
    if (endMs - startMs < 220) return;

    final kept = prevKept.any(
      (k) => k.startMs < endMs && k.endMs > startMs,
    );
    out.add(SilenceInterval(startMs: startMs, endMs: endMs, isKept: kept));
  }

  /// Builds ordered kept video segments for Media3 Composition clipping,
  /// unifying start/end trims, manual cuts, and auto-detected silence cuts.
  static List<TimeRange> buildKeepSegments({
    required int durationMs,
    required List<SilenceInterval> silences,
    required bool silenceTrimEnabled,
    int mergeGapMs = 300,
    int trimStartMs = 0,
    int trimEndMs = 0,
    List<TimeRange> manualCuts = const [],
  }) {
    if (durationMs <= 0) return const [];
    final rangeStart = trimStartMs.clamp(0, durationMs);
    final rangeEnd = (trimEndMs > 0 && trimEndMs <= durationMs)
        ? trimEndMs
        : durationMs;
    if (rangeEnd <= rangeStart) {
      return [TimeRange(startMs: 0, endMs: durationMs)];
    }

    final rawCuts = <TimeRange>[];
    if (silenceTrimEnabled) {
      for (final s in silences) {
        if (!s.isKept && s.endMs > s.startMs) {
          rawCuts.add(TimeRange(startMs: s.startMs, endMs: s.endMs));
        }
      }
    }
    for (final c in manualCuts) {
      if (c.endMs > c.startMs) rawCuts.add(c);
    }

    if (rawCuts.isEmpty) {
      return [TimeRange(startMs: rangeStart, endMs: rangeEnd)];
    }

    // Clip cuts to [rangeStart, rangeEnd] and merge overlapping/adjacent intervals
    final clipped = rawCuts
        .map((c) => TimeRange(
              startMs: c.startMs.clamp(rangeStart, rangeEnd),
              endMs: c.endMs.clamp(rangeStart, rangeEnd),
            ))
        .where((c) => c.endMs > c.startMs)
        .toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));

    final mergedCuts = <TimeRange>[];
    for (final c in clipped) {
      if (mergedCuts.isNotEmpty && c.startMs <= mergedCuts.last.endMs + mergeGapMs) {
        final prev = mergedCuts.removeLast();
        mergedCuts.add(TimeRange(
          startMs: prev.startMs,
          endMs: c.endMs > prev.endMs ? c.endMs : prev.endMs,
        ));
      } else {
        mergedCuts.add(c);
      }
    }

    final kept = <TimeRange>[];
    var cursor = rangeStart;

    for (final cut in mergedCuts) {
      if (cut.startMs > cursor) {
        final seg = TimeRange(startMs: cursor, endMs: cut.startMs);
        if (seg.durationMs >= 160) kept.add(seg);
      }
      if (cut.endMs > cursor) cursor = cut.endMs;
    }

    if (cursor < rangeEnd) {
      final tail = TimeRange(startMs: cursor, endMs: rangeEnd);
      if (tail.durationMs >= 160) {
        kept.add(tail);
      } else if (kept.isNotEmpty) {
        final prev = kept.removeLast();
        kept.add(TimeRange(startMs: prev.startMs, endMs: rangeEnd));
      }
    }

    return kept.isEmpty ? [TimeRange(startMs: rangeStart, endMs: rangeEnd)] : kept;
  }

  /// Calculates total silence time removed (ms).
  static int totalCutMs(SilenceSettings s) {
    if (!s.enabled || s.intervals.isEmpty) return 0;
    return s.intervals
        .where((e) => !e.isKept)
        .fold<int>(0, (sum, e) => sum + e.durationMs);
  }

  /// Calculates total time removed across start/end trims, manual cuts, and silence cuts (no double counting).
  static int totalRemovedMs(LectureProject project) {
    if (project.durationMs <= 0) return 0;
    final keeps = buildKeepSegments(
      durationMs: project.durationMs,
      silences: project.silence.intervals,
      silenceTrimEnabled: project.silence.enabled,
      mergeGapMs: project.silence.mergeGapMs,
      trimStartMs: project.trimStartMs,
      trimEndMs: project.trimEndMs,
      manualCuts: project.manualCuts,
    );
    final keptMs = keeps.fold<int>(0, (sum, s) => sum + s.durationMs);
    return (project.durationMs - keptMs).clamp(0, project.durationMs);
  }

  /// Calculates intro duration added to final exported video.
  static int introDurationMs(BrandingSettings b) {
    if (b.introClipUri != null && b.introClipUri!.isNotEmpty) return 0;
    return b.autoIntroEnabled ? b.autoIntroDurationMs : 0;
  }

  /// Calculates outro duration added to final exported video.
  static int outroDurationMs(BrandingSettings b) {
    if (b.outroClipUri != null && b.outroClipUri!.isNotEmpty) return 0;
    return b.autoOutroEnabled ? b.autoOutroDurationMs : 0;
  }

  /// Maps an original-video timestamp into the final cut timeline (including intro card offset).
  static int mapOriginalToEditedMs({
    required int originalMs,
    required List<TimeRange> keepSegments,
    int introOffsetMs = 0,
  }) {
    if (keepSegments.isEmpty) return originalMs + introOffsetMs;
    var acc = introOffsetMs;
    for (final seg in keepSegments) {
      if (originalMs < seg.startMs) return acc;
      if (originalMs <= seg.endMs) {
        return acc + (originalMs - seg.startMs);
      }
      acc += seg.durationMs;
    }
    return acc;
  }

  /// Suggests natural lecture chapters from long pauses (> 3.2 seconds).
  static List<ChapterMarker> suggestChapters({
    required List<SilenceInterval> silences,
    required int durationMs,
    int minPauseForChapterMs = 3200,
    int minGapBetweenChaptersMs = 180000, // 3 minutes
    int maxChapters = 18,
  }) {
    final chapters = <ChapterMarker>[
      const ChapterMarker(
        id: 'ch_start',
        title: 'المقدمة وبداية الشرح',
        timeMs: 0,
        isAuto: true,
      ),
    ];

    var lastTime = 0;
    var index = 2;
    for (final s in silences) {
      if (chapters.length >= maxChapters) break;
      if (s.durationMs >= minPauseForChapterMs &&
          s.endMs - lastTime >= minGapBetweenChaptersMs &&
          s.endMs < durationMs - 45000) {
        chapters.add(
          ChapterMarker(
            id: 'ch_auto_${s.endMs}',
            title: 'المحور $index',
            timeMs: s.endMs,
            isAuto: true,
          ),
        );
        lastTime = s.endMs;
        index++;
      }
    }
    return chapters;
  }

  /// Generates copy-ready YouTube Chapters description text aligned to the final edited video.
  static String formatYouTubeChapters(LectureProject project) {
    if (project.chapters.isEmpty) return '';
    final sorted = [...project.chapters]
      ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
    final keeps = buildKeepSegments(
      durationMs: project.durationMs,
      silences: project.silence.intervals,
      silenceTrimEnabled: project.silence.enabled,
      mergeGapMs: project.silence.mergeGapMs,
      trimStartMs: project.trimStartMs,
      trimEndMs: project.trimEndMs,
      manualCuts: project.manualCuts,
    );
    final introOffset = introDurationMs(project.branding);
    final lines = <String>[];
    for (final ch in sorted) {
      final mapped = ch.timeMs == 0
          ? 0
          : mapOriginalToEditedMs(
              originalMs: ch.timeMs,
              keepSegments: keeps,
              introOffsetMs: introOffset,
            );
      lines.add('${formatTimestamp(mapped)} ${ch.title}');
    }
    return lines.join('\n');
  }

  /// Estimates exported file size in bytes.
  static int estimateExportBytes(LectureProject project) {
    final removed = totalRemovedMs(project);
    final finalMs = (project.durationMs - removed + introDurationMs(project.branding) + outroDurationMs(project.branding))
        .clamp(1000, 6 * 3600 * 1000);
    final vBps = project.exportSettings.bitrateFor(project.width, project.height);
    const aBps = 128_000;
    return (((vBps + aBps) / 8.0) * (finalMs / 1000.0)).round();
  }

  /// Parses "ss", "mm:ss", or "hh:mm:ss" into milliseconds. Returns null if invalid.
  static int? parseTimestamp(String input) {
    final cleaned = input.trim();
    if (cleaned.isEmpty) return null;
    final parts = cleaned.split(':');
    if (parts.length > 3) return null;
    final nums = <int>[];
    for (final p in parts) {
      final v = int.tryParse(p.trim());
      if (v == null || v < 0) return null;
      nums.add(v);
    }
    if (nums.length == 1) return nums[0] * 1000;
    if (nums.length == 2) {
      if (nums[1] >= 60) return null;
      return (nums[0] * 60 + nums[1]) * 1000;
    }
    if (nums[1] >= 60 || nums[2] >= 60) return null;
    return (nums[0] * 3600 + nums[1] * 60 + nums[2]) * 1000;
  }

  static String formatTimestamp(int ms) {
    final totalSec = (ms / 1000).floor().clamp(0, 99 * 3600);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    if (h > 0) return '$h:$mm:$ss';
    return '$mm:$ss';
  }

  static String formatArabicDuration(int ms) {
    final totalSec = (ms / 1000).round().clamp(0, 99 * 3600);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      if (m == 0) return '$h س';
      return '$h س $m د';
    }
    if (m > 0) {
      if (s == 0) return '$m د';
      return '$m د $s ث';
    }
    return '$s ث';
  }

  static String formatFileSize(int bytes) {
    if (bytes <= 0) return '—';
    const kb = 1024.0;
    const mb = kb * 1024.0;
    const gb = mb * 1024.0;
    if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(2)} GB';
    if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(0)} MB';
    return '${(bytes / kb).toStringAsFixed(0)} KB';
  }
}
