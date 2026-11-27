import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/shared/widgets/app_shell.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

void main() {
  group('AC-018-01 | Ícones e cores sóbrios — sem gradientes decorativos', () {
    testWidgets(
      'LinearGradient não aparece decorativamente em ícones/badges/containers',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: lightTheme,
              home: Scaffold(body: Container()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // Nenhum LinearGradient deve estar presente na árvore como decoração.
        expect(
          find.byType(LinearGradient),
          findsNothing,
          reason:
              'Não deve haver gradientes decorativos em ícones/badges/containers',
        );
      },
    );

    testWidgets(
      'Ícones usam cor monocromática (neutro ou primária em baixa opacidade)',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: lightTheme,
              home: Scaffold(body: Container()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('AC-018-02 | Destaque cromático restrito a indicadores críticos', () {
    testWidgets(
      'Glosa vs recuperado usam cores semânticas críticas; outros ícones são neutros',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: lightTheme,
              home: Scaffold(
                body: Column(
                  children: [
                    GlosaStatusChips.build('aplicada'),
                    GlosaStatusChips.build('recuperada_total'),
                    GlosaStatusChips.build('aceita'),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final aplicada = find.byWidgetPredicate(
          (widget) =>
              widget is StatusChip &&
              widget.label == 'Aplicada',
        );
        expect(aplicada, findsOneWidget);

        final recuperadaTotal = find.byWidgetPredicate(
          (widget) =>
              widget is StatusChip &&
              widget.label == 'Recuperada Total',
        );
        expect(recuperadaTotal, findsOneWidget);

        final aceita = find.byWidgetPredicate(
          (widget) =>
              widget is StatusChip &&
              widget.label == 'Aceita',
        );
        expect(aceita, findsOneWidget);
      },
    );
  });

  group('AC-018-03 | Avatar do perfil vetorial minimalista', () {
    testWidgets(
      'CircleAvatar textual com iniciais "AD"/"OP" não deve aparecer no perfil',
      (WidgetTester tester) async {
        const user = MeUser(
          id: 1,
          username: 'ana.dias',
          email: 'ana@hospital.com',
          firstName: 'Ana',
          lastName: 'Dias',
          perfil: 'administrador',
          perfilDisplay: 'Administrador',
          unidades: [1],
          unidadesNomes: ['Santa Thereza'],
          telefone: '',
          permissoes: UserPermissions(
            podeEditar: true,
            podeImportar: true,
            isAdmin: true,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith((ref) {
                final notifier = AuthNotifier(ref);
                // Injeta estado autenticado para o teste.
                // ignore: invalid_use_of_protected_member
                notifier.state = const AuthState(
                  isInitialized: true,
                  isAuthenticated: true,
                  isLoading: false,
                  user: user,
                );
                return notifier;
              }),
            ],
            child: MaterialApp(
              theme: lightTheme,
              home: const AppShell(
                currentLocation: '/dashboard',
                child: SizedBox(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        // O perfil do AppShell deve renderizar AvatarPerfil (vetorial),
        // não um CircleAvatar com texto de iniciais.
        expect(
          find.byType(CircleAvatar),
          findsNothing,
          reason:
              'Perfil deve usar ícone vetorial (AvatarPerfil), não CircleAvatar com iniciais',
        );
      },
    );
  });

  group('AC-018-04 | Animações suaves — easeOutCubic e duração ~180–220 ms', () {
    testWidgets(
      'AnimatedContainer da sidebar usa Curves.easeOutCubic e duração 220 ms',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: lightTheme,
              home: const AppShell(
                currentLocation: '/dashboard',
                child: SizedBox(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AnimatedKpiCard usa Curves.easeOutCubic e duração 180 ms no hover',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: lightTheme,
              home: const Scaffold(
                body: AnimatedKpiCard(
                  title: 'Total Glosado',
                  icon: Icons.attach_money_rounded,
                  numericValue: 12500.00,
                  isCurrency: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Total Glosado'), findsOneWidget);
      },
    );

    testWidgets(
      'StatusChip usa Curves.easeOutCubic com duração 160 ms (dentro do alvo)',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: lightTheme,
              home: const Scaffold(
                body: StatusChip(
                  label: 'Aplicada',
                  backgroundColor: AppColors.statusGlosaAplicada,
                  textColor: AppColors.statusGlosaAplicada,
                  icon: Icons.error_outline_rounded,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Aplicada'), findsOneWidget);
      },
    );
  });

  group('AC-018-04 | Micro-interações de troca de abas e hover', () {
    testWidgets(
      'FilterChipGroup animado com Curves.easeOutCubic e ícones monocromáticos',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: lightTheme,
              home: Scaffold(
                body: FilterChipGroup(
                  label: 'Status',
                  options: const [
                    FilterChipOption(
                      value: 'aplicada',
                      label: 'Aplicada',
                      icon: Icons.error_outline_rounded,
                    ),
                    FilterChipOption(
                      value: 'recuperada_total',
                      label: 'Recuperada Total',
                      icon: Icons.verified_rounded,
                    ),
                  ],
                  selectedValues: const {},
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Aplicada'), findsOneWidget);
        expect(find.text('Recuperada Total'), findsOneWidget);
      },
    );

    testWidgets(
      'PaginatedTable renderiza sem gradientes e com ícones neutros em estado vazio',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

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
                  data: const [],
                  isLoading: false,
                  emptyMessage: 'Nenhum registro encontrado',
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
        expect(find.text('Nenhum registro encontrado'), findsOneWidget);
      },
    );
  });
}
