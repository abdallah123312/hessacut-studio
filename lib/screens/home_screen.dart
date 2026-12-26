import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/studio_models.dart';
import '../services/native_bridge.dart';
import '../services/silence_engine.dart';
import '../services/studio_store.dart';
import '../theme/studio_theme.dart';
import '../widgets/studio_components.dart';
import 'editor_screen.dart';

class HomeScreen extends StatefulWidget {
  final StudioStore store;
  const HomeScreen({super.key, required this.store});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.store.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _startNewLecture(LectureType type, {BrandKit? kit}) async {
    try {
      final project = await widget.store.importNewLecture(initialType: type, kit: kit);
      if (project == null || !mounted) return;
      _openEditor(project);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر استيراد الفيديو: $e')),
      );
    }
  }

  void _openEditor(LectureProject project) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditorScreen(store: widget.store, project: project),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(
          index: _tab,
          children: [
            _buildDashboardTab(),
            _buildBrandKitsTab(),
            _buildExportsTab(),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: StudioColors.bgElevated,
          border: Border(top: BorderSide(color: StudioColors.border)),
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          backgroundColor: Colors.transparent,
          indicatorColor: StudioColors.primary.withValues(alpha: 0.16),
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded, color: StudioColors.primary),
              label: 'الاستوديو',
            ),
            NavigationDestination(
              icon: Icon(Icons.style_outlined),
              selectedIcon: Icon(Icons.style_rounded, color: StudioColors.primary),
              label: 'القوالب',
            ),
            NavigationDestination(
              icon: Icon(Icons.video_library_outlined),
              selectedIcon: Icon(Icons.video_library_rounded, color: StudioColors.primary),
              label: 'المخرجات',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDashboardTab() {
    final projects = widget.store.projects;
    final minsSaved = widget.store.totalMinutesSaved;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        // Top Brand Header
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [StudioColors.primary, Color(0xFF0E7490)],
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                ),
                borderRadius: BorderRadius.circular(13),
              ),
              child: const Icon(Icons.auto_fix_high_rounded,
                  color: StudioColors.bg, size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'مونتاج الحصة',
                    style: TextStyle(
                      color: StudioColors.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    'HessaCut Studio • مونتاج الحصص الطويلة بضغطة واحدة',
                    style: TextStyle(
                      color: StudioColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.store.exportState.isRunning)
              StudioPillBadge(
                label: 'تصدير ${widget.store.exportState.percent}%',
                color: StudioColors.amber,
                icon: Icons.sync_rounded,
              ),
          ],
        ),
        const SizedBox(height: 18),

        // Hero Create Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0C2A31), Color(0xFF131D30), Color(0xFF191C2B)],
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: StudioColors.primary.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StudioPillBadge(
                label: 'محرك Media3 عتادي للحصص حتى ساعتين+',
                color: StudioColors.primary,
                icon: Icons.bolt_rounded,
              ),
              const SizedBox(height: 12),
              const Text(
                'استورد حصتك وسيب الباقي علينا',
                style: TextStyle(
                  color: StudioColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'قص الصمت، عزل الضوضاء وتحسين الصوت، تظبيط الألوان وحدّة السبورة، تركيب إنترو وأوترو وشعار وفصول يوتيوب تلقائياً.',
                style: TextStyle(
                  color: StudioColors.textSecondary,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: StudioColors.primary,
                    foregroundColor: StudioColors.bg,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: () => _startNewLecture(LectureType.cameraWhiteboard),
                  icon: const Icon(Icons.video_call_rounded),
                  label: const Text(
                    'استيراد حصة جديدة',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _QuickModeButton(
                      icon: Icons.desktop_windows_rounded,
                      label: 'تسجيل شاشة',
                      color: StudioColors.sky,
                      onTap: () => _startNewLecture(LectureType.screenRecording),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _QuickModeButton(
                      icon: Icons.videocam_rounded,
                      label: 'كاميرا وسبورة',
                      color: StudioColors.amber,
                      onTap: () => _startNewLecture(LectureType.cameraWhiteboard),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Live Stats Row
        Row(
          children: [
            StatMetricCard(
              value: '${projects.length}',
              label: 'مشاريع الحصص',
              icon: Icons.folder_open_rounded,
              color: StudioColors.sky,
            ),
            const SizedBox(width: 10),
            StatMetricCard(
              value: '$minsSaved د',
              label: 'وقت صمت مُوفَّر',
              icon: Icons.timer_outlined,
              color: StudioColors.emerald,
            ),
            const SizedBox(width: 10),
            StatMetricCard(
              value: '${widget.store.exports.length}',
              label: 'حصص مُصدَّرة',
              icon: Icons.check_circle_outline_rounded,
              color: StudioColors.amber,
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Projects Section
        StudioSectionHeader(
          title: 'مشاريعك الأخيرة',
          subtitle: projects.isEmpty
              ? 'ابدأ باستيراد أول فيديو حصة (ساعة أو ساعتين)'
              : 'اضغط على أي حصة لاستكمال المونتاج فوراً',
        ),
        const SizedBox(height: 12),

        if (projects.isEmpty)
          _EmptyStateCard(
            icon: Icons.movie_filter_outlined,
            title: 'لسه مفيش حصص مضافة',
            subtitle:
                'اضغط "استيراد حصة جديدة" واختار الفيديو من الموبايل، والتطبيق هيحفظ شغلك تلقائياً عشان تكمل في أي وقت.',
          )
        else
          ...projects.map((p) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _ProjectCard(
                  project: p,
                  onTap: () => _openEditor(p),
                  onDelete: () => _confirmDeleteProject(p),
                ),
              )),
      ],
    );
  }

  Widget _buildBrandKitsTab() {
    final kits = widget.store.brandKits;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        StudioSectionHeader(
          title: 'قوالب الهوية الثابتة',
          subtitle: 'جهّز اسمك ومادتك وألوانك ولوجو مرة واحدة وطبّقهم على كل حصة في ثانية',
          trailing: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StudioColors.primary,
              foregroundColor: StudioColors.bg,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
            ),
            onPressed: () => _showKitDialog(),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('قالب جديد', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ),
        const SizedBox(height: 16),
        ...kits.map((kit) {
          final accent = StudioColors.hexToColor(kit.branding.accentColorHex);
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: StudioColors.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: StudioColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 40,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            kit.name,
                            style: const TextStyle(
                              color: StudioColors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${kit.branding.teacherName} • ${kit.branding.subjectName}',
                            style: const TextStyle(
                                color: StudioColors.textSecondary, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      color: StudioColors.textSecondary,
                      onPressed: () => _showKitDialog(existing: kit),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, size: 19),
                      color: StudioColors.rose,
                      onPressed: () => widget.store.deleteBrandKit(kit.id),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StudioPillBadge(
                      label: kit.defaultType.label,
                      color: accent,
                    ),
                    StudioPillBadge(
                      label: 'ألوان: ${ColorSettings.presetLabels[kit.color.presetId] ?? "مخصص"}',
                      color: StudioColors.sky,
                    ),
                    StudioPillBadge(
                      label: 'صوت: ${AudioSettings.presetLabels[kit.audio.presetId] ?? "مخصص"}',
                      color: StudioColors.emerald,
                    ),
                    StudioPillBadge(
                      label: 'صمت ${kit.defaultSilenceDb.toInt()} dB',
                      color: StudioColors.amber,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accent,
                      side: BorderSide(color: accent.withValues(alpha: 0.6)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11)),
                    ),
                    onPressed: () => _startNewLecture(kit.defaultType, kit: kit),
                    icon: const Icon(Icons.rocket_launch_rounded, size: 16),
                    label: const Text('استيراد حصة جديدة بهذا القالب'),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildExportsTab() {
    final items = widget.store.exports;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        StudioSectionHeader(
          title: 'مكتبة الحصص المُصدَّرة',
          subtitle: 'محفوظة في المعرض داخل Movies/HessaCut • جاهزة للرفع والمشاركة',
          trailing: StudioPillBadge(
            label: SilenceEngine.formatFileSize(widget.store.totalExportBytes),
            color: StudioColors.primary,
          ),
        ),
        const SizedBox(height: 16),
        if (items.isEmpty)
          const _EmptyStateCard(
            icon: Icons.video_library_outlined,
            title: 'مفيش مخرجات لسه',
            subtitle: 'أول ما تخلص تصدير حصة هتظهر هنا مع زرار التشغيل والمشاركة ونسخ فصول يوتيوب.',
          )
        else
          ...items.map((rec) => Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: StudioColors.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: StudioColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: StudioColors.emerald.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.play_circle_filled_rounded,
                              color: StudioColors.emerald, size: 24),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rec.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: StudioColors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${SilenceEngine.formatArabicDuration(rec.durationMs)} • ${SilenceEngine.formatFileSize(rec.sizeBytes)}${rec.savedMs > 0 ? " • وفّرنا ${SilenceEngine.formatArabicDuration(rec.savedMs)}" : ""}',
                                style: const TextStyle(
                                    color: StudioColors.textSecondary, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: StudioColors.primary,
                              foregroundColor: StudioColors.bg,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                            ),
                            onPressed: () => NativeBridge.openVideo(rec.uri),
                            icon: const Icon(Icons.play_arrow_rounded, size: 18),
                            label: const Text('تشغيل', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          onPressed: () => NativeBridge.shareVideo(rec.uri, rec.title),
                          icon: const Icon(Icons.share_rounded, size: 18),
                          color: StudioColors.textPrimary,
                        ),
                        if (rec.chaptersText != null && rec.chaptersText!.isNotEmpty)
                          IconButton.outlined(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: rec.chaptersText!));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('تم نسخ فصول يوتيوب')),
                              );
                            },
                            icon: const Icon(Icons.bookmarks_outlined, size: 18),
                            color: StudioColors.amber,
                          ),
                        IconButton.outlined(
                          onPressed: () => widget.store.deleteExportRecord(rec),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          color: StudioColors.rose,
                        ),
                      ],
                    ),
                  ],
                ),
              )),
      ],
    );
  }

  Future<void> _confirmDeleteProject(LectureProject p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.card,
        title: const Text('حذف المشروع؟'),
        content: Text('هل تريد حذف «${p.title}» من قائمة المشاريع؟ الفيديو الأصلي لن يُحذف.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: StudioColors.rose),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.store.deleteProject(p.id);
    }
  }

  Future<void> _showKitDialog({BrandKit? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final teacherCtrl = TextEditingController(text: existing?.branding.teacherName ?? '');
    final subjectCtrl = TextEditingController(text: existing?.branding.subjectName ?? '');
    var type = existing?.defaultType ?? LectureType.cameraWhiteboard;
    var accentHex = existing?.branding.accentColorHex ?? '#14B8A6';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          backgroundColor: StudioColors.card,
          title: Text(existing == null ? 'إنشاء قالب مدرس' : 'تعديل القالب'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم القالب'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: teacherCtrl,
                  decoration: const InputDecoration(labelText: 'اسم المدرس'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'اسم المادة'),
                ),
                const SizedBox(height: 12),
                const Text('نوع الحصة الافتراضي',
                    style: TextStyle(color: StudioColors.textSecondary, fontSize: 12)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: LectureType.values
                      .map((t) => PresetChipButton(
                            label: t.label,
                            selected: type == t,
                            onTap: () => setS(() => type = t),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 12),
                const Text('لون الهوية',
                    style: TextStyle(color: StudioColors.textSecondary, fontSize: 12)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: StudioColors.accentPalette.map((c) {
                    final hex = StudioColors.colorToHex(c);
                    final sel = hex == accentHex;
                    return GestureDetector(
                      onTap: () => setS(() => accentHex = hex),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: c,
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
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final kit = BrandKit(
        id: existing?.id ?? 'kit_${DateTime.now().millisecondsSinceEpoch}',
        name: nameCtrl.text.trim().isEmpty ? 'قالب جديد' : nameCtrl.text.trim(),
        defaultType: type,
        color: type == LectureType.screenRecording
            ? ColorSettings.presets['screen']!
            : ColorSettings.presets['whiteboard']!,
        audio: existing?.audio ?? AudioSettings.presets['podcast']!,
        branding: (existing?.branding ?? const BrandingSettings()).copyWith(
          teacherName: teacherCtrl.text.trim(),
          subjectName: subjectCtrl.text.trim(),
          accentColorHex: accentHex,
        ),
        defaultSilenceDb: existing?.defaultSilenceDb ?? -34,
        defaultMinSilenceMs: existing?.defaultMinSilenceMs ?? 900,
      );
      await widget.store.saveBrandKit(kit);
    }
  }
}

class _QuickModeButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickModeButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  final LectureProject project;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ProjectCard({
    required this.project,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final savedMs = SilenceEngine.totalRemovedMs(project);
    final thumbFile =
        project.thumbnailPath != null ? File(project.thumbnailPath!) : null;
    final hasThumb = thumbFile != null && thumbFile.existsSync();

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: StudioColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: StudioColors.border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Container(
                width: 96,
                height: 64,
                color: StudioColors.bgElevated,
                child: hasThumb
                    ? Image.file(thumbFile, fit: BoxFit.cover)
                    : const Icon(Icons.play_circle_outline_rounded,
                        color: StudioColors.textMuted, size: 28),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    project.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: StudioColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${SilenceEngine.formatArabicDuration(project.durationMs)} • ${project.width}×${project.height} • ${SilenceEngine.formatFileSize(project.sizeBytes)}',
                    style: const TextStyle(
                        color: StudioColors.textSecondary, fontSize: 11),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      StudioPillBadge(
                        label: project.lectureType.label,
                        color: project.lectureType == LectureType.screenRecording
                            ? StudioColors.sky
                            : StudioColors.amber,
                      ),
                      if (savedMs > 0)
                        StudioPillBadge(
                          label: 'توفير ${SilenceEngine.formatArabicDuration(savedMs)}',
                          color: StudioColors.emerald,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded, size: 19),
              color: StudioColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyStateCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
      decoration: BoxDecoration(
        color: StudioColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: StudioColors.border),
      ),
      child: Column(
        children: [
          Icon(icon, color: StudioColors.textMuted, size: 38),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              color: StudioColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: StudioColors.textSecondary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
