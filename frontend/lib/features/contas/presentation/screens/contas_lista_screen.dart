import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/paginated_table.dart';
import '../../../shared/widgets/filter_chips.dart';

class ContasListaScreen extends ConsumerStatefulWidget {
  const ContasListaScreen({super.key});

  @override
  ConsumerState<ContasListaScreen> createState() => _ContasListaScreenState();
}

class _ContasListaScreenState extends ConsumerState<ContasListaScreen> {
  List<Map<String, dynamic>> _contas = [];
  bool _isLoading = false;
  bool _hasMore = true;
  int _page = 1;
  final int _pageSize = 50;
  String? _selectedUnidadeId;
  String? _selectedConvenioId;
  String? _selectedStatus;
  String? _searchQuery;
  DateTime? _dataInicio;
  DateTime? _dataFim;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _loadContas();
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
      _loadContas(append: true);
    }
  }

  Future<void> _loadContas({bool append = false}) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.getContas(
        page: _page,
        pageSize: _pageSize,
        unidadeId: _selectedUnidadeId,
        convenioId: _selectedConvenioId,
        status: _selectedStatus,
        search: _searchQuery,
        dataInicio: _dataInicio != null ? DateFormatter.formatForApi(_dataInicio!) : null,
        dataFim: _dataFim != null ? DateFormatter.formatForApi(_dataFim!) : null,
      );
      final results = (response['results'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      setState(() {
        if (append) _contas.addAll(results) else _contas = results;
        _hasMore = response['next'] != null;
        _page++;
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
  }

  void _onFilterChanged() {
    setState(() { _page = 1; _contas = []; _hasMore = true; });
    _loadContas();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? (_dataInicio ?? DateTime.now()) : (_dataFim ?? DateTime.now()),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() {
        if (isStart) _dataInicio = picked; else _dataFim = picked;
        _onFilterChanged();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusOptions = [
      {'value': 'recebida', 'label': 'Recebida'},
      {'value': 'processada', 'label': 'Processada'},
      {'value': 'com_glosa', 'label': 'Com Glosa'},
      {'value': 'em_recurso', 'label': 'Em Recurso'},
      {'value': 'quitada', 'label': 'Quitada'},
      {'value': 'cancelada', 'label': 'Cancelada'},
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contas Médicas'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _isLoading ? null : _onFilterChanged),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: ExpandableFilterBar(
              activeFiltersCount: [
                if (_selectedUnidadeId != null) 1,
                if (_selectedConvenioId != null) 1,
                if (_selectedStatus != null) 1,
                if (_searchQuery?.isNotEmpty == true) 1,
                if (_dataInicio != null) 1,
                if (_dataFim != null) 1,
              ].length,
              onClearAll: () {
                setState(() { _selectedUnidadeId = _selectedConvenioId = _selectedStatus = _searchQuery = _dataInicio = _dataFim = null; });
                _onFilterChanged();
              },
              filters: [
                Row(children: [
                  Expanded(child: FilterChipGroup(label: 'Unidade', multiSelect: false,
                    options: const [FilterChipOption(value: '1', label: 'Santa Thereza'), FilterChipOption(value: '2', label: 'Palmas Medical')],
                    selectedValues: _selectedUnidadeId != null ? {_selectedUnidadeId!} : {},
                    onChanged: (v) { setState(() => _selectedUnidadeId = v.isEmpty ? null : v.first); _onFilterChanged(); },
                  )),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: FilterChipGroup(label: 'Convênio', multiSelect: false,
                    options: const [FilterChipOption(value: '1', label: 'Convênio A'), FilterChipOption(value: '2', label: 'Convênio B')],
                    selectedValues: _selectedConvenioId != null ? {_selectedConvenioId!} : {},
                    onChanged: (v) { setState(() => _selectedConvenioId = v.isEmpty ? null : v.first); _onFilterChanged(); },
                  )),
                ]),
                const SizedBox(height: AppSpacing.md),
                Row(children: [
                  Expanded(child: FilterChipGroup(label: 'Status', multiSelect: false,
                    options: statusOptions.map((s) => FilterChipOption(value: s['value']!, label: s['label']!)).toList(),
                    selectedValues: _selectedStatus != null ? {_selectedStatus!} : {},
                    onChanged: (v) { setState(() => _selectedStatus = v.isEmpty ? null : v.first); _onFilterChanged(); },
                  )),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: InkWell(
                    onTap: () => _pickDate(isStart: true),
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Data Início', prefixIcon: Icon(Icons.calendar_today)),
                      child: Text(_dataInicio != null ? DateFormatter.format(_dataInicio!) : 'Selecione'),
                    ),
                  )),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: InkWell(
                    onTap: () => _pickDate(isStart: false),
                    child: InputDecorator(
                      decoration: const InputDecoration(labelText: 'Data Fim', prefixIcon: Icon(Icons.calendar_today)),
                      child: Text(_dataFim != null ? DateFormatter.format(_dataFim!) : 'Selecione'),
                    ),
                  )),
                ]),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  decoration: InputDecoration(labelText: 'Buscar', hintText: 'Nº conta, guia, paciente...', prefixIcon: const Icon(Icons.search), border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)), isDense: true),
                  onChanged: (v) => setState(() => _searchQuery = v),
                  onSubmitted: (_) => _onFilterChanged(),
                ),
              ],
            ),
          ),
          Expanded(
            child: _contas.isEmpty && !_isLoading
                ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.receipt_long_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3)),
                    const SizedBox(height: AppSpacing.md),
                    Text('Nenhuma conta encontrada', style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ]))
                : PaginatedTable<Map<String, dynamic>>(
                    scrollController: _scrollController,
                    columns: const [
                      DataColumn(label: Text('Conta/Guia')),
                      DataColumn(label: Text('Unidade')),
                      DataColumn(label: Text('Convênio')),
                      DataColumn(label: Text('Atendimento')),
                      DataColumn(label: Text('Status')),
                      DataColumn(label: Text('Apresentado'), numeric: true),
                      DataColumn(label: Text('Glosado'), numeric: true),
                      DataColumn(label: Text('Recuperado'), numeric: true),
                      DataColumn(label: Text('Pago'), numeric: true),
                      DataColumn(label: Text('Saldo'), numeric: true),
                    ],
                    data: _contas,
                    rowBuilder: (item, index) {
                      final saldo = (Decimal.tryParse(item['valor_apresentado']?.toString() ?? '0') ?? Decimal.zero) -
                          (Decimal.tryParse(item['valor_glosado']?.toString() ?? '0') ?? Decimal.zero) +
                          (Decimal.tryParse(item['valor_recuperado']?.toString() ?? '0') ?? Decimal.zero) -
                          (Decimal.tryParse(item['valor_pago']?.toString() ?? '0') ?? Decimal.zero);
                      final status = item['status_conta'] as String? ?? '';
                      return DataRow(
                        cells: [
                          DataCell(Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text('${item['numero_conta']}/${item['numero_guia']}', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                            Text('Pac: ${item['paciente_ref']?.substring(0, 8)}...', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                          ])),
                          DataCell(Text(item['unidade_nome'] ?? '')),
                          DataCell(Text(item['convenio_nome'] ?? '-')),
                          DataCell(Text(item['data_atendimento'] != null ? DateFormatter.format(DateTime.parse(item['data_atendimento'])) : '')),
                          DataCell(StatusChip(
                            label: _formatStatus(status),
                            backgroundColor: _getStatusColor(status, theme).withOpacity(0.15),
                            textColor: _getStatusColor(status, theme),
                          )),
                          DataCell(Text(CurrencyFormatter.format(item['valor_apresentado']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))),
                          DataCell(Text(CurrencyFormatter.format(item['valor_glosado']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', color: AppColors.statusGlosaAplicada))),
                          DataCell(Text(CurrencyFormatter.format(item['valor_recuperado']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', color: AppColors.success))),
                          DataCell(Text(CurrencyFormatter.format(item['valor_pago']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))),
                          DataCell(Text(CurrencyFormatter.format(saldo), style: theme.textTheme.bodyMedium?.copyWith(
                            fontFamily: 'JetBrains Mono',
                            fontWeight: FontWeight.w600,
                            color: saldo < Decimal.zero ? AppColors.error : AppColors.success,
                          ))),
                        ],
                        onSelectChanged: null,
                        onLongPress: () => context.go('/contas/${item['id']}'),
                      );
                    },
                    isLoading: _isLoading,
                    hasMore: _hasMore,
                    onLoadMore: _isLoading ? null : () => _loadContas(append: true),
                  ),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status, ThemeData theme) {
    switch (status) {
      case 'recebida': return theme.colorScheme.info;
      case 'processada': return theme.colorScheme.primary;
      case 'com_glosa': return AppColors.statusGlosaAplicada;
      case 'em_recurso': return theme.colorScheme.tertiary;
      case 'quitada': return AppColors.success;
      case 'cancelada': return theme.colorScheme.onSurfaceVariant;
      default: return theme.colorScheme.onSurfaceVariant;
    }
  }

  String _formatStatus(String status) => status.split('_').map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
}