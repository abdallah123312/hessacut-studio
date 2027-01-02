import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/studio_models.dart';
import '../services/native_bridge.dart';
import '../services/silence_engine.dart';
import '../services/studio_store.dart';
import '../theme/studio_theme.dart';
import '../widgets/studio_components.dart';

class ExportScreen extends StatefulWidget {
  final StudioStore store;
  final LectureProject project;
  final ValueChanged<LectureProject> onProjectChanged;

  const ExportScreen({
    super.key,
    required this.store,
    required this.project,
    required this.onProjectChanged,
  });

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  late LectureProject _project;
  int? _availableBytes;

  @override
  void initState() {
    super.initState();
    _project = widget.project;
    widget.store.addListener(_onStoreUpdate);
    _loadStorage();
  }

  Future<void> _loadStorage() async {
    try {
      final info = await NativeBridge.getStorageInfo();
      if (!mounted) return;
      setState(() {
        _availableBytes = (info['availableBytes'] as num?)?.toInt();
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreUpdate);
    super.dispose();
  }

  void _onStoreUpdate() {
    if (mounted) setState(() {});
  }

  void _updateExport(ExportSettings s) {
    setState(() => _project = _project.copyWith(exportSettings: s));
    widget.onProjectChanged(_project);
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.store.exportState;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'تصدير الحصة',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: job.completed && job.result != null
            ? _buildCompleted(job.result!)
            : job.isRunning
                ? _buildProgress(job)
                : _buildSetup(job),
      ),
    );
  }

