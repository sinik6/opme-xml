import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';

/// Helper padrão de transição suave para rotas do `GoRouter` (`SPEC.md` 3.3).
///
/// Sequencia saída e entrada em fases disjuntas (`secondaryAnimation` faz fade-out
/// nos primeiros 40% e `animation` faz fade-in + slide sutil nos 60% seguintes)
/// para evitar que telas transparentes se sobreponham durante a navegação.
CustomTransitionPage<T> buildSmoothTransitionPage<T>({
  required GoRouterState state,
  required Widget child,
  Duration duration = const Duration(milliseconds: 240),
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    child: child,
    transitionDuration: duration,
    reverseTransitionDuration: const Duration(milliseconds: 200),
    transitionsBuilder: (context, animation, secondaryAnimation, pageChild) {
      final reducedMotion = _prefersReducedMotion(context);
      final inOpacity = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.42, 1.0, curve: Curves.easeOutCubic),
        reverseCurve: const Interval(0.0, 0.58, curve: Curves.easeInCubic),
      );
      final outOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
        CurvedAnimation(
          parent: secondaryAnimation,
          curve: const Interval(0.0, 0.40, curve: Curves.easeOutCubic),
          reverseCurve: const Interval(0.60, 1.0, curve: Curves.easeInCubic),
        ),
      );

      Widget transitioned = FadeTransition(
        opacity: outOpacity,
        child: FadeTransition(
          opacity: inOpacity,
          child: reducedMotion
              ? pageChild
              : SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.014),
                    end: Offset.zero,
                  ).animate(inOpacity),
                  child: pageChild,
                ),
        ),
      );

      return IgnorePointer(
        ignoring: animation.status == AnimationStatus.reverse ||
            secondaryAnimation.status == AnimationStatus.forward,
        child: transitioned,
      );
    },
  );
}

/// Padrões de duração centralizados do sistema de animação (`SPEC.md` 3.3).
///
/// Harmoniza o timing em todo o app para evitar sobreposição de camadas:
/// rota/entrada de tela `220ms`, cards/seções `180ms`, stagger `60ms`,
/// interpolação KPI `300ms`, hover `180ms` e shimmer skeleton `1800ms`.
abstract final class AnimTiming {
  /// Transição de rota global (fade + slide `220ms`).
  static const Duration route = Duration(milliseconds: 220);

  /// Reverso da transição de rota.
  static const Duration routeReverse = Duration(milliseconds: 160);

  /// Entrada de card/seção única.
  static const Duration card = Duration(milliseconds: 180);

  /// Passo de escalonamento entre itens de `StaggeredEntrance`.
  static const Duration staggerStep = Duration(milliseconds: 60);

  /// Teto de delay acumulado do stagger.
  static const Duration staggerCap = Duration(milliseconds: 300);

  /// Interpolação de valor numérico/monetário KPI.
  static const Duration kpi = Duration(milliseconds: 300);

  /// Hover/press de cartões interativos.
  static const Duration hover = Duration(milliseconds: 180);

  /// Loop de shimmer dos skeletons.
  static const Duration skeleton = Duration(milliseconds: 1800);
}

/// Respeita a preferência de movimento reduzido do usuário (`UX-04`).
///
/// Retorna `true` quando `MediaQuery.disableAnimations` está ativo (Web
/// `prefers-reduced-motion`/`reduceMotion`), reduzindo o movimento a um fade
/// curto sem slide para fins de acessibilidade.
bool _prefersReducedMotion(BuildContext context) {
  final mq = MediaQuery.maybeOf(context);
  if (mq == null) return false;
  return mq.disableAnimations;
}

/// Animação de entrada reutilizável com fade + slide sutil e suporte a delay cancelável.
///
/// Usa `Curves.easeOutCubic` (180ms) consistente com o design system.
/// Sob `prefersReducedMotion`, aplica apenas fade (sem slide) (`UX-04`).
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
    // `UX-04`: respeita reduceMotion — apenas fade curto, sem slide.
    if (_prefersReducedMotion(context)) {
      return FadeTransition(opacity: _opacity, child: widget.child);
    }
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}

/// Anima uma lista de filhos em sequência com UM único `AnimationController`,
/// eliminando `FadeSlideIn` aninhados e a competição de múltiplas camadas de
/// entrada na carga inicial (`UX-01`, `UX-02`, `UX-03`).
///
/// A duração total é escalonada: passo `60ms` entre itens, com teto de `300ms`
/// (`AnimTiming.staggerCap`). Sob `reduceMotion`, apenas um fade curto é
/// aplicado (sem slide).
class StaggeredEntrance extends StatefulWidget {
  final List<Widget> children;
  final Duration duration;
  final Duration step;
  final Duration maxDelay;
  final Offset beginOffset;
  final Curve curve;

