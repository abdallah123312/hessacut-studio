import 'package:flutter_test/flutter_test.dart';
import 'package:hessacut_studio/models/studio_models.dart';
import 'package:hessacut_studio/services/silence_engine.dart';

void main() {
  group('SilenceEngine', () {
    test('detects silences with breathing padding and ignores short pauses', () {
      // 100ms per frame => 100 frames = 10 seconds
      final db = <double>[
        ...List.filled(20, -18.0), // 0..2s speech
        ...List.filled(20, -48.0), // 2..4s long silence (should cut)
        ...List.filled(15, -19.0), // 4..5.5s speech
        ...List.filled(4, -50.0),  // 5.5..5.9s short breath (should ignore)
        ...List.filled(41, -17.0), // 5.9..10s speech
      ];

      final silences = SilenceEngine.detectSilences(
        dbLevels: db,
        frameMs: 100,
        durationMs: 10000,
        thresholdDb: -34.0,
        minSilenceMs: 900,
        paddingMs: 150,
      );

      expect(silences.length, 1);
      expect(silences.first.startMs, 2150);
      expect(silences.first.endMs, 3850);
      expect(silences.first.isKept, isFalse);
    });

    test('builds ordered keep segments and respects kept overrides', () {
      const silences = [
        SilenceInterval(startMs: 2000, endMs: 4000, isKept: false),
        SilenceInterval(startMs: 7000, endMs: 9000, isKept: true),
      ];
      final keeps = SilenceEngine.buildKeepSegments(
        durationMs: 12000,
        silences: silences,
        silenceTrimEnabled: true,
        mergeGapMs: 250,
      );

      expect(keeps.length, 2);
      expect(keeps[0].startMs, 0);
      expect(keeps[0].endMs, 2000);
      expect(keeps[1].startMs, 4000);
      expect(keeps[1].endMs, 12000);
    });

    test('maps YouTube chapter timestamps accurately after cuts and intro card', () {
      final project = LectureProject(
        id: 'p1',
        title: 'حصة الفيزياء',
        videoUri: 'content://video/1',
        displayName: 'physics.mp4',
        durationMs: 1800000, // 30 minutes
        width: 1920,
        height: 1080,
        sizeBytes: 500 * 1024 * 1024,
        branding: const BrandingSettings(
          autoIntroEnabled: true,
          autoIntroDurationMs: 4000,
        ),
        silence: const SilenceSettings(
          enabled: true,
          intervals: [
            SilenceInterval(startMs: 60000, endMs: 120000), // 1 min cut
          ],
        ),
        chapters: const [
          ChapterMarker(id: 'c1', title: 'المقدمة', timeMs: 0),
          ChapterMarker(id: 'c2', title: 'قانون أوم', timeMs: 300000), // 5:00 -> 4:04
        ],
        updatedAtMs: 0,
      );

      final formatted = SilenceEngine.formatYouTubeChapters(project);
      expect(formatted, '00:00 المقدمة\n04:04 قانون أوم');
    });

    test('handles 2-hour lecture envelope efficiently', () {
      // 72,000 bins (2 hours at 100ms)
      final db = List<double>.generate(
        72000,
        (i) => (i % 600 >= 500) ? -48.0 : -18.0, // 10s pause every minute
      );
      final sw = Stopwatch()..start();
      final silences = SilenceEngine.detectSilences(
        dbLevels: db,
        frameMs: 100,
        durationMs: 7200000,
        thresholdDb: -34.0,
        minSilenceMs: 1000,
        paddingMs: 150,
      );
      sw.stop();

      expect(silences.length, 120);
      expect(sw.elapsedMilliseconds, lessThan(200));
    });

    test('formats durations and file sizes cleanly', () {
      expect(SilenceEngine.formatTimestamp(3661000), '1:01:01');
      expect(SilenceEngine.formatArabicDuration(5400000), '1 س 30 د');
      expect(SilenceEngine.formatFileSize(1536 * 1024 * 1024), '1.50 GB');
    });

    test('LectureProject JSON round-trip preserves settings', () {
      const original = LectureProject(
        id: 'proj_42',
        title: 'مراجعة جبر نهائية',
        videoUri: 'content://media/42',
        displayName: 'algebra.mp4',
        durationMs: 5400000,
        width: 1920,
        height: 1080,
        sizeBytes: 980000000,
        lectureType: LectureType.screenRecording,
        color: ColorSettings(
          enabled: true,
          presetId: 'screen',
          sharpen: 0.45,
        ),
        audio: AudioSettings(
          enabled: true,
          presetId: 'podcast',
          gainDb: 2.5,
        ),
        branding: BrandingSettings(
          teacherName: 'أ. أحمد علي',
          subjectName: 'الرياضيات',
          autoIntroEnabled: true,
          lowerThirdStyle: 'glass',
        ),
        updatedAtMs: 123456,
      );

      final decoded = LectureProject.fromJson(original.toJson());
      expect(decoded.id, original.id);
      expect(decoded.title, original.title);
      expect(decoded.lectureType, LectureType.screenRecording);
      expect(decoded.color.sharpen, closeTo(0.45, 0.001));
      expect(decoded.audio.gainDb, closeTo(2.5, 0.001));
      expect(decoded.branding.teacherName, 'أ. أحمد علي');
    });

    test('merges trimStart/trimEnd, manual cuts, and overlapping silence cuts without double counting', () {
      const project = LectureProject(
        id: 'trim_test',
        title: 'حصة الكيمياء',
        videoUri: 'content://video/2',
        displayName: 'chem.mp4',
        durationMs: 600000, // 10 min
        width: 1920,
        height: 1080,
        sizeBytes: 100000000,
        branding: BrandingSettings(autoIntroEnabled: false),
        trimStartMs: 30000, // trim first 30s
        trimEndMs: 570000, // trim last 30s (remaining window: 540s)
        manualCuts: [
          TimeRange(startMs: 120000, endMs: 180000), // 1 min manual cut
        ],
        silence: SilenceSettings(
          enabled: true,
          intervals: [
            // Overlaps manual cut from 150s..210s => merged cut is 120s..210s (90s)
            SilenceInterval(startMs: 150000, endMs: 210000),
          ],
        ),
        chapters: [
          ChapterMarker(id: 'c1', title: 'البداية', timeMs: 0),
          ChapterMarker(id: 'c2', title: 'التفاعلات', timeMs: 270000), // 4:30 -> minus 30s trim - 90s cut = 2:30
        ],
        updatedAtMs: 0,
      );

      final keeps = SilenceEngine.buildKeepSegments(
        durationMs: project.durationMs,
        silences: project.silence.intervals,
        silenceTrimEnabled: project.silence.enabled,
        mergeGapMs: project.silence.mergeGapMs,
        trimStartMs: project.trimStartMs,
        trimEndMs: project.trimEndMs,
        manualCuts: project.manualCuts,
      );

      expect(keeps.length, 2);
      expect(keeps[0].startMs, 30000);
      expect(keeps[0].endMs, 120000);
      expect(keeps[1].startMs, 210000);
      expect(keeps[1].endMs, 570000);
      // Total removed: 30s start + 90s merged + 30s end = 150s (2.5 min)
      expect(SilenceEngine.totalRemovedMs(project), 150000);
      expect(SilenceEngine.formatYouTubeChapters(project), '00:00 البداية\n02:30 التفاعلات');

      final roundTrip = LectureProject.fromJson(project.toJson());
      expect(roundTrip.trimStartMs, 30000);
      expect(roundTrip.trimEndMs, 570000);
      expect(roundTrip.manualCuts.length, 1);
      expect(roundTrip.manualCuts.first.startMs, 120000);
      expect(roundTrip.manualCuts.first.endMs, 180000);
    });

    test('parseTimestamp parses ss, mm:ss, and hh:mm:ss and rejects invalid input', () {
      expect(SilenceEngine.parseTimestamp('45'), 45000);
      expect(SilenceEngine.parseTimestamp('12:30'), 750000);
      expect(SilenceEngine.parseTimestamp('1:05:10'), 3910000);
      expect(SilenceEngine.parseTimestamp('12:90'), isNull);
      expect(SilenceEngine.parseTimestamp('abc'), isNull);
    });

    test('consolidates fragmented keep segments to protect Media3 on long lectures', () {
      final segs = List.generate(
        350,
        (i) => TimeRange(startMs: i * 5000, endMs: i * 5000 + 4000),
      );
      final consolidated = SilenceEngine.consolidateKeepSegments(segs, maxSegments: 220);
      expect(consolidated.length, 220);
      expect(consolidated.first.startMs, 0);
      expect(consolidated.last.endMs, segs.last.endMs);
    });

    test('parses and formats Arabic SRT subtitles and maps after cuts and speed', () {
      const sampleSrt = '''1
00:00:01,000 --> 00:00:05,500
أهلاً بيكم في حصة الفيزياء

2
00:01:02,000 --> 00:01:06,000
النهارده هنشرح قانون أوم
''';
      final cues = SilenceEngine.parseSrt(sampleSrt);
      expect(cues.length, 2);
      expect(cues[0].text, 'أهلاً بيكم في حصة الفيزياء');
      expect(cues[1].startMs, 62000);

      final exported = SilenceEngine.formatSrt(cues);
      expect(exported, contains('00:00:01,000 --> 00:00:05,500'));
      expect(exported, contains('النهارده هنشرح قانون أوم'));

      final proj = LectureProject(
        id: 'p_sub',
        title: 'اختبار سرعة وترجمة',
        videoUri: 'content://v/1',
        displayName: 'v.mp4',
        durationMs: 300000,
        width: 1920,
        height: 1080,
        sizeBytes: 10000000,
        branding: const BrandingSettings(
          autoIntroEnabled: false,
          autoOutroEnabled: false,
        ),
        playbackSpeed: 2.0,
        silence: const SilenceSettings(
          enabled: true,
          intervals: [SilenceInterval(startMs: 30000, endMs: 60000)], // 30s cut
        ),
        subtitles: SubtitleSettings(enabled: true, cues: cues),
        updatedAtMs: 0,
      );

      // 62000ms - 30000ms cut = 32000ms / 2.0 speed = 16000ms
      final mapped = SilenceEngine.mapCuesToEditedTimeline(proj);
      expect(mapped.length, 2);
      expect(mapped[1].startMs, 16000);
      expect(mapped[1].endMs, 18000);
      // Total: (300000 - 30000) / 2 = 135000ms
      expect(SilenceEngine.finalEditedDurationMs(proj), 135000);
    });

    test('v1.1 LectureProject JSON round-trip preserves blur, music, speed, ratio, and fade', () {
      const p = LectureProject(
        id: 'p11',
        title: 'مراجعة نهائية',
        videoUri: 'content://v/11',
        displayName: 'rev.mp4',
        durationMs: 3600000,
        width: 1920,
        height: 1080,
        sizeBytes: 500000000,
        playbackSpeed: 1.25,
        aspectRatio: '9:16',
        cropMode: 'crop',
        dipToBlackMs: 900,
        blurRegions: [BlurRegion(id: 'b1', x: 0.1, y: 0.2, width: 0.3, height: 0.15, strength: 0.9)],
        music: MusicSettings(enabled: true, audioUri: 'content://a/1', volume: 0.2, duckingStrength: 0.8),
        audio: AudioSettings(adaptiveDenoiseEnabled: true, adaptiveDenoiseStrength: 0.7),
        updatedAtMs: 1,
      );
      final back = LectureProject.fromJson(p.toJson());
      expect(back.playbackSpeed, closeTo(1.25, 0.001));
      expect(back.aspectRatio, '9:16');
      expect(back.cropMode, 'crop');
      expect(back.dipToBlackMs, 900);
      expect(back.blurRegions.length, 1);
      expect(back.music.enabled, isTrue);
      expect(back.music.duckingStrength, closeTo(0.8, 0.001));
      expect(back.audio.adaptiveDenoiseStrength, closeTo(0.7, 0.001));
    });
  });
}
