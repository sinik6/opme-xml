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
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Tela executiva de listagem, auditoria financeira e conciliação de Contas Médicas (`SPEC.md`).
class ContasListaScreen extends ConsumerStatefulWidget {
  const ContasListaScreen({super.key});

  @override
  ConsumerState<ContasListaScreen> createState() => _ContasListaScreenState();
}

class _ContasListaScreenState extends ConsumerState<ContasListaScreen> {
  List<Map<String, dynamic>> _contas = <Map<String, dynamic>>[];

  bool _isLoading = false;
  bool _isInitialLoading = true;
  String? _errorMessage;
  String? _nextCursor;
  bool _hasMore = false;
  Map<String, dynamic>? _totais;

  int? _selectedConvenioId;
  DateTime? _dataInicio;
  DateTime? _dataFim;
  String _ordering = 'data_atendimento';

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _loadContas(append: false);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reloadAll() async {
    _totais = null;
    setState(() {
      _nextCursor = null;
      _hasMore = false;
    });
    await _loadContas(append: false);
  }

  Future<void> _loadContas({required bool append}) async {
    if (_isLoading) return;
    if (append && (_nextCursor == null || _nextCursor!.isEmpty)) return;

    setState(() {
      _isLoading = true;
      if (!append) {
        _errorMessage = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final globalUnidadeId = ref.read(selectedUnidadeIdProvider);
      final query = _searchController.text.trim();

      // Paginação leve de 50 registros por página (evita travamento ao abrir
      // centenas/milhares de contas em DataTable); `totais` já cobre todo o recorte.
      final response = await api.getContas(
        cursor: append ? _nextCursor : null,
        pageSize: 50,
        unidadeId: globalUnidadeId,
        convenioId: _selectedConvenioId,
        search: query.isEmpty ? null : query,
        dataInicio: _dataInicio != null ? _formatApiDate(_dataInicio!) : null,
        dataFim: _dataFim != null ? _formatApiDate(_dataFim!) : null,
        ordering: _ordering,
      );

      final rawResults = response['results'] as List? ?? const [];
      final parsed = rawResults
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final totais = response['totais'] as Map<String, dynamic>?;
      final nextCursor = response['next_cursor'] as String?;

      if (!mounted) return;
      setState(() {
        _contas = append ? <Map<String, dynamic>>[..._contas, ...parsed] : parsed;
        _totais = totais ?? _totais;
        _nextCursor = nextCursor;
        _hasMore = nextCursor != null && nextCursor.isNotEmpty;
        _isLoading = false;
        _isInitialLoading = false;
      });
    } catch (e) {
      final message = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível carregar as contas médicas.',
      );
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _isInitialLoading = false;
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

  void _onFiltersChanged() {
    setState(() {
      _nextCursor = null;
      _hasMore = false;
    });
    _loadContas(append: false);
  }

  void _onSearchChanged(String _) {
    // Evita `setState` na tela inteira a cada tecla digitada (o botão de limpar
    // escuta apenas `_searchController` via `ValueListenableBuilder`).
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _onFiltersChanged();
      }
    });
  }

