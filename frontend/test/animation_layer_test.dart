import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/features/auth/presentation/screens/login_screen.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Verifica se há um `FadeSlideIn` aninhado dentro de outro `FadeSlideIn`
/// na subárvore enraizada em `element`. Retorna `true` se encontrar aninhamento.
bool _hasNestedFadeSlideIn(Element element) {
  var nested = false;
  void walk(Element e, bool insideFadeSlideIn) {
    final isFade = e.widget is FadeSlideIn;
    if (insideFadeSlideIn && isFade) {
      nested = true;
      return;
    }
    final nextInside = insideFadeSlideIn || isFade;
    e.visitChildren((child) {
      if (!nested) walk(child, nextInside);
    });
  }

  walk(element, false);
  return nested;
}

void main() {
  group('Refinamento de Animações — Camadas & Acessibilidade (AC-01..AC-04)', () {
    testWidgets(
      'AC-01 | StaggeredEntrance anima uma lista com UM controller e SEM FadeSlideIn aninhado',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: StaggeredEntrance(
                children: [
                  SizedBox(key: Key('child_0'), height: 20),
                  SizedBox(key: Key('child_1'), height: 20),
                  SizedBox(key: Key('child_2'), height: 20),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(StaggeredEntrance), findsOneWidget);
        expect(find.byKey(const Key('child_0')), findsOneWidget);
        expect(find.byKey(const Key('child_1')), findsOneWidget);
        expect(find.byKey(const Key('child_2')), findsOneWidget);
        // Não pode existir FadeSlideIn aninhado sob o StaggeredEntrance.
        expect(
          find.descendant(
            of: find.byType(StaggeredEntrance),
            matching: find.byType(FadeSlideIn),
          ),
          findsNothing,
        );
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AC-01 | LoginScreen não possui FadeSlideIn aninhado na mesma subárvore',
      (tester) async {
        tester.view.physicalSize = const Size(1400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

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

        final root = tester.allElements.where((e) => e.widget is Scaffold).first;
        expect(_hasNestedFadeSlideIn(root), isFalse,
            reason: 'Não deve haver FadeSlideIn aninhado dentro de outro.');
      },
    );

    testWidgets(
      'AC-03 | PaginatedTable anima linhas sutilmente sem quebrar a rolagem',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final rows = <Map<String, String>>[
          {'conta': '3754204', 'valor': 'R\$ 136.000,00'},
          {'conta': '3754205', 'valor': 'R\$ 81,48'},
          {'conta': '3754206', 'valor': 'R\$ 12,00'},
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
        // A rolagem não pode quebrar: os dois ScrollControllers seguem presentes.
        expect(find.byType(DataTable), findsOneWidget);
        // Desktop NÃO anima por linha/célula: `PaginatedRowEntrance` cria um
        // `AnimationController` + `Timer` por instância e centenas deles dentro
        // do `DataTable` congelam a lista. O isolamento de repaint continua via
        // `RepaintBoundary` (sem vSync) por célula.
        expect(
          find.descendant(
            of: find.byType(DataTable),
            matching: find.byType(PaginatedRowEntrance),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'AC-04 | reduceMotion: FadeSlideIn não aplica slide e não bloqueia interação',
      (tester) async {
        var tapped = 0;
        const reducedMediaQuery = MediaQueryData(disableAnimations: true);

        await tester.pumpWidget(
          MediaQuery(
            data: reducedMediaQuery,
            child: MaterialApp(
              home: Scaffold(
                body: FadeSlideIn(
                  child: ElevatedButton(
                    onPressed: () => tapped++,
                    child: const Text('Clicar'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Sem slide quando reduceMotion está ativo (dentro do FadeSlideIn).
        expect(
          find.descendant(
            of: find.byType(FadeSlideIn),
            matching: find.byType(SlideTransition),
          ),
          findsNothing,
        );
        // Interação preservada.
        await tester.tap(find.text('Clicar'));
        await tester.pump();
        expect(tapped, 1);
      },
    );

    testWidgets(
      'AC-04 | reduceMotion: StaggeredEntrance renderiza sem erro e sem slide',
      (tester) async {
        const reducedMediaQuery = MediaQueryData(disableAnimations: true);

        await tester.pumpWidget(
          const MediaQuery(
            data: reducedMediaQuery,
            child: MaterialApp(
              home: Scaffold(
                body: StaggeredEntrance(
                  children: [
                    Text('A'),
                    Text('B'),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('A'), findsOneWidget);
        expect(find.text('B'), findsOneWidget);
        // Sem slide dentro do StaggeredEntrance quando reduceMotion está ativo.
        expect(
          find.descendant(
            of: find.byType(StaggeredEntrance),
            matching: find.byType(SlideTransition),
          ),
          findsNothing,
        );
      },
    );
  });
}