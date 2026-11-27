import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/features/auth/presentation/screens/login_screen.dart';
import 'package:opme_frontend/main.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Design System & Temas Light/Dark (SPEC 3.3 / AC-07)', () {
    test('lightTheme e darkTheme expõem ThemeExtension<AppColorExtension>', () {
      final lightExt = lightTheme.extension<AppColorExtension>();
      final darkExt = darkTheme.extension<AppColorExtension>();

      expect(lightExt, isNotNull);
      expect(darkExt, isNotNull);
      expect(lightExt!.success, isA<Color>());
      expect(lightExt.warning, isA<Color>());
      expect(lightExt.info, isA<Color>());
    });
  });

  group('LoginScreen & OpmeApp Boot dentro de ProviderScope (AC-07)', () {
    testWidgets('renderiza LoginScreen dentro de ProviderScope e valida formulário vazio', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: lightTheme,
            darkTheme: darkTheme,
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(TextFormField), findsAtLeastNWidgets(2));
      expect(find.text('Entrar'), findsOneWidget);

      await tester.tap(find.text('Entrar'));
      await tester.pump();

      expect(find.textContaining('e-mail'), findsWidgets);
    });

    testWidgets('OpmeApp redireciona sessão não autenticada para LoginScreen', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(const ProviderScope(child: OpmeApp()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  group('PaginatedTable - Dois ScrollControllers independentes (EC-05)', () {
    testWidgets('renderiza tabela desktop sem conflito de ScrollController', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final rows = [
        {'conta': '3754204', 'valor': 'R\$ 136.000,00'},
        {'conta': '3754205', 'valor': 'R\$ 81,48'},
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: lightTheme,
            home: Scaffold(
              body: PaginatedTable<Map<String, String>>(
                columns: const [
                  DataColumn(label: Text('Conta')),
                  DataColumn(label: Text('Valor')),
                ],
                data: rows,
                rowBuilder: (item, _) => DataRow(
                  cells: [
                    DataCell(Text(item['conta']!)),
                    DataCell(Text(item['valor']!)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('3754204'), findsOneWidget);
      expect(find.text('R\$ 136.000,00'), findsOneWidget);
    });
  });
}
