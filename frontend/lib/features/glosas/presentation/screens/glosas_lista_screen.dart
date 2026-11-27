import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Tela executiva de listagem, auditoria e tratativa em lote de Glosas (`SPEC.md`).
class GlosasListaScreen extends ConsumerStatefulWidget {
  const GlosasListaScreen({super.key});

  @override
  ConsumerState<GlosasListaScreen> createState() => _GlosasListaScreenState();
}

class _GlosasListaScreenState extends ConsumerState<GlosasListaScreen> {
  static const List<FilterChipOption> _statusOptions = [
    FilterChipOption(
      value: 'aplicada',
      label: 'Aplicada',
      icon: Icons.error_outline_rounded,
    ),
    FilterChipOption(
      value: 'aceita',
      label: 'Aceita',
      icon: Icons.check_circle_outline_rounded,
    ),
    FilterChipOption(
      value: 'nao_aceita',
      label: 'Não Aceita',
      icon: Icons.warning_amber_rounded,
    ),
    FilterChipOption(
      value: 'em_recurso',
      label: 'Em Recurso',
      icon: Icons.gavel_rounded,
    ),
    FilterChipOption(
      value: 'recuperada_parcial',
      label: 'Recuperada Parcial',
      icon: Icons.trending_up_rounded,
    ),
    FilterChipOption(
      value: 'recuperada_total',
      label: 'Recuperada Total',
      icon: Icons.verified_rounded,
    ),
    FilterChipOption(
      value: 'encerrada',
      label: 'Encerrada',
      icon: Icons.lock_outline_rounded,
    ),
  ];

  static const List<FilterChipOption> _tipoItemOptions = [
    FilterChipOption(
      value: 'opme',
      label: 'OPME',
      icon: Icons.medical_services_outlined,
    ),
    FilterChipOption(
      value: 'medicamento',
      label: 'Medicamento',
      icon: Icons.medication_outlined,
    ),
    FilterChipOption(
      value: 'material_comum',
      label: 'Material Comum',
      icon: Icons.inventory_2_outlined,
    ),
    FilterChipOption(
      value: 'taxa_diaria',
      label: 'Taxa / Diária',
      icon: Icons.local_hospital_outlined,
    ),
    FilterChipOption(
      value: 'agregado_mat_med_opme',
      label: 'Agregado MAT/MED/OPME',
      icon: Icons.layers_outlined,
    ),
    FilterChipOption(
      value: 'outro',
      label: 'Outro',
      icon: Icons.category_outlined,
    ),
  ];

  Map<String, dynamic>? _resumo;
  bool _isLoadingResumo = true;

  List<Map<String, dynamic>> _glosas = <Map<String, dynamic>>[];
  bool _isLoadingGlosas = false;
  String? _errorMessage;
  String? _nextCursor;
  bool _hasMore = false;

  List<Map<String, dynamic>> _convenios = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _motivos = <Map<String, dynamic>>[];

  final Set<String> _selectedIds = <String>{};

