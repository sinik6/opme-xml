import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart'
import '../../../core/utils/formatters.dart'
import '../../../shared/widgets/paginated_table.dart'
import '../../../shared/widgets/filter_chips.dart'

class GlosasListaScreen extends ConsumerStatefulWidget {
  const GlosasListaScreen({super.key});
  @override ConsumerState<GlosasListaScreen> createState() => _GlosasListaScreenState();
}

class _GlosasListaScreenState extends ConsumerState<GlosasListaScreen> {
  List<Map<String, dynamic>> _glosas = [];
  bool _isLoading = false;
  bool _hasMore = true;
  int _page = 1;
  final int _pageSize = 50;
  Set<String> _selectedIds = {};
  String? _selectedUnidadeId;
  String? _selectedConvenioId;
  String? _selectedStatus;
  String? _selectedMotivoId;
  String? _selectedTipoItem;
  String? _searchQuery;
  DateTime? _dataInicio;
  DateTime? _dataFim;
  final ScrollController _scrollController = ScrollController();

  @override void initState() { super.initState(); _loadGlosas(); _scrollController.addListener(_onScroll); }
  @override void dispose() { _scrollController.dispose(); super.dispose(); }

  void _onScroll() { if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200 && !_isLoading && _hasMore) _loadGlosas(append: true); }

  Future<void> _loadGlosas({bool append = false}) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.getGlosas(page: _page, pageSize: _pageSize, unidadeId: _selectedUnidadeId, convenioId: _selectedConvenioId, status: _selectedStatus, motivoId: _selectedMotivoId, tipoItem: _selectedTipoItem, search: _searchQuery, dataInicio: _dataInicio != null ? DateFormatter.formatForApi(_dataInicio!) : null, dataFim: _dataFim != null ? DateFormatter.formatForApi(_dataFim!) : null);
      final data = (res['results'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      setState(() { if (append) _glosas.addAll(data) else _glosas = data; _hasMore = res['next'] != null; _page++; _isLoading = false; });
    } catch (e) { setState(() => _isLoading = false); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e'))); }
  }

  void _onFilterChanged() { setState(() { _page = 1; _glosas = []; _hasMore = true; _selectedIds.clear(); }); _loadGlosas(); }

  void _toggleSelection(String id) { setState(() { _selectedIds.contains(id) ? _selectedIds.remove(id) : _selectedIds.add(id); }); }

  Future<void> _bulkAction(String status) async {
    if (_selectedIds.isEmpty) return;
    final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: Text('Confirmar ação em lote'), content: Text('Alterar ${_selectedIds.length} glosas para "${_formatStatus(status)}"?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar'))]));
    if (confirm != true) return;
    try {
      final api = ref.read(apiClientProvider);
      await api.acaoEmLoteGlosas(_selectedIds.toList(), status);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${_selectedIds.length} glosas atualizadas')));
      setState(() => _selectedIds.clear());
      _loadGlosas();
    } catch (e) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e'))); }
  }

  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(_selectedIds.isEmpty ? 'Glosas' : '${_selectedIds.length} selecionadas'), actions: [
        if (_selectedIds.isNotEmpty) ...[
          TextButton.icon(onPressed: () => _bulkAction('aceita'), icon: const Icon(Icons.check_circle), label: const Text('Aceitar'), style: TextButton.styleFrom(foregroundColor: AppColors.success)),
          TextButton.icon(onPressed: () => _bulkAction('nao_aceita'), icon: const Icon(Icons.warning_amber), label: const Text('Não Aceitar'), style: TextButton.styleFrom(foregroundColor: AppColors.statusGlosaAplicada)),
          TextButton.icon(onPressed: () => _bulkAction('em_recurso'), icon: const Icon(Icons.gavel), label: const Text('Em Recurso'), style: TextButton.styleFrom(foregroundColor: theme.colorScheme.primary)),
          TextButton.icon(onPressed: () => _bulkAction('recuperada_total'), icon: const Icon(Icons.check), label: const Text('Recuperar'), style: TextButton.styleFrom(foregroundColor: AppColors.success)),
          IconButton(onPressed: () => setState(() => _selectedIds.clear()), icon: const Icon(Icons.clear), tooltip: 'Limpar seleção'),
        ],
        IconButton(icon: const Icon(Icons.refresh), onPressed: _isLoading ? null : _onFilterChanged),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(AppSpacing.md), child: ExpandableFilterBar(activeFiltersCount: [_selectedUnidadeId, _selectedConvenioId, _selectedStatus, _selectedMotivoId, _selectedTipoItem, _searchQuery, _dataInicio, _dataFim].where((e) => e != null && e.toString().isNotEmpty).length, onClearAll: () { setState(() { _selectedUnidadeId = _selectedConvenioId = _selectedStatus = _selectedMotivoId = _selectedTipoItem = _searchQuery = _dataInicio = _dataFim = null; }); _onFilterChanged(); }, filters: [
          Wrap(spacing: AppSpacing.md, runSpacing: AppSpacing.md, children: [
            SizedBox(width: 200, child: FilterChipGroup(label: 'Status', multiSelect: false, options: const [FilterChipOption(value: 'aplicada', label: 'Aplicada'), FilterChipOption(value: 'aceita', label: 'Aceita'), FilterChipOption(value: 'nao_aceita', label: 'Não Aceita'), FilterChipOption(value: 'em_recurso', label: 'Em Recurso'), FilterChipOption(value: 'recuperada_parcial', label: 'Recuperada Parcial'), FilterChipOption(value: 'recuperada_total', label: 'Recuperada Total'), FilterChipOption(value: 'encerrada', label: 'Encerrada')], selectedValues: _selectedStatus != null ? {_selectedStatus!} : {}, onChanged: (v) { setState(() => _selectedStatus = v.isEmpty ? null : v.first); _onFilterChanged(); })),
            SizedBox(width: 200, child: FilterChipGroup(label: 'Tipo Item', multiSelect: false, options: const [FilterChipOption(value: 'opme', label: 'OPME'), FilterChipOption(value: 'medicamento', label: 'Medicamento'), FilterChipOption(value: 'material_comum', label: 'Material Comum'), FilterChipOption(value: 'taxa_diaria', label: 'Taxa/Diária'), FilterChipOption(value: 'agregado_mat_med_opme', label: 'Agregado OPME')], selectedValues: _selectedTipoItem != null ? {_selectedTipoItem!} : {}, onChanged: (v) { setState(() => _selectedTipoItem = v.isEmpty ? null : v.first); _onFilterChanged(); })),
            SizedBox(width: 200, child: FilterChipGroup(label: 'Unidade', multiSelect: false, options: const [FilterChipOption(value: '1', label: 'Santa Thereza'), FilterChipOption(value: '2', label: 'Palmas Medical')], selectedValues: _selectedUnidadeId != null ? {_selectedUnidadeId!} : {}, onChanged: (v) { setState(() => _selectedUnidadeId = v.isEmpty ? null : v.first); _onFilterChanged(); })),
          ]),
          const SizedBox(height: AppSpacing.md),
          TextField(decoration: InputDecoration(labelText: 'Buscar', hintText: 'Código, descrição, justificativa...', prefixIcon: const Icon(Icons.search), border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)), isDense: true), onChanged: (v) => setState(() => _searchQuery = v), onSubmitted: (_) => _onFilterChanged()),
        ])),
        Expanded(child: _glosas.isEmpty && !_isLoading ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.gavel_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3)), const SizedBox(height: AppSpacing.md), Text('Nenhuma glosa encontrada', style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant))])) : PaginatedTable<Map<String, dynamic>>(scrollController: _scrollController, showCheckboxColumn: true, selectedItems: _glosas.where((g) => _selectedIds.contains(g['id'])).toSet(), onSelectionChanged: (item, selected) => _toggleSelection(item['id']), columns: const [DataColumn(label: Text('Item')), DataColumn(label: Text('Conta')), DataColumn(label: Text('Valor'), numeric: true), DataColumn(label: Text('Motivo')), DataColumn(label: Text('Status')), DataColumn(label: Text('Recuperado'), numeric: true), DataColumn(label: Text('Data')), DataColumn(label: Text('Ações'))], data: _glosas, rowBuilder: (item, index) => DataRow(selected: _selectedIds.contains(item['id']), onSelectChanged: (s) => _toggleSelection(item['id']), cells: [
          DataCell(Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text(item['item_codigo'] ?? '', style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', fontWeight: FontWeight.w500)), Text(item['item_descricao'] ?? '', style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis)])),
          DataCell(Text('${item['conta_numero'] ?? ''}', style: theme.textTheme.bodySmall)),
          DataCell(Text(CurrencyFormatter.format(item['valor_glosado']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', color: AppColors.statusGlosaAplicada, fontWeight: FontWeight.w500))),
          DataCell(Text('${item['codigo_motivo']} - ${item['descricao_motivo']}', style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
          DataCell(GlosaStatusChips.build(item['status'] ?? '')),
          DataCell(Text(CurrencyFormatter.format(item['valor_recuperado']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', color: AppColors.success))),
          DataCell(Text(item['data_glosa'] != null ? DateFormatter.format(DateTime.parse(item['data_glosa'])) : '', style: theme.textTheme.bodySmall)),
          DataCell(IconButton(icon: const Icon(Icons.visibility, size: 18), onPressed: () => context.go('/glosas/${item['id']}'), tooltip: 'Ver detalhes')),
        ]), isLoading: _isLoading, hasMore: _hasMore, onLoadMore: _isLoading ? null : () => _loadGlosas(append: true), emptyMessage: 'Nenhuma glosa')),
      ]),
    );
  }

  String _formatStatus(String status) => status.split('_').map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
}