import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../models/studio_models.dart';
import '../services/silence_engine.dart';
import '../theme/studio_theme.dart';

class WaveformTimeline extends StatelessWidget {
  final int durationMs;
  final int positionMs;
  final List<double> peaks;
  final List<SilenceInterval> silences;
  final bool silenceEnabled;
  final List<ChapterMarker> chapters;
  final bool hasIntro;
  final bool hasOutro;
  final int trimStartMs;
  final int trimEndMs;
  final List<TimeRange> manualCuts;
  final int? pendingCutStartMs;
  final ValueChanged<int> onSeek;

  const WaveformTimeline({
    super.key,
    required this.durationMs,
    required this.positionMs,
    required this.peaks,
    required this.silences,
    required this.silenceEnabled,
    required this.chapters,
    required this.hasIntro,
    required this.hasOutro,
    this.trimStartMs = 0,
    this.trimEndMs = 0,
    this.manualCuts = const [],
    this.pendingCutStartMs,
    required this.onSeek,
  });

  void _handleTouch(Offset localPos, double width) {
    if (durationMs <= 0 || width <= 0) return;
    final ratio = (localPos.dx / width).clamp(0.0, 1.0);
    // Right-to-left or standard left-to-right timeline? Standard video timelines run LTR
    onSeek((ratio * durationMs).round());
  }

