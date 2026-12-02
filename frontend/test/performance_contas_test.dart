import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Constrói um `PaginatedTable` com `count` linhas sintéticas (modo desktop).
Widget _buildTable({
  required List<Map<String, String>> rows,
  VoidCallback? onLoadMore,
  bool hasMore = false,
}) {
  return ProviderScope(
    child: MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: PaginatedTable<Map<String, String>>(
          hasMore: hasMore,
          onLoadMore: onLoadMore,
          columns: const [
            DataColumn(label: Text('Conta')),
            DataColumn(label: Text('Valor')),
          ],
          data: rows,
          rowBuilder: (item, _) => DataRow(
            key: ValueKey(item['conta']),
            cells: [
              DataCell(Text(item['conta']!)),
              DataCell(Text(item['valor']!)),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('Performance — lista de Contas Médicas (freeze na tabela)', () {
    testWidgets(
      'PaginatedTable desktop não usa PaginatedRowEntrance (sem controller por célula)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final rows = List.generate(
          60,
          (i) => {'conta': '$i', 'valor': '$i.00'},
        );

        await tester.pumpWidget(_buildTable(rows: rows));
        await tester.pumpAndSettle();

        // Freeze: PaginatedRowEntrance cria AnimationController + Timer por CÉLULA
        // no DataTable (60 linhas × N colunas = centenas de controllers).
        // Não deve existir nenhum dentro do DataTable no modo desktop.
        expect(
          find.descendant(
            of: find.byType(DataTable),
            matching: find.byType(PaginatedRowEntrance),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PaginatedTable com 120 linhas não trava (sem frame drop/timeout)',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final rows = List.generate(
          120,
          (i) => {'conta': 'conta-$i', 'valor': '$i.00'},
        );

        final stopwatch = Stopwatch()..start();
        await tester.pumpWidget(_buildTable(rows: rows));
        await tester.pumpAndSettle();
        stopwatch.stop();

        // A construção da árvore de 120 linhas deve ser barata (sem centenas
        // de AnimationController/Timer). Limite folgado para evitar flakiness.
        expect(
          stopwatch.elapsedMilliseconds,
          lessThan(3000),
          reason:
              'Renderizar 120 linhas levou ${stopwatch.elapsedMilliseconds}ms — '
              'possível freeze por controllers por célula.',
        );
        expect(tester.takeException(), isNull);
        // Todas as 120 linhas foram construídas e nenhum controller por célula
        // foi instanciado no caminho desktop.
        expect(find.text('conta-0'), findsOneWidget);
        expect(find.text('conta-119'), findsOneWidget);

        // Sem timers pendentes após a animação: o TestWidgetsFlutterBinding
        // falha automaticamente se sobrarem timers periódicos/schedulados.
      },
    );
  });
}
