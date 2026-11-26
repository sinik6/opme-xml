# Feature 018: Refinamento de UI — Plano Técnico

## Visão Geral

Refinar a identidade visual da interface Flutter Web para padrão corporativo, técnico e sóbrio, sem alterar a arquitetura de layout. Trata ícones/cor, avatar de perfil e micro-interações.

---

## Arquitetura

### Componentes novos (frontend/lib/shared/widgets/)

```dart
// avatar_perfil.dart
// Avatar vetorial minimalista (silhueta/usuário em traço fino), paleta discreta.
// Substitui o CircleAvatar textual "AD" / "OP" usado no AppShell.
class AvatarPerfil extends StatelessWidget {
  const AvatarPerfil({super.key, required this.nome, this.radius = 20});
  @override
  Widget build(BuildContext context) {
    final cores = context.appColors;
    return CircleAvatar(
      radius: radius,
      backgroundColor: cores.surfaceVariant,          // sóbrio
      foregroundColor: cores.onSurfaceVariant,
      child: Icon(Icons.person_outline_rounded,        // ícone vetorial, sem iniciais
                   size: radius * 1.1,
                   color: cores.onSurfaceVariant),
    );
  }
}

// monochrome_icons.dart
// Helper para renderizar ícones monocromáticos (slate/neutro ou primária em baixa opacidade),
// eliminando gradientes e saturação decorativa.
Icon monochromeIcon(IconData icon, BuildContext context,
    {bool critical = false, double opacity = 0.85}) {
  final cores = context.appColors;
  final cor = critical ? cores.error            // só indicadores críticos
                       : cores.onSurfaceVariant; // restante neutro/slate
  return Icon(icon, color: cor.withValues(alpha: opacity));
}
```

### Alterações em tema (frontend/lib/core/theme/app_theme.dart)

- Remover `brandGradient` de usos decorativos em ícones/badges/containers (RN-018-02).
- Reduzir saturação: ícones passam a usar `onSurfaceVariant` (slate neutro) ou primária em baixa opacidade; destaque cromático restrito a `AppColorExtension.error/success` para valores de glosa vs recuperado.
- Manter Material 3, `useMaterial3: true`, dark mode e tokens de espaçamento/radius.

### Tokens de animação

- Curva padrão `easeOutCubic` (`cubic-bezier(0.16,1,0.3,1)`) e duração alvo `~180–220ms` (RN-018-04) já existentes; padronizar em constante compartilhada (ex. `AppDurations`) para uso consistente em drawers, atualização de KPIs, troca de abas e hover.

### Arquivos alterados

- `frontend/lib/shared/widgets/app_shell.dart` — trocar `CircleAvatar` textual por `AvatarPerfil`; remover gradiente decorativo do logo.
- `frontend/lib/shared/widgets/animations.dart` — revisar `AnimatedKpiCard`/badges para eliminar gradientes e manter curva/dúração padronizadas.
- `frontend/lib/shared/widgets/filter_chips.dart` — ícones via `monochrome_icons.dart`.

---

## Testes (Resumo)

| Arquivo | Testes Principais |
|---------|-------------------|
| `ui_sobriedade_test.dart` | Avatar usa ícone vetorial (não texto); ausência de gradientes decorativos em ícones/badges; ícones monocromáticos; destaque cromático só em indicadores críticos |
| `animacoes_test.dart` | Curva `easeOutCubic` e duração ~180–220ms nas transições |

---

## Estimativa de Esforço

| Fase | Esforço |
|------|---------|
| Tema / ícones monocromáticos | 0.5 dia |
| Avatar vetorial | 0.5 dia |
| Micro-interações / tokens | 0.5 dia |
| Testes widget | 0.5 dia |
| **Total** | **~2 dias** |

---

## Status: 📋 **Planejado — Aguardando Priorização**