  @override
  Widget build(BuildContext context) {
    final effectiveDur = math.max(1, durationMs);
    final playRatio = (positionMs / effectiveDur).clamp(0.0, 1.0);
    final effectiveEnd = (trimEndMs > 0 && trimEndMs <= durationMs)
        ? trimEndMs
        : durationMs;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: StudioColors.bgElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: StudioColors.border),
        ),
        child: Column(
          children: [
            // Ruler row
            Row(
              children: [
                if (hasIntro)
                  _MiniBlock(label: 'INTRO', color: StudioColors.primary),
                const SizedBox(width: 4),
                Text(
                  SilenceEngine.formatTimestamp(0),
                  style: const TextStyle(color: StudioColors.textMuted, fontSize: 10),
                ),
                const Spacer(),
                Text(
                  SilenceEngine.formatTimestamp(positionMs),
                  style: const TextStyle(
                    color: StudioColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  SilenceEngine.formatTimestamp(durationMs),
                  style: const TextStyle(color: StudioColors.textMuted, fontSize: 10),
                ),
                const SizedBox(width: 4),
                if (hasOutro)
                  _MiniBlock(label: 'OUTRO', color: StudioColors.amber),
              ],
            ),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _handleTouch(d.localPosition, w),
                  onHorizontalDragUpdate: (d) => _handleTouch(d.localPosition, w),
                  child: SizedBox(
                    height: 54,
                    width: w,
                    child: CustomPaint(
                      painter: _WaveformPainter(
                        durationMs: effectiveDur,
                        playRatio: playRatio,
                        peaks: peaks,
                        silences: silences,
                        silenceEnabled: silenceEnabled,
                        chapters: chapters,
                        trimStartMs: trimStartMs,
                        trimEndMs: effectiveEnd,
                        manualCuts: manualCuts,
                        pendingCutStartMs: pendingCutStartMs,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBlock extends StatelessWidget {
  final String label;
  final Color color;
  const _MiniBlock({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 0.7),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 8.5, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final int durationMs;
  final double playRatio;
  final List<double> peaks;
  final List<SilenceInterval> silences;
  final bool silenceEnabled;
  final List<ChapterMarker> chapters;
  final int trimStartMs;
  final int trimEndMs;
  final List<TimeRange> manualCuts;
  final int? pendingCutStartMs;

  _WaveformPainter({
    required this.durationMs,
    required this.playRatio,
    required this.peaks,
    required this.silences,
    required this.silenceEnabled,
    required this.chapters,
    required this.trimStartMs,
    required this.trimEndMs,
    required this.manualCuts,
    required this.pendingCutStartMs,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final midY = h / 2 + 2;

    // Background track
    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 8, w, h - 10),
      const Radius.circular(8),
    );
    canvas.drawRRect(bgRect, Paint()..color = const Color(0xFF0E1524));

    // Waveform bars
    final count = peaks.isNotEmpty ? peaks.length : 120;
    final step = w / count;
    final barW = math.max(1.2, step * 0.62);
    final playedPaint = Paint()..color = StudioColors.primary.withValues(alpha: 0.9);
    final unplayedPaint = Paint()..color = const Color(0xFF3A4F6B);

    for (var i = 0; i < count; i++) {
      final ratio = i / count;
      final amp = peaks.isNotEmpty
          ? peaks[i].clamp(0.06, 1.0)
          : (0.28 + 0.45 * math.sin(i * 0.37).abs() * math.cos(i * 0.11).abs());
      final barH = amp * (h - 22);
      final x = i * step;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x + barW / 2, midY), width: barW, height: barH),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(rect, ratio <= playRatio ? playedPaint : unplayedPaint);
    }

    // Silence cut overlays
    if (silenceEnabled && silences.isNotEmpty) {
      final cutFill = Paint()..color = StudioColors.rose.withValues(alpha: 0.30);
      final cutStripe = Paint()
        ..color = StudioColors.rose.withValues(alpha: 0.80)
        ..strokeWidth = 1.6;
      final keptFill = Paint()..color = StudioColors.amber.withValues(alpha: 0.20);

      for (final s in silences) {
        final sx = (s.startMs / durationMs).clamp(0.0, 1.0) * w;
        final ex = (s.endMs / durationMs).clamp(0.0, 1.0) * w;
        final segW = math.max(1.5, ex - sx);
        final rect = Rect.fromLTWH(sx, 8, segW, h - 10);
        if (s.isKept) {
          canvas.drawRect(rect, keptFill);
        } else {
          canvas.drawRect(rect, cutFill);
          canvas.drawLine(Offset(sx, 8), Offset(sx + segW, 8), cutStripe);
        }
      }
    }

    // Manual cuts overlays (distinct orange-crimson fill + bottom stripe)
    if (manualCuts.isNotEmpty) {
      final manualFill = Paint()..color = const Color(0xFFF97316).withValues(alpha: 0.42);
      final manualBorder = Paint()
        ..color = const Color(0xFFFB923C)
        ..strokeWidth = 2.0;
      for (final c in manualCuts) {
        final sx = (c.startMs / durationMs).clamp(0.0, 1.0) * w;
        final ex = (c.endMs / durationMs).clamp(0.0, 1.0) * w;
        final segW = math.max(2.0, ex - sx);
        canvas.drawRect(Rect.fromLTWH(sx, 8, segW, h - 10), manualFill);
        canvas.drawLine(Offset(sx, h - 2), Offset(sx + segW, h - 2), manualBorder);
        canvas.drawLine(Offset(sx, 8), Offset(sx, h - 2), manualBorder);
        canvas.drawLine(Offset(sx + segW, 8), Offset(sx + segW, h - 2), manualBorder);
      }
    }

    // Trim Start / End dimmed curtains + crisp edge bars
    final curtainPaint = Paint()..color = const Color(0xFF04070C).withValues(alpha: 0.72);
    final handlePaint = Paint()
      ..color = StudioColors.sky
      ..strokeWidth = 2.8;
    if (trimStartMs > 0) {
      final tx = (trimStartMs / durationMs).clamp(0.0, 1.0) * w;
      canvas.drawRect(Rect.fromLTWH(0, 8, tx, h - 10), curtainPaint);
      canvas.drawLine(Offset(tx, 6), Offset(tx, h), handlePaint);
    }
    if (trimEndMs < durationMs) {
      final ex = (trimEndMs / durationMs).clamp(0.0, 1.0) * w;
      canvas.drawRect(Rect.fromLTWH(ex, 8, w - ex, h - 10), curtainPaint);
      canvas.drawLine(Offset(ex, 6), Offset(ex, h), handlePaint);
    }

    // Pending mark-in cut indicator
    if (pendingCutStartMs != null) {
      final mx = (pendingCutStartMs! / durationMs).clamp(0.0, 1.0) * w;
      final markPaint = Paint()
        ..color = const Color(0xFFFB923C)
        ..strokeWidth = 2.4;
      canvas.drawLine(Offset(mx, 2), Offset(mx, h), markPaint);
      canvas.drawCircle(Offset(mx, 4), 4.5, Paint()..color = const Color(0xFFFB923C));
    }

    // Chapter pins
    final chPaint = Paint()..color = StudioColors.amber;
    for (final ch in chapters) {
      final cx = (ch.timeMs / durationMs).clamp(0.0, 1.0) * w;
      final path = Path()
        ..moveTo(cx, 8)
        ..lineTo(cx - 4, 1)
        ..lineTo(cx + 4, 1)
        ..close();
      canvas.drawPath(path, chPaint);
    }

    // Playhead
    final px = playRatio * w;
    final linePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.0;
    canvas.drawLine(Offset(px, 2), Offset(px, h), linePaint);
    canvas.drawCircle(Offset(px, 4), 4.2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter old) =>
      old.playRatio != playRatio ||
      old.peaks != peaks ||
      old.silences != silences ||
      old.silenceEnabled != silenceEnabled ||
      old.chapters != chapters ||
      old.durationMs != durationMs ||
      old.trimStartMs != trimStartMs ||
      old.trimEndMs != trimEndMs ||
      old.manualCuts != manualCuts ||
      old.pendingCutStartMs != pendingCutStartMs;
}
