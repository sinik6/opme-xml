import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

/// Helper padrão de transição suave para rotas do `GoRouter` (`SPEC.md` 3.3).
///
/// Combina fade suave + deslocamento vertical sutil (`12px`, `220ms`, `Curves.easeOutCubic`).
CustomTransitionPage<T> buildSmoothTransitionPage<T>({
  required GoRouterState state,
  required Widget child,
  Duration duration = const Duration(milliseconds: 220),
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: duration,
    reverseTransitionDuration: const Duration(milliseconds: 160),
    transitionsBuilder: (context, animation, secondaryAnimation, pageChild) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.018),
            end: Offset.zero,
          ).animate(curved),
          child: pageChild,
        ),
      );
    },
  );
}

/// Animação de entrada reutilizável com fade + slide sutil e suporte a delay cancelável.
///
/// Usa `Curves.easeOutCubic` (180ms) consistente com o design system.
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Duration delay;
  final Offset beginOffset;
  final Curve curve;

  const FadeSlideIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 180),
    this.delay = Duration.zero,
    this.beginOffset = const Offset(0, 0.015),
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final curved = CurvedAnimation(parent: _controller, curve: widget.curve);
    _opacity = Tween<double>(begin: 0, end: 1).animate(curved);
    _slide = Tween<Offset>(
      begin: widget.beginOffset,
      end: Offset.zero,
    ).animate(curved);

    if (widget.delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}

/// Interpola suavemente valores numéricos/monetários em cards executivos (`TweenAnimationBuilder`).
class AnimatedKpiValue extends StatelessWidget {
  final double value;
  final String Function(double value)? formatter;
  final bool isCurrency;
  final bool isCompactCurrency;
  final bool isPercent;
  final bool isInteger;
  final TextStyle? style;
  final Duration duration;

  const AnimatedKpiValue({
    super.key,
    required this.value,
    this.formatter,
    this.isCurrency = false,
    this.isCompactCurrency = false,
    this.isPercent = false,
    this.isInteger = false,
    this.style,
    this.duration = const Duration(milliseconds: 300),
  });

