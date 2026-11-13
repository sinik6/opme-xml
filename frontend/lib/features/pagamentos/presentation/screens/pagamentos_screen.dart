import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart'
import '../../../shared/widgets/paginated_table.dart'
import '../../../shared/widgets/filter_chips.dart'

class PagamentosScreen extends ConsumerStatefulWidget {
  const PagamentosScreen({super.key});
  @override ConsumerState<PagamentosScreen> createState() => _PagamentosScreenState();
}

class _PagamentosScreenState extends ConsumerState<PagamentosScreen> {
  List<Map<String, dynamic>> _pagamentos = [
    {'id': '1', 'conta': '12345/67890', 'unidade': 'Santa Thereza', 'convenio': 'Convênio A', 'data': '2026-01-15', 'valor': '50000.00', 'lote': 'LOTE-001'},
    {'id': '2', 'conta': '12346/67891', 'unidade': 'Palmas Medical', 'convenio': 'Convênio B', 'data': '2026-01-20', 'valor': '75000.00', 'lote': 'LOTE-002'},
    {'id': '3', 'conta': '12347/67892', 'unidade': 'Santa Thereza', 'convenio': 'Convênio A', 'data': '2026-02-01', 'valor': '30000.00', 'lote': 'LOTE-003'},
  ];
  bool _showForm = false;
  final _formKey = GlobalKey<FormState>();
  final _contaController = TextEditingController();
  final _valorController = TextEditingController();
  final _dataController = TextEditingController();
  final _loteController = TextEditingController();
  final _obsController = TextEditingController();

  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = _pagamentos.fold<Decimal>(Decimal.zero, (sum, p) => sum + (Decimal.tryParse(p['valor']) ?? Decimal.zero));

    return Scaffold(
      appBar: AppBar(title: const Text('Pagamentos'), actions: [IconButton(icon: const Icon(Icons.add), onPressed: () => setState(() => _showForm = true))]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Row(children: [
          _SummaryCard(title: 'Total Recebido', value: CurrencyFormatter.format(total), icon: Icons.attach_money, color: AppColors.success),
          const SizedBox(width: AppSpacing.md),
          _SummaryCard(title: 'Quantidade', value: '${_pagamentos.length}', icon: Icons.receipt_long, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.md),
          _SummaryCard(title: 'Média', value: CurrencyFormatter.format(_pagamentos.isEmpty ? Decimal.zero : total / _pagamentos.length), icon: Icons.analytics, color: theme.colorScheme.secondary),
        ])),
        if (_showForm) _buildForm(theme),
        Padding(padding: const EdgeInsets.all(AppSpacing.md), child: FilterChipGroup(label: 'Unidade', multiSelect: false, options: const [FilterChipOption(value: '1', label: 'Santa Thereza'), FilterChipOption(value: '2', label: 'Palmas Medical')], selectedValues: const {}, onChanged: (_) {})),
        Expanded(child: PaginatedTable<Map<String, dynamic>>(columns: const [
          DataColumn(label: Text('Conta/Guia')), DataColumn(label: Text('Unidade')), DataColumn(label: Text('Convênio')), DataColumn(label: Text('Data')), DataColumn(label: Text('Valor'), numeric: true), DataColumn(label: Text('Lote')), DataColumn(label: Text('Ações')),
        ], data: _pagamentos, rowBuilder: (item, index) => DataRow(cells: [
          DataCell(Text(item['conta'], style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500))),
          DataCell(Text(item['unidade'])),
          DataCell(Text(item['convenio'])),
          DataCell(Text(DateFormatter.format(DateTime.parse(item['data'])))),
          DataCell(Text(CurrencyFormatter.format(item['valor']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', fontWeight: FontWeight.w500, color: AppColors.success))),
          DataCell(Text(item['lote'])),
          DataCell(IconButton(icon: const Icon(Icons.visibility), onPressed: () {}, tooltip: 'Ver detalhes')),
        ]), emptyMessage: 'Nenhum pagamento registrado')),
      ]),
    );
  }

  Widget _buildForm(ThemeData theme) {
    return Card(margin: const EdgeInsets.all(AppSpacing.md), child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Form(key: _formKey, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Novo Pagamento', style: theme.textTheme.titleLarge), IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _showForm = false))]),
      const SizedBox(height: AppSpacing.md),
      Row(children: [Expanded(child: TextFormField(controller: _contaController, decoration: const InputDecoration(labelText: 'Conta/Guia *'), validator: (v) => v!.isEmpty ? 'Obrigatório' : null)), const SizedBox(width: AppSpacing.md), Expanded(child: TextFormField(controller: _valorController, decoration: const InputDecoration(labelText: 'Valor *', prefixText: 'R\$ '), keyboardType: TextInputType.number, validator: (v) => v!.isEmpty ? 'Obrigatório' : null))]),
      const SizedBox(height: AppSpacing.md),
      Row(children: [Expanded(child: TextFormField(controller: _dataController, decoration: const InputDecoration(labelText: 'Data *', prefixIcon: Icon(Icons.calendar_today)), readOnly: true, onTap: () async { final d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime.now()); if (d != null) _dataController.text = DateFormatter.format(d); }, validator: (v) => v!.isEmpty ? 'Obrigatório' : null)), const SizedBox(width: AppSpacing.md), Expanded(child: TextFormField(controller: _loteController, decoration: const InputDecoration(labelText: 'Lote'), validator: (v) => v!.isEmpty ? 'Obrigatório' : null))]),
      const SizedBox(height: AppSpacing.md),
      TextFormField(controller: _obsController, decoration: const InputDecoration(labelText: 'Observação'), maxLines: 2),
      const SizedBox(height: AppSpacing.md),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [TextButton(onPressed: () => setState(() { _showForm = false; _formKey.currentState?.reset(); }), child: const Text('Cancelar')), const SizedBox(width: AppSpacing.md), FilledButton.icon(onPressed: () { if (_formKey.currentState!.validate()) { setState(() { _pagamentos.add({'id': DateTime.now().millisecondsSinceEpoch.toString(), 'conta': _contaController.text, 'unidade': 'Santa Thereza', 'convenio': 'Convênio A', 'data': DateFormatter.formatForApi(DateTime.parse(_dataController.text)), 'valor': _valorController.text, 'lote': _loteController.text}); _showForm = false; _formKey.currentState?.reset(); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pagamento registrado'))); } } }, icon: const Icon(Icons.save), label: const Text('Salvar'))]),
    ]))));
  }
}

class _SummaryCard extends StatelessWidget { final String title; final String value; final IconData icon; final Color color;
  const _SummaryCard({required this.title, required this.value, required this.icon, required this.color});
  @override Widget build(BuildContext context) { final theme = Theme.of(context); return Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Container(padding: const EdgeInsets.all(AppSpacing.sm), decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(AppRadius.md)), child: Icon(icon, color: color, size: 20)), const Spacer()]), const SizedBox(height: AppSpacing.md), Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, fontFamily: 'JetBrains Mono')), Text(title, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))]))); }
}