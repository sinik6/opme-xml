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

/// Tela executiva de listagem, auditoria financeira e conciliação de Contas Médicas (`SPEC.md`).
class ContasListaScreen extends ConsumerStatefulWidget {
  const ContasListaScreen({super.key});

  @override
  ConsumerState<ContasListaScreen> createState() => _ContasListaScreenState();
}

class _ContasListaScreenState extends ConsumerState<ContasListaScreen> {
  static const List<FilterChipOption> _statusOptions = [
    FilterChipOption(
      value: 'recebida',
      label: 'Recebida',
      icon: Icons.inbox_outlined,
    ),
    FilterChipOption(
      value: 'processada',
      label: 'Processada',
      icon: Icons.fact_check_outlined,
    ),
    FilterChipOption(
      value: 'com_glosa',
      label: 'Com Glosa',
      icon: Icons.warning_amber_rounded,
    ),
    FilterChipOption(
      value: 'em_recurso',
      label: 'Em Recurso',
      icon: Icons.gavel_rounded,
    ),
    FilterChipOption(
      value: 'quitada',
      label: 'Quitada',
      icon: Icons.verified_outlined,
    ),
    FilterChipOption(
      value: 'cancelada',
      label: 'Cancelada',
      icon: Icons.cancel_outlined,
    ),
  ];

  static const Map<String, String> _orderingOptions = {
    '-data_atendimento': 'Atendimento (mais recente)',
    'data_atendimento': 'Atendimento (mais antigo)',
    '-valor_apresentado': 'Maior valor apresentado',
    '-valor_glosado': 'Maior valor glosado',
    '-criado_em': 'Importação (mais recente)',
  };

  List<Map<String, dynamic>> _contas = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _convenios = <Map<String, dynamic>>[];

  bool _isLoading = false;
  bool _isInitialLoading = true;
  String? _errorMessage;
  String? _nextCursor;
  bool _hasMore = false;
  Map<String, dynamic>? _totais;