  String _formatValue(double v) {
    if (formatter != null) return formatter!(v);
    if (isCompactCurrency) return CurrencyFormatter.formatCompact(v);
    if (isCurrency) return CurrencyFormatter.format(v);
    if (isPercent) return NumberFormatter.formatPercent(v, decimalDigits: 2);
    if (isInteger) return NumberFormatter.formatInteger(v.round());
    return NumberFormatter.formatDecimal(v, decimalDigits: 2);
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle =
        style ?? AppTypography.monetaryHero.copyWith(color: context.colorScheme.onSurface);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, animatedValue, _) {
        final targetReached = (animatedValue - value).abs() < 0.005;
        return Text(
          _formatValue(targetReached ? value : animatedValue),
          style: effectiveStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// Card KPI executivo com micro-interação de hover (lift 2px), ícone semântico e animação numérica.
///
/// Princípios do design-taste-frontend:
/// - Hover: lift 2px + shadow elevation2 + borda accent 45%
/// - Press: scale 0.98 (via InkWell)
/// - Focus ring visível
/// - Animação 180ms easeOutCubic
class AnimatedKpiCard extends StatefulWidget {
  final String title;
  final String? formattedValue;
  final double? numericValue;
  final bool isCurrency;
  final bool isPercent;
  final bool isInteger;
  final String? subtitle;
  final String? badgeText;
  final IconData icon;
  final Color? accentColor;
  final VoidCallback? onTap;

  const AnimatedKpiCard({
    super.key,
    required this.title,
    required this.icon,
    this.formattedValue,
    this.numericValue,
    this.isCurrency = false,
    this.isPercent = false,
    this.isInteger = false,
    this.subtitle,
    this.badgeText,
    this.accentColor,
    this.onTap,
  });

  @override
  State<AnimatedKpiCard> createState() => _AnimatedKpiCardState();
}

class _AnimatedKpiCardState extends State<AnimatedKpiCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = widget.accentColor ?? cs.primary;

    return FocusableActionDetector(
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      onShowHoverHighlight: (hovered) => setState(() => _hovered = hovered),
      mouseCursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      actions: {
        if (widget.onTap != null)
          ActivateAction: CallbackAction<ActivateIntent>(
            onInvoke: (intent) => widget.onTap!(),
          ),
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
        padding: const EdgeInsets.all(AppSpacingLg),
        decoration: BoxDecoration(
          color: theme.cardTheme.color ?? cs.surfaceContainer,
          borderRadius: BorderRadius.circular(AppRadiusLg),
          border: Border.all(
            color: _hovered || _focused
                ? accent.withValues(alpha: 0.5)
                : cs.outlineVariant,
            width: (_hovered || _focused) ? 1.5 : 1,
          ),
          boxShadow: _hovered ? AppShadows.elevation2 : AppShadows.elevation1,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                  ),
                  child: Icon(widget.icon, size: 19, color: accent),
                ),
                const SizedBox(width: AppSpacingSm + 2),
                Expanded(
                  child: Text(
                    widget.title,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.badgeText != null) ...[
                  const SizedBox(width: AppSpacingXs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadiusFull),
                    ),
                    child: Text(
                      widget.badgeText!,
                      style: AppTypography.monetarySmall.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacingMd),
            if (widget.formattedValue != null)
              Text(
                widget.formattedValue!,
                style: AppTypography.monetaryHero.copyWith(
                  color: cs.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            else if (widget.numericValue != null)
              AnimatedKpiValue(
                value: widget.numericValue!,
                isCurrency: widget.isCurrency,
                isPercent: widget.isPercent,
                isInteger: widget.isInteger,
              )
            else
              Text(
                '—',
                style: AppTypography.monetaryHero.copyWith(color: cs.onSurfaceVariant),
              ),
            if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                widget.subtitle!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Card interativo com micro-escala e destaque de borda em hover Web.
///
/// Princípios:
/// - Hover: scale 1.006 + borda accent 45% + shadow elevation2
/// - Press: scale 0.995 (InkWell)
/// - Focus ring: outline 2px primary
/// - 140ms easeOutCubic
class HoverScaleCard extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? highlightColor;

  const HoverScaleCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacingMd),
    this.borderRadius = AppRadiusLg,
    this.highlightColor,
  });

  @override
  State<HoverScaleCard> createState() => _HoverScaleCardState();
}

class _HoverScaleCardState extends State<HoverScaleCard> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = widget.highlightColor ?? cs.primary;

    return FocusableActionDetector(
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      onShowHoverHighlight: (hovered) => setState(() => _hovered = hovered),
      mouseCursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      actions: {
        if (widget.onTap != null)
          ActivateAction: CallbackAction<ActivateIntent>(
            onInvoke: (intent) => widget.onTap!(),
          ),
      },
      child: AnimatedScale(
        scale: _hovered && widget.onTap != null ? 1.006 : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: Material(
          color: theme.cardTheme.color ?? cs.surfaceContainer,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            side: BorderSide(
              color: _hovered || _focused
                  ? accent.withValues(alpha: 0.5)
                  : cs.outlineVariant,
              width: (_hovered || _focused) ? 1.5 : 1,
            ),
          ),
          elevation: _hovered ? 4 : 0,
          shadowColor: accent.withValues(alpha: 0.15),
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(widget.borderRadius),
            child: Padding(
              padding: widget.padding,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Bloco base com efeito Shimmer fluido para skeletons de carregamento.
class ShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final bool animate;

  const ShimmerBox({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = AppRadiusSm,
    this.animate = true,
  });

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    if (widget.animate) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final highlightColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9);

    if (!widget.animate) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final slide = (_controller.value * 2) - 0.5;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.borderRadius),
            gradient: LinearGradient(
              begin: Alignment(slide - 1, -0.2),
              end: Alignment(slide + 1, 0.2),
              colors: [baseColor, highlightColor, baseColor],
              stops: const [0.1, 0.5, 0.9],
            ),
          ),
        );
      },
    );
  }
}

/// Card skeleton para estados de carregamento de métricas/painéis.
class SkeletonCard extends StatelessWidget {
  final double height;
  final bool animate;

