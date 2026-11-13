import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart'
import '../../../core/network/api_client.dart'
import '../../../core/utils/formatters.dart'
import '../../../shared/widgets/filter_chips.dart'

class GlosaDetalheScreen extends ConsumerStatefulWidget {
  final String glosaId;
  const GlosaDetalheScreen({super.key, required this.glosaId});
  @override ConsumerState<GlosaDetalheScreen> createState() => _GlosaDetalheScreenState();
}

class _GlosaDetalheScreenState extends ConsumerState<GlosaDetalheScreen> {
  Map<String, dynamic>? _glosa;
  bool _isLoading = true;

  @override void initState() { super.initState(); _loadGlosa(); }

  Future<void> _loadGlosa() async {
    setState(() => _isLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      // TODO: Implementar endpoint GET /glosas/{id}
      // final res = await api.getGlosa(widget.glosaId);
      setState(() { _isLoading = false; });
    } catch (e) { if (mounted) setState(() => _isLoading = false); }
  }

  Future<void> _updateStatus(String status) async {
    try {
      final api = ref.read(apiClientProvider);
      await api.updateGlosa(widget.glosaId, {'status': status});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Status atualizado')));
      _loadGlosa();
    } catch (e) { ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e'))); }
  }

  @override Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_isLoading) return Scaffold(appBar: AppBar(title: const Text('Detalhe da Glosa')), body: const Center(child: CircularProgressIndicator()));
    final g = _glosa ?? {};
    final status = g['status'] as String? ?? '';

    return Scaffold(
      appBar: AppBar(title: Text('Glosa ${g['item_codigo'] ?? widget.glosaId}')),
      body: SingleChildScrollView(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Row(children: [
          GlosaStatusChips.build(status, isSelected: true),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${g['item_codigo'] ?? ''} - ${g['item_descricao'] ?? ''}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            Text('Conta: ${g['conta_numero'] ?? ''}', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ])),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(CurrencyFormatter.format(g['valor_glosado']), style: theme.textTheme.headlineSmall?.copyWith(fontFamily: 'JetBrains Mono', color: AppColors.statusGlosaAplicada, fontWeight: FontWeight.w600)),
            Text(CurrencyFormatter.format(g['valor_recuperado']), style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.success, fontFamily: 'JetBrains Mono')),
          ]),
        ]))),
        const SizedBox(height: AppSpacing.lg),
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Motivo', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          _InfoRow(label: 'Código', value: g['codigo_motivo'] ?? ''),
          _InfoRow(label: 'Descrição', value: g['descricao_motivo'] ?? ''),
          _InfoRow(label: 'Justificativa Operadora', value: g['justificativa_operadora'] ?? 'Não informada'),
        ]))),
        const SizedBox(height: AppSpacing.lg),
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('Ação do Hospital', style: theme.textTheme.titleLarge), DropdownButton<String>(value: status, items: const [DropdownMenuItem(value: 'aplicada', child: Text('Aplicada')), DropdownMenuItem(value: 'aceita', child: Text('Aceita')), DropdownMenuItem(value: 'nao_aceita', child: Text('Não Aceita')), DropdownMenuItem(value: 'em_recurso', child: Text('Em Recurso')), DropdownMenuItem(value: 'recuperada_parcial', child: Text('Recuperada Parcial')), DropdownMenuItem(value: 'recuperada_total', child: Text('Recuperada Total')), DropdownMenuItem(value: 'encerrada', child: Text('Encerrada'))], onChanged: (v) => v != null ? _updateStatus(v) : null)]),
          const SizedBox(height: AppSpacing.md),
          TextFormField(decoration: const InputDecoration(labelText: 'Justificativa', border: OutlineInputBorder(), hintText: 'Obrigatória para Aceita, Não Aceita, Em Recurso'), maxLines: 3, initialValue: g['justificativa']),
          const SizedBox(height: AppSpacing.md),
          Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () => _updateStatus('aceita'), icon: const Icon(Icons.check_circle), label: const Text('Aceitar'), style: OutlinedButton.styleFrom(foregroundColor: AppColors.success))), const SizedBox(width: AppSpacing.md), Expanded(child: OutlinedButton.icon(onPressed: () => _updateStatus('nao_aceita'), icon: const Icon(Icons.warning_amber), label: const Text('Não Aceitar'), style: OutlinedButton.styleFrom(foregroundColor: AppColors.statusGlosaAplicada))), const SizedBox(width: AppSpacing.md), Expanded(child: FilledButton.icon(onPressed: () => _updateStatus('em_recurso'), icon: const Icon(Icons.gavel), label: const Text('Em Recurso')))]),
        ]))),
        const SizedBox(height: AppSpacing.lg),
        Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Histórico de Alterações', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.md),
          Text('A implementar com django-simple-history', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]))),
      ])),
    );
  }
}

class _InfoRow extends StatelessWidget { final String label; final String value; const _InfoRow({required this.label, required this.value});
  @override Widget build(BuildContext context) { final theme = Theme.of(context); return Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 160, child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))), Expanded(child: Text(value, style: theme.textTheme.bodyMedium))])); }
}