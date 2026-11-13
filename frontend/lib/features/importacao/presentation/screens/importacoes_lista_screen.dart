import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/paginated_table.dart';
import '../../../shared/widgets/filter_chips.dart';

class ImportacoesListaScreen extends ConsumerStatefulWidget {
  const ImportacoesListaScreen({super.key});

  @override
  ConsumerState<ImportacoesListaScreen> createState() => _ImportacoesListaScreenState();
}

class _ImportacoesListaScreenState extends ConsumerState<ImportacoesListaScreen> {
  List<Map<String, dynamic>> _importacoes = [];
  bool _isLoading = false;
  bool _hasMore = true;
  int _page = 1;
  final int _pageSize = 50;
  String? _selectedUnidadeId;
  String? _selectedStatus;
  String? _searchQuery;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadImportacoes();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200 &&
        !_isLoading &&
        _hasMore) {
      _loadImportacoes(append: true);
    }
  }

  Future<void> _loadImportacoes({bool append = false}) async {
    if (_isLoading) return;
    
    setState(() => _isLoading = true);
    
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.getImportacoes(
        page: _page,
        pageSize: _pageSize,
        unidadeId: _selectedUnidadeId,
        status: _selectedStatus,
        search: _searchQuery,
      );

      final results = (response['results'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      
      setState(() {
        if (append) {
          _importacoes.addAll(results);
        } else {
          _importacoes = results;
        }
        _hasMore = response['next'] != null;
        _page++;
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao carregar: $e')),
        );
      }
    }
  }

  void _onFilterChanged() {
    setState(() {
      _page = 1;
      _importacoes = [];
      _hasMore = true;
    });
    _loadImportacoes();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusOptions = [
      {'value': 'recebido', 'label': 'Recebido'},
      {'value': 'processando', 'label': 'Processando'},
      {'value': 'concluido', 'label': 'Concluído'},
      {'value': 'concluido_com_erros', 'label': 'Concluído c/ Erros'},
      {'value': 'falhou', 'label': 'Falhou'},
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Importações'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : () => _onFilterChanged(),
            tooltip: 'Atualizar',
          ),
          IconButton(
            icon: const Icon(Icons.cloud_upload_outlined),
            onPressed: () => context.go('/importar'),
            tooltip: 'Nova Importação',
          ),
        ],
      ),
      body: Column(
        children: [
          // Filtros
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: ExpandableFilterBar(
              activeFiltersCount: [
                if (_selectedUnidadeId != null) 1,
                if (_selectedStatus != null) 1,
                if (_searchQuery?.isNotEmpty == true) 1,
              ].length,
              onClearAll: () {
                setState(() {
                  _selectedUnidadeId = null;
                  _selectedStatus = null;
                  _searchQuery = null;
                });
                _onFilterChanged();
              },
              filters: [
                FilterChipGroup(
                  label: 'Unidade',
                  multiSelect: false,
                  options: const [
                    FilterChipOption(value: '1', label: 'Santa Thereza'),
                    FilterChipOption(value: '2', label: 'Palmas Medical'),
                  ],
                  selectedValues: _selectedUnidadeId != null ? {_selectedUnidadeId!} : {},
                  onChanged: (v) => setState(() {
                    _selectedUnidadeId = v.isEmpty ? null : v.first;
                    _onFilterChanged();
                  }),
                ),
                const SizedBox(height: AppSpacing.md),
                FilterChipGroup(
                  label: 'Status',
                  multiSelect: false,
                  options: statusOptions.map((s) => FilterChipOption(
                    value: s['value']!,
                    label: s['label']!,
                  )).toList(),
                  selectedValues: _selectedStatus != null ? {_selectedStatus!} : {},
                  onChanged: (v) => setState(() {
                    _selectedStatus = v.isEmpty ? null : v.first;
                    _onFilterChanged();
                  }),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  decoration: InputDecoration(
                    labelText: 'Buscar',
                    hintText: 'Nome do arquivo, hash...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onSubmitted: (_) => _onFilterChanged(),
                ),
              ],
            ),
          ),

          // Tabela
          Expanded(
            child: _importacoes.isEmpty && !_isLoading
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.inbox_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3)),
                        const SizedBox(height: AppSpacing.md),
                        Text('Nenhuma importação encontrada', style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        const SizedBox(height: AppSpacing.sm),
                        Text('Faça sua primeira importação', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant.withOpacity(0.7))),
                        const SizedBox(height: AppSpacing.lg),
                        FilledButton.icon(
                          onPressed: () => context.go('/importar'),
                          icon: const Icon(Icons.cloud_upload_outlined),
                          label: const Text('Importar Arquivo'),
                        ),
                      ],
                    ),
                  )
                : PaginatedTable<Map<String, dynamic>>(
                    scrollController: _scrollController,
                    columns: const [
                      DataColumn(label: Text('Arquivo')),
                      DataColumn(label: Text('Unidade'), numeric: false),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Linhas'), numeric: true),
                      DataColumn(label: Text('Processado'), numeric: true),
                      DataColumn(label: Text('Glosa'), numeric: true),
                      DataColumn(label: Text('Data'), numeric: false),
                      DataColumn(label: Text('Ações'), numeric: false),
                    ],
                    data: _importacoes,
                    rowBuilder: (item, index) {
                      final status = item['status'] as String? ?? '';
                      final statusColor = _getStatusColor(status, theme);
                      
                      return DataRow(
                        cells: [
                          DataCell(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  item['nome_original'] ?? '',
                                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (item['hash_sha256'] != null)
                                  Text(
                                    '${(item['hash_sha256'] as String).substring(0, 12)}...',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontFamily: 'JetBrains Mono',
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          DataCell(Text(item['unidade_nome'] ?? '')),
                          DataCell(
                            StatusChip(
                              label: _formatStatus(status),
                              backgroundColor: statusColor.withOpacity(0.15),
                              textColor: statusColor,
                            ),
                          ),
                          DataCell(Text(
                            '${item['linhas_ok'] ?? 0} / ${item['total_linhas'] ?? 0}',
                            style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'),
                          )),
                          DataCell(Text(
                            CurrencyFormatter.format(item['soma_valor_processado']),
                            style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'),
                          )),
                          DataCell(Text(
                            CurrencyFormatter.format(item['soma_valor_glosa']),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontFamily: 'JetBrains Mono',
                              color: AppColors.statusGlosaAplicada,
                            ),
                          )),
                          DataCell(Text(
                            item['criado_em'] != null
                                ? DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(item['criado_em']))
                                : '',
                            style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'),
                          )),
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.visibility, size: 18),
                                  onPressed: () => context.go('/importacoes/${item['id']}'),
                                  tooltip: 'Ver detalhes',
                                ),
                                IconButton(
                                  icon: const Icon(Icons.assessment, size: 18),
                                  onPressed: () => _showConferencia(context, item['id']),
                                  tooltip: 'Ver conferência',
                                ),
                                if (item['linhas_erro'] != null && (item['linhas_erro'] as int) > 0)
                                  IconButton(
                                    icon: const Icon(Icons.error_outline, size: 18, color: Colors.red),
                                    onPressed: () => _showErros(context, item['id']),
                                    tooltip: 'Ver erros (${item['linhas_erro']})',
                                  ),
                              ],
                            ),
                          ),
                        ],
                        onSelectChanged: null,
                      );
                    },
                    isLoading: _isLoading,
                    hasMore: _hasMore,
                    onLoadMore: _isLoading ? null : () => _loadImportacoes(append: true),
                    emptyMessage: 'Nenhuma importação encontrada',
                    loadingWidget: const Center(child: CircularProgressIndicator()),
                  ),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status, ThemeData theme) {
    switch (status) {
      case 'recebido': return theme.colorScheme.info;
      case 'processando': return theme.colorScheme.primary;
      case 'concluido': return AppColors.success;
      case 'concluido_com_erros': return theme.colorScheme.warning;
      case 'falhou': return AppColors.error;
      default: return theme.colorScheme.onSurfaceVariant;
    }
  }

  String _formatStatus(String status) {
    return status
        .split('_')
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
  }

  void _showConferencia(BuildContext context, String importacaoId) {
    // TODO: Implementar dialog de conferência
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Conferência - a implementar')),
    );
  }

  void _showErros(BuildContext context, String importacaoId) {
    // TODO: Implementar dialog de erros
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Erros - a implementar')),
    );
  }
}