  const SkeletonCard({
    super.key,
    this.height = 128,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: height,
      padding: const EdgeInsets.all(AppSpacingLg),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              ShimmerBox(
                width: 36,
                height: 36,
                borderRadius: AppRadiusMd,
                animate: animate,
              ),
              const SizedBox(width: AppSpacingSm + 2),
              Expanded(
                child: ShimmerBox(height: 14, animate: animate),
              ),
            ],
          ),
          ShimmerBox(width: 140, height: 22, animate: animate),
          ShimmerBox(width: 96, height: 11, animate: animate),
        ],
      ),
    );
  }
}

/// Tabela skeleton para estados de carregamento em `PaginatedTable` e listas.
class SkeletonTable extends StatelessWidget {
  final int rows;
  final int columns;
  final bool animate;

  const SkeletonTable({
    super.key,
    this.rows = 6,
    this.columns = 5,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final colCount = columns.clamp(2, 8);

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacingMd,
              vertical: 12,
            ),
            color: cs.surfaceContainerHigh,
            child: Row(
              children: List.generate(colCount, (idx) {
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: idx < colCount - 1 ? 16 : 0),
                    child: ShimmerBox(height: 11, animate: animate),
                  ),
                );
              }),
            ),
          ),
          ...List.generate(rows, (rowIdx) {
            return Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacingMd,
                vertical: 14,
              ),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: cs.outlineVariant),
                ),
              ),
              child: Row(
                children: List.generate(colCount, (colIdx) {
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: colIdx < colCount - 1 ? 16 : 0),
                      child: ShimmerBox(
                        height: 13,
                        animate: animate,
                      ),
                    ),
                  );
                }),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// Badge semântico de status com indicador pulsante opcional para tarefas em processamento.
class StatusPulseBadge extends StatefulWidget {
  final String label;
  final Color color;
  final bool pulse;
  final IconData? icon;

  const StatusPulseBadge({
    super.key,
    required this.label,
    required this.color,
    this.pulse = false,
    this.icon,
  });

  @override
  State<StatusPulseBadge> createState() => _StatusPulseBadgeState();
}

class _StatusPulseBadgeState extends State<StatusPulseBadge>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void initState() {
    super.initState();
    if (widget.pulse) {
      _initPulse();
    }
  }

  @override
  void didUpdateWidget(covariant StatusPulseBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulse && _controller == null) {
      _initPulse();
    } else if (!widget.pulse && _controller != null) {
      _controller?.dispose();
      _controller = null;
    }
  }

  void _initPulse() {
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.color;
    final bg = fg.withValues(alpha: 0.13);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadiusFull),
        border: Border.all(color: fg.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.pulse && _controller != null)
            FadeTransition(
              opacity: Tween<double>(begin: 0.4, end: 1.0).animate(_controller!),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
              ),
            )
          else if (widget.icon != null)
            Icon(widget.icon, size: 12, color: fg)
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
          const SizedBox(width: 6),
          Text(
            widget.label,
            style: AppTypography.labelSmall.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Chip de status para tabelas — versão compacta do StatusPulseBadge.
///
/// Suporta estado selecionado e ação de tap (para filtros).
/// Quando `onTap` não é null, vira um InkWell com hover/press.
class StatusChip extends StatelessWidget {
  final String label;
  final Color backgroundColor;
  final Color textColor;
  final IconData? icon;
  final bool isSelected;
  final VoidCallback? onTap;

  const StatusChip({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.textColor,
    this.icon,
    this.isSelected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final safeLabel = label.trim().isEmpty ? '—' : label.trim();

    final chip = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadiusFull),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isSelected ? backgroundColor.withValues(alpha: 0.92) : backgroundColor,
            borderRadius: BorderRadius.circular(AppRadiusFull),
            border: Border.all(
              color: isSelected
                  ? textColor
                  : textColor.withValues(alpha: 0.24),
              width: isSelected ? 1.6 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: textColor),
                const SizedBox(width: 4),
              ],
              Text(
                safeLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (onTap != null) {
      return chip;
    }
    return chip;
  }
}