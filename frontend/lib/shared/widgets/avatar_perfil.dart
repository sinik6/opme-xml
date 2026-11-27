import 'package:material_ui/material_ui.dart';

/// Avatar vetorial minimalista para o perfil do usuário (`RN-018-03`, `AC-018-03`).
///
/// Renderiza um ícone de silhueta de usuário em traço fino
/// (`Icons.person_outline_rounded`) dentro de um círculo, **sem iniciais textuais**
/// ("AD"/"OP"). Paleta discreta usando `surfaceContainerHigh` para o fundo e
/// `onSurfaceVariant` para o ícone, sem gradientes decorativos.
///
/// Não utiliza `CircleAvatar` para evitar renderizar texto de iniciais;
/// utiliza `Container` com `BoxShape.circle` + ícone centrado.
class AvatarPerfil extends StatelessWidget {
  /// Raio do avatar (padrão 15, compatível com o `CircleAvatar` anterior).
  final double radius;

  /// Cor de fundo do círculo. Padrão: `colorScheme.surfaceContainerHigh`.
  final Color? backgroundColor;

  /// Cor do ícone. Padrão: `colorScheme.onSurfaceVariant`.
  final Color? iconColor;

  /// Tamanho do ícone (padrão 18).
  final double iconSize;

  const AvatarPerfil({
    super.key,
    this.radius = 15,
    this.backgroundColor,
    this.iconColor,
    this.iconSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        color: backgroundColor ?? cs.surfaceContainerHigh,
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Icon(
          Icons.person_outline_rounded,
          size: iconSize,
          color: iconColor ?? cs.onSurfaceVariant,
        ),
      ),
    );
  }
}
