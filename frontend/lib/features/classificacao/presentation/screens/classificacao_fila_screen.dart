import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/paginated_table.dart';
import '../../../../shared/widgets/filter_chips.dart';
import '../../../data/models/classificacao_revisao.dart';
import '../../providers/classificacao_revisao_providers.dart';

class ClassificacaoFilaScreen extends ConsumerStatefulWidget {
  const ClassificacaoFilaScreen({super.key});

  @override
  ConsumerState<ClassificacaoFilaScreen> createState() => _ClassificacaoFilaScreenState();
}

class _ClassificacaoFilaScreenState extends ConsumerState<ClassificacaoFilaScreen> {
  String? _selectedStatus = 'pendente';
  String? _selectedTipoSugerido;
  String? _selectedOrigem;
  String _searchQuery = '';
  int _currentPage = 1;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final estatisticasAsync = ref.watch(classificacaoEstatisticasProvider);
    final listaAsync = ref.watch(classificacaoRevisaoListProvider(
      page: _currentPage,
      pageSize: 20,
      status: _selectedStatus == 'todos' ? null : _selectedStatus,
      tipoSugerido: _selectedTipoSugerido == 'todos' ? null : _selectedTipoSugerido,
      classificacaoOrigem: _selectedOrigem == 'todos' ? null : _selectedOrigem,
      search: _searchQuery.isEmpty ? null : _searchQuery,
      ordering: '-criado_em',
    ));

