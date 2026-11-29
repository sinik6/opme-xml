import 'dart:async';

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

/// Listagem cursor-paginada de lotes de importação XLSX e XML TISS (`SPEC.md` 3.2, 3.3).
class ImportacoesListaScreen extends ConsumerStatefulWidget {
  const ImportacoesListaScreen({super.key});

  @override
  ConsumerState<ImportacoesListaScreen> createState() =>
      _ImportacoesListaScreenState();
}

class _ImportacoesListaScreenState
    extends ConsumerState<ImportacoesListaScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;

  List<Map<String, dynamic>> _importacoes = const [];
  List<Map<String, dynamic>> _convenios = const [];

  bool _isLoading = true;
  bool _hasMore = false;
  String? _nextCursor;
  String? _errorMessage;

  String? _selectedStatus;
  String? _selectedTipoArquivo;
  int? _selectedConvenioId;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadConvenios();
      _loadImportacoes();
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadConvenios() async {
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getConvenios(ativo: true);
      final raw = res['results'] as List? ?? const [];
      if (!mounted) return;
      setState(() {
        _convenios = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (_) {
      // Mantém filtro de convênio vazio caso falhe silenciosamente.
    }
  }

  Future<void> _loadImportacoes({
    bool append = false,
    int? unidadeOverride,
    bool useUnidadeOverride = false,
  }) async {
    if (!mounted) return;
    if (append && (_isLoading || !_hasMore || _nextCursor == null)) return;

    setState(() {
      _isLoading = true;
      if (!append) _errorMessage = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final pageSize = ref.read(pageSizeProvider);
      final unidadeId = useUnidadeOverride
          ? unidadeOverride
          : ref.read(selectedUnidadeIdProvider);

      final response = await api.getImportacoes(
        cursor: append ? _nextCursor : null,
        pageSize: pageSize,
        unidadeId: unidadeId,
        convenioId: _selectedConvenioId,
        status: _selectedStatus,
        tipoArquivo: _selectedTipoArquivo,
        search: _searchController.text.trim(),
      );

      if (!mounted) return;
      final rawList = response['results'] as List? ?? const [];
      final rows = rawList
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      final nextCursor = response['next_cursor'] as String?;

      setState(() {
        _importacoes = append ? [..._importacoes, ...rows] : rows;
        _nextCursor = nextCursor;
        _hasMore = nextCursor != null && nextCursor.isNotEmpty;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar o histórico de importações.',
        );
      });
    }
  }

  void _resetAndLoad() {
    setState(() {
      _nextCursor = null;
      _hasMore = false;
    });
    _loadImportacoes(append: false);
  }

  void _onSearchChanged(String _) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 350), _resetAndLoad);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        setState(() {
          _nextCursor = null;
          _hasMore = false;
        });
        _loadImportacoes(
          append: false,
          unidadeOverride: next,
          useUnidadeOverride: true,
        );
      }
    });

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;
    final authState = ref.watch(authProvider);

    final activeFilterCount = [
      if (_selectedStatus != null) 1,
      if (_selectedTipoArquivo != null) 1,
      if (_selectedConvenioId != null) 1,
      if (_searchController.text.trim().isNotEmpty) 1,
    ].length;

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Entrada suave das seções superiores (AC-02) — a tabela entra via
            // linhas animadas do PaginatedTable.
            FadeSlideIn(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
            // Cabeçalho interno
            Wrap(
              spacing: AppSpacingMd,
              runSpacing: AppSpacingSm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lotes de Importação & Conferência Matemática',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Clique em qualquer lote para inspecionar conferência, erros de linha e itens importados.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    IconButton.outlined(
                      tooltip: 'Atualizar lista',
                      onPressed: _isLoading ? null : _resetAndLoad,
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/mapeamentos'),
                      icon: const Icon(Icons.account_tree_outlined, size: 18),
                      label: const Text('Perfis de Mapeamento'),
                    ),
                    if (authState.podeImportar)
                      PopupMenuButton<String>(
                        tooltip: 'Nova Importação',
                        onSelected: (value) {
                          if (value == 'xlsx') {
                            context.go('/importar?tipo=xlsx');
                          } else if (value == 'xml') {
                            context.go('/importar?tipo=xml');
                          }
                        },
                        itemBuilder: (ctx) => [
                          const PopupMenuItem<String>(
                            value: 'xlsx',
                            child: Row(
                              children: [
                                Icon(Icons.table_chart_outlined, size: 18),
                                SizedBox(width: 10),
                                Text('Planilha XLSX'),
                              ],
                            ),
                          ),
                          const PopupMenuItem<String>(
                            value: 'xml',
                            child: Row(
                              children: [
                                Icon(Icons.code_outlined, size: 18),
                                SizedBox(width: 10),
                                Text('XML TISS'),
                              ],
                            ),
                          ),
                        ],
                        child: FilledButton.icon(
                          onPressed: null,
                          icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                          label: const Text('Nova Importação'),
                        ),
                      ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: AppSpacingMd),

            // Barra de busca rápida + filtros expansíveis
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    onSubmitted: (_) => _resetAndLoad(),
                    decoration: InputDecoration(
                      hintText:
                          'Pesquisar por nome original do arquivo ou hash SHA-256...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpar busca',
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                _resetAndLoad();
                              },
                            )
                          : null,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: AppSpacingSm + 4),

            ExpandableFilterBar(
              activeFiltersCount: activeFilterCount,
              onClearAll: () {
                setState(() {
                  _selectedStatus = null;
                  _selectedTipoArquivo = null;
                  _selectedConvenioId = null;
                  _searchController.clear();
                });
                _resetAndLoad();
              },
              filters: [
                FilterChipGroup(
                  label: 'Status do Processamento',
                  multiSelect: false,
                  options: const [
                    FilterChipOption(value: 'recebido', label: 'Recebido'),
                    FilterChipOption(
                      value: 'processando',
                      label: 'Processando',
                    ),
                    FilterChipOption(value: 'concluido', label: 'Concluído'),
                    FilterChipOption(
                      value: 'concluido_com_erros',
                      label: 'Concluído c/ Alertas',
                    ),
                    FilterChipOption(value: 'falhou', label: 'Falhou'),
                  ],
                  selectedValues:
                      _selectedStatus != null ? {_selectedStatus!} : const {},
                  onChanged: (values) {
                    setState(
                      () =>
                          _selectedStatus = values.isEmpty ? null : values.first,
                    );
                    _resetAndLoad();
                  },
                ),
                FilterChipGroup(
                  label: 'Formato',
                  multiSelect: false,
                  options: const [
                    FilterChipOption(value: 'xlsx', label: 'Planilha XLSX'),
                    FilterChipOption(value: 'xml', label: 'Demonstrativo XML'),
                  ],
                  selectedValues: _selectedTipoArquivo != null
                      ? {_selectedTipoArquivo!}
                      : const {},
                  onChanged: (values) {
                    setState(
                      () => _selectedTipoArquivo =
                          values.isEmpty ? null : values.first,
                    );
                    _resetAndLoad();
                  },
                ),
                if (_convenios.isNotEmpty)
                  SizedBox(
                    width: 260,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Convênio',
                        isDense: true,
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int?>(
                          value: _convenios.any(
                                  (c) => c['id'] == _selectedConvenioId)
                              ? _selectedConvenioId
                              : null,
                          isExpanded: true,
                          isDense: true,
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('Todos os convênios'),
                            ),
                            ..._convenios.map((c) {
                              final rawId = c['id'];
                              final id = rawId is int
                                  ? rawId
                                  : int.tryParse(rawId?.toString() ?? '');
                              return DropdownMenuItem<int?>(
                                value: id,
                                child: Text(
                                  c['nome']?.toString() ?? 'Convênio',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                          ],
                          onChanged: (val) {
                            setState(() => _selectedConvenioId = val);
                            _resetAndLoad();
                          },
                        ),
                      ),
                    ),
                  ),
              ],
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: AppSpacingMd),
              Container(
                padding: const EdgeInsets.all(AppSpacingMd),
                decoration: BoxDecoration(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(AppRadiusMd),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded, color: cs.error),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _resetAndLoad,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            ],
              ],
              ),
            ),

            const SizedBox(height: AppSpacingMd),

            // Tabela cursor-paginada clicável
            Expanded(
              child: PaginatedTable<Map<String, dynamic>>(
                minWidth: 980,
                isLoading: _isLoading,
                hasMore: _hasMore,
                onLoadMore: () => _loadImportacoes(append: true),
                onRowTap: (item) {
                  final id = item['id']?.toString();
                  if (id != null && id.isNotEmpty) {
                    context.go('/importacoes/$id');
                  }
                },
                emptyMessage: 'Nenhuma importação encontrada',
                emptySubtitle:
                    'Ajuste os filtros aplicados ou envie um novo arquivo XLSX / XML TISS.',
                emptyAction: authState.podeImportar
                    ? FilledButton.icon(
                        onPressed: () => context.go('/importar'),
                        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                        label: const Text('Importar Primeiro Arquivo'),
                      )
                    : null,
                columns: const [
                  DataColumn(label: Text('Arquivo')),
                  DataColumn(label: Text('Unidade / Convênio')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Linhas (OK / Total)'), numeric: true),
                  DataColumn(label: Text('Valor Processado'), numeric: true),
                  DataColumn(label: Text('Valor Glosa'), numeric: true),
                  DataColumn(label: Text('Enviado em')),
                  DataColumn(label: Text('Ação')),
                ],
                data: _importacoes,
                rowBuilder: (item, _) {
                  final id = item['id']?.toString() ?? '';
                  final nome = item['nome_original']?.toString() ?? '—';
                  final tipo =
                      (item['tipo_arquivo']?.toString() ?? 'xlsx').toUpperCase();
                  final status = item['status']?.toString() ?? '';
                  final linhasOk = item['linhas_ok'] ?? 0;
                  final totalLinhas = item['total_linhas'] ?? 0;
                  final linhasErro =
                      int.tryParse(item['linhas_erro']?.toString() ?? '0') ?? 0;
                  final isReimport = item['reimportacao_de'] != null;

                  return DataRow(
                    cells: [
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 270),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.primaryContainer,
                                  borderRadius:
                                      BorderRadius.circular(AppRadiusSm),
                                ),
                                child: Text(
                                  tipo,
                                  style: AppTypography.labelSmall.copyWith(
                                    color: cs.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      nome,
                                      style:
                                          theme.textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    if (isReimport)
                                      Text(
                                        'Reimportação autorizada',
                                        style:
                                            theme.textTheme.labelSmall?.copyWith(
                                          color: appColors.info,
                                          fontSize: 10.5,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['unidade_nome']?.toString() ?? '—',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (item['convenio_nome'] != null &&
                                item['convenio_nome'].toString().isNotEmpty)
                              Text(
                                item['convenio_nome'].toString(),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      DataCell(_buildImportacaoBadge(status)),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$linhasOk / $totalLinhas',
                              style: AppTypography.monetarySmall.copyWith(
                                color: cs.onSurface,
                              ),
                            ),
                            if (linhasErro > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.errorContainer,
                                  borderRadius:
                                      BorderRadius.circular(AppRadiusFull),
                                ),
                                child: Text(
                                  '$linhasErro erro(s)',
                                  style: AppTypography.labelSmall.copyWith(
                                    color: cs.error,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      DataCell(
                        Text(
                          CurrencyFormatter.format(
                            item['soma_valor_processado'],
                          ),
                          style: AppTypography.monetarySmall.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          CurrencyFormatter.format(item['soma_valor_glosa']),
                          style: AppTypography.monetarySmall.copyWith(
                            color: AppColors.statusGlosaAplicada,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          DateFormatter.formatDateTime(item['criado_em']),
                          style: AppTypography.monetarySmall.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      DataCell(
                        IconButton(
                          tooltip: 'Abrir conferência detalhada',
                          icon: Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: cs.primary,
                          ),
                          onPressed: id.isEmpty
                              ? null
                              : () => context.go('/importacoes/$id'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImportacaoBadge(String rawStatus) {
    final normalized = rawStatus.trim().toLowerCase();
    if (normalized == 'falhou') {
      return StatusChip(
        label: 'Falhou',
        backgroundColor: AppColors.error.withValues(alpha: 0.14),
        textColor: AppColors.error,
        icon: Icons.error_outline_rounded,
      );
    }
    return ImportacaoStatusChips.build(normalized);
  }
}