  int? _selectedConvenioId;
  String? _selectedStatus;
  DateTime? _dataInicio;
  DateTime? _dataFim;
  String _selectedOrdering = '-data_atendimento';

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _loadAuxiliaryFilters();
    _loadContas(append: false);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAuxiliaryFilters() async {
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getConvenios(ativo: true, pageSize: 200);
      final rawList = res['results'] as List? ?? const [];
      final parsed = rawList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (mounted) {
        setState(() => _convenios = parsed);
      }
    } catch (_) {
      // Mantém filtro funcional mesmo se a listagem auxiliar oscilar.
    }
  }

  Future<void> _reloadAll() async {
    _totais = null;
    setState(() {
      _nextCursor = null;
      _hasMore = false;
    });
    await Future.wait<void>([
      _loadAuxiliaryFilters(),
      _loadContas(append: false),
    ]);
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

      // Carrega TODOS os resultados de uma vez (sem paginacao de 50), para que
      // a tabela mostre tudo e os cards KPI reflitam o recorte completo.
      final response = await api.getContas(
        all: true,
        unidadeId: globalUnidadeId,
        convenioId: _selectedConvenioId,
        status: _selectedStatus,
        search: query.isEmpty ? null : query,
        dataInicio:
            _dataInicio != null ? DateFormatter.formatForApi(_dataInicio) : null,
        dataFim: _dataFim != null ? DateFormatter.formatForApi(_dataFim) : null,
        ordering: _selectedOrdering,
      );

      final rawResults = response['results'] as List? ?? const [];
      final parsed = rawResults
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final totais = response['totais'] as Map<String, dynamic>?;

      if (!mounted) return;
      setState(() {
        _contas = append ? <Map<String, dynamic>>[..._contas, ...parsed] : parsed;
        _totais = totais;
        // Com all=true nao ha paginacao: desabilita "carregar mais".
        _nextCursor = null;
        _hasMore = false;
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
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _onFiltersChanged();
      }
    });
  }

  void _clearAllFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _selectedConvenioId = null;
      _selectedStatus = null;
      _dataInicio = null;
      _dataFim = null;
      _selectedOrdering = '-data_atendimento';
      _searchController.clear();
      _nextCursor = null;
      _hasMore = false;
    });
    _loadContas(append: false);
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
      helpText: isStart
          ? 'Data inicial do atendimento'
          : 'Data final do atendimento',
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
    _onFiltersChanged();
  }

  int get _activeFiltersCount {
    var count = 0;
    if (_selectedConvenioId != null) count++;
    if (_selectedStatus != null && _selectedStatus!.isNotEmpty) count++;
    if (_searchController.text.trim().isNotEmpty) count++;
    if (_dataInicio != null) count++;
    if (_dataFim != null) count++;
    if (_selectedOrdering != '-data_atendimento') count++;
    return count;
  }

  static String _formatPacienteRef(dynamic raw) {
    final clean = (raw?.toString() ?? '').trim();
    if (clean.isEmpty) return '—';
    if (clean.length <= 10) return clean;
    return '${clean.substring(0, 10)}…';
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

  static (Color, IconData, String) _resolveContaStatus(
    String? rawStatus,
    BuildContext context,
  ) {
    final normalized = (rawStatus ?? '').trim().toLowerCase();
    final cs = Theme.of(context).colorScheme;
    final ext = context.appColors;

    switch (normalized) {
      case 'recebida':
        return (ext.info, Icons.inbox_outlined, 'Recebida');
      case 'processada':
        return (cs.primary, Icons.fact_check_outlined, 'Processada');
      case 'com_glosa':
        return (
          AppColors.statusGlosaAplicada,
          Icons.warning_amber_rounded,
          'Com Glosa',
        );
      case 'em_recurso':
        return (
          AppColors.statusEmRecurso,
          Icons.gavel_rounded,
          'Em Recurso',
        );
      case 'quitada':
        return (ext.success, Icons.verified_outlined, 'Quitada');
      case 'cancelada':
        return (cs.onSurfaceVariant, Icons.cancel_outlined, 'Cancelada');
      default:
        return (
          cs.onSurfaceVariant,
          Icons.receipt_long_outlined,
          formatSnakeLabelSafe(normalized, emptyFallback: 'Indefinida'),
        );
    }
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
                delay: const Duration(milliseconds: 50),
                child: _buildSearchAndFilters(context),
              ),
              const SizedBox(height: AppSpacingMd),
              if (_errorMessage != null && _contas.isEmpty && !_isLoading)
                _buildErrorState(context, cs)
              else
                FadeSlideIn(
                  delay: const Duration(milliseconds: 100),
                  child: _buildContasTable(context),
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
              TextField(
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
                  suffixIcon: _searchController.text.isNotEmpty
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
              ),
              const SizedBox(height: AppSpacingMd),
              FilterChipGroup(
                label: 'Status da Conta',
                multiSelect: false,
                options: _statusOptions,
                selectedValues: _selectedStatus != null
                    ? <String>{_selectedStatus!}
                    : const <String>{},
                onChanged: (values) {
                  setState(() {
                    _selectedStatus = values.isEmpty ? null : values.first;
                  });
                  _onFiltersChanged();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacingSm + 2),
        ExpandableFilterBar(
          activeFiltersCount: _activeFiltersCount,
          onClearAll: _clearAllFilters,
          filters: [
            SizedBox(
              width: 260,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Convênio / Operadora',
                  prefixIcon: Icon(Icons.handshake_outlined, size: 18),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    value: _convenios.any(
                      (c) => _parseIntId(c['id']) == _selectedConvenioId,
                    )
                        ? _selectedConvenioId
                        : null,
                    isExpanded: true,
                    isDense: true,
                    hint: const Text('Todos os convênios'),
                    items: <DropdownMenuItem<int?>>[
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('Todos os convênios'),
                      ),
                      ..._convenios.map((conv) {
                        final id = _parseIntId(conv['id']);
                        final nome =
                            conv['nome']?.toString() ?? 'Convênio #$id';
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
                      _onFiltersChanged();
                    },
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 210,
              child: _DateFilterField(
                label: 'Atendimento (Início)',
                date: _dataInicio,
                onTap: () => _pickDate(isStart: true),
                onClear: _dataInicio == null
                    ? null
                    : () {
                        setState(() => _dataInicio = null);
                        _onFiltersChanged();
                      },
              ),
            ),
            SizedBox(
              width: 210,
              child: _DateFilterField(
                label: 'Atendimento (Fim)',
                date: _dataFim,
                onTap: () => _pickDate(isStart: false),
                onClear: _dataFim == null
                    ? null
                    : () {
                        setState(() => _dataFim = null);
                        _onFiltersChanged();
                      },
              ),
            ),
            SizedBox(
              width: 240,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Ordenação',
                  prefixIcon: Icon(Icons.swap_vert_rounded, size: 18),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _selectedOrdering,
                    isExpanded: true,
                    isDense: true,
                    items: _orderingOptions.entries
                        .map(
                          (entry) => DropdownMenuItem<String>(
                            value: entry.key,
                            child: Text(
                              entry.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val == null) return;
                      setState(() => _selectedOrdering = val);
                      _onFiltersChanged();
                    },
                  ),
                ),
              ),
            ),
          ],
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
    final ext = context.appColors;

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
        DataColumn(label: Text('Convênio')),
        DataColumn(label: Text('Atendimento')),
        DataColumn(label: Text('Status')),
        DataColumn(label: Text('Apresentado'), numeric: true),
        DataColumn(label: Text('Glosado'), numeric: true),
        DataColumn(label: Text('Recuperado'), numeric: true),
        DataColumn(label: Text('Pago'), numeric: true),
        DataColumn(label: Text('Saldo'), numeric: true),
        DataColumn(label: Text('Ações')),
      ],
      data: _contas,
      rowBuilder: (item, index) {
        final id = (item['id']?.toString() ?? '').trim();
        final numeroConta = (item['numero_conta']?.toString() ?? '').trim();
        final numeroGuia = (item['numero_guia']?.toString() ?? '').trim();
        final contaLabel = numeroConta.isEmpty ? '—' : numeroConta;
        final guiaLabel = numeroGuia.isEmpty ? 'Sem guia' : 'Guia $numeroGuia';
        final pacienteShort = _formatPacienteRef(item['paciente_ref']);

        final unidadeNome = (item['unidade_nome']?.toString() ?? '').trim();
        final convenioNome = (item['convenio_nome']?.toString() ?? '').trim();
        final dataAtend = DateFormatter.format(item['data_atendimento']);

        final statusRaw = item['status_conta']?.toString();
        final (statusColor, statusIcon, statusLabel) =
            _resolveContaStatus(statusRaw, context);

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
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '$guiaLabel • Pac: $pacienteShort',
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
                convenioNome.isEmpty ? 'Particular / Não inf.' : convenioNome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DataCell(
              Text(
                dataAtend.isEmpty ? '—' : dataAtend,
                style: AppTypography.code.copyWith(
                  fontSize: 12,
                  color: cs.onSurface,
                ),
              ),
            ),
            DataCell(
              StatusChip(
                label: item['status_display']?.toString().trim().isNotEmpty ==
                        true
                    ? item['status_display'].toString()
                    : statusLabel,
                backgroundColor: statusColor.withValues(alpha: 0.14),
                textColor: statusColor,
                icon: statusIcon,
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
                      ? ext.success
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
                  fontWeight: FontWeight.w700,
                  color: saldo < Decimal.zero
                      ? cs.error
                      : (saldo == Decimal.zero ? ext.success : ext.warning),
                ),
              ),
            ),
            DataCell(
              IconButton(
                tooltip: 'Abrir detalhes da conta',
                icon: Icon(
                  Icons.chevron_right_rounded,
                  color: cs.primary,
                ),
                onPressed: id.isEmpty ? null : () => context.go('/contas/$id'),
              ),
            ),
          ],
        );
      },
    );
  }

  static int? _parseIntId(dynamic raw) {
    if (raw is int) return raw;
    if (raw == null) return null;
    return int.tryParse(raw.toString());
  }
}

class _DateFilterField extends StatelessWidget {
  final String label;
  final DateTime? date;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _DateFilterField({
    required this.label,
    required this.date,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasDate = date != null;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadiusMd),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.calendar_today_outlined, size: 17),
          suffixIcon: onClear != null
              ? IconButton(
                  tooltip: 'Limpar data',
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: onClear,
                )
              : null,
        ),
        child: Text(
          hasDate ? DateFormatter.format(date) : 'Selecionar',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: hasDate ? cs.onSurface : cs.onSurfaceVariant,
              ),
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}
