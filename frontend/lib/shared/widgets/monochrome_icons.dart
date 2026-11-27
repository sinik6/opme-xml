import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

/// Tipo de destaque cromático crítico.
///
/// Apenas indicadores críticos (glosa vs recuperado) recebem cor semântica.
/// Todos os demais ícones permanecem monocromáticos (slate/neutro).
enum MonochromeCritical { none, glosa, recuperado }

/// Renderiza um ícone monocromático com paleta sóbria (`RN-018-02`, `AC-018-02`).
///
/// Por padrão usa `onSurfaceVariant` (slate neutro). Quando `critical` é
/// `glosa`, usa `AppColors.error`. Quando `critical` é `recuperado`,
/// usa `AppColors.success`. Qualquer outra cor passada via `color` sobrepõe
/// a escolha automática.
///
/// Este helper elimina gradientes decorativos em ícones/badges/containers e
/// restringe o destaque cromático a indicadores críticos.
Widget monochromeIcon({
  required IconData icon,
  required BuildContext context,
  double size = 20,
  Color? color,
  MonochromeCritical critical = MonochromeCritical.none,
}) {
  final cs = Theme.of(context).colorScheme;
  Color effectiveColor;
  if (color != null) {
    effectiveColor = color;
  } else if (critical == MonochromeCritical.glosa) {
    effectiveColor = AppColors.error;
  } else if (critical == MonochromeCritical.recuperado) {
    effectiveColor = AppColors.success;
  } else {
    effectiveColor = cs.onSurfaceVariant;
  }
  return Icon(
    icon,
    size: size,
    color: effectiveColor,
  );
}
