# Feature 018: Refinamento de Interface (UI) — Sobriedade Corporativa, Ícones, Avatar e Micro-interações

> **Base:** `.specs/inteligencia-analitica-multi-tenancy-ui/SPEC.md` (SPEC-011 — princípios de sobriedade, restrição cromática e micro-interações de interface).
> **Depende:** Design System existente (`app_theme.dart`, `app_shell.dart`, `animations.dart`, `filter_chips.dart`).
> **Status:** Concluída (Fechada em 2026-12-18).

---

## Contexto e Objetivo

A interface do Sistema OPME já está arquiteturalmente consolidada (Material 3, sidebar responsiva, header com perfil, cards de KPI, chips de filtro e drawers). A Feature 018 **não altera arquitetura de layout nem estrutura espacial**: apenas **refina a identidade visual** rumo a um padrão mais corporativo, técnico e sóbrio, removendo excesso de estética "UI design decorativo" (degradês, ícones multicoloridos e saturação cromática desnecessária) e ajustando a **fluidez das animações** de estado.

> **Princípio:** "Código é texto" (CONST-004), "Rastreabilidade total" (CONST-003), "Unidade sempre visível" (CONST-012). **Não** alterar a arquitetura de layout nem a estrutura espacial da interface (RN-018-01).

---

## Estado Atual

- `frontend/lib/core/theme/app_theme.dart` define `AppColors` com `brandGradient` (LinearGradient institucional `#0B4A8C → #0F766E`), paleta Healthtech (`primary/secondary/tertiary` coloridos) e tema Material 3 completo.
- `frontend/lib/shared/widgets/app_shell.dart` usa:
  - `Container` com `gradient: AppColors.brandGradient` no logo da brand (desktop e mobile drawer).
  - `CircleAvatar` com **iniciais textuais** (`user?.iniciais ?? 'OP'`) como placeholder do perfil.
  - Ícones `Icons.*_rounded` coloridos por `cs.secondary`, `cs.primary` e cores semânticas em diversos contextos.
- `frontend/lib/shared/widgets/animations.dart` contém `AnimatedKpiCard`, `AnimatedSlideFade`, `TweenAnimationBuilder`, `AnimatedBounceIn`, `AnimatedCountUp` — todos com curva `Curves.easeOutCubic` e durações de 150ms–260ms.
- `frontend/lib/shared/widgets/filter_chips.dart` usa `Curves.easeOutCubic` com durações de 160ms–240ms.
- Badges de KPI e containers de ícones podem apresentar degradês ou saturação decorativa.

---

## Regras de Negócio (RN)

| ID | Regra | Descrição |
|----|-------|-----------|
| **RN-018-01** | **Invariância de layout** | Nenhuma alteração na arquitetura de layout nem na estrutura espacial atual (posições de sidebar, header, cards, tabs, drawers e grid de KPI permanecem inalterados). Apenas identidade visual e micro-interações são refinadas. |
| **RN-018-02** | **Ícones e cores sóbrios** | Eliminar degradês (gradientes) em ícones, badges e containers de ícones. Reduzir saturação e variedade de cores nos ícones: usar ícones **monocromáticos** (tons de cinza neutro, `slate` ou cor primária única do sistema em baixa opacidade). |
| **RN-018-03** | **Destaque cromático crítico** | Restringir destaque cromático estritamente aos **indicadores críticos de dados** (ex.: valores de glosa vs recuperado). O restante da interface permanece limpo e funcional. |
| **RN-018-04** | **Avatar de perfil** | Substituir o placeholder textual simples (`"AD"` / iniciais) por **avatar vetorial minimalista** (ícone de silhueta/usuário em traço fino ou avatar geométrico sóbrio com paleta discreta). |
| **RN-018-05** | **Fluidez de animações** | Refinar transições de estado (abertura de drawers, atualização dos cards de KPI ao filtrar, troca de abas e hover states) com curvas de aceleração suaves (`cubic-bezier(0.16,1,0.3,1)` / `ease-out`) de ~180ms–220ms. |

---

## Arquitetura Técnica

### Tokens de animação (novos)

Centralizar curvas e durações em tokens reutilizáveis para garantir consistência (RN-018-05):

```dart
// frontend/lib/core/theme/app_motion.dart  (NOVO)
class AppMotion {
  // Curva "expo/out" equivalente a cubic-bezier(0.16, 1, 0.3, 1)
  static const Curve easeOutExpo = Cubic(0.16, 1, 0.3, 1);
  static const Curve fastEaseOut = Curves.easeOut;

  // Durações padrão de micro-interação (~180ms–220ms)
  static const Duration micro = Duration(milliseconds: 180);
  static const Duration standard = Duration(milliseconds: 220);
}
```

### Avatar de perfil (novo)