    final confirmarAsync = ref.watch(confirmarClassificacaoProvider);
    final rejeitarAsync = ref.watch(rejeitarClassificacaoProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fila de Classificação'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () {
              ref.invalidate(classificacaoRevisaoListProvider);
              ref.invalidate(classificacaoEstatisticasProvider);
            },
            tooltip: 'Atualizar',
          ),
        ],
      ),
      body: Column(
        children: [
          // Estatísticas
          estatisticasAsync.when(
            data: (stats) => _EstatisticasCard(stats: stats.resumo),
            loading: () => const _EstatisticasCardSkeleton(),
            error: (e, _) => _EstatisticasError(error: e.toString()),
          ),

          // Filtros
          _buildFiltros(context),

          // Tabela
          Expanded(
            child: listaAsync.when(
              data: (response) {
                if (response.results.isEmpty) {
                  return _buildEmptyState(context);
                }
                return _buildTabela(
                  context,
                  response.results,
                  response.count,
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
                    const SizedBox(height: 16),
                    Text('Erro ao carregar fila', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Text(e.toString(), style: theme.textTheme.bodyMedium),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => ref.invalidate(classificacaoRevisaoListProvider),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Tentar Novamente'),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Paginação
          listaAsync.maybeWhen(
            data: (response) => _buildPaginacao(context, response),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildFiltros(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Busca
          SizedBox(
            width: 300,
            child: TextField(
              decoration: InputDecoration(
                labelText: 'Buscar',
                hintText: 'Código, descrição, conta...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
              onChanged: (value) {
                _searchQuery = value;
                _currentPage = 1;
              },
              onSubmitted: (_) => ref.invalidate(classificacaoRevisaoListProvider),
            ),
          ),

          // Status
          FilterChipGroup<String>(
            label: 'Status',
            options: const [
              FilterChipOption(value: 'todos', label: 'Todos'),
              FilterChipOption(value: 'pendente', label: 'Pendente'),
              FilterChipOption(value: 'em_analise', label: 'Em Análise'),
              FilterChipOption(value: 'concluido', label: 'Concluído'),
              FilterChipOption(value: 'rejeitado', label: 'Rejeitado'),
            ],
            selectedValues: _selectedStatus != null ? {_selectedStatus!} : {},
            onChanged: (values) {
              setState(() {
                _selectedStatus = values.first;
                _currentPage = 1;
              });
              ref.invalidate(classificacaoRevisaoListProvider);
            },
          ),

          // Tipo Sugerido
          FilterChipGroup<String>(
            label: 'Tipo Sugerido',
            options: const [
              FilterChipOption(value: 'todos', label: 'Todos'),
              FilterChipOption(value: 'opme', label: 'OPME'),
              FilterChipOption(value: 'medicamento', label: 'Medicamento'),
              FilterChipOption(value: 'material_comum', label: 'Material Comum'),
              FilterChipOption(value: 'taxa_diaria', label: 'Taxa/Diária'),
              FilterChipOption(value: 'agregado_mat_med_opme', label: 'Agregado OPME'),
              FilterChipOption(value: 'outro', label: 'Outro'),
            ],
            selectedValues: _selectedTipoSugerido != null ? {_selectedTipoSugerido!} : {},
            onChanged: (values) {
              setState(() {
                _selectedTipoSugerido = values.first;
                _currentPage = 1;
              });
              ref.invalidate(classificacaoRevisaoListProvider);
            },
          ),

          // Origem
          FilterChipGroup<String>(
            label: 'Origem',
            options: const [
              FilterChipOption(value: 'todos', label: 'Todos'),
              FilterChipOption(value: 'catalogo', label: 'Catálogo'),
              FilterChipOption(value: 'regex', label: 'Regex'),
              FilterChipOption(value: 'similaridade', label: 'Similaridade'),
              FilterChipOption(value: 'nao_classificado', label: 'Não Classificado'),
            ],
            selectedValues: _selectedOrigem != null ? {_selectedOrigem!} : {},
            onChanged: (values) {
              setState(() {
                _selectedOrigem = values.first;
                _currentPage = 1;
              });
              ref.invalidate(classificacaoRevisaoListProvider);
            },
          ),
        ],
      );
  }

  Widget _buildTabela(
    BuildContext context,
    List<ClassificacaoRevisao> itens,
    int totalCount,
  ) {
    return PaginatedTable<ClassificacaoRevisao>(
      columns: const [
        DataColumn(label: Text('Código')),
        DataColumn(label: Text('Descrição')),
        DataColumn(label: Text('Tipo Atual')),
        DataColumn(label: Text('Sugerido')),
        DataColumn(label: Text('Score'), numeric: true),
        DataColumn(label: Text('Origem')),
        DataColumn(label: Text('Valor'), numeric: true),
        DataColumn(label: Text('Conta')),
        DataColumn(label: Text('Ações')),
      ],
      data: itens,
      rowsPerPage: 20,
      rowBuilder: (item, index) => _buildRow(context, item),
      emptyMessage: 'Nenhum item na fila de classificação',
    );
  }

  DataRow _buildRow(BuildContext context, ClassificacaoRevisao item) {
    final theme = Theme.of(context);
    final score = item.scoreFinal;
    final isHighScore = score >= 80;
    final isLowScore = score < 50;

    return DataRow(
      color: WidgetStateProperty.resolveWith<Color?>(
        (states) {
          if (isLowScore) return theme.colorScheme.errorContainer.withOpacity(0.3);
          if (score >= 70) return theme.colorScheme.primaryContainer.withOpacity(0.2);
          return null;
        },
      ),
      cells: [
        DataCell(
          Text(
            item.codigoItem,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontFamily: 'JetBrains Mono',
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        DataCell(
          Tooltip(
            message: item.descricao,
            child: Text(
              item.descricao,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ),
        DataCell(_TipoItemChip(tipo: item.tipoSugerido)), // tipo atual não temos no modelo, usar sugerido
        DataCell(_TipoItemChip(tipo: item.tipoSugerido)),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${score}%',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: 'JetBrains Mono',
                  fontWeight: FontWeight.w600,
                  color: isHighScore ? AppColors.success : (isLowScore ? AppColors.error : AppColors.warning),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 80,
                child: LinearProgressIndicator(
                  value: score / 100,
                  minHeight: 4,
                  backgroundColor: theme.colorScheme.surfaceVariant,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isHighScore ? AppColors.success : (isLowScore ? AppColors.error : AppColors.warning),
                  ),
                ),
              ),
            ],
          ),
        ),
        DataCell(Text(item.classificacaoOrigem, style: theme.textTheme.bodySmall)),
        DataCell(
          Text(
            CurrencyFormatter.format(item.valor ?? '0'),
            style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'JetBrains Mono'),
          ),
        ),
        DataCell(Text(item.contaNumero, style: theme.textTheme.bodySmall)),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.tonalIcon(
                onPressed: confirmarAsync.isLoading
                    ? null
                    : () => _mostrarConfirmarDialog(context, item),
                icon: const Icon(Icons.check, size: 16),
                label: const Text('Confirmar'),
                style: FilledButton.styleFrom(
                  foregroundColor: AppColors.success,
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const SizedBox(width: 4),
              OutlinedButton.icon(
                onPressed: rejeitarAsync.isLoading
                    ? null
                    : () => _mostrarRejeitarDialog(context, item),
                icon: const Icon(Icons.close, size: 16),
                label: const Text('Rejeitar'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.assignment_turned_in, size: 64, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text('Nenhum item na fila', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'Todos os itens foram classificados automaticamente',
            style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildPaginacao(BuildContext context, ClassificacaoRevisaoListResponse response) {
    final totalPages = (response.count / 20).ceil();
    if (totalPages <= 1) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: _currentPage > 1
                ? () {
                    setState(() => _currentPage--);
                    ref.invalidate(classificacaoRevisaoListProvider);
                  }
                : null,
          ),
          Text('Página $_currentPage de $totalPages'),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: _currentPage < totalPages
                ? () {
                    setState(() => _currentPage++);
                    ref.invalidate(classificacaoRevisaoListProvider);
                  }
                : null,
          ),
        ],
      );
  }

  void _mostrarConfirmarDialog(BuildContext context, ClassificacaoRevisao item) {
    String? observacao;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmar Classificação'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Item: ${item.codigoItem}'),
            Text('Descrição: ${item.descricao}'),
            Text('Tipo sugerido: ${TipoItemHelper.format(item.tipoSugerido)}'),
            Text('Score: ${item.scoreFinal}%'),
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Observação (opcional)',
                hintText: 'Ex: Confirmado pela nota fiscal...',
              ),
              maxLines: 3,
              onChanged: (v) => observacao = v,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              final success = await ref.read(confirmarClassificacaoProvider.notifier).execute(
                id: item.id,
                tipoConfirmado: item.tipoSugerido,
                observacao: observacao,
              );
              if (success && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Classificação confirmada: ${TipoItemHelper.format(item.tipoSugerido)}')),
                );
              }
            },
            icon: const Icon(Icons.check),
            label: const Text('Confirmar'),
          ),
        ],
      ),
    );
  }

  void _mostrarRejeitarDialog(BuildContext context, ClassificacaoRevisao item) {
    String? observacao;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rejeitar Classificação'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Item: ${item.codigoItem}'),
            Text('Descrição: ${item.descricao}'),
            Text('Tipo sugerido: ${TipoItemHelper.format(item.tipoSugerido)}'),
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Motivo da rejeição',
                hintText: 'Ex: Item não é OPME, descrição incorreta...',
              ),
              maxLines: 3,
              onChanged: (v) => observacao = v,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(ctx);
              final success = await ref.read(rejeitarClassificacaoProvider.notifier).execute(
                id: item.id,
                observacao: observacao,
              );
              if (success && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Classificação rejeitada')),
                );
              }
            },
            icon: const Icon(Icons.close),
            label: const Text('Rejeitar'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
          ),
        ],
      ),
    );
  }
}

