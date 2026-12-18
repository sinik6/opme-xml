import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/core/utils/web_download.dart';
import 'package:opme_frontend/features/relatorios/domain/entities/relatorio_exportacao.dart';
import 'package:opme_frontend/features/relatorios/presentation/screens/relatorios_screen.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';
import 'package:opme_frontend/shared/widgets/filter_chips.dart';
import 'package:opme_frontend/shared/widgets/paginated_table.dart';

/// Provider de histórico que utiliza exclusivamente `RelatorioFilterKey` imutável (`EC-05`).
final historicoRelatoriosProvider =
    FutureProvider.family<PaginatedRelatorios, RelatorioFilterKey>(
        (ref, key) async {
  return ref.watch(relatoriosListProvider(key).future);
});

class RelatoriosHistoricoScreen extends ConsumerStatefulWidget {
  const RelatoriosHistoricoScreen({super.key});

  @override
  ConsumerState<RelatoriosHistoricoScreen> createState() =>
      _RelatoriosHistoricoScreenState();
}

class _RelatoriosHistoricoScreenState
    extends ConsumerState<RelatoriosHistoricoScreen> {
  RelatorioTipo? _filterTipo;
  RelatorioFormato? _filterFormato;
  RelatorioStatus? _filterStatus;
  int? _filterUnidadeId;

  List<RelatorioExportacao> _items = const [];
  String? _nextCursor;
  bool _isLoading = true;
  String? _errorMessage;
  String? _downloadingId;
  String? _previewLoadingId;

  @override
  void initState() {
    super.initState();
    _filterUnidadeId = ref.read(selectedUnidadeIdProvider);
    Future.microtask(_loadRelatorios);
  }

  Future<void> _loadRelatorios({bool append = false}) async {
    if (!mounted) return;
    if (append && (_nextCursor == null || _isLoading)) return;

    setState(() {
      _isLoading = true;
      if (!append) _errorMessage = null;
    });

    final pageSize = ref.read(pageSizeProvider);
    final repo = ref.read(relatorioRepositoryProvider);
    final result = await repo.listarRelatoriosPaginado(
      cursor: append ? _nextCursor : null,
      pageSize: pageSize,
      tipo: _filterTipo,
      formato: _filterFormato,
      status: _filterStatus,
      unidadeId: _filterUnidadeId,
    );

    if (!mounted) return;

    result.fold(
      (error) {
        setState(() {
          _isLoading = false;
          _errorMessage = error;
        });
      },
      (page) {
        setState(() {
          _items = append ? [..._items, ...page.items] : page.items;
          _nextCursor = page.nextCursor;
          _isLoading = false;
          _errorMessage = null;
        });
      },
    );
  }

  void _applyFilterChange(VoidCallback mutator) {
    setState(() {
      mutator();
      _nextCursor = null;
    });
    _loadRelatorios();
  }

  Future<void> _downloadRelatorio(RelatorioExportacao relatorio) async {
    if (_downloadingId != null) return;
    setState(() => _downloadingId = relatorio.id);

    try {
      final repo = ref.read(relatorioRepositoryProvider);
      final result = await repo.downloadRelatorioArquivo(relatorio);
      if (!mounted) return;

      await result.fold(
        (error) async {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Erro ao baixar relatório: $error'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        },
        (file) async {
          await triggerBrowserDownload(
            bytes: file.bytes,
            fileName: file.fileName,
            mimeType: file.mimeType,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Download iniciado: ${file.fileName}'),
              ),
            );
          }
        },
      );
    } finally {
      if (mounted) {
        setState(() => _downloadingId = null);
      }
    }
  }

  Future<void> _showPreview(RelatorioExportacao relatorio) async {
    if (_previewLoadingId != null) return;
    setState(() => _previewLoadingId = relatorio.id);

    try {
      final repo = ref.read(relatorioRepositoryProvider);
      final result = await repo.previewRelatorio(relatorio.id);
      if (!mounted) return;

      result.fold(
        (error) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Erro ao carregar pré-visualização: $error'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        },
        (preview) {
          _openPreviewDialog(relatorio, preview);
        },
      );
    } finally {
      if (mounted) {
        setState(() => _previewLoadingId = null);
      }
    }
  }

  void _openPreviewDialog(
    RelatorioExportacao relatorio,
    RelatorioPreview preview,
  ) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final keys = preview.preview.isNotEmpty
        ? preview.preview.first.keys.toList()
        : const <String>[];

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(AppSpacingXl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100, maxHeight: 680),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacingLg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Prévia: ${relatorio.tipoDisplay}',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Exibindo até 100 linhas · Total estimado: ${NumberFormatter.formatInteger(preview.totalEstimado)} registro(s)',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (relatorio.isConcluido && relatorio.arquivo != null)
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _downloadRelatorio(relatorio);
                        },
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: Text('Baixar .${relatorio.extensaoArquivo}'),
                      ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                      tooltip: 'Fechar',
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacingMd),
                const Divider(),
                Expanded(
                  child: preview.preview.isEmpty
                      ? Center(
                          child: Text(
                            'Nenhum registro retornado para os filtros deste relatório.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          scrollDirection: Axis.vertical,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: keys
                                  .map(
                                    (k) => DataColumn(
                                      label: Text(
                                        formatSnakeLabelSafe(k),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              rows: preview.preview.map((row) {
                                return DataRow(
                                  cells: keys.map((k) {
                                    final rawVal = row[k];
                                    return DataCell(
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 260,
                                        ),
                                        child: Text(
                                          _formatPreviewCell(k, rawVal),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatPreviewCell(String key, dynamic value) {
    if (value == null) return '—';
    final str = value.toString();
    if (str.isEmpty) return '—';
    if (key.contains('valor_') || key == 'total' || key == 'recuperado') {
      return CurrencyFormatter.format(value);
    }
    if (key.contains('data_') || key.endsWith('_em')) {
      final formatted = DateFormatter.format(str);
      if (formatted.isNotEmpty) return formatted;
    }
    return str;
  }

  int get _activeFiltersCount {
    var count = 0;
    if (_filterTipo != null) count++;
    if (_filterFormato != null) count++;
    if (_filterStatus != null) count++;
    if (_filterUnidadeId != null) count++;
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _applyFilterChange(() => _filterUnidadeId = next);
      }
    });

    final unidades =
        ref.watch(unidadesDisponiveisProvider).valueOrNull ?? const [];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: AppSpacing.pageInsets(context, bottom: AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabeçalho
            FadeSlideIn(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacingMd,
                runSpacing: AppSpacingSm,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.outlined(
                        onPressed: () => context.go('/relatorios'),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        tooltip: 'Voltar para Central de Relatórios',
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Histórico de Exportações',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Acompanhe o processamento assíncrono e baixe arquivos PDF, XLSX e CSV.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _isLoading ? null : () => _loadRelatorios(),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Atualizar'),
                      ),
                      const SizedBox(width: AppSpacingSm),
                      FilledButton.icon(
                        onPressed: () => context.go('/relatorios'),
                        icon: const Icon(Icons.add_chart_rounded, size: 18),
                        label: const Text('Novo Relatório'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: AppSpacingMd),

            // Barra de Filtros Expansível
            ExpandableFilterBar(
              initiallyExpanded: true,
              activeFiltersCount: _activeFiltersCount,
              onClearAll: () {
                _applyFilterChange(() {
                  _filterTipo = null;
                  _filterFormato = null;
                  _filterStatus = null;
                  _filterUnidadeId = ref.read(selectedUnidadeIdProvider);
                });
              },
              filters: [
                SizedBox(
                  width: 240,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Tipo de Relatório',
                      prefixIcon: Icon(Icons.assessment_outlined),
                      isDense: true,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<RelatorioTipo?>(
                        isExpanded: true,
                        isDense: true,
                        value: _filterTipo,
                        items: [
                          const DropdownMenuItem<RelatorioTipo?>(
                            value: null,
                            child: Text('Todos os tipos'),
                          ),
                          ...RelatorioTipo.values.map(
                            (t) => DropdownMenuItem<RelatorioTipo?>(
                              value: t,
                              child: Text(
                                t.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            _applyFilterChange(() => _filterTipo = v),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Formato',
                      prefixIcon: Icon(Icons.insert_drive_file_outlined),
                      isDense: true,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<RelatorioFormato?>(
                        isExpanded: true,
                        isDense: true,
                        value: _filterFormato,
                        items: [
                          const DropdownMenuItem<RelatorioFormato?>(
                            value: null,
                            child: Text('Todos'),
                          ),
                          ...RelatorioFormato.values.map(
                            (f) => DropdownMenuItem<RelatorioFormato?>(
                              value: f,
                              child: Text(f.value.toUpperCase()),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            _applyFilterChange(() => _filterFormato = v),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Status',
                      prefixIcon: Icon(Icons.flag_outlined),
                      isDense: true,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<RelatorioStatus?>(
                        isExpanded: true,
                        isDense: true,
                        value: _filterStatus,
                        items: [
                          const DropdownMenuItem<RelatorioStatus?>(
                            value: null,
                            child: Text('Todos'),
                          ),
                          ...RelatorioStatus.values.map(
                            (s) => DropdownMenuItem<RelatorioStatus?>(
                              value: s,
                              child: Text(s.label),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            _applyFilterChange(() => _filterStatus = v),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Unidade Hospitalar',
                      prefixIcon: Icon(Icons.local_hospital_outlined),
                      isDense: true,
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int?>(
                        isExpanded: true,
                        isDense: true,
                        value: unidades.any((u) => u.id == _filterUnidadeId)
                            ? _filterUnidadeId
                            : null,
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Todas acessíveis'),
                          ),
                          ...unidades.map(
                            (u) => DropdownMenuItem<int?>(
                              value: u.id,
                              child: Text(
                                u.nome,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            _applyFilterChange(() => _filterUnidadeId = v),
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: AppSpacingMd),

            // Tabela Paginada ou Erro
            Expanded(
              child: _errorMessage != null && _items.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            size: 56,
                            color: cs.error,
                          ),
                          const SizedBox(height: AppSpacingMd),
                          Text(
                            'Não foi possível carregar o histórico',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _errorMessage!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpacingMd),
                          FilledButton.icon(
                            onPressed: () => _loadRelatorios(),
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    )
                  : PaginatedTable<RelatorioExportacao>(
                      minWidth: 960,
                      columns: const [
                        DataColumn(label: Text('Relatório')),
                        DataColumn(label: Text('Formato')),
                        DataColumn(label: Text('Unidade')),
                        DataColumn(label: Text('Status')),
                        DataColumn(label: Text('Registros'), numeric: true),
                        DataColumn(label: Text('Solicitado em')),
                        DataColumn(label: Text('Concluído em')),
                        DataColumn(label: Text('Ações')),
                      ],
                      data: _items,
                      isLoading: _isLoading,
                      hasMore: _nextCursor != null,
                      onLoadMore: () => _loadRelatorios(append: true),
                      emptyMessage: 'Nenhuma exportação encontrada',
                      emptySubtitle:
                          'Solicite um novo relatório em PDF, XLSX ou CSV na Central de Relatórios.',
                      emptyAction: FilledButton.icon(
                        onPressed: () => context.go('/relatorios'),
                        icon: const Icon(Icons.add_chart_rounded, size: 18),
                        label: const Text('Configurar Relatório'),
                      ),
                      rowBuilder: (relatorio, index) {
                        return DataRow(
                          cells: [
                            DataCell(
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    relatorio.tipoDisplay,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (relatorio.solicitadoPorNome != null &&
                                      relatorio.solicitadoPorNome!.isNotEmpty)
                                    Text(
                                      'Por ${relatorio.solicitadoPorNome}',
                                      style: theme.textTheme.labelSmall,
                                    ),
                                ],
                              ),
                            ),
                            DataCell(_buildFormatoBadge(context, relatorio)),
                            DataCell(
                              Text(relatorio.unidadeNome ?? '—'),
                            ),
                            DataCell(_buildStatusBadge(context, relatorio)),
                            DataCell(
                              Text(
                                NumberFormatter.formatInteger(
                                  relatorio.totalRegistros,
                                ),
                                style: AppTypography.monetary,
                              ),
                            ),
                            DataCell(
                              Text(
                                DateFormatter.formatDateTime(
                                  relatorio.criadoEm,
                                ),
                                style: AppTypography.code,
                              ),
                            ),
                            DataCell(
                              Text(
                                relatorio.concluidoEm != null
                                    ? DateFormatter.formatDateTime(
                                        relatorio.concluidoEm,
                                      )
                                    : '—',
                                style: AppTypography.code,
                              ),
                            ),
                            DataCell(
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (relatorio.isConcluido &&
                                      relatorio.arquivo != null)
                                    IconButton(
                                      tooltip:
                                          'Baixar .${relatorio.extensaoArquivo.toUpperCase()}',
                                      onPressed: _downloadingId == relatorio.id
                                          ? null
                                          : () => _downloadRelatorio(relatorio),
                                      icon: _downloadingId == relatorio.id
                                          ? const SizedBox(
                                              width: 18,
                                              height: 18,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Icon(
                                              Icons.download_rounded,
                                              size: 20,
                                              color: cs.primary,
                                            ),
                                    ),
                                  IconButton(
                                    tooltip: 'Pré-visualizar linhas',
                                    onPressed: _previewLoadingId == relatorio.id
                                        ? null
                                        : () => _showPreview(relatorio),
                                    icon: _previewLoadingId == relatorio.id
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.visibility_outlined,
                                            size: 20,
                                          ),
                                  ),
                                  if (relatorio.isErro &&
                                      relatorio.erroMensagem != null &&
                                      relatorio.erroMensagem!.isNotEmpty)
                                    Tooltip(
                                      message: relatorio.erroMensagem!,
                                      child: Icon(
                                        Icons.info_outline_rounded,
                                        size: 19,
                                        color: cs.error,
                                      ),
                                    ),
                                ],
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

  Widget _buildFormatoBadge(
    BuildContext context,
    RelatorioExportacao relatorio,
  ) {
    final ext = relatorio.extensaoArquivo.toUpperCase();
    final color = switch (relatorio.extensaoArquivo) {
      'xlsx' => context.appColors.success,
      'csv' => context.appColors.info,
      _ => AppColors.error,
    };
    final icon = switch (relatorio.extensaoArquivo) {
      'xlsx' => Icons.table_view_outlined,
      'csv' => Icons.grid_on_rounded,
      _ => Icons.picture_as_pdf_outlined,
    };
    return StatusChip(
      label: ext,
      icon: icon,
      backgroundColor: color.withValues(alpha: 0.13),
      textColor: color,
    );
  }

  Widget _buildStatusBadge(
    BuildContext context,
    RelatorioExportacao relatorio,
  ) {
    final appColors = context.appColors;
    final cs = Theme.of(context).colorScheme;
    switch (relatorio.status) {
      case 'concluido':
        return StatusPulseBadge(
          label: 'Concluído',
          color: appColors.success,
          icon: Icons.check_circle_outline_rounded,
        );
      case 'processando':
        return StatusPulseBadge(
          label: 'Processando',
          color: appColors.warning,
          pulse: true,
        );
      case 'erro':
        return StatusPulseBadge(
          label: 'Erro',
          color: cs.error,
          icon: Icons.error_outline_rounded,
        );
      default:
        return StatusPulseBadge(
          label: 'Pendente',
          color: appColors.info,
          pulse: true,
        );
    }
  }
}