  const StaggeredEntrance({
    super.key,
    required this.children,
    this.duration = AnimTiming.card,
    this.step = AnimTiming.staggerStep,
    this.maxDelay = AnimTiming.staggerCap,
    this.beginOffset = const Offset(0, 0.015),
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    final total = widget.maxDelay + widget.duration;
    _controller = AnimationController(vsync: this, duration: total)..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _totalMs() {
    return (widget.maxDelay.inMilliseconds + widget.duration.inMilliseconds)
        .toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.children.length;
    final totalMs = _totalMs();

    if (count == 0) {
      return const SizedBox.shrink();
    }

    if (_prefersReducedMotion(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: widget.children,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: List.generate(count, (i) {
        final startMs = i * widget.step.inMilliseconds;
        final beginFrac = (startMs / totalMs).clamp(0.0, 1.0);
        final endFrac = ((startMs + widget.duration.inMilliseconds) / totalMs)
            .clamp(0.0, 1.0);
        final safeEnd = endFrac < beginFrac ? beginFrac : endFrac;
        final interval = Interval(beginFrac, safeEnd, curve: widget.curve);
        return AnimatedBuilder(
          key: ValueKey('staggered_child_$i'),
          animation: _controller,
          builder: (context, child) {
            final t = interval.transform(_controller.value);
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, widget.beginOffset.dy * (1 - t)),
                child: child,
              ),
            );
          },
          child: widget.children[i],
        );
      }),
    );
  }
}

/// Animação de entrada por linha de tabela (`AC-03` / `EC-02`).
///
/// Fade/slide sutil e escalonado (`passo 60ms`, teto `300ms`) aplicado por
/// linha, sem interferir na rolagem horizontal/vertical (não reordena viewport;
/// apenas opacidade/translação local). Sob `reduceMotion`, apenas fade curto.
///
/// Use apenas em listas VIRTUALIZADAS (ex.: cards mobile em `ListView.builder`).
/// Cada instância cria um `AnimationController` + um `Timer` de delay: em
/// `DataTable`/colunas não-lazy (N linhas × M colunas) isso gera centenas de
/// controllers e congela a UI no rebuild/scroll. No modo desktop de
/// `PaginatedTable` use `RepaintBoundary` (sem vSync) por célula.
class PaginatedRowEntrance extends StatefulWidget {
  final Widget child;
  final int index;

  const PaginatedRowEntrance({
    super.key,
    required this.child,
    required this.index,
  });

  @override
  State<PaginatedRowEntrance> createState() => _PaginatedRowEntranceState();
}

class _PaginatedRowEntranceState extends State<PaginatedRowEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    final delayMs = (widget.index * AnimTiming.staggerStep.inMilliseconds)
        .clamp(0, AnimTiming.staggerCap.inMilliseconds);
    _controller = AnimationController(vsync: this, duration: AnimTiming.card);
    final curved =
        CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _opacity = Tween<double>(begin: 0, end: 1).animate(curved);
    _slide = Tween<Offset>(begin: const Offset(0, 0.012), end: Offset.zero)
        .animate(curved);
    if (delayMs == 0) {
      _controller.forward();
    } else {
      Future<void>.delayed(Duration(milliseconds: delayMs), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // `UX-04`: sob reduceMotion, apenas fade curto, sem slide.
    // RepaintBoundary: isola o repaint da animação por linha (evita repintar a
    // tabela inteira a cada frame durante a entrada escalonada).
    if (_prefersReducedMotion(context)) {
      return RepaintBoundary(
        child: FadeTransition(opacity: _opacity, child: widget.child),
      );
    }
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _opacity,
        child: SlideTransition(position: _slide, child: widget.child),
      ),
    );
  }
}

/// Interpola suavemente valores numéricos/monetários em cards executivos (`TweenAnimationBuilder`),
/// memorizando o valor anterior para não reiniciar do zero em rebuilds irrelevantes
/// e respeitando `prefersReducedMotion` (`UX-04`).
class AnimatedKpiValue extends StatefulWidget {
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

  @override
  State<AnimatedKpiValue> createState() => _AnimatedKpiValueState();
}

class _AnimatedKpiValueState extends State<AnimatedKpiValue> {
  double _previousValue = 0;

