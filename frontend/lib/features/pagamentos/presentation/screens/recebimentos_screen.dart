import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Tela de Referência de Recebimentos do Convênio Serpram (`SPEC.md`).
///
/// Exibe sequencialmente as referências/meses pagos (Mês 1, Mês 2, Mês 3...),
/// mostrando apenas a referência, a quantidade/volume pago e a quantidade/valor de glosas
/// de cada referência. Filtros simples: seleção de ano → exibe meses.
class RecebimentosScreen extends ConsumerStatefulWidget {
  const RecebimentosScreen({super.key});

  @override
  ConsumerState<RecebimentosScreen> createState() => _RecebimentosScreenState();
}

class _RecebimentosScreenState extends ConsumerState<RecebimentosScreen> {
  Map<String, dynamic>? _resumo;
  bool _isLoadingResumo = true;

  List<Map<String, dynamic>> _recebimentos = <Map<String, dynamic>>[];
  bool _isLoadingRecebimentos = false;
  String? _errorMessage;
  String? _nextCursor;
  bool _hasMore = false;

  List<Map<String, dynamic>> _convenios = <Map<String, dynamic>>[];

  int? _selectedConvenioId;
  int? _selectedAno;

  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedAno = now.year;
    _loadAuxiliaryConvenios();
    _reloadAll();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAuxiliaryConvenios() async {
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getConvenios(ativo: true, pageSize: 200);
      final raw = res['results'] as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _convenios = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (_) {
      // Mantém filtro opcional de convênio vazio caso falhe silenciosamente.
    }
  }

  Future<void> _reloadAll() async {
    await Future.wait<void>([
      _loadResumo(),
      _loadRecebimentos(append: false),
    ]);
  }

  Future<void> _loadResumo() async {
    if (mounted) {
      setState(() => _isLoadingResumo = true);
    }
    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final data = await api.getRecebimentosResumo(
        unidadeId: unidadeId,
        ano: _selectedAno,
      );
      if (!mounted) return;
      setState(() {
        _resumo = data;
        _isLoadingResumo = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoadingResumo = false);
    }
  }

