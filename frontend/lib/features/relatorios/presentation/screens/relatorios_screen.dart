import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart'
import '../../../shared/widgets/filter_chips.dart'

class RelatoriosScreen extends ConsumerStatefulWidget {
  const RelatoriosScreen({super.key});
  @override ConsumerState<RelatoriosScreen> createState() => _RelatoriosScreenState();
}

class _RelatoriosScreenState extends ConsumerState<RelatoriosScreen> {
  String? _selectedTipo;
  String? _selectedFormato = 'xlsx';
  DateTime? _dataInicio;
  DateTime? _dataFim;
  String? _selectedUnidadeId;
  bool _isGenerating = false;

  final List<Map<String, dynamic>> _tiposRelatorio = [
    {'id': 'contas_medicas', 'label': 'Contas Médicas', 'icon': Icons.receipt_long, 'desc': 'Lista com apresentado, glosado, recuperado, pago e saldo'},
    {'id': 'itens_glosados', 'label': 'Itens Glosados', 'icon': Icons.gavel, 'desc': 'Item, tipo, valor, motivo, justificativa, status'},
    {'id': 'opme_procedimento', 'label': 'OPME por Procedimento', 'icon': Icons.medical_services, 'desc': 'Agrupado por procedimento e período'},
    {'id': 'glosa_motivo', 'label': 'Glosa por Motivo', 'icon': Icons.pie_chart, 'desc': 'Ranking e evolução mensal por motivo'},
    {'id': 'glosa_convenio_unidade', 'label': 'Glosa por Convênio/Unidade', 'icon': Icons.business, 'desc': 'Comparativo entre unidades e convênios'},
    {'id': 'recuperacao_glosa', 'label': 'Recuperação de Glosa', 'icon': Icons.trending_up, 'desc': 'Aplicada × Recuperada × Perda líquida'},
    {'id': 'pagamentos', 'label': 'Pagamentos', 'icon': Icons.payments, 'desc': 'Previsto × Pago × Em aberto'},
    {'id': 'itens_classificar', 'label': 'Itens a Classificar', 'icon': Icons.category, 'desc': 'Fila de revisão pendente'},
    {'id': 'erros_importacao', 'label': 'Erros de Importação', 'icon': Icons.error_outline, 'desc': 'Erros por arquivo'},
  ];

  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Relatórios e Exportações')),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Configurar Relatório', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          FilterChipGroup(label: 'Tipo de Relatório', multiSelect: false, options: _tiposRelatorio.map((t) => FilterChipOption(value: t['id'], label: t['label'])).toList(), selectedValues: _selectedTipo != null ? {_selectedTipo!} : {}, onChanged: (v) => setState(() => _selectedTipo = v.first)),
          const SizedBox(height: AppSpacing.md),
          Row(children: [
            Expanded(child: FilterChipGroup(label: 'Formato', multiSelect: false, options: const [FilterChipOption(value: 'xlsx', label: 'XLSX'), FilterChipOption(value: 'csv', label: 'CSV'), FilterChipOption(value: 'pdf', label: 'PDF')], selectedValues: _selectedFormato != null ? {_selectedFormato!} : {}, onChanged: (v) => setState(() => _selectedFormato = v.first))),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: FilterChipGroup(label: 'Unidade', multiSelect: false, options: const [FilterChipOption(value: '1', label: 'Santa Thereza'), FilterChipOption(value: '2', label: 'Palmas Medical'), FilterChipOption(value: 'all', label: 'Todas')], selectedValues: _selectedUnidadeId != null ? {_selectedUnidadeId!} : {}, onChanged: (v) => setState(() => _selectedUnidadeId = v.first))),
          ]),
          const SizedBox(height: AppSpacing.md),
          Row(children: [
            Expanded(child: InkWell(onTap: () async { final d = await showDatePicker(context: context, initialDate: _dataInicio ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime.now()); if (d != null) setState(() => _dataInicio = d); }, child: InputDecorator(decoration: const InputDecoration(labelText: 'Data Início', prefixIcon: Icon(Icons.calendar_today)), child: Text(_dataInicio != null ? DateFormatter.format(_dataInicio!) : 'Selecione')))),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: InkWell(onTap: () async { final d = await showDatePicker(context: context, initialDate: _dataFim ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime.now()); if (d != null) setState(() => _dataFim = d); }, child: InputDecorator(decoration: const InputDecoration(labelText: 'Data Fim', prefixIcon: Icon(Icons.calendar_today)), child: Text(_dataFim != null ? DateFormatter.format(_dataFim!) : 'Selecione')))),
          ]),
        ])),
        const Divider(),
        Expanded(child: _selectedTipo == null ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.assessment_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3)), const SizedBox(height: AppSpacing.md), Text('Selecione um tipo de relatório', style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant))])) : _buildPreview(theme)),
        if (_selectedTipo != null) Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: _isGenerating ? null : _generateReport, icon: _isGenerating ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download), label: Text(_isGenerating ? 'Gerando...' : 'Gerar Relatório'))),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: FilledButton.icon(onPressed: _isGenerating ? null : _generateReport, icon: const Icon(Icons.file_download), label: const Text('Exportar $_selectedFormato'.toUpperCase()))),
        ])),
      ]),
    );
  }

  Widget _buildPreview(ThemeData theme) {
    final tipo = _tiposRelatorio.firstWhere((t) => t['id'] == _selectedTipo);
    return SingleChildScrollView(padding: const EdgeInsets.all(AppSpacing.md), child: Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [Icon(tipo['icon'], color: theme.colorScheme.primary, size: 32), const SizedBox(width: AppSpacing.md), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(tipo['label'], style: theme.textTheme.titleLarge), Text(tipo['desc'], style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))]))]),
      const SizedBox(height: AppSpacing.lg),
      Text('Filtros Aplicados', style: theme.textTheme.titleMedium),
      const SizedBox(height: AppSpacing.md),
      _PreviewRow(label: 'Formato', value: _selectedFormato?.toUpperCase()),
      _PreviewRow(label: 'Unidade', value: _selectedUnidadeId == 'all' ? 'Todas' : (_selectedUnidadeId == '1' ? 'Santa Thereza' : _selectedUnidadeId == '2' ? 'Palmas Medical' : 'Não definida')),
      _PreviewRow(label: 'Período', value: '${_dataInicio != null ? DateFormatter.format(_dataInicio!) : 'Início'} a ${_dataFim != null ? DateFormatter.format(_dataFim!) : 'Fim'}'),
      const SizedBox(height: AppSpacing.lg),
      Text('O relatório será gerado em background. Você será notificado quando estiver pronto para download.', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    ]))));
  }

  Future<void> _generateReport() async {
    setState(() => _isGenerating = true);
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) { setState(() => _isGenerating = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Relatório gerado com sucesso!'))); }
  }
}

class _PreviewRow extends StatelessWidget { final String label; final String value;
  const _PreviewRow({required this.label, required this.value});
  @override Widget build(BuildContext context) { final theme = Theme.of(context); return Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs), child: Row(children: [SizedBox(width: 100, child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))), Text(value, style: theme.textTheme.bodyMedium)])); }
}