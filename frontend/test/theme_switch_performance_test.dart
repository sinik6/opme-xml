import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/main.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppTheme.buildTheme — memoização (freeze na troca de tema)', () {
    test('retorna a MESMA instância para o mesmo (brightness, compact)', () {
      expect(
        identical(
          AppTheme.buildTheme(brightness: Brightness.light),
          AppTheme.buildTheme(brightness: Brightness.light),
        ),
        isTrue,
        reason: 'light normal deve ser memoizado',
      );
      expect(
        identical(
          AppTheme.buildTheme(brightness: Brightness.dark),
          AppTheme.buildTheme(brightness: Brightness.dark),
        ),
        isTrue,
        reason: 'dark normal deve ser memoizado',
      );
      expect(
        identical(
          AppTheme.buildTheme(brightness: Brightness.light, compact: true),
          AppTheme.buildTheme(brightness: Brightness.light, compact: true),
        ),
        isTrue,
        reason: 'light compact deve ser memoizado',
      );
      expect(
        identical(
          AppTheme.buildTheme(brightness: Brightness.dark, compact: true),
          AppTheme.buildTheme(brightness: Brightness.dark, compact: true),
        ),
        isTrue,
        reason: 'dark compact deve ser memoizado',
      );
    });

    test('combinações diferentes produzem temas distintos e corretos', () {
      final light = AppTheme.buildTheme(brightness: Brightness.light);
      final dark = AppTheme.buildTheme(brightness: Brightness.dark);
      final lightCompact =
          AppTheme.buildTheme(brightness: Brightness.light, compact: true);
      final darkCompact =
          AppTheme.buildTheme(brightness: Brightness.dark, compact: true);

      expect(identical(light, dark), isFalse);
      expect(identical(light, lightCompact), isFalse);
      expect(identical(dark, darkCompact), isFalse);
      expect(identical(lightCompact, darkCompact), isFalse);

      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(lightCompact.brightness, Brightness.light);
      expect(darkCompact.brightness, Brightness.dark);

      // Compact continua mais denso que o normal (comportamento preservado).
      expect(lightCompact.visualDensity, isNot(VisualDensity.standard));
      expect(darkCompact.visualDensity, isNot(VisualDensity.standard));
      expect(light.visualDensity, VisualDensity.standard);
      expect(dark.visualDensity, VisualDensity.standard);

      // Os estáticos continuam consistentes com a fábrica.
      expect(identical(AppTheme.lightTheme, light), isTrue);
      expect(identical(AppTheme.darkTheme, dark), isTrue);
      expect(identical(lightTheme, light), isTrue);
      expect(identical(darkTheme, dark), isTrue);
    });
  });

  group('OpmeApp — troca de tema sem animação de árvore', () {
    testWidgets('themeAnimationDuration é zero e o toggle não lança exceção', (
      tester,
    ) async {
      await tester.pumpWidget(const ProviderScope(child: OpmeApp()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(materialApp.themeAnimationDuration, Duration.zero);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );

      // Toggle light -> dark.
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);

      // Toggle dark -> light.
      await container
          .read(themeModeProvider.notifier)
          .setThemeMode(ThemeMode.light);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);

      final toggled = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(toggled.themeAnimationDuration, Duration.zero);
    });
  });
}