  Widget _buildSetup(ExportJobState job) {
    final cutMs = SilenceEngine.totalRemovedMs(_project);
    final finalMs = SilenceEngine.finalEditedDurationMs(_project);
    final estBytes = SilenceEngine.estimateExportBytes(_project);
    final reqBytes = (estBytes * 1.35).round();
    final lowStorage = _availableBytes != null && _availableBytes! < reqBytes;
    final hasLogo = _project.branding.logoUri != null &&
        _project.branding.logoUri!.isNotEmpty;
    final hasIntro = _project.branding.autoIntroEnabled ||
        (_project.branding.introClipUri?.isNotEmpty ?? false);
    final hasOutro = _project.branding.autoOutroEnabled ||
        (_project.branding.outroClipUri?.isNotEmpty ?? false);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        if (lowStorage) ...[
          Container(
            padding: const EdgeInsets.all(13),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: StudioColors.amber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StudioColors.amber.withValues(alpha: 0.55)),
            ),
            child: Row(
              children: [
                const Icon(Icons.sd_storage_outlined, color: StudioColors.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'تحذير مساحة منخفضة: المتاح ${SilenceEngine.formatFileSize(_availableBytes!)} والمطلوب تقريباً ${SilenceEngine.formatFileSize(reqBytes)}. اختر دقة 720p أو فرّغ مساحة قبل التصدير.',
                    style: const TextStyle(color: StudioColors.textPrimary, fontSize: 12, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
        ] else if (_availableBytes != null) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                const Icon(Icons.check_circle_outline_rounded, color: StudioColors.emerald, size: 15),
                const SizedBox(width: 6),
                Text(
                  'المساحة المتاحة: ${SilenceEngine.formatFileSize(_availableBytes!)} (كافية للتصدير)',
                  style: const TextStyle(color: StudioColors.emerald, fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],
        if (job.errorMessage != null) ...[
          Container(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: StudioColors.rose.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StudioColors.rose.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline_rounded, color: StudioColors.rose),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    job.errorMessage!,
                    style: const TextStyle(color: StudioColors.textPrimary, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Summary hero card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF102431), Color(0xFF141C2B)],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: StudioColors.primary.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: StudioColors.primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.movie_creation_rounded,
                        color: StudioColors.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _project.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: StudioColors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_project.lectureType.label} • ${_project.width}×${_project.height}',
                          style: const TextStyle(
                              color: StudioColors.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _MiniSummary(
                    label: 'المدة الأصلية',
                    value: SilenceEngine.formatArabicDuration(_project.durationMs),
                    color: StudioColors.textSecondary,
                  ),
                  _MiniSummary(
                    label: 'المدة النهائية',
                    value: SilenceEngine.formatArabicDuration(finalMs),
                    color: StudioColors.primary,
                  ),
                  _MiniSummary(
                    label: 'الوقت المُوفَّر',
                    value: cutMs > 0
                        ? SilenceEngine.formatArabicDuration(cutMs)
                        : '—',
                    color: StudioColors.emerald,
                  ),
                  _MiniSummary(
                    label: 'حجم تقريبي',
                    value: SilenceEngine.formatFileSize(estBytes),
                    color: StudioColors.amber,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Resolution
        const StudioSectionHeader(
          title: 'دقة الفيديو',
          subtitle: 'للحصص الطويلة (ساعة–ساعتين) ننصح بـ 720p للسرعة أو 1080p لأعلى وضوح',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _ChoiceTile(
              title: 'الأصلية',
              subtitle: '${_project.width}×${_project.height}',
              selected: _project.exportSettings.targetHeight == 0,
              onTap: () => _updateExport(
                  _project.exportSettings.copyWith(targetHeight: 0)),
            ),
            const SizedBox(width: 8),
            _ChoiceTile(
              title: '720p HD',
              subtitle: 'سريع وخفيف',
              selected: _project.exportSettings.targetHeight == 720,
              onTap: () => _updateExport(
                  _project.exportSettings.copyWith(targetHeight: 720)),
            ),
            const SizedBox(width: 8),
            _ChoiceTile(
              title: '1080p FHD',
              subtitle: 'واضح جداً',
              selected: _project.exportSettings.targetHeight == 1080,
              onTap: () => _updateExport(
                  _project.exportSettings.copyWith(targetHeight: 1080)),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // Quality / Bitrate
        const StudioSectionHeader(
          title: 'جودة الضغط (Bitrate)',
          subtitle: 'حافظ على وضوح خط السبورة والنصوص مع حجم مناسب لليوتيوب والمنصات',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _ChoiceTile(
              title: 'سريع',
              subtitle: 'حجم أصغر',
              selected: _project.exportSettings.quality == 'fast',
              onTap: () => _updateExport(
                  _project.exportSettings.copyWith(quality: 'fast')),
            ),
            const SizedBox(width: 8),
            _ChoiceTile(
              title: 'متوازن',
              subtitle: 'موصى به',
              selected: _project.exportSettings.quality == 'balanced',
              onTap: () => _updateExport(
                  _project.exportSettings.copyWith(quality: 'balanced')),
            ),
            const SizedBox(width: 8),
            _ChoiceTile(
              title: 'جودة عالية',
              subtitle: 'تفاصيل كاملة',
              selected: _project.exportSettings.quality == 'high',
              onTap: () => _updateExport(
                  _project.exportSettings.copyWith(quality: 'high')),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Applied edits checklist
        const StudioSectionHeader(title: 'ملخص التعديلات التي ستُطبّق'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: StudioColors.border),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StudioPillBadge(
                label: _project.silence.enabled &&
                        _project.silence.intervals.any((e) => !e.isKept)
                    ? 'قص صمت (${_project.silence.intervals.where((e) => !e.isKept).length} قطع)'
                    : 'بدون قص صمت',
                icon: Icons.graphic_eq_outlined,
                color: _project.silence.enabled &&
                        _project.silence.intervals.any((e) => !e.isKept)
                    ? StudioColors.emerald
                    : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: _project.hasManualEdits
                    ? 'قص يدوي (${_project.manualCuts.length}${(_project.trimStartMs > 0 || (_project.trimEndMs > 0 && _project.trimEndMs < _project.durationMs)) ? " + تشذيب" : ""})'
                    : 'بدون قص يدوي',
                icon: Icons.content_cut_rounded,
                color: _project.hasManualEdits
                    ? const Color(0xFFFB923C)
                    : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: _project.color.enabled
                    ? 'ألوان: ${ColorSettings.presetLabels[_project.color.presetId] ?? "مخصص"}'
                    : 'الألوان الأصلية',
                icon: Icons.palette_outlined,
                color: _project.color.enabled
                    ? StudioColors.sky
                    : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: _project.audio.enabled
                    ? 'صوت: ${AudioSettings.presetLabels[_project.audio.presetId] ?? "محسّن"}'
                    : 'الصوت الأصلي',
                icon: Icons.graphic_eq_rounded,
                color: _project.audio.enabled
                    ? StudioColors.primary
                    : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: hasIntro ? 'مقدمة (Intro)' : 'بدون مقدمة',
                icon: Icons.play_circle_outline_rounded,
                color: hasIntro ? StudioColors.amber : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: hasOutro ? 'خاتمة (Outro)' : 'بدون خاتمة',
                icon: Icons.stop_circle_outlined,
                color: hasOutro ? StudioColors.amber : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: hasLogo ? 'شعار / علامة مائية' : 'بدون شعار',
                icon: Icons.branding_watermark_outlined,
                color: hasLogo ? StudioColors.primary : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: _project.branding.lowerThirdEnabled
                    ? 'شريط اسم المدرس'
                    : 'بدون شريط اسم',
                icon: Icons.badge_outlined,
                color: _project.branding.lowerThirdEnabled
                    ? StudioColors.sky
                    : StudioColors.textMuted,
              ),
              StudioPillBadge(
                label: 'فصول يوتيوب (${_project.chapters.length})',
                icon: Icons.bookmarks_outlined,
                color: StudioColors.amber,
              ),
              if ((_project.playbackSpeed - 1.0).abs() > 0.02)
                StudioPillBadge(
                  label: 'سرعة ${_project.playbackSpeed}x',
                  icon: Icons.speed_rounded,
                  color: StudioColors.primary,
                ),
              if (_project.aspectRatio != 'original')
                StudioPillBadge(
                  label: 'أبعاد ${_project.aspectRatio} (${_project.cropMode == "crop" ? "قص" : "احتواء"})',
                  icon: Icons.aspect_ratio_rounded,
                  color: StudioColors.sky,
                ),
              if (_project.blurRegions.isNotEmpty)
                StudioPillBadge(
                  label: 'تمويه (${_project.blurRegions.length})',
                  icon: Icons.blur_on_rounded,
                  color: StudioColors.sky,
                ),
              if (_project.music.enabled && _project.music.audioUri != null)
                const StudioPillBadge(
                  label: 'خلفية صوتية + Ducking',
                  icon: Icons.music_note_rounded,
                  color: StudioColors.amber,
                ),
              if (_project.dipToBlackMs > 0)
                StudioPillBadge(
                  label: 'انتقال ${_project.dipToBlackMs / 1000} ث',
                  icon: Icons.gradient_rounded,
                  color: StudioColors.amber,
                ),
              if (_project.subtitles.enabled && _project.subtitles.cues.isNotEmpty)
                StudioPillBadge(
                  label: 'ترجمة (${_project.subtitles.cues.length} سطر)',
                  icon: Icons.subtitles_outlined,
                  color: StudioColors.emerald,
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: StudioColors.bgElevated,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: StudioColors.border),
          ),
          child: const Row(
            children: [
              Icon(Icons.shield_outlined, color: StudioColors.primary, size: 18),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'سيتم التصدير في خدمة خلفية بمسرّع العتاد (H.264 / AAC) وحفظ الفيديو تلقائياً في المعرض داخل مجلد Movies/HessaCut حتى لو أغلقت الشاشة.',
                  style: TextStyle(color: StudioColors.textSecondary, fontSize: 11.5, height: 1.4),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        SizedBox(
          height: 54,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StudioColors.primary,
              foregroundColor: StudioColors.bg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            ),
            onPressed: () {
              widget.store.startExport(_project);
            },
            icon: const Icon(Icons.rocket_launch_rounded),
            label: const Text(
              'ابدأ المونتاج والتصدير الآن',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProgress(ExportJobState job) {
    final etaText = job.etaSeconds > 0
        ? 'الوقت المتبقي التقريبي: ${SilenceEngine.formatArabicDuration(job.etaSeconds * 1000)}'
        : 'جاري حساب الوقت المتبقي...';
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 170,
            height: 170,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: job.progress.clamp(0.02, 1.0),
                  strokeWidth: 11,
                  backgroundColor: StudioColors.cardSoft,
                  valueColor: const AlwaysStoppedAnimation(StudioColors.primary),
                  strokeCap: StrokeCap.round,
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${job.percent}%',
                        style: const TextStyle(
                          color: StudioColors.textPrimary,
                          fontSize: 38,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const Text(
                        'قيد المعالجة',
                        style: TextStyle(
                          color: StudioColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Text(
            job.stage.isEmpty ? 'جاري مونتاج الحصة...' : job.stage,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: StudioColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            etaText,
            style: const TextStyle(color: StudioColors.amber, fontSize: 13),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: StudioColors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StudioColors.border),
            ),
            child: const Row(
              children: [
                Icon(Icons.bedtime_outlined, color: StudioColors.sky, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'يمكنك قفل الشاشة أو التبديل لتطبيق آخر — يتابع المحرك التصدير في الخلفية ويظهر التقدم في شريط الإشعارات.',
                    style: TextStyle(color: StudioColors.textSecondary, fontSize: 12, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: StudioColors.rose,
              side: const BorderSide(color: StudioColors.rose),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => widget.store.cancelExport(),
            icon: const Icon(Icons.close_rounded),
            label: const Text('إلغاء التصدير'),
          ),
        ],
      ),
    );
  }

  Widget _buildCompleted(ExportedRecord record) {
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 16),
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: StudioColors.emerald.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(color: StudioColors.emerald, width: 2),
            ),
            child: const Icon(Icons.check_rounded,
                color: StudioColors.emerald, size: 46),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'تم مونتاج الحصة وحفظها بنجاح!',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: StudioColors.textPrimary,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'تم الحفظ داخل ${record.folder}/${record.displayName}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: StudioColors.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: StudioColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: StudioColors.border),
          ),
          child: Row(
            children: [
              _MiniSummary(
                label: 'المدة النهائية',
                value: SilenceEngine.formatArabicDuration(record.durationMs),
                color: StudioColors.primary,
              ),
              _MiniSummary(
                label: 'الوقت المُوفَّر',
                value: record.savedMs > 0
                    ? SilenceEngine.formatArabicDuration(record.savedMs)
                    : '—',
                color: StudioColors.emerald,
              ),
              _MiniSummary(
                label: 'الحجم',
                value: SilenceEngine.formatFileSize(record.sizeBytes),
                color: StudioColors.amber,
              ),
              _MiniSummary(
                label: 'زمن التصدير',
                value: '${record.elapsedSeconds} ث',
                color: StudioColors.sky,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StudioColors.primary,
              foregroundColor: StudioColors.bg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => NativeBridge.openVideo(record.uri),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('تشغيل الحصة الآن',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: StudioColors.textPrimary,
                  side: const BorderSide(color: StudioColors.borderStrong),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => NativeBridge.shareVideo(record.uri, record.title),
                icon: const Icon(Icons.share_rounded, size: 18),
                label: const Text('مشاركة'),
              ),
            ),
            if (record.chaptersText != null && record.chaptersText!.isNotEmpty) ...[
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: StudioColors.amber,
                    side: BorderSide(color: StudioColors.amber.withValues(alpha: 0.6)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: record.chaptersText!));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('تم نسخ فصول اليوتيوب إلى الحافظة')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('نسخ الفصول'),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () {
            widget.store.resetExportState();
            Navigator.of(context).pop();
          },
          child: const Text('العودة للاستوديو'),
        ),
      ],
    );
  }
}

class _MiniSummary extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniSummary({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(color: StudioColors.textMuted, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(13),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: selected
                ? StudioColors.primary.withValues(alpha: 0.16)
                : StudioColors.card,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? StudioColors.primary : StudioColors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            children: [
              Text(
                title,
                style: TextStyle(
                  color: selected ? StudioColors.primary : StudioColors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(color: StudioColors.textMuted, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
