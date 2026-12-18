import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Componentes editoriais fiéis ao HTML de referência
/// (`OPME XML — Controle de Recebimento e Glosas`):
/// papel quente (`#F5F5F3`), tinta preta (`#111111`), hairlines (`#D0D0CC`)
/// e algarismos tabulares (`JetBrains Mono`).

/// Cabeçalho hero numérico (ex.: `GLOSA LÍQUIDA DO PERÍODO` + `R$ 65.340`).
class EditorialHeroMetric extends StatelessWidget {
  final String eyebrow;
  final String value;
  final String? description;
  final double fontSize;

  const EditorialHeroMetric({
    super.key,
    required this.eyebrow,
    required this.value,
    this.description,
    this.fontSize = 64,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow.toUpperCase(),
          style: TextStyle(
            fontFamily: AppTypography.fontFamily,
            fontSize: 11,
            fontWeight: FontWeight.w500,
            letterSpacing: 2.2,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontFamily: AppTypography.fontFamily,
              fontSize: fontSize,
              fontWeight: FontWeight.w500,
              letterSpacing: -2.5,
              height: 1.0,
              color: cs.onSurface,
              fontFeatures: AppTypography.tabularFeatures,
            ),
          ),
        ),
        if (description != null && description!.isNotEmpty) ...[
          const SizedBox(height: 14),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Text(
              description!,
              style: TextStyle(
                fontFamily: AppTypography.fontFamily,
                fontSize: 14.5,
                height: 1.55,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Barra horizontal sólida + hachura diagonal 45° (ex.: `Perda 68%` vs `Recuperado 32%`).
class EditorialHatchBar extends StatelessWidget {
  /// Proporção preenchida sólida (0.0 a 1.0).
  final double primaryFraction;
  final String primaryLabel;
  final String secondaryLabel;
  final double height;
  final double maxWidth;

  const EditorialHatchBar({
    super.key,
    required this.primaryFraction,
    required this.primaryLabel,
    required this.secondaryLabel,
    this.height = 12,
    this.maxWidth = 660,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final clamped = primaryFraction.clamp(0.0, 1.0);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: height,
            width: double.infinity,
            decoration: BoxDecoration(
              border: Border.all(color: cs.onSurface, width: 1),
            ),
            child: CustomPaint(
              painter: _HatchBarPainter(
                fraction: clamped,
                ink: cs.onSurface,
                bg: cs.surface,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 24,
            runSpacing: 6,
            children: [
              Text(
                '■ $primaryLabel',
                style: TextStyle(
                  fontSize: 13,
                  color: cs.secondary,
                  fontFeatures: AppTypography.tabularFeatures,
                ),
              ),
              Text(
                '▨ $secondaryLabel',
                style: TextStyle(
                  fontSize: 13,
                  color: cs.secondary,
                  fontFeatures: AppTypography.tabularFeatures,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HatchBarPainter extends CustomPainter {
  final double fraction;
  final Color ink;
  final Color bg;

  _HatchBarPainter({
    required this.fraction,
    required this.ink,
    required this.bg,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = bg;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final solidWidth = size.width * fraction;
    final inkPaint = Paint()..color = ink;
    if (solidWidth > 0) {
      canvas.drawRect(Rect.fromLTWH(0, 0, solidWidth, size.height), inkPaint);
    }

    if (solidWidth < size.width) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(solidWidth, 0, size.width - solidWidth, size.height),
      );
      final hatchPaint = Paint()
        ..color = ink
        ..strokeWidth = 1.4;
      const step = 6.0;
      final diag = size.height;
      for (double x = solidWidth - diag; x < size.width + diag; x += step) {
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + diag, 0),
          hatchPaint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _HatchBarPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.ink != ink ||
      oldDelegate.bg != bg;
}

class EditorialMetricItem {
  final String label;
  final String value;

  const EditorialMetricItem({required this.label, required this.value});
}

/// Faixa horizontal de métricas separadas por hairlines `1px solid #D0D0CC`.
class EditorialMetricStrip extends StatelessWidget {
  final List<EditorialMetricItem> items;
  final double maxWidth;

  const EditorialMetricStrip({
    super.key,
    required this.items,
    this.maxWidth = 660,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: cs.outlineVariant, width: 1)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 520;
            if (compact) {
              return Wrap(
                spacing: 20,
                runSpacing: 12,
                children: items
                    .map(
                      (item) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: _cell(context, item),
                      ),
                    )
                    .toList(),
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: Container(
                        padding: EdgeInsets.only(
                          top: 14,
                          bottom: 14,
                          left: i == 0 ? 0 : 18,
                          right: 8,
                        ),
                        decoration: i == 0
                            ? null
                            : BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: cs.outlineVariant,
                                    width: 1,
                                  ),
                                ),
                              ),
                        child: _cell(context, items[i]),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _cell(BuildContext context, EditorialMetricItem item) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          item.label,
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Text(
          item.value,
          style: AppTypography.monetaryLarge.copyWith(
            fontWeight: FontWeight.w500,
            color: cs.onSurface,
          ),
        ),
      ],
    );
  }
}

class EditorialParetoEntry {
  final String code;
  final String label;
  final double percent;
  final double cumulativePercent;

  const EditorialParetoEntry({
    required this.code,
    required this.label,
    required this.percent,
    required this.cumulativePercent,
  });
}

/// Painel lateral `Causas-raiz` (Pareto com linha vertical esquerda `#111`).
class EditorialParetoPanel extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<EditorialParetoEntry> entries;
  final bool showLeftRule;

  const EditorialParetoPanel({
    super.key,
    required this.title,
    required this.subtitle,
    required this.entries,
    this.showLeftRule = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.only(left: showLeftRule ? 32 : 0),
      decoration: showLeftRule
          ? BoxDecoration(
              border: Border(left: BorderSide(color: cs.onSurface, width: 1)),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.5,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 24),
          if (entries.isEmpty)
            Text(
              'Sem causas registradas no período.',
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            )
          else
            for (final e in entries) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  if (e.code.isNotEmpty) ...[
                    Text(
                      e.code,
                      style: AppTypography.code.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      e.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurface,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${e.percent.round()}%',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                      color: cs.onSurface,
                      fontFeatures: AppTypography.tabularFeatures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              EditorialWeightBar(fraction: e.percent / 100.0),
              const SizedBox(height: 6),
              Text(
                'acumulado ${math.min(100, e.cumulativePercent.round())}%',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 22),
            ],
        ],
      ),
    );
  }
}

/// Barra fina (`4px`) de peso/proporção editorial sobre `#E3E3DF`.
class EditorialWeightBar extends StatelessWidget {
  final double fraction;
  final double height;

  const EditorialWeightBar({
    super.key,
    required this.fraction,
    this.height = 4,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final clamped = fraction.clamp(0.0, 1.0);
    return Container(
      height: height,
      width: double.infinity,
      color: cs.surfaceContainerHighest,
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: clamped,
        child: Container(height: height, color: cs.onSurface),
      ),
    );
  }
}

/// Sub-abas editoriais horizontais (sublinhado `2px solid #111`).
class EditorialSubTabItem {
  final String label;
  final String path;
  final bool active;

  const EditorialSubTabItem({
    required this.label,
    required this.path,
    required this.active,
  });
}

class EditorialSubTabBar extends StatelessWidget {
  final List<EditorialSubTabItem> items;
  final ValueChanged<String> onSelect;

  const EditorialSubTabBar({
    super.key,
    required this.items,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant, width: 1)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 24),
              Semantics(
                button: true,
                selected: items[i].active,
                label: items[i].label,
                child: InkWell(
                  onTap: () => onSelect(items[i].path),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 42),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: items[i].active
                        ? BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: cs.onSurface, width: 2),
                            ),
                          )
                        : null,
                    child: Text(
                      items[i].label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight:
                            items[i].active ? FontWeight.w600 : FontWeight.w400,
                        color: items[i].active
                            ? cs.onSurface
                            : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
