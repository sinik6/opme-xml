import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'open_peeps_avatar.dart';

/// Avatar vetorial Open Peeps / DiceBear em SVG para o perfil do usuário (`RN-018-03`, `AC-018-03`).
///
/// Renderiza um retrato ilustrado em traço nanquim personalizável (cabelo, expressão,
/// acessórios e paleta suave) via `OpenPeepsPainter`, **sem iniciais textuais**
/// ("AD"/"OP") e sem `CircleAvatar`.
class AvatarPerfil extends ConsumerWidget {
  /// Raio do avatar (padrão 15, compatível com a top bar).
  final double radius;

  /// Cor de fundo opcional (sobrescreve a paleta do avatar quando informada).
  final Color? backgroundColor;

  /// Mantido por compatibilidade de assinatura.
  final Color? iconColor;

  /// Mantido por compatibilidade de assinatura.
  final double iconSize;

  /// Configuração explícita (ex.: preview ou outro usuário). Quando `null`,
  /// usa a preferência persistida em `avatarConfigProvider`.
  final AvatarConfig? config;

  /// Exibe borda sutil ao redor do círculo.
  final bool showBorder;

  const AvatarPerfil({
    super.key,
    this.radius = 15,
    this.backgroundColor,
    this.iconColor,
    this.iconSize = 18,
    this.config,
    this.showBorder = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final AvatarConfig effectiveConfig =
        config ?? ref.watch<AvatarConfig>(avatarConfigProvider);
    final diameter = radius * 2;

    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: showBorder
            ? Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.8),
                width: 1.2,
              )
            : null,
      ),
      child: ClipOval(
        child: CustomPaint(
          size: Size(diameter, diameter),
          painter: OpenPeepsPainter(
            config: effectiveConfig,
            overrideBackground: backgroundColor,
          ),
        ),
      ),
    );
  }
}