  @override
  void didUpdateWidget(covariant AnimatedKpiValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _previousValue = oldWidget.value;
    }
  }

  String _formatValue(double v) {
    if (widget.formatter != null) return widget.formatter!(v);
    if (widget.isCompactCurrency) return CurrencyFormatter.formatCompact(v);
    if (widget.isCurrency) return CurrencyFormatter.format(v);
    if (widget.isPercent) {
      return NumberFormatter.formatPercent(v, decimalDigits: 2);
    }
    if (widget.isInteger) return NumberFormatter.formatInteger(v.round());
    return NumberFormatter.formatDecimal(v, decimalDigits: 2);
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = widget.style ??
        AppTypography.monetaryHero
            .copyWith(color: context.colorScheme.onSurface);

    if (_prefersReducedMotion(context) || _previousValue == widget.value) {
      return Text(
        _formatValue(widget.value),
        style: effectiveStyle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: _previousValue, end: widget.value),
      duration: widget.duration,
      curve: Curves.easeOutCubic,
      builder: (context, animatedValue, _) {
        final targetReached = (animatedValue - widget.value).abs() < 0.005;
        return Text(
          _formatValue(targetReached ? widget.value : animatedValue),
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
    final reducedMotion = _prefersReducedMotion(context);
    final isInteractive = widget.onTap != null;
    final highlighted = _hovered || _focused;

    final cardContent = Padding(
      padding: const EdgeInsets.all(AppSpacingLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppRadiusMd),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Icon(widget.icon, size: 18, color: accent),
                ),
              ),
              const SizedBox(width: AppSpacingSm + 2),
              Expanded(
                child: Text(
                  widget.title,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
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
                    color: accent.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(AppRadiusSm),
                    border: Border.all(color: accent.withValues(alpha: 0.28)),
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
              style: AppTypography.monetaryHero
                  .copyWith(color: cs.onSurfaceVariant),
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
    );

    return RepaintBoundary(
      child: Semantics(
        button: isInteractive,
        label: widget.title,
        child: FocusableActionDetector(
          onShowFocusHighlight: (focused) => setState(() => _focused = focused),
          onShowHoverHighlight: (hovered) => setState(() => _hovered = hovered),
          mouseCursor:
              isInteractive ? SystemMouseCursors.click : MouseCursor.defer,
          actions: {
            if (isInteractive)
              ActivateAction: CallbackAction<ActivateIntent>(
                onInvoke: (intent) => widget.onTap!(),
              ),
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(
              0,
              (_hovered && !reducedMotion) ? -2 : 0,
              0,
            ),
            decoration: BoxDecoration(
              color: theme.cardTheme.color ?? cs.surfaceContainer,
              borderRadius: BorderRadius.circular(AppRadiusLg),
              border: Border(
                top: BorderSide(
                  color: highlighted ? accent : cs.outlineVariant,
                  width: highlighted ? 2.0 : 1.0,
                ),
                left: BorderSide(
                  color: highlighted
                      ? accent.withValues(alpha: 0.55)
                      : cs.outlineVariant,
                ),
                right: BorderSide(
                  color: highlighted
                      ? accent.withValues(alpha: 0.55)
                      : cs.outlineVariant,
                ),
                bottom: BorderSide(
                  color: highlighted
                      ? accent.withValues(alpha: 0.55)
                      : cs.outlineVariant,
                ),
              ),
              boxShadow:
                  _hovered ? AppShadows.elevation2 : AppShadows.elevation1,
            ),
            child: isInteractive
                ? Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: widget.onTap,
                      borderRadius: BorderRadius.circular(AppRadiusLg),
                      child: cardContent,
                    ),
                  )
                : cardContent,
          ),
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
      mouseCursor:
          widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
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
    final baseColor =
        isDark ? const Color(0xFF1F1F1C) : const Color(0xFFE6E5E0);
    final highlightColor =
        isDark ? const Color(0xFF2B2B27) : const Color(0xFFF2F1ED);

    if (!widget.animate || _prefersReducedMotion(context)) {
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: baseColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      );
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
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
      ),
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
                    padding:
                        EdgeInsets.only(right: idx < colCount - 1 ? 16 : 0),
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
                      padding: EdgeInsets.only(
                          right: colIdx < colCount - 1 ? 16 : 0),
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
            RepaintBoundary(
              child: FadeTransition(
                opacity:
                    Tween<double>(begin: 0.4, end: 1.0).animate(_controller!),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
                ),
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
            color: isSelected
                ? backgroundColor.withValues(alpha: 0.92)
                : backgroundColor,
            borderRadius: BorderRadius.circular(AppRadiusFull),
            border: Border.all(
              color: isSelected ? textColor : textColor.withValues(alpha: 0.24),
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
