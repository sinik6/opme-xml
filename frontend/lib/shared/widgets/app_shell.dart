import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_provider.dart';
import '../../core/theme/app_theme.dart';
import 'avatar_perfil.dart';
import 'open_peeps_avatar.dart';
import 'editorial_components.dart';

class _TopNavItem {
  final String id;
  final String label;
  final String path;
  final List<String> matchPrefixes;

  const _TopNavItem({
    required this.id,
    required this.label,
    required this.path,
    required this.matchPrefixes,
  });

  bool matches(String location) {
    for (final p in matchPrefixes) {
      if (location == p || location.startsWith('$p/')) return true;
    }
    return false;
  }
}

/// 3 menus principais no topo (máxima clareza, zero poluição visual):
/// 1. Contas & Visão Geral (Contas Médicas, Visão Geral, Importações unificada, Busca Rápida)
/// 2. Glosas & Relatórios (Conferência de Glosas, Relatórios, Tabela SERVIR)
const List<_TopNavItem> _topNavItems = <_TopNavItem>[
  _TopNavItem(
    id: 'contas',
    label: 'Contas & Visão Geral',
    path: '/contas',
    matchPrefixes: <String>[
      '/contas',
      '/dashboard',
      '/busca',
      '/importacoes',
      '/importar',
    ],
  ),
  _TopNavItem(
    id: 'glosas_relatorios',
    label: 'Glosas & Relatórios',
    path: '/glosas',
    matchPrefixes: <String>[
      '/glosas',
      '/relatorios',
      '/classificacao',
    ],
  ),
];

/// Shell editorial do Sistema OPME com 3 menus principais no topo,
/// sub-abas contextuais limpas e seletor de Unidade protegido contra overflow.
class AppShell extends ConsumerStatefulWidget {
  final Widget child;
  final String currentLocation;

  const AppShell({
    super.key,
    required this.child,
    required this.currentLocation,
  });

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  Future<void> _handleLogout() async {
    await ref.read(authProvider.notifier).logout();
    if (mounted) {
      context.go('/login');
    }
  }

