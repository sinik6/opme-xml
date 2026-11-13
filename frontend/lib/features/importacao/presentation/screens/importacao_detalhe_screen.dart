import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/paginated_table.dart';
import '../../../shared/widgets/filter_chips.dart';

class ImportacaoDetalheScreen extends ConsumerStatefulWidget {
  final String importacaoId;

  const ImportacaoDetalheScreen({super.key, required this.importacaoId});

  @override
  ConsumerState<ImportacaoDetalheScreen> createState() => _ImportacaoDetalheScreenState();
}

class _ImportacaoDetalheScreenState extends ConsumerState<ImportacaoDetalheScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  Map<String, dynamic>? _importacao;
  Map<String, dynamic>? _conferencia;
  List<Map<String, dynamic>> _erros = [];
  bool _isLoading = true;
  int _errosPage = 1;
  bool _errosHasMore = true;
  final ScrollController _errosScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadData();
    _errosScrollController.addListener(_onErrosScroll);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _errosScrollController.dispose();
    super.dispose();
  }

  void _onErrosScroll() {
    if (_errosScrollController.position.pixels >= _errosScrollController.position.maxScrollExtent - 200 &&
        !_isLoading &&
        _errosHasMore) {
      _loadErros(append: true);
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      final [importacaoRes, conferenciaRes] = await Future.wait([
        api.getImportacao(widget.importacaoId),
        api.getImportacaoConferencia(widget.importacaoId),
      ]);
      
      if (mounted) {
        setState(() {
          _importacao = importacaoRes;
          _conferencia = conferenciaRes;
          _isLoading = false;
        });
        _loadErros();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao carregar: $e')),
        );
      }
    }
  }

  Future<void> _loadErros({bool append = false}) async {
    if (_isLoading) return;
    
    setState(() => _isLoading = true);
    
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.getImportacaoErros(widget.importacaoId, page: _errosPage);
      
      final results = (response['results'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ?? [];
      
      if (mounted) {
        setState(() {
          if (append) {
            _erros.addAll(results);
          } else {
            _erros = results;
          }
          _errosHasMore = response['next'] != null;
          _errosPage++;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isLoading && _importacao == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Detalhe da Importação')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final imp = _importacao ?? {};
    final conf = _conferencia ?? {};
    final status = imp['status'] as String? ?? '';
    final statusColor = _getStatusColor(status, theme);

    return Scaffold(
      appBar: AppBar(
        title: Text(imp['nome_original'] ?? 'Importação'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _loadData,
            tooltip: 'Atualizar',
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Resumo', icon: Icon(Icons.dashboard_outlined)),
            Tab(text: 'Conferência', icon: Icon(Icons.assessment_outlined)),
            Tab(text: 'Erros', icon: Icon(Icons.error_outline)),
            Tab(text: 'Itens', icon: Icon(Icons.list_alt_outlined)),
          ],
          isScrollable: true,
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : TabBarView(
              controller: _tabController,
              children: [
                _buildResumoTab(theme, imp, status, statusColor),
                _buildConferenciaTab(theme, conf),
                _buildErrosTab(theme),
                _buildItensTab(theme),
              ],
            ),
    );
  }

  Widget _buildResumoTab(ThemeData theme, Map<String, dynamic> imp, String status, Color statusColor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Status Header
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: Icon(
                      _getStatusIcon(status),
                      color: statusColor,
                      size: 32,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _formatStatus(status),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Progresso: ${imp['progresso_percentual']?.toStringAsFixed(1) ?? 0}%',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Linhas OK: ${imp['linhas_ok'] ?? 0}',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontFamily: 'JetBrains Mono',
                          fontWeight: FontWeight.w600,
                          color: AppColors.success,
                        ),
                      ),
                      Text(
                        'Linhas Erro: ${imp['linhas_erro'] ?? 0}',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontFamily: 'JetBrains Mono',
                          fontWeight: FontWeight.w600,
                          color: AppColors.error,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: AppSpacing.lg),

          // Cards de Totais
          LayoutBuilder(
            builder: (context, constraints) {
              final crossAxisCount = constraints.maxWidth > 900 ? 3 : 2;
              return GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: AppSpacing.md,
                mainAxisSpacing: AppSpacing.md,
                childAspectRatio: 1.8,
                children: [
                  _ResumoCard(
                    title: 'Valor Processado',
                    value: CurrencyFormatter.format(imp['soma_valor_processado']),
                    icon: Icons.upload_outlined,
                    color: theme.colorScheme.primary,
                    subtitle: 'Arquivo: ${CurrencyFormatter.format(conf['arquivo']?['valor_processado'])}',
                  ),
                  _ResumoCard(
                    title: 'Valor Liberado',
                    value: CurrencyFormatter.format(imp['soma_valor_liberado']),
                    icon: Icons.check_circle_outlined,
                    color: theme.colorScheme.secondary,
                    subtitle: 'Arquivo: ${CurrencyFormatter.format(conf['arquivo']?['valor_liberado'])}',
                  ),
                  _ResumoCard(
                    title: 'Valor Glosa',
                    value: CurrencyFormatter.format(imp['soma_valor_glosa']),
                    icon: Icons.remove_circle_outlined,
                    color: AppColors.statusGlosaAplicada,
                    subtitle: 'Arquivo: ${CurrencyFormatter.format(conf['arquivo']?['valor_glosa'])}',
                  ),
                  _ResumoCard(
                    title: 'Possíveis Duplicidades',
                    value: '${imp['linhas_possivel_duplicidade'] ?? 0}',
                    icon: Icons.content_copy_outlined,
                    color: theme.colorScheme.warning,
                  ),
                  _ResumoCard(
                    title: 'Agregado OPME',
                    value: '${imp['linhas_agregado_opme'] ?? 0} linhas',
                    icon: Icons.category_outlined,
                    color: AppColors.tertiary,
                    subtitle: 'Glosa: ${CurrencyFormatter.format(imp['valor_agregado_opme_glosa'])}',
                  ),
                  _ResumoCard(
                    title: 'Divergências',
                    value: '${(imp['divergencias_codigo_operadora'] ?? 0) + (imp['divergencias_rrg_soma'] ?? 0)}',
                    icon: Icons.warning_amber_outlined,
                    color: AppColors.error,
                    subtitle: 'Cod. Operadora: ${imp['divergencias_codigo_operadora']} | RRG: ${imp['divergencias_rrg_soma']}',
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: AppSpacing.lg),

          // Metadados
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Informações', style: theme.textTheme.titleLarge),
                  const SizedBox(height: AppSpacing.md),
                  _InfoRow(label: 'Unidade', value: imp['unidade_nome'] ?? ''),
                  _InfoRow(label: 'Convênio', value: imp['convenio_nome'] ?? 'Não informado'),
                  _InfoRow(label: 'Tipo', value: imp['tipo_arquivo_display'] ?? ''),
                  _InfoRow(label: 'Tamanho', value: _formatFileSize(imp['tamanho_bytes'] as int? ?? 0)),
                  _InfoRow(label: 'Hash SHA-256', value: imp['hash_sha256'] ?? '', monospace: true),
                  _InfoRow(label: 'Usuário', value: imp['usuario_nome'] ?? ''),
                  _InfoRow(label: 'Criado em', value: imp['criado_em'] != null 
                      ? DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.parse(imp['criado_em'])) 
                      : ''),
                  _InfoRow(label: 'Iniciado em', value: imp['iniciado_em'] != null 
                      ? DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.parse(imp['iniciado_em'])) 
                      : ''),
                  _InfoRow(label: 'Concluído em', value: imp['concluido_em'] != null 
                      ? DateFormat('dd/MM/yyyy HH:mm:ss').format(DateTime.parse(imp['concluido_em'])) 
                      : ''),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConferenciaTab(ThemeData theme, Map<String, dynamic> conf) {
    final arquivo = conf['arquivo'] as Map<String, dynamic>? ?? {};
    final banco = conf['banco'] as Map<String, dynamic>? ?? {};
    final divergencias = conf['divergencias'] as Map<String, dynamic>? ?? {};
    final bate = conf['bate'] as bool? ?? false;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            color: bate ? theme.colorScheme.successContainer : theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  Icon(
                    bate ? Icons.check_circle : Icons.error,
                    color: bate ? theme.colorScheme.success : theme.colorScheme.error,
                    size: 32,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bate ? 'Conferência OK' : 'Divergência Detectada',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: bate ? theme.colorScheme.success : theme.colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          bate
                              ? 'Os totais do arquivo conferem com o banco de dados.'
                              : 'Os totais do arquivo NÃO conferem com o banco. Verifique as divergências abaixo.',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: AppSpacing.lg),

          // Comparativo Arquivo vs Banco
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Comparativo: Arquivo vs Banco', style: theme.textTheme.titleLarge),
                  const SizedBox(height: AppSpacing.md),
                  _buildComparativoTable(theme, arquivo, banco),
                ],
              ),
            ),
          ),

          const SizedBox(height: AppSpacing.lg),

          // Divergências
          if ((divergencias['regra_processado_menos_liberado_igual_glosa'] as int? ?? 0) > 0 ||
              (divergencias['codigo_operadora'] as int? ?? 0) > 0 ||
              (divergencias['rrg_soma'] as int? ?? 0) > 0)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Divergências Detectadas', style: theme.textTheme.titleLarge),
                    const SizedBox(height: AppSpacing.md),
                    _DivergenciaRow(
                      label: 'Regra Processado − Liberado = Glosa',
                      count: divergencias['regra_processado_menos_liberado_igual_glosa'] as int? ?? 0,
                      color: AppColors.error,
                    ),
                    _DivergenciaRow(
                      label: 'Código Operadora divergente',
                      count: divergencias['codigo_operadora'] as int? ?? 0,
                      color: theme.colorScheme.warning,
                    ),
                    _DivergenciaRow(
                      label: 'RRG + Mantido ≠ Glosa',
                      count: divergencias['rrg_soma'] as int? ?? 0,
                      color: theme.colorScheme.warning,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildComparativoTable(ThemeData theme, Map<String, dynamic> arquivo, Map<String, dynamic> banco) {
    final rows = [
      {'label': 'Valor Processado', 'arquivo': arquivo['valor_processado'], 'banco': banco['valor_processado']},
      {'label': 'Valor Liberado', 'arquivo': arquivo['valor_liberado'], 'banco': banco['valor_liberado']},
      {'label': 'Valor Glosa', 'arquivo': arquivo['valor_glosa'], 'banco': banco['valor_glosa']},
    ];

    return DataTable(
      columns: const [
        DataColumn(label: Text('Campo')),
        DataColumn(label: Text('Arquivo'), numeric: true),
        DataColumn(label: Text('Banco'), numeric: true),
        DataColumn(label: Text('Diferença'), numeric: true),
        DataColumn(label: Text('Status')),
      ],
      rows: rows.map((r) {
        final arquivoVal = Decimal.tryParse(r['arquivo']?.toString() ?? '0') ?? Decimal.zero;
        final bancoVal = Decimal.tryParse(r['banco']?.toString() ?? '0') ?? Decimal.zero;
        final diff = (arquivoVal - bancoVal).abs();
        final ok = diff <= Decimal.parse('0.01');

        return DataRow(
          cells: [
            DataCell(Text(r['label']!, style: theme.textTheme.bodyMedium)),
            DataCell(Text(CurrencyFormatter.format(r['arquivo']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))),
            DataCell(Text(CurrencyFormatter.format(r['banco']), style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))),
            DataCell(Text(CurrencyFormatter.format(diff), style: theme.textTheme.bodyMedium?.copyWith(
              fontFamily: 'JetBrains Mono',
              color: ok ? AppColors.success : AppColors.error,
            ))),
            DataCell(ok
                ? Icon(Icons.check_circle, color: AppColors.success, size: 20)
                : Icon(Icons.error, color: AppColors.error, size: 20)),
          ],
        );
      }).toList(),
    );
  }

  Widget _buildErrosTab(ThemeData theme) {
    return Column(
      children: [
        if (_erros.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_outline, size: 64, color: AppColors.success.withOpacity(0.5)),
                  const SizedBox(height: AppSpacing.md),
                  Text('Nenhum erro de importação', style: theme.textTheme.bodyLarge),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: PaginatedTable<Map<String, dynamic>>(
              scrollController: _errosScrollController,
              columns: const [
                DataColumn(label: Text('Linha'), numeric: true),
                DataColumn(label: Text('Coluna')),
                DataColumn(label: Text('Campo')),
                DataColumn(label: Text('Motivo')),
                DataColumn(label: Text('Valor Encontrado')),
              ],
              data: _erros,
              rowBuilder: (item, index) => DataRow(
                cells: [
                  DataCell(Text('${item['linha_numero']}', style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'))),
                  DataCell(Text(item['coluna'] ?? '')),
                  DataCell(Text(item['campo_sistema'] ?? '', style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono', fontSize: 12))),
                  DataCell(Text(item['motivo'] ?? '')),
                  DataCell(
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: Text(
                        item['valor_encontrado'] ?? '',
                        style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'JetBrains Mono'),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
              isLoading: _isLoading,
              hasMore: _errosHasMore,
              onLoadMore: _isLoading ? null : () => _loadErros(append: true),
              emptyMessage: 'Nenhum erro',
            ),
          ),
      ],
    );
  }

  Widget _buildItensTab(ThemeData theme) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.list_alt_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withOpacity(0.3)),
          const SizedBox(height: AppSpacing.md),
          Text('Itens da importação', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          Text('Acesse a tela de Busca filtrando por esta importação', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            onPressed: () => context.go('/busca?importacao=${widget.importacaoId}'),
            icon: const Icon(Icons.search),
            label: const Text('Buscar Itens'),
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

  IconData _getStatusIcon(String status) {
    switch (status) {
      case 'recebido': return Icons.inbox_outlined;
      case 'processando': return Icons.sync_outlined;
      case 'concluido': return Icons.check_circle_outlined;
      case 'concluido_com_erros': return Icons.warning_amber_outlined;
      case 'falhou': return Icons.error_outlined;
      default: return Icons.help_outline;
    }
  }

  String _formatStatus(String status) {
    return status
        .split('_')
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }
}

class _ResumoCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String? subtitle;

  const _ResumoCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const Spacer(),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(value, style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontFamily: 'JetBrains Mono',
            )),
            const SizedBox(height: AppSpacing.xs),
            Text(title, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            if (subtitle != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant.withOpacity(0.7))),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;

  const _InfoRow({required this.label, required this.value, this.monospace = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: monospace ? 'JetBrains Mono' : null,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _DivergenciaRow extends StatelessWidget {
  final String label;
  final int count;
  final Color color;

  const _DivergenciaRow({required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text('$count', style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: color,
            fontFamily: 'JetBrains Mono',
          )),
        ],
      ),
    );
  }
}