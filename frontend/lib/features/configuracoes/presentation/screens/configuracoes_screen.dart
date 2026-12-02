import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/avatar_perfil.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/open_peeps_avatar.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Tela executiva de Configurações da Plataforma, Saúde de Serviços, Segurança e RBAC (`SPEC.md`).
class ConfiguracoesScreen extends ConsumerStatefulWidget {
  const ConfiguracoesScreen({super.key});

  @override
  ConsumerState<ConfiguracoesScreen> createState() =>
      _ConfiguracoesScreenState();
}

class _ConfiguracoesScreenState extends ConsumerState<ConfiguracoesScreen> {
  static const List<int> _pageSizeOptions = <int>[20, 50, 100, 200];

  static const List<FilterChipOption> _perfilFilterOptions = [
    FilterChipOption(
      value: 'administrador',
      label: 'Administrador',
      icon: Icons.admin_panel_settings_outlined,
    ),
    FilterChipOption(
      value: 'faturamento_glosa',
      label: 'Faturamento/Glosa',
      icon: Icons.receipt_long_outlined,
    ),
    FilterChipOption(
      value: 'consulta',
      label: 'Consulta',
      icon: Icons.visibility_outlined,
    ),
  ];

  // Conexão & Healthcheck
  late final TextEditingController _apiUrlController;
  bool _urlInitializedFromProvider = false;
  bool _isTestingHealth = false;
  int? _healthLatencyMs;
  String? _overallHealthStatus; // 'ok', 'degraded', 'offline'
  String? _postgresStatus; // 'ok', 'error'
  String? _redisStatus; // 'ok', 'error'
  String? _healthErrorMessage;
  DateTime? _lastHealthCheckAt;

  // Alterar Senha
  final GlobalKey<FormState> _passwordFormKey = GlobalKey<FormState>();
  final TextEditingController _oldPasswordController = TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  bool _obscureOld = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isChangingPassword = false;
  String? _passwordFeedbackMessage;
  bool _passwordFeedbackSuccess = false;

  // Gestão de Usuários & RBAC (Admin)
  final TextEditingController _userSearchController = TextEditingController();
  Timer? _userSearchDebounce;
  List<Map<String, dynamic>> _usuarios = <Map<String, dynamic>>[];
  bool _usuariosLoadedOnce = false;
  bool _isLoadingUsuarios = false;
  bool _usuariosHasMore = false;
  String? _usuariosNextCursor;
  String? _usuariosError;
  String? _selectedPerfilFilter;
  int? _togglingUserId;