  Future<void> _loadRecebimentos({required bool append}) async {
    if (_isLoadingRecebimentos) return;
    if (append && (!_hasMore || _nextCursor == null)) return;

    setState(() {
      _isLoadingRecebimentos = true;
      if (!append) {
        _errorMessage = null;
      }
    });

    try {
      final api = ref.read(apiClientProvider);
      final unidadeId = ref.read(selectedUnidadeIdProvider);
      final pageSize = ref.read(pageSizeProvider);
      final searchClean = _searchController.text.trim();

      final res = await api.getRecebimentos(
        cursor: append ? _nextCursor : null,
        pageSize: pageSize,
        unidadeId: unidadeId,
        convenioId: _selectedConvenioId,
        ano: _selectedAno,
        search: searchClean.isEmpty ? null : searchClean,
      );

      final rawList = res['results'] as List? ?? const [];
      final parsed = rawList
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nextCursor = res['next_cursor'] as String?;

      if (!mounted) return;
      setState(() {
        _recebimentos = append
            ? <Map<String, dynamic>>[..._recebimentos, ...parsed]
            : parsed;
        _nextCursor = nextCursor;
        _hasMore = nextCursor != null;
        _isLoadingRecebimentos = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      final msg = ApiClient.extractErrorMessage(
        e,
        fallback: 'Não foi possível carregar os recebimentos.',
      );
      setState(() {
        _isLoadingRecebimentos = false;
        _errorMessage = msg;
      });
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        _loadRecebimentos(append: false);
      }
    });
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    setState(() {
      _selectedConvenioId = null;
      _selectedAno = DateTime.now().year;
      _searchController.clear();
      _nextCursor = null;
      _hasMore = false;
    });
    _loadRecebimentos(append: false);
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final canEdit = authState.podeEditar;

    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _loadRecebimentos(append: false);
      }
    });

    ref.listen<int>(pageSizeProvider, (prev, next) {
      if (prev != next) {
        _loadRecebimentos(append: false);
      }
    });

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
              _buildHeaderToolbar(
                context,
                canEdit: canEdit,
              ),
              const SizedBox(height: AppSpacingMd),
              FadeSlideIn(
                child: _buildKpiSection(context),
              ),
              const SizedBox(height: AppSpacingMd),
              FadeSlideIn(
                delay: const Duration(milliseconds: 60),
                child: _buildFilterBar(context),
              ),
              const SizedBox(height: AppSpacingMd),
              if (_errorMessage != null && _recebimentos.isEmpty && !_isLoadingRecebimentos)
                _buildErrorCard(context, cs: Theme.of(context).colorScheme)
              else
                FadeSlideIn(
                  delay: const Duration(milliseconds: 100),
                  child: _buildRecebimentosList(context, canEdit: false),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderToolbar(
    BuildContext context, {
    required bool canEdit,
  }) {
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
              'Referência de Recebimentos Serpram',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Referência de recebimento do convênio baseada na competência dos dados importados (ex: importei dados do mês 1 → referência 01/2026).',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OutlinedButton.icon(
              onPressed: (_isLoadingRecebimentos || _isLoadingResumo) ? null : _reloadAll,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Atualizar'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildKpiSection(BuildContext context) {
    if (_isLoadingResumo && _resumo == null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final cols = constraints.maxWidth >= 920
              ? 3
              : (constraints.maxWidth >= 600 ? 2 : 1);
          const spacing = AppSpacingMd;
          final width = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: List.generate(
              3,
              (_) => SizedBox(
                width: width,
                child: const SkeletonCard(height: 132),
              ),
            ),
          );
        },
      );
    }

    final valorTotalDec = CurrencyFormatter.toDecimal(_resumo?['valor_total_recebido']);
    final rawTotalCount = _resumo?['total_recebimentos'];
    final totalRecebimentos = rawTotalCount is int
        ? rawTotalCount
        : (int.tryParse(rawTotalCount?.toString() ?? '') ?? _recebimentos.length);

    final Decimal ticketMedioDec = totalRecebimentos > 0
        ? (valorTotalDec / Decimal.fromInt(totalRecebimentos))
            .toDecimal(scaleOnInfinitePrecision: 2)
        : Decimal.zero;

    final cards = <Widget>[
      AnimatedKpiCard(
        title: 'Total Recebido',
        numericValue: valorTotalDec.toDouble(),
        isCurrency: true,
        subtitle: 'Montante recebido do convênio no período',
        icon: Icons.payments_outlined,
        accentColor: context.appColors.success,
      ),
      AnimatedKpiCard(
        title: 'Quantidade de Recebimentos',
        numericValue: totalRecebimentos.toDouble(),
        isInteger: true,
        subtitle: 'Competências/meses com recebimento registrado',
        icon: Icons.receipt_long_outlined,
        accentColor: context.colorScheme.primary,
      ),
      AnimatedKpiCard(
        title: 'Ticket Médio por Recebimento',
        numericValue: ticketMedioDec.toDouble(),
        isCurrency: true,
        badgeText: totalRecebimentos > 0
            ? '${NumberFormatter.formatInteger(totalRecebimentos)} rec.'
            : null,
        subtitle: 'Valor médio por competência recebida',
        icon: Icons.analytics_outlined,
        accentColor: context.colorScheme.secondary,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 920
            ? 3
            : (constraints.maxWidth >= 600 ? 2 : 1);
        const spacing = AppSpacingMd;
        final width = (constraints.maxWidth - (spacing * (cols - 1))) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards.map((c) => SizedBox(width: width, child: c)).toList(),
        );
      },
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final validConvenioIds = _convenios
        .map((c) => int.tryParse(c['id']?.toString() ?? ''))
        .whereType<int>()
        .toSet();
    final safeConvenioValue = validConvenioIds.contains(_selectedConvenioId)
        ? _selectedConvenioId
        : null;

    final anosDisponiveis = List<int>.generate(
      10,
      (i) => DateTime.now().year - i,
    );

    final filterWidgets = <Widget>[
        SizedBox(
          width: 260,
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Ano de Competência',
              prefixIcon: Icon(Icons.calendar_today_outlined, size: 19),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                isExpanded: true,
                isDense: true,
                value: _selectedAno,
                hint: const Text('Todos os anos'),
                items: anosDisponiveis.map((ano) {
                  return DropdownMenuItem<int>(
                    value: ano,
                    child: Text(ano.toString()),
                  );
                }).toList(),
                onChanged: (val) {
                  setState(() {
                    _selectedAno = val;
                    _nextCursor = null;
                    _hasMore = false;
                  });
                  _loadRecebimentos(append: false);
                },
              ),
            ),
          ),
        ),
      ];

      if (_convenios.isNotEmpty) {
        filterWidgets.add(
          SizedBox(
            width: 260,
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
                      final nome = conv['nome']?.toString() ?? 'Convênio #$id';
                      return DropdownMenuItem<int?>(
                        value: id,
                        child: Text(nome, overflow: TextOverflow.ellipsis),
                      );
                    }),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedConvenioId = val);
                    _loadRecebimentos(append: false);
                  },
                ),
              ),
            ),
          ),
        );
      }

      filterWidgets.add(
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 260, maxWidth: 440),
          child: TextField(
            controller: _searchController,
            onChanged: _onSearchChanged,
            onSubmitted: (_) {
              _searchDebounce?.cancel();
              _loadRecebimentos(append: false);
            },
            decoration: InputDecoration(
              labelText: 'Buscar referência, lote ou observação',
              hintText: 'Ex.: LOTE-2026, referência, observação...',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Limpar busca',
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchDebounce?.cancel();
                        _searchController.clear();
                        _loadRecebimentos(append: false);
                      },
                    )
                  : null,
            ),
          ),
        ),
      );

    return ExpandableFilterBar(
      activeFiltersCount: (_selectedConvenioId != null ? 1 : 0) + (_selectedAno != null ? 1 : 0) + (_searchController.text.isNotEmpty ? 1 : 0),
      onClearAll: _clearFilters,
      filters: filterWidgets,
    );
  }

  Widget _buildErrorCard(BuildContext context, {required ColorScheme cs}) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 36, color: cs.error),
            const SizedBox(height: AppSpacingMd),
            Text(
              'Falha ao carregar recebimentos',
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

  Widget _buildRecebimentosList(BuildContext context, {required bool canEdit}) {
    return PaginatedTable<Map<String, dynamic>>(
      minWidth: 960,
      isLoading: _isLoadingRecebimentos,
      hasMore: _hasMore,
      onLoadMore: () => _loadRecebimentos(append: true),
      emptyMessage: 'Nenhum recebimento encontrado',
      emptySubtitle:
          'Importe demonstrativos do Serpram para gerar as referências de recebimento por competência.',
      onRowTap: (item) => _showRecebimentoDetailsDialog(item),
      columns: const [
        DataColumn(label: Text('Competência')),
        DataColumn(label: Text('Referência / Lote')),
        DataColumn(label: Text('Valor Recebido'), numeric: true),
        DataColumn(label: Text('Valor Glosado'), numeric: true),
        DataColumn(label: Text('Data Recebimento')),
        DataColumn(label: Text('Ações')),
      ],
      data: _recebimentos,
      rowBuilder: (item, index) => _buildDataRow(context, item, index),
    );
  }

  DataRow _buildDataRow(BuildContext context, Map<String, dynamic> item, int index) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final competencia = item['competencia']?.toString() ?? '';
    final referenciaLote = item['referencia_lote']?.toString() ?? '';
    final valorRecebido = CurrencyFormatter.format(item['valor_recebido']);
    final valorGlosado = CurrencyFormatter.format(item['valor_glosado']);
    final dataRecebimento = DateFormatter.format(item['data_recebimento']);
    final observacao = item['observacao']?.toString() ?? '';
    final glosaColor = cs.error;

    return DataRow(
      cells: [
        DataCell(
          Text(
            competencia.isEmpty ? '—' : competencia,
            style: AppTypography.code.copyWith(
              fontWeight: FontWeight.w600,
              color: cs.primary,
            ),
          ),
        ),
        DataCell(
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Text(
              referenciaLote.isEmpty ? '—' : referenciaLote,
              style: theme.textTheme.bodyMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        DataCell(
          Text(
            valorRecebido,
            style: AppTypography.monetary.copyWith(
              color: context.appColors.success,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        DataCell(
          Text(
            valorGlosado,
            style: AppTypography.monetary.copyWith(
              color: glosaColor,
            ),
          ),
        ),
        DataCell(
          Text(
            dataRecebimento.isEmpty ? '—' : dataRecebimento,
            style: AppTypography.code.copyWith(
              fontSize: 12,
              color: cs.onSurface,
            ),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (observacao.isNotEmpty)
                Tooltip(
                  message: observacao,
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              IconButton(
                tooltip: 'Ver detalhes',
                icon: const Icon(Icons.visibility_outlined, size: 18),
                onPressed: () => _showRecebimentoDetailsDialog(item),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showRecebimentoDetailsDialog(Map<String, dynamic> item) async {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final competencia = item['competencia']?.toString() ?? '';
    final referenciaLote = item['referencia_lote']?.toString() ?? '';
    final valorRecebido = CurrencyFormatter.format(item['valor_recebido']);
    final valorGlosado = CurrencyFormatter.format(item['valor_glosado']);
    final dataRecebimento = DateFormatter.format(item['data_recebimento']);
    final observacao = item['observacao']?.toString() ?? 'Sem observações registradas.';
    final unidadeNome = item['unidade_nome']?.toString() ?? '—';
    final convenioNome = item['convenio_nome']?.toString() ?? '—';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.receipt_long_rounded, color: cs.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Detalhes do Recebimento',
                style: theme.textTheme.titleLarge,
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacingMd),
                decoration: BoxDecoration(
                  color: ctx.appColors.successContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                  border: Border.all(
                    color: ctx.appColors.success.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Valor Recebido',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: ctx.appColors.onSuccessContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      valorRecebido,
                      style: AppTypography.monetaryHero.copyWith(
                        color: ctx.appColors.success,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacingMd),
              _ModalInfoRow(
                label: 'Competência',
                value: competencia.isEmpty ? '—' : competencia,
                mono: true,
              ),
              _ModalInfoRow(label: 'Referência / Lote', value: referenciaLote.isEmpty ? '—' : referenciaLote, mono: true),
              _ModalInfoRow(
                label: 'Valor Glosado',
                value: valorGlosado,
                mono: true,
              ),
              _ModalInfoRow(label: 'Data do Recebimento', value: dataRecebimento.isEmpty ? '—' : dataRecebimento, mono: true),
              _ModalInfoRow(label: 'Unidade', value: unidadeNome),
              _ModalInfoRow(label: 'Convênio', value: convenioNome),
              const SizedBox(height: AppSpacingSm),
              Text(
                'Observações',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacingSm + 2),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(AppRadiusSm),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Text(observacao, style: theme.textTheme.bodySmall),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }
}

class _ModalInfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;

  const _ModalInfoRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: mono
                  ? AppTypography.monetary.copyWith(color: cs.onSurface)
                  : theme.textTheme.bodyMedium?.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}