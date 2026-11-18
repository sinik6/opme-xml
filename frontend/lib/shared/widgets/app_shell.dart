import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_provider.dart';
import '../../core/theme/app_theme.dart';

class _NavItemSpec {
  final String label;
  final String path;
  final IconData icon;
  final IconData activeIcon;
  final String section;
  final bool requiresImportPermission;

  const _NavItemSpec({
    required this.label,
    required this.path,
    required this.icon,
    required this.activeIcon,
    required this.section,
    this.requiresImportPermission = false,
  });
}

const List<_NavItemSpec> _allNavItems = [
  _NavItemSpec(
    label: 'Dashboard',
    path: '/dashboard',
    icon: Icons.space_dashboard_outlined,
    activeIcon: Icons.space_dashboard_rounded,
    section: 'VISÃO EXECUTIVA',
  ),
  _NavItemSpec(
    label: 'Nova Importação',
    path: '/importar',
    icon: Icons.cloud_upload_outlined,
    activeIcon: Icons.cloud_upload_rounded,
    section: 'OPERAÇÃO & CONTAS',
    requiresImportPermission: true,
  ),
  _NavItemSpec(
    label: 'Importações',
    path: '/importacoes',
    icon: Icons.folder_zip_outlined,
    activeIcon: Icons.folder_zip_rounded,
    section: 'OPERAÇÃO & CONTAS',
  ),
  _NavItemSpec(
    label: 'Mapeamentos',
    path: '/mapeamentos',
    icon: Icons.account_tree_outlined,
    activeIcon: Icons.account_tree_rounded,
    section: 'OPERAÇÃO & CONTAS',
  ),
  _NavItemSpec(
    label: 'Contas Médicas',
    path: '/contas',
    icon: Icons.receipt_long_outlined,
    activeIcon: Icons.receipt_long_rounded,
    section: 'OPERAÇÃO & CONTAS',
  ),
  _NavItemSpec(
    label: 'Busca Rápida',
    path: '/busca',
    icon: Icons.manage_search_rounded,
    activeIcon: Icons.manage_search_rounded,
    section: 'OPERAÇÃO & CONTAS',
  ),
  _NavItemSpec(
    label: 'Gestão de Glosas',
    path: '/glosas',
    icon: Icons.gavel_outlined,
    activeIcon: Icons.gavel_rounded,
    section: 'AUDITORIA & FINANCEIRO',
  ),
  _NavItemSpec(
    label: 'Classificação OPME',
    path: '/classificacao',
    icon: Icons.auto_awesome_mosaic_outlined,
    activeIcon: Icons.auto_awesome_mosaic_rounded,
    section: 'AUDITORIA & FINANCEIRO',
  ),
  _NavItemSpec(
    label: 'Pagamentos',
    path: '/pagamentos',
    icon: Icons.payments_outlined,
    activeIcon: Icons.payments_rounded,
    section: 'AUDITORIA & FINANCEIRO',
  ),
  _NavItemSpec(
    label: 'Relatórios',
    path: '/relatorios',
    icon: Icons.assessment_outlined,
    activeIcon: Icons.assessment_rounded,
    section: 'AUDITORIA & FINANCEIRO',
  ),
  _NavItemSpec(
    label: 'Configurações',
    path: '/configuracoes',
    icon: Icons.tune_rounded,
    activeIcon: Icons.tune_rounded,
    section: 'SISTEMA',
  ),
];

