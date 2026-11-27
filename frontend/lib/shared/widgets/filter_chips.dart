import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import 'monochrome_icons.dart';

/// Grupo de chips de filtro reutilizável com animações sutis e proteção contra sets vazios.
class FilterChipGroup extends ConsumerWidget {
  final String label;
  final List<FilterChipOption> options;
  final Set<String> selectedValues;
  final ValueChanged<Set<String>> onChanged;
  final ValueChanged<String?>? onSingleChanged;
  final bool multiSelect;
  final bool showClearButton;

  const FilterChipGroup({
    super.key,
    required this.label,
    required this.options,
    required this.selectedValues,
    required this.onChanged,
    this.onSingleChanged,
    this.multiSelect = true,
    this.showClearButton = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cleanSelected =
        selectedValues.where((v) => v.trim().isNotEmpty).toSet();
    final selectedCount = cleanSelected.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label.trim().isNotEmpty || (showClearButton && selectedCount > 0))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (label.trim().isNotEmpty)
                  Flexible(
                    child: Text(
                      label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (showClearButton && selectedCount > 0)
                  TextButton(
                    onPressed: () {
                      onChanged(<String>{});
                      onSingleChanged?.call(null);
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Limpar',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((option) {
            final isSelected = cleanSelected.contains(option.value);
            final displayLabel = option.count != null
                ? '${option.label} (${option.count})'
                : option.label;

            return FilterChip(
              avatar: option.icon != null && !isSelected
                  ? monochromeIcon(
                      icon: option.icon!,
                      context: context,
                      size: 15,
                    )
                  : null,
              label: Text(displayLabel),
              selected: isSelected,
              onSelected: (selected) {
                final newValues = Set<String>.from(cleanSelected);
                if (multiSelect) {
                  if (selected) {
                    newValues.add(option.value);
                  } else {
                    newValues.remove(option.value);
                  }
                } else {
                  newValues.clear();
                  if (selected && option.value.trim().isNotEmpty) {
                    newValues.add(option.value);
                  }
                }
                onChanged(newValues);
                onSingleChanged?.call(
                  newValues.isEmpty ? null : newValues.first,
                );
              },
              showCheckmark: true,
              selectedColor: cs.primaryContainer,
              checkmarkColor: cs.onPrimaryContainer,
              backgroundColor: cs.surfaceContainerHigh,
              labelStyle: theme.textTheme.labelMedium?.copyWith(
                color: isSelected ? cs.onPrimaryContainer : cs.onSurface,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              ),
              side: BorderSide(
                color: isSelected ? cs.primary : cs.outlineVariant,
                width: isSelected ? 1.4 : 1,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadiusFull),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            );
          }).toList(),
        ),
      ],
    );
  }
}

class FilterChipOption {
  final String value;
  final String label;
  final IconData? icon;
  final int? count;

  const FilterChipOption({
    required this.value,
    required this.label,
    this.icon,
    this.count,
  });
}

/// Chip semântico de status com animação suave e contraste calibrado.
class StatusChip extends StatelessWidget {
  final String label;
  final Color? backgroundColor;
  final Color? textColor;
  final IconData? icon;
  final bool isSelected;
  final VoidCallback? onTap;

