import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/features/auth/presentation/screens/login_screen.dart';
import 'package:opme_frontend/shared/widgets/avatar_perfil.dart';
import 'package:opme_frontend/shared/widgets/open_peeps_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Avatar Open Peeps SVG & LoginScreen simplificada', () {
    test('AvatarConfig.fromSeed é determinístico e gera SVG válido', () {
      final a = AvatarConfig.fromSeed('auditor@opme.local');
      final b = AvatarConfig.fromSeed('auditor@opme.local');
      expect(a, equals(b));

      final svg = a.toSvgString(size: 128);
      expect(svg, startsWith('<svg '));
      expect(svg, contains('viewBox="0 0 128 128"'));
      expect(svg, endsWith('</svg>'));
    });

    testWidgets('AvatarPerfil renderiza via CustomPaint sem CircleAvatar', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(child: AvatarPerfil(radius: 20)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AvatarPerfil), findsOneWidget);
      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets(
        'LoginScreen exibe apenas login/senha sem painel esquerdo, Kora ou WCAG',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sistema OPME'), findsOneWidget);
      expect(find.text('Entrar'), findsOneWidget);
      expect(find.textContaining('Kora'), findsNothing);
      expect(find.textContaining('WCAG'), findsNothing);
      expect(find.textContaining('GOVERNANÇA FINANCEIRA'), findsNothing);
    });
  });
}