  int? _selectedConvenioId;
  String? _selectedStatus;
  String? _selectedMotivoId;
  String? _selectedTipoItem;
  DateTime? _dataInicio;
  DateTime? _dataFim;

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _loadCatalogosFiltro();
    _reloadAll();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalogosFiltro() async {
    final api = ref.read(apiClientProvider);
    try {
      final results = await Future.wait<Map<String, dynamic>>([
        api.getConvenios(ativo: true),
        api.getMotivosGlosa(ativo: true),
      ]);
      if (!mounted) return;
      final conveniosRaw = results[0]['results'] as List? ?? const [];
      final motivosRaw = results[1]['results'] as List? ?? const [];
      setState(() {
        _convenios = conveniosRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _motivos = motivosRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (_) {
      // Mantém listas vazias de catálogo sem bloquear a listagem principal.
    }
  }

  Future<void> _reloadAll() async {
    await Future.wait<void>([
      _loadResumo(),
      _loadGlosas(append: false),
    ]);
  }

  Future<void> _loadResumo() async {
    if (mounted) {
      setState(() => _isLoadingResumo = true);
    }
    try {
      final api = ref.read(apiClientProvider);
      final effectiveUnidadeId = ref.read(selectedUnidadeIdProvider);
      final resumo = await api.getGlosasResumo(
        unidadeId: effectiveUnidadeId,
        convenioId: _selectedConvenioId,
        dataInicio: _dataInicio != null
            ? DateFormatter.formatForApi(_dataInicio)
            : null,
        dataFim: _dataFim != null ? DateFormatter.formatForApi(_dataFim) : null,
      );
      if (!mounted) return;
      setState(() {
        _resumo = resumo;
        _isLoadingResumo = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingResumo = false);
    }
  }

  Future<void> _loadGlosas({bool append = false}) async {
    if (_isLoadingGlosas) return;
    if (append && !_hasMore) return;

    setState(() {
      _isLoadingGlosas = true;
      if (!append) {
        _errorMessage = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final effectiveUnidadeId = ref.read(selectedUnidadeIdProvider);
      final pageSize = ref.read(pageSizeProvider);
      final searchClean = _searchController.text.trim();

      final res = await api.getGlosas(
        cursor: append ? _nextCursor : null,
        pageSize: pageSize,
        unidadeId: effectiveUnidadeId,
        convenioId: _selectedConvenioId,
        status: _selectedStatus,
        motivoId: _selectedMotivoId,
        tipoItem: _selectedTipoItem,
        search: searchClean.isEmpty ? null : searchClean,
        dataInicio: _dataInicio != null
            ? DateFormatter.formatForApi(_dataInicio)
            : null,
        dataFim: _dataFim != null ? DateFormatter.formatForApi(_dataFim) : null,
      );

      final rawItems = res['results'] as List? ?? const [];
      final parsedItems = rawItems
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final nextCursor = res['next_cursor'] as String?;

      if (!mounted) return;
      setState(() {
        if (append) {
          _glosas = [..._glosas, ...parsedItems];
        } else {
          _glosas = parsedItems;
        }
        _nextCursor = nextCursor;
        _hasMore = nextCursor != null;
        _isLoadingGlosas = false;
      });
    } catch (e) {
      final message = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível carregar as glosas.',
      );
      if (!mounted) return;
      setState(() {
        _isLoadingGlosas = false;
        if (!append) {
          _errorMessage = message;
        }
      });
      if (append) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    }
  }

  void _onFiltersUpdated({bool reloadResumo = false}) {
    setState(() {
      _nextCursor = null;
      _hasMore = false;
      _selectedIds.clear();
    });
    _loadGlosas(append: false);
    if (reloadResumo) {
      _loadResumo();
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 420), () {
      if (mounted) {
        _onFiltersUpdated();
      }
    });
  }

  void _clearAllFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _selectedConvenioId = null;
      _selectedStatus = null;
      _selectedMotivoId = null;
      _selectedTipoItem = null;
      _dataInicio = null;
      _dataFim = null;
      _searchController.clear();
      _nextCursor = null;
      _hasMore = false;
      _selectedIds.clear();
    });
    _reloadAll();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final initial = isStart
        ? (_dataInicio ?? _dataFim ?? now)
        : (_dataFim ?? _dataInicio ?? now);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2018),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: isStart ? 'Data inicial da glosa' : 'Data final da glosa',
    );
    if (picked == null || !mounted) return;

