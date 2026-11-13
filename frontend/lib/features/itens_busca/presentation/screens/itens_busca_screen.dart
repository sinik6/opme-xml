import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart'
import '../../../core/utils/formatters.dart'
import '../../../shared/widgets/paginated_table.dart'
import '../../../shared/widgets/filter_chips.dart'

class ItensBuscaScreen extends ConsumerStatefulWidget {
  const ItensBuscaScreen({super.key});
  @override ConsumerState<ItensBuscaScreen> createState() => _ItensBuscaScreenState();
}

class _ItensBuscaScreenState extends ConsumerState<ItensBuscaScreen> {
  final _searchController = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = false;
  bool _hasMore = true;
  int _page = 1;
  String? _selectedTipo;
  String? _selectedUnidadeId;
  String? _selectedConvenioId;
  String? _selectedStatusGlosa;
  final ScrollController _scrollController = ScrollController();

  @override void initState() { super.initState(); _scrollController.addListener(_onScroll); }
  @override void dispose() { _searchController.dispose(); _scrollController.dispose(); super.dispose(); }

  void _onScroll() { if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200 && !_isLoading && _hasMore) _search(append: true); }

  Future<void> _search({bool append = false}) async {
    final q = _searchController.text.trim();
    if (q.length < 2) return;
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      final res = await api.buscarItens(q: q, tipo: _selectedTipo, unidadeId: _selectedUnidadeId, convenioId: _selectedConvenioId, statusGlosa: _selectedStatusGlosa, page: _page, pageSize: 50);
      final data = (res['results'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      setState(() { if (append) _results.addAll(data) else _results = data; _hasMore = res['next'] != null; _page++; _isLoading = false; });
    } catch (e) { setState(() => _isLoading = false); if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e'))); }
  }

  void _onFilterChanged() { setState(() { _page = 1; _results = []; _hasMore = true; }); _search(); }

  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Buscar Itens'), actions: [IconButton(icon: const Icon(Icons.filter_list), onPressed: () => _showFilterBottomSheet(context))]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(AppSpacing.md), child: TextField(controller: _searchController, decoration: InputDecoration(labelText: 'Buscar', hintText: 'Código, descrição, lote, registro ANVISA...', prefixIcon: const Icon(Icons.search), border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)), suffixIcon: _searchController.text.isNotEmpty ? IconButton(icon: const Icon(Icons.clear), onPressed: () { _searchController.clear(); setState(() => _results = []); }) : null), onSubmitted: (_) => _search(), onChanged: (v) => setState(() {}))),
        if (_results.isEmpty && !_isLoading) Expanded(child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.search_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3)), const SizedBox(height: AppSpacing.md), Text('Digite ao menos 2 caracteres para buscar', style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant))])))
        else Expanded(child: PaginatedTable<Map<String, dynamic>>(scrollController: _scrollController, columns: const [
          DataColumn(label: Text('Código')), DataColumn(label: Text('Descrição')), DataColumn(label: Text('Tipo')), DataColumn(label: Text('Qtd'), numeric: true), DataColumn(label: Text('Total'), numeric: true), DataColumn(label: Text('Glosa'), numeric: true), DataColumn(label: Text('Conta')), DataColumn(label: Text('Data')), DataColumn(label: Text('Ações')),
        ], data: _results, rowBuilder: (item, index) => DataRow(cells: [
          DataCell(Text(item['codigo_item'] ?? '', style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', fontWeight: FontWeight.w500))),
          DataCell(Text(item['descricao'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis)),
          DataCell(TipoItemChip(tipo: item['tipo_item'] ?? 'outro')),
          DataCell(Text(NumberFormatter.formatDecimal(item['quantidade']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))),
          DataCell(Text(CurrencyFormatter.format(item['valor_total']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', fontWeight: FontWeight.w500))),
          DataCell(Text(CurrencyFormatter.format(item['valor_glosado']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', color: AppColors.statusGlosaAplicada))),
          DataCell(Text('${item['conta']?['numero_conta'] ?? ''}/${item['conta']?['numero_guia'] ?? ''}', style: theme.textTheme.bodySmall)),
          DataCell(Text(item['data_utilizacao'] != null ? DateFormatter.format(DateTime.parse(item['data_utilizacao'])) : '')),
          DataCell(IconButton(icon: const Icon(Icons.visibility, size: 18), onPressed: () => context.go('/itens/${item['id']}'), tooltip: 'Ver detalhes')),
        ]), isLoading: _isLoading, hasMore: _hasMore, onLoadMore: _isLoading ? null : () => _search(append: true), emptyMessage: 'Nenhum item encontrado')),
      ]),
    );
  }

  void _showFilterBottomSheet(BuildContext context) {
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom), child: Container(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Filtros', style: Theme.of(ctx).textTheme.titleLarge), TextButton(onPressed: () { setState(() { _selectedTipo = _selectedUnidadeId = _selectedConvenioId = _selectedStatusGlosa = null; }); Navigator.pop(ctx); _onFilterChanged(); }, child: const Text('Limpar'))]),
      FilterChipGroup(label: 'Tipo de Item', multiSelect: false, options: const [FilterChipOption(value: 'opme', label: 'OPME'), FilterChipOption(value: 'medicamento', label: 'Medicamento'), FilterChipOption(value: 'material_comum', label: 'Material Comum'), FilterChipOption(value: 'taxa_diaria', label: 'Taxa/Diária'), FilterChipOption(value: 'agregado_mat_med_opme', label: 'Agregado OPME'), FilterChipOption(value: 'outro', label: 'Outro')], selectedValues: _selectedTipo != null ? {_selectedTipo!} : {}, onChanged: (v) { setState(() => _selectedTipo = v.isEmpty ? null : v.first); _onFilterChanged(); Navigator.pop(ctx); })),
      const SizedBox(height: AppSpacing.md),
      FilterChipGroup(label: 'Status Glosa', multiSelect: false, options: const [FilterChipOption(value: 'aplicada', label: 'Aplicada'), FilterChipOption(value: 'em_recurso', label: 'Em Recurso'), FilterChipOption(value: 'recuperada_total', label: 'Recuperada Total'), FilterChipOption(value: 'nao_aceita', label: 'Não Aceita')], selectedValues: _selectedStatusGlosa != null ? {_selectedStatusGlosa!} : {}, onChanged: (v) { setState(() => _selectedStatusGlosa = v.isEmpty ? null : v.first); _onFilterChanged(); Navigator.pop(ctx); })),
      const SizedBox(height: AppSpacing.lg),
      SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Aplicar'))),
    ]))));
  }
}