  const StatusChip({
    super.key,
    required this.label,
    this.backgroundColor,
    this.textColor,
    this.icon,
    this.isSelected = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bgColor = backgroundColor ?? theme.colorScheme.primaryContainer;
    final fgColor = textColor ?? theme.colorScheme.onPrimaryContainer;
    final safeLabel = label.trim().isEmpty ? '—' : label.trim();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadiusFull),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: isSelected ? bgColor.withValues(alpha: 0.92) : bgColor,
            borderRadius: BorderRadius.circular(AppRadiusFull),
            border: Border.all(
              color: isSelected
                  ? fgColor
                  : fgColor.withValues(alpha: 0.24),
              width: isSelected ? 1.6 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 13.5, color: fgColor),
                const SizedBox(width: 5),
              ],
              Text(
                safeLabel,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fgColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Utilitário seguro para formatação de slugs snake_case (nunca lança `RangeError` em `''`).
String formatSnakeLabelSafe(String raw, {String emptyFallback = 'Não informado'}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return emptyFallback;
  final words = trimmed.split('_').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return emptyFallback;
  return words
      .map((w) => w[0].toUpperCase() + (w.length > 1 ? w.substring(1).toLowerCase() : ''))
      .join(' ');
}

/// Chips padronizados para `StatusGlosa`.
class GlosaStatusChips {
  static const Map<String, (Color, IconData, String)> statusConfig = {
    'aplicada': (AppColors.statusGlosaAplicada, Icons.error_outline_rounded, 'Aplicada'),
    'aceita': (AppColors.statusGlosaAceita, Icons.check_circle_outline_rounded, 'Aceita'),
    'nao_aceita': (AppColors.statusGlosaNaoAceita, Icons.warning_amber_rounded, 'Não Aceita'),
    'em_recurso': (AppColors.statusEmRecurso, Icons.gavel_rounded, 'Em Recurso'),
    'recuperada_parcial': (
      AppColors.statusRecuperadaParcial,
      Icons.trending_up_rounded,
      'Recuperada Parcial',
    ),
    'recuperada_total': (
      AppColors.statusRecuperadaTotal,
      Icons.verified_rounded,
      'Recuperada Total',
    ),
    'encerrada': (AppColors.statusEncerrada, Icons.lock_outline_rounded, 'Encerrada'),
  };

  static StatusChip build(
    String? status, {
    bool isSelected = false,
    VoidCallback? onTap,
  }) {
    final normalized = (status ?? '').trim().toLowerCase();
    final config = statusConfig[normalized];
    final color = config?.$1 ?? AppColors.statusGlosaAceita;
    final icon = config?.$2 ?? Icons.help_outline_rounded;
    final label = config?.$3 ?? formatSnakeLabelSafe(normalized, emptyFallback: 'Indefinido');

    return StatusChip(
      label: label,
      backgroundColor: color.withValues(alpha: 0.14),
      textColor: color,
      icon: icon,
      isSelected: isSelected,
      onTap: onTap,
    );
  }

  static String formatStatus(String? status) {
    final normalized = (status ?? '').trim().toLowerCase();
    return statusConfig[normalized]?.$3 ??
        formatSnakeLabelSafe(normalized, emptyFallback: 'Indefinido');
  }
}

/// Chip padronizado para `TipoItem` (`lowercase` conforme `INV-03`).
class TipoItemChip extends StatelessWidget {
  final String tipo;
  final bool isSelected;
  final VoidCallback? onTap;

  const TipoItemChip({
    super.key,
    required this.tipo,
    this.isSelected = false,
    this.onTap,
  });

  static const Map<String, (Color, IconData, String)> tipoConfig = {
    'opme': (AppColors.primary, Icons.medical_services_outlined, 'OPME'),
    'medicamento': (AppColors.secondary, Icons.medication_outlined, 'Medicamento'),
    'material_comum': (Color(0xFF0284C7), Icons.inventory_2_outlined, 'Material Comum'),
    'material': (Color(0xFF0284C7), Icons.inventory_2_outlined, 'Material Comum'),
    'taxa_diaria': (Color(0xFF7C3AED), Icons.local_hospital_outlined, 'Taxa / Diária'),
    'agregado_mat_med_opme': (
      Color(0xFFB45309),
      Icons.layers_outlined,
      'Agregado MAT/MED/OPME',
    ),
    'outro': (Color(0xFF64748B), Icons.category_outlined, 'Outro'),
  };

  @override
  Widget build(BuildContext context) {
    final normalized = tipo.trim().toLowerCase();
    final config = tipoConfig[normalized];
    final color = config?.$1 ?? const Color(0xFF64748B);
    final icon = config?.$2 ?? Icons.help_outline_rounded;
    final label = config?.$3 ?? formatTipo(normalized);

    return StatusChip(
      label: label,
      backgroundColor: color.withValues(alpha: 0.13),
      textColor: color,
      icon: icon,
      isSelected: isSelected,
      onTap: onTap,
    );
  }

  static String formatTipo(String? tipo) {
    final normalized = (tipo ?? '').trim().toLowerCase();
    return tipoConfig[normalized]?.$3 ??
        formatSnakeLabelSafe(normalized, emptyFallback: 'Outro');
  }
}

/// Chips padronizados para status de importação (`ArquivoImportacao`).
class ImportacaoStatusChips {
  static const Map<String, (Color, IconData, String)> config = {
    'recebido': (AppColors.info, Icons.cloud_done_outlined, 'Recebido'),
    'validando': (AppColors.info, Icons.fact_check_outlined, 'Validando'),
    'processando': (AppColors.warning, Icons.sync_rounded, 'Processando'),
    'concluido': (AppColors.success, Icons.check_circle_outline_rounded, 'Concluído'),
    'concluido_com_erros': (
      AppColors.warning,
      Icons.warning_amber_rounded,
      'Concluído c/ Alertas',
    ),
    'erro': (AppColors.error, Icons.error_outline_rounded, 'Erro'),
  };

  static StatusChip build(String? status, {VoidCallback? onTap}) {
    final normalized = (status ?? '').trim().toLowerCase();
    final entry = config[normalized];
    final color = entry?.$1 ?? AppColors.statusGlosaAceita;
    final icon = entry?.$2 ?? Icons.info_outline_rounded;
    final label = entry?.$3 ?? formatSnakeLabelSafe(normalized);

    return StatusChip(
      label: label,
      backgroundColor: color.withValues(alpha: 0.14),
      textColor: color,
      icon: icon,
      onTap: onTap,
    );
  }
}

/// Barra de filtros expansível com contador ativo e transição animada.
class ExpandableFilterBar extends ConsumerStatefulWidget {
  final List<Widget> filters;
  final int activeFiltersCount;
  final VoidCallback? onClearAll;
  final Widget? trailing;
  final bool initiallyExpanded;

  const ExpandableFilterBar({
    super.key,
    required this.filters,
    required this.activeFiltersCount,
    this.onClearAll,
    this.trailing,
    this.initiallyExpanded = false,
  });

  @override
  ConsumerState<ExpandableFilterBar> createState() =>
      _ExpandableFilterBarState();
}

class _ExpandableFilterBarState extends ConsumerState<ExpandableFilterBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _heightAnimation;
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _controller = AnimationController(
      duration: const Duration(milliseconds: 240),
      vsync: this,
      value: _expanded ? 1.0 : 0.0,
    );
    _heightAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: theme.cardTheme.color ?? cs.surfaceContainer,
        borderRadius: BorderRadius.circular(AppRadiusLg),
        border: Border.all(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _toggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacingMd,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 19,
                      color: widget.activeFiltersCount > 0
                          ? cs.primary
                          : cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Filtros Avançados',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (widget.activeFiltersCount > 0) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary,
                          borderRadius: BorderRadius.circular(AppRadiusFull),
                        ),
                        child: Text(
                          '${widget.activeFiltersCount}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (widget.activeFiltersCount > 0 &&
                        widget.onClearAll != null)
                      TextButton.icon(
                        onPressed: widget.onClearAll,
                        icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                        label: const Text('Limpar filtros'),
                        style: TextButton.styleFrom(
                          foregroundColor: cs.error,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    if (widget.trailing != null) ...[
                      const SizedBox(width: 8),
                      widget.trailing!,
                    ],
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizeTransition(
            sizeFactor: _heightAnimation,
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              padding: const EdgeInsets.all(AppSpacingMd),
              child: Wrap(
                spacing: AppSpacingMd,
                runSpacing: AppSpacingMd,
                children: widget.filters,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
