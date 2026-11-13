import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Chips de filtro reutilizáveis para o Sistema OPME

class FilterChipGroup extends ConsumerWidget {
  final String label;
  final List<FilterChipOption> options;
  final Set<String> selectedValues;
  final ValueChanged<Set<String>> onChanged;
  final bool multiSelect;
  final bool showClearButton;

  const FilterChipGroup({
    super.key,
    required this.label,
    required this.options,
    required this.selectedValues,
    required this.onChanged,
    this.multiSelect = true,
    this.showClearButton = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selectedCount = selectedValues.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (showClearButton && selectedCount > 0)
              TextButton(
                onPressed: () => onChanged({}),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Limpar',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((option) {
            final isSelected = selectedValues.contains(option.value);
            return FilterChip(
              label: Text(option.label),
              selected: isSelected,
              onSelected: (selected) {
                final newValues = Set<String>.from(selectedValues);
                if (multiSelect) {
                  if (selected) {
                    newValues.add(option.value);
                  } else {
                    newValues.remove(option.value);
                  }
                } else {
                  newValues.clear();
                  if (selected) {
                    newValues.add(option.value);
                  }
                }
                onChanged(newValues);
              },
              showCheckmark: true,
              selectedColor: theme.colorScheme.primaryContainer,
              checkmarkColor: theme.colorScheme.onPrimaryContainer,
              labelStyle: theme.textTheme.labelMedium?.copyWith(
                color: isSelected
                    ? theme.colorScheme.onPrimaryContainer
                    : theme.colorScheme.onSurface,
                fontWeight: isSelected ? FontWeight.w500 : FontWeight.w400,
              ),
              side: BorderSide(
                color: isSelected
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outline,
                width: isSelected ? 1.5 : 1,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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

/// Chip de status com cores semânticas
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

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? bgColor.withOpacity(0.9) : bgColor,
          borderRadius: BorderRadius.circular(16),
          border: isSelected
              ? Border.all(color: fgColor, width: 2)
              : null,
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: bgColor.withOpacity(0.4),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: fgColor),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: fgColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chips pré-definidos para status de glosa
class GlosaStatusChips {
  static const Map<String, (Color, IconData)> statusConfig = {
    'aplicada': (Color(0xFFD32F2F), Icons.error_outline),
    'aceita': (Color(0xFF757575), Icons.check_circle_outline),
    'nao_aceita': (Color(0xFFE65100), Icons.warning_amber_rounded),
    'em_recurso': (Color(0xFF1E88E5), Icons.gavel),
    'recuperada_parcial': (Color(0xFF43A047), Icons.trending_up),
    'recuperada_total': (Color(0xFF2E7D32), Icons.check_circle),
    'encerrada': (Color(0xFF546E7A), Icons.lock_outline),
  };

  static StatusChip build(String status, {bool isSelected = false, VoidCallback? onTap}) {
    final config = statusConfig[status] ?? (Colors.grey, Icons.help_outline);
    return StatusChip(
      label: _formatStatus(status),
      backgroundColor: config.$1.withOpacity(0.15),
      textColor: config.$1,
      icon: config.$2,
      isSelected: isSelected,
      onTap: onTap,
    );
  }

  static String _formatStatus(String status) {
    return status
        .split('_')
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
  }
}

/// Chip para tipo de item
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

  static const Map<String, (Color, IconData)> tipoConfig = {
    'opme': (Color(0xFF0D47A1), Icons.medical_services),
    'medicamento': (Color(0xFF00796B), Icons.medication),
    'material_comum': (Color(0xFFE65100), Icons.inventory_2),
    'taxa_diaria': (Color(0xFF6A1B9A), Icons.local_hospital),
    'agregado_mat_med_opme': (Color(0xFFBF360C), Icons.category),
    'outro': (Color(0xFF546E7A), Icons.help_outline),
  };

  @override
  Widget build(BuildContext context) {
    final config = tipoConfig[tipo] ?? (Colors.grey, Icons.help_outline);
    return StatusChip(
      label: _formatTipo(tipo),
      backgroundColor: config.$1.withOpacity(0.15),
      textColor: config.$1,
      icon: config.$2,
      isSelected: isSelected,
      onTap: onTap,
    );
  }

  static String _formatTipo(String tipo) {
    return tipo
        .split('_')
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
  }
}

/// Barra de filtros expansível
class ExpandableFilterBar extends ConsumerStatefulWidget {
  final List<Widget> filters;
  final int activeFiltersCount;
  final VoidCallback? onClearAll;
  final Widget? trailing;

  const ExpandableFilterBar({
    super.key,
    required this.filters,
    required this.activeFiltersCount,
    this.onClearAll,
    this.trailing,
  });

  @override
  ConsumerState<ExpandableFilterBar> createState() => _ExpandableFilterBarState();
}

class _ExpandableFilterBarState extends ConsumerState<ExpandableFilterBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _heightAnimation;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _heightAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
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

    return Column(
      children: [
        Material(
          color: theme.colorScheme.surfaceContainer,
          child: InkWell(
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.filter_list,
                    color: widget.activeFiltersCount > 0
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Filtros',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (widget.activeFiltersCount > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${widget.activeFiltersCount}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (widget.activeFiltersCount > 0 && widget.onClearAll != null)
                    TextButton.icon(
                      onPressed: widget.onClearAll,
                      icon: const Icon(Icons.clear_all, size: 16),
                      label: const Text('Limpar'),
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.keyboard_arrow_down,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (widget.trailing != null) widget.trailing!,
                ],
              ),
            ),
          ),
        ),
        SizeTransition(
          sizeFactor: _heightAnimation,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: widget.filters,
            ),
          ),
        ),
      ],
    );
  }
}