  List<EditorialSubTabItem> _subTabsFor(String location) {
    if (_topNavItems[0].matches(location)) {
      return <EditorialSubTabItem>[
        EditorialSubTabItem(
          label: 'Contas Médicas',
          path: '/contas',
          active: location == '/contas' || location.startsWith('/contas/'),
        ),
        EditorialSubTabItem(
          label: 'Visão Geral',
          path: '/dashboard',
          active: location == '/dashboard',
        ),
        EditorialSubTabItem(
          label: 'Importações',
          path: '/importacoes',
          active: location == '/importacoes' ||
              location.startsWith('/importacoes/') ||
              location == '/importar',
        ),
        EditorialSubTabItem(
          label: 'Busca Rápida',
          path: '/busca',
          active: location == '/busca',
        ),
        EditorialSubTabItem(
          label: 'Tabela SERVIR',
          path: '/relatorios/tabela-servir',
          active: location == '/relatorios/tabela-servir',
        ),
      ];
    }

    if (_topNavItems[1].matches(location)) {
      return <EditorialSubTabItem>[
        EditorialSubTabItem(
          label: 'Conferência de Glosas',
          path: '/glosas',
          active: location == '/glosas' || location.startsWith('/glosas/'),
        ),
        EditorialSubTabItem(
          label: 'Relatórios',
          path: '/relatorios',
          active: location == '/relatorios' ||
              location == '/relatorios/historico',
        ),
        EditorialSubTabItem(
          label: 'Tabela SERVIR',
          path: '/relatorios/tabela-servir',
          active: location == '/relatorios/tabela-servir',
        ),
      ];
    }

    return const <EditorialSubTabItem>[];
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final authState = ref.watch(authProvider);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 920;
    final hPad = width >= 1200 ? 48.0 : (width >= 720 ? 28.0 : 16.0);
    final subTabs = _subTabsFor(widget.currentLocation);

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: cs.surface,
      drawer: isDesktop ? null : _buildMobileDrawer(context),
      body: Column(
        children: [
          // Header horizontal editorial (border-bottom: 1px solid #111)
          Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: hPad),
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(
                bottom: BorderSide(color: cs.onSurface, width: 1),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: 64,
                child: Row(
                  children: [
                    if (!isDesktop) ...[
                      IconButton(
                        tooltip: 'Abrir menu',
                        icon: Icon(Icons.menu_rounded, color: cs.onSurface),
                        onPressed: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                      ),
                      const SizedBox(width: 8),
                    ],
                    InkWell(
                      onTap: () => context.go('/contas'),
                      child: RichText(
                        text: TextSpan(
                          style: TextStyle(
                            fontFamily: AppTypography.fontFamily,
                            fontSize: 20,
                            letterSpacing: -0.5,
                            color: cs.onSurface,
                          ),
                          children: [
                            const TextSpan(
                              text: 'OPME',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            TextSpan(
                              text: '/XML',
                              style: TextStyle(
                                fontWeight: FontWeight.w400,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isDesktop) ...[
                      const SizedBox(width: 40),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (var i = 0; i < _topNavItems.length; i++) ...[
                                if (i > 0) const SizedBox(width: 32),
                                _buildTopTab(context, _topNavItems[i]),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    const _GlobalUnidadeSelector(),
                    const SizedBox(width: 8),
                    _buildThemeToggle(context),
                    const SizedBox(width: 4),
                    _buildUserMenu(context, authState),
                  ],
                ),
              ),
            ),
          ),

          // Sub-abas contextuais limpas
          if (subTabs.isNotEmpty)
            Container(
              width: double.infinity,
              color: cs.surface,
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: EditorialSubTabBar(
                items: subTabs,
                onSelect: (path) => context.go(path),
              ),
            ),

          Expanded(child: widget.child),
        ],
      ),
    );
  }

  Widget _buildTopTab(BuildContext context, _TopNavItem item) {
    final cs = Theme.of(context).colorScheme;
    final active = item.matches(widget.currentLocation);
    return InkWell(
      onTap: () => context.go(item.path),
      child: Container(
        height: 64,
        alignment: Alignment.center,
        decoration: active
            ? BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: cs.onSurface, width: 2),
                ),
              )
            : null,
        child: Text(
          item.label,
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 14,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? cs.onSurface : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _buildThemeToggle(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark ||
        (themeMode == ThemeMode.system &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);

    return IconButton(
      tooltip: isDark ? 'Tema claro' : 'Tema escuro',
      icon: Icon(
        isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        size: 19,
        color: cs.onSurfaceVariant,
      ),
      onPressed: () {
        ref.read(themeModeProvider.notifier).toggleTheme(
              currentPlatformBrightness:
                  MediaQuery.platformBrightnessOf(context),
            );
      },
    );
  }

  Widget _buildUserMenu(BuildContext context, AuthState authState) {
    final cs = Theme.of(context).colorScheme;
    final user = authState.user;
    final nome = (user?.nomeCompleto.isNotEmpty == true)
        ? user!.nomeCompleto
        : (user?.email ?? 'Usuário');

    return PopupMenuButton<String>(
      tooltip: nome,
      offset: const Offset(0, 44),
      onSelected: (value) {
        if (value == 'avatar') {
          showAvatarCustomizerDialog(context, ref);
        } else if (value == 'config') {
          context.go('/configuracoes');
        } else if (value == 'logout') {
          _handleLogout();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nome,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: cs.onSurface,
                ),
              ),
              if (user?.email != null)
                Text(
                  user!.email,
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'avatar',
          child: Row(
            children: [
              Icon(Icons.face_retouching_natural_rounded, size: 17),
              SizedBox(width: 10),
              Text('Personalizar avatar'),
            ],
          ),
        ),
        const PopupMenuItem<String>(
          value: 'config',
          child: Row(
            children: [
              Icon(Icons.tune_rounded, size: 17),
              SizedBox(width: 10),
              Text('Configurações'),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'logout',
          child: Row(
            children: [
              Icon(Icons.logout_rounded, size: 17, color: cs.error),
              const SizedBox(width: 10),
              Text('Encerrar sessão', style: TextStyle(color: cs.error)),
            ],
          ),
        ),
      ],
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: AvatarPerfil(radius: 15),
      ),
    );
  }

  Widget _buildMobileDrawer(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Drawer(
      backgroundColor: cs.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: cs.onSurface)),
              ),
              child: RichText(
                text: TextSpan(
                  style: TextStyle(
                    fontFamily: AppTypography.fontFamily,
                    fontSize: 20,
                    letterSpacing: -0.5,
                    color: cs.onSurface,
                  ),
                  children: [
                    const TextSpan(
                      text: 'OPME',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: '/XML',
                      style: TextStyle(
                        fontWeight: FontWeight.w400,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  for (final item in _topNavItems)
                    ListTile(
                      title: Text(
                        item.label,
                        style: TextStyle(
                          fontWeight: item.matches(widget.currentLocation)
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: item.matches(widget.currentLocation)
                              ? cs.onSurface
                              : cs.onSurfaceVariant,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        context.go(item.path);
                      },
                    ),
                  Divider(color: cs.outlineVariant, height: 24),
                  ListTile(
                    title: const Text('Configurações'),
                    onTap: () {
                      Navigator.of(context).pop();
                      context.go('/configuracoes');
                    },
                  ),
                  ListTile(
                    title: Text(
                      'Encerrar sessão',
                      style: TextStyle(color: cs.error),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      _handleLogout();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Seletor Global de Unidade Hospitalar (`CONST-012`), protegido contra
/// overflow em nomes longos (`maxWidth: 220` + `isExpanded: true` + ellipsis).
class _GlobalUnidadeSelector extends ConsumerWidget {
  const _GlobalUnidadeSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final auth = ref.watch(authProvider);
    final selectedId = ref.watch(selectedUnidadeIdProvider);
    final unidadesAsync = ref.watch(unidadesDisponiveisProvider);

    final unidades = unidadesAsync.valueOrNull ?? const <UnidadeOption>[];
    if (unidades.isEmpty) {
      final nomes = auth.user?.unidadesNomes ?? const <String>[];
      if (nomes.isNotEmpty) {
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Text(
            nomes.first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final effectiveValue = unidades.any((u) => u.id == selectedId)
        ? selectedId
        : null;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: cs.surfaceContainer,
          border: Border.all(color: cs.outlineVariant, width: 1),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int?>(
            value: effectiveValue,
            isDense: true,
            isExpanded: true,
            style: TextStyle(
              fontFamily: AppTypography.fontFamily,
              fontSize: 12.5,
              color: cs.onSurface,
            ),
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
            items: <DropdownMenuItem<int?>>[
              const DropdownMenuItem<int?>(
                value: null,
                child: Text(
                  'Todas as unidades',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ...unidades.map(
                (u) => DropdownMenuItem<int?>(
                  value: u.id,
                  child: Text(u.nome, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: (value) {
              ref
                  .read(selectedUnidadeIdProvider.notifier)
                  .selectUnidade(value);
            },
          ),
        ),
      ),
    );
  }
}