class _EstatisticasCard extends StatelessWidget {
  final ResumoEstatisticas stats;

  const _EstatisticasCard({required this.stats});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Estatísticas da Fila', style: theme.textTheme.titleLarge),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.md,
                children: [
                  _StatChip(
                    label: 'Total',
                    value: '${stats.total}',
                    icon: Icons.list_alt,
                    color: theme.colorScheme.primary,
                  ),
                  _StatChip(
                    label: 'Pendentes',
                    value: '${stats.pendentes}',
                    icon: Icons.pending,
                    color: AppColors.warning,
                  ),
                  _StatChip(
                    label: 'Em Análise',
                    value: '${stats.emAnalise}',
                    icon: Icons.visibility,
                    color: theme.colorScheme.tertiary,
                  ),
                  _StatChip(
                    label: 'Concluídas',
                    value: '${stats.concluidas}',
                    icon: Icons.check_circle,
                    color: AppColors.success,
                  ),
                  _StatChip(
                    label: 'Rejeitadas',
                    value: '${stats.rejeitadas}',
                    icon: Icons.cancel,
                    color: AppColors.error,
                  ),
                  _StatChip(
                    label: 'Score Médio',
                    value: '${stats.scoreMedio.toStringAsFixed(1)}%',
                    icon: Icons.analytics,
                    color: AppColors.info,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EstatisticasCardSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(height: 24, width: 200, color: Colors.grey[300]),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.md,
                children: List.generate(6, (i) => _StatChipSkeleton()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatChipSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 24, height: 24, color: Colors.grey[300]),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(height: 16, width: 60, color: Colors.grey[300]),
              Container(height: 12, width: 40, color: Colors.grey[300]),
            ],
          ),
        ],
      ),
    );
  }
}

class _EstatisticasError extends StatelessWidget {
  final String error;

  const _EstatisticasError({required this.error});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Icon(Icons.error, color: Theme.of(context).colorScheme.error),
              const SizedBox(width: 8),
              Expanded(child: Text('Erro ao carregar estatísticas: $error')),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _StatChip({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }
}

class _TipoItemChip extends StatelessWidget {
  final String tipo;

  const _TipoItemChip({required this.tipo});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, color) = _getTipoInfo(tipo);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  (String, Color) _getTipoInfo(String tipo) {
    switch (tipo) {
      case 'opme':
        return ('OPME', AppColors.error);
      case 'medicamento':
        return ('Medicamento', AppColors.info);
      case 'material_comum':
        return ('Material Comum', AppColors.success);
      case 'taxa_diaria':
        return ('Taxa/Diária', AppColors.tertiary);
      case 'agregado_mat_med_opme':
        return ('Agregado OPME', AppColors.warning);
      default:
        return ('Outro', Colors.grey);
    }
  }
}

class TipoItemHelper {
  static String format(String tipo) {
    switch (tipo) {
      case 'opme':
        return 'OPME';
      case 'medicamento':
        return 'Medicamento';
      case 'material_comum':
        return 'Material Comum';
      case 'taxa_diaria':
        return 'Taxa/Diária';
      case 'agregado_mat_med_opme':
        return 'Agregado OPME';
      default:
        return 'Outro';
    }
  }
}