  @override
  void initState() {
    super.initState();
    final currentOverride = ref.read(apiBaseUrlOverrideProvider);
    _apiUrlController = TextEditingController(text: currentOverride ?? '');
    _urlInitializedFromProvider = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(authProvider).isAdmin) {
        _loadUsuarios(append: false);
      }
    });
  }

  @override
  void dispose() {
    _userSearchDebounce?.cancel();
    _apiUrlController.dispose();
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _userSearchController.dispose();
    super.dispose();
  }

  static String? _nonEmpty(dynamic raw) {
    if (raw == null) return null;
    final clean = raw.toString().trim();
    return clean.isEmpty ? null : clean;
  }

  // ---------------------------------------------------------------------------
  // Conexão & Saúde (/health/)
  // ---------------------------------------------------------------------------

  Future<void> _salvarApiUrlOverride() async {
    final typed = _apiUrlController.text.trim();
    await ref
        .read(apiBaseUrlOverrideProvider.notifier)
        .setBaseUrl(typed.isEmpty ? null : typed);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          typed.isEmpty
              ? 'URL restaurada para o padrão automático da aplicação.'
              : 'URL da API atualizada para "$typed".',
        ),
      ),
    );
  }

  Future<void> _restaurarApiUrlPadrao() async {
    _apiUrlController.clear();
    await ref.read(apiBaseUrlOverrideProvider.notifier).setBaseUrl(null);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('URL da API restaurada para o padrão automático.'),
      ),
    );
  }

  Future<void> _testarConexaoESaude() async {
    if (_isTestingHealth) return;

    setState(() {
      _isTestingHealth = true;
      _healthErrorMessage = null;
    });

    final stopwatch = Stopwatch()..start();
    try {
      final apiClient = ref.read(apiClientProvider);
      final response = await apiClient.dio.get<dynamic>(
        '/health/',
        options: Options(
          validateStatus: (status) => status != null && status < 600,
        ),
      );
      stopwatch.stop();

      final elapsed = stopwatch.elapsedMilliseconds;
      final rawData = response.data;
      final data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : <String, dynamic>{};

      final db = _nonEmpty(data['database'])?.toLowerCase() ??
          (response.statusCode == 200 ? 'ok' : 'error');
      final redis = _nonEmpty(data['redis'])?.toLowerCase() ??
          (response.statusCode == 200 ? 'ok' : 'error');
      final overall = _nonEmpty(data['status'])?.toLowerCase() ??
          ((db == 'ok' && redis == 'ok') ? 'ok' : 'degraded');

      if (!mounted) return;
      setState(() {
        _healthLatencyMs = elapsed;
        _postgresStatus = db;
        _redisStatus = redis;
        _overallHealthStatus = overall;
        _lastHealthCheckAt = DateTime.now();
        _isTestingHealth = false;
        _healthErrorMessage = null;
      });
    } catch (e) {
      stopwatch.stop();
      if (!mounted) return;
      setState(() {
        _healthLatencyMs = stopwatch.elapsedMilliseconds;
        _overallHealthStatus = 'offline';
        _postgresStatus = 'error';
        _redisStatus = 'error';
        _lastHealthCheckAt = DateTime.now();
        _isTestingHealth = false;
        _healthErrorMessage = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível alcançar o endpoint /health/.',
        );
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Segurança: Alterar Senha
  // ---------------------------------------------------------------------------

  Future<void> _submitChangePassword() async {
    if (_isChangingPassword) return;
    if (!(_passwordFormKey.currentState?.validate() ?? false)) return;

    setState(() {
      _isChangingPassword = true;
      _passwordFeedbackMessage = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      await api.changePassword(
        oldPassword: _oldPasswordController.text,
        newPassword: _newPasswordController.text,
        newPasswordConfirm: _confirmPasswordController.text,
      );

      if (!mounted) return;
      _oldPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      _passwordFormKey.currentState?.reset();

      setState(() {
        _isChangingPassword = false;
        _passwordFeedbackSuccess = true;
        _passwordFeedbackMessage =
            'Senha atualizada com sucesso. Use a nova credencial no próximo acesso.';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Senha alterada com sucesso!')),
      );
    } catch (e) {
      if (!mounted) return;
      final errMsg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível alterar a senha. Verifique a senha atual.',
      );
      setState(() {
        _isChangingPassword = false;
        _passwordFeedbackSuccess = false;
        _passwordFeedbackMessage = errMsg;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg)),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Gestão de Usuários & RBAC (Admin)
  // ---------------------------------------------------------------------------

  Future<void> _loadUsuarios({required bool append}) async {
    if (append && (_isLoadingUsuarios || !_usuariosHasMore)) return;

    setState(() {
      _isLoadingUsuarios = true;
      _usuariosLoadedOnce = true;
      if (!append) {
        _usuariosError = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);
      final search = _userSearchController.text.trim();

      final res = await api.getUsuarios(
        cursor: append ? _usuariosNextCursor : null,
        pageSize: pageSize,
        perfil: _selectedPerfilFilter,
        search: search.isEmpty ? null : search,
      );

      final rawList = res['results'] as List? ?? const <dynamic>[];
      final parsed = rawList
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nextCursor = _nonEmpty(res['next_cursor']);

      if (!mounted) return;
      setState(() {
        _usuarios =
            append ? <Map<String, dynamic>>[..._usuarios, ...parsed] : parsed;
        _usuariosNextCursor = nextCursor;
        _usuariosHasMore = nextCursor != null;
        _isLoadingUsuarios = false;
        _usuariosError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingUsuarios = false;
        _usuariosError = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar a lista de usuários.',
        );
      });
    }
  }

  void _onUserSearchChanged(String _) {
    setState(() {});
    _userSearchDebounce?.cancel();
    _userSearchDebounce = Timer(const Duration(milliseconds: 380), () {
      if (mounted) {
        _loadUsuarios(append: false);
      }
    });
  }

  Future<void> _toggleUsuarioAtivo(Map<String, dynamic> userItem) async {
    final rawId = userItem['id'];
    final id = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
    if (id == null || _togglingUserId != null) return;

    final currentUserId = ref.read(authProvider).user?.id;
    if (currentUserId != null && id == currentUserId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Você não pode desativar sua própria conta ativa.'),
        ),
      );
      return;
    }

    setState(() => _togglingUserId = id);
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.toggleUsuarioAtivo(id);
      if (!mounted) return;

      final novoStatus = res['ativo'] is bool
          ? res['ativo'] as bool
          : !(userItem['ativo'] == true);

      setState(() {
        _usuarios = _usuarios.map((u) {
          final uid = u['id'] is int
              ? u['id'] as int
              : int.tryParse(u['id']?.toString() ?? '');
          if (uid == id) {
            return <String, dynamic>{...u, 'ativo': novoStatus};
          }
          return u;
        }).toList();
      });

      final nome = _nonEmpty(userItem['email']) ?? 'Usuário #$id';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            novoStatus
                ? 'Acesso reativado para $nome.'
                : 'Acesso suspenso para $nome.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Não foi possível alterar o status do usuário.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _togglingUserId = null);
      }
    }
  }

  Future<void> _openNovoUsuarioDialog() async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _NovoUsuarioDialog(),
    );
    if (created == true && mounted) {
      await _loadUsuarios(append: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final themeMode = ref.watch(themeModeProvider);
    final compactMode = ref.watch(compactModeProvider);
    final pageSize = ref.watch(pageSizeProvider);
    final apiUrlOverride = ref.watch(apiBaseUrlOverrideProvider);

    ref.listen<String?>(apiBaseUrlOverrideProvider, (prev, next) {
      if (_urlInitializedFromProvider && prev != next) {
        final desired = next ?? '';
        if (_apiUrlController.text != desired) {
          _apiUrlController.text = desired;
        }
      }
    });

    ref.listen<AuthState>(authProvider, (prev, next) {
      if (next.isAdmin && !_usuariosLoadedOnce && !_isLoadingUsuarios) {
        _loadUsuarios(append: false);
      }
    });

    ref.listen<int>(pageSizeProvider, (prev, next) {
      if (prev != next && authState.isAdmin) {
        _loadUsuarios(append: false);
      }
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: StaggeredEntrance(
          children: [
            _buildPageHeader(context, authState),
            const SizedBox(height: AppSpacingLg),
            LayoutBuilder(
              builder: (context, constraints) {
                final twoColumns = constraints.maxWidth >= 1040;
                final aparenciaCard = _buildAparenciaCard(
                  context,
                  themeMode: themeMode,
                  compactMode: compactMode,
                  pageSize: pageSize,
                );
                final conexaoCard = _buildConexaoSaudeCard(
                  context,
                  apiUrlOverride: apiUrlOverride,
                );

                if (twoColumns) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: aparenciaCard),
                      const SizedBox(width: AppSpacingLg),
                      Expanded(child: conexaoCard),
                    ],
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    aparenciaCard,
                    const SizedBox(height: AppSpacingLg),
                    conexaoCard,
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacingLg),
            _buildSegurancaContaCard(context, authState),
            if (authState.isAdmin) ...[
              const SizedBox(height: AppSpacingLg),
              _buildGestaoUsuariosCard(context, authState),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPageHeader(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final user = authState.user;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacingMd,
      runSpacing: AppSpacingSm,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Configurações, Saúde & Governança RBAC',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Personalize a densidade de auditoria, monitore PostgreSQL/Redis em tempo real e gerencie credenciais.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (user != null)
          StatusChip(
            label: '${user.perfilDisplay} • ${user.email}',
            backgroundColor: cs.primaryContainer,
            textColor: cs.onPrimaryContainer,
            icon: authState.isAdmin
                ? Icons.verified_user_outlined
                : Icons.person_outline_rounded,
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Card 1: Aparência & Interface (Reativa em Tempo Real)
  // ---------------------------------------------------------------------------

  Widget _buildAparenciaCard(
    BuildContext context, {
    required ThemeMode themeMode,
    required bool compactMode,
    required int pageSize,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final effectivePageSize =
        _pageSizeOptions.contains(pageSize) ? pageSize : 50;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                  ),
                  child: Icon(
                    Icons.palette_outlined,
                    size: 20,
                    color: cs.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Aparência & Interface',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Aplicação instantânea e persistida localmente',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingLg),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadiusMd),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Row(
                children: [
                  const AvatarPerfil(radius: 24),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ícone de Perfil (Open Peeps SVG)',
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Personalize cabelo, expressão, acessórios e paleta em SVG.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => showAvatarCustomizerDialog(context, ref),
                    icon: const Icon(Icons.face_retouching_natural_rounded,
                        size: 18),
                    label: const Text('Personalizar'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacingLg),
            Text(
              'Modo de Cor (Tema)',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacingSm),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined, size: 18),
                    label: Text('Claro'),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined, size: 18),
                    label: Text('Escuro'),
                  ),
                  ButtonSegment<ThemeMode>(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_outlined, size: 18),
                    label: Text('Sistema'),
                  ),
                ],
                selected: <ThemeMode>{themeMode},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(selection.first);
                  }
                },
              ),
            ),
            const SizedBox(height: AppSpacingLg),
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadiusMd),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: SwitchListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacingMd,
                  vertical: 2,
                ),
                secondary: Icon(
                  Icons.view_compact_alt_outlined,
                  color: compactMode ? cs.primary : cs.onSurfaceVariant,
                ),
                title: Text(
                  'Modo Compacto de Alta Densidade',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  'Reduz espaçamento de linhas e inputs para exibir mais contas/glosas por tela.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                value: compactMode,
                onChanged: (val) {
                  ref.read(compactModeProvider.notifier).setCompactMode(val);
                },
              ),
            ),
            const SizedBox(height: AppSpacingLg),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Registros por Página (Cursor Pagination)',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Volume padrão requisitado nas tabelas paginadas.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacingSm),
                Text(
                  '$effectivePageSize itens',
                  style: AppTypography.code.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingSm),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                segments: _pageSizeOptions
                    .map(
                      (size) => ButtonSegment<int>(
                        value: size,
                        label: Text('$size'),
                      ),
                    )
                    .toList(),
                selected: <int>{effectivePageSize},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    ref
                        .read(pageSizeProvider.notifier)
                        .setPageSize(selection.first);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Card 2: Conexão & Saúde dos Serviços (/health/)
  // ---------------------------------------------------------------------------

  Widget _buildConexaoSaudeCard(
    BuildContext context, {
    required String? apiUrlOverride,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;
    final resolvedUrl = ApiClient.resolveDefaultBaseUrl(apiUrlOverride);
    final effectiveUrlDisplay = resolvedUrl.isEmpty
        ? 'Mesma origem (Reverse Proxy Nginx /api/v1/)'
        : resolvedUrl;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: cs.secondary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                  ),
                  child: Icon(
                    Icons.monitor_heart_outlined,
                    size: 20,
                    color: cs.secondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Conexão & Saúde dos Serviços',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Diagnóstico ativo do endpoint /health/ (PostgreSQL 16 & Redis 7)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacingMd,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadiusMd),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(Icons.dns_outlined, size: 18, color: cs.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Endpoint Ativo',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        SelectableText(
                          effectiveUrlDisplay,
                          style: AppTypography.code.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacingMd),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _apiUrlController,
                    onFieldSubmitted: (_) => _salvarApiUrlOverride(),
                    decoration: InputDecoration(
                      labelText: 'Override de URL Base da API (opcional)',
                      hintText: 'Vazio = origem relativa automática',
                      prefixIcon: const Icon(Icons.link_rounded, size: 19),
                      suffixIcon: apiUrlOverride != null
                          ? IconButton(
                              tooltip: 'Restaurar URL padrão',
                              onPressed: _restaurarApiUrlPadrao,
                              icon: const Icon(
                                Icons.restart_alt_rounded,
                                size: 19,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacingSm),
                OutlinedButton(
                  onPressed: _salvarApiUrlOverride,
                  child: const Text('Aplicar'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            Wrap(
              spacing: AppSpacingSm,
              runSpacing: AppSpacingSm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: _isTestingHealth ? null : _testarConexaoESaude,
                  icon: _isTestingHealth
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.wifi_tethering_rounded, size: 18),
                  label: Text(
                    _isTestingHealth
                        ? 'Verificando /health/...'
                        : 'Testar Conexão & Saúde',
                  ),
                ),
                if (_healthLatencyMs != null)
                  StatusPulseBadge(
                    label: 'Latência: $_healthLatencyMs ms',
                    color: _overallHealthStatus == 'ok'
                        ? appColors.success
                        : (_overallHealthStatus == 'degraded'
                            ? appColors.warning
                            : cs.error),
                    icon: Icons.speed_rounded,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve:
                  const Interval(0.45, 1.0, curve: Curves.easeOutCubic),
              switchOutCurve:
                  const Interval(0.55, 1.0, curve: Curves.easeInCubic),
              child: _lastHealthCheckAt == null && !_isTestingHealth
                  ? Container(
                      key: const ValueKey<String>('health_idle'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacingMd),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Text(
                        'Clique em "Testar Conexão & Saúde" para aferir a latência HTTP e inspecionar PostgreSQL 16 e Redis 7.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Container(
                      key: ValueKey<String>(
                        'health_${_lastHealthCheckAt?.millisecondsSinceEpoch ?? 0}_$_isTestingHealth',
                      ),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacingMd),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: AppSpacingSm,
                            runSpacing: AppSpacingSm,
                            children: [
                              _ServiceHealthTile(
                                serviceName: 'PostgreSQL 16',
                                status: _isTestingHealth
                                    ? 'checking'
                                    : (_postgresStatus ?? 'unknown'),
                                icon: Icons.storage_rounded,
                              ),
                              _ServiceHealthTile(
                                serviceName: 'Redis 7',
                                status: _isTestingHealth
                                    ? 'checking'
                                    : (_redisStatus ?? 'unknown'),
                                icon: Icons.memory_rounded,
                              ),
                            ],
                          ),
                          if (_healthErrorMessage != null) ...[
                            const SizedBox(height: AppSpacingSm),
                            Text(
                              _healthErrorMessage!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          if (_lastHealthCheckAt != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Última checagem: ${DateFormatter.formatDateTime(_lastHealthCheckAt)}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Card 3: Segurança da Conta (Alterar Senha Real)
  // ---------------------------------------------------------------------------

  Widget _buildSegurancaContaCard(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Form(
          key: _passwordFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: appColors.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadiusMd),
                    ),
                    child: Icon(
                      Icons.shield_outlined,
                      size: 20,
                      color: appColors.warning,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Segurança da Conta & Alteração de Senha',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Validação de credencial junto ao servidor (/api/v1/auth/usuarios/change_password/)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacingLg),
              if (_passwordFeedbackMessage != null) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: AppSpacingMd),
                  padding: const EdgeInsets.all(AppSpacingMd),
                  decoration: BoxDecoration(
                    color: _passwordFeedbackSuccess
                        ? appColors.successContainer.withValues(alpha: 0.5)
                        : cs.errorContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                    border: Border.all(
                      color: _passwordFeedbackSuccess
                          ? appColors.success.withValues(alpha: 0.4)
                          : cs.error.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _passwordFeedbackSuccess
                            ? Icons.check_circle_outline_rounded
                            : Icons.error_outline_rounded,
                        size: 19,
                        color: _passwordFeedbackSuccess
                            ? appColors.success
                            : cs.error,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _passwordFeedbackMessage!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 900
                      ? 3
                      : (constraints.maxWidth >= 580 ? 2 : 1);
                  const spacing = AppSpacingMd;
                  final fieldWidth =
                      (constraints.maxWidth - (spacing * (cols - 1))) / cols;

                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      SizedBox(
                        width: fieldWidth,
                        child: TextFormField(
                          controller: _oldPasswordController,
                          enabled: !_isChangingPassword,
                          obscureText: _obscureOld,
                          decoration: InputDecoration(
                            labelText: 'Senha Atual *',
                            prefixIcon: const Icon(
                              Icons.lock_outline_rounded,
                              size: 19,
                            ),
                            suffixIcon: IconButton(
                              tooltip: _obscureOld
                                  ? 'Mostrar senha'
                                  : 'Ocultar senha',
                              onPressed: () =>
                                  setState(() => _obscureOld = !_obscureOld),
                              icon: Icon(
                                _obscureOld
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                              ),
                            ),
                          ),
                          validator: (val) {
                            if (val == null || val.isEmpty) {
                              return 'Informe sua senha atual.';
                            }
                            return null;
                          },
                        ),
                      ),
                      SizedBox(
                        width: fieldWidth,
                        child: TextFormField(
                          controller: _newPasswordController,
                          enabled: !_isChangingPassword,
                          obscureText: _obscureNew,
                          decoration: InputDecoration(
                            labelText: 'Nova Senha *',
                            hintText: 'Mínimo de 8 caracteres',
                            prefixIcon:
                                const Icon(Icons.key_rounded, size: 19),
                            suffixIcon: IconButton(
                              tooltip: _obscureNew
                                  ? 'Mostrar senha'
                                  : 'Ocultar senha',
                              onPressed: () =>
                                  setState(() => _obscureNew = !_obscureNew),
                              icon: Icon(
                                _obscureNew
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                              ),
                            ),
                          ),
                          validator: (val) {
                            if (val == null || val.isEmpty) {
                              return 'Informe a nova senha.';
                            }
                            if (val.length < 8) {
                              return 'A nova senha deve ter pelo menos 8 caracteres.';
                            }
                            if (val == _oldPasswordController.text) {
                              return 'A nova senha deve ser diferente da atual.';
                            }
                            return null;
                          },
                        ),
                      ),
                      SizedBox(
                        width: fieldWidth,
                        child: TextFormField(
                          controller: _confirmPasswordController,
                          enabled: !_isChangingPassword,
                          obscureText: _obscureConfirm,
                          onFieldSubmitted: (_) => _submitChangePassword(),
                          decoration: InputDecoration(
                            labelText: 'Confirmar Nova Senha *',
                            prefixIcon: const Icon(
                              Icons.verified_user_outlined,
                              size: 19,
                            ),
                            suffixIcon: IconButton(
                              tooltip: _obscureConfirm
                                  ? 'Mostrar senha'
                                  : 'Ocultar senha',
                              onPressed: () => setState(
                                () => _obscureConfirm = !_obscureConfirm,
                              ),
                              icon: Icon(
                                _obscureConfirm
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 19,
                              ),
                            ),
                          ),
                          validator: (val) {
                            if (val == null || val.isEmpty) {
                              return 'Confirme a nova senha.';
                            }
                            if (val != _newPasswordController.text) {
                              return 'As senhas não conferem.';
                            }
                            return null;
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: AppSpacingMd),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed:
                      _isChangingPassword ? null : _submitChangePassword,
                  icon: _isChangingPassword
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.password_rounded, size: 18),
                  label: Text(
                    _isChangingPassword
                        ? 'Atualizando Senha...'
                        : 'Alterar Senha',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Card 4: Gestão de Usuários & RBAC (Somente Administradores)
  // ---------------------------------------------------------------------------

  Widget _buildGestaoUsuariosCard(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final currentUserId = authState.user?.id;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacingMd,
              runSpacing: AppSpacingSm,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                      ),
                      child: Icon(
                        Icons.manage_accounts_outlined,
                        size: 20,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Gestão de Usuários & Controle de Acesso (RBAC)',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Administre perfis de acesso e o vínculo estrito de unidades hospitalares.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: AppSpacingSm,
                  runSpacing: AppSpacingSm,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isLoadingUsuarios
                          ? null
                          : () => _loadUsuarios(append: false),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Recarregar'),
                    ),
                    FilledButton.icon(
                      onPressed: _openNovoUsuarioDialog,
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                      label: const Text('Novo Usuário'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            Wrap(
              spacing: AppSpacingMd,
              runSpacing: AppSpacingMd,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 250, maxWidth: 380),
                  child: TextField(
                    controller: _userSearchController,
                    onChanged: _onUserSearchChanged,
                    decoration: InputDecoration(
                      labelText: 'Buscar usuário',
                      hintText: 'Nome, username ou e-mail...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _userSearchController.text.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _userSearchController.clear();
                                _onUserSearchChanged('');
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            )
                          : null,
                    ),
                  ),
                ),
                FilterChipGroup(
                  label: '',
                  multiSelect: false,
                  options: _perfilFilterOptions,
                  selectedValues: _selectedPerfilFilter != null
                      ? <String>{_selectedPerfilFilter!}
                      : const <String>{},
                  onChanged: (_) {},
                  onSingleChanged: (val) {
                    setState(() {
                      _selectedPerfilFilter = val;
                      _usuariosNextCursor = null;
                      _usuariosHasMore = false;
                    });
                    _loadUsuarios(append: false);
                  },
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            if (_usuariosError != null &&
                _usuarios.isEmpty &&
                !_isLoadingUsuarios)
              Container(
                padding: const EdgeInsets.all(AppSpacingLg),
                decoration: BoxDecoration(
                  color: cs.errorContainer.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  border: Border.all(color: cs.error.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded, color: cs.error),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _usuariosError!,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => _loadUsuarios(append: false),
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              )
            else
              PaginatedTable<Map<String, dynamic>>(
                minWidth: 860,
                isLoading: _isLoadingUsuarios,
                hasMore: _usuariosHasMore,
                onLoadMore: () => _loadUsuarios(append: true),
                emptyMessage: 'Nenhum usuário encontrado para os filtros aplicados',
                emptySubtitle:
                    'Cadastre auditores, analistas de faturamento ou usuários de consulta.',
                columns: const [
                  DataColumn(label: Text('Usuário')),
                  DataColumn(label: Text('E-mail')),
                  DataColumn(label: Text('Perfil RBAC')),
                  DataColumn(label: Text('Unidades Vinculadas')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Ativo')),
                ],
                data: _usuarios,
                rowBuilder: (u, _) {
                  final rawId = u['id'];
                  final id = rawId is int
                      ? rawId
                      : int.tryParse(rawId?.toString() ?? '');
                  final firstName = _nonEmpty(u['first_name']) ?? '';
                  final lastName = _nonEmpty(u['last_name']) ?? '';
                  final username = _nonEmpty(u['username']) ?? '—';
                  final email = _nonEmpty(u['email']) ?? '—';
                  final fullName = '$firstName $lastName'.trim();
                  final displayName = fullName.isNotEmpty ? fullName : username;

                  final perfil = _nonEmpty(u['perfil']) ?? 'consulta';
                  final perfilDisplay =
                      _nonEmpty(u['perfil_display']) ??
                      formatSnakeLabelSafe(perfil);

                  final rawUnidadesNomes = u['unidades_nomes'];
                  final unidadesNomes = rawUnidadesNomes is List
                      ? rawUnidadesNomes.map((e) => e.toString()).toList()
                      : const <String>[];

                  final ativo = u['ativo'] != false;
                  final isSelf = currentUserId != null && id == currentUserId;
                  final isToggling = id != null && _togglingUserId == id;

                  final (perfilColor, perfilIcon) = switch (perfil) {
                    'administrador' => (
                      cs.primary,
                      Icons.admin_panel_settings_outlined,
                    ),
                    'faturamento_glosa' => (
                      cs.secondary,
                      Icons.receipt_long_outlined,
                    ),
                    _ => (
                      AppColors.statusGlosaAceita,
                      Icons.visibility_outlined,
                    ),
                  };

                  return DataRow(
                    cells: [
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AvatarPerfil(
                              radius: 15,
                              config: AvatarConfig.fromSeed(username),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '@$username',
                                  style: AppTypography.code.copyWith(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      DataCell(
                        SelectableText(
                          email,
                          style: AppTypography.code.copyWith(fontSize: 12),
                        ),
                      ),
                      DataCell(
                        StatusChip(
                          label: perfilDisplay,
                          backgroundColor: perfilColor.withValues(alpha: 0.13),
                          textColor: perfilColor,
                          icon: perfilIcon,
                        ),
                      ),
                      DataCell(
                        perfil == 'administrador' && unidadesNomes.isEmpty
                            ? Text(
                                'Acesso Global (Admin)',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : unidadesNomes.isEmpty
                                ? Text(
                                    'Nenhuma unidade',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  )
                                : ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 250),
                                    child: Text(
                                      unidadesNomes.join(', '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: cs.onSurface,
                                      ),
                                    ),
                                  ),
                      ),
                      DataCell(
                        StatusPulseBadge(
                          label: ativo ? 'Ativo' : 'Inativo',
                          color: ativo
                              ? context.appColors.success
                              : cs.error,
                          icon: ativo
                              ? Icons.check_circle_outline_rounded
                              : Icons.block_rounded,
                        ),
                      ),
                      DataCell(
                        isToggling
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Tooltip(
                                message: isSelf
                                    ? 'Sua própria conta não pode ser desativada'
                                    : (ativo
                                        ? 'Desativar usuário'
                                        : 'Ativar usuário'),
                                child: Switch(
                                  value: ativo,
                                  onChanged: isSelf
                                      ? null
                                      : (_) => _toggleUsuarioAtivo(u),
                                ),
                              ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Widget: Badge de Saúde de Serviço Individual (PostgreSQL 16 / Redis 7)
// =============================================================================

class _ServiceHealthTile extends StatelessWidget {
  final String serviceName;
  final String status;
  final IconData icon;

  const _ServiceHealthTile({
    required this.serviceName,
    required this.status,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    final isChecking = status == 'checking';
    final isOk = status == 'ok';

    final Color badgeColor;
    final String statusLabel;
    if (isChecking) {
      badgeColor = appColors.info;
      statusLabel = 'Testando...';
    } else if (isOk) {
      badgeColor = appColors.success;
      statusLabel = 'Operacional';
    } else {
      badgeColor = cs.error;
      statusLabel = 'Indisponível';
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacingMd,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusMd),
        border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 19, color: badgeColor),
          const SizedBox(width: 10),
          Text(
            serviceName,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 10),
          StatusPulseBadge(
            label: statusLabel,
            color: badgeColor,
            pulse: isChecking,
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Modal: Novo Usuário & RBAC (createUsuario + unidadesDisponiveisProvider)
// =============================================================================

class _NovoUsuarioDialog extends ConsumerStatefulWidget {
  const _NovoUsuarioDialog();

  @override
  ConsumerState<_NovoUsuarioDialog> createState() => _NovoUsuarioDialogState();
}

class _NovoUsuarioDialogState extends ConsumerState<_NovoUsuarioDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _firstNameController = TextEditingController();
  final TextEditingController _lastNameController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _telefoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _passwordConfirmController =
      TextEditingController();

  String _selectedPerfil = 'faturamento_glosa';
  final Set<int> _selectedUnidades = <int>{};
  bool _obscurePassword = true;
  bool _isSaving = false;
  String? _unidadesError;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _telefoneController.dispose();
    _passwordController.dispose();
    _passwordConfirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;

    final requiresUnidade = _selectedPerfil != 'administrador';
    if (requiresUnidade && _selectedUnidades.isEmpty) {
      setState(() {
        _unidadesError =
            'Selecione ao menos uma unidade hospitalar para este perfil.';
      });
    } else {
      setState(() => _unidadesError = null);
    }

    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (requiresUnidade && _selectedUnidades.isEmpty) return;

    setState(() => _isSaving = true);
    try {
      final api = ref.read(apiClientProvider);
      await api.createUsuario(<String, dynamic>{
        'first_name': _firstNameController.text.trim(),
        'last_name': _lastNameController.text.trim(),
        'username': _usernameController.text.trim(),
        'email': _emailController.text.trim().toLowerCase(),
        'telefone': _telefoneController.text.trim(),
        'perfil': _selectedPerfil,
        'unidades': _selectedUnidades.toList(),
        'password': _passwordController.text,
        'password_confirm': _passwordConfirmController.text,
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Usuário criado com sucesso!')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ApiClient.extractErrorMessage(
              e,
              fallback: 'Não foi possível criar o usuário.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final unidadesAsync = ref.watch(unidadesDisponiveisProvider);

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.person_add_alt_1_rounded, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Cadastrar Novo Usuário',
              style: theme.textTheme.titleLarge,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final twoCols = constraints.maxWidth >= 460;
                    final fieldWidth = twoCols
                        ? (constraints.maxWidth - AppSpacingMd) / 2
                        : constraints.maxWidth;

                    return Wrap(
                      spacing: AppSpacingMd,
                      runSpacing: AppSpacingMd,
                      children: [
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _firstNameController,
                            enabled: !_isSaving,
                            decoration: const InputDecoration(
                              labelText: 'Nome *',
                              prefixIcon: Icon(Icons.badge_outlined, size: 19),
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty)
                                    ? 'Informe o nome.'
                                    : null,
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _lastNameController,
                            enabled: !_isSaving,
                            decoration: const InputDecoration(
                              labelText: 'Sobrenome',
                            ),
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _usernameController,
                            enabled: !_isSaving,
                            decoration: const InputDecoration(
                              labelText: 'Username *',
                              prefixIcon:
                                  Icon(Icons.alternate_email_rounded, size: 19),
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty)
                                    ? 'Informe o username.'
                                    : null,
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _emailController,
                            enabled: !_isSaving,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'E-mail Corporativo *',
                              prefixIcon: Icon(Icons.email_outlined, size: 19),
                            ),
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Informe o e-mail.';
                              }
                              if (!v.contains('@')) {
                                return 'Informe um e-mail válido.';
                              }
                              return null;
                            },
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              labelText: 'Perfil RBAC *',
                              prefixIcon: Icon(
                                Icons.security_rounded,
                                size: 19,
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedPerfil,
                                isExpanded: true,
                                isDense: true,
                                items: const [
                                  DropdownMenuItem<String>(
                                    value: 'administrador',
                                    child: Text('Administrador'),
                                  ),
                                  DropdownMenuItem<String>(
                                    value: 'faturamento_glosa',
                                    child: Text('Faturamento / Glosa'),
                                  ),
                                  DropdownMenuItem<String>(
                                    value: 'consulta',
                                    child: Text('Consulta (Somente Leitura)'),
                                  ),
                                ],
                                onChanged: _isSaving
                                    ? null
                                    : (val) {
                                        if (val != null) {
                                          setState(() {
                                            _selectedPerfil = val;
                                            _unidadesError = null;
                                          });
                                        }
                                      },
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _telefoneController,
                            enabled: !_isSaving,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Telefone / Ramal',
                              prefixIcon: Icon(Icons.phone_outlined, size: 19),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _passwordController,
                            enabled: !_isSaving,
                            obscureText: _obscurePassword,
                            decoration: InputDecoration(
                              labelText: 'Senha Inicial *',
                              prefixIcon:
                                  const Icon(Icons.lock_outline_rounded, size: 19),
                              suffixIcon: IconButton(
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                ),
                              ),
                            ),
                            validator: (v) {
                              if (v == null || v.length < 8) {
                                return 'Mínimo de 8 caracteres.';
                              }
                              return null;
                            },
                          ),
                        ),
                        SizedBox(
                          width: fieldWidth,
                          child: TextFormField(
                            controller: _passwordConfirmController,
                            enabled: !_isSaving,
                            obscureText: _obscurePassword,
                            decoration: const InputDecoration(
                              labelText: 'Confirmar Senha *',
                              prefixIcon: Icon(
                                Icons.verified_user_outlined,
                                size: 19,
                              ),
                            ),
                            validator: (v) {
                              if (v != _passwordController.text) {
                                return 'As senhas não conferem.';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: AppSpacingLg),
                Text(
                  _selectedPerfil == 'administrador'
                      ? 'Unidades Hospitalares Vinculadas (opcional para Admin)'
                      : 'Unidades Hospitalares Autorizadas *',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacingSm),
                unidadesAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.all(AppSpacingMd),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                  error: (_, __) => Text(
                    'Não foi possível carregar as unidades disponíveis.',
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
                  ),
                  data: (unidades) {
                    if (unidades.isEmpty) {
                      return Text(
                        'Nenhuma unidade hospitalar cadastrada.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      );
                    }

                    return Container(
                      padding: const EdgeInsets.all(AppSpacingMd),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        border: Border.all(
                          color: _unidadesError != null
                              ? cs.error
                              : cs.outlineVariant,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: unidades.map((u) {
                              final selected = _selectedUnidades.contains(u.id);
                              final label = u.sigla != null &&
                                      u.sigla!.trim().isNotEmpty
                                  ? '${u.sigla} • ${u.nome}'
                                  : u.nome;
                              return FilterChip(
                                label: Text(label),
                                selected: selected,
                                onSelected: _isSaving
                                    ? null
                                    : (val) {
                                        setState(() {
                                          if (val) {
                                            _selectedUnidades.add(u.id);
                                            _unidadesError = null;
                                          } else {
                                            _selectedUnidades.remove(u.id);
                                          }
                                        });
                                      },
                              );
                            }).toList(),
                          ),
                          if (_unidadesError != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _unidadesError!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.error,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isSaving ? null : _submit,
          icon: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_rounded, size: 18),
          label: Text(_isSaving ? 'Criando...' : 'Criar Usuário'),
        ),
      ],
    );
  }
}
