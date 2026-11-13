import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/paginated_table.dart';

class ContaDetalheScreen extends ConsumerStatefulWidget {
  final String contaId;
  const ContaDetalheScreen({super.key, required this.contaId});

  @override
  ConsumerState<ContaDetalheScreen> createState() => _ContaDetalheScreenState();
}

class _ContaDetalheScreenState extends ConsumerState<ContaDetalheScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  Map<String, dynamic>? _conta;
  List<Map<String, dynamic>> _itens = [];
  List<Map<String, dynamic>> _procedimentos = [];
  List<Map<String, dynamic>> _glosas = [];
  List<Map<String, dynamic>> _pagamentos = [];
  bool _isLoading = true;
  int _itensPage = 1;
  bool _itensHasMore = true;
  final ScrollController _itensScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadData();
    _itensScrollController.addListener(_onItensScroll);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _itensScrollController.dispose();
    super.dispose();
  }

  void _onItensScroll() {
    if (_itensScrollController.position.pixels >= _itensScrollController.position.maxScrollExtent - 200 && !_isLoading && _itensHasMore) {
      _loadItens(append: true);
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      final contaRes = await api.getConta(widget.contaId);
      if (mounted) {
        setState(() {
          _conta = contaRes;
          _isLoading = false;
        });
        _loadItens();
        _loadProcedimentos();
        _loadGlosas();
        _loadPagamentos();
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadItens({bool append = false}) async {
    // TODO: Implementar busca de itens da conta
  }

  Future<void> _loadProcedimentos() async {}
  Future<void> _loadGlosas() async {}
  Future<void> _loadPagamentos() async {}

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_isLoading) return Scaffold(appBar: AppBar(title: const Text('Detalhe da Conta')), body: const Center(child: CircularProgressIndicator()));
    final c = _conta ?? {};
    final status = c['status_conta'] as String? ?? '';
    final saldo = (Decimal.tryParse(c['valor_apresentado']?.toString() ?? '0') ?? Decimal.zero) -
        (Decimal.tryParse(c['valor_glosado']?.toString() ?? '0') ?? Decimal.zero) +
        (Decimal.tryParse(c['valor_recuperado']?.toString() ?? '0') ?? Decimal.zero) -
        (Decimal.tryParse(c['valor_pago']?.toString() ?? '0') ?? Decimal.zero);

    return Scaffold(
      appBar: AppBar(
        title: Text('${c['numero_conta']}/${c['numero_guia']}'),
        bottom: TabBar(controller: _tabController, tabs: const [
          Tab(text: 'Resumo', icon: Icon(Icons.dashboard_outlined)),
          Tab(text: 'Itens', icon: Icon(Icons.list_alt_outlined)),
          Tab(text: 'Glosas', icon: Icon(Icons.gavel_outlined)),
          Tab(text: 'Pagamentos', icon: Icon(Icons.payments_outlined)),
        ], isScrollable: true),
      ),
      body: TabBarView(controller: _tabController, children: [
        _buildResumo(theme, c, status, saldo),
        _buildItensTab(theme),
        _buildGlosasTab(theme),
        _buildPagamentosTab(theme),
      ]),
    );
  }

  Widget _buildResumo(ThemeData theme, Map<String, dynamic> c, String status, Decimal saldo) {
    return SingleChildScrollView(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Row(children: [
        CircleAvatar(backgroundColor: _getStatusColor(status, theme).withOpacity(0.2), child: Icon(_getStatusIcon(status), color: _getStatusColor(status, theme))),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${c['numero_conta']}/${c['numero_guia']}', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
          Text(_formatStatus(status), style: theme.textTheme.bodyMedium?.copyWith(color: _getStatusColor(status, theme), fontWeight: FontWeight.w500)),
        ])),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('Saldo', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          Text(CurrencyFormatter.format(saldo), style: theme.textTheme.headlineSmall?.copyWith(
            fontFamily: 'JetBrains Mono',
            color: saldo < Decimal.zero ? AppColors.error : AppColors.success,
            fontWeight: FontWeight.w600,
          )),
        ]),
      ]))),
      const SizedBox(height: AppSpacing.lg),
      LayoutBuilder(builder: (ctx, constraints) {
        final crossAxisCount = constraints.maxWidth > 900 ? 4 : 2;
        return GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: crossAxisCount, crossAxisSpacing: AppSpacing.md, mainAxisSpacing: AppSpacing.md, childAspectRatio: 1.6, children: [
          _StatCard(title: 'Apresentado', value: CurrencyFormatter.format(c['valor_apresentado']), icon: Icons.upload_outlined, color: theme.colorScheme.primary),
          _StatCard(title: 'Glosado', value: CurrencyFormatter.format(c['valor_glosado']), icon: Icons.remove_circle_outlined, color: AppColors.statusGlosaAplicada),
          _StatCard(title: 'Recuperado', value: CurrencyFormatter.format(c['valor_recuperado']), icon: Icons.add_circle_outlined, color: AppColors.success),
          _StatCard(title: 'Pago', value: CurrencyFormatter.format(c['valor_pago']), icon: Icons.check_circle_outlined, color: theme.colorScheme.secondary),
        ]);
      }),
      const SizedBox(height: AppSpacing.lg),
      Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.lg), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Informações', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.md),
        _InfoRow(label: 'Unidade', value: c['unidade_nome'] ?? ''),
        _InfoRow(label: 'Convênio', value: c['convenio_nome'] ?? 'Não informado'),
        _InfoRow(label: 'Paciente (ref)', value: c['paciente_ref'] ?? ''),
        _InfoRow(label: 'Atendimento', value: c['data_atendimento'] != null ? DateFormatter.format(DateTime.parse(c['data_atendimento'])) : ''),
        _InfoRow(label: 'Internação', value: c['data_internacao'] != null ? DateFormatter.format(DateTime.parse(c['data_internacao'])) : ''),
        _InfoRow(label: 'Alta', value: c['data_alta'] != null ? DateFormatter.format(DateTime.parse(c['data_alta'])) : ''),
        _InfoRow(label: 'Envio', value: c['data_envio'] != null ? DateFormatter.format(DateTime.parse(c['data_envio'])) : ''),
        _InfoRow(label: 'Arquivo Importação', value: c['arquivo_importacao']?['nome_original'] ?? ''),
      ]))),
    ]));
  }

  Widget _buildItensTab(ThemeData theme) => Center(child: Text('Itens - a implementar'));
  Widget _buildGlosasTab(ThemeData theme) => Center(child: Text('Glosas - a implementar'));
  Widget _buildPagamentosTab(ThemeData theme) => Center(child: Text('Pagamentos - a implementar'));

  Color _getStatusColor(String status, ThemeData theme) {
    switch (status) { case 'recebida': return theme.colorScheme.info; case 'processada': return theme.colorScheme.primary; case 'com_glosa': return AppColors.statusGlosaAplicada; case 'em_recurso': return theme.colorScheme.tertiary; case 'quitada': return AppColors.success; case 'cancelada': return theme.colorScheme.onSurfaceVariant; default: return theme.colorScheme.onSurfaceVariant; }
  }
  IconData _getStatusIcon(String status) { switch (status) { case 'recebida': return Icons.inbox_outlined; case 'processada': return Icons.check_outlined; case 'com_glosa': return Icons.warning_amber_outlined; case 'em_recurso': return Icons.gavel_outlined; case 'quitada': return Icons.check_circle_outlined; case 'cancelada': return Icons.cancel_outlined; default: return Icons.help_outline; } }
  String _formatStatus(String status) => status.split('_').map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
}

class _StatCard extends StatelessWidget {
  final String title; final String value; final IconData icon; final Color color;
  const _StatCard({required this.title, required this.value, required this.icon, required this.color});
  @override Widget build(BuildContext context) { final theme = Theme.of(context); return Card(child: Padding(padding: const EdgeInsets.all(AppSpacing.md), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Row(children: [Container(padding: const EdgeInsets.all(AppSpacing.sm), decoration: BoxDecoration(color: color.withOpacity(0.15), borderRadius: BorderRadius.circular(AppRadius.md)), child: Icon(icon, color: color, size: 20)), const Spacer()]),
    const SizedBox(height: AppSpacing.md),
    Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, fontFamily: 'JetBrains Mono')),
    Text(title, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
  ]))); }
}
class _InfoRow extends StatelessWidget { final String label; final String value; const _InfoRow({required this.label, required this.value});
  @override Widget build(BuildContext context) { final theme = Theme.of(context); return Padding(padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 120, child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant))), Expanded(child: Text(value, style: theme.textTheme.bodyMedium, overflow: TextOverflow.ellipsis))])); }
}