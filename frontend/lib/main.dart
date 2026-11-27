import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/auth/auth_provider.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: OpmeApp()));
}

class OpmeApp extends ConsumerWidget {
  const OpmeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isCompact = ref.watch(compactModeProvider);

    final effectiveLightTheme = isCompact
        ? AppTheme.buildTheme(brightness: Brightness.light, compact: true)
        : lightTheme;
    final effectiveDarkTheme = isCompact
        ? AppTheme.buildTheme(brightness: Brightness.dark, compact: true)
        : darkTheme;

    return MaterialApp.router(
      title: 'Sistema OPME · Gestão de Contas e Glosas',
      debugShowCheckedModeBanner: false,
      theme: effectiveLightTheme,
      darkTheme: effectiveDarkTheme,
      themeMode: themeMode,
      themeAnimationDuration: const Duration(milliseconds: 220),
      themeAnimationCurve: Curves.easeOutCubic,
      routerConfig: router,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('pt', 'BR'),
        Locale('en', 'US'),
      ],
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final clampedScale = mq.textScaler.scale(1.0).clamp(0.85, 1.3);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(clampedScale),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
  }
}