/// Shell responsivo principal para todas as rotas autenticadas (`SPEC.md` 3.3 / `CONST-012`).
///
/// Inclui:
/// - Sidebar colapsável animada no Desktop (`>= 960px`) e `NavigationDrawer` no Mobile.
/// - Header superior moderno com breadcrumb contextual.
/// - **Seletor Global de Unidade** (`selectedUnidadeIdProvider` — `CONST-012`).
/// - Alternância animada Light/Dark Mode (`themeModeProvider`).
/// - Perfil do usuário com badge RBAC e ação de Logout segura.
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
  bool _sidebarExpanded = true;

  List<_NavItemSpec> _visibleItems(AuthState auth) {
    final canImport = auth.user == null ? true : auth.podeImportar;
    return _allNavItems
        .where((item) => !item.requiresImportPermission || canImport)
        .toList();
  }

  bool _isItemActive(_NavItemSpec item, String location) {
    if (location == item.path) return true;
    if (item.path == '/importacoes' && location.startsWith('/importacoes/')) {
      return true;
    }
    if (item.path == '/contas' && location.startsWith('/contas/')) {
      return true;
    }
    if (item.path == '/glosas' && location.startsWith('/glosas/')) {
      return true;
    }
    if (item.path == '/relatorios' && location.startsWith('/relatorios/')) {
      return true;
    }
    return false;
  }

  (String section, String pageTitle) _resolveRouteHeading(String location) {
    if (location.startsWith('/importacoes/')) {
      return ('Operação & Contas', 'Conferência de Importação');
    }
    if (location.startsWith('/contas/')) {
      return ('Operação & Contas', 'Auditoria de Conta Médica');
    }
    if (location.startsWith('/glosas/')) {
      return ('Auditoria & Financeiro', 'Recurso e Detalhe de Glosa');
    }
    if (location == '/relatorios/historico') {
      return ('Auditoria & Financeiro', 'Histórico de Exportações');
    }
    for (final item in _allNavItems) {
      if (_isItemActive(item, location)) {
        return (_titleCaseSection(item.section), item.label);
      }
    }
    return ('Sistema OPME', 'Painel Executivo');
  }

  String _titleCaseSection(String raw) {
    switch (raw) {
      case 'VISÃO EXECUTIVA':
        return 'Visão Executiva';
      case 'OPERAÇÃO & CONTAS':
        return 'Operação & Contas';
      case 'AUDITORIA & FINANCEIRO':
        return 'Auditoria & Financeiro';
      default:
        return 'Sistema';
    }
  }

  Future<void> _handleLogout() async {
    await ref.read(authProvider.notifier).logout();
    if (mounted) {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final items = _visibleItems(authState);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final heading = _resolveRouteHeading(widget.currentLocation);

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      drawer: isDesktop ? null : _buildMobileDrawer(context, items, authState),
      body: Row(
        children: [
          if (isDesktop) _buildDesktopSidebar(context, items, authState),
          Expanded(
            child: Column(
              children: [
                _buildTopHeader(
                  context,
                  isDesktop: isDesktop,
                  sectionLabel: heading.$1,
                  pageTitle: heading.$2,
                  authState: authState,
                ),
                Expanded(
                  child: Container(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: widget.child,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopSidebar(
    BuildContext context,
    List<_NavItemSpec> items,
    AuthState authState,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sidebarWidth = _sidebarExpanded ? 258.0 : 76.0;

    String? lastSection;
    final navWidgets = <Widget>[];
    for (final item in items) {
      if (_sidebarExpanded && item.section != lastSection) {
        if (lastSection != null) {
          navWidgets.add(const SizedBox(height: 12));
        }
        navWidgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Text(
              item.section,
              style: AppTypography.labelSmall.copyWith(
                color: cs.onSurfaceVariant.withValues(alpha: 0.72),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
        lastSection = item.section;
      }
      navWidgets.add(
        _SidebarDestinationTile(
          item: item,
          active: _isItemActive(item, widget.currentLocation),
          expanded: _sidebarExpanded,
          onTap: () {
            if (widget.currentLocation != item.path) {
              context.go(item.path);
            }
          },
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: sidebarWidth,
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        border: Border(right: BorderSide(color: cs.outlineVariant)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Brand Header
            Container(
              height: 68,
              padding: EdgeInsets.symmetric(
                horizontal: _sidebarExpanded ? 18 : 12,
              ),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: cs.outlineVariant)),
              ),
              child: Row(
                mainAxisAlignment: _sidebarExpanded
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: AppColors.brandGradient,
                      borderRadius: BorderRadius.circular(AppRadiusMd),
                    ),
                    child: const Icon(
                      Icons.local_hospital_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  if (_sidebarExpanded) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sistema OPME',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Contas & Glosas TISS',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Navigation List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 12,
                ),
                children: navWidgets,
              ),
            ),

            // Collapse Toggle Footer
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              child: Tooltip(
                message:
                    _sidebarExpanded ? 'Recolher menu lateral' : 'Expandir menu lateral',
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  onTap: () =>
                      setState(() => _sidebarExpanded = !_sidebarExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: _sidebarExpanded
                          ? MainAxisAlignment.spaceBetween
                          : MainAxisAlignment.center,
                      children: [
                        if (_sidebarExpanded)
                          Text(
                            'Recolher painel',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        Icon(
                          _sidebarExpanded
                              ? Icons.keyboard_double_arrow_left_rounded
                              : Icons.keyboard_double_arrow_right_rounded,
                          size: 20,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileDrawer(
    BuildContext context,
    List<_NavItemSpec> items,
    AuthState authState,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return NavigationDrawer(
      selectedIndex: items
          .indexWhere((i) => _isItemActive(i, widget.currentLocation))
          .clamp(0, items.length - 1),
      onDestinationSelected: (idx) {
        Navigator.of(context).pop();
        final target = items[idx];
        if (widget.currentLocation != target.path) {
          context.go(target.path);
        }
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: AppColors.brandGradient,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                ),
                child: const Icon(
                  Icons.local_hospital_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sistema OPME',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      authState.user?.perfilDisplay ?? 'Auditoria Hospitalar',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: _GlobalUnidadeSelector(compact: false),
        ),
        const Divider(height: 16),
        ...items.map(
          (item) => NavigationDrawerDestination(
            icon: Icon(item.icon),
            selectedIcon: Icon(item.activeIcon),
            label: Text(item.label),
          ),
        ),
        const Divider(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: OutlinedButton.icon(
            onPressed: _handleLogout,
            icon: Icon(Icons.logout_rounded, size: 18, color: cs.error),
            label: Text('Encerrar sessão', style: TextStyle(color: cs.error)),
          ),
        ),
      ],
    );
  }

  Widget _buildTopHeader(
    BuildContext context, {
    required bool isDesktop,
    required String sectionLabel,
    required String pageTitle,
    required AuthState authState,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final themeMode = ref.watch(themeModeProvider);
    final isDark = theme.brightness == Brightness.dark;
    final user = authState.user;

    return Container(
      height: 68,
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? AppSpacingLg : AppSpacingMd,
      ),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          if (!isDesktop) ...[
            IconButton(
              tooltip: 'Abrir menu de navegação',
              icon: const Icon(Icons.menu_rounded),
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
            ),
            const SizedBox(width: 8),
          ],

          // Breadcrumb & Page Title
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isDesktop)
                  Row(
                    children: [
                      Text(
                        sectionLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: cs.onSurfaceVariant,
                      ),
                      Flexible(
                        child: Text(
                          pageTitle,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                Text(
                  pageTitle,
                  style: (isDesktop
                          ? theme.textTheme.titleLarge
                          : theme.textTheme.titleMedium)
                      ?.copyWith(fontWeight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),

          // Seletor Global de Unidade Hospitalar (`CONST-012`)
          if (isDesktop) ...[
            const _GlobalUnidadeSelector(compact: true),
            const SizedBox(width: 12),
          ],

          // Toggle Light / Dark Mode Animado
          Tooltip(
            message: isDark ? 'Mudar para modo claro' : 'Mudar para modo escuro',
            child: IconButton.outlined(
              onPressed: () {
                ref.read(themeModeProvider.notifier).toggleTheme(
                      currentPlatformBrightness:
                          MediaQuery.platformBrightnessOf(context),
                    );
              },
              style: IconButton.styleFrom(
                side: BorderSide(color: cs.outlineVariant),
                backgroundColor: cs.surfaceContainerLow,
              ),
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, anim) => RotationTransition(
                  turns: Tween<double>(begin: 0.85, end: 1.0).animate(anim),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: Icon(
                  themeMode == ThemeMode.dark || isDark
                      ? Icons.light_mode_rounded
                      : Icons.dark_mode_outlined,
                  key: ValueKey<bool>(isDark),
                  size: 19,
                  color: isDark ? AppColors.tertiaryLight : cs.onSurfaceVariant,
                ),
              ),
            ),
          ),

          const SizedBox(width: 10),

          // Perfil do Usuário + Menu Logout
          PopupMenuButton<String>(
            tooltip: 'Conta e sessão',
            offset: const Offset(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadiusLg),
              side: BorderSide(color: cs.outlineVariant),
            ),
            onSelected: (value) {
              if (value == 'config') {
                context.go('/configuracoes');
              } else if (value == 'logout') {
                _handleLogout();
              }
            },
            itemBuilder: (ctx) => [
              if (user != null)
                PopupMenuItem<String>(
                  enabled: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.nomeCompleto,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user.email,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(AppRadiusFull),
                        ),
                        child: Text(
                          user.perfilDisplay,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (user != null) const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'config',
                child: Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 18),
                    SizedBox(width: 10),
                    Text('Configurações e Preferências'),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout_rounded, size: 18, color: cs.error),
                    const SizedBox(width: 10),
                    Text(
                      'Sair da conta',
                      style: TextStyle(
                        color: cs.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: isDesktop ? 10 : 6,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadiusFull),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: cs.primary,
                    child: Text(
                      user?.iniciais ?? 'OP',
                      style: AppTypography.labelSmall.copyWith(
                        color: cs.onPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (isDesktop) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user?.nomeCompleto ?? 'Usuário Autenticado',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            user?.perfilDisplay ?? 'Sessão ativa',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontSize: 10.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarDestinationTile extends StatefulWidget {
  final _NavItemSpec item;
  final bool active;
  final bool expanded;
  final VoidCallback onTap;

  const _SidebarDestinationTile({
    required this.item,
    required this.active,
    required this.expanded,
    required this.onTap,
  });

  @override
  State<_SidebarDestinationTile> createState() =>
      _SidebarDestinationTileState();
}

class _SidebarDestinationTileState extends State<_SidebarDestinationTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final fg = widget.active
        ? cs.primary
        : (_hovered ? cs.onSurface : cs.onSurfaceVariant);
    final bg = widget.active
        ? cs.primaryContainer.withValues(alpha: 0.7)
        : (_hovered ? cs.surfaceContainerHigh : Colors.transparent);

    final tile = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: EdgeInsets.symmetric(
            horizontal: widget.expanded ? 12 : 0,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(AppRadiusMd),
            border: widget.active
                ? Border.all(color: cs.primary.withValues(alpha: 0.25))
                : null,
          ),
          child: Row(
            mainAxisAlignment: widget.expanded
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              Icon(
                widget.active ? widget.item.activeIcon : widget.item.icon,
                size: 20,
                color: fg,
              ),
              if (widget.expanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.item.label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: fg,
                      fontWeight:
                          widget.active ? FontWeight.w700 : FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    if (!widget.expanded) {
      return Tooltip(message: widget.item.label, child: tile);
    }
    return tile;
  }
}

/// Seletor Global de Unidade Hospitalar (`CONST-012`), sincronizado com `selectedUnidadeIdProvider`.
class _GlobalUnidadeSelector extends ConsumerWidget {
  final bool compact;

  const _GlobalUnidadeSelector({required this.compact});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final auth = ref.watch(authProvider);
    final selectedId = ref.watch(selectedUnidadeIdProvider);
    final unidadesAsync = ref.watch(unidadesDisponiveisProvider);

    final unidades =
        unidadesAsync.valueOrNull ?? auth.user?.unidadesOptions ?? const [];
    final allowAllOption =
        (auth.user?.isAdmin ?? true) || unidades.length != 1;
    final effectiveSelected =
        unidades.any((u) => u.id == selectedId) ? selectedId : null;

    return Container(
      constraints: BoxConstraints(
        maxWidth: compact ? 270 : double.infinity,
        minWidth: compact ? 190 : 0,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadiusMd),
        border: Border.all(
          color: effectiveSelected != null
              ? cs.primary.withValues(alpha: 0.45)
              : cs.outlineVariant,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int?>(
          value: allowAllOption
              ? effectiveSelected
              : (unidades.isNotEmpty ? unidades.first.id : null),
          isDense: true,
          isExpanded: !compact,
          icon: Icon(
            Icons.unfold_more_rounded,
            size: 18,
            color: cs.onSurfaceVariant,
          ),
          borderRadius: BorderRadius.circular(AppRadiusMd),
          style: theme.textTheme.labelMedium?.copyWith(
            color: cs.onSurface,
            fontWeight: FontWeight.w600,
          ),
          items: [
            if (allowAllOption)
              DropdownMenuItem<int?>(
                value: null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.domain_rounded, size: 16, color: cs.primary),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Todas as Unidades',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ...unidades.map(
              (u) => DropdownMenuItem<int?>(
                value: u.id,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.local_hospital_outlined,
                      size: 16,
                      color: cs.secondary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        u.nome,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          onChanged: (newValue) {
            ref
                .read(selectedUnidadeIdProvider.notifier)
                .selectUnidade(newValue);
          },
        ),
      ),
    );
  }
}
