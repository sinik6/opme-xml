import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart'
import '../../../shared/widgets/paginated_table.dart'
import '../../../shared/widgets/filter_chips.dart'

class ClassificacaoFilaScreen extends ConsumerStatefulWidget {
  const ClassificacaoFilaScreen({super.key});
  @override ConsumerState<ClassificacaoFilaScreen> createState() => _ClassificacaoFilaScreenState();
}

class _ClassificacaoFilaScreenState extends ConsumerState<ClassificacaoFilaScreen> {
  List<Map<String, dynamic>> _itens = [
    {'id': '1', 'codigo': '88888882', 'descricao': 'MAT/MED/OPME - Prótese de quadril', 'tipo_atual': 'agregado_mat_med_opme', 'sugerido': 'opme', 'score': 95, 'origem': 'regra_codigo_agregado', 'valor': '45000.00', 'conta': '12345/67890'},
    {'id': '2', 'codigo': '0000123456', 'descricao': 'Parafuso cortical 3.5mm', 'tipo_atual': 'material_comum', 'sugerido': 'opme', 'score': 78, 'origem': 'regra_palavra_chave', 'valor': '1200.00', 'conta': '12346/67891'},
    {'id': '3', 'codigo': '0000789012', 'descricao': 'Soro fisiológico 0.9% 500ml', 'tipo_atual': 'material_comum', 'sugerido': 'medicamento', 'score': 85, 'origem': 'regra_palavra_chave', 'valor': '25.50', 'conta': '12347/67892'},
    {'id': '4', 'codigo': '45678901', 'descricao': 'Diária UTI adulto', 'tipo_atual': 'taxa_diaria', 'sugerido': 'taxa_diaria', 'score': 100, 'origem': 'regra_codigo_procedimento', 'valor': '4870.00', 'conta': '12348/67893'},
  ];
  String? _selectedFiltro = 'todos';

  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Fila de Classificação'), actions: [
        FilterChipGroup(label: 'Filtro', multiSelect: false, options: const [FilterChipOption(value: 'todos', label: 'Todos'), FilterChipOption(value: 'baixo_score', label: 'Score < 80'), FilterChipOption(value: 'agregado', label: 'Agregados OPME')], selectedValues: _selectedFiltro != null ? {_selectedFiltro!} : {}, onChanged: (v) => setState(() => _selectedFiltro = v.first)),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Estatísticas da Fila', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          Wrap(spacing: AppSpacing.lg, runSpacing: AppSpacing.md, children: [
            _StatChip(label: 'Total', value: '${_itens.length}', icon: Icons.list_alt, color: theme.colorScheme.primary),
            _StatChip(label: 'Score Alto (≥80)', value: '${_itens.where((i) => (i['score'] as int) >= 80).length}', icon: Icons.trending_up, color: AppColors.success),
            _StatChip(label: 'Score Baixo (<80)', value: '${_itens.where((i) => (i['score'] as int) < 80).length}', icon: Icons.trending_down, color: AppColors.error),
            _StatChip(label: 'Agregados OPME', value: '${_itens.where((i) => i['tipo_atual'] == 'agregado_mat_med_opme').length}', icon: Icons.category, color: AppColors.tertiary),
          ]),
        ]))),
        Expanded(child: PaginatedTable<Map<String, dynamic>>(columns: const [
          DataColumn(label: Text('Código')), DataColumn(label: Text('Descrição')), DataColumn(label: Text('Tipo Atual')), DataColumn(label: Text('Sugerido')), DataColumn(label: Text('Score'), numeric: true), DataColumn(label: Text('Origem')), DataColumn(label: Text('Valor'), numeric: true), DataColumn(label: Text('Conta')), DataColumn(label: Text('Ações')),
        ], data: _itens, rowBuilder: (item, index) => DataRow(cells: [
          DataCell(Text(item['codigo'], style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', fontWeight: FontWeight.w500))),
          DataCell(Text(item['descricao'], maxLines: 1, overflow: TextOverflow.ellipsis)),
          DataCell(TipoItemChip(tipo: item['tipo_atual'])),
          DataCell(TipoItemChip(tipo: item['sugerido'])),
          DataCell(Row(mainAxisSize: MainAxisSize.min, children: [Text('${item['score']}%', style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', fontWeight: FontWeight.w600, color: (item['score'] as int) >= 80 ? AppColors.success : AppColors.error)), const SizedBox(width: 4), LinearProgressIndicator(value: (item['score'] as int) / 100, minWidth: 60, backgroundColor: theme.colorScheme.surfaceVariant, valueColor: AlwaysStoppedAnimation<Color>((item['score'] as int) >= 80 ? AppColors.success : AppColors.error))])),
          DataCell(Text(item['origem'], style: theme.textTheme.bodySmall)),
          DataCell(Text(CurrencyFormatter.format(item['valor']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))),
          DataCell(Text(item['conta'], style: theme.textTheme.bodySmall)),
          DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
            FilledButton.tonalIcon(onPressed: () => _confirmarClassificacao(item), icon: const Icon(Icons.check, size: 16), label: const Text('Confirmar'), style: FilledButton.styleFrom(foregroundColor: AppColors.success)),
            const SizedBox(width: 4),
            OutlinedButton.icon(onPressed: () => _corrigirClassificacao(item), icon: const Icon(Icons.edit, size: 16), label: const Text('Corrigir')),
          ])),
        ]), emptyMessage: 'Nenhum item na fila de classificação')),
      ]),
    );
  }

  void _confirmarClassificacao(Map<String, dynamic> item) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Item ${item['codigo']} confirmado como ${item['sugerido']}'))); }
  void _corrigirClassificacao(Map<String, dynamic> item) { showModalBottomSheet(context: context, builder: (ctx) => Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Corrigir Classificação', style: Theme.of(ctx).textTheme.titleLarge), const SizedBox(height: AppSpacing.md), ...['opme', 'medicamento', 'material_comum', 'taxa_diaria', 'agregado_mat_med_opme', 'outro'].map((t) => ListTile(title: Text(TipoItemChip._formatTipo(t)), leading: Radio(value: t, groupValue: item['sugerido'], onChanged: (v) => Navigator.pop(ctx)), onTap: () => Navigator.pop(ctx))).toList(), const SizedBox(height: AppSpacing.md)]))); }
}

class _StatChip extends StatelessWidget { final String label; final String value; final IconData icon; final Color color;
  const _StatChip({required this.label, required this.value, required this.icon, required this.color});
  @override Widget build(BuildContext context) { final theme = Theme.of(context); return Container(padding: const EdgeInsets.all(AppSpacing.md), decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(AppRadius.md), border: Border.all(color: color.withOpacity(0.3))), child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: color), const SizedBox(width: 8), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, color: color)), Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))])])); }
}