```dart
// frontend/lib/shared/widgets/avatar_perfil.dart  (NOVO)
/// Avatar vetorial minimalista e sóbrio do usuário.
/// Substitui o placeholder textual de iniciais do AppShell (RN-018-04).
class AvatarPerfil extends StatelessWidget {
  final double radius;         // default 15 (compatível com o header atual)
  final String? semanticLabel; // "Avatar do usuário"
  // Renderiza silhueta de usuário em traço fino (Icons.person_outline_rounded)
  // sobre fundo em tom de cinza neutro (slate), sem degradê e sem cor saturada.
}
```

- No `AppShell`, substituir o `CircleAvatar(... Text(user?.iniciais ?? 'OP'))` pelo `AvatarPerfil`.

### Ícones monocromáticos (novo utilitário)

```dart
// frontend/lib/shared/widgets/monochrome_icons.dart  (NOVO)
/// Centraliza os tons neutros (slate) para ícones e containers de ícones (RN-018-02).
class IconTokens {
  static const Color base = Color(0xFF475569);   // slate-600 (neutro)
  static const Color muted = Color(0xFF94A3B8);  // slate-400
  static const Color accent = Color(0xFF0B4A8C); // primária única (baixa opacidade)
}
```

### Ajustes de `app_theme.dart` (modificar)

- **Remover** `AppColors.brandGradient` (degradê decorativo) e substituir por cor sólida da paleta `slate`/primária discreta.
- Revisar paleta Healthtech para tons menos saturados onde não forem indicadores críticos (RN-018-03).
- Manter intactos: raios, espaçamentos, tipografia, estrutura do `ThemeData` (invariância de layout, RN-018-01).

### Ajustes de `animations.dart` e `filter_chips.dart` (modificar)

- Trocar `Curves.easeOutCubic` por `AppMotion.easeOutExpo` / `fastEaseOut` nas transições de estado (RN-018-05).
- Alinhar durações para ~180ms–220ms.

### Ajustes de `app_shell.dart` (modificar)

- Logo da brand: remover `gradient: AppColors.brandGradient` → cor sólida discreta.
- Avatar: `AvatarPerfil` (RN-018-04).
- Micro-interações de drawer/troca de aba/hover: aplicar `AppMotion` (RN-018-05).

---

## Critérios de Aceite (AC)

| # | Cenário | Critério |
|---|---------|----------|
| **AC-018-01** | Aplicar tema refinado | Layout e estrutura espacial idênticos; nenhuma posição/espacamento espacial alterado (RN-018-01). |
| **AC-018-02** | Inspecionar ícones, badges e containers de ícones | Nenhum degradê presente; ícones monocromáticos (cinza neutro/slate ou primária em baixa opacidade); saturação e variedade cromática reduzidas (RN-018-02). |
| **AC-018-03** | Ver destaque de glosa vs recuperado nos KPIs | Apenas esses indicadores críticos mantêm destaque cromático; o restante permanece limpo e funcional (RN-018-03). |
| **AC-018-04** | Header com usuário | Avatar do perfil é vetorial minimalista (silhueta em traço fino ou geométrico sóbrio), sem texto de iniciais; paleta discreta (RN-018-04). |
| **AC-018-05** | Abrir drawer, filtrar KPI, trocar aba, hover | Transições usam curvas `cubic-bezier(0.16,1,0.3,1)`/`ease-out` e durações ~180ms–220ms; sem cortes bruscos (RN-018-05). |

---

## Fora de Escopo

- Alteração da arquitetura de layout ou estrutura espacial (sidebar, header, cards, tabs, drawers, grid de KPI).
- Mudanças de funcionalidade, dados ou comportamento dos widgets.
- Redesign completo ou nova identidade de marca.
- Alteração da paleta semântica de **indicadores críticos** (glosa/recuperado).

---

## Dependências

| Dependência | Tipo | Uso |
|-------------|------|-----|
| `app_theme.dart` | frontend | `AppColors`, `brandGradient`, paleta, tema Material 3 |
| `app_shell.dart` | frontend | `CircleAvatar` de iniciais, logo com gradiente, micro-interações |
| `animations.dart` / `filter_chips.dart` | frontend | `AnimatedKpiCard`, badges, chips; curvas/durações |

---

## Estimativa de Esforço

| Fase | Tasks | Esforço |
|------|-------|---------|
| Tema e ícones (app_theme, monochrome_icons) | 3 | 0.5 dia |
| Avatar de perfil | 2 | 0.5 dia |
| Micro-interações (AppMotion, app_shell) | 3 | 1 dia |
| Testes widget | 2 | 0.5 dia |
| Validação | 3 | 0.5 dia |
| **Total** | **13** | **~3 dias** |

---

## Próximos Passos (Quando Ativar)

1. Criar branch `feature/018-refinamento-ui`.
2. Criar `app_motion.dart` (tokens) e `monochrome_icons.dart`.
3. Criar `avatar_perfil.dart` e integrar no `AppShell`.
4. Refinar `app_theme.dart` (remover `brandGradient`, paleta slate) e micro-interações em `animations.dart`/`filter_chips.dart`.
5. Testes widget + validação visual (AC-018-01 a AC-018-05).