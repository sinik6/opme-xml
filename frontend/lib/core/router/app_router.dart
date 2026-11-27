import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/classificacao/presentation/screens/classificacao_fila_screen.dart';
import '../../features/configuracoes/presentation/screens/configuracoes_screen.dart';
import '../../features/contas/presentation/screens/conta_detalhe_screen.dart';
import '../../features/contas/presentation/screens/contas_lista_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/glosas/presentation/screens/glosa_detalhe_screen.dart';
import '../../features/glosas/presentation/screens/glosas_lista_screen.dart';
import '../../features/importacao/presentation/screens/importacao_detalhe_screen.dart';
import '../../features/importacao/presentation/screens/importacoes_lista_screen.dart';
import '../../features/importacao/presentation/screens/importar_screen.dart';
import '../../features/importacao/presentation/screens/mapeamentos_screen.dart';
import '../../features/itens_busca/presentation/screens/itens_busca_screen.dart';
import '../../features/pagamentos/presentation/screens/recebimentos_screen.dart';
import '../../features/relatorios/presentation/screens/relatorios_historico_screen.dart';
import '../../features/relatorios/presentation/screens/relatorios_screen.dart';
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/app_shell.dart';
import '../auth/auth_provider.dart';

final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'opmeRootNav');
final GlobalKey<NavigatorState> shellNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'opmeShellNav');

/// Roteador declarativo do Sistema OPME com `ShellRoute`, guard RBAC/JWT e transições suaves.
final routerProvider = Provider<GoRouter>((ref) {
  final refreshListenable = ref.watch(authRefreshListenableProvider);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/dashboard',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final authState = ref.read(authProvider);
      final isAuthenticated = authState.isAuthenticated;
      final location = state.matchedLocation;
      final isLoginRoute = location == '/login';

      if (location == '/') {
        return isAuthenticated ? '/dashboard' : '/login';
      }

      if (!isAuthenticated && !isLoginRoute) {
        return '/login';
      }

      if (isAuthenticated && isLoginRoute) {
        return '/dashboard';
      }

      // Guard RBAC adicional: perfil somente leitura (`consulta`) não acessa tela de upload.
      if (isAuthenticated &&
          authState.user != null &&
          !authState.podeImportar &&
          location == '/importar') {
        return '/importacoes';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => buildSmoothTransitionPage(
          state: state,
          child: const LoginScreen(),
        ),
      ),
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        builder: (context, state, child) => AppShell(
          currentLocation: state.uri.path,
          child: child,
        ),
        routes: [
          GoRoute(
            path: '/dashboard',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const DashboardScreen(),
            ),
          ),
          GoRoute(
            path: '/importar',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const ImportarScreen(),
            ),
          ),
          GoRoute(
            path: '/importacoes',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const ImportacoesListaScreen(),
            ),
          ),
          GoRoute(
            path: '/importacoes/:id',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: ImportacaoDetalheScreen(
                importacaoId: state.pathParameters['id']!,
              ),
            ),
          ),
          GoRoute(
            path: '/mapeamentos',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const MapeamentosScreen(),
            ),
          ),
          GoRoute(
            path: '/contas',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const ContasListaScreen(),
            ),
          ),
          GoRoute(
            path: '/contas/:id',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: ContaDetalheScreen(
                contaId: state.pathParameters['id']!,
              ),
            ),
          ),
          GoRoute(
            path: '/busca',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const ItensBuscaScreen(),
            ),
          ),
          GoRoute(
            path: '/glosas',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const GlosasListaScreen(),
            ),
          ),
          GoRoute(
            path: '/glosas/:id',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: GlosaDetalheScreen(
                glosaId: state.pathParameters['id']!,
              ),
            ),
          ),
          GoRoute(
            path: '/classificacao',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const ClassificacaoFilaScreen(),
            ),
          ),
          GoRoute(
            path: '/recebimentos',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const RecebimentosScreen(),
            ),
          ),
          GoRoute(
            path: '/relatorios',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const RelatoriosScreen(),
            ),
          ),
          GoRoute(
            path: '/relatorios/historico',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const RelatoriosHistoricoScreen(),
            ),
          ),
          GoRoute(
            path: '/configuracoes',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: const ConfiguracoesScreen(),
            ),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) {
      final cs = Theme.of(context).colorScheme;
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.travel_explore_rounded, size: 64, color: cs.error),
                const SizedBox(height: 16),
                Text(
                  'Página não encontrada',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  'O endereço "${state.uri.path}" não existe ou foi movido.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => context.go('/dashboard'),
                  icon: const Icon(Icons.space_dashboard_rounded, size: 18),
                  label: const Text('Voltar ao Dashboard'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  ref.onDispose(router.dispose);
  return router;
});