    setState(() {
      if (isStart) {
        _dataInicio = picked;
        if (_dataFim != null && _dataFim!.isBefore(picked)) {
          _dataFim = picked;
        }
      } else {
        _dataFim = picked;
        if (_dataInicio != null && _dataInicio!.isAfter(picked)) {
          _dataInicio = picked;
        }
      }
    });
    _onFiltersUpdated(reloadResumo: true);
  }

  void _toggleSelection(String id, bool selected) {
    if (id.isEmpty) return;
    setState(() {
      if (selected) {
        _selectedIds.add(id);
      } else {
        _selectedIds.remove(id);
      }
    });
  }

  void _selectAllVisible() {
    setState(() {
      for (final g in _glosas) {
        final id = g['id']?.toString() ?? '';
        if (id.isNotEmpty) {
          _selectedIds.add(id);
        }
      }
    });
  }

  Future<void> _openBulkActionDialog(
    String targetStatus,
    AuthState authState,
  ) async {
    if (_selectedIds.isEmpty || !authState.podeEditar) return;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _BulkGlosaActionDialog(
        ids: _selectedIds.toList(),
        targetStatus: targetStatus,
        usuarioId: authState.user?.id,
      ),
    );

    if (result == true && mounted) {
      setState(() => _selectedIds.clear());
      await _reloadAll();
    }
  }

  int get _activeFiltersCount {
    var count = 0;
    if (_selectedConvenioId != null) count++;
    if (_selectedStatus != null && _selectedStatus!.isNotEmpty) count++;
    if (_selectedMotivoId != null && _selectedMotivoId!.isNotEmpty) count++;
    if (_selectedTipoItem != null && _selectedTipoItem!.isNotEmpty) count++;
    if (_searchController.text.trim().isNotEmpty) count++;
    if (_dataInicio != null) count++;
    if (_dataFim != null) count++;
    return count;
  }

  static String? _nonEmpty(dynamic raw) {
    if (raw == null) return null;
    final str = raw.toString().trim();
    return str.isEmpty ? null : str;
  }

  static String? _shortUuid(dynamic raw) {
    final clean = _nonEmpty(raw);
    if (clean == null) return null;
    return clean.length > 8 ? clean.substring(0, 8) : clean;
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final canEdit = authState.podeEditar;

    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        setState(() => _selectedIds.clear());
        _reloadAll();
      }
    });

    ref.listen<int>(pageSizeProvider, (prev, next) {
      if (prev != next) {
        _loadGlosas(append: false);
      }
    });

    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _reloadAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacingLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeaderToolbar(context),
              const SizedBox(height: AppSpacingMd),
              FadeSlideIn(
                child: _buildKpiSection(context),
              ),
              const SizedBox(height: AppSpacingMd),
              FadeSlideIn(
                delay: const Duration(milliseconds: 60),
                child: _buildFilterBar(context),
              ),
              if (canEdit && _selectedIds.isNotEmpty) ...[
                const SizedBox(height: AppSpacingMd),
                FadeSlideIn(
                  child: _buildBulkActionBar(context, authState),
                ),
              ],
              const SizedBox(height: AppSpacingMd),
              if (_errorMessage != null && _glosas.isEmpty && !_isLoadingGlosas)
                _buildErrorState(context, cs)
              else
                FadeSlideIn(
                  delay: const Duration(milliseconds: 110),
                  child: _buildGlosasTable(context, canEdit: canEdit),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderToolbar(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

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
              'Auditoria e Gestão de Glosas',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Acompanhe contestações TISS, interponha recursos e monitore a taxa de recuperação financeira.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        OutlinedButton.icon(
          onPressed: (_isLoadingGlosas || _isLoadingResumo) ? null : _reloadAll,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Atualizar'),
        ),
      ],
    );
  }

  Widget _buildKpiSection(BuildContext context) {
    if (_isLoadingResumo && _resumo == null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final cols = constraints.maxWidth >= 1100
              ? 4
              : (constraints.maxWidth >= 620 ? 2 : 1);
          const spacing = AppSpacingMd;
          final itemWidth =
              (constraints.maxWidth - (spacing * (cols - 1))) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: List.generate(
              4,
              (_) => SizedBox(
                width: itemWidth,
                child: const SkeletonCard(height: 132),
              ),
            ),
          );
        },
      );
    }

    final totalGlosadoDec = CurrencyFormatter.toDecimal(
      _resumo?['valor_total_glosado'] ?? _resumo?['valor_glosado'],
    );
    final totalRecuperadoDec = CurrencyFormatter.toDecimal(
      _resumo?['valor_total_recuperado'] ?? _resumo?['valor_recuperado'],
    );
    final glosaLiquidaDec = totalGlosadoDec - totalRecuperadoDec;
    final totalGlosasCount =
        int.tryParse((_resumo?['total_glosas'] ?? 0).toString()) ?? 0;

    final Decimal percRecuperacaoDec = totalGlosadoDec > Decimal.zero
        ? ((totalRecuperadoDec * Decimal.fromInt(100)) / totalGlosadoDec)
            .toDecimal(scaleOnInfinitePrecision: 2)
        : Decimal.zero;

    final cards = <Widget>[
      AnimatedKpiCard(
        title: 'Total Glosado',
        formattedValue: CurrencyFormatter.format(totalGlosadoDec),
        subtitle: 'Montante contestado no período',
        icon: Icons.report_problem_outlined,
        accentColor: AppColors.statusGlosaAplicada,
      ),
      AnimatedKpiCard(
        title: 'Valor Recuperado',
        formattedValue: CurrencyFormatter.format(totalRecuperadoDec),
        subtitle: 'Recursos deferidos pelas operadoras',
        icon: Icons.published_with_changes_rounded,
        accentColor: context.appColors.success,
      ),
      AnimatedKpiCard(
        title: 'Glosa Líquida',
        formattedValue: CurrencyFormatter.format(glosaLiquidaDec),
        subtitle: 'Saldo pendente ou perda efetiva',
        icon: Icons.account_balance_wallet_outlined,
        accentColor: context.appColors.warning,
      ),
      AnimatedKpiCard(
        title: 'Volume & Recuperação',
        formattedValue: NumberFormatter.formatInteger(totalGlosasCount),
        badgeText:
            '${NumberFormatter.formatPercent(percRecuperacaoDec, decimalDigits: 1)} rec.',
        subtitle: 'Glosas auditadas no recorte',
        icon: Icons.gavel_rounded,
        accentColor: context.colorScheme.primary,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 1100
            ? 4
            : (constraints.maxWidth >= 620 ? 2 : 1);
        const spacing = AppSpacingMd;
        final itemWidth =
            (constraints.maxWidth - (spacing * (cols - 1))) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map((card) => SizedBox(width: itemWidth, child: card))
              .toList(),
        );
      },
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final validConvenioIds = _convenios
        .map((c) => int.tryParse(c['id']?.toString() ?? ''))
        .whereType<int>()
        .toSet();
    final safeConvenioValue = validConvenioIds.contains(_selectedConvenioId)
        ? _selectedConvenioId
        : null;

    final validMotivoIds = _motivos
        .map((m) => m['id']?.toString())
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .toSet();
    final safeMotivoValue =
        (_selectedMotivoId != null && validMotivoIds.contains(_selectedMotivoId))
            ? _selectedMotivoId
            : null;

    return ExpandableFilterBar(
      activeFiltersCount: _activeFiltersCount,
      onClearAll: _clearAllFilters,
      initiallyExpanded: false,
      filters: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: AppSpacingMd,
            runSpacing: AppSpacingMd,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 260, maxWidth: 380),
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  onSubmitted: (_) {
                    _searchDebounce?.cancel();
                    _onFiltersUpdated();
                  },
                  decoration: InputDecoration(
                    labelText: 'Buscar glosa',
                    hintText: 'Código TUSS, descrição, conta, motivo...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            tooltip: 'Limpar busca',
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchDebounce?.cancel();
                              _searchController.clear();
                              _onFiltersUpdated();
                            },
                          )
                        : null,
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Convênio',
                    prefixIcon: Icon(Icons.handshake_outlined, size: 19),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int?>(
                      value: safeConvenioValue,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('Todos os convênios'),
                        ),
                        ..._convenios.map((conv) {
                          final id = int.tryParse(conv['id']?.toString() ?? '');
                          final nome =
                              _nonEmpty(conv['nome']) ?? 'Convênio #${conv['id']}';
                          return DropdownMenuItem<int?>(
                            value: id,
                            child: Text(
                              nome,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setState(() => _selectedConvenioId = val);
                        _onFiltersUpdated(reloadResumo: true);
                      },
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 260, maxWidth: 360),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Motivo de Glosa (TISS)',
                    prefixIcon: Icon(Icons.assignment_late_outlined, size: 19),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String?>(
                      value: safeMotivoValue,
                      isExpanded: true,
                      isDense: true,
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Todos os motivos'),
                        ),
                        ..._motivos.map((m) {
                          final id = m['id']?.toString() ?? '';
                          final cod = _nonEmpty(m['codigo']) ?? '';
                          final desc = _nonEmpty(m['descricao']) ?? '';
                          final label = cod.isNotEmpty && desc.isNotEmpty
                              ? '$cod - $desc'
                              : (cod.isNotEmpty ? cod : desc);
                          return DropdownMenuItem<String?>(
                            value: id,
                            child: Text(
                              label.isEmpty ? 'Motivo #$id' : label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setState(() => _selectedMotivoId = val);
                        _onFiltersUpdated();
                      },
                    ),
                  ),
                ),
              ),
              _DateFilterButton(
                label: 'Data inicial',
                value: _dataInicio,
                onPick: () => _pickDate(isStart: true),
                onClear: _dataInicio == null
                    ? null
                    : () {
                        setState(() => _dataInicio = null);
                        _onFiltersUpdated(reloadResumo: true);
                      },
              ),
              _DateFilterButton(
                label: 'Data final',
                value: _dataFim,
                onPick: () => _pickDate(isStart: false),
                onClear: _dataFim == null
                    ? null
                    : () {
                        setState(() => _dataFim = null);
                        _onFiltersUpdated(reloadResumo: true);
                      },
              ),
            ],
          ),
        ),
        Divider(color: cs.outlineVariant, height: 1),
        SizedBox(
          width: double.infinity,
          child: FilterChipGroup(
            label: 'Status da Glosa',
            multiSelect: false,
            options: _statusOptions,
            selectedValues:
                _selectedStatus != null ? <String>{_selectedStatus!} : const <String>{},
            onChanged: (values) {
              setState(() {
                _selectedStatus = values.isEmpty ? null : values.first;
              });
              _onFiltersUpdated();
            },
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: FilterChipGroup(
            label: 'Tipo de Item',
            multiSelect: false,
            options: _tipoItemOptions,
            selectedValues: _selectedTipoItem != null
                ? <String>{_selectedTipoItem!}
                : const <String>{},
            onChanged: (values) {
              setState(() {
                _selectedTipoItem = values.isEmpty ? null : values.first;
              });
              _onFiltersUpdated();
            },
          ),
        ),
        if (_activeFiltersCount > 0)
          Text(
            'Dica: Os KPIs superiores refletem unidade, convênio e período selecionados.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _buildBulkActionBar(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacingMd,
        vertical: AppSpacingSm + 4,
      ),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.primary.withValues(alpha: 0.45)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacingSm,
        runSpacing: AppSpacingSm,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: cs.primary,
                  borderRadius: BorderRadius.circular(AppRadiusFull),
                ),
                child: Text(
                  '${_selectedIds.length}',
                  style: AppTypography.monetarySmall.copyWith(
                    color: cs.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _selectedIds.length == 1
                    ? 'glosa selecionada'
                    : 'glosas selecionadas',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _selectAllVisible,
                child: const Text('Selecionar todas visíveis'),
              ),
              TextButton(
                onPressed: () => setState(() => _selectedIds.clear()),
                style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
                child: const Text('Limpar'),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _openBulkActionDialog('aceita', authState),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
                label: const Text('Aceitar'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.statusGlosaAceita,
                  side: const BorderSide(color: AppColors.statusGlosaAceita),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _openBulkActionDialog('nao_aceita', authState),
                icon: const Icon(Icons.warning_amber_rounded, size: 17),
                label: const Text('Não Aceitar'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: appColors.warning,
                  side: BorderSide(color: appColors.warning),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: () => _openBulkActionDialog('em_recurso', authState),
                icon: const Icon(Icons.gavel_rounded, size: 17),
                label: const Text('Em Recurso'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.statusEmRecurso,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    _openBulkActionDialog('recuperada_total', authState),
                icon: const Icon(Icons.verified_rounded, size: 17),
                label: const Text('Recuperada Total'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: appColors.success,
                  side: BorderSide(color: appColors.success),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _openBulkActionDialog('encerrada', authState),
                icon: const Icon(Icons.lock_outline_rounded, size: 17),
                label: const Text('Encerrar'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.statusEncerrada,
                  side: const BorderSide(color: AppColors.statusEncerrada),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(BuildContext context, ColorScheme cs) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingXxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: cs.error),
            const SizedBox(height: AppSpacingMd),
            Text(
              'Falha ao carregar glosas',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage ?? 'Verifique sua conexão e tente novamente.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacingMd),
            FilledButton.icon(
              onPressed: _reloadAll,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlosasTable(BuildContext context, {required bool canEdit}) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    final selectedItemsSet = canEdit
        ? _glosas
            .where((g) => _selectedIds.contains(g['id']?.toString() ?? ''))
            .toSet()
        : const <Map<String, dynamic>>{};

    return PaginatedTable<Map<String, dynamic>>(
      minWidth: 1040,
      isLoading: _isLoadingGlosas,
      hasMore: _hasMore,
      onLoadMore: () => _loadGlosas(append: true),
      showCheckboxColumn: canEdit,
      selectedItems: selectedItemsSet,
      onSelectionChanged: canEdit
          ? (item, selected) =>
              _toggleSelection(item['id']?.toString() ?? '', selected)
          : null,
      onRowTap: (item) {
        final id = item['id']?.toString() ?? '';
        if (id.isNotEmpty) {
          context.go('/glosas/$id');
        }
      },
      emptyMessage: 'Nenhuma glosa encontrada',
      emptySubtitle: _activeFiltersCount > 0
          ? 'Ajuste ou limpe os filtros aplicados para visualizar outros registros.'
          : 'Não há glosas registradas para os critérios selecionados.',
      emptyAction: _activeFiltersCount > 0
          ? OutlinedButton.icon(
              onPressed: _clearAllFilters,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: const Text('Limpar filtros'),
            )
          : null,
      columns: const [
        DataColumn(label: Text('Item / Descrição')),
        DataColumn(label: Text('Conta')),
        DataColumn(label: Text('Motivo TISS')),
        DataColumn(label: Text('Glosado'), numeric: true),
        DataColumn(label: Text('Recuperado'), numeric: true),
        DataColumn(label: Text('Glosa Líquida'), numeric: true),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Data Glosa')),
        DataColumn(label: Text('Ações')),
      ],
      data: _glosas,
      rowBuilder: (item, _) {
        final id = item['id']?.toString() ?? '';
        final itemCodigo =
            _nonEmpty(item['item_codigo']) ?? _nonEmpty(item['codigo_item']) ?? '—';
        final itemDescricao = _nonEmpty(item['item_descricao']) ??
            _nonEmpty(item['descricao']) ??
            'Ver detalhes da glosa';
        final contaNumero =
            _nonEmpty(item['conta_numero']) ?? _shortUuid(item['conta']) ?? '—';
        final unidadeNome = _nonEmpty(item['unidade_nome']);

        final codMotivo = _nonEmpty(item['codigo_motivo']) ??
            _nonEmpty(item['motivo_codigo']) ??
            '';
        final descMotivo = _nonEmpty(item['descricao_motivo']) ??
            _nonEmpty(item['motivo_descricao']) ??
            '';
        final motivoTexto = codMotivo.isNotEmpty && descMotivo.isNotEmpty
            ? '$codMotivo - $descMotivo'
            : (codMotivo.isNotEmpty
                ? codMotivo
                : (descMotivo.isNotEmpty ? descMotivo : '—'));

        final valorGlosadoDec =
            CurrencyFormatter.toDecimal(item['valor_glosado']);
        final valorRecuperadoDec =
            CurrencyFormatter.toDecimal(item['valor_recuperado']);
        final glosaLiquidaDec = item['glosa_liquida'] != null
            ? CurrencyFormatter.toDecimal(item['glosa_liquida'])
            : (valorGlosadoDec - valorRecuperadoDec);

        final dataGlosaStr = DateFormatter.format(item['data_glosa']);

        return DataRow(
          key: id.isNotEmpty ? ValueKey<String>(id) : null,
          selected: canEdit && id.isNotEmpty && _selectedIds.contains(id),
          cells: [
            DataCell(
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      itemCodigo,
                      style: AppTypography.code.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      itemDescricao,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            DataCell(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    contaNumero,
                    style: AppTypography.code.copyWith(color: cs.onSurface),
                  ),
                  if (unidadeNome != null)
                    Text(
                      unidadeNome,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            DataCell(
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Tooltip(
                  message: motivoTexto,
                  child: Text(
                    motivoTexto,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorGlosadoDec),
                style: AppTypography.monetary.copyWith(
                  color: AppColors.statusGlosaAplicada,
                ),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorRecuperadoDec),
                style: AppTypography.monetary.copyWith(
                  color: valorRecuperadoDec > Decimal.zero
                      ? appColors.success
                      : cs.onSurfaceVariant,
                ),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(glosaLiquidaDec),
                style: AppTypography.monetary.copyWith(
                  color: glosaLiquidaDec > Decimal.zero
                      ? appColors.warning
                      : appColors.success,
                ),
              ),
            ),
            DataCell(
              GlosaStatusChips.build(item['status']?.toString()),
            ),
            DataCell(
              Text(
                dataGlosaStr.isEmpty ? '—' : dataGlosaStr,
                style: AppTypography.code.copyWith(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            DataCell(
              IconButton(
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                tooltip: 'Analisar glosa',
                onPressed: id.isEmpty ? null : () => context.go('/glosas/$id'),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DateFilterButton extends StatelessWidget {
  final String label;
  final DateTime? value;
  final VoidCallback onPick;
  final VoidCallback? onClear;

  const _DateFilterButton({
    required this.label,
    required this.value,
    required this.onPick,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasDate = value != null;
    final formatted = hasDate ? DateFormatter.format(value) : 'Selecionar';

    return InkWell(
      onTap: onPick,
      borderRadius: BorderRadius.circular(AppRadiusMd),
      child: Container(
        constraints: const BoxConstraints(minWidth: 168),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: hasDate
              ? cs.primaryContainer.withValues(alpha: 0.35)
              : (Theme.of(context).inputDecorationTheme.fillColor ??
                  cs.surfaceContainerLow),
          borderRadius: BorderRadius.circular(AppRadiusMd),
          border: Border.all(
            color: hasDate ? cs.primary : cs.outline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_rounded,
              size: 16,
              color: hasDate ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppTypography.labelSmall.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                Text(
                  formatted,
                  style: AppTypography.code.copyWith(
                    fontSize: 12.5,
                    fontWeight: hasDate ? FontWeight.w600 : FontWeight.w400,
                    color: hasDate ? cs.onSurface : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (onClear != null) ...[
              const SizedBox(width: 6),
              InkWell(
                onTap: onClear,
                borderRadius: BorderRadius.circular(AppRadiusFull),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BulkGlosaActionDialog extends ConsumerStatefulWidget {
  final List<String> ids;
  final String targetStatus;
  final int? usuarioId;

  const _BulkGlosaActionDialog({
    required this.ids,
    required this.targetStatus,
    this.usuarioId,
  });

  @override
  ConsumerState<_BulkGlosaActionDialog> createState() =>
      _BulkGlosaActionDialogState();
}

class _BulkGlosaActionDialogState
    extends ConsumerState<_BulkGlosaActionDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _justificativaController =
      TextEditingController();
  bool _isSubmitting = false;

  bool get _requiresJustificativa =>
      widget.targetStatus == 'aceita' ||
      widget.targetStatus == 'nao_aceita' ||
      widget.targetStatus == 'em_recurso';

  @override
  void dispose() {
    _justificativaController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSubmitting = true);
    try {
      final api = ref.read(apiClientProvider);
      final cleanJustificativa = _justificativaController.text.trim();
      final response = await api.acaoEmLoteGlosas(
        widget.ids,
        widget.targetStatus,
        justificativa: cleanJustificativa.isEmpty ? null : cleanJustificativa,
        usuarioResponsavel: widget.usuarioId,
      );

      if (!mounted) return;
      final msg = response['message']?.toString() ??
          '${widget.ids.length} glosa(s) atualizada(s) com sucesso.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg)),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      final errMsg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível executar a ação em lote.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errMsg)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final statusLabel = GlosaStatusChips.formatStatus(widget.targetStatus);

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.playlist_add_check_circle_outlined, color: cs.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Ação em Lote (${widget.ids.length})',
              style: theme.textTheme.titleLarge,
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 420, maxWidth: 520),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text(
                    'Alterar status de ${widget.ids.length} registro(s) para:',
                    style: theme.textTheme.bodyMedium,
                  ),
                  GlosaStatusChips.build(widget.targetStatus, isSelected: true),
                ],
              ),
              const SizedBox(height: AppSpacingMd),
              TextFormField(
                controller: _justificativaController,
                maxLines: 4,
                enabled: !_isSubmitting,
                decoration: InputDecoration(
                  labelText: _requiresJustificativa
                      ? 'Justificativa técnica / administrativa *'
                      : 'Justificativa / observação (opcional)',
                  hintText: _requiresJustificativa
                      ? 'Fundamente o motivo para marcar como "$statusLabel"...'
                      : 'Observação adicional para registro de auditoria...',
                  alignLabelWithHint: true,
                ),
                validator: (val) {
                  if (_requiresJustificativa &&
                      (val == null || val.trim().isEmpty)) {
                    return 'A justificativa é obrigatória para o status "$statusLabel".';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _isSubmitting ? null : _submit,
          icon: _isSubmitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_rounded, size: 18),
          label: Text(_isSubmitting ? 'Processando...' : 'Confirmar alteração'),
        ),
      ],
    );
  }
}