  static String _formatApiDate(DateTime d) {
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  static String _formatDisplayDate(DateTime d) {
    final day = d.day.toString().padLeft(2, '0');
    final m = d.month.toString().padLeft(2, '0');
    return '$day/$m/${d.year}';
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final initialRange = (_dataInicio != null && _dataFim != null)
        ? DateTimeRange(start: _dataInicio!, end: _dataFim!)
        : DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: now,
          );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2018, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: initialRange,
      helpText: 'Filtrar por data de atendimento',
      saveText: 'Aplicar',
      cancelText: 'Cancelar',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dataInicio = picked.start;
      _dataFim = picked.end;
    });
    _onFiltersChanged();
  }

  void _applyDatePreset(String preset) {
    final now = DateTime.now();
    switch (preset) {
      case 'all':
        setState(() {
          _dataInicio = null;
          _dataFim = null;
        });
        _onFiltersChanged();
      case '30d':
        setState(() {
          _dataInicio = now.subtract(const Duration(days: 30));
          _dataFim = now;
        });
        _onFiltersChanged();
      case 'month':
        setState(() {
          _dataInicio = DateTime(now.year, now.month, 1);
          _dataFim = now;
        });
        _onFiltersChanged();
      case 'prev_month':
        final prevStart = DateTime(now.year, now.month - 1, 1);
        final prevEnd = DateTime(now.year, now.month, 0);
        setState(() {
          _dataInicio = prevStart;
          _dataFim = prevEnd;
        });
        _onFiltersChanged();
      case 'custom':
        _pickDateRange();
    }
  }

  void _clearAllFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _selectedConvenioId = null;
      _dataInicio = null;
      _dataFim = null;
      _ordering = 'data_atendimento';
      _searchController.clear();
      _nextCursor = null;
      _hasMore = false;
    });
    _loadContas(append: false);
  }

  int get _activeFiltersCount {
    var count = 0;
    if (_selectedConvenioId != null) count++;
    if (_dataInicio != null || _dataFim != null) count++;
    if (_searchController.text.trim().isNotEmpty) count++;
    return count;
  }

  static Decimal _computeSaldo(Map<String, dynamic> item) {
    if (item['saldo'] != null) {
      return CurrencyFormatter.toDecimal(item['saldo']);
    }
    final apresentado = CurrencyFormatter.toDecimal(item['valor_apresentado']);
    final glosado = CurrencyFormatter.toDecimal(item['valor_glosado']);
    final recuperado = CurrencyFormatter.toDecimal(item['valor_recuperado']);
    final pago = CurrencyFormatter.toDecimal(item['valor_pago']);
    return apresentado - glosado + recuperado - pago;
  }

  @override
  Widget build(BuildContext context) {
    // Reage automaticamente ao seletor global de unidade (CONST-012) e pageSize
    ref.watch(selectedUnidadeIdProvider);
    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _onFiltersChanged();
      }
    });
    ref.listen<int>(pageSizeProvider, (prev, next) {
      if (prev != next) {
        _onFiltersChanged();
      }
    });

    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _reloadAll,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppSpacing.pageInsets(context),
          child: StaggeredEntrance(
            children: [
              _buildHeaderToolbar(context),
              const SizedBox(height: AppSpacingMd),
              _buildKpiSection(context),
              const SizedBox(height: AppSpacingMd),
              _buildSearchAndFilters(context),
              const SizedBox(height: AppSpacingMd),
              if (_errorMessage != null && _contas.isEmpty && !_isLoading)
                _buildErrorState(context, cs)
              else
                _buildContasTable(context),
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
              'Contas Médicas e Guias TISS',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Auditoria financeira de faturamento hospitalar, glosas, recursos e conciliação de recebimentos.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: AppSpacingSm,
          runSpacing: AppSpacingSm,
          children: [
            OutlinedButton.icon(
              onPressed: () => context.go('/busca'),
              icon: const Icon(Icons.manage_search_rounded, size: 18),
              label: const Text('Buscar Itens'),
            ),
            FilledButton.tonalIcon(
              onPressed: _isLoading ? null : _reloadAll,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Atualizar'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKpiSection(BuildContext context) {
    if (_isInitialLoading && _contas.isEmpty) {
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

    // Usa os totais agregados pelo backend sobre todo o recorte filtrado
    // (INV-02), nao apenas sobre a pagina carregada. Fallback: recalcula sobre
    // _contas se nao houver totais disponiveis.
    var totalApresentado = Decimal.zero;
    var totalGlosado = Decimal.zero;
    var totalRecuperado = Decimal.zero;
    var totalPago = Decimal.zero;
    int qtdContas = _contas.length;

    if (_totais != null) {
      totalApresentado = CurrencyFormatter.toDecimal(_totais!['total_apresentado']);
      totalGlosado = CurrencyFormatter.toDecimal(_totais!['total_glosado']);
      totalRecuperado = CurrencyFormatter.toDecimal(_totais!['total_recuperado']);
      totalPago = CurrencyFormatter.toDecimal(_totais!['total_pago']);
      qtdContas = CurrencyFormatter.toDecimal(_totais!['qtd_contas'] ?? 0).toBigInt().toInt();
    } else {
      for (final c in _contas) {
        totalApresentado += CurrencyFormatter.toDecimal(c['valor_apresentado']);
        totalGlosado += CurrencyFormatter.toDecimal(c['valor_glosado']);
        totalRecuperado += CurrencyFormatter.toDecimal(c['valor_recuperado']);
        totalPago += CurrencyFormatter.toDecimal(c['valor_pago']);
      }
    }

    final totalSaldo =
        totalApresentado - totalGlosado + totalRecuperado - totalPago;

    final Decimal percGlosa = totalApresentado > Decimal.zero
        ? ((totalGlosado * Decimal.fromInt(100)) / totalApresentado)
            .toDecimal(scaleOnInfinitePrecision: 2)
        : Decimal.zero;

    final Decimal percRecuperado = totalGlosado > Decimal.zero
        ? ((totalRecuperado * Decimal.fromInt(100)) / totalGlosado)
            .toDecimal(scaleOnInfinitePrecision: 2)
        : Decimal.zero;

    final cs = Theme.of(context).colorScheme;
    final ext = context.appColors;

    final cards = <Widget>[
      AnimatedKpiCard(
        title: 'Total Apresentado',
        formattedValue: CurrencyFormatter.format(totalApresentado),
        numericValue: totalApresentado.toDouble(),
        isCurrency: true,
        subtitle: '${NumberFormatter.formatInteger(qtdContas)} conta(s) no recorte',
        icon: Icons.receipt_long_rounded,
        accentColor: cs.primary,
      ),
      AnimatedKpiCard(
        title: 'Total Glosado',
        formattedValue: CurrencyFormatter.format(totalGlosado),
        numericValue: totalGlosado.toDouble(),
        isCurrency: true,
        badgeText: totalApresentado > Decimal.zero
            ? NumberFormatter.formatPercent(percGlosa, decimalDigits: 1)
            : null,
        subtitle: 'Contestações nas contas exibidas',
        icon: Icons.report_problem_outlined,
        accentColor: AppColors.statusGlosaAplicada,
      ),
      AnimatedKpiCard(
        title: 'Valor Recuperado',
        formattedValue: CurrencyFormatter.format(totalRecuperado),
        numericValue: totalRecuperado.toDouble(),
        isCurrency: true,
        badgeText: totalGlosado > Decimal.zero
            ? NumberFormatter.formatPercent(percRecuperado, decimalDigits: 1)
            : null,
        subtitle: 'Reversões deferidas no recorte',
        icon: Icons.published_with_changes_rounded,
        accentColor: ext.success,
      ),
      AnimatedKpiCard(
        title: 'Total Pago',
        formattedValue: CurrencyFormatter.format(totalPago),
        numericValue: totalPago.toDouble(),
        isCurrency: true,
        subtitle: 'Saldo em aberto: ${CurrencyFormatter.format(totalSaldo)}',
        icon: Icons.payments_outlined,
        accentColor: cs.secondary,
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

  Widget _buildSearchAndFilters(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacingMd),
          decoration: BoxDecoration(
            color: theme.cardTheme.color ?? cs.surfaceContainer,
            borderRadius: BorderRadius.circular(AppRadiusLg),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, value, _) {
                  return TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    onSubmitted: (_) {
                      _searchDebounce?.cancel();
                      _onFiltersChanged();
                    },
                    decoration: InputDecoration(
                      labelText: 'Pesquisar conta médica ou guia',
                      hintText:
                          'Digite nº da conta, nº da guia/senha ou referência do paciente...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: value.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpar busca',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _searchDebounce?.cancel();
                                _searchController.clear();
                                _onFiltersChanged();
                              },
                            )
                          : null,
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacingSm + 2),
              Wrap(
                spacing: AppSpacingSm,
                runSpacing: AppSpacingSm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PopupMenuButton<String>(
                    tooltip: 'Filtrar por data de atendimento',
                    onSelected: _applyDatePreset,
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'all', child: Text('Todo o período')),
                      PopupMenuItem(value: '30d', child: Text('Últimos 30 dias')),
                      PopupMenuItem(value: 'month', child: Text('Mês atual')),
                      PopupMenuItem(value: 'prev_month', child: Text('Mês anterior')),
                      PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'custom',
                        child: Row(
                          children: [
                            Icon(Icons.date_range_outlined, size: 16),
                            SizedBox(width: 8),
                            Text('Escolher datas...'),
                          ],
                        ),
                      ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: (_dataInicio != null || _dataFim != null)
                            ? cs.primary.withValues(alpha: 0.08)
                            : cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        border: Border.all(
                          color: (_dataInicio != null || _dataFim != null)
                              ? cs.primary.withValues(alpha: 0.4)
                              : cs.outlineVariant,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 14,
                            color: (_dataInicio != null || _dataFim != null)
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            (_dataInicio != null && _dataFim != null)
                                ? '${_formatDisplayDate(_dataInicio!)} – ${_formatDisplayDate(_dataFim!)}'
                                : 'Período: Todos',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: (_dataInicio != null || _dataFim != null)
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: (_dataInicio != null || _dataFim != null)
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_dataInicio != null || _dataFim != null)
                    IconButton(
                      tooltip: 'Limpar filtro de data',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: cs.onSurfaceVariant,
                      ),
                      onPressed: () => _applyDatePreset('all'),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Ordenação da lista',
                    onSelected: (value) {
                      if (value == _ordering) return;
                      setState(() => _ordering = value);
                      _onFiltersChanged();
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: 'data_atendimento',
                        child: Text('Mais antigas primeiro'),
                      ),
                      PopupMenuItem(
                        value: '-data_atendimento',
                        child: Text('Mais recentes primeiro'),
                      ),
                      PopupMenuItem(
                        value: '-valor_apresentado',
                        child: Text('Maior valor apresentado'),
                      ),
                      PopupMenuItem(
                        value: '-valor_glosado',
                        child: Text('Maior glosa'),
                      ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(AppRadiusMd),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.swap_vert_rounded,
                            size: 15,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            switch (_ordering) {
                              'data_atendimento' => 'Mais antigas primeiro',
                              '-data_atendimento' => 'Mais recentes primeiro',
                              '-valor_apresentado' => 'Maior valor',
                              '-valor_glosado' => 'Maior glosa',
                              _ => 'Ordenar',
                            },
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_activeFiltersCount > 0 ||
                      _ordering != 'data_atendimento')
                    TextButton.icon(
                      onPressed: _clearAllFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                      label: const Text('Limpar filtros'),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState(BuildContext context, ColorScheme cs) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacingXl),
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.error.withValues(alpha: 0.4)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, size: 42, color: cs.error),
          const SizedBox(height: AppSpacingSm),
          Text(
            'Falha ao carregar contas médicas',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _errorMessage ?? 'Erro inesperado de comunicação com o servidor.',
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
    );
  }

  Widget _buildContasTable(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return PaginatedTable<Map<String, dynamic>>(
      minWidth: 1080,
      isLoading: _isLoading,
      hasMore: _hasMore,
      onLoadMore: () => _loadContas(append: true),
      emptyMessage: 'Nenhuma conta médica encontrada',
      emptySubtitle: _activeFiltersCount > 0
          ? 'Ajuste ou limpe os filtros ativos para visualizar outras contas.'
          : 'Importe arquivos XML TISS ou planilhas financeiras para iniciar a auditoria.',
      emptyAction: _activeFiltersCount > 0
          ? OutlinedButton.icon(
              onPressed: _clearAllFilters,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: const Text('Limpar filtros'),
            )
          : null,
      onRowTap: (item) {
        final id = (item['id']?.toString() ?? '').trim();
        if (id.isNotEmpty) {
          context.go('/contas/$id');
        }
      },
      columns: const [
        DataColumn(label: Text('Conta / Guia')),
        DataColumn(label: Text('Unidade')),
        DataColumn(label: Text('Apresentado'), numeric: true),
        DataColumn(label: Text('Glosado'), numeric: true),
        DataColumn(label: Text('Recuperado'), numeric: true),
        DataColumn(label: Text('Pago'), numeric: true),
        DataColumn(label: Text('Saldo'), numeric: true),
        DataColumn(label: Text('')),
      ],
      data: _contas,
      rowBuilder: (item, index) {
        final id = (item['id']?.toString() ?? '').trim();
        final numeroConta = (item['numero_conta']?.toString() ?? '').trim();
        final numeroGuia = (item['numero_guia']?.toString() ?? '').trim();
        final contaLabel = numeroConta.isEmpty ? '—' : numeroConta;
        final guiaLabel = numeroGuia.isEmpty ? '' : 'Guia $numeroGuia';

        final unidadeNome = (item['unidade_nome']?.toString() ?? '').trim();

        final valorApresentado =
            CurrencyFormatter.toDecimal(item['valor_apresentado']);
        final valorGlosado = CurrencyFormatter.toDecimal(item['valor_glosado']);
        final valorRecuperado =
            CurrencyFormatter.toDecimal(item['valor_recuperado']);
        final valorPago = CurrencyFormatter.toDecimal(item['valor_pago']);
        final saldo = _computeSaldo(item);

        return DataRow(
          cells: [
            DataCell(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    contaLabel,
                    style: AppTypography.code.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (guiaLabel.isNotEmpty)
                    Text(
                      guiaLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            DataCell(
              Text(
                unidadeNome.isEmpty ? '—' : unidadeNome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorApresentado),
                style: AppTypography.monetary.copyWith(color: cs.onSurface),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorGlosado),
                style: AppTypography.monetary.copyWith(
                  color: valorGlosado > Decimal.zero
                      ? AppColors.statusGlosaAplicada
                      : cs.onSurfaceVariant,
                ),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorRecuperado),
                style: AppTypography.monetary.copyWith(
                  color: valorRecuperado > Decimal.zero
                      ? context.appColors.success
                      : cs.onSurfaceVariant,
                ),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(valorPago),
                style: AppTypography.monetary.copyWith(color: cs.onSurface),
              ),
            ),
            DataCell(
              Text(
                CurrencyFormatter.format(saldo),
                style: AppTypography.monetary.copyWith(
                  fontWeight: FontWeight.w600,
                  color: saldo == Decimal.zero
                      ? cs.onSurfaceVariant
                      : cs.onSurface,
                ),
              ),
            ),
            DataCell(
              IconButton(
                tooltip: 'Abrir detalhes da conta',
                icon: Icon(
                  Icons.chevron_right_rounded,
                  color: cs.onSurfaceVariant,
                ),
                onPressed: id.isEmpty ? null : () => context.go('/contas/$id'),
              ),
            ),
          ],
        );
      },
    );
  }
}
