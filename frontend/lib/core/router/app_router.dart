import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/importacao/presentation/screens/importar_screen.dart';
import '../../features/importacao/presentation/screens/importacoes_lista_screen.dart';
import '../../features/importacao/presentation/screens/importacao_detalhe_screen.dart';
import '../../features/contas/presentation/screens/contas_lista_screen.dart';
import '../../features/contas/presentation/screens/conta_detalhe_screen.dart';
import '../../features/itens_busca/presentation/screens/itens_busca_screen.dart';
import '../../features/glosas/presentation/screens/glosas_lista_screen.dart';
import '../../features/glosas/presentation/screens/glosa_detalhe_screen.dart';
import '../../features/classificacao/presentation/screens/classificacao_fila_screen.dart';
import '../../features/pagamentos/presentation/screens/pagamentos_screen.dart';
import '../../features/relatorios/presentation/screens/relatorios_screen.dart';
import '../../features/configuracoes/presentation/screens/configuracoes_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/login',
    redirect: (context, state) {
      // TODO: Implementar verificação de autenticação
      final isLoggedIn = false; // ref.read(authProvider).isLoggedIn
      final isLoggingIn = state.matchedLocation == '/login';
      
      if (!isLoggedIn && !isLoggingIn) {
        return '/login';
      }
      if (isLoggedIn && isLoggingIn) {
        return '/dashboard';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/importar',
        builder: (context, state) => const ImportarScreen(),
      ),
      GoRoute(
        path: '/importacoes',
        builder: (context, state) => const ImportacoesListaScreen(),
      ),
      GoRoute(
        path: '/importacoes/:id',
        builder: (context, state) => ImportacaoDetalheScreen(
          importacaoId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/contas',
        builder: (context, state) => const ContasListaScreen(),
      ),
      GoRoute(
        path: '/contas/:id',
        builder: (context, state) => ContaDetalheScreen(
          contaId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/busca',
        builder: (context, state) => const ItensBuscaScreen(),
      ),
      GoRoute(
        path: '/glosas',
        builder: (context, state) => const GlosasListaScreen(),
      ),
      GoRoute(
        path: '/glosas/:id',
        builder: (context, state) => GlosaDetalheScreen(
          glosaId: state.pathParameters['id']!,
        ),
      ),
      GoRoute(
        path: '/classificacao',
        builder: (context, state) => const ClassificacaoFilaScreen(),
      ),
      GoRoute(
        path: '/pagamentos',
        builder: (context, state) => const PagamentosScreen(),
      ),
      GoRoute(
        path: '/relatorios',
        builder: (context, state) => const RelatoriosScreen(),
      ),
      GoRoute(
        path: '/configuracoes',
        builder: (context, state) => const ConfiguracoesScreen(),
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text('Página não encontrada', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(state.error.toString(), style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.go('/dashboard'),
              child: const Text('Voltar ao Dashboard'),
            ),
          ],
        ),
      ),
    ),
  );
});