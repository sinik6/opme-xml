import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:decimal/decimal.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/filter_chips.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  Map<String, dynamic>? _dashboardData;
  bool _isLoading = true;
  String? _selectedUnidadeId;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard() async {
    setState(() => _isLoading = true);
    try {
      final api = ref.read(apiClientProvider);
      final data = await api.getDashboardResumo();
      if (mounted) {
        setState(() {
          _dashboardData = data;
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          // Seletor de Unidade
          Consumer(
            builder: (context, ref, _) {
              return _UnidadeSelector(
                selectedId: _selectedUnidadeId,
                onChanged: (id) {
                  setState(() => _selectedUnidadeId = id);
                  _loadDashboard();
                },
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _loadDashboard,
            tooltip: 'Atualizar',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadDashboard,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Cards de Resumo
                    _buildSummaryCards(theme),
                    const SizedBox(height: AppSpacing.xl),

                    // Gráficos
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: _buildGlosaPorMesChart(theme),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: _buildGlosaPorMotivoChart(theme),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),

                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildGlosaPorConvenioChart(theme),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        Expanded(
                          child: _buildGlosaPorUnidadeChart(theme),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xl),

                    // Ações rápidas
                    _buildQuickActions(theme),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildSummaryCards(ThemeData theme) {
    final data = _dashboardData ?? {};
    final cards = [
      _SummaryCardData(
        title: 'Apresentado',
        value: CurrencyFormatter.format(data['valor_apresentado'] ?? 0),
        icon: Icons.upload_outlined,
        color: theme.colorScheme.primary,
        trend: '+12%',
        trendPositive: true,
      ),
      _SummaryCardData(
        title: 'Glosado',
        value: CurrencyFormatter.format(data['valor_glosado'] ?? 0),
        icon: Icons.remove_circle_outline,
        color: AppColors.statusGlosaAplicada,
        trend: '-5%',
        trendPositive: true,
      ),
      _SummaryCardData(
        title: 'Recuperado',
        value: CurrencyFormatter.format(data['valor_recuperado'] ?? 0),
        icon: Icons.add_circle_outline,
        color: AppColors.success,
        trend: '+23%',
        trendPositive: true,
      ),
      _SummaryCardData(
        title: 'Pago',
        value: CurrencyFormatter.format(data['valor_pago'] ?? 0),
        icon: Icons.check_circle_outline,
        color: theme.colorScheme.secondary,
        trend: '+8%',
        trendPositive: true,
      ),
      _SummaryCardData(
        title: '% Glosa',
        value: '${(data['percentual_glosa'] ?? 0).toStringAsFixed(1)}%',
        icon: Icons.percent,
        color: theme.colorScheme.tertiary,
        trend: '1.2pp',
        trendPositive: false,
      ),
      _SummaryCardData(
        title: '% Recuperação',
        value: '${(data['percentual_recuperacao'] ?? 0).toStringAsFixed(1)}%',
        icon: Icons.trending_up,
        color: AppColors.info,
        trend: '+3pp',
        trendPositive: true,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth > 1200 ? 6 : constraints.maxWidth > 800 ? 3 : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            crossAxisSpacing: AppSpacing.md,
            mainAxisSpacing: AppSpacing.md,
            childAspectRatio: 1.6,
          ),
          itemCount: cards.length,
          itemBuilder: (context, index) => _SummaryCard(data: cards[index]),
        );
      },
    );
  }

  Widget _buildGlosaPorMesChart(ThemeData theme) {
    final data = _dashboardData?['glosa_por_mes'] as List<dynamic>? ?? [];
    
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Glosa por Mês', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 300,
              child: data.isEmpty
                  ? _emptyChart(theme, 'Sem dados de glosa por mês')
                  : LineChart(
                      LineChartData(
                        gridData: FlGridData(
                          show: true,
                          drawVerticalLine: false,
                          horizontalInterval: 100000,
                          getDrawingHorizontalLine: (value) => FlLine(
                            color: theme.colorScheme.outlineVariant,
                            strokeWidth: 1,
                          ),
                        ),
                        titlesData: FlTitlesData(
                          show: true,
                          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 30,
                              interval: 1,
                              getTitlesWidget: (value, meta) {
                                if (value.toInt() >= 0 && value.toInt() < data.length) {
                                  final item = data[value.toInt()] as Map<String, dynamic>;
                                  return SideTitleWidget(
                                    axisSide: meta.axisSide,
                                    child: Text(
                                      item['mes'] ?? '',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  );
                                }
                                return const SizedBox();
                              },
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 80,
                              getTitlesWidget: (value, meta) {
                                return Text(
                                  CurrencyFormatter.formatCompact(value),
                                  style: theme.textTheme.bodySmall,
                                );
                              },
                            ),
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        lineBarsData: [
                          LineChartBarData(
                            spots: data.asMap().entries.map((e) {
                              final item = e.value as Map<String, dynamic>;
                              return FlSpot(e.key.toDouble(), (item['valor'] as num?)?.toDouble() ?? 0);
                            }).toList(),
                            isCurved: true,
                            color: theme.colorScheme.primary,
                            barWidth: 3,
                            dotData: FlDotData(show: false),
                            belowBarData: BarAreaData(
                              show: true,
                              color: theme.colorScheme.primary.withValues(alpha: 0.1),
                            ),
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlosaPorMotivoChart(ThemeData theme) {
    final data = _dashboardData?['glosa_por_motivo'] as List<dynamic>? ?? [];
    
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Top Motivos', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 300,
              child: data.isEmpty
                  ? _emptyChart(theme, 'Sem dados de motivos')
                  : PieChart(
                      PieChartData(
                        sections: data.take(5).map((item) {
                          final m = item as Map<String, dynamic>;
                          return PieChartSectionData(
                            color: _getColorForIndex(data.indexOf(item)),
                            value: (m['valor'] as num?)?.toDouble() ?? 0,
                            title: '${(m['percentual'] as num?)?.toStringAsFixed(1) ?? '0'}%',
                            radius: 80,
                            titleStyle: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }).toList(),
                        sectionsSpace: 2,
                        centerSpaceRadius: 40,
                      ),
                    ),
              ),
            ),
            if (data.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: data.take(5).map((item) {
                  final m = item as Map<String, dynamic>;
                  final idx = data.indexOf(item);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: _getColorForIndex(idx),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${m['codigo']} - ${m['descricao']}',
                        style: theme.textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildGlosaPorConvenioChart(ThemeData theme) {
    final data = _dashboardData?['glosa_por_convenio'] as List<dynamic>? ?? [];
    
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Por Convênio', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 300,
              child: data.isEmpty
                  ? _emptyChart(theme, 'Sem dados por convênio')
                  : BarChart(
                      BarChartData(
                        alignment: BarChartAlignment.spaceAround,
                        maxY: data.map((e) => (e as Map)['valor'] as num).reduce((a, b) => a > b ? a : b).toDouble() * 1.2,
                        barTouchData: BarTouchData(enabled: true),
                        titlesData: FlTitlesData(
                          show: true,
                          rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (value, meta) {
                                if (value.toInt() >= 0 && value.toInt() < data.length) {
                                  return SideTitleWidget(
                                    axisSide: meta.axisSide,
                                    child: Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        (data[value.toInt()] as Map)['nome'] ?? '',
                                        style: theme.textTheme.bodySmall,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  );
                                }
                                return const SizedBox();
                              },
                              reservedSize: 60,
                            ),
                          ),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 60,
                              getTitlesWidget: (value, meta) {
                                return Text(
                                  CurrencyFormatter.formatCompact(value),
                                  style: theme.textTheme.bodySmall,
                                );
                              },
                            ),
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        barGroups: data.asMap().entries.map((e) {
                          final item = e.value as Map<String, dynamic>;
                          return BarChartGroupData(
                            x: e.key,
                            barRods: [
                              BarChartRodData(
                                toY: (item['valor'] as num?)?.toDouble() ?? 0,
                                color: theme.colorScheme.secondary,
                                width: 40,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlosaPorUnidadeChart(ThemeData theme) {
    final data = _dashboardData?['glosa_por_unidade'] as List<dynamic>? ?? [];
    
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Por Unidade', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              height: 300,
              child: data.isEmpty
                  ? _emptyChart(theme, 'Sem dados por unidade')
                  : ListView.builder(
                      itemCount: data.length,
                      itemBuilder: (context, index) {
                        final item = data[index] as Map<String, dynamic>;
                        final valor = (item['valor'] as num?)?.toDouble() ?? 0;
                        final total = data.fold<double>(0, (sum, e) => sum + ((e as Map)['valor'] as num?)?.toDouble() ?? 0);
                        final perc = total > 0 ? (valor / total * 100) : 0;
                        
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(item['nome'] ?? '', style: theme.textTheme.bodyMedium),
                                  Text('${perc.toStringAsFixed(1)}%', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                                ],
                              ),
                              const SizedBox(height: 4),
                              LinearProgressIndicator(
                                value: perc / 100,
                                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                                valueColor: AlwaysStoppedAnimation<Color>(theme.colorScheme.primary),
                                minHeight: 8,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickActions(ThemeData theme) {
    final actions = [
      _QuickAction(
        icon: Icons.cloud_upload_outlined,
        label: 'Importar Arquivo',
        subtitle: 'XLSX ou XML',
        onTap: () => context.go('/importar'),
        color: theme.colorScheme.primary,
      ),
      _QuickAction(
        icon: Icons.search_outlined,
        label: 'Buscar Itens',
        subtitle: 'Código, descrição, lote',
        onTap: () => context.go('/busca'),
        color: theme.colorScheme.secondary,
      ),
      _QuickAction(
        icon: Icons.gavel_outlined,
        label: 'Gerir Glosas',
        subtitle: 'Status, justificativa, lote',
        onTap: () => context.go('/glosas'),
        color: AppColors.statusGlosaAplicada,
      ),
      _QuickAction(
        icon: Icons.assignment_outlined,
        label: 'Relatórios',
        subtitle: 'Exportar XLSX, CSV, PDF',
        onTap: () => context.go('/relatorios'),
        color: theme.colorScheme.tertiary,
      ),
      _QuickAction(
        icon: Icons.category_outlined,
        label: 'Classificar Itens',
        subtitle: 'Fila de revisão',
        onTap: () => context.go('/classificacao'),
        color: AppColors.info,
      ),
      _QuickAction(
        icon: Icons.payments_outlined,
        label: 'Pagamentos',
        subtitle: 'Controle de recebidos',
        onTap: () => context.go('/pagamentos'),
        color: AppColors.success,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Ações Rápidas', style: theme.textTheme.titleLarge),
        const SizedBox(height: AppSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final crossAxisCount = constraints.maxWidth > 900 ? 3 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                crossAxisSpacing: AppSpacing.md,
                mainAxisSpacing: AppSpacing.md,
                childAspectRatio: 2.2,
              ),
              itemCount: actions.length,
              itemBuilder: (context, index) => _QuickActionCard(action: actions[index]),
            );
          },
        ),
      ],
    );
  }

  Color _getColorForIndex(int index) {
    const colors = [
      Color(0xFF0D47A1),
      Color(0xFF00796B),
      Color(0xFFE65100),
      Color(0xFF6A1B9A),
      Color(0xFFBF360C),
    ];
    return colors[index % colors.length];
  }

  Widget _emptyChart(ThemeData theme, String message) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.bar_chart_outlined, size: 64, color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3)),
          const SizedBox(height: AppSpacing.md),
          Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _SummaryCardData {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String trend;
  final bool trendPositive;

  const _SummaryCardData({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    required this.trend,
    required this.trendPositive,
  });
}

class _SummaryCard extends StatelessWidget {
  final _SummaryCardData data;

  const _SummaryCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: data.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Icon(data.icon, color: data.color, size: 24),
                ),
                const Spacer(),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      data.trendPositive ? Icons.trending_up : Icons.trending_down,
                      size: 14,
                      color: data.trendPositive ? AppColors.success : AppColors.error,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      data.trend,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: data.trendPositive ? AppColors.success : AppColors.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              data.value,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
                fontFamily: 'JetBrains Mono',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              data.title,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickAction {
  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  final Color color;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
    required this.color,
  });
}

class _QuickActionCard extends StatelessWidget {
  final _QuickAction action;

  const _QuickActionCard({required this.action});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Card(
      child: InkWell(
        onTap: action.onTap,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: action.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: Icon(action.icon, color: action.color, size: 28),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      action.label,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      action.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnidadeSelector extends ConsumerWidget {
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  const _UnidadeSelector({
    required this.selectedId,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // TODO: Buscar unidades da API
    final unidades = [
      {'id': '1', 'nome': 'Santa Thereza'},
      {'id': '2', 'nome': 'Palmas Medical'},
    ];

    return PopupMenuButton<String?>(
      initialValue: selectedId,
      onSelected: onChanged,
      itemBuilder: (context) => [
        const PopupMenuItem<String?>(
          value: null,
          child: Text('Todas as Unidades'),
        ),
        ...unidades.map((u) => PopupMenuItem<String?>(
          value: u['id'],
          child: Text(u['nome']!),
        )),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.business_outlined, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: AppSpacing.xs),
            Text(
              selectedId != null
                  ? unidades.firstWhere((u) => u['id'] == selectedId)['nome']!
                  : 'Todas as Unidades',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.keyboard_arrow_down, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}