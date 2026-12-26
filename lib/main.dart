import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'screens/home_screen.dart';
import 'services/studio_store.dart';
import 'theme/studio_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: StudioColors.bg,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: StudioColors.bgElevated,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const HessaCutApp());
}

class HessaCutApp extends StatefulWidget {
  const HessaCutApp({super.key});

  @override
  State<HessaCutApp> createState() => _HessaCutAppState();
}

class _HessaCutAppState extends State<HessaCutApp> {
  final StudioStore _store = StudioStore();

  @override
  void initState() {
    super.initState();
    _store.init();
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مونتاج الحصة',
      debugShowCheckedModeBanner: false,
      theme: buildStudioTheme(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: HomeScreen(store: _store),
    );
  }
}
