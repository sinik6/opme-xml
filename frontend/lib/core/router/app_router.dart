import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/classificacao/presentation/screens/classificacao_fila_screen.dart'
    deferred as classificacao_fila;
import '../../features/configuracoes/presentation/screens/configuracoes_screen.dart'
    deferred as configuracoes;
import '../../features/contas/presentation/screens/conta_detalhe_screen.dart'
    deferred as conta_detalhe;
import '../../features/contas/presentation/screens/contas_lista_screen.dart'
    deferred as contas_lista;
import '../../features/dashboard/presentation/screens/dashboard_screen.dart'
    deferred as dashboard;
import '../../features/glosas/presentation/screens/glosas_conferencia_screen.dart'
    deferred as glosas_conferencia;
import '../../features/importacao/presentation/screens/importacao_detalhe_screen.dart'
    deferred as importacao_detalhe;
import '../../features/importacao/presentation/screens/importacoes_lista_screen.dart'
    deferred as importacoes_lista;
import '../../features/importacao/presentation/screens/importar_screen.dart'
    deferred as importar;
import '../../features/importacao/presentation/screens/mapeamentos_screen.dart'
    deferred as mapeamentos;
import '../../features/itens_busca/presentation/screens/itens_busca_screen.dart'
    deferred as itens_busca;
import '../../features/pagamentos/presentation/screens/recebimentos_screen.dart'
    deferred as recebimentos;
import '../../features/relatorios/presentation/screens/relatorios_historico_screen.dart'
    deferred as relatorios_historico;
import '../../features/relatorios/presentation/screens/relatorios_screen.dart'
    deferred as relatorios;
import '../../features/relatorios/presentation/screens/tabela_servir_screen.dart'
    deferred as tabela_servir;
import '../../shared/widgets/animations.dart';
import '../../shared/widgets/app_shell.dart';
import '../auth/auth_provider.dart';
import 'deferred_screen.dart';

final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'opmeRootNav');
final GlobalKey<NavigatorState> shellNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'opmeShellNav');

/// Roteador declarativo do Sistema OPME com `ShellRoute`, guard RBAC/JWT e transições suaves.
final routerProvider = Provider<GoRouter>((ref) {
  final refreshListenable = ref.watch(authRefreshListenableProvider);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/contas',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final authState = ref.read(authProvider);
      final isAuthenticated = authState.isAuthenticated;
      final location = state.matchedLocation;
      final isLoginRoute = location == '/login';

      if (location == '/') {
        return isAuthenticated ? '/contas' : '/login';
      }

      if (!isAuthenticated && !isLoginRoute) {
        return '/login';
      }

      if (isAuthenticated && isLoginRoute) {
        return '/contas';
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
              child: DeferredScreen(
                libraryKey: 'dashboard',
                loader: dashboard.loadLibrary,
                builder: (_) => dashboard.DashboardScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/importar',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'importar',
                loader: importar.loadLibrary,
                builder: (_) => importar.ImportarScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/importacoes',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'importacoes_lista',
                loader: importacoes_lista.loadLibrary,
                builder: (_) => importacoes_lista.ImportacoesListaScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/importacoes/:id',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'importacao_detalhe',
                loader: importacao_detalhe.loadLibrary,
                builder: (_) => importacao_detalhe.ImportacaoDetalheScreen(
                  importacaoId: state.pathParameters['id']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/mapeamentos',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'mapeamentos',
                loader: mapeamentos.loadLibrary,
                builder: (_) => mapeamentos.MapeamentosScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/contas',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'contas_lista',
                loader: contas_lista.loadLibrary,
                builder: (_) => contas_lista.ContasListaScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/contas/:id',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'conta_detalhe',
                loader: conta_detalhe.loadLibrary,
                builder: (_) => conta_detalhe.ContaDetalheScreen(
                  contaId: state.pathParameters['id']!,
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/busca',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'itens_busca',
                loader: itens_busca.loadLibrary,
                builder: (_) => itens_busca.ItensBuscaScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/glosas',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'glosas_conferencia',
                loader: glosas_conferencia.loadLibrary,
                builder: (_) => glosas_conferencia.GlosasConferenciaScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/classificacao',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'classificacao_fila',
                loader: classificacao_fila.loadLibrary,
                builder: (_) => classificacao_fila.ClassificacaoFilaScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/recebimentos',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'recebimentos',
                loader: recebimentos.loadLibrary,
                builder: (_) => recebimentos.RecebimentosScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/relatorios',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'relatorios',
                loader: relatorios.loadLibrary,
                builder: (_) => relatorios.RelatoriosScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/relatorios/historico',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'relatorios_historico',
                loader: relatorios_historico.loadLibrary,
                builder: (_) =>
                    relatorios_historico.RelatoriosHistoricoScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/relatorios/tabela-servir',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'tabela_servir',
                loader: tabela_servir.loadLibrary,
                builder: (_) => tabela_servir.TabelaServirScreen(),
              ),
            ),
          ),
          GoRoute(
            path: '/configuracoes',
            pageBuilder: (context, state) => buildSmoothTransitionPage(
              state: state,
              child: DeferredScreen(
                libraryKey: 'configuracoes',
                loader: configuracoes.loadLibrary,
                builder: (_) => configuracoes.ConfiguracoesScreen(),
              ),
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
