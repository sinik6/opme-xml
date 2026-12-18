import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:opme_frontend/core/auth/auth_provider.dart';
import 'package:opme_frontend/core/network/api_client.dart';
import 'package:opme_frontend/core/theme/app_theme.dart';
import 'package:opme_frontend/core/utils/formatters.dart';
import 'package:opme_frontend/shared/widgets/animations.dart';

enum _DashboardPeriod {
  dias30('30d', '30 dias', 30),
  dias90('90d', '90 dias', 90),
  ano('ano', 'Ano atual', null),
  todos('todos', 'Todo período', null);

  final String key;
  final String label;
  final int? days;
  const _DashboardPeriod(this.key, this.label, this.days);
}

/// Painel Executivo do Sistema OPME (`SPEC.md` 3.2, 3.3 e `AC-07`).
///
/// Conectado a `GET /api/v1/dashboard/resumo/` e reativo ao seletor global
/// de unidade (`selectedUnidadeIdProvider` — `CONST-012`).
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  Map<String, dynamic>? _dashboardData;
  bool _isLoading = true;
  String? _errorMessage;
  _DashboardPeriod _selectedPeriod = _DashboardPeriod.todos;
  int _touchedPieIndex = -1;

  static const List<Color> _chartPalette = [
    AppColors.primary,
    AppColors.secondary,
    AppColors.tertiary,
    Color(0xFF0284C7),
    Color(0xFF7C3AED),
    Color(0xFFDC2626),
  ];

  @override
  void initState() {
    super.initState();
    Future.microtask(() => _loadDashboard());
  }

  (String? inicio, String? fim) _resolveDateRange(_DashboardPeriod period) {
    final now = DateTime.now();
    switch (period) {
      case _DashboardPeriod.dias30:
      case _DashboardPeriod.dias90:
        final start = now.subtract(Duration(days: period.days!));
        return (
          DateFormatter.formatForApi(start),
          DateFormatter.formatForApi(now),
        );
      case _DashboardPeriod.ano:
        final start = DateTime(now.year, 1, 1);
        return (
          DateFormatter.formatForApi(start),
          DateFormatter.formatForApi(now),
        );
      case _DashboardPeriod.todos:
        return (null, null);
    }
  }

  Future<void> _loadDashboard({
    int? unidadeOverride,
    bool useOverride = false,
  }) async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final unidadeId =
          useOverride ? unidadeOverride : ref.read(selectedUnidadeIdProvider);
      final range = _resolveDateRange(_selectedPeriod);

      final data = await api.getDashboardResumo(
        unidadeId: unidadeId,
        dataInicio: range.$1,
        dataFim: range.$2,
      );

      if (!mounted) return;
      setState(() {
        _dashboardData = data;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = ApiClient.extractErrorMessage(
          e,
          fallback: 'Não foi possível carregar os indicadores do dashboard.',
        );
      });
    }
  }

  double _toChartDouble(dynamic raw) {
    return CurrencyFormatter.toDecimal(raw).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int?>(selectedUnidadeIdProvider, (prev, next) {
      if (prev != next) {
        _loadDashboard(unidadeOverride: next, useOverride: true);
      }
    });

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final authState = ref.watch(authProvider);
    final selectedUnidadeId = ref.watch(selectedUnidadeIdProvider);
    final unidadesAsync = ref.watch(unidadesDisponiveisProvider);

    String unidadeLabel = 'Todas as unidades autorizadas';
    unidadesAsync.whenData((list) {
      if (selectedUnidadeId != null) {
        final found = list.where((u) => u.id == selectedUnidadeId);
        if (found.isNotEmpty) {
          unidadeLabel = found.first.nome;
        } else {
          unidadeLabel = 'Unidade #$selectedUnidadeId';
        }
      }
    });

    return Material(
      color: theme.scaffoldBackgroundColor,
      child: RefreshIndicator(
        onRefresh: _loadDashboard,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppSpacing.pageInsets(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildToolbarHeader(
                context,
                unidadeLabel: unidadeLabel,
                canImport: authState.podeImportar,
              ),
              const SizedBox(height: AppSpacingLg),
              if (_errorMessage != null) ...[
                _buildErrorBanner(context, cs),
                const SizedBox(height: AppSpacingLg),
              ],
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve:
                    const Interval(0.45, 1.0, curve: Curves.easeOutCubic),
                switchOutCurve:
                    const Interval(0.55, 1.0, curve: Curves.easeInCubic),
                child: _isLoading && _dashboardData == null
                    ? _buildLoadingSkeleton(context)
                    : _buildDashboardContent(context, authState),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToolbarHeader(
    BuildContext context, {
    required String unidadeLabel,
    required bool canImport,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Wrap(
      spacing: AppSpacingMd,
      runSpacing: AppSpacingMd,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.domain_rounded,
                  size: 16,
                  color: cs.primary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    unidadeLabel,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Indicadores consolidados de faturamento, glosas aplicadas e recuperação financeira.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadiusFull),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: _DashboardPeriod.values.map((period) {
                  final active = _selectedPeriod == period;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppRadiusFull),
                      onTap: () {
                        if (_selectedPeriod != period) {
                          setState(() => _selectedPeriod = period);
                          _loadDashboard();
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: active ? cs.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(AppRadiusFull),
                        ),
                        child: Text(
                          period.label,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: active ? cs.onPrimary : cs.onSurfaceVariant,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            IconButton.outlined(
              tooltip: 'Atualizar indicadores',
              onPressed: _isLoading ? null : () => _loadDashboard(),
              icon: _isLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 19),
            ),
            if (canImport)
              FilledButton.icon(
                onPressed: () => context.go('/importar'),
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: const Text('Importar Arquivo'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildErrorBanner(BuildContext context, ColorScheme cs) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacingMd),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.error.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: cs.error),
          const SizedBox(width: AppSpacingMd),
          Expanded(
            child: Text(
              _errorMessage!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton.icon(
            onPressed: _loadDashboard,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingSkeleton(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 1200
            ? 3
            : constraints.maxWidth >= 700
                ? 2
                : 1;
        return Column(
          key: const ValueKey('dashboard_skeleton'),
          children: [
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 6,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: AppSpacingMd,
                mainAxisSpacing: AppSpacingMd,
                mainAxisExtent: 146,
              ),
              itemBuilder: (_, __) => const SkeletonCard(height: 146),
            ),
            const SizedBox(height: AppSpacingLg),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 2,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: constraints.maxWidth >= 960 ? 2 : 1,
                crossAxisSpacing: AppSpacingMd,
                mainAxisSpacing: AppSpacingMd,
                mainAxisExtent: 340,
              ),
              itemBuilder: (_, __) => const SkeletonCard(height: 340),
            ),
          ],
        );
      },
    );
  }

  Widget _buildDashboardContent(BuildContext context, AuthState authState) {
    return Column(
      key: const ValueKey('dashboard_content'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildKpiSection(context),
        const SizedBox(height: AppSpacingXl),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 980;
            if (isWide) {
              return Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 7,
                        child: _buildGlosaPorMesChart(context),
                      ),
                      const SizedBox(width: AppSpacingLg),
                      Expanded(
                        flex: 5,
                        child: _buildGlosaPorMotivoChart(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacingLg),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildGlosaPorConvenioChart(context),
                      ),
                      const SizedBox(width: AppSpacingLg),
                      Expanded(
                        child: _buildGlosaPorUnidadeChart(context),
                      ),
                    ],
                  ),
                ],
              );
            }

            return Column(
              children: [
                _buildGlosaPorMesChart(context),
                const SizedBox(height: AppSpacingLg),
                _buildGlosaPorMotivoChart(context),
                const SizedBox(height: AppSpacingLg),
                _buildGlosaPorConvenioChart(context),
                const SizedBox(height: AppSpacingLg),
                _buildGlosaPorUnidadeChart(context),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacingXl),
        _buildQuickAccessSection(context, authState),
      ],
    );
  }

  Widget _buildKpiSection(BuildContext context) {
    final cs = context.colorScheme;
    final appColors = context.appColors;
    final data = _dashboardData ?? const <String, dynamic>{};

    final totalContas = NumberFormatter.formatInteger(data['total_contas'] ?? 0);
    final totalGlosas = NumberFormatter.formatInteger(data['total_glosas'] ?? 0);

    final cards = <Widget>[
      AnimatedKpiCard(
        title: 'Apresentado',
        numericValue: _toChartDouble(data['valor_apresentado']),
        isCurrency: true,
        subtitle: '$totalContas conta(s) médica(s)',
        icon: Icons.account_balance_wallet_outlined,
        accentColor: cs.primary,
        onTap: () => context.go('/contas'),
      ),
      AnimatedKpiCard(
        title: 'Glosado',
        numericValue: _toChartDouble(data['valor_glosado']),
        isCurrency: true,
        subtitle: '$totalGlosas glosa(s) identificada(s)',
        icon: Icons.gavel_rounded,
        accentColor: AppColors.statusGlosaAplicada,
        onTap: () => context.go('/glosas'),
      ),
      AnimatedKpiCard(
        title: 'Recuperado',
        numericValue: _toChartDouble(data['valor_recuperado']),
        isCurrency: true,
        subtitle: 'Recursos deferidos pelas operadoras',
        icon: Icons.published_with_changes_rounded,
        accentColor: appColors.success,
        onTap: () => context.go('/glosas'),
      ),
      AnimatedKpiCard(
        title: 'Pago',
        numericValue: _toChartDouble(data['valor_pago']),
        isCurrency: true,
        subtitle: 'Recebimentos liquidados',
        icon: Icons.payments_outlined,
        accentColor: cs.secondary,
        onTap: () => context.go('/contas'),
      ),
      AnimatedKpiCard(
        title: '% Glosa',
        numericValue: _toChartDouble(data['percentual_glosa']),
        isPercent: true,
        subtitle: 'Índice sobre faturamento apresentado',
        icon: Icons.pie_chart_outline_rounded,
        accentColor: appColors.warning,
      ),
      AnimatedKpiCard(
        title: '% Recuperação',
        numericValue: _toChartDouble(data['percentual_recuperacao']),
        isPercent: true,
        subtitle: 'Eficiência sobre total glosado',
        icon: Icons.trending_up_rounded,
        accentColor: appColors.info,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 1320
            ? 3
            : constraints.maxWidth >= 720
                ? 2
                : 1;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: cards.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: AppSpacingMd,
            mainAxisSpacing: AppSpacingMd,
            mainAxisExtent: 152,
          ),
          itemBuilder: (context, idx) => cards[idx],
        );
      },
    );
  }

  Widget _buildGlosaPorMesChart(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final rawList = _dashboardData?['glosa_por_mes'] as List? ?? const [];
    final items = rawList
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();

    double maxVal = 0;
    for (final item in items) {
      final val = _toChartDouble(item['valor']);
      if (val > maxVal) maxVal = val;
    }
    final safeMaxY = maxVal <= 0 ? 100.0 : maxVal * 1.22;
    final horizontalInterval = safeMaxY / 4;

    return _ChartCardContainer(
      title: 'Evolução de Glosas por Competência',
      subtitle: 'Série mensal de valores glosados nas contas auditadas',
      icon: Icons.timeline_rounded,
      child: SizedBox(
        height: 290,
        child: items.isEmpty
            ? _buildEmptyChartState(
                context,
                'Sem dados mensais de glosa no período selecionado',
              )
            : Padding(
                padding: const EdgeInsets.only(right: 14, top: 10),
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: items.length == 1
                        ? 1.0
                        : (items.length - 1).toDouble(),
                    minY: 0,
                    maxY: safeMaxY,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: horizontalInterval,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: cs.outlineVariant,
                        strokeWidth: 1,
                        dashArray: const [4, 4],
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    lineTouchData: LineTouchData(
                      handleBuiltInTouches: true,
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (_) => AppColors.primary,
                        getTooltipItems: (touchedSpots) {
                          return touchedSpots.map((spot) {
                            final idx = spot.x.round().clamp(0, items.length - 1);
                            final rawMes = items[idx]['mes']?.toString() ?? '';
                            final mesLabel =
                                DateFormatter.formatMonthYear(rawMes);
                            final valorFmt =
                                CurrencyFormatter.format(items[idx]['valor']);
                            return LineTooltipItem(
                              '${mesLabel.isNotEmpty ? mesLabel : rawMes}\n',
                              AppTypography.labelSmall.copyWith(
                                color: Colors.white70,
                              ),
                              children: [
                                TextSpan(
                                  text: valorFmt,
                                  style: AppTypography.monetarySmall.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            );
                          }).toList();
                        },
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 78,
                          interval: horizontalInterval,
                          getTitlesWidget: (value, meta) {
                            if (value < 0) return const SizedBox.shrink();
                            return SideTitleWidget(
                              axisSide: meta.axisSide,
                              child: Text(
                                CurrencyFormatter.formatCompact(value),
                                style: AppTypography.monetarySmall.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontSize: 11,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 32,
                          interval: 1,
                          getTitlesWidget: (value, meta) {
                            final idx = value.toInt();
                            if ((value - idx).abs() > 0.01 ||
                                idx < 0 ||
                                idx >= items.length) {
                              return const SizedBox.shrink();
                            }
                            final rawMes = items[idx]['mes']?.toString() ?? '';
                            final label = DateFormatter.formatMonthYear(rawMes);
                            return SideTitleWidget(
                              axisSide: meta.axisSide,
                              space: 8,
                              child: Text(
                                label.isNotEmpty ? label : rawMes,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: items.length == 1
                            ? [
                                FlSpot(0, _toChartDouble(items[0]['valor'])),
                                FlSpot(1, _toChartDouble(items[0]['valor'])),
                              ]
                            : items.asMap().entries.map((entry) {
                                return FlSpot(
                                  entry.key.toDouble(),
                                  _toChartDouble(entry.value['valor']),
                                );
                              }).toList(),
                        isCurved: items.length > 2,
                        preventCurveOverShooting: true,
                        color: cs.primary,
                        barWidth: 3,
                        dotData: FlDotData(
                          show: true,
                          getDotPainter: (spot, _, __, index) {
                            if (items.length == 1 && index == 1) {
                              return FlDotCirclePainter(
                                radius: 0,
                                color: Colors.transparent,
                                strokeWidth: 0,
                              );
                            }
                            return FlDotCirclePainter(
                              radius: 4,
                              color: cs.primary,
                              strokeWidth: 2,
                              strokeColor: cs.surface,
                            );
                          },
                        ),
                        belowBarData: BarAreaData(
                          show: true,
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              cs.primary.withValues(alpha: 0.24),
                              cs.primary.withValues(alpha: 0.01),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  duration: const Duration(milliseconds: 300),
                ),
              ),
      ),
    );
  }

  Widget _buildGlosaPorMotivoChart(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final rawList = _dashboardData?['glosa_por_motivo'] as List? ?? const [];
    final items = rawList
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .take(5)
        .toList();

    return _ChartCardContainer(
      title: 'Principais Motivos de Glosa',
      subtitle: 'Participação financeira dos códigos ANS/TISS mais recorrentes',
      icon: Icons.donut_large_rounded,
      child: SizedBox(
        height: 290,
        child: items.isEmpty
            ? _buildEmptyChartState(
                context,
                'Nenhum motivo de glosa apurado para o filtro atual',
              )
            : Column(
                children: [
                  SizedBox(
                    height: 165,
                    child: PieChart(
                      PieChartData(
                        pieTouchData: PieTouchData(
                          touchCallback: (event, pieTouchResponse) {
                            setState(() {
                              if (!event.isInterestedForInteractions ||
                                  pieTouchResponse == null ||
                                  pieTouchResponse.touchedSection == null) {
                                _touchedPieIndex = -1;
                                return;
                              }
                              _touchedPieIndex = pieTouchResponse
                                  .touchedSection!.touchedSectionIndex;
                            });
                          },
                        ),
                        sectionsSpace: 2,
                        centerSpaceRadius: 34,
                        sections: items.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final m = entry.value;
                          final isTouched = idx == _touchedPieIndex;
                          final val = _toChartDouble(m['valor']);
                          final pct = _toChartDouble(m['percentual']);
                          final color =
                              _chartPalette[idx % _chartPalette.length];

                          return PieChartSectionData(
                            color: color,
                            value: val <= 0 ? 0.01 : val,
                            radius: isTouched ? 54 : 46,
                            title: pct >= 7
                                ? NumberFormatter.formatPercent(
                                    pct,
                                    decimalDigits: 1,
                                  )
                                : '',
                            titleStyle: AppTypography.monetarySmall.copyWith(
                              color: Colors.white,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                            badgeWidget: isTouched
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary,
                                      borderRadius:
                                          BorderRadius.circular(AppRadiusSm),
                                    ),
                                    child: Text(
                                      CurrencyFormatter.format(m['valor']),
                                      style:
                                          AppTypography.monetarySmall.copyWith(
                                        color: Colors.white,
                                        fontSize: 11,
                                      ),
                                    ),
                                  )
                                : null,
                            badgePositionPercentageOffset: 1.25,
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacingSm),
                  Expanded(
                    child: ListView.separated(
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 5),
                      itemBuilder: (context, idx) {
                        final m = items[idx];
                        final color = _chartPalette[idx % _chartPalette.length];
                        final codigo = m['codigo']?.toString() ?? '—';
                        final desc = m['descricao']?.toString() ?? '';
                        return Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '$codigo · $desc',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurface,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              CurrencyFormatter.format(m['valor']),
                              style: AppTypography.monetarySmall.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildGlosaPorConvenioChart(BuildContext context) {
    final rawList = _dashboardData?['glosa_por_convenio'] as List? ?? const [];
    final items = rawList
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .take(6)
        .toList();

    return _ChartCardContainer(
      title: 'Glosas por Convênio / Operadora',
      subtitle: 'Volume glosado acumulado por fonte pagadora',
      icon: Icons.handshake_outlined,
      child: SizedBox(
        height: 270,
        child: items.isEmpty
            ? _buildEmptyChartState(
                context,
                'Sem glosas agrupadas por convênio no período',
              )
            : _buildInteractiveBarChart(
                context,
                items: items,
                barColor: context.colorScheme.secondary,
              ),
      ),
    );
  }

  Widget _buildGlosaPorUnidadeChart(BuildContext context) {
    final rawList = _dashboardData?['glosa_por_unidade'] as List? ?? const [];
    final items = rawList
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .take(6)
        .toList();

    return _ChartCardContainer(
      title: 'Glosas por Unidade Hospitalar',
      subtitle: 'Comparativo financeiro entre hospitais acessíveis',
      icon: Icons.local_hospital_outlined,
      child: SizedBox(
        height: 270,
        child: items.isEmpty
            ? _buildEmptyChartState(
                context,
                'Sem glosas agrupadas por unidade no período',
              )
            : _buildInteractiveBarChart(
                context,
                items: items,
                barColor: context.colorScheme.primary,
              ),
      ),
    );
  }

  Widget _buildInteractiveBarChart(
    BuildContext context, {
    required List<Map<String, dynamic>> items,
    required Color barColor,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    double maxVal = 0;
    for (final item in items) {
      final val = _toChartDouble(item['valor']);
      if (val > maxVal) maxVal = val;
    }
    final safeMaxY = maxVal <= 0 ? 100.0 : maxVal * 1.24;
    final interval = safeMaxY / 4;

    return Padding(
      padding: const EdgeInsets.only(top: 12, right: 12),
      child: BarChart(
        BarChartData(
          maxY: safeMaxY,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: interval,
            getDrawingHorizontalLine: (_) => FlLine(
              color: cs.outlineVariant,
              strokeWidth: 1,
              dashArray: const [4, 4],
            ),
          ),
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => const Color(0xFF0F172A),
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final idx = group.x.clamp(0, items.length - 1);
                final nome = items[idx]['nome']?.toString() ?? '—';
                final valorFmt = CurrencyFormatter.format(items[idx]['valor']);
                return BarTooltipItem(
                  '$nome\n',
                  AppTypography.labelSmall.copyWith(color: Colors.white70),
                  children: [
                    TextSpan(
                      text: valorFmt,
                      style: AppTypography.monetarySmall.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 78,
                interval: interval,
                getTitlesWidget: (value, meta) {
                  return SideTitleWidget(
                    axisSide: meta.axisSide,
                    child: Text(
                      CurrencyFormatter.formatCompact(value),
                      style: AppTypography.monetarySmall.copyWith(
                        color: cs.onSurfaceVariant,
                        fontSize: 11,
                      ),
                    ),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 42,
                getTitlesWidget: (value, meta) {
                  final idx = value.toInt();
                  if (idx < 0 || idx >= items.length) {
                    return const SizedBox.shrink();
                  }
                  final nome = items[idx]['nome']?.toString() ?? '';
                  return SideTitleWidget(
                    axisSide: meta.axisSide,
                    space: 6,
                    child: SizedBox(
                      width: math.max(54, 240 / items.length),
                      child: Text(
                        StringFormatter.truncate(nome, 16),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          barGroups: items.asMap().entries.map((entry) {
            final y = _toChartDouble(entry.value['valor']);
            return BarChartGroupData(
              x: entry.key,
              barRods: [
                BarChartRodData(
                  toY: y,
                  width: items.length > 4 ? 24 : 34,
                  color: barColor,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(6),
                  ),
                  backDrawRodData: BackgroundBarChartRodData(
                    show: true,
                    toY: safeMaxY,
                    color: cs.surfaceContainerHigh.withValues(alpha: 0.45),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
        swapAnimationDuration: const Duration(milliseconds: 280),
      ),
    );
  }

  Widget _buildQuickAccessSection(BuildContext context, AuthState authState) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final appColors = context.appColors;

    final shortcuts = <_ShortcutSpec>[
      if (authState.podeImportar)
        _ShortcutSpec(
          icon: Icons.cloud_upload_outlined,
          title: 'Importar Demonstrativo',
          subtitle: 'Enviar XLSX, XML TISS ou PDF com validação SHA-256',
          route: '/importar',
          color: cs.primary,
        )
      else
        _ShortcutSpec(
          icon: Icons.folder_zip_outlined,
          title: 'Histórico de Importações',
          subtitle: 'Conferência matemática e auditoria de lotes',
          route: '/importacoes',
          color: cs.primary,
        ),
      _ShortcutSpec(
        icon: Icons.manage_search_rounded,
        title: 'Busca Rápida de Itens',
        subtitle: 'Código TUSS, descrição OPME, ANVISA ou lote',
        route: '/busca',
        color: cs.secondary,
      ),
      const _ShortcutSpec(
        icon: Icons.gavel_outlined,
        title: 'Conferência de Glosas',
        subtitle: 'Itens mais glosados por competência e materiais SERVIR',
        route: '/glosas',
        color: AppColors.statusGlosaAplicada,
      ),
      _ShortcutSpec(
        icon: Icons.auto_awesome_mosaic_outlined,
        title: 'Classificação OPME',
        subtitle: 'Fila de revisão assistida e catálogo mestre',
        route: '/classificacao',
        color: appColors.info,
      ),
      _ShortcutSpec(
        icon: Icons.account_tree_outlined,
        title: 'Mapeamento de Colunas',
        subtitle: 'Perfis por operadora e auto-detecção XLSX/XML',
        route: '/mapeamentos',
        color: cs.tertiary,
      ),
      _ShortcutSpec(
        icon: Icons.assessment_outlined,
        title: 'Relatórios Executivos',
        subtitle: 'Exportação assíncrona em PDF, XLSX e CSV',
        route: '/relatorios',
        color: appColors.success,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Acesso Rápido Operacional',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacingMd),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 1040
                ? 3
                : constraints.maxWidth >= 640
                    ? 2
                    : 1;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: shortcuts.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                crossAxisSpacing: AppSpacingMd,
                mainAxisSpacing: AppSpacingMd,
                mainAxisExtent: 92,
              ),
              itemBuilder: (context, idx) {
                final item = shortcuts[idx];
                return HoverScaleCard(
                  highlightColor: item.color,
                  onTap: () => context.go(item.route),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: item.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(AppRadiusMd),
                        ),
                        child: Icon(item.icon, color: item.color, size: 22),
                      ),
                      const SizedBox(width: AppSpacingMd),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildEmptyChartState(BuildContext context, String message) {
    final cs = context.colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.insert_chart_outlined_rounded,
              color: cs.onSurfaceVariant,
              size: 26,
            ),
          ),
          const SizedBox(height: AppSpacingSm + 2),
          Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ChartCardContainer extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;

  const _ChartCardContainer({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacingLg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                  ),
                  child: Icon(icon, size: 19, color: cs.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            RepaintBoundary(child: child),
          ],
        ),
      ),
    );
  }
}

class _ShortcutSpec {
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  final Color color;

  const _ShortcutSpec({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
    required this.color,
  });
}
